const assert = require('node:assert/strict');
const test = require('node:test');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');

function load() {
    const context = {console};
    context.window = context;
    vm.runInNewContext(fs.readFileSync(path.join(__dirname, '../native/watchTogetherSync.js'), 'utf8'), context);
    return context.TigerestWatchSync;
}
const Sync = load();

// Virtual time shared by the room, the network and every simulated client.
class World {
    constructor() { this.time = 0; this.queue = []; this.seq = 0; }
    at(delay, fn) { const timer = {at: this.time + Math.max(0, delay), fn, seq: this.seq++}; this.queue.push(timer); return timer; }
    cancel(timer) { const i = this.queue.indexOf(timer); if (i >= 0) this.queue.splice(i, 1); }
    run(ms) {
        const end = this.time + ms;
        for (;;) {
            this.queue.sort((a, b) => a.at - b.at || a.seq - b.seq);
            const next = this.queue[0];
            if (!next || next.at > end) break;
            this.queue.shift();
            this.time = next.at;
            next.fn();
        }
        this.time = end;
    }
}

// Deterministic pseudo-random numbers for noisy players.
function random(seed) {
    return () => { seed = seed + 0x6D2B79F5 | 0; let t = Math.imul(seed ^ seed >>> 15, 1 | seed); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; };
}

// mpv-like player: commands take effect after a latency, position updates
// arrive every 40 ms while playing. User actions go through the same paths.
// noiseMs adds report jitter like the desktop client's (frame timing and
// delivery through the web channel); the true position stays exact.
class Player {
    // restartMs models mpv more closely: a seek reports its target after seekMs,
    // but the frame is only there after restartMs of decoding (a number, or a
    // function of the seek's index and its target). restartSignal says whether
    // the player tells the page about that, as the desktop client does.
    // keyframes: the file has a keyframe every gopMs and the player can seek
    // to one (its frame is there after keyMs) and say where it landed.
    constructor(world, {seekMs = 250, playMs = 25, pauseMs = 15, startRate = 1, noiseMs = 0, reportOnPlay = false, seed = 1,
        restartMs = null, restartSignal = false, keyframes = false, gopMs = 10000, keyMs = 250} = {}) {
        Object.assign(this, {world, seekMs, playMs, pauseMs, noiseMs, reportOnPlay, restartMs, restartSignal, keyframes, gopMs, keyMs});
        this.seeks = 0; this.seekToken = 0;
        this.paused = false; this.pos = 0; this.rate = startRate; this.seekingUntil = 0; this.log = [];
        this.lastAdvance = 0; this.alive = true; this.random = random(seed);
        const tick = () => {
            if (!this.alive) return;
            const now = world.time, dt = now - this.lastAdvance;
            this.lastAdvance = now;
            if (!this.paused && now >= this.seekingUntil && !this.stalled) { this.pos += dt * this.rate; this.report(); }
            world.at(40, tick);
        };
        world.at(40, tick);
    }
    report() { this.sync?.onPosition(this.pos + (this.noiseMs ? (this.random() * 2 - 1) * this.noiseMs : 0)); }
    bind(sync) { this.sync = sync; }
    pause() { this.log.push('pause'); this.world.at(this.pauseMs, () => { if (!this.paused) { this.paused = true; this.sync.onPaused(); } }); }
    // reportOnPlay: mpv shows the next frame and reports it right away.
    play() {
        this.log.push('play');
        if (this.refuses) return false;             // a phone call has the sound
        this.world.at(this.playMs, () => {
            if (!this.paused) return;
            this.paused = false; this.lastAdvance = this.world.time;
            const started = () => { if (this.paused) return; this.sync.onPlaying(); if (this.reportOnPlay) this.report(); };
            // mpv says "playing" only once the frame is there; until then the
            // client shows buffering.
            const restarting = this.restartMs !== null ? this.seekingUntil - this.world.time : 0;
            if (restarting > 0) this.world.at(restarting, started); else started();
        });
    }
    seek(ms) {
        this.log.push('seek');
        if (this.restartMs === null) {
            this.seekingUntil = this.world.time + this.seekMs;
            this.world.at(this.seekMs, () => { this.pos = ms; this.lastAdvance = this.world.time; this.sync.onPosition(ms); });
            return;
        }
        const restart = typeof this.restartMs === 'function' ? this.restartMs(this.seeks, ms) : this.restartMs;
        const token = ++this.seekToken;
        this.seeks++;
        this.seekingUntil = this.world.time + restart;
        if (this.restartSignal) this.world.at(5, () => this.sync.onSeeking?.(true));
        this.world.at(this.seekMs, () => { if (token !== this.seekToken) return; this.pos = ms; this.sync.onPosition(ms); });
        // A newer seek replaces this one; only the last reports its restart.
        this.world.at(restart, () => { if (token !== this.seekToken) return; this.lastAdvance = this.world.time; if (this.restartSignal) this.sync.onSeeking?.(false); });
    }
    // Like mpv: the first keyframe at or after ms when that lies ahead,
    // otherwise the one before it. The request is reported at once, the
    // keyframe when its frame is there.
    seekKey(ms, after) {
        this.log.push('key');
        // "Before" a position that is a keyframe's own is the keyframe before it.
        const landing = after && ms > this.pos ? Math.ceil(ms / this.gopMs) * this.gopMs
            : (Math.floor(ms / this.gopMs) - (ms % this.gopMs < 60 && ms >= this.gopMs ? 1 : 0)) * this.gopMs;
        const token = ++this.seekToken;
        this.seeks++;
        this.keys = (this.keys || []).concat(landing);
        this.seekingUntil = this.world.time + this.keyMs;
        this.world.at(5, () => this.sync.onSeeking(true));
        this.world.at(this.seekMs, () => { if (token === this.seekToken) this.sync.onPosition(ms); });
        this.world.at(this.keyMs, () => {
            if (token !== this.seekToken) return;
            this.pos = landing; this.lastAdvance = this.world.time;
            this.sync.onKeyframe(landing);
            this.sync.onSeeking(false);
        });
    }
    // A seek the viewer made in the player (timeline, keys, the web page):
    // to the keyframe before ms, or to the millisecond. No keyframe report.
    userSeek(ms, keyframe) {
        const landing = keyframe ? Math.floor(ms / this.gopMs) * this.gopMs : ms;
        const restart = keyframe ? this.keyMs : typeof this.restartMs === 'function' ? this.restartMs(this.seeks, ms) : this.restartMs ?? this.seekMs;
        const token = ++this.seekToken;
        this.seeks++;
        this.seekingUntil = this.world.time + restart;
        if (this.restartSignal) this.world.at(5, () => this.sync.onSeeking(true));
        this.world.at(Math.min(this.seekMs, restart), () => { if (token === this.seekToken) this.sync.onPosition(ms); });
        this.world.at(restart, () => {
            if (token !== this.seekToken) return;
            this.pos = landing; this.lastAdvance = this.world.time;
            this.sync.onPosition(landing);
            if (this.restartSignal) this.sync.onSeeking(false);
        });
    }
    setRate(rate) { this.log.push('rate:' + rate); this.rate = rate / 1000; }
}
// A seek to the millisecond with frame interpolation: the run from the
// keyframe before it is decoded at about real-time speed. Less than a frame
// or two past a keyframe, mpv starts at the keyframe before that one.
const decodeRun = (gopMs = 10000) => (n, ms) => 250 + 0.85 * (ms % gopMs < 60 && ms >= gopMs ? gopMs + ms % gopMs : ms % gopMs);

// The relevant part of the server: revisions, play scheduling with leadMs,
// waiting for ready members, and broadcasts with per-client latency.
class Room {
    constructor(world, {runTimeMs = 1440000} = {}) {
        this.world = world; this.clients = []; this.offset = 5e6;
        this.media = {itemId: 'item1', mediaSourceId: 'src1', runTimeMs};
        this.playback = {revision: 1, state: 'paused', positionMs: 0, serverTime: this.now(), rate: 1, waiting: null};
        this.commands = [];
    }
    now() { return this.world.time + this.offset; }
    expected() {
        const p = this.playback;
        return p.state === 'playing' ? p.positionMs + Math.max(0, this.now() - p.serverTime) * p.rate : p.positionMs;
    }
    commit(change) {
        this.playback = {...this.playback, ...change, revision: this.playback.revision + 1};
        for (const client of this.clients) this.world.at(client.latency, () => client.sync.setRoom({media: this.media, playback: {...this.playback}}));
    }
    start(type = 'play') { this.commit({state: 'playing', serverTime: this.now() + 500, waiting: null, lastAction: {type}}); }
    wait(positionMs, type = 'seek') {
        const ids = this.clients.filter(c => c.status !== 'away').map(c => c.id);
        this.ready = new Set();
        this.commit({state: 'waiting', positionMs, waiting: {memberIds: ids, deadline: this.now() + 15000, resumeTo: 'playing'}, lastAction: {type}});
    }
    command(client, type, fields) {
        return new Promise((resolve, reject) => this.world.at(client.latency, () => {
            this.commands.push({client: client.id, type, fields});
            if (fields.baseRevision !== undefined && fields.baseRevision !== this.playback.revision)
                return this.world.at(client.latency, () => reject(Object.assign(new Error('stale'), {code: 'STALE_REVISION'})));
            if (type === 'pause') this.commit({state: 'paused', positionMs: fields.positionMs, serverTime: this.now(), waiting: null, lastAction: {type}});
            else if (type === 'play') { if (this.playback.state !== 'playing') this.start(); }
            else if (type === 'seek') { if (this.playback.state === 'paused') this.commit({positionMs: fields.positionMs, lastAction: {type}}); else this.wait(fields.positionMs); }
            const revision = this.playback.revision;
            this.world.at(client.latency, () => resolve({revision}));
        }));
    }
    status(client, report) {
        client.status = report.state;
        if (this.playback.state === 'waiting' && report.state === 'ready' && report.revision === this.playback.revision) {
            this.ready.add(client.id);
            if (this.playback.waiting.memberIds.every(id => this.ready.has(id))) this.start('resume');
        }
    }
}

function client(world, room, {id = 'a', latency = 15, skewMs = 0, clockErrorMs = 0, rateCorrection = true, player: options = {}} = {}) {
    const player = new Player(world, options);
    const entry = {id, latency, status: 'loading', reports: [], logs: [], notices: []};
    // Local clocks start at different origins; the estimate carries a small error.
    const local = () => world.time + skewMs;
    const clock = {ready: true, rttMs: latency * 2,
        toServer: value => value - skewMs + room.offset + clockErrorMs,
        toLocal: value => value - room.offset - clockErrorMs + skewMs};
    const controls = {pause: () => player.pause(), play: () => player.play(), seek: ms => player.seek(ms), setRate: r => player.setRate(r)};
    if (player.keyframes) controls.seekKeyframe = (ms, after) => player.seekKey(ms, after);
    const sync = new Sync({player: controls,
        clock, now: local, timers: {setTimeout: (fn, ms) => world.at(ms, fn), clearTimeout: t => world.cancel(t)},
        command: (type, fields) => room.command(entry, type, {...fields, baseRevision: room.clientRevision?.(entry) ?? sync.room.playback.revision}),
        report: report => { entry.reports.push(report.state); world.at(latency, () => room.status(entry, {...report, revision: sync.room?.playback?.revision})); },
        rateCorrection, log: text => entry.logs.push(text), notice: (kind, data) => entry.notices.push([kind, data])});
    player.bind(sync);
    Object.assign(entry, {player, sync, local});
    room.clients.push(entry);
    // The plugin looks at deadlines twice a second: a paused player sends no
    // position reports.
    const tick = () => { if (sync.attached) sync.control(); world.at(500, tick); };
    world.at(500, tick);
    return entry;
}
// Position on the room timeline at the same instant, for comparing clients.
const drift = (entry, room) => entry.player.pos - room.expected();
// Frames lost bit by bit: a step of more than a second would be a seek.
const fallBehind = (entry, world, ms) => {
    for (let left = ms; left > 0; left -= 500) { entry.player.pos -= Math.min(500, left); world.run(45); }
};

test('a scheduled start begins on the room timeline within a few frames', () => {
    const world = new World(), room = new Room(world);
    const a = client(world, room, {latency: 20});
    a.player.paused = true;
    a.sync.setRoom({media: room.media, playback: room.playback});
    a.sync.attach('item1');
    a.player.sync.onPaused();
    a.player.sync.onPosition(0);
    world.run(2500);
    room.commit({state: 'playing', positionMs: 0, serverTime: room.now() + 800});
    world.run(5000);
    assert.ok(Math.abs(drift(a, room)) < 40, 'drift ' + drift(a, room));
    assert.deepEqual(room.commands, [], 'following the room must not send commands');
});

test('a late joiner seeks ahead, holds, and starts exactly as the room reaches that frame', () => {
    const world = new World(), room = new Room(world);
    room.playback = {...room.playback, revision: 7, state: 'playing', positionMs: 120000, serverTime: room.now()};
    world.run(30000);
    const b = client(world, room, {latency: 40, skewMs: 123456, player: {seekMs: 900}});
    b.player.pos = 120000;
    b.sync.onPlaying();
    b.sync.setRoom({media: room.media, playback: room.playback});
    b.sync.attach('item1');
    world.run(12000);
    assert.ok(Math.abs(drift(b, room)) < 50, 'drift ' + drift(b, room));
    assert.deepEqual(room.commands, []);
    assert.equal(b.sync.status(), 'playing');
});

test('small offsets are corrected by playback speed, never by seeking', () => {
    const world = new World(), room = new Room(world);
    room.playback = {...room.playback, revision: 3, state: 'playing', positionMs: 0, serverTime: room.now()};
    const a = client(world, room);
    a.sync.onPlaying();
    a.sync.setRoom({media: room.media, playback: room.playback});
    a.sync.attach('item1');
    world.run(3000);
    a.player.pos += 400;
    const seeksBefore = a.player.log.filter(x => x === 'seek').length;
    world.run(1500);
    assert.ok(a.player.rate < 1, 'ahead of the room slows down');
    world.run(20000);
    assert.ok(Math.abs(drift(a, room)) < 50, 'drift ' + drift(a, room));
    assert.equal(a.player.log.filter(x => x === 'seek').length, seeksBefore);
    assert.equal(a.player.rate, 1, 'speed returns to 1x once aligned');
    assert.ok(a.player.log.every(x => !x.startsWith('rate:') || (+x.slice(5) >= 950 && +x.slice(5) <= 1050)));
});

test('with frame interpolation the speed stays at 1x and offsets are fixed by a held seek', () => {
    const world = new World(), room = new Room(world);
    room.playback = {...room.playback, revision: 3, state: 'playing', positionMs: 0, serverTime: room.now()};
    const a = client(world, room, {rateCorrection: false});
    a.sync.onPlaying();
    a.sync.setRoom({media: room.media, playback: room.playback});
    a.sync.attach('item1');
    world.run(3000);
    a.player.pos += 600;
    world.run(8000);
    assert.ok(Math.abs(drift(a, room)) < 50, 'drift ' + drift(a, room));
    assert.ok(a.player.log.every(x => x === 'rate:1000' || !x.startsWith('rate:')));
});

test('a user pause becomes one room command and its own signals are not echoed', () => {
    const world = new World(), room = new Room(world);
    room.playback = {...room.playback, revision: 3, state: 'playing', positionMs: 0, serverTime: room.now()};
    const a = client(world, room), b = client(world, room, {id: 'b', latency: 30, skewMs: -777});
    for (const c of [a, b]) { c.sync.onPlaying(); c.sync.setRoom({media: room.media, playback: room.playback}); c.sync.attach("item1"); }
    world.run(5000);
    a.player.pause();
    world.run(3000);
    assert.deepEqual(room.commands.map(c => c.client + ':' + c.type), ['a:pause']);
    assert.equal(room.playback.state, 'paused');
    assert.ok(b.player.paused, 'the other member pauses');
    assert.ok(Math.abs(b.player.pos - room.playback.positionMs) <= 100, 'and aligns to the pause position');
    assert.ok(Math.abs(a.player.pos - b.player.pos) <= 100);
});

// iPhone and iPad: the position (0) is reported while a file is still being opened, but a
// pause asked for meanwhile is only reported once the file is open.
test('a slow file that opens paused does not pause the room', () => {
    for (const state of ['waiting', 'playing']) for (let openAt = 2500; openAt < 9000; openAt += 130) {
        const world = new World(), room = new Room(world);
        const b = client(world, room, {id: 'b'});
        b.sync.setRoom({media: room.media, playback: room.playback}); b.sync.attach('item1');
        const a = client(world, room), {player} = a;
        let open = false;
        player.paused = false; player.stalled = true;
        player.pause = () => { player.log.push('pause'); if (!player.paused) { player.paused = true; if (open) a.sync.onPaused(); } };
        player.play = () => { player.log.push('play'); if (player.paused) { player.paused = false; if (open) a.sync.onPlaying(); } };
        player.seek = () => player.log.push('seek');
        const report = () => { if (!open) { a.sync.onPosition(0); world.at(100, report); } };
        world.at(100, report);
        if (state === 'waiting') room.wait(0, 'media'); else room.start();
        a.sync.setRoom({media: room.media, playback: room.playback}); a.sync.attach('item1');
        world.run(openAt);
        open = true; if (player.paused) a.sync.onPaused(); else a.sync.onPlaying();
        world.run(100);
        assert.deepEqual(room.commands.filter(c => c.client === 'a'), [], `room ${state}, open after ${openAt} ms`);
        assert.notEqual(room.playback.state, 'paused');
    }
});

// A member with its player, as each platform's behaves around the opening of a film. Nothing asked of it before that is
// done but a pause or a play. Windows and Mac tell "paused" when that changes, before the file is open too, and once more
// when it is open; no place that is 0 is reported. Android tells its state once the file is open, and stands at 0 for a
// moment before it goes to where the film is to begin. Both answer -1 when they are asked for the place meanwhile. An
// iPhone or iPad has no such answer: it tells its state once the file is open and its place ten times a second, 0 also
// before that, and none while the jump to the start is still to come.
class Watcher {
    constructor(device, playback) {
        const world = this.world = new World(), self = this, apple = this.apple = ['iPadOS', 'iOS'].includes(device);
        const signal = () => { const set = new Set(); return {connect: f => set.add(f), emit: (...args) => set.forEach(f => f(...args))}; };
        Object.assign(this, {device, sent: [], states: [], places: [], asked: [], open: false, stopped: true, told: '', pos: 0});
        const player = this.player = {setPlaybackRate() {}, getDuration: async () => this.open ? 1440000 : 0, getPosition: async () => apple && !this.open ? this.start : this.pos,
            pause() { self.asked.push('pause'); self.hold(true); }, play(...who) { assert.deepEqual(who, device === 'Windows' ? [] : ['room'], device); self.asked.push('play'); self.hold(false); },
            seekTo(ms) { self.asked.push('seek'); if (self.open && self.seekable) self.jump(ms); }};
        for (const name of ['onMetaData', 'updateDuration', 'positionUpdate', 'paused', 'playing', 'error']) player[name] = signal();
        if (!apple) player.getFilmPosition = async () => this.open ? this.pos : -1;
        const context = vm.createContext({console: {info() {}}, URL, performance: {now: () => world.time}, setTimeout: (f, ms) => world.at(ms, f), clearTimeout: t => world.cancel(t),
            jmpInfo: apple ? {platform: 'ipad', devicePlatform: device} : {}, api: {player, system: device === 'Android' ? {isAndroid: true} : {}}});
        context.window = context;
        for (const name of ['watchTogetherClient', 'watchTogetherSync', 'watchTogether'])
            vm.runInContext(fs.readFileSync(path.join(__dirname, '../native/' + name + '.js'), 'utf8'), context);
        this.plugin = Object.assign(Object.create(context._watchTogetherPlugin.prototype), {notify() {}, roomTimed() {}, ensureEntry() {}, render() {}, connection: {wake() {}, connected: true,
            status: report => { if (this.states.at(-1) !== report.state) { this.states.push(report.state); this.places.push(report.positionMs); } },
            room: {media: {itemId: 'item1', runTimeMs: 1440000}, playback: {revision: 3, serverTime: 0, rate: 1, waiting: null, lastAction: {type: 'seek'}, ...playback}},
            clock: {ready: true, rttMs: 0, toServer: v => v, toLocal: v => v}, command: (type, fields) => { this.sent.push(type + '@' + fields.positionMs); return new Promise(() => {}); }},
            currentPlayer: () => ({_currentPlayOptions: {playerStartPositionTicks: this.start * 10000}})});
        this.plugin.ensureSync().setRoom(this.plugin.connection.room);
    }
    hold(stopped) { if (this.stopped === stopped) return; this.stopped = stopped; if (this.open || stopped && this.device === 'Windows') this.tell(); }
    tell() { this.told = this.stopped ? 'paused' : 'playing'; this.player[this.told].emit(); }
    // The room moves on: what the server would send.
    room(playback) { const room = this.plugin.connection.room; room.playback = {...room.playback, revision: room.playback.revision + 1, serverTime: this.world.time, ...playback}; this.plugin.sync.setRoom(room); }
    // Another quality or sound track from the player's menu: the same film again, where it is, no stop between.
    change(how = {}) { this.states.length = this.places.length = this.asked.length = 0; this.load({start: Math.round(this.pos), autoplay: !this.plugin.loadPaused('item1'), ...how}); }
    jump(ms) { this.pos = ms; this.player.positionUpdate.emit(ms); }
    load({start, autoplay = false, seekable = true}) {
        Object.assign(this, {start, seekable, open: false, stopped: !autoplay, pos: 0});
        this.player.onMetaData.emit();
        if (this.device !== 'Windows') return;
        if (!autoplay) { if (this.told !== 'paused') this.tell(); else this.untold = true; return; }
        // The options of the file come after the old one is taken down, and undo a pause that was asked for by then.
        this.world.at(40, () => { if (!this.open) { this.stopped = false; this.told = 'buffering'; } });
    }
    opens() {
        this.open = true; this.player.updateDuration.emit(1440000);
        if (this.device === 'Windows') { if (this.seekable && this.start) this.jump(this.start); if (!this.stopped || this.untold) this.tell(); this.untold = false; return; }
        this.tell();
        if (this.device === 'Android') this.player.positionUpdate.emit(0);
        const go = () => { if (this.seekable && this.start && this.open && !this.pos) this.jump(this.start); };
        if (this.device === 'Android') this.world.at(350, go); else go();
    }
    // The clock of the plugin looks twice a second; answers of the player arrive in between.
    async run(ms) {
        for (const end = this.world.time + ms; this.world.time < end;) {
            for (let i = 0; i < 8; i++) await null;
            this.world.run(100);
            if (this.open && !this.stopped) this.jump(this.pos + 100);
            else if (this.apple && (this.open || !this.start)) this.player.positionUpdate.emit(this.pos);
            if (this.world.time % 500 === 0 && this.plugin.sync.attached) { this.plugin.readPosition(); this.plugin.sync.control(); }
        }
        for (let i = 0; i < 8; i++) await null;
    }
}
const DEVICES = ['Windows', 'Android', 'iPadOS', 'iOS'];

// A source that cannot seek opens at 0, a film started from its own page at the member's own place, and one watched
// alone before leaves nothing behind. None of that is a viewer dragging: the whole room would go there.
test('until its film is open a member is loading, and the room does not go where the film begins', async () => {
    for (const device of DEVICES) for (const state of ['paused', 'waiting', 'playing']) for (const start of [0, 200000, 600000]) for (const seekable of [true, false])
        for (const openAt of [700, 4300, 12300]) for (const alone of [false, true]) {
            const m = new Watcher(device, {state, positionMs: 600000}), label = `${device}, room ${state}, begins at ${start}${seekable ? '' : ', cannot seek'}, opens after ${openAt} ms${alone ? ', another film before' : ''}`;
            if (alone) { m.load({start: 900000, autoplay: true}); await m.run(100); m.opens(); await m.run(3000); m.player.positionUpdate.emit(m.pos); m.open = false; await m.run(500); }
            m.load({start, seekable}); m.states.length = m.asked.length = 0;
            m.plugin.attach('item1');
            await m.run(openAt);
            assert.deepEqual(m.states, ['loading'], label + ': loading until then');
            assert.deepEqual(m.asked.filter(x => x !== 'pause'), [], label + ': nothing is asked of a player that has no film yet');
            m.opens();
            await m.run(9000);
            assert.deepEqual(m.sent, [], label + ': nobody has dragged');
            assert.notEqual(m.plugin.sync.local.pos, null, label + ': an open film has a place');
            if (!seekable) continue;
            if (state === 'waiting') assert.equal(m.states.at(-1), 'ready', label + ': ready once it stands where the room does');
            m.jump(300000); await m.run(1000);
            assert.deepEqual(m.sent, ['seek@300000'], label + ': a drag of the viewer still moves the room');
        }
});

// Until 3.4.0 a computer said "ready" for a film it had not opened yet: the room started an episode without it.
test('a common start at the beginning waits for the film of every member', async () => {
    for (const device of DEVICES) for (const openAt of [500, 1900, 6100, 13900]) {
        const m = new Watcher(device, {state: 'waiting', positionMs: 0});
        m.load({start: 0}); m.states.length = 0; m.plugin.attach('item1');
        await m.run(openAt);
        assert.deepEqual(m.states, ['loading'], `${device}: not ready ${openAt} ms before its film is there`);
        m.opens(); await m.run(600);
        assert.deepEqual(m.states, ['loading', 'ready'], `${device}: ready right after`);
        assert.deepEqual([m.sent, m.asked.filter(x => x !== 'pause')], [[], []]);
    }
});

test('a film that would start by itself is stopped before it opens, and another stream of it opens where the room is', async () => {
    for (const device of DEVICES) {
        const m = new Watcher(device, {state: 'paused', positionMs: 600000});
        m.load({start: 600000, autoplay: true}); await m.run(200); m.plugin.attach('item1');
        await m.run(3000);
        assert.ok(m.stopped, device + ': the room stands still');
        m.opens(); await m.run(3000);
        // Another quality from a server that cannot seek in it: the film begins at 0 again.
        m.change({start: 600000, seekable: false}); await m.run(4000);
        assert.equal(m.plugin.sync.status(), 'loading', device + ': the new stream has no place yet');
        m.opens(); await m.run(6000);
        assert.deepEqual(m.sent, [], device + ': the room stays where it is');
    }
});

test('a late report of the film before is not the place of the new one', async () => {
    for (const device of ['Windows', 'Android']) {
        const m = new Watcher(device, {state: 'waiting', positionMs: 0});
        m.load({start: 0}); m.plugin.attach('item1'); await m.run(3000); m.opens(); await m.run(3000);
        m.load({start: 0}); m.player.positionUpdate.emit(900000); await m.run(3000);
        assert.equal(m.plugin.sync.local.pos, null, device + ': no place yet');
        m.opens(); await m.run(2000);
        assert.deepEqual([m.states.at(-1), m.sent], ['ready', []], device);
    }
});

test('a film that was open before anybody asked has its place too', async () => {
    for (const device of DEVICES) {
        const m = new Watcher(device, {state: 'paused', positionMs: 0});
        Object.assign(m, {start: 0, seekable: true, open: true, stopped: true});
        m.plugin.attach('item1'); await m.run(1000);
        assert.equal(m.plugin.sync.local.pos, 0, device);
        assert.deepEqual([m.states.at(-1), m.sent], ['paused', []], device);
    }
});

// The server waits for a member that says "buffering" for 1.5 s, where that one stood (docs/watch-together-api.md).
test('another stream of the film: the room waits for the member that asked for it, and it misses nothing', async () => {
    for (const device of DEVICES) for (const openAt of [2500, 6100]) for (const twice of [false, true]) {
        const m = new Watcher(device, {state: 'playing', positionMs: 600000}), label = `${device}, opens after ${openAt} ms${twice ? ', asked for twice' : ''}`;
        m.load({start: 603000}); m.plugin.attach('item1'); await m.run(500); m.opens(); await m.run(12000);
        const stood = m.pos;
        m.change(); await m.run(1000);
        if (twice) m.load({start: Math.round(stood), autoplay: !m.plugin.loadPaused('item1')});
        await m.run(500);
        assert.ok(m.stopped, label + ': the room says when it goes on');
        assert.deepEqual(m.states, ['buffering'], label); assert.ok(Math.abs(m.places[0] - stood) < 200, `${label}: at ${m.places[0]}, stood at ${stood}`);
        m.room({state: 'waiting', positionMs: m.places[0], lastAction: {type: 'buffer'}});
        await m.run(openAt - 1500);
        assert.deepEqual(m.states, ['buffering', 'loading'], label);
        m.opens(); await m.run(1500);
        assert.equal(m.states.at(-1), 'ready', label);
        assert.ok(Math.abs(m.pos - stood) < 300, `${label}: stands at ${m.pos}, stood at ${stood}`);
        m.room({state: 'playing', positionMs: m.places[0], serverTime: m.world.time + 500, lastAction: {type: 'resume'}});
        await m.run(3000);
        assert.ok(!m.stopped && Math.abs(m.pos - m.places[0] - 2500) < 400, `${label}: ${m.pos - m.places[0]} ms on after 2.5 s`);
        assert.deepEqual([m.sent, m.asked.filter(x => x === 'seek').length <= 1], [[], true], label);
    }
});
test('another stream that opens at once: the room goes on, and the member goes on from where it was', async () => {
    for (const device of DEVICES) {
        const m = new Watcher(device, {state: 'playing', positionMs: 600000});
        m.load({start: 603000}); m.plugin.attach('item1'); await m.run(500); m.opens(); await m.run(12000);
        const stood = m.pos;
        m.change(); await m.run(1200); m.opens(); await m.run(800);
        assert.deepEqual(m.asked.filter(x => x === 'seek'), [], device + ': nothing of the film is left out');
        assert.ok(!m.stopped && m.pos > stood && m.pos < stood + 1500, `${device}: ${m.pos - stood}`);
        await m.run(3000); assert.deepEqual(m.sent, [], device);
    }
});
test('while another stream opens, what the others did counts, and nothing is taken for a press of the viewer', async () => {
    const paused = {state: 'paused', positionMs: 616000, lastAction: {type: 'pause'}}, sought = {state: 'waiting', positionMs: 900000, lastAction: {type: 'seek'}},
        late = {state: 'playing', positionMs: 616000, lastAction: {type: 'timeout'}};
    for (const device of DEVICES) for (const [what, playback, expected] of [['paused', paused, 'paused'], ['sought', sought, 'ready'], ['went on without it', late, 'playing']]) {
        const m = new Watcher(device, {state: 'playing', positionMs: 600000}), label = `${device}, the others ${what}`;
        m.load({start: 603000}); m.plugin.attach('item1'); await m.run(500); m.opens(); await m.run(12000);
        m.change(); await m.run(1000); m.room(playback); await m.run(3000);
        assert.deepEqual(m.states, ['buffering', 'loading'], label + ': it does not ask the room to wait again');
        m.opens(); await m.run(8000);
        assert.deepEqual([m.states.at(-1), m.sent, m.stopped], [expected, [], what !== 'went on without it'], label);
    }
});
test('another stream in a room that stands still stays still, and the next press of play starts the room', async () => {
    for (const device of DEVICES) for (const again of [false, true]) {
        const m = new Watcher(device, {state: 'paused', positionMs: 600000}), label = device + (again ? ', changed twice' : '');
        m.load({start: 600000}); m.plugin.attach('item1'); await m.run(500); m.opens(); await m.run(5000);
        m.change(); await m.run(3000);
        if (again) { m.change({start: 600000}); await m.run(3000); }
        m.opens(); await m.run(4000);
        assert.deepEqual([m.states.at(-1), m.sent, m.stopped], ['paused', [], true], label);
        m.hold(false); await m.run(200);
        assert.deepEqual(m.sent, ['play@undefined'], label);
    }
});
test('a film that cannot be opened: the room does not wait for the answer to that, and another try joins again', async () => {
    for (const device of DEVICES) for (const opened of [false, true]) {
        const m = new Watcher(device, {state: 'waiting', positionMs: 600000}), label = device + (opened ? ', broke off' : ', did not open');
        m.load({start: 600000}); m.plugin.attach('item1'); await m.run(1000);
        if (opened) { m.opens(); await m.run(3000); m.open = false; }
        m.player.error.emit('loading failed'); m.asked.length = 0; m.player.positionUpdate.emit(0); await m.run(2000);
        m.room({state: 'playing', lastAction: {type: 'timeout'}}); await m.run(4000);
        assert.deepEqual([m.states.at(-1), m.sent, m.asked], ['error', [], []], label);
        m.room({state: 'waiting', lastAction: {type: 'seek'}});
        m.change({start: 600000}); await m.run(1000);
        assert.equal(m.states.at(-1), 'loading', label + ': tries again');
        m.opens(); await m.run(2000);
        assert.deepEqual([m.states.at(-1), m.sent], ['ready', []], label);
    }
});
test('another stream that fails, and a try much later: the room is not taken back to where the member stood', async () => {
    for (const device of DEVICES) for (const byPage of [false, true]) {
        const m = new Watcher(device, {state: 'playing', positionMs: 600000}), label = device + (byPage ? ', given up by the page' : '');
        m.load({start: 603000}); m.plugin.attach('item1'); await m.run(500); m.opens(); await m.run(12000);
        m.change(); await m.run(400);
        if (byPage) m.plugin.filmFailed(); else m.player.error.emit('loading failed');
        await m.run(60000); assert.deepEqual([m.states.at(-1), m.sent], ['error', []], label);
        m.change({start: 612000}); await m.run(4000);
        assert.deepEqual(m.states, ['loading'], label);
        m.opens(); await m.run(8000);
        assert.deepEqual([m.states.at(-1), m.sent, m.stopped], ['playing', [], false], label);
    }
});
test('the room out of reach while another stream opens: what it has played meanwhile is not played again', async () => {
    for (const device of DEVICES) {
        const m = new Watcher(device, {state: 'playing', positionMs: 600000});
        m.load({start: 603000}); m.plugin.attach('item1'); await m.run(500); m.opens(); await m.run(12000);
        m.change(); await m.run(30000);
        assert.deepEqual(m.states, ['buffering', 'loading'], device);
    }
});
test('the room ends while another stream opens: the film goes on by itself, one that stood stays', async () => {
    for (const device of DEVICES) for (const state of ['playing', 'waiting', 'paused']) {
        const m = new Watcher(device, {state: 'playing', positionMs: 600000}), label = `${device}, the room was ${state}`;
        m.load({start: 603000}); m.plugin.attach('item1'); await m.run(500); m.opens(); await m.run(12000);
        if (state === 'paused') { m.room({state, positionMs: 612000, lastAction: {type: 'pause'}}); await m.run(1000); }
        m.change(); await m.run(1000);
        if (state === 'waiting') { m.room({state, positionMs: m.places[0], lastAction: {type: 'buffer'}}); await m.run(1000); }
        m.plugin.connection.room = null; m.plugin.sync.clearRoom(); await m.run(1500);
        m.opens(); await m.run(3000);
        assert.deepEqual([m.stopped, m.sent], [state === 'paused', []], label);
        if (state === 'paused') continue;
        m.hold(true); await m.run(3000); assert.ok(m.stopped, label + ': and is not started twice');
    }
});
test('the room ends while an open film waits for it: the film goes on, one the viewer stopped does not', async () => {
    for (const device of DEVICES) for (const [state, stopped] of [['playing', false], ['waiting', false], ['paused', true], ['pausing', true]]) {
        const m = new Watcher(device, {state: 'waiting', positionMs: 600000}), label = `${device}, the room was ${state}`;
        m.load({start: 600000}); m.plugin.attach('item1'); await m.run(500); m.opens(); await m.run(3000);
        assert.ok(m.stopped, label + ': it waits');
        if (state === 'playing') { m.room({state, serverTime: m.world.time + 2000, lastAction: {type: 'play'}}); await m.run(500); assert.ok(m.stopped, label); }
        if (state === 'paused') { m.room({state, lastAction: {type: 'pause'}}); await m.run(500); }
        if (state === 'pausing') { m.room({state: 'playing', lastAction: {type: 'play'}}); await m.run(4000); assert.ok(!m.stopped, label); m.hold(true); await m.run(100); assert.equal(m.sent.length, 1, label); }
        if (device === 'Android') { m.plugin.connection.leave = async () => {}; m.plugin.leave(); } else m.plugin.roomEvent('ended', {reason: 'closed'});
        await m.run(3000);
        assert.equal(m.stopped, stopped, label);
        if (stopped) continue;
        m.hold(true); await m.run(12000); assert.ok(m.stopped, label + ': and is not started twice');
    }
});
test('a film the player refuses before it begins does not keep the room waiting for the viewer\'s answer', async () => {
    for (const device of DEVICES) {
        const m = new Watcher(device, {state: 'waiting', positionMs: 0}), {plugin} = m;
        plugin.launching = {itemId: 'item1', at: m.world.time};
        plugin.publish();
        assert.equal(m.states.at(-1), 'loading', device);
        plugin.filmFailed();
        assert.equal(m.states.at(-1), 'away', device);
        assert.equal(plugin.loadPaused('item1'), true, 'another try still loads stopped');
        // The room goes on, and its next message has the page follow the film that Emby calls its current one.
        plugin.currentItemId = () => 'item1';
        m.room({state: 'playing', positionMs: 5000}); plugin.reconcile(); await m.run(1000);
        assert.ok(!m.states.slice(m.states.lastIndexOf('away')).includes('loading'), device + ': ' + m.states);
        // Declined: the page says that it stopped.
        plugin.playbackStopped({});
        assert.deepEqual([plugin.launching, m.states.at(-1)], [null, 'away'], device);
        // Declined before the room went on, and another film is started: that one has not failed.
        plugin.launching = {itemId: 'item1', at: m.world.time};
        plugin.filmFailed();
        plugin.playbackStopped({});
        m.states.length = 0;
        plugin.launching = {itemId: 'item1', at: m.world.time};
        plugin.publish(); plugin.reconcile(); await m.run(1000);
        assert.deepEqual(m.states, ['loading'], device);
        plugin.sync.detach();
        // Tried again and opened: with the room as ever.
        plugin.launching = {itemId: 'item1', at: m.world.time, failed: true};
        m.load({start: 0}); plugin.attach('item1'); await m.run(500); m.opens(); await m.run(1000);
        assert.notEqual(m.states.at(-1), 'away', device);
    }
});
test('the room ends after its film was over: one that stopped on the way is not started', async () => {
    for (const device of DEVICES) for (const how of ['ended', 'leave']) {
        const m = new Watcher(device, {state: 'playing', positionMs: 600000});
        m.plugin.connection.leave = async () => {};
        m.load({start: 600000}); m.plugin.attach('item1'); await m.run(500); m.opens(); await m.run(5000);
        // Away in the background until long after the end.
        m.plugin.sync.suspend(true); m.hold(true); await m.run(900000);
        m.plugin.sync.suspend(false); await m.run(3000);
        assert.ok(m.stopped, device);
        if (how === 'ended') m.plugin.roomEvent('ended', {reason: 'ended'}); else m.plugin.leave();
        await m.run(3000);
        assert.ok(m.stopped, `${device}, ${how}: started by itself`);
    }
});
test('a member that is not with the room does not make it wait for another stream', async () => {
    for (const device of DEVICES) {
        const m = new Watcher(device, {state: 'playing', positionMs: 600000});
        m.load({start: 603000}); m.plugin.attach('item1'); await m.run(500); m.opens(); await m.run(12000);
        m.plugin.sync.restUntil = Infinity; m.plugin.sync.room.playback.positionMs += 20000; await m.run(1000);
        m.change(); await m.run(2000);
        assert.deepEqual(m.states, ['loading'], device);
        // Nor does one whose film is over in the room: nobody would start a film that was loaded stopped.
        m.plugin.connection.room.media.runTimeMs = 610000;
        assert.equal(m.plugin.loadPaused('item1'), false, device);
        m.plugin.connection.room.media.runTimeMs = 1440000;
        assert.deepEqual([m.plugin.loadPaused('item1'), m.plugin.loadPaused('item2')], [true, false], device);
        m.plugin.connection.connected = false;
        assert.equal(m.plugin.loadPaused('item1'), false, device + ': no room to start it');
    }
});

test('a pause by others stops a member whose player has no data yet, and nothing starts the room again', async () => {
    let started = 0;
    for (let after = 2500; after <= 5500; after += 100) for (const inFlight of [false, true]) {
        const m = new Watcher('Windows', {state: 'paused', positionMs: 600000}), label = `${after} ms after the start${inFlight ? ', the picture comes at that moment' : ''}`;
        m.load({start: 600000}); m.plugin.attach('item1'); await m.run(500); m.opens(); await m.run(4000);
        // The desktop says "playing" once there is something to show.
        let running = false;
        m.player.play = () => { running = true; };
        m.player.pause = () => { if (!running) return; running = false; if (inFlight) m.player.playing.emit(); m.world.at(15, () => m.player.paused.emit()); };
        m.room({state: 'playing', lastAction: {type: 'play'}}); await m.run(after);
        started += running;                     // else it stands already, to catch up with the room
        m.room({state: 'paused', positionMs: 600000, lastAction: {type: 'pause'}}); await m.run(1000);
        assert.ok(!running, label + ': the player is stopped, not only thought to be');
        assert.deepEqual([m.states.at(-1), m.sent], ['paused', []], label);
    }
    assert.ok(started > 20, String(started));
});
test('a keyframe found in the film before is no place in the new one', async () => {
    const m = new Watcher('Windows', {state: 'playing', positionMs: 600000});
    m.load({start: 603000}); m.plugin.attach('item1'); await m.run(500); m.opens(); await m.run(8000);
    m.change(); await m.run(1000); m.plugin.sync.onKeyframe(100000); await m.run(500);
    assert.equal(m.plugin.sync.local.pos, null);
    m.opens(); await m.run(3000);
    assert.deepEqual(m.sent, []);
});
test('dragged far ahead just after it opened: the member comes back to the room instead of waiting there', async () => {
    for (const device of DEVICES) {
        const m = new Watcher(device, {state: 'playing', positionMs: 600000});
        m.load({start: 604000}); m.plugin.attach('item1'); await m.run(100); m.opens(); await m.run(700);
        m.jump(1500000); await m.run(6000);
        const at = 600000 + m.world.time - m.plugin.connection.room.playback.serverTime;
        assert.ok(!m.stopped && Math.abs(m.pos - at) < 500, `${device}: ${m.pos - at} ms off, stopped ${m.stopped}`);
    }
});

// Four failed tries leave a member behind the room for half a minute. A film that is still opening has not failed any.
test('a member whose film took long to open is with the room soon after', async () => {
    for (const device of DEVICES) for (const start of [0, 200000, 603000]) for (const openAt of [2500, 7700, 16300, 40100]) {
        const m = new Watcher(device, {state: 'playing', positionMs: 600000}), label = `${device}, begins at ${start}, opens after ${openAt} ms`;
        m.load({start}); m.plugin.attach('item1');
        await m.run(openAt); m.opens(); await m.run(4000);
        assert.ok(!m.stopped && Math.abs(m.pos - 600000 - m.world.time) < 400, `${label}: ${Math.round(m.pos - 600000 - m.world.time)} ms off, ${m.stopped ? 'stopped' : 'plays'}`);
        assert.ok(m.asked.filter(x => x === 'seek').length <= 1, label + ': one seek at most');
        assert.deepEqual(m.sent, [], label);
    }
});

// The server stops the room where a buffering member stands: for a member that was with the room that is a moment ago.
test('a picture that stops far behind the room does not take the room back', () => {
    for (const [behind, expected] of [[0, 'buffering'], [2500, 'buffering'], [4000, 'loading'], [40000, 'loading']]) {
        const world = new World(), room = new Room(world);
        room.playback = {...room.playback, revision: 3, state: 'playing', positionMs: 100000, serverTime: room.now()};
        const a = client(world, room);
        a.player.pos = 100000; a.sync.onPlaying(); a.sync.setRoom({media: room.media, playback: room.playback}); a.sync.attach('item1');
        world.run(3000);
        a.sync.restUntil = Infinity; fallBehind(a, world, behind);
        a.player.stalled = true; world.run(2000);
        assert.equal(a.sync.status(), expected, behind + ' ms behind');
    }
});

test('a pause by a viewer whose film ran before the room was joined reaches the room', () => {
    const world = new World(), room = new Room(world);
    const a = client(world, room);
    // The film was playing already: its "playing" came before anybody listened.
    room.start(); a.sync.setRoom({media: room.media, playback: room.playback});
    a.player.lastAdvance = world.time;
    world.run(500); a.sync.attach('item1');
    world.run(6000);
    assert.equal(a.player.paused, false);
    a.sync.expect.pause = 0; a.sync.local.paused = null;
    a.player.paused = true; a.sync.onPaused();
    world.run(100);
    assert.deepEqual(room.commands.map(c => c.type), ['pause']);
});

test('a user play starts everyone together from the paused position', () => {
    const world = new World(), room = new Room(world);
    room.playback = {...room.playback, revision: 2, state: 'paused', positionMs: 60000};
    const a = client(world, room, {latency: 10}), b = client(world, room, {id: 'b', latency: 60, skewMs: 999});
    for (const c of [a, b]) {
        c.player.paused = true; c.player.pos = 60000;
        c.sync.setRoom({media: room.media, playback: room.playback}); c.sync.attach('item1');
        c.sync.onPaused(); c.sync.onPosition(60000);
    }
    world.run(3000);
    a.player.play();
    world.run(6000);
    assert.deepEqual(room.commands.map(c => c.client + ':' + c.type), ['a:play']);
    assert.ok(Math.abs(a.player.pos - b.player.pos) < 40, 'members start together: ' + (a.player.pos - b.player.pos));
    assert.ok(Math.abs(drift(a, room)) < 40);
});

test('a user seek sends one command, then the room waits until everyone is ready', () => {
    const world = new World(), room = new Room(world);
    room.playback = {...room.playback, revision: 3, state: 'playing', positionMs: 0, serverTime: room.now()};
    const a = client(world, room), b = client(world, room, {id: 'b', latency: 35, player: {seekMs: 1200}});
    for (const c of [a, b]) { c.sync.onPlaying(); c.sync.setRoom({media: room.media, playback: room.playback}); c.sync.attach("item1"); }
    world.run(5000);
    a.player.seek(300000);
    world.run(10000);
    assert.deepEqual(room.commands.map(c => c.client + ':' + c.type), ['a:seek']);
    assert.equal(room.playback.state, 'playing');
    assert.ok(Math.abs(a.player.pos - b.player.pos) < 40, 'both resume together: ' + (a.player.pos - b.player.pos));
    assert.ok(a.player.pos > 300000 && a.player.pos < 310000);
    assert.ok(b.reports.includes('ready'));
});

test('a rejected command returns the member to the room state', async () => {
    const world = new World(), room = new Room(world);
    room.playback = {...room.playback, revision: 3, state: 'playing', positionMs: 0, serverTime: room.now()};
    const a = client(world, room);
    room.clientRevision = () => 1;
    a.sync.onPlaying();
    a.sync.setRoom({media: room.media, playback: room.playback});
    a.sync.attach('item1');
    world.run(4000);
    let rejected = null;
    a.sync.onCommandError = (type, error) => { rejected = type + ':' + error.code; };
    a.player.pause();
    world.run(100);
    await new Promise(resolve => setImmediate(resolve));
    world.run(6000);
    assert.equal(rejected, 'pause:STALE_REVISION');
    assert.equal(a.player.paused, false, 'local pause is reverted to the playing room');
    assert.ok(Math.abs(drift(a, room)) < 60, "drift " + drift(a, room) + " " + a.player.log.join(","));
});

test('backgrounding on Android reports away instead of pausing the room', () => {
    const world = new World(), room = new Room(world);
    room.playback = {...room.playback, revision: 3, state: 'playing', positionMs: 0, serverTime: room.now()};
    const a = client(world, room);
    a.sync.onPlaying();
    a.sync.setRoom({media: room.media, playback: room.playback});
    a.sync.attach('item1');
    world.run(4000);
    a.sync.suspend(true);
    a.player.pause();
    world.run(10000);
    assert.deepEqual(room.commands, []);
    assert.equal(a.sync.status(), 'away');
    a.sync.suspend(false);
    world.run(8000);
    assert.equal(a.player.paused, false);
    assert.ok(Math.abs(drift(a, room)) < 50, 'follows again after returning: ' + drift(a, room));
});

test('a stalled player reports buffering, and a detached player reports away', () => {
    const world = new World(), room = new Room(world);
    room.playback = {...room.playback, revision: 3, state: 'playing', positionMs: 0, serverTime: room.now()};
    const a = client(world, room);
    a.sync.onPlaying();
    a.sync.setRoom({media: room.media, playback: room.playback});
    a.sync.attach('item1');
    world.run(4000);
    a.player.stalled = true;
    world.run(1200);
    assert.equal(a.sync.status(), 'buffering');
    a.player.stalled = false;
    a.sync.detach();
    assert.equal(a.sync.status(), 'away');
    assert.equal(a.reports.at(-1), 'away');
});

test('a start fired slightly early is not undone before the room time', () => {
    const world = new World(), room = new Room(world);
    room.playback = {...room.playback, revision: 2, state: 'paused', positionMs: 30000};
    const a = client(world, room, {player: {playMs: 3, reportOnPlay: true}});
    a.player.paused = true; a.player.pos = 30000;
    a.sync.setRoom({media: room.media, playback: room.playback}); a.sync.attach('item1');
    a.sync.onPaused(); a.sync.onPosition(30000);
    world.run(3000);
    const before = a.player.log.length;
    room.start();
    world.run(4000);
    const after = a.player.log.slice(before);
    assert.deepEqual(after.filter(x => x === 'play' || x === 'pause' || x === 'seek'), ['play'], 'one play and nothing undoing it: ' + after.join(','));
    assert.ok(Math.abs(drift(a, room)) < 40, 'drift ' + drift(a, room));
});

test('members paused a frame or two apart shift their start instead of seeking', () => {
    const world = new World(), room = new Room(world);
    room.playback = {...room.playback, revision: 2, state: 'waiting', positionMs: 60000, waiting: {memberIds: ['a', 'b'], deadline: 0, resumeTo: 'playing'}};
    room.ready = new Set();
    const a = client(world, room, {latency: 10}), b = client(world, room, {id: 'b', latency: 50, skewMs: 4321});
    for (const [c, pos] of [[a, 60083], [b, 59958]]) {
        c.player.paused = true; c.player.pos = pos;
        c.sync.setRoom({media: room.media, playback: room.playback}); c.sync.attach('item1');
        c.sync.onPaused(); c.sync.onPosition(pos);
    }
    // Both report ready; the room then starts by itself.
    world.run(4500);
    assert.equal(room.playback.state, 'playing');
    assert.ok([a, b].every(c => c.player.log.every(x => x !== 'seek')), 'a start shift instead of a seek');
    assert.ok(Math.abs(a.player.pos - b.player.pos) < 10, 'same frame at the same time: ' + (a.player.pos - b.player.pos));
    assert.ok(Math.abs(drift(a, room)) < 40 && Math.abs(drift(b, room)) < 40, "drift " + [drift(a, room), drift(b, room)]);
});

test('noisy position reports do not make the speed hunt', () => {
    const world = new World(), room = new Room(world);
    room.playback = {...room.playback, revision: 3, state: 'playing', positionMs: 0, serverTime: room.now()};
    const a = client(world, room, {player: {noiseMs: 50, seed: 7}}), b = client(world, room, {id: 'b', latency: 30, player: {noiseMs: 50, seed: 99}});
    for (const c of [a, b]) { c.sync.onPlaying(); c.sync.setRoom({media: room.media, playback: room.playback}); c.sync.attach('item1'); }
    world.run(5000);
    const rates = c => c.player.log.filter(x => x.startsWith('rate:') && x !== 'rate:1000').length;
    const before = [rates(a), rates(b)];
    let worst = 0;
    for (let i = 0; i < 60; i++) { world.run(1000); worst = Math.max(worst, Math.abs(a.player.pos - b.player.pos)); }
    assert.ok(rates(a) - before[0] <= 2 && rates(b) - before[1] <= 2, 'speed changes in a minute: ' + [rates(a) - before[0], rates(b) - before[1]]);
    assert.ok(worst < 40, 'members stay together: ' + worst.toFixed(1));
});

test('a steady playback-speed skew is corrected now and then, not continuously', () => {
    const world = new World(), room = new Room(world);
    room.playback = {...room.playback, revision: 3, state: 'playing', positionMs: 0, serverTime: room.now()};
    // display-resample plays 23.976 fps material about 0.1% fast.
    const a = client(world, room, {player: {noiseMs: 20, startRate: 1.001}});
    const setRate = a.player.setRate.bind(a.player);
    a.player.setRate = rate => { setRate(rate); a.player.rate *= 1.001; };
    a.sync.onPlaying(); a.sync.setRoom({media: room.media, playback: room.playback}); a.sync.attach('item1');
    let worst = 0;
    for (let i = 0; i < 120; i++) { world.run(1000); if (i > 5) worst = Math.max(worst, Math.abs(drift(a, room))); }
    const changes = a.player.log.filter(x => x.startsWith('rate:')).length;
    assert.ok(worst < 75, 'worst drift ' + worst.toFixed(1));
    assert.ok(changes <= 16, 'speed changes in two minutes: ' + changes);
});

test('a late joiner that loaded ahead of the room waits there without seeking', () => {
    const world = new World(), room = new Room(world);
    room.playback = {...room.playback, revision: 9, state: 'playing', positionMs: 600000, serverTime: room.now()};
    world.run(10000);
    // Loaded stopped about 2 s ahead of where the room is now.
    const b = client(world, room, {latency: 25, skewMs: 777});
    b.player.paused = true; b.player.pos = Math.round(room.expected() + 2000);
    b.sync.setRoom({media: room.media, playback: room.playback}); b.sync.attach('item1');
    b.sync.onPaused(); b.sync.onPosition(b.player.pos);
    world.run(1000);
    assert.ok(b.player.paused, 'still waiting for the room');
    world.run(3000);
    assert.equal(b.player.paused, false);
    assert.ok(b.player.log.every(x => x !== 'seek'), b.player.log.join(','));
    assert.ok(Math.abs(drift(b, room)) < 40, 'drift ' + drift(b, room));
    assert.deepEqual(room.commands, []);
});

// Measured on a Mac with RIFE on (2026-11-15): mpv reported the seek target at
// once, then needed 0.2-3.3 s to decode from the keyframe before it. Holds were
// released against the reported position, started late, and were repeated up to
// eight times in a row; the stall was reported as buffering, which paused the
// whole room.
const playingRoom = (world, room, options) => {
    room.playback = {...room.playback, revision: 3, state: 'playing', positionMs: 0, serverTime: room.now()};
    const entry = client(world, room, options);
    entry.sync.onPlaying(); entry.sync.setRoom({media: room.media, playback: room.playback}); entry.sync.attach('item1');
    return entry;
};

test('with frame interpolation a seek that takes seconds to decode ends in one hold, not a chain', () => {
    const world = new World(), room = new Room(world);
    const decode = [3100, 2100, 200];
    const a = playingRoom(world, room, {rateCorrection: false,
        player: {seekMs: 30, restartSignal: true, restartMs: n => decode[Math.min(n, decode.length - 1)]}});
    world.run(3000);
    fallBehind(a, world, 1500);
    const before = a.player.log.length, reports = a.reports.length;
    world.run(20000);
    const after = a.player.log.slice(before);
    assert.equal(after.filter(x => x === 'play').length, 1, 'one resume: ' + after.join(','));
    assert.equal(after.filter(x => x === 'pause').length, 1, 'one pause: ' + after.join(','));
    assert.equal(a.player.paused, false);
    assert.ok(Math.abs(drift(a, room)) < 50, 'drift ' + drift(a, room));
    assert.ok(!a.reports.slice(reports).includes('buffering'), 'the hold is never reported as buffering');
    assert.deepEqual(room.commands, []);
});

test('with frame interpolation a player that runs fast stops for a moment instead of seeking', () => {
    const world = new World(), room = new Room(world);
    // display-resample on a 120 Hz panel plays 23.976 fps material 0.1% fast:
    // 300 ms ahead of the room every five minutes.
    const a = playingRoom(world, room, {rateCorrection: false,
        player: {noiseMs: 20, seekMs: 30, restartSignal: true, restartMs: 2500}});
    const setRate = a.player.setRate.bind(a.player);
    a.player.setRate = rate => { setRate(rate); a.player.rate *= 1.001; };
    a.player.rate = 1.001;
    let worst = 0, stopped = 0, longest = 0;
    for (let i = 0; i < 15 * 60 * 50; i++) {
        world.run(20);
        if (i > 250) worst = Math.max(worst, Math.abs(drift(a, room)));
        stopped = a.player.paused ? stopped + 20 : 0;
        longest = Math.max(longest, stopped);
    }
    const pauses = a.player.log.filter(x => x === 'pause').length;
    assert.ok(a.player.log.every(x => x !== 'seek'), 'no seek: ' + a.player.log.join(','));
    assert.ok(pauses >= 2 && pauses <= 4, 'stops in fifteen minutes: ' + pauses);
    assert.ok(longest <= 500, 'longest stop ' + longest + ' ms');
    assert.ok(worst < 400, 'worst drift ' + worst.toFixed(1));
    assert.ok(!a.reports.includes('buffering'));
    assert.deepEqual(room.commands, []);
});

test('a room seek resumes only once a slow member has decoded its frame', () => {
    const world = new World(), room = new Room(world);
    const a = playingRoom(world, room, {});
    const b = client(world, room, {id: 'b', latency: 35, rateCorrection: false, player: {seekMs: 30, restartSignal: true, restartMs: 4000}});
    b.sync.onPlaying(); b.sync.setRoom({media: room.media, playback: room.playback}); b.sync.attach('item1');
    world.run(5000);
    const before = b.player.log.length;
    a.player.seek(300000);
    world.run(3000);
    assert.equal(room.playback.state, 'waiting', 'still waiting for the frame');
    world.run(9000);
    const after = b.player.log.slice(before);
    assert.equal(room.playback.state, 'playing');
    assert.deepEqual(after.filter(x => x === 'play' || x === 'seek'), ['seek', 'play'], after.join(','));
    assert.ok(Math.abs(a.player.pos - b.player.pos) < 40, 'both resume together: ' + (a.player.pos - b.player.pos));
});

test('seeks that never finish in time stop being retried and playback goes on', () => {
    const world = new World(), room = new Room(world);
    const a = playingRoom(world, room, {rateCorrection: false, player: {seekMs: 30, restartSignal: true, restartMs: 9000}});
    world.run(3000);
    fallBehind(a, world, 1500);
    const before = a.player.log.length;
    world.run(25000);
    const after = a.player.log.slice(before);
    assert.equal(a.player.paused, false, 'playing again: ' + after.join(','));
    assert.equal(after.filter(x => x === 'seek').length, 4, after.join(','));
    assert.equal(after.filter(x => x === 'play').length, 1, after.join(','));
    const position = a.player.pos;
    world.run(10000);
    assert.ok(a.player.pos - position > 9000, 'and left alone for a while');
});

test('a player that does not report its restarts is released on the position, as before', () => {
    const world = new World(), room = new Room(world);
    const a = playingRoom(world, room, {rateCorrection: false, player: {seekMs: 400}});
    world.run(3000);
    fallBehind(a, world, 1500);
    const before = a.player.log.length;
    world.run(8000);
    const after = a.player.log.slice(before);
    assert.deepEqual(after.filter(x => x === 'play' || x === 'seek' || x === 'pause'), ['pause', 'seek', 'play'], after.join(','));
    assert.ok(Math.abs(drift(a, room)) < 50, 'drift ' + drift(a, room));
});

test('a frame that arrives just after the room passed it is played, not sought again', () => {
    const world = new World(), room = new Room(world);
    // The first hold leads by 1.5 s; this frame takes 1.58 s.
    const a = playingRoom(world, room, {rateCorrection: false, player: {seekMs: 30, restartSignal: true, restartMs: 1580}});
    world.run(3000);
    fallBehind(a, world, 1500);
    const before = a.player.log.length;
    world.run(8000);
    const after = a.player.log.slice(before);
    assert.deepEqual(after.filter(x => x === 'play' || x === 'seek' || x === 'pause'), ['pause', 'seek', 'play'], after.join(','));
    assert.ok(Math.abs(drift(a, room)) < 200, 'drift ' + drift(a, room));
});

test('a room whose clock ran past the end of the film is not chased', () => {
    // Windows log of 2026-11-16: the room was 34 s past the end of a 1420 s
    // episode when a member entered. The player loaded on the end of the file
    // and was sent after the room six times in 23 s, each seek further out.
    const world = new World(), room = new Room(world, {runTimeMs: 1420000});
    room.playback = {...room.playback, revision: 9, state: 'playing', positionMs: 1415000, serverTime: room.now()};
    world.run(39000);
    const a = client(world, room, {rateCorrection: false, player: {seekMs: 30, restartSignal: true, restartMs: 400}});
    a.player.paused = true;
    a.player.pos = 1420000;
    a.sync.setRoom({media: room.media, playback: room.playback});
    a.sync.attach('item1');
    a.sync.onPaused();
    a.sync.onPosition(1420000);
    world.run(60000);
    assert.deepEqual(a.player.log.filter(x => x === 'seek' || x === 'play'), [], 'nothing is sought or started: ' + a.player.log.join(','));
    assert.equal(a.sync.target(), 1420000, 'the room is at the end, not past it');
    assert.equal(a.sync.status(), 'ended');
    assert.deepEqual(room.commands, []);
    assert.equal(a.logs.filter(line => line.includes('past the end')).length, 1, 'said once: ' + a.logs.join(' | '));
});

test('a member playing along reaches the end of the film without being stopped', () => {
    const world = new World(), room = new Room(world, {runTimeMs: 60000});
    const a = playingRoom(world, room, {rateCorrection: false, player: {noiseMs: 20, seekMs: 30, restartSignal: true, restartMs: 2500}});
    world.run(50000);
    const before = a.player.log.length;
    // The simulated file has no end: the player runs on past the room's.
    world.run(30000);
    assert.deepEqual(a.player.log.slice(before).filter(x => x === 'pause' || x === 'seek'), [], a.player.log.slice(before).join(','));
    assert.equal(a.player.paused, false);
    assert.deepEqual(room.commands, []);
});

test('the log says why a member was stopped, where it was sent and how that ended', () => {
    const world = new World(), room = new Room(world);
    const decode = [3100, 2100, 200];
    const a = playingRoom(world, room, {rateCorrection: false,
        player: {seekMs: 30, restartSignal: true, restartMs: n => decode[Math.min(n, decode.length - 1)]}});
    world.run(3000);
    fallBehind(a, world, 1500);
    const before = a.logs.length;
    world.run(20000);
    const lines = a.logs.slice(before);
    assert.match(lines[0], /^watch -1[3-6]\d\d ms off the room: seeks to \d+\.\d\d s, 1500 ms ahead$/, lines.join(' | '));
    assert.ok(lines.some(line => /^watch missed the room by \d+ ms: the frame was not there$/.test(line)), lines.join(' | '));
    assert.ok(lines.some(line => /^watch -?\d+ ms off the room: seeks to .*, 2250 ms ahead, try 2$/.test(line)), lines.join(' | '));
    assert.ok(lines.some(line => /^watch back with the room after \d+ ms$/.test(line)), lines.join(' | '));
    assert.deepEqual(lines.filter(line => line.startsWith('watch reports ')), ['watch reports loading', 'watch reports playing'], lines.join(' | '));

    // Ahead of the room, and speed corrections where they are allowed.
    const world2 = new World(), room2 = new Room(world2);
    const c = playingRoom(world2, room2, {rateCorrection: false, player: {seekMs: 30, restartSignal: true, restartMs: 300}});
    world2.run(3000);
    c.player.pos += 400;
    world2.run(5000);
    assert.ok(c.logs.some(line => /^watch \+\d+ ms off the room: waits in place$/.test(line)), c.logs.join(' | '));
    assert.ok(c.logs.some(line => /^watch back with the room after \d+ ms in place$/.test(line)), c.logs.join(' | '));
    const world3 = new World(), room3 = new Room(world3);
    const d = playingRoom(world3, room3, {});
    world3.run(3000);
    d.player.pos += 400;
    world3.run(20000);
    assert.ok(d.logs.some(line => /^watch speed 0\.\d+, \+\d+ ms off the room$/.test(line)), d.logs.join(' | '));
    assert.ok(d.logs.some(line => /^watch speed back to 1, [+-]?\d+ ms off the room$/.test(line)), d.logs.join(' | '));
    assert.deepEqual(d.logs.slice(0, 3), ['watch room rev 3: playing at 0.00 s', 'watch reports away', 'watch follows this item, speed correction on']);
});

// ---- seeks, offsets and waits with frame interpolation --------------------
const interpolating = (extra = {}) => ({rateCorrection: false,
    player: {seekMs: 30, restartSignal: true, restartMs: decodeRun(), keyframes: true, ...extra}});
const moves = (entry, from) => entry.player.log.slice(from).filter(x => !x.startsWith('rate:'));

test('with frame interpolation a member up to a second behind the room is left alone', () => {
    const world = new World(), room = new Room(world);
    const a = playingRoom(world, room, interpolating());
    world.run(3000);
    fallBehind(a, world, 800);
    const before = a.player.log.length;
    world.run(30000);
    assert.deepEqual(moves(a, before), [], 'every correction would stop the picture');
    assert.ok(drift(a, room) < -700 && drift(a, room) > -900, 'drift ' + drift(a, room));
    assert.deepEqual(a.notices, []);
    assert.deepEqual(room.commands, []);
});

test('with frame interpolation a member further behind goes to the next keyframe and waits there for the room', () => {
    const world = new World(), room = new Room(world);
    // Keyframes every 10 s. A seek to the millisecond a little ahead of the
    // room would decode for 4-5 s here, and be passed by the room meanwhile.
    const a = playingRoom(world, room, interpolating());
    world.run(3000);
    fallBehind(a, world, 1800);
    const before = a.player.log.length, reports = a.reports.length;
    world.run(15000);
    assert.deepEqual(moves(a, before), ['pause', 'key', 'play'], moves(a, before).join(','));
    assert.deepEqual(a.player.keys, [10000], 'the first keyframe ahead of the room');
    assert.ok(Math.abs(drift(a, room)) < 50, 'drift ' + drift(a, room));
    assert.ok(!a.reports.slice(reports).includes('buffering'), 'never reported as buffering');
    assert.deepEqual(a.notices.map(([kind]) => kind), ['jump', 'wait', 'synced']);
    assert.ok(a.notices[0][1].offsetMs < -1500 && a.notices[0][1].offsetMs > -2000, JSON.stringify(a.notices[0]));
    assert.ok(a.notices[1][1].waitMs > 4000 && a.notices[1][1].waitMs < 6000, JSON.stringify(a.notices[1]));
    assert.ok(a.logs.some(line => /^watch -1[5-9]\d\d ms off the room: seeks to the first keyframe from \d+\.\d\d s$/.test(line)), a.logs.join(' | '));
    assert.ok(a.logs.some(line => /^watch waits \d+ ms on the keyframe at 10\.00 s$/.test(line)), a.logs.join(' | '));
    assert.deepEqual(room.commands, []);
});

test('a keyframe the room has passed is followed by one further ahead, and playback goes on either way', () => {
    const world = new World(), room = new Room(world);
    // A keyframe every second, each fetched and decoded in 4 s.
    const a = playingRoom(world, room, interpolating({gopMs: 1000, keyMs: 4000}));
    world.run(3000);
    fallBehind(a, world, 2500);
    const before = a.player.log.length;
    world.run(40000);
    const after = moves(a, before);
    assert.equal(a.player.paused, false, after.join(','));
    assert.ok(a.player.keys.length >= 2 && a.player.keys.length <= 4, 'keyframes tried: ' + a.player.keys.join(','));
    assert.ok(a.player.keys.every((key, i) => i === 0 || key > a.player.keys[i - 1]), 'each one further ahead: ' + a.player.keys.join(','));
    assert.ok(!after.includes('seek'), 'never a seek to the millisecond: ' + after.join(','));
    assert.ok(drift(a, room) <= 50 && drift(a, room) >= -1000, 'with the room, or within the second that is left alone: ' + drift(a, room));
    assert.ok(a.logs.some(line => /^watch keyframe at \d+\.\d\d s came \d+ ms after the room$/.test(line)), a.logs.join(' | '));

    // A keyframe that never comes: after eight seconds the player goes on
    // from wherever the seek ends, and is left alone for a while.
    const world2 = new World(), room2 = new Room(world2);
    const b = playingRoom(world2, room2, interpolating({keyMs: 11000}));
    world2.run(3000);
    fallBehind(b, world2, 2500);
    world2.run(20000);
    assert.equal(b.player.paused, false);
    assert.deepEqual(b.player.log.filter(x => x === 'key' || x === 'seek'), ['key']);
    assert.ok(b.notices.some(([kind]) => kind === 'gaveup'), JSON.stringify(b.notices));
    const position = b.player.pos;
    world2.run(10000);
    assert.ok(b.player.pos - position > 9000, 'left alone afterwards');
});

test('a drag on the timeline is one seek for the room, to a keyframe that every member reaches at once', () => {
    const world = new World(), room = new Room(world);
    const a = playingRoom(world, room, {...interpolating(), id: 'a'}), b = playingRoom(world, room, {...interpolating(), id: 'b', latency: 40});
    world.run(5000);
    // Seven seeks in 0.7 s, the last to 47.3 s. In a room the timeline seeks
    // to keyframes and does not pause the player.
    for (let i = 0; i < 7; i++) { a.player.userSeek(20000 + i * 4550, true); world.run(100); }
    world.run(850);
    assert.equal(a.sync.status(), 'ready', 'stopped for the seek, waiting for the others');
    assert.equal(a.player.paused, true);
    world.run(12000);
    assert.deepEqual(room.commands.map(c => c.client + ':' + c.type), ['a:seek'], 'one seek, no pause and no play around it');
    assert.equal(room.commands[0].fields.positionMs, 40150, 'the keyframe before it, and far enough past it for a cheap seek');
    assert.equal(a.player.paused, false);
    assert.equal(b.player.paused, false);
    assert.ok(Math.abs(drift(a, room)) < 60 && Math.abs(drift(b, room)) < 60, 'drift ' + drift(a, room) + ' / ' + drift(b, room));
    // Just past a keyframe the other member's seek to the millisecond decodes
    // a few frames: 0.4 s here, against 6.5 s for 47.3 s. The member that
    // sought stays on the keyframe and starts 150 ms before the room.
    assert.deepEqual(b.player.log.filter(x => x === 'seek' || x === 'key'), ['seek']);
    assert.deepEqual(a.player.log.filter(x => x === 'seek' || x === 'key'), ['key'], 'no second seek for the member that sought');
    assert.deepEqual(a.notices.map(([kind]) => kind), ['seeking']);
    assert.ok(a.logs.includes('watch user seeks') && a.logs.filter(line => line === 'watch user seek').length === 1, a.logs.join(' | '));

    // A seek to the millisecond from elsewhere (the web page, a script) is
    // taken to the keyframe before it as well; so is one in a paused room,
    // which stays paused.
    const commands = room.commands.length;
    a.player.pause();
    world.run(1000);
    a.player.userSeek(123456, false);
    world.run(9000);
    assert.deepEqual(room.commands.slice(commands).map(c => c.type), ['pause', 'seek']);
    assert.equal(room.commands.at(-1).fields.positionMs, 120150);
    assert.equal(room.playback.state, 'paused');
    assert.ok(Math.abs(b.player.pos - 120150) < 60 && b.player.paused, 'the other member is there too: ' + b.player.pos);
});

test('without keyframe seeks a run of seeks is still one seek for the room', () => {
    const world = new World(), room = new Room(world);
    const a = playingRoom(world, room, {id: 'a'}), b = playingRoom(world, room, {id: 'b'});
    world.run(5000);
    for (let i = 0; i < 4; i++) { a.player.userSeek(60000 + i * 5000, false); world.run(150); }
    world.run(8000);
    assert.deepEqual(room.commands.map(c => c.type), ['seek']);
    assert.equal(room.commands[0].fields.positionMs, 75000, 'where the last one went');
    assert.ok(Math.abs(drift(a, room)) < 60 && Math.abs(drift(b, room)) < 60, 'drift ' + drift(a, room) + ' / ' + drift(b, room));
});

test('a wait for somebody else\'s buffering leaves a member with frame interpolation on its frame', () => {
    const world = new World(), room = new Room(world);
    const a = playingRoom(world, room, interpolating());
    world.run(20000);
    // Another member stalled: the room goes back 1.8 s to where it stopped
    // and waits for everyone. This member has seen those 1.8 s.
    room.wait(room.expected() - 1800, 'buffer');
    world.run(400);
    assert.equal(a.sync.status(), 'ready', 'ready without a seek');
    world.run(8000);
    assert.deepEqual(a.player.log.filter(x => x === 'seek' || x === 'key'), [], 'no seek at all');
    assert.equal(a.player.paused, false);
    assert.ok(Math.abs(drift(a, room)) < 50, 'starts when the room reaches its frame: ' + drift(a, room));

    // A seek by somebody is followed to the frame, also backwards.
    room.wait(room.expected() - 1800, 'seek');
    world.run(12000);
    assert.deepEqual(a.player.log.filter(x => x === 'seek' || x === 'key'), ['seek']);
    assert.ok(Math.abs(drift(a, room)) < 50, 'drift ' + drift(a, room));

    // Without frame interpolation a seek is cheap, and the member goes back
    // to the room's frame as before.
    const world2 = new World(), room2 = new Room(world2);
    const b = playingRoom(world2, room2, {});
    world2.run(20000);
    room2.wait(room2.expected() - 1800, 'buffer');
    world2.run(8000);
    assert.deepEqual(b.player.log.filter(x => x === 'seek'), ['seek']);
    assert.ok(Math.abs(drift(b, room2)) < 50, 'drift ' + drift(b, room2));
});

test('with speed correction a member is told from a second off, and is sought only past three', () => {
    const world = new World(), room = new Room(world);
    const a = playingRoom(world, room, {});
    world.run(3000);
    fallBehind(a, world, 2500);
    const before = a.player.log.length;
    world.run(70000);
    assert.deepEqual(a.player.log.slice(before).filter(x => x === 'pause' || x === 'seek'), [], 'closed by speed alone');
    assert.ok(Math.abs(drift(a, room)) < 50, 'drift ' + drift(a, room));
    assert.deepEqual(a.notices.map(([kind]) => kind), ['catching', 'synced']);
    assert.ok(a.notices[0][1].offsetMs <= -1000, JSON.stringify(a.notices[0]));

    fallBehind(a, world, 3600);
    const later = a.player.log.length;
    world.run(12000);
    assert.deepEqual(a.player.log.slice(later).filter(x => x === 'pause' || x === 'seek' || x === 'play'), ['pause', 'seek', 'play']);
    assert.ok(Math.abs(drift(a, room)) < 50, 'drift ' + drift(a, room));
    assert.deepEqual(a.notices.slice(2).map(([kind]) => kind), ['jump', 'synced']);

    // Half a second off is corrected without a word.
    const world2 = new World(), room2 = new Room(world2);
    const b = playingRoom(world2, room2, {});
    world2.run(3000);
    fallBehind(b, world2, 500);
    world2.run(30000);
    assert.ok(Math.abs(drift(b, room2)) < 50, 'drift ' + drift(b, room2));
    assert.deepEqual(b.notices, []);
});

test('a member on the phone is neither slow nor behind: it is asked again quietly and is back soon after the call', () => {
    for (const options of [{}, interpolating({gopMs: 2000})]) {
        const world = new World(), room = new Room(world);
        const a = playingRoom(world, room, options), b = playingRoom(world, room, {id: 'b'});
        world.run(20000);
        const said = a.notices.length;
        // The call takes the sound: the player stops by itself, which stops the room, and the others go on without this one.
        a.player.refuses = true; a.player.pause(); world.run(2000);
        room.start(); world.run(1000);
        const asked = a.player.log.length;
        world.run(120000);
        const plays = a.player.log.slice(asked).filter(x => x === 'play').length;
        assert.ok(plays >= 10 && plays <= 13, 'asked ' + plays + ' times in two minutes');
        assert.ok(!a.player.log.slice(asked).some(x => x === 'seek' || x === 'key'), 'the picture stays: ' + a.player.log.slice(asked).join(','));
        assert.ok(a.notices.length - said <= 1, JSON.stringify(a.notices.slice(said)));
        assert.equal(a.status, 'loading', 'nobody waits for it');
        assert.equal(b.player.paused, false);
        a.player.refuses = false; world.run(20000);
        assert.ok(!a.player.paused && Math.abs(drift(a, room)) < 1000, 'back with the room: ' + drift(a, room));
        const kinds = a.notices.slice(said).map(([kind]) => kind);
        assert.ok(!kinds.includes('slow') && !kinds.includes('gaveup'), kinds.join(','));
        // Afterwards it counts as before.
        assert.equal(a.sync.refused, 0);
    }
});

test('the room pauses while a member is on the phone: its player is told, and does not start the room after the call', () => {
    const world = new World(), room = new Room(world);
    const a = playingRoom(world, room), b = playingRoom(world, room, {id: 'b'});
    world.run(5000);
    // The phone's player goes on by itself after the call, unless it is told to pause meanwhile.
    let goesOn = false;
    const pause = a.player.pause.bind(a.player);
    a.player.pause = () => { goesOn = false; pause(); };
    a.player.refuses = goesOn = true; pause(); world.run(2000);
    room.start(); world.run(8000);
    assert.ok(a.sync.refused && goesOn);
    b.player.pause(); world.run(3000);
    assert.equal(room.playback.state, 'paused');
    const told = a.player.log.length;
    world.run(30000);
    assert.deepEqual([goesOn, a.sync.refused], [false, 0]);
    assert.ok(a.player.log.slice(told).every(x => x !== 'pause'), 'told once: ' + a.player.log.slice(told).join(','));
    a.player.refuses = false;
    if (goesOn) a.player.play();
    world.run(20000);
    assert.equal(room.playback.state, 'paused');
    assert.ok(a.player.paused && b.player.paused);
    // The viewer may still play for the room.
    a.player.play(); world.run(5000);
    assert.equal(room.playback.state, 'playing');
});

test('a film the room left during a call is asked for as seldom as before', () => {
    const world = new World(), room = new Room(world), a = playingRoom(world, room); playingRoom(world, room, {id: 'b'});
    world.run(5000);
    a.player.refuses = true; a.player.pause(); world.run(2000);
    room.start(); world.run(5000);
    a.sync.clearRoom();
    const asked = a.player.log.length;
    world.run(60000);
    const plays = a.player.log.slice(asked).filter(x => x === 'play').length;
    assert.ok(plays >= 5 && plays <= 7, 'asked ' + plays + ' times in a minute');
});

test('what happens in the room during a call does not keep the film from going on after it', () => {
    const seek = (a, b) => b.sync.userSeek ? b.sync.userSeek(60000) : b.player.userSeek(60000, false);
    const pauses = (a, b, world) => { b.player.pause(); world.run(3000); b.player.play(); };
    for (const [name, happens, within] of [['nothing', () => {}, 1000], ['a seek', seek, 1000], ['a pause', pauses, 11000]]) for (const ends of [false, true]) {
        const world = new World(), room = new Room(world), a = playingRoom(world, room), b = playingRoom(world, room, {id: 'b'});
        world.run(5000);
        // The phone's player goes on by itself after the call, unless it is told to pause meanwhile.
        let goesOn = false;
        const pause = a.player.pause.bind(a.player);
        a.player.pause = () => { goesOn = false; pause(); };
        a.player.refuses = goesOn = true; pause(); world.run(2000);
        room.start(); world.run(5000);
        happens(a, b, world); world.run(20000);
        assert.equal(room.playback.state, 'playing', name);
        if (ends) { a.sync.clearRoom(); world.run(3000); }
        assert.equal(a.player.paused, true);
        a.player.refuses = false;
        if (goesOn) a.player.play();
        world.run(within);
        assert.equal(a.player.paused, false, name + (ends ? ', and the room ends' : ''));
        // The viewer's own pause counts afterwards.
        if (ends) { pause(); world.run(1000); a.sync.suspend(true); a.sync.suspend(false); world.run(15000); assert.equal(a.player.paused, true); }
    }
});

test('the end of a room leaves the speed of a film that is not the room\'s', () => {
    const world = new World(), room = new Room(world), a = playingRoom(world, room);
    world.run(3000);
    a.sync.setRate(975);
    a.sync.detach();
    const rates = [];
    a.player.setRate = rate => rates.push(rate);
    a.sync.clearRoom();
    assert.deepEqual(rates, []);
    a.sync.attach('film');
    a.sync.setRate(975);
    a.sync.clearRoom();
    assert.deepEqual(rates, [1000, 975, 1000]);
});

test('a player that cannot keep the room\'s speed is moved three times, then left to play behind', () => {
    const world = new World(), room = new Room(world);
    const a = playingRoom(world, room, interpolating({gopMs: 2000}));
    // Frame interpolation on a busy GPU: three quarters of real time.
    const setRate = a.player.setRate.bind(a.player);
    a.player.setRate = rate => { setRate(rate); a.player.rate *= 0.75; };
    a.player.rate = 0.75;
    world.run(40000);
    assert.equal(a.player.keys.length, 3, 'moved onto the room three times: ' + a.player.keys.join(','));
    assert.deepEqual(a.notices.map(([kind]) => kind).filter(kind => kind === 'slow'), ['slow'], JSON.stringify(a.notices.map(([kind]) => kind)));
    assert.equal(a.player.paused, false, 'and plays on');
    world.run(40000);
    assert.equal(a.player.keys.length, 3, 'left alone for a minute');
    assert.ok(a.logs.some(line => /not keeping time, plays behind the room for 60 s$/.test(line)), a.logs.join(' | '));
    world.run(15000);
    assert.ok(a.player.keys.length > 3, 'then tried again');
});

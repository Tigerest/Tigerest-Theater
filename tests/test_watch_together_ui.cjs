// Watch-together room page and playback wiring in the real web engine. The
// watch service, socket, Emby client and player bridge are in-page fixtures;
// no account or network service is used.
const assert = require('node:assert/strict'), path = require('node:path');
const withBrowser = require('./community_browser.cjs');
const version = require('node:fs').readFileSync(path.join(__dirname, '../VERSION'), 'utf8').trim();
const files = ['watchTogetherClient', 'watchTogetherSync', 'watchTogether'];
const routes = Object.fromEntries(files.map(f => ['/' + f + '.js', {path: path.join(__dirname, '../native/' + f + '.js')}]));
// Emby's item page button bar, as in its item.html.
const itemView = '<div class="itemView"><div class="mainDetailButtons"><button class="btnResume hide raised detailButton">继续播放</button>' +
    '<button class="btnPlay btnMainPlay raised detailButton">播放</button><button class="btnPlayTrailer btnPlayTrailer-main raised detailButton">预告片</button>' +
    '<button class="btnSyncDownload hide fab detailButton">下载</button>' +
    '<button class="btnPlaystate fab detailButton">已播放</button><button class="btnMoreCommands fab detailButton">更多</button></div></div>';
routes['/'] = {type: 'text/html', body: '<html><meta charset="utf-8"><div class="headerRight"><button id="tigerest-message-entry">消息</button></div>' + itemView +
    files.map(f => '<script src="/' + f + '.js"></script>').join('') + '</html>'};

const fixture = `(() => {
    window.log = {fetch: [], sent: [], player: [], plays: []};
    window.serverLog = [];
    window.jmpInfo = {version: '${version}', settings: {appearance: {motion: 'off'}}};
    log.errors = [];
    const report = console.error.bind(console);
    console.error = (...args) => { log.errors.push(args.map(x => x?.stack || String(x)).join(' ')); report(...args); };
    window.addEventListener('error', event => log.errors.push(String(event.error?.stack || event.message)));
    window.addEventListener('unhandledrejection', event => log.errors.push(String(event.reason?.stack || event.reason)));
    const signal = () => { const set = new Set(); return {connect: f => set.add(f), disconnect: f => set.delete(f), emit: (...a) => set.forEach(f => f(...a))}; };
    const player = window.api = {player: {}};
    for (const name of ['playing', 'paused', 'positionUpdate', 'finished', 'canceled', 'playbackRateChanged', 'keyframeSeekLanded', 'pictureInPictureChanged', 'foregrounded']) api.player[name] = signal();
    for (const name of ['pause', 'play', 'seekTo', 'seekToKeyframe', 'setPlaybackRate', 'showOsdText', 'setRoomTimeline']) api.player[name] = (...args) => log.player.push(name + ':' + args.join(','));
    const episodes = [1, 2, 3].map(n => ({Id: 'ep' + n, Type: 'Episode', Name: '第 ' + n + ' 集', IndexNumber: n, ParentIndexNumber: 1, SeriesId: 'series', SeasonId: 'season1',
        SeriesName: '兽王武神', MediaSources: [{Id: 'src-ep' + n, Name: '1080p'}], UserData: {PlaybackPositionTicks: 0}}));
    window.emby = {serverId: () => '62526c3bf747439c99327ddec5fed4a8', getCurrentUserId: () => 'u1', accessToken: () => 'fixture-token',
        serverAddress: () => 'http://192.168.5.150:8095',
        // A 1x1 image tagged with the request, so the page keeps it.
        getImageUrl: (id, options) => 'data:image/gif;base64,R0lGODlhAQABAIAAAP///wAAACH5BAEAAAAALAAAAAABAAEAAAICRAEAOw==#' + id + '/' + options.type,
        getItem: async (user, id) => episodes.find(e => e.Id === id) || {Id: id, Type: 'Series', Name: '兽王武神'},
        getSeasons: async () => ({Items: [{Id: 'season1', Name: '第 1 季', IndexNumber: 1}]}),
        getEpisodes: async () => ({Items: episodes}), getItems: async () => ({Items: []}),
        getResumableItems: async () => ({Items: [{...episodes[2], UserData: {PlaybackPositionTicks: 6000000000, PlayedPercentage: 40}}, {Id: 'tv1', Type: 'TvChannel', Name: '频道'}]}),
        getLatestItems: async () => [{Id: 'series', Type: 'Series', Name: '兽王武神', ProductionYear: 2024, ImageTags: {Primary: 'p1', Thumb: 't1'}},
            {Id: 'long', Type: 'Movie', Name: '「凭你也想讨伐魔王？」被勇者小队逐出队伍，只好在王都自在过活', ProductionYear: 2026}]};
    const handlers = new Map();
    window.events = {on: (target, name, f) => handlers.set(name, f), trigger: (name, ...a) => handlers.get(name)?.({}, ...a)};
    window.current = null;
    window.playbackManager = {play: options => { log.plays.push(options); return Promise.resolve(); },
        getCurrentPlayer: () => window.current ? {} : null, isPlaying: () => Boolean(window.current),
        currentItem: () => window.current, currentMediaSource: () => ({Id: 'src-' + window.current?.Id})};
    const snapshot = {roomId: '7e47169f-0801-48bf-9d0a-b113488376ad', code: '7KQ2MZ', capacity: 4, ownerMemberId: 'm1', pendingChange: null,
        media: {itemId: 'ep2', mediaSourceId: 'src-ep2', type: 'Episode', title: '第 2 集', seriesName: '兽王武神', seasonNumber: 1, episodeNumber: 2, runTimeMs: 1440000},
        playback: {revision: 1, state: 'paused', positionMs: 0, serverTime: 1000, rate: 1, waiting: null, lastAction: {type: 'create', memberId: 'm1'}},
        members: [{memberId: 'm1', authorId: 'a1', name: '大河', avatarPath: null, role: 'owner', platform: 'Windows', connection: 'online', status: 'away', lagging: false}]};
    window.snapshot = snapshot;
    const reply = (status, body) => new Response(JSON.stringify(body), {status, headers: {'Content-Type': 'application/json'}});
    window.fetch = async (url, options) => {
        const call = {url, method: options.method, body: options.body ? JSON.parse(options.body) : null, token: options.headers['X-Emby-Token'],
            client: Object.fromEntries(Object.entries(options.headers).filter(([name]) => name.startsWith('X-Tigerest-Client-')))};
        log.fetch.push(call);
        const p = new URL(url).pathname.replace('/watch/v1', '');
        if (p === '/health') return reply(200, {data: {status: 'ok', enabled: true, protocol: 1}});
        if (p === '/me') return reply(200, {data: {author: {id: 'a1', name: '大河'}, capacity: 20, activeRoom: null, features: ['sync']}});
        if (p === '/rooms/join') return reply(404, {error: {code: 'ROOM_NOT_FOUND', message: 'ROOM_NOT_FOUND'}});
        if (p === '/rooms') return reply(201, {data: {room: snapshot, ticket: 'ticket-1', ticketExpiresAt: '2099-01-01T00:00:00Z', replayed: false}});
        if (p.endsWith('/leave')) return reply(200, {data: {left: true}});
        return reply(404, {error: {code: 'NOT_FOUND', message: 'NOT_FOUND'}});
    };
    window.sockets = [];
    window.WebSocket = class { constructor(url) { this.url = url; this.readyState = 0; sockets.push(this); setTimeout(() => { this.readyState = 1; this.onopen?.(); }, 0); }
        send(text) { log.sent.push(JSON.parse(text)); } close() { this.readyState = 3; }
        deliver(data) { this.onmessage?.({data: JSON.stringify(data)}); } };
    // Server timeline = page clock + 1e6.
    window.serve = () => {
        const socket = sockets.at(-1);
        for (const message of log.sent.splice(0)) {
            if (message.type === 'ping') socket.deliver({type: 'pong', id: message.id, t0: message.t0, serverReceive: message.t0 + 1e6, serverSend: message.t0 + 1e6});
            else serverLog.push(message);
        }
    };
    window.serverPump = setInterval(serve, 20);
    window.plugin = new _watchTogetherPlugin({connectionManager: {currentApiClient: () => emby}, events, playbackManager, appRouter: {}});
})()`;

withBrowser(routes, async ({evaluate, call}) => {
    const wait = async (expression, label = expression) => {
        for (let i = 0; i < 100; i++) { if (await evaluate(expression)) return; await new Promise(r => setTimeout(r, 50)); }
        throw Error('Timed out: ' + label + ' | page: ' + await evaluate(`(document.querySelector('#tigerest-watch')?.textContent || '').slice(0, 300) + ' | ' + JSON.stringify(log.fetch.map(c => c.method + ' ' + c.url)).slice(-400) + ' | errors: ' + log.errors.join(' // ').slice(0, 1200)`));
    };
    const click = text => evaluate(`Array.from(document.querySelectorAll('#tigerest-watch button')).find(b => b.textContent === ${JSON.stringify(text)}).click()`);
    await evaluate(fixture);
    await wait(`!!document.querySelector('#tigerest-watch-entry')`);
    assert.equal(await evaluate(`document.querySelector('#tigerest-watch-entry').nextElementSibling.id`), 'tigerest-message-entry', 'entry sits left of 消息');
    assert.equal(await evaluate(`log.fetch[0].url`), 'http://192.168.5.150:18443/watch/v1/health');

    await evaluate(`document.querySelector('#tigerest-watch-entry').click()`);
    await wait(`!!document.querySelector('#tigerest-watch[open]')`);
    assert.match(await evaluate(`document.querySelector('#tigerest-watch').textContent`), /选择影片并创建[\s\S]*加入房间/);
    assert.match(await evaluate(`document.querySelector('#tigerest-watch').textContent`), /最多 20 人/, 'capacity comes from /me');
    await evaluate(`{ const input = document.querySelector('.tw-code-input'); input.value = 'abc'; input.dispatchEvent(new Event('input')); input.form.requestSubmit(); }`);
    assert.match(await evaluate(`document.querySelector('#tigerest-watch .tw-status').textContent`), /6 位/);
    await evaluate(`{ const input = document.querySelector('.tw-code-input'); input.value = '7kq2mz'; input.dispatchEvent(new Event('input')); input.form.requestSubmit(); }`);
    await wait(`document.querySelector('#tigerest-watch .tw-status').textContent.includes('房间码无效')`);
    assert.deepEqual(JSON.parse(await evaluate(`JSON.stringify(log.fetch.find(c => c.url.endsWith('/rooms/join')).body)`)).code, '7KQ2MZ');

    // From the header the picker starts on suggestion rows.
    await evaluate(`history.replaceState(null, '', '#!/item?id=ep2&serverId=x'); document.querySelector('.tw-primary').click()`);
    await wait(`document.querySelectorAll('#tigerest-watch .tw-shelf:not([hidden])').length === 3`, 'suggestion rows');
    const shelves = `Array.from(document.querySelectorAll('#tigerest-watch .tw-shelf:not([hidden])'))`;
    assert.deepEqual(JSON.parse(await evaluate(`JSON.stringify(${shelves}.map(s => s.querySelector('h3').textContent))`)), ['当前页面', '继续观看', '最近添加']);
    assert.deepEqual(JSON.parse(await evaluate(`JSON.stringify(${shelves}.map(s => Array.from(s.querySelectorAll('.tw-pick'), p => p.textContent)))`)),
        [['兽王武神第1季 第2集'], ['兽王武神第1季 第3集'], ['兽王武神2024', '「凭你也想讨伐魔王？」被勇者小队逐出队伍，只好在王都自在过活2026']], 'full titles; channels are left out');
    // Buttons default to align-items:flex-start; long titles must still stop at the card edge.
    assert.deepEqual(JSON.parse(await evaluate(`JSON.stringify(Array.from(document.querySelectorAll('#tigerest-watch .tw-strip .tw-pick'), p => {
        const card = p.getBoundingClientRect(), text = p.querySelector('.tw-pick-lines').getBoundingClientRect();
        return text.left >= card.left && text.right <= card.right; }))`)), [true, true, true, true], 'titles stay inside their cards');
    assert.ok(await evaluate(`(e => e.scrollWidth > e.clientWidth)(document.querySelectorAll('#tigerest-watch .tw-pick-main')[3])`), 'a long title is cut with an ellipsis');
    assert.equal(await evaluate(`document.querySelectorAll('#tigerest-watch .tw-strip .tw-pick')[3].title`), '「凭你也想讨伐魔王？」被勇者小队逐出队伍，只好在王都自在过活 2026', 'and shown whole on hover');
    assert.equal(await evaluate(`${shelves}[1].querySelector('.tw-progress span').style.width`), '40%');
    assert.match(await evaluate(`${shelves}[2].querySelector('img').src`), /#series\/Thumb$/, 'rows use 16:9 images');
    assert.equal(await evaluate(`document.querySelector('#tigerest-watch .tw-status').textContent`), '');
    await click('返回');
    await wait(`!!document.querySelector('#tigerest-watch .tw-code-input')`, 'back to the lobby');

    // Emby's item page: the entry takes the trailer button's place right after 播放.
    await evaluate(`plugin.close(); document.querySelector('.itemView').dispatchEvent(new CustomEvent('itemshow', {detail: {item: {Id: 'ep2', Type: 'Episode'}}, bubbles: true}))`);
    const bar = `JSON.stringify(Array.from(document.querySelector('.mainDetailButtons').children, b => b.classList.contains('tw-detail-entry') ? '一起看' : b.className.split(' ')[0]))`;
    const order = ['btnResume', 'btnPlay', '一起看', 'btnPlayTrailer', 'btnSyncDownload', 'btnPlaystate', 'btnMoreCommands'];
    assert.deepEqual(JSON.parse(await evaluate(bar)), order);
    assert.equal(await evaluate(`document.querySelector('.tw-detail-entry').textContent`), '一起看', 'a labelled button');
    assert.equal(await evaluate(`document.querySelector('.tw-detail-entry').classList.contains('raised')`), true);
    assert.equal(await evaluate(`document.querySelector('.tw-detail-entry').classList.contains('hide')`), false);
    const trailer = `getComputedStyle(document.querySelector('.btnPlayTrailer')).display`;
    assert.equal(await evaluate(trailer), 'none', 'the trailer button gives way');
    await evaluate(`document.querySelector('.itemView').dispatchEvent(new CustomEvent('itemshow', {detail: {item: {Id: 'box', Type: 'BoxSet'}}, bubbles: true}))`);
    assert.equal(await evaluate(`document.querySelectorAll('.tw-detail-entry').length`), 0, 'only films and shows get the entry');
    assert.notEqual(await evaluate(trailer), 'none', 'without the entry the trailer button is back');
    for (let i = 0; i < 2; i++)
        await evaluate(`document.querySelector('.itemView').dispatchEvent(new CustomEvent('itemshow', {detail: {item: {Id: 'ep2', Type: 'Episode'}}, bubbles: true}))`);
    assert.deepEqual(JSON.parse(await evaluate(bar)), order, 'shown again, once');
    assert.equal(await evaluate(trailer), 'none');

    // Outside a room it creates one with that episode: the season is listed with it chosen.
    await evaluate(`{ const entry = document.querySelector('.tw-detail-entry'); entry.focus(); entry.click(); }`);
    await wait(`!!Array.from(document.querySelectorAll('#tigerest-watch button')).find(b => b.textContent === '创建房间')`);
    assert.equal(await evaluate(`document.querySelector('.tw-pick[aria-pressed=true]').textContent`), '第2集', 'a name that repeats the number is not shown twice');
    await evaluate(`Array.from(document.querySelectorAll('#tigerest-watch .tw-pick')).find(p => p.textContent === '第3集').click()`);
    await wait(`document.querySelector('#tigerest-watch .tw-card .tw-film')?.textContent === '兽王武神 第1季 第3集'`, 'another episode');
    assert.equal(await evaluate(`document.querySelectorAll('#tigerest-watch .tw-card').length`), 1, 'one choice at a time');
    await evaluate(`Array.from(document.querySelectorAll('#tigerest-watch .tw-pick')).find(p => p.textContent === '第2集').click()`);
    await wait(`document.querySelector('#tigerest-watch .tw-card .tw-film')?.textContent === '兽王武神 第1季 第2集'`, 'back to episode 2');
    assert.equal(await evaluate(`document.querySelector('.tw-pick[aria-pressed=true]').textContent`), '第2集');
    await click('创建房间');
    await wait(`!!document.querySelector('#tigerest-watch .tw-code')`, 'room view');
    const create = JSON.parse(await evaluate(`JSON.stringify(log.fetch.find(c => c.url.endsWith('/rooms') && c.method === 'POST'))`));
    assert.deepEqual({...create.body, clientRequestId: 'x', clientId: 'x'}, {itemId: 'ep2', mediaSourceId: 'src-ep2', positionMs: 0, clientRequestId: 'x', clientId: 'x', leaveCurrent: false});
    assert.equal(create.token, 'fixture-token');
    assert.deepEqual(create.client, {'X-Tigerest-Client-Name': 'Tigerest Theater', 'X-Tigerest-Client-Version': version, 'X-Tigerest-Client-Platform': 'Windows'});
    assert.deepEqual(JSON.parse(await evaluate(`JSON.stringify(log.fetch.find(c => c.url.endsWith('/rooms/join')).client)`)), {}, 'only a new room reports the client');
    await wait(`sockets.length === 1 && serverLog.some(m => m.type === 'hello')`);
    const hello = JSON.parse(await evaluate(`JSON.stringify(serverLog.find(m => m.type === 'hello'))`));
    assert.deepEqual({...hello, clientId: 'x'}, {type: 'hello', protocol: 1, ticket: 'ticket-1', clientId: 'x', platform: 'Windows', appVersion: version, capabilities: ['sync']});
    assert.equal(hello.clientId, create.body.clientId, 'the same client id binds ticket and hello');
    assert.equal(await evaluate(`sockets[0].url`), 'ws://192.168.5.150:18443/watch/v1/socket');
    await evaluate(`sockets[0].deliver({type: 'welcome', memberId: 'm1', serverTime: 1000, room: snapshot, features: ['sync'], heartbeatSeconds: 5})`);
    await wait(`serverLog.some(m => m.type === 'status' && m.state === 'paused')`, 'room page reports paused');
    assert.match(await evaluate(`document.querySelector('#tigerest-watch').textContent`), /7KQ2MZ[\s\S]*兽王武神第1季 第2集[\s\S]*开始放映/);
    assert.equal(await evaluate(`document.querySelector('#tigerest-watch .tw-film-detail').textContent`), '第1季 第2集');
    assert.match(await evaluate(`document.querySelector('#tigerest-watch .tw-art').src`), /#ep2\/Primary$/, 'the film card shows the episode image');

    await evaluate(`sockets[0].deliver({type: 'members', ownerMemberId: 'm1', members: [...snapshot.members, {memberId: 'm2', authorId: 'a2', name: '朋友', avatarPath: null, role: 'member', platform: 'Android', connection: 'online', status: 'paused', lagging: false}]})`);
    await wait(`document.querySelector('#tigerest-watch').textContent.includes('朋友')`);
    assert.match(await evaluate(`document.querySelector('#tigerest-watch-entry').textContent`), /一起看 · 2人/);
    assert.match(await evaluate(`document.querySelector('#tigerest-watch .tw-status').textContent`), /朋友 加入了房间/);

    // Copying works on the plain-http Emby origin (no navigator.clipboard there).
    await evaluate(`Object.defineProperty(navigator, 'clipboard', {value: undefined, configurable: true})`);
    await evaluate(`window.copied = []; { const exec = document.execCommand.bind(document);
        document.execCommand = (name, ...rest) => { if (name === 'copy') { window.copied.push(getSelection().toString() || document.activeElement?.value); return true; } return exec(name, ...rest); }; }`);
    await click('复制房间码');
    await wait(`Array.from(document.querySelectorAll('#tigerest-watch button')).some(b => b.textContent === '已复制')`, 'copy feedback');
    assert.deepEqual(JSON.parse(await evaluate(`JSON.stringify(window.copied)`)), ['7KQ2MZ']);

    // Kick and close ask inside the room page, not with the browser's confirm box.
    await evaluate(`window.confirm = () => { throw new Error('browser confirm used'); }`);
    await evaluate(`{ const kick = document.querySelector('.tw-members button'); kick.focus(); kick.click(); }`);
    await wait(`!!document.querySelector('#tigerest-watch .tw-ask')`, 'kick confirmation');
    assert.match(await evaluate(`document.querySelector('#tigerest-watch .tw-ask').textContent`), /移出 朋友？/);
    const tab = async backwards => {
        for (const type of ['rawKeyDown', 'keyUp']) await call('Input.dispatchKeyEvent', {
            type, key: 'Tab', code: 'Tab', windowsVirtualKeyCode: 9, nativeVirtualKeyCode: 9, modifiers: backwards ? 8 : 0
        });
        return evaluate(`(document.activeElement.closest('.tw-ask') ? '' : 'outside: ') + document.activeElement.textContent.slice(0, 12)`);
    };
    const cycle = [await tab(true), await tab(false)];
    await click('取消');
    await wait(`!document.querySelector('#tigerest-watch .tw-ask')`);
    const restored = await evaluate(`document.activeElement === document.querySelector('.tw-members button')`);
    assert.deepEqual({cycle, restored}, {cycle: ['移出', '取消'], restored: true}, 'Tab stays in the confirmation and cancel returns to the opener');
    const backdropClick = async () => {
        const {x, y, hit} = await evaluate(`(() => {
            const sheet = document.querySelector('#tigerest-watch .tw-ask'), rect = sheet.getBoundingClientRect();
            const x = rect.left + 8, y = rect.top + rect.height / 2;
            return {x, y, hit: document.elementFromPoint(x, y) === sheet};
        })()`);
        assert.ok(hit, 'mouse targets the backdrop');
        for (const type of ['mousePressed', 'mouseReleased']) await call('Input.dispatchMouseEvent', {
            type, x, y, button: 'left', buttons: type === 'mousePressed' ? 1 : 0, clickCount: 1
        });
    };
    const askClose = () => evaluate(`{ const close = document.querySelector('.tw-row .tw-danger:last-child'); close.focus(); close.click(); }`);
    await askClose();
    await wait(`!!document.querySelector('#tigerest-watch .tw-ask')`, 'close confirmation');
    assert.match(await evaluate(`document.querySelector('#tigerest-watch .tw-ask').textContent`), /解散房间？[\s\S]*所有成员都会退出房间/);
    await backdropClick();
    assert.ok(await evaluate(`document.activeElement === document.querySelector('.tw-row .tw-danger:last-child')`), 'backdrop click returns to the opener');
    await askClose();
    await evaluate(`plugin.open(); document.querySelector('.tw-head button').focus()`);
    assert.ok(await evaluate(`!!document.activeElement.closest('.tw-ask')`), 'a room refresh cannot focus controls behind the confirmation');
    await backdropClick();
    await wait(`!document.querySelector('#tigerest-watch .tw-ask')`, 'backdrop cancels');
    assert.ok(await evaluate(`document.activeElement === document.querySelector('.tw-head button')`), 'removed opener falls back to the room header');
    assert.ok(await evaluate(`(async () => {
        const pending = plugin.ask({title: '确认', text: '', confirmText: '继续'});
        const other = document.createElement('dialog');
        other.appendChild(document.createElement('button'));
        document.body.appendChild(other);
        other.showModal();
        plugin.panel.ask.resolve(false);
        const retained = document.activeElement === other.firstElementChild && !plugin.panel.shell.inert;
        other.close();
        other.remove();
        return !(await pending) && retained;
    })()`), 'dismissing a confirmation leaves focus in a newer dialog');
    assert.ok(await evaluate(`(async () => {
        const header = document.querySelector('.tw-head button'), shell = header.closest('.tw-shell');
        header.focus();
        let returns = 0;
        header.addEventListener('focus', () => returns++);
        const first = plugin.ask({title: 'A', text: '', confirmText: '继续'});
        const second = plugin.ask({title: 'B', text: '', confirmText: '继续'});
        if (await first || returns || document.querySelectorAll('.tw-ask').length !== 1) return false;
        plugin.panel.dialog.dispatchEvent(new Event('cancel', {cancelable: true}));
        if (await second || returns !== 1 || document.activeElement !== header || shell.inert) return false;
        const pending = plugin.ask({title: 'C', text: '', confirmText: '继续'});
        plugin.close();
        return !(await pending) && returns === 1 && !shell.inert && !document.querySelector('#tigerest-watch');
    })()`), 'replacing a confirmation or closing the room does not refocus the background');
    assert.ok(await evaluate(`document.activeElement === document.querySelector('.tw-detail-entry')`), 'closing with a prompt returns focus to the item entry');
    await evaluate(`plugin.open()`);
    assert.equal(await evaluate(`serverLog.filter(m => m.type === 'kick' || m.type === 'close').length`), 0, 'cancelled confirmations send nothing');

    // In a room the picker adds the rest of the room's season, with the room's episode marked.
    await click('更换影片');
    await wait(`document.querySelectorAll('#tigerest-watch .tw-shelf:not([hidden])').length === 4`, 'suggestion rows in a room');
    assert.deepEqual(JSON.parse(await evaluate(`JSON.stringify(${shelves}.map(s => s.querySelector('h3').textContent))`)), ['当前页面', '本剧其他集', '继续观看', '最近添加']);
    assert.equal(await evaluate(`document.querySelector('#tigerest-watch .tw-pick[aria-current=true]').dataset.itemId`), 'ep2');
    assert.deepEqual(JSON.parse(await evaluate(`JSON.stringify(Array.from(${shelves}[1].querySelectorAll('.tw-pick'), p => p.textContent))`)), ['第1集', '当前第2集', '第3集']);
    await evaluate(`${shelves}[2].querySelector('.tw-pick').click()`);
    await wait(`!!Array.from(document.querySelectorAll('#tigerest-watch button')).find(b => b.textContent === '换成这部并开始放映（从 10:00）')`, 'continue watching offers the resume point');
    await click('返回');
    await wait(`!document.querySelector('#tigerest-watch .tw-card') && ${shelves}.length === 4`, 'back to the rows');
    await click('全部剧集');
    await wait(`document.querySelector('#tigerest-watch .tw-pick[aria-pressed=true]')?.textContent === '第2集'`, 'the full season');
    await click('返回');
    await wait(`${shelves}.length === 4`);
    await click('返回');
    await wait(`!!document.querySelector('#tigerest-watch .tw-code')`, 'back to the room');
    assert.equal(await evaluate(`serverLog.filter(m => m.type === 'changeItem').length`), 0, 'browsing sends nothing');
    // The room's own film on its item page just shows the room.
    await evaluate(`plugin.close(); document.querySelector('.tw-detail-entry').click()`);
    await wait(`!!document.querySelector('#tigerest-watch .tw-code')`, 'the room page');

    await click('开始放映');
    await wait(`serverLog.some(m => m.type === 'changeItem')`);
    const change = JSON.parse(await evaluate(`JSON.stringify(serverLog.find(m => m.type === 'changeItem'))`));
    assert.deepEqual({...change, requestId: 'x'}, {type: 'changeItem', requestId: 'x', itemId: 'ep2', mediaSourceId: 'src-ep2', positionMs: 0, baseRevision: 1});
    await evaluate(`{ const s = sockets[0], now = performance.now() + 1e6;
        s.deliver({type: 'itemChange', phase: 'pending', changeId: 'c1', memberId: 'm1'});
        s.deliver({type: 'state', revision: 2, media: snapshot.media, playback: {revision: 2, state: 'waiting', positionMs: 0, serverTime: now, rate: 1,
            waiting: {memberIds: ['m1', 'm2'], deadline: now + 15000, resumeTo: 'playing'}, lastAction: {type: 'changeItem', memberId: 'm1'}}});
        s.deliver({type: 'itemChange', phase: 'committed', changeId: 'c1', memberId: 'm1', revision: 2});
        s.deliver({type: 'ack', requestId: ${JSON.stringify(change.requestId)}, revision: 2}); }`);
    await wait(`log.plays.length === 1`, 'members on the page enter the player');
    assert.deepEqual(JSON.parse(await evaluate(`JSON.stringify(log.plays[0])`)), {ids: ['ep2'], serverId: '62526c3bf747439c99327ddec5fed4a8',
        mediaSourceId: 'src-ep2', startPositionTicks: 0, fullscreen: true});
    assert.equal(await evaluate(`!!document.querySelector('#tigerest-watch')`), false, 'the room page closes for the player');
    assert.deepEqual(JSON.parse(await evaluate(`JSON.stringify([TigerestWatch.loadPaused('ep2'), TigerestWatch.loadPaused('ep3')])`)), [true, false],
        'the room item loads stopped, other items autoplay');
    await wait(`serverLog.some(m => m.type === 'status' && m.state === 'loading' && m.revision === 2)`);

    // The room item loads stopped at the start and reports no position
    // change; the page asks the player for it, then reports ready.
    await evaluate(`api.player.getFilmPosition = async () => 0; current = {Id: 'ep2', Type: 'Episode'}; api.player.paused.emit(); events.trigger('playbackstart', {})`);
    await wait(`serverLog.some(m => m.type === 'status' && m.state === 'ready' && m.revision === 2)`, 'ready report');
    assert.equal(await evaluate(`log.player.filter(x => x === 'pause:' || x === 'play:' || x.startsWith('seekTo:')).length`), 0, 'a stopped load needs no pause or seek');
    assert.equal(await evaluate(`serverLog.filter(m => ['pause', 'play', 'seek'].includes(m.type)).length`), 0, 'following the room sends no commands');
    assert.equal(await evaluate(`log.player.findLast(x => x.startsWith('setRoomTimeline:'))`), 'setRoomTimeline:true',
        'the player is told that the room times the starts of this item');

    await evaluate(`sockets[0].deliver({type: 'state', revision: 3, media: snapshot.media, playback: {revision: 3, state: 'playing', positionMs: 0,
        serverTime: performance.now() + 1e6 + 400, rate: 1, waiting: null, lastAction: {type: 'resume', memberId: null}}})`);
    await wait(`log.player.includes('play:')`, 'scheduled start');
    await evaluate(`api.player.playing.emit()`);
    await new Promise(r => setTimeout(r, 2600));
    await evaluate(`sockets[0].deliver({type: 'state', revision: 4, media: snapshot.media, playback: {revision: 4, state: 'paused', positionMs: 1200,
        serverTime: performance.now() + 1e6, rate: 1, waiting: null, lastAction: {type: 'pause', memberId: 'm2'}}})`);
    await wait(`log.player.filter(x => x === 'pause:').length >= 1`, 'remote pause pauses the player');
    await evaluate(`api.player.paused.emit()`);
    await new Promise(r => setTimeout(r, 300));
    assert.equal(await evaluate(`serverLog.filter(m => ['pause', 'play', 'seek'].includes(m.type)).length`), 0, 'no echo of remote actions');
    assert.ok(await evaluate(`log.player.some(x => x.startsWith('showOsdText:') && x.includes('朋友 暂停了'))`), 'in-player notice uses the mpv OSD');

    await evaluate(`api.player.playing.emit()`);
    await wait(`serverLog.some(m => m.type === 'play')`, 'a local play becomes a room command');

    // The desktop player seeks to keyframes and says where they are, and what
    // the sync does to the player is shown on the mpv OSD.
    assert.equal(await evaluate(`plugin.sync.keySeek`), true, 'the desktop player offers keyframe seeks');
    await evaluate(`plugin.sync.player.seekKeyframe(40123.4, true)`);
    assert.ok(await evaluate(`log.player.includes('seekToKeyframe:40123,true')`), 'a keyframe seek reaches the player');
    await evaluate(`api.player.keyframeSeekLanded.emit(50050)`);
    assert.equal(await evaluate(`plugin.sync.local.pos`), 50050, 'and where it landed reaches the sync');
    // (Back on the room's frame, as the seek the sync sent for the pause above.)
    await evaluate(`api.player.keyframeSeekLanded.emit(1200); api.player.positionUpdate.emit(1200);
        plugin.sync.notice('wait', {waitMs: 4200}); plugin.sync.notice('catching', {offsetMs: -1400})`);
    assert.ok(await evaluate(`log.player.includes('showOsdText:已跳到前面，约 5 秒后和房间一起继续,4700')`), 'a wait on a keyframe is shown for as long as it lasts');
    assert.ok(await evaluate(`log.player.includes('showOsdText:比房间慢 1.4 秒，正在加速追上,4000')`), 'catching up is shown');
    // A seek stops the room until every member has the frame, and says so.
    await evaluate(`sockets[0].deliver({type: 'state', revision: 5, media: snapshot.media, playback: {revision: 5, state: 'waiting', positionMs: 754002,
        serverTime: performance.now() + 1e6, rate: 1, waiting: {memberIds: ['m1', 'm2'], deadline: performance.now() + 1e6 + 15000, resumeTo: 'playing'},
        lastAction: {type: 'seek', memberId: 'm2'}}})`);
    await wait(`log.player.includes('showOsdText:朋友 跳转到 12:34，等待 朋友 就绪…,16000')`, 'who the room is waiting for');
    await wait(`log.player.includes('seekTo:754002')`, 'the seek is followed to the frame');
    await evaluate(`sockets[0].deliver({type: 'waiting', revision: 5, memberIds: ['m1'], deadline: performance.now() + 1e6 + 15000})`);
    await wait(`log.player.includes('showOsdText:朋友 跳转到 12:34，即将同步开始…,16000')`, 'the others are ready');
    await evaluate(`sockets[0].deliver({type: 'state', revision: 6, media: snapshot.media, playback: {revision: 6, state: 'playing', positionMs: 754002,
        serverTime: performance.now() + 1e6 + 400, rate: 1, waiting: null, lastAction: {type: 'resume', memberId: null}}})`);
    await wait(`log.player.includes('showOsdText:同步开始,1500')`, 'the start is announced');

    // iPad RIFE must not repeatedly bypass/re-warm for tiny room speed corrections.
    await evaluate(`window.jmpInfo = {platform: 'ipad', settings: {video: {aiRife: true}}}; plugin.attach(current.Id)`);
    assert.equal(await evaluate(`plugin.sync.rateCorrection`), false, 'iPad RIFE uses the same held-seek correction as desktop');
    await evaluate(`window.jmpInfo.settings.video.aiRife = false; plugin.attach(current.Id)`);
    assert.equal(await evaluate(`plugin.sync.rateCorrection`), true, 'normal iPad playback retains fine speed correction');
    // The Apple-native filter keeps the original frames at any other speed too.
    for (const mode of ['quality', 'efficient']) {
        await evaluate(`window.jmpInfo.settings.video.nativeInterpolation = '${mode}'; plugin.attach(current.Id)`);
        assert.equal(await evaluate(`plugin.sync.rateCorrection`), false, 'native interpolation (' + mode + ') uses held seeks');
    }
    await evaluate(`window.jmpInfo.settings.video.nativeInterpolation = 'off'; plugin.attach(current.Id)`);
    assert.equal(await evaluate(`plugin.sync.rateCorrection`), true, 'native interpolation off retains fine speed correction');
    await evaluate(`delete api.player.showOsdText; api.player.showMessage = text => log.player.push('showMessage:' + text); plugin.notify('朋友 跳转了')`);
    assert.equal(await evaluate(`log.player.at(-1)`), 'showMessage:朋友 跳转了', 'native iPad overlay receives room actions');

    // With the video in the iPad's floating window the member goes on watching
    // in the background; without it the app leaves the room's playback alone.
    await evaluate(`Object.defineProperty(document, 'hidden', {configurable: true, value: true}); api.player.pictureInPictureChanged.emit(true);
        document.dispatchEvent(new Event('visibilitychange'))`);
    assert.equal(await evaluate(`plugin.sync.suspended`), false, 'still in step in the floating window');
    await evaluate(`api.player.pictureInPictureChanged.emit(false)`);
    assert.equal(await evaluate(`plugin.sync.suspended`), true, 'away once the window is closed in the background');
    await evaluate(`delete document.hidden; document.dispatchEvent(new Event('visibilitychange'))`);
    assert.equal(await evaluate(`plugin.sync.suspended`), false, 'back in the app');

    // On Android the player's settings and its gesture guide lie over the video. The member is away while they
    // do: the player's own pause under them is no order to the room, which starts it again afterwards.
    await new Promise(r => setTimeout(r, 2100)); // an item just attached takes no orders yet
    await evaluate(`api.player.positionUpdate.emit(754002); api.player.playing.emit(); plugin.sync.expect.pause = 0; window.orders = serverLog.length`);
    assert.equal(await evaluate(`TigerestWatch.covered(true)`), true, 'the room times this video');
    await evaluate(`plugin.sync.expect.pause = 0; api.player.paused.emit(); document.dispatchEvent(new Event('visibilitychange'))`);
    await wait(`serverLog.slice(orders).some(m => m.type === 'status' && m.state === 'away')`, 'away under the settings');
    assert.equal(await evaluate(`plugin.sync.suspended`), true, 'the page behind the settings is visible, the video is not');
    assert.deepEqual(JSON.parse(await evaluate(`JSON.stringify(serverLog.slice(orders).filter(m => ['pause', 'play', 'seek'].includes(m.type)))`)), [], 'the others watch on');
    assert.equal(await evaluate(`TigerestWatch.waiting()`), false, 'nobody looks at the picture');
    await evaluate(`api.player.foregrounded.emit()`);
    assert.equal(await evaluate(`plugin.sync.suspended`), true, 'back in the app, still under the settings');
    await evaluate(`log.player.length = 0`);
    assert.equal(await evaluate(`TigerestWatch.covered(false)`), true);
    assert.equal(await evaluate(`plugin.sync.suspended`), false, 'back at the video');
    await wait(`log.player.some(x => x === 'play:' || x.startsWith('seekTo:'))`, 'the room takes the player along again');
    // A still picture keeps the screen on while the room is the reason for it.
    const roomState = (revision, state, memberId, at = 760000) => evaluate(`sockets[0].deliver({type: 'state', revision: ${revision}, media: snapshot.media, playback: {revision: ${revision}, state: '${state}', positionMs: ${at},
        serverTime: performance.now() + 1e6, rate: 1, waiting: ${state === 'waiting' ? `{memberIds: ['m2'], deadline: performance.now() + 1e6 + 15000, resumeTo: 'playing'}` : 'null'}, lastAction: {type: 'pause', memberId: '${memberId}'}}})`);
    assert.equal(await evaluate(`TigerestWatch.waiting()`), true, 'waits on its frame for a room that plays');
    await roomState(7, 'waiting', 'm1');
    assert.equal(await evaluate(`TigerestWatch.waiting()`), true, 'the room waits for its members');
    await roomState(7.1, 'paused', 'm2');
    assert.equal(await evaluate(`TigerestWatch.waiting()`), true, 'somebody else stopped the room');
    await roomState(7.2, 'paused', 'm1');
    assert.equal(await evaluate(`TigerestWatch.waiting()`), false, 'this viewer stopped the room');
    await roomState(7.3, 'playing', 'm2', 1439000);
    assert.equal(await evaluate(`TigerestWatch.covered(true) || TigerestWatch.covered(false)`), false, 'a room past the end of the film starts nobody');
    await roomState(7.4, 'paused', 'm1');
    assert.deepEqual(JSON.parse(await evaluate(`(() => { const kept = plugin.sync.attached; plugin.sync.attached = null;
        const alone = [TigerestWatch.covered(true), TigerestWatch.covered(false), TigerestWatch.waiting()]; plugin.sync.attached = kept; return JSON.stringify(alone); })()`)),
        [false, false, false], 'a video of one\'s own is started by the player');

    // "Next episode" in the player: Emby stops the item, which mpv reports as
    // cancelled, and says what follows. The whole room moves to it.
    await evaluate(`api.player.canceled.emit(); current = null; events.trigger('playbackstop', {nextMediaType: 'Video'});
        current = {Id: 'ep3', Type: 'Episode'}; events.trigger('playbackstart', {})`);
    await wait(`serverLog.some(m => m.type === 'changeItem' && m.itemId === 'ep3')`, 'next episode in the player moves the room');
    assert.deepEqual(JSON.parse(await evaluate(`JSON.stringify((({itemId, mediaSourceId, positionMs}) => ({itemId, mediaSourceId, positionMs}))(serverLog.find(m => m.type === 'changeItem' && m.itemId === 'ep3')))`)),
        {itemId: 'ep3', mediaSourceId: 'src-ep3', positionMs: 0});
    // The player was closed and something else was started soon after: private.
    await evaluate(`{ const sent = serverLog.find(m => m.type === 'changeItem' && m.itemId === 'ep3');
        sockets[0].deliver({type: 'error', requestId: sent.requestId, code: 'STALE_REVISION'}); plugin.launching = null;
        current = {Id: 'ep2', Type: 'Episode'}; events.trigger('playbackstart', {});
        api.player.canceled.emit(); current = null; events.trigger('playbackstop', {nextMediaType: null});
        current = {Id: 'ep1', Type: 'Episode'}; events.trigger('playbackstart', {}); }`);
    await new Promise(r => setTimeout(r, 300));
    assert.equal(await evaluate(`serverLog.filter(m => m.type === 'changeItem' && m.itemId === 'ep1').length`), 0, 'playback after the player was closed stays private');

    await evaluate(`current = null; events.trigger('playbackstop')`);
    await wait(`serverLog.some(m => m.type === 'status' && m.state === 'away')`);
    assert.equal(await evaluate(`log.player.findLast(x => x.startsWith('setRoomTimeline:'))`), 'setRoomTimeline:false', 'a stopped player is no longer timed by the room');
    await evaluate(`plugin.open()`);
    await wait(`!!document.querySelector('#tigerest-watch .tw-danger')`);
    // The room's clock has run past the end of the 24-minute film: the page
    // says so, and entering does not open the player on the end of the file.
    const plays = await evaluate(`log.plays.length`);
    await evaluate(`sockets[0].deliver({type: 'state', revision: 9, media: snapshot.media, playback: {revision: 9, state: 'playing', positionMs: 1439000,
        serverTime: performance.now() + 1e6 - 10000, rate: 1, waiting: null, lastAction: {type: 'resume', memberId: null}}})`);
    await wait(`document.querySelector('#tigerest-watch').textContent.includes('已播完')`, 'the room page says the film is over');
    await click('进入播放');
    await wait(`document.querySelector('#tigerest-watch .tw-status').textContent.includes('已经播完')`, 'entering a finished film says why nothing opens');
    assert.equal(await evaluate(`log.plays.length`), plays, 'the player is not opened on the end of the file');
    await click('离开房间');
    await wait(`log.fetch.some(c => c.url.endsWith('/leave'))`);
    assert.match(await evaluate(`document.querySelector('#tigerest-watch').textContent`), /选择影片并创建/);
    assert.equal(await evaluate(`JSON.stringify(log.fetch).includes('fixture-token') && !JSON.stringify(serverLog).includes('fixture-token')`), true, 'the token never enters the socket');
    console.log('watch-together room page, start-together, follow and leave passed');
}).catch(error => { console.error(error); process.exitCode = 1; });

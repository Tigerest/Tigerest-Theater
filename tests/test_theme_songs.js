const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

// getDeviceProfile() and the container list it uses, run on their own.
function deviceProfile({jellyfin = false, video = {}} = {}) {
    const shell = fs.readFileSync(__dirname + '/../native/nativeshell.js', 'utf8');
    const start = shell.indexOf('const EMBY_DIRECT_AUDIO_CONTAINERS');
    const end = shell.indexOf('async function createApi()');
    assert.ok(start >= 0 && end > start, 'nativeshell.js still defines the profile before createApi');
    const context = {jmpInfo: {settings: {video, audio: {channels: '2.0'}}},
        TigerestServer: {isJellyfin: () => jellyfin}};
    context.window = context;
    vm.runInNewContext(shell.slice(start, end) + '\nthis.result = getDeviceProfile();', context);
    return context.result;
}

// What Emby 4.10.2's playbackmanager.js does with the profile for an audio
// item before it asks apiClient.getAudioStreamUrl() for Audio/<id>/universal.
function embyAudioRequest(profile) {
    const transcodingProfile = profile.TranscodingProfiles.filter(p => p.Type === 'Audio' && p.Context === 'Streaming')[0];
    const directPlayContainers = [];
    for (const p of profile.DirectPlayProfiles) {
        if (p.Type !== 'Audio') continue;
        const codecs = p.AudioCodec ? p.AudioCodec.split(',') : [];
        if (codecs.length) for (const codec of codecs) directPlayContainers.push(p.Container + '|' + codec);
        else directPlayContainers.push(p.Container);
    }
    // getAudioStreamUrl() destructures the profile; undefined was the theme-song failure.
    const {Container, Protocol, AudioCodec} = transcodingProfile;
    return {Container: directPlayContainers.join(','), TranscodingContainer: Container || null,
        TranscodingProtocol: Protocol || null, AudioCodec};
}

test('Emby finds an audio streaming profile and the containers it may send untouched', () => {
    const request = embyAudioRequest(deviceProfile());
    assert.equal(request.TranscodingContainer, 'mp3');
    assert.equal(request.TranscodingProtocol, 'http');
    assert.equal(request.AudioCodec, 'mp3');
    const containers = request.Container.split(',');
    for (const container of ['mp3', 'flac', 'm4a', 'aac', 'ogg', 'opus', 'wav', 'ape', 'dsf'])
        assert.ok(containers.includes(container), container + ' plays as it is');
    assert.ok(containers.every(container => /^[a-z0-9]+$/.test(container)), request.Container);
});

test('Jellyfin keeps direct playing every audio container', () => {
    const audio = deviceProfile({jellyfin: true}).DirectPlayProfiles.filter(p => p.Type === 'Audio');
    assert.equal(JSON.stringify(audio), JSON.stringify([{Type: 'Audio'}]));
});

test('the video profiles are unchanged by the audio entries', () => {
    const profile = deviceProfile();
    assert.ok(profile.DirectPlayProfiles.some(p => p.Type === 'Video'));
    const video = profile.TranscodingProfiles.find(p => p.Type === 'Video');
    assert.equal(video.Container, 'ts');
    assert.equal(video.Protocol, 'hls');
    assert.ok(!deviceProfile({video: {always_force_transcode: true}}).DirectPlayProfiles.some(p => p.Type === 'Video'));
});

test('the client setting defaults to playing theme songs', () => {
    const groups = JSON.parse(fs.readFileSync(__dirname + '/../resources/settings/settings_description.json', 'utf8'));
    const setting = groups.find(group => group.section === 'home').values.find(value => value.value === 'themeSongs');
    assert.equal(setting.default, true);
    assert.equal(setting.display_name, '播放主题曲');
    assert.ok(!setting.hidden);
});

function embyAudioPlayer(themeSongs, appSettings, userSettings = {}) {
    const registrations = new Map(), listeners = [];
    const context = {console, setInterval: () => 1, clearInterval() {}, setTimeout: () => 1,
        location: {origin: 'http://test.invalid', protocol: 'http:', pathname: '/web/index.html'},
        jmpInfo: {version: 'test', settings: {home: {themeSongs}}, settingsUpdate: []},
        NativeShell: {AppHost: {}}, _mpvAudioPlayer: class {},
        addEventListener: (type, listener, capture) => listeners.push({type, listener, capture})};
    context.window = context; context.globalThis = context;
    vm.runInNewContext(fs.readFileSync(__dirname + '/../native/embycompat.js', 'utf8'), context);
    context.define = (id, deps, factory) => registrations.set(id, {deps, factory});
    // Registration runs when Emby's loader assigns define.
    const registration = registrations.get('tigerest/mpv-audio.js');
    assert.ok(registration, 'the Emby audio player module is registered');
    assert.equal(registration.deps.at(-1), 'userSettings');
    const Player = registration.factory({}, {}, {default: appSettings}, {}, {}, {default: userSettings});
    const itemShow = () => { for (const entry of listeners) if (entry.type === 'itemshow') entry.listener({}); };
    return {context, listeners, itemShow, player: new Player()};
}

// Emby's own enableThemeSongs(): a value writes it, none reads it (on unless "false").
function embySettings(stored, {signedIn = true} = {}) {
    const writes = [];
    return {writes, signIn() { signedIn = true; }, enableThemeSongs(value) {
        if (value != null) { if (signedIn) { writes.push(value); stored = value.toString(); } return undefined; }
        return stored !== 'false';
    }};
}

test("Emby 4.10: the client's switch decides appSettings, also when it changes later", () => {
    const settings = embySettings(undefined), user = embySettings(undefined);
    const {context} = embyAudioPlayer(false, settings, user);
    assert.deepEqual(settings.writes, [false], 'off in the client turns Emby\'s default-on theme songs off');
    assert.deepEqual(user.writes, [], '4.10 reads appSettings only');
    context.jmpInfo.settings.home.themeSongs = true;
    for (const update of context.jmpInfo.settingsUpdate) update('audio', {channels: '2.0'});
    assert.deepEqual(settings.writes, [false], 'other sections leave it alone');
    for (const update of context.jmpInfo.settingsUpdate) update('home', {themeSongs: true});
    assert.equal(settings.enableThemeSongs(), true);
    assert.deepEqual(settings.writes, [false, true]);
});

test('Emby 4.8: the signed-in user setting follows, written again before each item page', () => {
    // 4.8's appSettings has no enableThemeSongs; userSettings writes nothing before a sign-in.
    const user = embySettings(undefined, {signedIn: false});
    const {listeners, itemShow} = embyAudioPlayer(false, {}, user);
    assert.deepEqual(user.writes, [], 'nobody signed in yet');
    const hook = listeners.find(entry => entry.type === 'itemshow');
    assert.ok(hook && hook.capture === true, 'a capture listener on window, ahead of Emby\'s on document');
    user.signIn();
    itemShow();
    assert.deepEqual(user.writes, [false], 'the item page reads the client\'s value');
    itemShow();
    assert.deepEqual(user.writes, [false], 'an unchanged value is not written again');
});

test('on by default leaves Emby as it is and an unknown value changes nothing', () => {
    const on = embySettings(undefined);
    embyAudioPlayer(true, on).itemShow();
    assert.deepEqual(on.writes, [], 'Emby already plays theme songs');
    const unknown = embySettings('false');
    embyAudioPlayer(undefined, unknown).itemShow();
    assert.deepEqual(unknown.writes, []);
    // Neither store has the method (a different web client): nothing to do, nothing thrown.
    assert.doesNotThrow(() => embyAudioPlayer(false, {}, {}).itemShow());
});

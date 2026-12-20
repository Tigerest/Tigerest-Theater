// Emby's account options in the client's settings window (native/embySettings.js): the real
// pages and window; Emby's own modules, its server and the player are boundary doubles.
const assert = require('node:assert/strict'), fs = require('node:fs'), path = require('node:path');
const withBrowser = require('./community_browser.cjs');
const root = path.resolve(__dirname, '..');
const shell = fs.readFileSync(path.join(root, 'native/nativeshell.js'), 'utf8');
const settingsWindow = shell.slice(shell.indexOf('function createRifeExtensionPanel('), shell.indexOf('window.tigerestMountSettings ='))
    + '\n' + shell.slice(shell.indexOf('let clientMenu ='), shell.indexOf('function onClientMenuPointer('));

withBrowser({
    '/': {type: 'text/html', body: `<!doctype html><meta charset="utf-8"><body><script>
 // The embedded client finishes wiring its own settings before this fixture takes their place.
 window.fixtureReady = Promise.resolve(window.initCompleted).then(() => {
 window.initCompleted = Promise.resolve();
 window.jmpInfo = {sections: [{key: 'main', order: 1}, {key: 'audio', order: 2}, {key: 'home', order: 3}], settings: {main: {}, audio: {exclusive: false}, home: {}},
  settingsDescriptions: {main: [], home: [], audio: [{key: 'exclusive', displayName: '独占音频设备', help: ''}]}};
 window.api = {player: {mpvDiagnostics: async () => ({})}, settings: {resetToDefault: async () => {}}};
 });
</script><script src="/settings.js"></script><script src="/embySettings.js"></script></body>`},
    '/settings.js': {body: settingsWindow},
    '/embySettings.js': {path: path.join(root, 'native/embySettings.js')}
}, async ({evaluate, call}) => {
    await call('Emulation.setDeviceMetricsOverride', {width: 1280, height: 900, deviceScaleFactor: 1, mobile: false});
    await evaluate('window.fixtureReady');
    await evaluate(`(() => {
        window.sent = []; window.refuse = false; window.routes = new Set(); window.shownPages = []; window.version = '4.10.0.40';
        const people = {
            me: {Id: 'me', Name: '<b>大河</b>', HasConfiguredPassword: true, Policy: {IsAdministrator: true}, Configuration: {AudioLanguagePreference: 'jpn', SubtitleMode: 'Smart', OrderedViews: [], LatestItemsExcludes: ['anime-guid']}},
            kid: {Id: 'kid', Name: '小朋友', HasConfiguredPassword: false, Policy: {}, Configuration: {}}};
        window.people = people;
        const post = async (name, ...args) => { sent.push([name, ...args]); if (refuse) throw Error('offline'); };
        const newer = wanted => { const a = version.split('.').map(Number), b = wanted.split('.').map(Number); for (let i = 0; i < 4; i++) if ((a[i] || 0) !== (b[i] || 0)) return (a[i] || 0) > (b[i] || 0); return true; };
        window.server = {
            getCurrentUserId: () => 'me', serverId: () => 'server', serverName: () => '测试服务器', isMinServerVersion: newer,
            getCurrentUser: async () => structuredClone(people.me), getUser: async id => structuredClone(people[id]),
            getUserViews: async () => ({Items: [{Id: '1', Guid: 'anime-guid', Name: '番剧', CollectionType: 'tvshows'}, {Id: '2', Guid: 'music-guid', Name: '音乐', CollectionType: 'music'}, {Id: '3', Guid: 'sets-guid', Name: '合集', CollectionType: 'boxsets'}]}),
            getCultures: async () => [['Japanese', 'ja', 'jpn'], ['Chinese', 'zh', 'chi'], ['English', 'en', 'eng'], ['Zulu', 'zu', 'zul']].map(([Name, TwoLetterISOLanguageName, ThreeLetterISOLanguageName]) =>
                ({Name, DisplayName: Name, TwoLetterISOLanguageName, ThreeLetterISOLanguageName, ThreeLetterISOLanguageNames: [ThreeLetterISOLanguageName]})),
            getConfigurationPages: async () => [{Name: 'skin', DisplayName: '皮肤插件', PluginId: 'p'}],
            updatePartialUserConfiguration: (id, change) => post('configuration', id, change),
            updateUserPassword: (...args) => post('password', ...args), updateProfilePin: (...args) => post('pin', ...args),
            clearUserTrackSelections: (...args) => post('clear', ...args), getUserImageUrl: () => '/none.png',
            uploadUserImage: (id, type, file) => post('image', id, type, file.type, file.name),
            getUrl: (name, query) => name + '?' + new URLSearchParams(query),
            getJSON: async url => { sent.push(['get', url]); if (refuse) throw Error('offline'); return [{Id: 'n1', ServiceName: '<i>邮件</i>', EventIds: ['library.new']}]; },
            getNotificationTypes: async () => [{Id: 'library', Name: '媒体库', Events: [{Id: 'library.new', Name: '入库'}]}],
            deleteUserNotifications: items => post('delete', items.map(item => item.Id))
        };
        // Emby's stores: one method reads without a value and writes with one.
        const stored = window.stored = {device: {}, me: {}, kid: {}};
        const option = (place, name, fallback) => function (...args) { const key = [name, ...args.slice(0, args.length - 1)].join(); if (args.length) stored[place][key] = args.at(-1); return stored[place][name] ?? fallback; };
        const account = place => Object.assign(Object.fromEntries(['hideEpisodeSpoilerInfo', 'enableAutoFolderJumpThrough', 'enableStillWatching'].map(name => [name, option(place, name, false)])),
            {skipForwardLength: option(place, 'skipForwardLength', 10000), skipBackLength: option(place, 'skipBackLength', 10000), get: key => stored[place][key], set: (key, value) => { stored[place][key] = value; }});
        const perNetwork = (name, fallback) => (network, media, value) => { const key = [name, network, media].join(); if (value !== undefined) stored.device[key] = value; return stored.device[key] ?? fallback; };
        const modules = {
            './modules/common/appsettings.js': {language: option('device', 'language', 'zh-cn'), enableBackdrops: option('device', 'enableBackdrops', true), autoLogin: option('device', 'autoLogin', 'lastuser'),
                maxStreamingBitrate: perNetwork('rate', 200000000), enableAutomaticBitrateDetection: perNetwork('auto', true)},
            './modules/common/usersettings/usersettings.js': account('me'),
            './modules/common/usersettings/usersettingsbuilder.js': function () { return Object.assign(this, account('kid'), {setUserInfo: async id => { sent.push(['account of', id]); }}); },
            './modules/common/qualityoptions.js': {getVideoQualityOptions: () => [{name: 'Auto', bitrate: 0}, {name: '4K - 80 Mbps', bitrate: 80000000}, {name: '1080p - 8 Mbps', bitrate: 8000000}], getAudioQualityOptions: () => [{name: 'Auto', bitrate: 0}]},
            './modules/common/pluginmanager.js': {allowPluginPages: () => true, getConfigurationPageUrl: name => 'configurationpage?name=' + name}
        };
        window.Emby = {importModule: async name => { if (!modules[name]) throw Error('no ' + name); return {default: modules[name]}; }};
        window.router = {show: page => shownPages.push(page), getRouteUrl: () => '/dashboard', getRouteInfo: page => routes.has(page.split('?')[0]) ? {} : undefined, logout: api => shownPages.push('logout ' + api.serverId())};
        window.openSettings = (section, userId) => mountTigerestSettings(null, section, null, null, {apiProvider: () => server, router, userId,
            connections: {isLoggedIntoConnect: () => false, getSignedInUsers: async () => [people.me, people.kid]}}).then(panel => { window.panel = panel; });
    })()`);
    const wait = milliseconds => evaluate(`new Promise(resolve => setTimeout(resolve, ${milliseconds}))`);
    const until = async (expression, what) => { for (let i = 0; i < 80; i++) { if (await evaluate(expression)) return; await wait(25); } assert.fail('not reached: ' + (what || expression)); };
    const go = async section => { await evaluate(`document.querySelector('.tgs-nav-item[data-section="${section}"]').click()`); };
    const ready = () => until(`document.querySelector('[data-setting="playback.EnableNextEpisodeAutoPlay"]')`, 'the account options');
    const sent = () => evaluate('sent.splice(0)'), said = () => evaluate(`document.querySelector('.tgs-status').textContent`);
    const field = (setting, control = 'input') => `document.querySelector('[data-setting="${setting}"] ${control}')`;
    const toggle = async setting => { await evaluate(`${field(setting)}.click()`); await wait(20); };
    const choose = async (setting, text) => {
        await evaluate(`(() => { const select = ${field(setting, 'select')}, option = [...select.options].find(option => option.textContent === ${JSON.stringify(text)}); select.value = option.value; select.dispatchEvent(new Event('change')); })()`);
        await wait(20);
    };
    const press = async text => { await evaluate(`[...document.querySelectorAll('.tgs-section.active button, .tgs-confirm-modal button')].filter(node => node.getClientRects().length).reverse().find(node => node.textContent === ${JSON.stringify(text)}).click()`); await wait(30); };
    const saved = change => [['configuration', 'me', change]];

    await evaluate(`openSettings('audio')`);
    await ready();
    assert.deepEqual(await evaluate(`[...document.querySelectorAll('.tgs-nav-item')].map(item => item.dataset.section)`),
        ['appearance', 'home', 'playback', 'audio', 'subtitles', 'account', 'notifications', 'main'], 'one list holds the account\'s pages and the client\'s');
    assert.deepEqual(await evaluate(`[...document.querySelectorAll('.tgs-section.active .tgs-card')].map(card => card.previousElementSibling?.textContent || card.parentElement.querySelector('h3')?.textContent || '').length`), 2, 'both share the sound page');

    // Languages: an older three-letter code is named, the order is the order of choice.
    const chips = () => evaluate(`[...document.querySelectorAll('[data-setting="audio.AudioLanguagePreference"] .tgs-language-chip')].map(chip => chip.firstChild.textContent)`);
    assert.deepEqual(await chips(), ['日语']);
    await sent();
    await choose('audio.AudioLanguagePreference', '中文');
    assert.deepEqual(await sent(), saved({AudioLanguagePreference: 'jpn,zh'}));
    await evaluate(`document.querySelector('[aria-label="前移：中文"]').click()`);
    await wait(20);
    assert.deepEqual(await sent(), saved({AudioLanguagePreference: 'zh,jpn'}));
    assert.deepEqual(await chips(), ['中文', '日语']);
    assert.match(await said(), /已保存到账号/);

    // A server that does not take it: the choice goes back, and the page says so.
    await evaluate('refuse = true');
    await evaluate(`document.querySelector('[aria-label="去掉：日语"]').click()`);
    await wait(20);
    assert.deepEqual(await chips(), ['中文', '日语'], 'a refused change is taken back');
    assert.match(await said(), /没有存到服务器/);
    const before = await evaluate(`${field('audio.PlayDefaultAudioTrack')}.checked`);
    await toggle('audio.PlayDefaultAudioTrack');
    assert.equal(await evaluate(`${field('audio.PlayDefaultAudioTrack')}.checked`), before);
    await evaluate('refuse = false');
    await sent();

    await go('subtitles');
    assert.match(await evaluate(`document.querySelector('[data-setting="subtitles.SubtitleMode"] .tgs-help').textContent`), /不是首选音轨语言/);
    await choose('subtitles.SubtitleMode', '不显示');
    assert.deepEqual(await sent(), saved({SubtitleMode: 'None'}));
    assert.match(await evaluate(`document.querySelector('[data-setting="subtitles.SubtitleMode"] .tgs-help').textContent`), /默认不加载字幕/, 'the help follows the choice');
    await press('清除记录');
    assert.deepEqual(await sent(), [], 'asked first');
    await press('清除');
    assert.deepEqual(await sent(), [['clear', 'me', 'subtitles']]);

    // Quality lives in this device's store; 0 stands for automatic.
    await go('playback');
    await choose('playback.bitrate.wan.Video', '1080p - 8 Mbps');
    assert.deepEqual(await evaluate(`[stored.device['rate,wan,Video'], stored.device['auto,wan,Video']]`), [8000000, false]);
    await choose('playback.bitrate.wan.Video', '自动（按网速）');
    assert.equal(await evaluate(`stored.device['auto,wan,Video']`), true);
    await choose('playback.skipForwardLength', '30 秒');
    assert.equal(await evaluate('stored.me.skipForwardLength'), 30000);
    assert.equal(await evaluate(`!!document.querySelector('[data-setting="playback.enableCinemaMode"]')`), false, 'an option this Emby does not have is left out');

    await go('appearance');
    assert.equal(await evaluate(`${field('appearance.language', 'select')}.selectedOptions[0].textContent`), '简体中文', 'Emby\'s lower-case code is recognised');
    await toggle('appearance.hideEpisodeSpoilerInfo');
    assert.equal(await evaluate('stored.me.hideEpisodeSpoilerInfo'), true);
    assert.deepEqual(await sent(), []);

    // Libraries: their order, their first page, and what stays out of the home.
    await go('home');
    const libraries = () => evaluate(`[...document.querySelectorAll('.tgs-fold-name')].map(node => node.textContent)`);
    // The client's own list of home folders is on this page too, with buttons of the same names.
    await evaluate(`document.querySelector('.tgs-fold [aria-label="下移：番剧"]').click()`);
    await wait(20);
    assert.deepEqual(await sent(), saved({OrderedViews: ['music-guid', 'anime-guid', 'sets-guid']}));
    assert.deepEqual(await libraries(), ['音乐', '番剧', '合集']);
    assert.equal(await evaluate(`document.activeElement.getAttribute('aria-label')`), '下移：番剧', 'the moved library keeps the keyboard');
    await choose('home.landing-music-guid', '艺术家');
    assert.equal(await evaluate(`stored.me['landing-music-guid']`), 'artists');
    assert.match(await evaluate(`document.querySelector('.tgs-fold-state').textContent`), /先看「艺术家」/);
    assert.equal(await evaluate(`${field('home.LatestItemsExcludes.anime-guid')}.checked`), false);
    await toggle('home.LatestItemsExcludes.anime-guid');
    assert.deepEqual(await sent(), saved({LatestItemsExcludes: []}));

    // The account: names are text, a password is compared before it is sent, the picture becomes a JPEG.
    await go('account');
    assert.equal(await evaluate(`document.querySelector('.tgs-person-name').textContent`), '<b>大河</b>');
    const password = async (next, again) => { await evaluate(`(() => { const inputs = document.querySelectorAll('[data-setting="account.password"] input'); inputs[0].value = ${JSON.stringify(next)}; inputs[1].value = ${JSON.stringify(again)}; inputs[0].form.requestSubmit(); })()`); await wait(60); };
    assert.equal(await evaluate(`document.querySelectorAll('[data-setting="account.password"] input').length`), 2, 'current servers do not ask for the old password');
    await password('one', 'two');
    assert.match(await said(), /不一样/);
    assert.deepEqual(await sent(), []);
    await password('one', 'one');
    assert.deepEqual(await sent(), [['password', 'me', '', 'one']]);
    await evaluate(`(() => { const input = ${field('account.pin')}; input.value = '12a4'; input.form.requestSubmit(); })()`);
    await wait(20);
    assert.deepEqual(await sent(), []);
    await evaluate(`(() => { const input = ${field('account.pin')}; input.value = '1234'; input.form.requestSubmit(); })()`);
    await wait(20);
    assert.deepEqual(await sent(), [['pin', 'me', '1234']]);
    await evaluate(`(async () => { const canvas = Object.assign(document.createElement('canvas'), {width: 60, height: 40}); canvas.getContext('2d').fillRect(0, 0, 60, 40);
        const files = new DataTransfer(); files.items.add(new File([await new Promise(resolve => canvas.toBlob(resolve, 'image/webp'))], 'me.webp', {type: 'image/webp'}));
        const input = document.querySelector('.tgs-person input'); input.files = files.files; input.dispatchEvent(new Event('change')); })()`);
    await until(`sent.some(entry => entry[0] === 'image')`, 'the picture');
    assert.deepEqual(await sent(), [['image', 'me', 'Primary', 'image/jpeg', 'avatar.jpeg']]);
    await choose('account.autoLogin', '总是用「小朋友」');
    assert.equal(await evaluate('stored.device.autoLogin'), 'server|kid');
    await press('退出登录');
    assert.deepEqual(await evaluate('shownPages'), [], 'asked first');
    await press('退出登录');
    assert.deepEqual(await evaluate('shownPages.splice(0)'), ['logout server']);

    // Notifications are read when their page opens.
    await go('notifications');
    await until(`document.querySelector('.tgs-entry')`, 'the notifications');
    assert.deepEqual(await evaluate(`[document.querySelector('.tgs-entry-name').textContent, document.querySelector('.tgs-entry .tgs-help').textContent]`), ['<i>邮件</i>', '媒体库']);
    await sent();
    await press('删除');
    assert.deepEqual(await sent(), [], 'asked first');
    await press('删除');
    assert.deepEqual((await sent())[0], ['delete', ['n1']]);

    // The search covers these pages too.
    await evaluate(`(() => { const search = document.querySelector('.tgs-search'); search.value = '跳过片头'; search.dispatchEvent(new Event('input')); })()`);
    assert.deepEqual(await evaluate(`[...document.querySelectorAll('.tgs-setting')].filter(row => row.offsetHeight > 0).map(row => row.dataset.setting)`), ['playback.IntroSkipMode']);

    // Server pages only where Emby has a route to them.
    const links = () => evaluate(`[...document.querySelectorAll('.tgs-nav-item[data-leaves]')].map(node => node.querySelector('.tgs-nav-text').textContent)`);
    assert.deepEqual(await links(), []);
    await evaluate(`panel.dispose(); routes.add('/configurationpage').add('/dashboard'); openSettings('playback')`);
    await until(`document.querySelectorAll('.tgs-nav-item[data-leaves]').length === 2`, 'the server pages');
    assert.deepEqual(await links(), ['皮肤插件', '管理 Emby 服务器']);
    await evaluate(`document.querySelector('.tgs-nav-item[data-leaves]').click()`);
    assert.deepEqual(await evaluate('shownPages.splice(0)'), ['configurationpage?name=skin&userId=me']);

    // Another person's pages: the account's options only, and theirs.
    await evaluate(`panel.dispose(); sent.length = 0; openSettings('playback', 'kid')`);
    await ready();
    assert.equal(await evaluate(`document.querySelector('.tgs-title').textContent`), '小朋友的设置');
    assert.deepEqual(await evaluate(`[...document.querySelectorAll('.tgs-nav-item[data-section]')].map(item => item.dataset.section)`),
        ['appearance', 'home', 'playback', 'audio', 'subtitles', 'account', 'notifications']);
    assert.deepEqual(await evaluate(`['audio.exclusive', 'appearance.language', 'playback.bitrate.wan.Video', 'account.autoLogin', 'account.logout'].filter(key => document.querySelector('[data-setting="' + key + '"]'))`), [],
        'nothing of this device and its sign-in is in them');
    await toggle('appearance.hideEpisodeSpoilerInfo');
    await toggle('playback.EnableNextEpisodeAutoPlay');
    assert.equal(await evaluate('stored.kid.hideEpisodeSpoilerInfo'), true);
    assert.deepEqual(await sent(), [['account of', 'kid'], ['configuration', 'kid', {EnableNextEpisodeAutoPlay: false}]]);

    // Servers before 4.8 ask for the current password.
    await evaluate(`panel.dispose(); version = '4.7.14.0'; openSettings('account')`);
    await ready();
    assert.deepEqual(await evaluate(`[document.querySelectorAll('[data-setting="account.password"] input').length, !!document.querySelector('[data-setting="account.pin"]')]`), [3, false]);

    // An account that cannot be read leaves the client's settings in use and can be asked again.
    await evaluate(`panel.dispose(); window.readUser = server.getUser; server.getUser = async () => { throw Error('offline'); }; openSettings('audio')`);
    await until(`[...document.querySelectorAll('.tgs-section.active button')].some(node => node.textContent === '重新读取')`, 'the retry');
    assert.equal(await evaluate(`!!document.querySelector('[data-setting="audio.exclusive"]')`), true);
    await evaluate('server.getUser = readUser');
    await press('重新读取');
    await ready();
    await evaluate('panel.dispose()');
    assert.deepEqual(await evaluate(`[document.querySelectorAll('#tigerest-settings-overlay').length, [...document.querySelectorAll('style')].filter(node => node.textContent.includes('.tgs-')).length]`), [0, 0], 'nothing is left behind');
    console.log('Emby settings: languages, refusals, quality, libraries, account, notifications, search, server pages, another person, older servers and retry passed');
}).catch(error => { console.error(error); process.exitCode = 1; });

const DEFAULT_LOCAL_SERVER_IP = '192.168.5.150';
const DEFAULT_LOCAL_SERVER = `http://${DEFAULT_LOCAL_SERVER_IP}:8095/`;
const DEFAULT_REMOTE_SERVER = 'https://nas.tigerest.top:18445/';
const descriptions = {
    tigerest: '连接大河李斯特专属 EMBY 服务器。服务器访问权限及说明详见 B站充电页面。',
    custom: '连接你自己搭建的 Emby 或 Jellyfin 服务器。本应用只是播放器，不包含服务器，也不提供自建服务器的影视资源。',
};
const el = id => document.getElementById(id);
let isConnecting = false;
let connectionGeneration = 0;
let mode = '';
const explicitChoice = /(?:^|[?&])choose=1(?:&|$)/.test(window.location.search || '');
let editingAddress = false;
let committingSelection = false;
let choiceProblem = false;   // the line under the choices says what went wrong
// Clients that play local files (Windows and the Mac) open on a screen asking
// how the client will be used; the others go straight to the servers.
let usageAvailable = false;
// Remembered servers (native/serverHistory.js): the card being connected, the
// card whose address is being edited, and per-card connection errors.
let listConnecting = null;
let replacingKey = null;
const cardErrors = new Map();
const cardLines = new Map();

// When a server that did not answer may be asked again: ever less often while it stays away. The same rule as
// AddressRules::Schedule and the phones' Repeats.kt, with the cases of tests/fixtures/address_cases.json. In milliseconds.
class Schedule {
    fails = 0; next = 0; began = -1; running = false;
    start(cause, now, watched = true) {
        if (this.running) return 'join';
        if (cause === 'viewer' || cause === 'network' && (this.began < 0 || now - this.began >= Schedule.waits[0])) { this.fails = 0; this.next = now; }
        else if (now < this.next || cause === 'timer' && !watched) return 'wait';
        this.running = true;
        this.began = now;
        return 'start';
    }
    end(how, now) {
        const wait = Schedule.waits[Math.min(this.fails, Schedule.waits.length - 1)];
        this.running = false;
        this.next = now + (how === 'server-there' ? Math.max(wait, Schedule.serverThere) : wait);
        // Without a network nobody was asked.
        if (how !== 'offline') ++this.fails;
    }
}
Schedule.waits = [15, 15, 15, 30, 30, 60, 60, 120, 300].map(seconds => seconds * 1000);
Schedule.serverThere = 60000;

// The failed attempt that is made again by itself while its error is on the screen, or null. The viewer has only to
// touch something, and nothing happens by itself any more.
let repeats = null;
const NO_ANSWER = '连不上服务器。可能没有开机，或者网络断了。', NO_NETWORK = '没有连上网络。', BY_ITSELF = '会自动再试。';
// The server answers, but keeps its web page shut. 'no-page': the one just chosen. 'no-page-here': the one in use.
const NO_PAGE = '这台服务器没有开放网页端，暂时打不开。大河影院正在更新这一块，日后会支持。';

// place: where the error stands. `line` finds it, `keep` remembers the words for the next drawing, `button` stands behind them.
const formPlace = {line: () => el('connection-error')};
const cardPlace = key => ({line: () => cardLines.get(key), keep: text => cardErrors.set(key, text)});
function say(place, text, first = false) {
    place.keep?.(text);
    const line = place.line();
    if (!line) return;
    const focused = place.button && document.activeElement === place.button;
    // Said again and again from here on: that must not interrupt a screen reader each time.
    if (!first) line.setAttribute('role', 'status');
    line.textContent = text;
    if (place.button) line.append(place.button);
    if (focused) place.button.focus();
}
// `calm`: the words once nothing is repeated any more.
function repeatLater(attempt, trouble, calm) {
    const first = repeats !== attempt;
    repeats = attempt;
    attempt.calm = calm;
    attempt.plan.end(trouble === 'offline' ? 'offline' : 'silent', Date.now());
    say(attempt.place, trouble === 'offline' ? `没有连上网络，连上以后${BY_ITSELF}` : calm + BY_ITSELF, first);
    attempt.timer = setTimeout(() => askAgain('timer'), Math.max(0, attempt.plan.next - Date.now()));
}
async function askAgain(cause) {
    const attempt = repeats;
    if (!attempt) return;
    const may = attempt.plan.start(cause, Date.now(), !document.hidden);
    if (may === 'join') return;
    clearTimeout(attempt.timer);
    if (may === 'wait') {
        // Nobody looks: it goes on when the page is seen again.
        if (!document.hidden) attempt.timer = setTimeout(() => askAgain('timer'), Math.max(0, attempt.plan.next - Date.now()));
        return;
    }
    if (window.navigator?.onLine !== false) say(attempt.place, '服务器没有回应，正在再试…');
    let servers = attempt.servers;
    if (attempt.mode === 'tigerest') {
        // The computer may have come home meanwhile.
        const onLan = await window.api.system.isAddressOnLocalSubnet(DEFAULT_LOCAL_SERVER_IP);
        if (repeats !== attempt) return;
        servers = onLan ? [DEFAULT_LOCAL_SERVER, DEFAULT_REMOTE_SERVER] : [DEFAULT_REMOTE_SERVER];
    }
    return connectServers(servers, {card: attempt.card, mode: attempt.mode, replacing: attempt.replacing, again: attempt});
}
function stopRepeats() {
    const attempt = repeats;
    if (!attempt) return;
    repeats = null;
    clearTimeout(attempt.timer);
    if (!attempt.plan.running) return;
    ++connectionGeneration;
    window.jmpCheckServerConnectivity.abort?.();
    window.api?.system.cancelServerConnectivity();
}
function letGo() {
    const attempt = repeats;
    if (!attempt) return;
    stopRepeats();
    const {place, calm} = attempt, before = place.line()?.textContent;
    place.keep?.(calm);
    // Shorter words move what stands below them: not between the press and the release of a button.
    setTimeout(() => { if (before && place.line()?.textContent === before) say(place, calm); }, 300);
}
document.addEventListener('pointerdown', letGo, true);
document.addEventListener('keydown', event => { if (!['Shift', 'Control', 'Alt', 'Meta'].includes(event.key)) letGo(); }, true);
document.addEventListener('visibilitychange', () => { if (!document.hidden) askAgain('timer'); });
window.addEventListener?.('online', () => askAgain('network'));

// One screen shows at a time; none before the native API tells which is first.
const screens = {usage: 'usage-choice', local: 'local-choice', servers: 'server-choice', form: 'connect-form'};
function showScreen(name) {
    const names = Object.keys(screens), before = names.findIndex(screen => !el(screens[screen]).hidden);
    for (const [screen, id] of Object.entries(screens)) el(id).hidden = screen !== name;
    // The links under the page belong to the server screens; the local screen
    // has its own buttons.
    el('client-actions').hidden = !['servers', 'form'].includes(name);
    // The clients inject native/liveMotion.js; a later screen comes from the right, an earlier one from the left.
    const step = names.indexOf(name) - before;
    if (step) window.TigerestMotion?.enter(el(screens[name]), before < 0 ? {y: 14, time: 240} : {x: Math.sign(step) * 28, time: 240});
}

function cancelServerSwitch() {
    if (committingSelection) return;
    cancelConnection();
    if (explicitChoice && window.history.length > 1) window.history.back();
    else showChoices();
}
// Used by Android's hardware/gesture Back before WebView history handling.
window.tigerestServerSelectionBack = () => {
    if (committingSelection) return true;
    if (listConnecting) { cancelConnection(); return true; }
    if (!el('connect-form').hidden) { showChoices(); return true; }
    if (explicitChoice && window.history.length > 1) { cancelServerSwitch(); return true; }
    return false;
};
// reason: what is wrong with the server in use, whose page did not come. Without one it is the server just chosen.
window.tigerestServerSelectionFailed = (problem = '') => {
    committingSelection = false;
    showChoices();
    const reason = problem.startsWith('no-page') ? NO_PAGE : problem;
    const current = reason && problem !== 'no-page' && savedServers().find(server => server.current);
    // The phone hands over its words only. With these two nobody has answered.
    const trouble = {[NO_ANSWER]: 'no-answer', [NO_NETWORK]: 'offline'}[reason];
    const repeat = place => {
        const attempt = {place, plan: new Schedule(), servers: [current.address], card: current.mode === 'custom' ? current.key : null, mode: current.mode, replacing: null};
        attempt.plan.start('viewer', Date.now());
        repeatLater(attempt, trouble, reason);
    };
    if (current && current.mode === 'custom') {
        cardErrors.set(current.key, reason);
        renderSavedServers();
        if (trouble) repeat(cardPlace(current.key));
        return true;
    }
    el('choice-description').textContent = reason || '服务器网页加载失败，请重新选择服务器并检查地址。';
    choiceProblem = true;
    // Below a long list of servers it would not be seen.
    el('choice-description').scrollIntoView?.({block: 'nearest'});
    if (current) {
        const again = node('button', 'saved-server-action', '重试');
        again.type = 'button';
        again.addEventListener('click', () => chooseMode('tigerest'));
        el('choice-description').append(again);
        if (trouble) repeat({line: () => el('choice-description'), button: again});
    }
    return true;
};

async function editServerAddress() {
    const edit = window.tigerestAndroidApi?.system?.editServerAddress;
    if (!edit || editingAddress || isConnecting) return;
    editingAddress = true;
    try {
        const value = await edit(el('address').value);
        if (typeof value === 'string' && !el('connect-form').hidden) {
            el('address').value = value;
            el('connect-button').disabled = !value.trim();
        }
    } catch {
        el('connection-error').textContent = '无法打开地址编辑器，请重试。';
        el('connection-error').hidden = false;
    } finally { editingAddress = false; }
}

function normalizeServer(input) {
    let value = (input || '').trim();
    if (!value) throw new Error('请填写你的 Emby 或 Jellyfin 服务器地址。');
    if (!/^[a-z][a-z\d+.-]*:\/\//i.test(value)) value = 'http://' + value;
    let url;
    try { url = new URL(value); } catch { throw new Error('地址格式不正确，请填写完整的主机和端口。'); }
    if (!['http:', 'https:'].includes(url.protocol) || !url.hostname || url.username || url.password) {
        throw new Error('请使用 HTTP 或 HTTPS 服务器地址，不要在地址中填写账号密码。');
    }
    return url.href;
}

function isTigerestDefaultServer(server) {
    try {
        const url = new URL(normalizeServer(server));
        // A profile saved before the HTTPS address still counts, so it moves to the new one.
        return url.hostname === DEFAULT_LOCAL_SERVER_IP ? url.port === '8095'
            : url.hostname === 'nas.tigerest.top' && ['8095', '18445'].includes(url.port);
    } catch { return false; }
}

function setConnecting(active) {
    isConnecting = active;
    el('address').disabled = active;
    el('spinner').hidden = !active;
    el('connect-button').disabled = active || !el('address').value.trim();
    el('connect-button').textContent = active ? '正在连接…' : '连接服务器';
    el('connect-form').setAttribute('aria-busy', String(active));
}

function showManualConnection(address = '', error = '') {
    showScreen('form');
    el('title').textContent = mode === 'custom' ? '连接自建 Emby / Jellyfin 服务器' : '连接大河专属 EMBY';
    el('address').value = address;
    el('connection-error').setAttribute('role', 'alert');
    el('connection-error').textContent = error;
    el('connection-error').hidden = !error;
    el('connection-status').textContent = '';
    setConnecting(false);
    if (!window.tigerestAndroidApi?.system?.editServerAddress) el('address').focus();
}

function cancelConnection() {
    stopRepeats();
    ++connectionGeneration;
    window.jmpCheckServerConnectivity.abort?.();
    window.api?.system.cancelServerConnectivity();
    setConnecting(false);
    if (listConnecting) { listConnecting = null; renderSavedServers(); }
}

function showChoices() {
    if (committingSelection) return;
    cancelConnection();
    replacingKey = null;
    showScreen('servers');
    el('choice-description').textContent = '请选择你要连接的服务器。';
    choiceProblem = false;
    renderSavedServers();
}

// The first screen. Leaving the servers drops a connection still pending,
// like any other choice.
function showUsage() {
    if (committingSelection) return;
    cancelConnection();
    replacingKey = null;
    showScreen('usage');
}

function savedMode(address) {
    return address ? (isTigerestDefaultServer(address) ? 'tigerest' : 'custom') : '';
}

// The server in use before this choice (the startup target).
function currentServer() {
    const main = window.jmpInfo.settings.main, address = main.userWebClient || '';
    return {address, mode: main.serverConnectionMode || savedMode(address)};
}

function savedServers() {
    const main = window.jmpInfo.settings.main, current = currentServer();
    return window.TigerestServerHistory?.list(main.knownServers || '', {current: current.address, mode: current.mode}) || [];
}

function node(tag, className, text) {
    const element = document.createElement(tag);
    if (className) element.className = className;
    if (text) element.textContent = text;
    return element;
}

function displayAddress(address) {
    try {
        const url = new URL(address);
        return (url.protocol === 'https:' ? 'https://' : '') + url.host + url.pathname.replace(/\/$/, '');
    } catch { return address; }
}

// Self-hosted servers this profile has opened. Names come from the servers
// and are rendered as text only.
function renderSavedServers() {
    const servers = savedServers();
    el('tigerest-current').hidden = !servers.some(server => server.mode === 'tigerest' && server.current);
    const items = servers.filter(server => server.mode === 'custom').map(server => {
        const busy = listConnecting === server.key, error = cardErrors.get(server.key) || '';
        const label = server.name || displayAddress(server.address);
        const item = node('li', 'saved-server' + (server.current ? ' is-current' : ''));
        item.dataset.key = server.key;
        const open = node('button', 'saved-server-open');
        open.type = 'button';
        open.disabled = isConnecting || committingSelection;
        const kind = server.kind === 'jellyfin' ? 'Jellyfin' : server.kind === 'emby' ? 'Emby' : '';
        open.append(node('span', 'saved-server-name', label),
            node('span', 'saved-server-meta', [kind, server.name && displayAddress(server.address)].filter(Boolean).join(' · ') || '连接后识别服务器类型'));
        if (server.current) open.append(node('span', 'saved-server-tag', '当前'));
        open.setAttribute('aria-label', `连接 ${label}${server.current ? '（当前服务器）' : ''}`);
        open.addEventListener('click', () => connectSaved(server));
        const status = node('p', 'saved-server-status' + (error ? ' is-error' : ''), busy ? '正在连接…' : error);
        status.setAttribute('role', error ? 'alert' : 'status');
        status.hidden = !busy && !error;
        cardLines.set(server.key, status);
        const actions = node('div', 'saved-server-actions'), confirm = node('div', 'saved-server-confirm');
        confirm.hidden = true;
        const action = (text, handler, extra = '') => {
            const button = node('button', 'saved-server-action' + extra, text);
            button.type = 'button';
            button.disabled = isConnecting || committingSelection;
            button.addEventListener('click', handler);
            return button;
        };
        if (busy) {
            const cancel = action('取消', () => cancelConnection());
            cancel.disabled = false;
            actions.append(cancel);
        } else {
            if (error) actions.append(action('重试', () => connectSaved(server)));
            actions.append(action('编辑地址', () => editSaved(server)));
        }
        // The current server is the startup target and cannot be removed.
        if (!server.current && !busy) {
            const remove = action('移除', () => { actions.hidden = true; confirm.hidden = false; keep.focus(); }, ' is-danger');
            const keep = action('保留', () => { confirm.hidden = true; actions.hidden = false; remove.focus(); });
            confirm.append(node('p', '', `从列表移除“${label}”？不会退出登录，也不会删除服务器上的内容。`),
                action('确认移除', () => forgetSaved(server.key), ' is-danger'), keep);
            actions.append(remove);
        }
        item.append(open, status, actions, confirm);
        return item;
    });
    const list = el('saved-server-list'), first = !list.childElementCount;
    const fill = () => { list.replaceChildren(...items); el('saved-servers').hidden = !items.length; };
    // A removed server leaves a gap; the others close it.
    if (first || !window.TigerestMotion) fill();
    else window.TigerestMotion.flow(list, item => item.dataset.key, fill);
    if (first) window.TigerestMotion?.arrive(list.children);
}

function connectSaved(server) {
    if (isConnecting || committingSelection) return;
    mode = 'custom';
    replacingKey = null;
    cardErrors.delete(server.key);
    return connectServers([server.address], {card: server.key, mode: 'custom', replacing: null});
}

function editSaved(server) {
    if (isConnecting || committingSelection) return;
    stopRepeats();
    mode = 'custom';
    cardErrors.delete(server.key);
    showManualConnection(server.address);
    replacingKey = server.key;
}

function forgetSaved(key) {
    const main = window.jmpInfo.settings.main;
    stopRepeats();
    cardErrors.delete(key);
    main.knownServers = window.TigerestServerHistory.forget(main.knownServers || '', key);
    renderSavedServers();
    const next = el('saved-server-list').querySelector?.('.saved-server-open');
    (next || el('choose-custom')).focus();
}

// Each attempt keeps the mode and replaced record it started with; any later
// choice, Back or cancel bumps the generation so this attempt's answer is ignored.
// again: the attempt this one repeats by itself. It leaves the page alone until the server has answered.
async function connectServers(servers, {card = null, mode: attemptMode = mode, replacing = replacingKey, again = null} = {}) {
    if (isConnecting || committingSelection) return;
    if (!again) stopRepeats();
    const generation = ++connectionGeneration;
    const show = () => {
        setConnecting(true);
        if (card) { listConnecting = card; renderSavedServers(); }
        el('connection-error').hidden = true;
    };
    if (!again) show();
    const attempt = again || {plan: new Schedule(), servers, card, mode: attemptMode, replacing, place: card ? cardPlace(card) : formPlace};
    if (!again) attempt.plan.start('viewer', Date.now());
    let error = '', trouble = '';
    for (const input of [...new Set(servers)]) {
        if (generation !== connectionGeneration) return;
        try {
            const server = normalizeServer(input);
            const connecting = () => { el('address').value = server; el('connection-status').textContent = `正在连接 ${server}`; };
            if (!again) connecting();
            const resolvedUrl = await window.jmpCheckServerConnectivity(server, !!again);
            if (generation !== connectionGeneration) return;
            // From here on it is a connection like any other.
            if (again) { again = repeats = null; show(); connecting(); }
            if (window.api.system.finishServerSelection) {
                // Native code owns the settings/navigation transaction and its
                // rollback. A cancel must not split those two operations. The
                // remembered list is committed only once the server page loads.
                committingSelection = true;
                const main = window.jmpInfo.settings.main;
                // A host that sends http on to https is remembered by its https address.
                const address = /^http:/i.test(server) && /^https:/i.test(resolvedUrl) ? resolvedUrl.replace(/web\/index\.html.*$/, '') : server;
                const remembered = window.TigerestServerHistory && 'knownServers' in main
                    ? window.TigerestServerHistory.remember(main.knownServers || '', {mode: attemptMode, address, replacing: replacing || (address !== server ? card : null), current: currentServer()}) : '';
                const accepted = await window.api.system.finishServerSelection(address, attemptMode, resolvedUrl, remembered);
                if (accepted === false) throw new Error('无法切换服务器，请重试');
                return;
            }
            // Keep the address and external port chosen by this user.
            window.jmpInfo.settings.main.userWebClient = server;
            window.jmpInfo.settings.main.serverConnectionMode = attemptMode;
            window.location = resolvedUrl;
            return;
        } catch (failure) {
            committingSelection = false;
            if (generation !== connectionGeneration) return;
            error = failure.message || '无法连接服务器';
            trouble = failure.trouble || '';
        }
    }
    const opened = attemptMode === 'tigerest' || card || trouble && savedServers().some(server => normalizeServer(server.address) === normalizeServer(servers[0]));
    const message = trouble === 'offline' ? NO_NETWORK : trouble !== 'no-answer' ? `${error}。请检查地址、端口及当前网络是否能访问该服务器。`
        : opened ? NO_ANSWER : '连不上服务器。请检查地址和端口；也可能是服务器没有开机，或者网络断了。';
    if (again) {
        // The server has answered, though not as one should: that is for the viewer to see to.
        if (trouble) repeatLater(again, trouble, message);
        else { repeats = null; say(again.place, message); }
        return;
    }
    if (card) {
        // A saved server that is offline keeps its card and the rest of the list.
        cardErrors.set(card, message);
        setConnecting(false);
        listConnecting = null;
        renderSavedServers();
    } else showManualConnection(el('address').value, message);
    if (trouble) repeatLater(attempt, trouble, message);
}

async function chooseMode(selected) {
    if (committingSelection) return;
    // A new choice supersedes any connection still pending, e.g. a saved card.
    cancelConnection();
    mode = selected;
    replacingKey = null;
    const saved = window.jmpInfo.settings.main.userWebClient || '';
    showManualConnection(mode === 'custom' && !isTigerestDefaultServer(saved) ? saved : '');
    if (mode === 'tigerest') {
        const generation = connectionGeneration;
        const onLan = await window.api.system.isAddressOnLocalSubnet(DEFAULT_LOCAL_SERVER_IP);
        if (generation !== connectionGeneration || mode !== 'tigerest') return;
        await connectServers(onLan ? [DEFAULT_LOCAL_SERVER, DEFAULT_REMOTE_SERVER] : [DEFAULT_REMOTE_SERVER], {mode: 'tigerest', replacing: null});
    }
}

for (const selected of ['tigerest', 'custom']) {
    const button = el(`choose-${selected}`);
    button.addEventListener('click', () => chooseMode(selected));
    for (const event of ['mouseenter', 'focus']) {
        // What went wrong stays, with its 重试: a mouse on its way over a card does not wipe it away.
        button.addEventListener(event, () => { if (!choiceProblem) el('choice-description').textContent = descriptions[selected]; });
    }
}
el('connect-form').addEventListener('submit', event => {
    event.preventDefault();
    if (!isConnecting) return connectServers([el('address').value]);
});
el('address').addEventListener('input', () => {
    if (!isConnecting) el('connect-button').disabled = !el('address').value.trim();
});
el('back-button').addEventListener('click', showChoices);
// A screen the user opens takes the focus on its heading, so the keyboard
// continues from that screen instead of from the control that just went away.
el('choose-local').addEventListener('click', () => { showScreen('local'); el('local-title').focus(); });
el('choose-server').addEventListener('click', () => { showChoices(); el('choice-title').focus(); });
for (const id of ['local-back-button', 'server-back-button']) {
    el(id).addEventListener('click', () => { showUsage(); el('usage-title').focus(); });
}
el('cancel-switch-button').addEventListener('click', cancelServerSwitch);
el('address').addEventListener('click', editServerAddress);
el('address').addEventListener('keydown', event => {
    if (window.tigerestAndroidApi?.system?.editServerAddress && ['Enter', ' '].includes(event.key)) {
        event.preventDefault(); editServerAddress();
    }
});
for (const id of ['offline-button', 'open-offline-media']) el(id).addEventListener('click', () => window.tigerestOpenOfflineLibrary());
for (const id of ['local-files-button', 'open-local-files']) el(id).addEventListener('click', () => window.tigerestOpenLocalFiles?.());
el('settings-button').addEventListener('click', () => window.tigerestOpenMpvSettings?.('main'));
document.addEventListener('keydown', event => {
    if (committingSelection && event.key === 'Escape') { event.preventDefault(); return; }
    if (event.key === 'Escape' && listConnecting) {
        event.preventDefault();
        cancelConnection();
    } else if (event.key === 'Escape' && isConnecting) {
        event.preventDefault();
        cancelConnection();
        showManualConnection(el('address').value);
    }
});

(async () => {
    // A server switch and the mobile clients always start on the servers. The
    // desktop's first screen depends on the native API: only the logo shows
    // until it answers.
    const mobile = !!window.tigerestAndroidApi || !!window.tigerestIPadApi;
    showScreen(explicitChoice || mobile ? 'servers' : '');
    el('choose-tigerest').disabled = el('choose-custom').disabled = true;
    await window.apiPromise;
    el('choose-tigerest').disabled = el('choose-custom').disabled = false;
    usageAvailable = !!window.tigerestLocalPlayerAvailable?.();
    el('server-back-button').hidden = !usageAvailable;
    el('cancel-switch-button').hidden = !explicitChoice || window.history.length < 2;
    el('local-files-button').hidden = !usageAvailable;
    // The Mac's file panel has no address bar: a share is connected in Finder first.
    const mac = window.api.system.isMacos === true;
    el('share-help-windows').hidden = mac;
    el('share-help-mac').hidden = !mac;
    // Before a server page there is no other way into the desktop settings.
    el('settings-button').hidden = !window.tigerestOpenMpvSettings || mobile;
    if (window.tigerestAndroidApi?.system?.editServerAddress) {
        el('address').readOnly = true;
        el('address').setAttribute('aria-haspopup', 'dialog');
    }
    const main = window.jmpInfo.settings.main;
    const saved = main.userWebClient || '';
    mode = main.serverConnectionMode || savedMode(saved);
    renderSavedServers();
    const problem = await window.api.system.takeServerSelectionError?.();
    // 'choose': the viewer gave up on a server that was still opening. The one in use before is not opened in its place.
    if (problem && problem !== 'choose') return window.tigerestServerSelectionFailed(typeof problem === 'string' ? problem : '');
    if (problem || explicitChoice) return showChoices();
    // Opened with a video file, the client is a local player: no server
    // connects until the user chooses one.
    if (await window.api.system.startedWithLocalFiles?.()) {
        if (usageAvailable) {
            el('local-notice').hidden = false;
            return showScreen('local');
        }
        showChoices();
        el('choice-description').textContent = '正在作为本地播放器使用，没有连接媒体服务器。需要媒体库时，请选择要连接的服务器。';
        return;
    }
    if (!['tigerest', 'custom'].includes(mode)) return usageAvailable ? showUsage() : showChoices();
    main.serverConnectionMode = mode;
    showManualConnection(saved);
    if (mode === 'custom') {
        if (saved) await connectServers([saved]);
    } else {
        const generation = connectionGeneration;
        const onLan = await window.api.system.isAddressOnLocalSubnet(DEFAULT_LOCAL_SERVER_IP);
        if (generation !== connectionGeneration || mode !== 'tigerest') return;
        await connectServers(onLan ? [DEFAULT_LOCAL_SERVER, DEFAULT_REMOTE_SERVER] : [DEFAULT_REMOTE_SERVER]);
    }
})();

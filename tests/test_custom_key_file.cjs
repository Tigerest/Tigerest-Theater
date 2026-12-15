// The user's own key file, input-custom.conf, in the shipped Windows client with
// real libmpv playback: the player reads it when it is saved, its keys run their
// mpv commands instead of the actions, lines it cannot bind are reported, and
// "set window-scale" resizes the client's own window (normal, maximized and
// fullscreen), measured with Win32. Isolated profile; no Emby server.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {spawnSync} = require('node:child_process');
const {setTimeout: delay} = require('node:timers/promises');
const withBrowser = require('./community_browser.cjs');
// keypress and set need the raw mpv commands, which the client gives pages in automated tests only.
process.env.TIGEREST_MPV_TEST_COMMANDS = '1';

const W = 640, H = 360;
const frame = Buffer.alloc(W * H * 3 / 2, 128);
frame.fill(60, 0, W * H);
const video = Buffer.concat([Buffer.from(`YUV4MPEG2 W${W} H${H} F24:1 Ip A1:1 C420jpeg\n`),
    ...Array.from({length: 48}, () => Buffer.concat([Buffer.from('FRAME\n'), frame]))]);
const routes = {
    '/': {type: 'text/html', body: '<!doctype html><title>Custom key file</title>'},
    '/clip.y4m': {type: 'video/x-yuv4mpeg', body: video}
};

// The client's main window: its client area in device pixels, whether it is maximized, its DPI.
const WIN32 = `
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices; using System.Text;
public static class TigerestWin {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc f, IntPtr l);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr h, uint cmd);
  [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
  public struct RECT { public int L, T, R, B; }
  public static IntPtr Find(uint pid) {
    // Per-monitor aware: sizes in device pixels, not scaled for a DPI-unaware caller.
    SetThreadDpiAwarenessContext(new IntPtr(-4));
    IntPtr best = IntPtr.Zero; long area = -1;
    EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p);
      if (p == pid && IsWindowVisible(h) && GetWindow(h, 4) == IntPtr.Zero) { RECT r; GetClientRect(h, out r);
        long a = (long)(r.R - r.L) * (r.B - r.T); if (a > area) { area = a; best = h; } }
      return true; }, IntPtr.Zero);
    return best;
  }
}
'@
`;
function win32(pid, action = '') {
    const script = WIN32 + `$h=[TigerestWin]::Find(${pid}); if($h -eq [IntPtr]::Zero){'{}';exit}
${action}
$r=New-Object TigerestWin+RECT; [void][TigerestWin]::GetClientRect($h,[ref]$r)
'{"w":'+($r.R-$r.L)+',"h":'+($r.B-$r.T)+',"maximized":'+([TigerestWin]::IsZoomed($h).ToString().ToLower())+',"dpi":'+[TigerestWin]::GetDpiForWindow($h)+'}'`;
    const result = spawnSync('powershell.exe', ['-NoProfile', '-NonInteractive', '-EncodedCommand',
        Buffer.from(script, 'utf16le').toString('base64')], {encoding: 'utf8'});
    const line = result.stdout.trim().split('\n').pop();
    if (!line?.startsWith('{"w"')) throw Error(`Win32 query failed: ${result.stdout}${result.stderr}`);
    return JSON.parse(line);
}

const near = (actual, expected, label) =>
    assert.ok(Math.abs(actual.w - expected.w) <= 2 && Math.abs(actual.h - expected.h) <= 2,
        `${label}: client area ${actual.w}x${actual.h}, expected ${expected.w}x${expected.h}`);

let measure = () => null;
async function until(check, label, tries = 80) {
    for (let i = 0; i < tries; i++) {
        const last = await check();
        if (last) return last;
        await delay(100);
    }
    throw Error(`${label} (now ${JSON.stringify(measure())})`);
}

// The client's log lines about window-scale and key files, for a failure.
function clientLog(profile) {
    const found = [];
    const walk = folder => {
        for (const entry of fs.readdirSync(folder, {withFileTypes: true})) {
            const full = path.join(folder, entry.name);
            if (entry.isDirectory()) walk(full);
            else if (/\.log$/.test(entry.name)) found.push(...fs.readFileSync(full, 'utf8').split('\n')
                .filter(line => /window-scale|input-custom|tigerest-window/.test(line)));
        }
    };
    walk(profile);
    return found.slice(-20).join('\n');
}

if (process.platform !== 'win32') {
    console.log('skipped: the window is measured with Win32');
    process.exit(0);
}

withBrowser(routes, async ({evaluate, process: child, profile}) => {
    const pid = child.pid;
    measure = () => win32(pid);
    try {
    await evaluate(`(async () => {
        await window.initCompleted;
        let visible = false, position = 0;
        window.fixturePosition = () => position;
        api.player.windowVisible.connect(value => visible = value);
        api.player.positionUpdate.connect(value => position = value);
        await api.window.beginPlaybackSession();
        if (!await api.player.load(location.origin + '/clip.y4m', {autoplay: true}, {type: 'video', frameRate: 24}, null, null))
            throw Error('native load rejected');
        await api.player.userCommand('set loop-file inf');
        for (let i = 0; i < 180 && !(visible && position > 0); i++) await new Promise(resolve => setTimeout(resolve, 50));
        if (!(visible && position > 0)) throw Error('video was not visibly playing');
        return true;
    })()`);
    const state = () => evaluate('api.player.shortcutState()');
    const press = key => evaluate(`api.player.userCommand(${JSON.stringify('keypress ' + key)}).then(() => true)`);
    const before = await state();
    assert.equal(before.customExists, false, 'a new profile has no key file');
    assert.deepEqual(before.customBindings, []);
    assert.match(before.customPath, /input-custom\.conf$/);

    // Saved by the user, as an editor would: the player reads it within a moment.
    fs.writeFileSync(before.customPath, ['# 测试用的按键', '1 set window-scale 1.0', '2 set window-scale 2.0',
        '3 no-osd set window-scale 0.5', 'p show-text custom-p', 'MBTN_LEFT cycle pause', 'Alt+F4 quit', ''].join('\r\n'));
    const loaded = await until(async () => { const s = await state(); return s.customBindings.length === 4 && s; },
        'the saved key file was not read');
    assert.equal(loaded.customExists, true);
    assert.deepEqual(loaded.customBindings.map(b => [b.key, b.command, b.line]),
        [['1', 'set window-scale 1.0', 2], ['2', 'set window-scale 2.0', 3], ['3', 'no-osd set window-scale 0.5', 4],
            ['p', 'show-text custom-p', 5]]);
    assert.deepEqual(loaded.customProblems.map(p => p.line), [6, 7]);
    const pause = loaded.actions.find(action => action.id === 'pause');
    assert.ok(pause.keys.includes('p'), 'the action keeps its setting; the file only wins in the player');

    // p is the pause key by default; the file's command runs instead.
    const position = await evaluate('fixturePosition()');
    await press('p');
    await delay(700);
    assert.ok(await evaluate('fixturePosition()') > position, 'p no longer pauses');

    // window-scale with mpv's hidpi-window-scale off: the video in device pixels, 1:1.
    await evaluate(`api.player.userCommand('set hidpi-window-scale no').then(() => true)`);
    const start = win32(pid);
    assert.ok(start.w > 0, 'the client window was found');
    const scale = start.dpi / 96;
    await press('1');
    near(await until(() => { const r = win32(pid); return Math.abs(r.w - W) <= 2 && r; }, '1 did not resize the window', 30),
        {w: W, h: H}, 'window-scale 1.0');
    await press('2');
    near(await until(() => { const r = win32(pid); return Math.abs(r.w - 2 * W) <= 2 && r; }, '2 did not resize the window', 30),
        {w: 2 * W, h: 2 * H}, 'window-scale 2.0');
    // With hidpi-window-scale on, the size counts in the window system's units.
    await evaluate(`api.player.userCommand('set hidpi-window-scale yes').then(() => true)`);
    const half = {w: Math.round(W / 2 * scale), h: Math.round(H / 2 * scale)};
    await press('3');
    near(await until(() => { const r = win32(pid); return Math.abs(r.w - half.w) <= 2 && r; }, '3 did not resize the window', 30),
        half, 'window-scale 0.5 with hidpi-window-scale');
    await evaluate(`api.player.userCommand('set hidpi-window-scale no').then(() => true)`);

    // Maximized: restored first, then sized.
    assert.equal(win32(pid, '[void][TigerestWin]::ShowWindow($h,3)').maximized, true);
    await press('1');
    const restored = await until(() => { const r = win32(pid); return !r.maximized && Math.abs(r.w - W) <= 2 && r; },
        'a maximized window was not restored and sized', 30);
    near(restored, {w: W, h: H}, 'window-scale 1.0 from maximized');

    // Fullscreen: stays fullscreen, and takes the size when it leaves.
    await evaluate('api.window.setFullScreen(true).then(() => true)');
    await until(() => evaluate('api.window.isFullScreen()'), 'fullscreen did not start', 30);
    await delay(500);
    const full = win32(pid);
    await press('2');
    await delay(800);
    assert.equal(await evaluate('api.window.isFullScreen()'), true, 'window-scale keeps fullscreen');
    near(win32(pid), full, 'fullscreen keeps its size');
    await evaluate('api.window.setFullScreen(false).then(() => true)');
    near(await until(() => { const r = win32(pid); return Math.abs(r.w - 2 * W) <= 2 && r; },
        'leaving fullscreen did not apply the size', 30), {w: 2 * W, h: 2 * H}, 'window-scale 2.0 after fullscreen');

    // Removed: the actions have their keys back.
    fs.unlinkSync(before.customPath);
    await until(async () => { const s = await state(); return s.customBindings.length === 0 && !s.customExists; },
        'removing the key file was not noticed');
    const paused = await evaluate('fixturePosition()');
    await press('p');
    await delay(700);
    const later = await evaluate('fixturePosition()');
    assert.ok(Math.abs(later - paused) < 150, `p pauses again (${paused} -> ${later})`);
    console.log(JSON.stringify({passed: true, dpi: start.dpi, start, half, full}));
    } catch (error) {
        console.error(clientLog(profile));
        throw error;
    }
}, {visible: true, args: ['--log-level', 'debug']}).catch(error => { console.error(error); process.exit(1); });

'use strict';

// Integration regression: ask the real Chromium instance which GPU mode and
// arguments it received. A parser accepting --disable-gpu is not sufficient.
const assert = require('node:assert/strict');
const { spawn } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const net = require('node:net');
const { randomUUID } = require('node:crypto');
const { setTimeout: delay } = require('node:timers/promises');
const configVersion = JSON.parse(fs.readFileSync(path.resolve(__dirname,
    '../resources/settings/settings_description.json'), 'utf8')).find(section => section.section === '__meta__').version;

async function freePort() {
    const server = net.createServer();
    await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
    const port = server.address().port;
    await new Promise(resolve => server.close(resolve));
    return port;
}

async function systemInfo(url) {
    const socket = new WebSocket(url);
    try {
        await new Promise((resolve, reject) => {
            socket.addEventListener('open', resolve, { once: true });
            socket.addEventListener('error', reject, { once: true });
        });
        return await new Promise((resolve, reject) => {
            const timer = setTimeout(() => reject(new Error('SystemInfo timed out')), 10000);
            socket.addEventListener('message', event => {
                const message = JSON.parse(event.data);
                if (message.id !== 1) return;
                clearTimeout(timer);
                if (message.error) reject(new Error(JSON.stringify(message.error)));
                else resolve(message.result);
            });
            socket.send(JSON.stringify({ id: 1, method: 'SystemInfo.getInfo' }));
        });
    } finally {
        socket.close();
    }
}

async function run(executable, allowBrowserZoom, accelerated = false, fenceSync = true) {
    const root = fs.mkdtempSync(path.join(os.tmpdir(), 'tigerest-webengine-test-'));
    const id = randomUUID().replaceAll('-', '');
    const profile = path.join(root, 'profiles', id);
    fs.mkdirSync(profile, { recursive: true });
    fs.writeFileSync(path.join(profile, 'profile.json'), JSON.stringify({ name: `GpuTest-${id}` }));
    fs.writeFileSync(path.join(profile, 'Tigerest Theater.conf'), JSON.stringify({
        version: configVersion,
        sections: {
            main: { allowBrowserZoom, enableWindowsTrayIcon: false, nativePages: false },
            path: { startupurl_desktop: 'about:blank' },
        },
    }));
    const port = await freePort();
    const environment = { ...process.env, QTWEBENGINE_CHROMIUM_FLAGS: accelerated ? '' : '--disable-gpu-vsync' };
    // Exercise the shipped default, independent of earlier diagnostic runs.
    delete environment.TIGEREST_D3D11_PRODUCER_WAIT;
    delete environment.TIGEREST_DIAG_PRODUCER_FAIL_ONCE;
    delete environment.TIGEREST_D3D11_FENCE_SYNC;
    if (!fenceSync) environment.TIGEREST_D3D11_FENCE_SYNC = '0';
    const child = spawn(executable, [
        '--config-dir', root, '--profile', `GpuTest-${id}`, ...(accelerated ? [] : ['--disable-gpu']),
        '--remote-debugging-port', `127.0.0.1:${port}`,
    ], {
        windowsHide: !accelerated,
        env: environment,
        stdio: ['ignore', 'pipe', 'pipe'],
    });
    let diagnostics = '';
    child.stdout.on('data', chunk => { diagnostics += chunk; });
    child.stderr.on('data', chunk => { diagnostics += chunk; });
    try {
        let version;
        for (let attempt = 0; attempt < 150; attempt++) {
            assert.equal(child.exitCode, null, `Application exited early: ${diagnostics}`);
            try {
                const response = await fetch(`http://127.0.0.1:${port}/json/version`);
                version = await response.json();
                break;
            } catch { await delay(200); }
        }
        assert.ok(version, `DevTools startup timed out: ${diagnostics}`);
        const info = await systemInfo(version.webSocketDebuggerUrl);
        if (accelerated) {
            assert.doesNotMatch(info.commandLine, /(?:^|\s)--disable-gpu(?:\s|$)/);
            assert.match(info.gpu.featureStatus.gpu_compositing, /^enabled/);
            assert.match(info.gpu.auxAttributes.glRenderer, /Direct3D11/);
            const logFile = path.join(profile, 'logs', 'Tigerest Theater.log');
            // The default orders both directions with shared GPU fences; the
            // diagnostic switch falls back to the CPU producer wait alone.
            const expected = fenceSync
                ? [/D3D11 fence sync: producer fence ready/, /D3D11 fence sync: consumer fence ready/]
                : [/D3D11 producer wait: completed=1, reset=0/];
            // The consumer side starts with Qt's first rendered frame of the view.
            let runtimeLog = '';
            for (let attempt = 0; attempt < 150; attempt++) {
                runtimeLog = fs.existsSync(logFile) ? fs.readFileSync(logFile, 'utf8') : '';
                if (expected.every(pattern => pattern.test(runtimeLog))) break;
                await delay(100);
            }
            for (const pattern of expected)
                assert.match(runtimeLog, pattern, 'normal hardware-accelerated startup must execute the compositor synchronization fix');
            assert.doesNotMatch(runtimeLog, /D3D11 fence sync disabled/);
            assert.doesNotMatch(runtimeLog, /D3D11 producer wait failed/);
            console.log(`PASS: hardware compositor=${info.gpu.featureStatus.gpu_compositing}; D3D11 ${fenceSync ? 'fence' : 'producer'} sync executed`);
            return;
        }
        assert.match(info.commandLine, /(?:^|\s)--disable-gpu(?:\s|$)/,
            `--disable-gpu never reached Chromium (allowBrowserZoom=${allowBrowserZoom})`);
        assert.match(info.commandLine, /--disable-gpu-vsync(?:\s|$)/,
            'Application flags overwrote the caller\'s Chromium configuration');
        assert.equal(info.gpu.featureStatus.gpu_compositing, 'disabled_software');
        if (!allowBrowserZoom) assert.match(info.commandLine, /--disable-pinch(?:\s|$)/);
        console.log(`PASS: zoom=${allowBrowserZoom}; Chromium GPU compositing=${info.gpu.featureStatus.gpu_compositing}`);
    } finally {
        if (child.exitCode === null) {
            child.kill();
            await new Promise(resolve => child.once('exit', resolve));
        }
        // This is exclusively the random directory created by this test.
        assert.equal(path.dirname(path.resolve(root)), path.resolve(os.tmpdir()));
        assert.ok(path.basename(root).startsWith('tigerest-webengine-test-'));
        fs.rmSync(root, { recursive: true, force: true, maxRetries: 10, retryDelay: 200 });
    }
}

(async () => {
    assert.ok(process.argv[2], 'Pass the built application executable');
    await run(path.resolve(process.argv[2]), true);
    await run(path.resolve(process.argv[2]), false);
    await run(path.resolve(process.argv[2]), true, true);
    await run(path.resolve(process.argv[2]), true, true, false);
})().catch(error => { console.error(error); process.exitCode = 1; });

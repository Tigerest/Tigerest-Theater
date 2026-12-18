const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {spawnSync} = require('node:child_process');
const test = require('node:test');

test('fixture HTTP and Chromium debugging use separate private ports, even on a low ephemeral range', async t => {
    const net = require('node:net');
    const {listen} = net.Server.prototype, launches = [];
    // Do not open a reserved service port. Simulate an OS assigning one
    // when the caller asks for a completely arbitrary port.
    const {address} = net.Server.prototype;
    t.mock.method(net.Server.prototype, 'listen', function (port, ...args) {
        this.lowRange = port === 0;
        return listen.call(this, port, ...args);
    });
    t.mock.method(net.Server.prototype, 'address', function () {
        const actual = address.call(this);
        return actual && this.lowRange ? {...actual, port:2049} : actual;
    });
    const harness = require.resolve('./community_browser.cjs');
    const argv = process.argv;
    t.mock.method(require('node:child_process'), 'spawn', (_, args) => {
        launches.push(args);
        throw Error('fixture launch checked');
    });
    try {
        delete require.cache[harness];
        const withBrowser = require(harness);
        for (const qt of [false,true]) {
            process.argv = [process.execPath, __filename, process.execPath, ...(qt ? ['--webengine'] : [])];
            let start;
            await assert.rejects(withBrowser({}, null, {prepareProfile: (_, folder, file) => {
                start = JSON.parse(fs.readFileSync(file,'utf8')).sections.path.startupurl_desktop;
            }}), /fixture launch checked/);
            const args = launches.at(-1);
            const httpPort = Number(new URL(qt ? start : args.at(-1)).port);
            const debugPort = Number(qt ? args.at(-1).split(':').at(-1) : args.find(a=>a.startsWith('--remote-debugging-port=')).split('=')[1]);
            assert.ok(httpPort >= 49152 && debugPort >= 49152 && debugPort !== httpPort,
                'distinct private ports: ' + JSON.stringify({httpPort,debugPort}));
        }
    } finally {
        process.argv = argv;
        delete require.cache[harness];
    }
});

test('Windows Edge stays attached to its isolated fixture process', async t => {
    const root = fs.mkdtempSync(path.join(os.tmpdir(), 'tigerest-edge-launch-'));
    const edge = path.join(root, 'MsEdge.exe'), flag = '--edge-skip-compat-layer-relaunch';
    const harness = require.resolve('./community_browser.cjs'), argv = process.argv;
    let launch;
    t.mock.method(require('node:child_process'), 'spawn', (_, args) => {
        launch = args;
        throw Error('fixture launch checked');
    });
    try {
        fs.writeFileSync(edge, '');
        delete require.cache[harness];
        const withBrowser = require(harness);
        for (const [executable, qt, args, expected] of [
            [edge, false, [], process.platform === 'win32' ? 1 : 0],
            [edge, false, [flag], 1],
            [edge, true, [], 0],
            [process.execPath, false, [], 0],
        ]) {
            process.argv = [process.execPath, __filename, executable, ...(qt ? ['--webengine'] : [])];
            await assert.rejects(withBrowser({}, null, {args}), /fixture launch checked/);
            assert.equal(launch.filter(arg => arg === flag).length, expected);
        }
    } finally {
        process.argv = argv;
        delete require.cache[harness];
        fs.rmSync(root, {recursive:true, force:true});
    }
});

test('a browser terminated by signal reports its startup error and cleans up', {
    skip: process.platform === 'win32'
}, () => {
    const root = fs.mkdtempSync(path.join(os.tmpdir(), 'tigerest-browser-exit-test-'));
    try {
        const browser = path.join(root, 'browser');
        const driver = path.join(root, 'driver.cjs');
        fs.writeFileSync(browser, '#!/bin/sh\nprintf "fixture display unavailable\\n" >&2\nkill -TERM $$\n', {mode: 0o755});
        const harness = path.join(__dirname, 'community_browser.cjs');
        fs.writeFileSync(driver, `require(${JSON.stringify(harness)})({}, async () => {
            throw Error('an exited browser must not run the fixture');
        }).catch(error => { console.error(error); process.exitCode = 1; });`);
        const result = spawnSync(process.execPath, [driver, browser, '--webengine'], {
            encoding: 'utf8', timeout: 3000,
            env: {...process.env, TMPDIR: root, TMP: root, TEMP: root}
        });
        assert.equal(result.error, undefined, 'signal exit must finish before the outer test timeout');
        assert.equal(result.status, 1);
        assert.match(result.stderr, /SIGTERM/);
        assert.match(result.stderr, /fixture display unavailable/);
        assert.deepEqual(fs.readdirSync(root).sort(), ['browser', 'driver.cjs'], 'isolated browser profile was removed');
    } finally {
        fs.rmSync(root, {recursive: true, force: true});
    }
});

test('Linux fixtures seed the settings file actually used by the application', () => {
    const root = fs.mkdtempSync(path.join(os.tmpdir(), 'tigerest-browser-profile-test-'));
    try {
        const driver = path.join(root, 'driver.cjs');
        fs.writeFileSync(driver, `
            const assert = require('node:assert/strict');
            const fs = require('node:fs');
            const path = require('node:path');
            Object.defineProperty(process, 'platform', {value: 'linux'});
            const withBrowser = require(${JSON.stringify(path.join(__dirname, 'community_browser.cjs'))});
            withBrowser({}, async () => {}, {
                settings: {home: {startupFullscreen: true}},
                prepareProfile: async (profile, folder, settingsFile) => {
                    assert.equal(settingsFile, path.join(folder, 'tigerest-theater.conf'));
                    const saved = JSON.parse(fs.readFileSync(settingsFile, 'utf8'));
                    assert.equal(saved.sections.home.startupFullscreen, true);
                    assert.match(saved.sections.path.startupurl_desktop, /^http:\\/\\/127\\.0\\.0\\.1:/);
                    assert.equal(fs.existsSync(path.join(folder, 'Tigerest Theater.conf')), false);
                    throw Error('fixture profile verified');
                }
            }).catch(error => {
                if (error.message !== 'fixture profile verified') { console.error(error); process.exitCode = 1; }
            });
        `);
        const result = spawnSync(process.execPath, [driver, process.execPath, '--webengine'], {
            encoding: 'utf8', timeout: 3000,
            env: {...process.env, TMPDIR: root, TMP: root, TEMP: root}
        });
        assert.equal(result.error, undefined);
        assert.equal(result.status, 0, result.stderr);
        assert.deepEqual(fs.readdirSync(root), ['driver.cjs'], 'isolated browser profile was removed');
    } finally {
        fs.rmSync(root, {recursive: true, force: true});
    }
});

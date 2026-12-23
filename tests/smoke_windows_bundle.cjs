'use strict';

// Test the deployed application and its app-local DLLs, rather than the build
// tree where a newer system/toolchain runtime can hide packaging mistakes.
const assert = require('node:assert/strict');
const { spawn } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const net = require('node:net');
const http = require('node:http');
const { randomUUID } = require('node:crypto');
const { setTimeout: delay } = require('node:timers/promises');
const { clientLog } = require('./community_browser.cjs');
const configVersion=JSON.parse(fs.readFileSync(path.resolve(__dirname,'../resources/settings/settings_description.json'),'utf8')).find(section=>section.section==='__meta__').version;

(async () => {
  assert.ok(process.argv[2], 'Pass the packaged application executable');
  const executable = path.resolve(process.argv[2]);
  assert.ok(fs.existsSync(executable), 'Packaged executable is missing');
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'tigerest-bundle-test-'));
  const id = randomUUID().replaceAll('-', '');
  // An empty page of a server: the client gives its functions to no other.
  const page = http.createServer((request, answer) => answer.writeHead(200, { 'Content-Type': 'text/html' }).end('<title>bundle</title>'));
  await new Promise(resolve => page.listen(0, '127.0.0.1', resolve));
  const profile = path.join(root, 'profiles', id);
  fs.mkdirSync(profile, { recursive: true });
  fs.writeFileSync(path.join(profile, 'profile.json'), JSON.stringify({ name: `BundleTest-${id}` }));
  fs.writeFileSync(path.join(profile, 'Tigerest Theater.conf'), JSON.stringify({
    version: configVersion,
    sections: {
      main: { enableWindowsTrayIcon: false },
      path: { startupurl_desktop: `http://127.0.0.1:${page.address().port}/` },
    },
  }));
  const server = net.createServer();
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  const port = server.address().port;
  await new Promise(resolve => server.close(resolve));
  const child = spawn(executable, [
    '--config-dir', root, '--profile', `BundleTest-${id}`, '--disable-gpu',
    '--remote-debugging-port', `127.0.0.1:${port}`,
  ], { cwd: path.dirname(executable), windowsHide: true, stdio: ['ignore', 'pipe', 'pipe'],
    env: { ...process.env, TIGEREST_NATIVE_TEST: '1' } });
  let diagnostics = '';
  let spawnError;
  child.on('error', error => { spawnError = error; });
  child.stdout.on('data', data => { diagnostics = (diagnostics + data).slice(-8000); });
  child.stderr.on('data', data => { diagnostics = (diagnostics + data).slice(-8000); });
  try {
    let ready;
    for (let attempt = 0; attempt < 150; attempt++) {
      if (spawnError) throw spawnError;
      assert.equal(child.exitCode, null, `Packaged application exited early: ${diagnostics}`);
      try {
        const response = await fetch(`http://127.0.0.1:${port}/json/list`, { signal: AbortSignal.timeout(1000) });
        const pages = await response.json();
        ready = pages.find(one => one.type === 'page' && one.url.startsWith('http:'));
        if (ready) break;
      } catch { /* Wait for WebEngine startup. */ }
      await delay(200);
    }
    assert.ok(ready, `Packaged WebEngine startup timed out: ${diagnostics}`);
    await delay(1500);
    assert.equal(child.exitCode, null, `Packaged application crashed after startup: ${diagnostics}`);
    // The native pages load at once, whatever the web page. When they cannot (say, a QML module that the main window
    // does not use is missing), the client goes on with the web pages and only its log says so. The tests of the
    // build tree find every module in Qt's own folder.
    const socket = new WebSocket(ready.webSocketDebuggerUrl);
    let native;
    try {
      native = await new Promise((resolve, reject) => {
        setTimeout(() => reject(Error('the page did not answer')), 10000).unref();
        socket.addEventListener('error', reject);
        socket.addEventListener('message', event => resolve(JSON.parse(event.data).result?.result?.value));
        socket.addEventListener('open', () => socket.send(JSON.stringify({ id: 1, method: 'Runtime.evaluate', params: { awaitPromise: true, returnByValue: true,
          expression: 'window.apiPromise?.then(api => new Promise(done => api.nativePagesTest.state(done)))' } })));
      });
    } finally { socket.close(); }
    const log = clientLog(root), refused = log.split('\n').filter(line => /Native pages|\.qml/.test(line)).join('\n');
    assert.ok(log.includes('Config directory'), 'The log of the packaged application was not found');
    assert.ok(native?.enabled && native.stage, `The packaged application does not load the native pages: ${JSON.stringify(native)}\n${refused}`);
    assert.ok(!log.includes('Native pages are off'), refused);
    console.log('PASS: packaged application starts with its bundled runtime, creates a WebEngine page and loads the native pages');
  } finally {
    page.closeAllConnections();
    page.close();
    if (child.pid && child.exitCode === null) {
      const exited = new Promise(resolve => child.once('exit', resolve));
      child.kill();
      await exited;
    }
    // Only remove the random, test-owned directory created above.
    assert.equal(path.dirname(path.resolve(root)), path.resolve(os.tmpdir()));
    assert.ok(path.basename(root).startsWith('tigerest-bundle-test-'));
    fs.rmSync(root, { recursive: true, force: true, maxRetries: 10, retryDelay: 200 });
  }
})().catch(error => { console.error(error); process.exitCode = 1; });

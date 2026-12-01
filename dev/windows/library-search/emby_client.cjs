// Shared by the checks in this folder: the real client on an isolated test
// profile, signed in to the throwaway local Emby server that emby_setup.py
// prepared. The session file it wrote is the third argument.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {setTimeout: delay} = require('node:timers/promises');
const withBrowser = require(path.join(__dirname, '../../../tests/community_browser.cjs'));

const EMBY = 'http://127.0.0.1:8096';
const SEARCH = 'window.TigerestLibrarySearch.instance';

module.exports = function withClient(work, {settings = {}, ...browser} = {}) {
    const file = process.argv[4];
    assert.ok(file && fs.existsSync(file), 'usage: node <check>.cjs <client exe> --webengine <session.json>');
    const session = JSON.parse(fs.readFileSync(file, 'utf8'));
    const start = {'/': {type: 'text/html', body: '<!doctype html><meta charset="utf-8"><title>start</title>'}};
    return withBrowser(start, async page => {
        const {call, evaluate} = page;
        const until = async (expression, label, tries = 300) => {
            for (let i = 0; i < tries; i++) {
                // A client that is gone answers nothing; without this every try would wait out its own timeout.
                if (page.process.exitCode !== null || page.process.signalCode !== null) throw new Error('the client exited while waiting for: ' + label);
                const value = await evaluate(expression).catch(() => null);
                if (value) return value;
                await delay(100);
            }
            throw new Error('timed out: ' + label + ' (page at ' + await evaluate('location.hash').catch(() => '?') + ')');
        };
        const signedIn = `!!(window.TigerestLibrarySearch&&${SEARCH}&&${SEARCH}.connectionManager.currentApiClient()&&${SEARCH}.connectionManager.currentApiClient().getCurrentUserId())`;
        const open = async () => {
            await call('Page.navigate', {url: EMBY + '/web/index.html'});
            await until(signedIn, 'signed in');
        };
        await call('Page.navigate', {url: EMBY + '/web/index.html'});
        await until(`!!(window.TigerestLibrarySearch&&${SEARCH}&&/login/.test(location.hash))`, 'login page');
        // An access token belongs to the device that asked for it, so the client signs in itself with the test account.
        await evaluate(`${SEARCH}.connectionManager.getApiClient(${JSON.stringify(session.serverId)})
            .authenticateUserByName(${JSON.stringify(session.name)},${JSON.stringify(session.password)}).then(()=>true)`);
        // A local test server reports the address it believes the internet sees it at, and Emby's page was
        // seen trying it when it connected again. Keep only the address that was typed. (Reloads still stall
        // for minutes now and then; whether this address is the whole reason is not confirmed.)
        await evaluate(`(()=>{const saved=JSON.parse(localStorage.getItem('servercredentials3')||'{}');
            for(const server of saved.Servers||[]){delete server.RemoteAddress;delete server.LocalAddress;server.ManualAddress=${JSON.stringify(EMBY)};server.LastConnectionMode=2;}
            localStorage.setItem('servercredentials3',JSON.stringify(saved));})();true`);
        // The login page stays where it is after a sign-in it did not start; load the client again, signed in.
        await open();
        await work({...page, session, until, open, delay, EMBY, SEARCH});
    }, {settings, startupTimeout: 30000, ...browser});
};

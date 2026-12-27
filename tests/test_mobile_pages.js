const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

function page({subframe = false, throwing = false} = {}) {
    let reloads = 0;
    const messages = [], context = {setTimeout: (...args) => setTimeout(...args), clearTimeout: timer => clearTimeout(timer), location: {reload() { ++reloads; }}};
    context.top = subframe ? {} : context;
    context.window = context;
    vm.runInNewContext(fs.readFileSync(__dirname + '/../native/mobilePages.js', 'utf8'), context);
    const transport = context.TigerestMobilePages;
    const api = transport?.create(text => {
        if (throwing) throw new Error('view closed');
        messages.push(text);
    });
    return {transport, api, messages, reloads: () => reloads};
}

test('only a top-level view connects and each document accepts its own handshake', () => {
    assert.equal(page({subframe: true}).api, undefined);
    const {api, messages, transport} = page();
    const attached = [], info = {protocol: 1, kind: 'emby', origin: 'https://fixture.invalid'};
    api.attach(info, reply => attached.push(reply));
    const [op, key, got] = JSON.parse(messages[0]);
    assert.equal(op, 'attach');
    assert.deepEqual(got, info);
    const accept = id => transport.receive(JSON.stringify(['attached', id, {accepted: true, epoch: 2}]));
    accept('previous-document');
    assert.equal(attached.length, 0);
    accept(key);
    accept(key);
    assert.equal(attached.length, 1);
    assert.equal(attached[0].epoch, 2);
    const seen = [];
    api.requested.connect((...args) => seen.push(args));
    api.cancelled.connect((...args) => seen.push(args));
    api.covering.connect((...args) => seen.push(args));
    transport.receive('invalid');
    transport.receive('["__proto__"]');
    transport.receive('["requested",2,"n2-1","open","{}"]');
    transport.receive('["cancelled",2,"n2-1"]');
    transport.receive('["covering",2,true,"home"]');
    assert.deepEqual(seen, [[2, 'n2-1', 'open', '{}'], [2, 'n2-1'], [2, true, 'home']]);
    api.answer(2, 'n2-1', true, '{"moved":true}');
    assert.deepEqual(JSON.parse(messages[1]), ['answer', 2, 'n2-1', true, '{"moved":true}']);
});

test('a stage that is still being made is waited for, one that never answers is not', t => {
    t.mock.timers.enable({apis: ['setTimeout']});
    const silent = page(), slow = page(), stuck = page(), key = made => JSON.parse(made.messages[0])[1];
    const said = {};
    for (const [name, made] of Object.entries({silent, slow, stuck})) made.api.attach({}, reply => { said[name] = reply; });
    slow.transport.receive(JSON.stringify(['starting', 'previous-document']));
    assert.equal(slow.api.starting, false);
    slow.transport.receive(JSON.stringify(['starting', key(slow)]));
    stuck.transport.receive(JSON.stringify(['starting', key(stuck)]));
    assert.equal(slow.api.starting, true);
    t.mock.timers.tick(1400);
    assert.equal(said.silent.accepted, false);
    assert.equal(said.slow, undefined);
    t.mock.timers.tick(2000);
    slow.transport.receive(JSON.stringify(['attached', key(slow), {accepted: true, epoch: 2}]));
    assert.equal(said.slow.epoch, 2);
    assert.equal(slow.api.starting, false);
    // Said again it does not wait on for ever.
    stuck.transport.receive(JSON.stringify(['starting', key(stuck)]));
    t.mock.timers.tick(3000);
    assert.equal(said.stuck.accepted, false);
    assert.equal(stuck.api.starting, false);
});

test('a failed renderer returns its own attached document to web mode once', () => {
    const {api, messages, transport, reloads} = page();
    api.attach({}, () => {});
    transport.receive(JSON.stringify(['attached', JSON.parse(messages[0])[1], {accepted: true, epoch: 2}]));
    transport.receive('["failed",1]');
    assert.equal(reloads(), 0);
    transport.receive('["failed",2]');
    transport.receive('["failed",2]');
    assert.equal(reloads(), 1);
});

test('a large library survives native UTF-8 conversion at each frame boundary', () => {
    const {api, messages} = page();
    const body = JSON.stringify({items: ['😀'.repeat(50000), '番剧'.repeat(80000), '引号"与换行\n'.repeat(70000)]});
    api.publish(1, 'wall.works', body);
    assert.ok(messages.length > 10);
    assert.equal(messages[0][0], '#');
    assert.equal(messages.at(-1)[0], '=');
    assert.ok(messages.slice(1, -1).every(part => part[0] === '+'));
    assert.ok(messages.every(part => part.length <= 60 * 1024));
    const text = messages.map(part => Buffer.from(part.slice(1)).toString()).join('');
    assert.deepEqual(JSON.parse(text), ['publish', 1, 'wall.works', body]);
});

test('transport errors and timeout return the page to the web implementation', async () => {
    for (const throwing of [true, false]) {
        const {api, transport, messages} = page({throwing});
        const result = await new Promise(done => api.attach({}, done));
        assert.equal(result.accepted, false);
        assert.equal(result.reason, 'stage');
        if (!throwing) transport.receive(JSON.stringify(['attached', JSON.parse(messages[0])[1], {accepted: true}]));
        api.publish(1, 'view', '{}');
        assert.equal(messages.length, throwing ? 0 : 1);
    }
});

// Ordered, per-document transport for the nativePages.js protocol. No command
// on this channel can drive the native player's lifecycle or access the OS.
(() => {
    'use strict';
    if (window.top !== window || window.TigerestMobilePages) return;
    const LIMIT = 60 * 1024;
    let receive = () => {}, fail = () => {};
    function create(post) {
        let pending = null, closed = false, timer = 0, epoch = 0;
        const documentId = Date.now().toString(36) + '-' + Math.random().toString(36).slice(2);
        const listeners = Object.create(null);
        function signal(name) {
            const observers = listeners[name] = new Set();
            return {connect: callback => observers.add(callback), disconnect: callback => observers.delete(callback)};
        }
        function attached(result) {
            const resolve = pending;
            pending = null;
            clearTimeout(timer);
            if (result?.accepted) epoch = result.epoch;
            resolve?.(result);
        }
        fail = () => {
            closed = true;
            attached({accepted: false, reason: 'stage'});
        };
        function send(args) {
            if (closed) return;
            try {
                const text = JSON.stringify(args);
                if (text.length <= LIMIT) return post(text);
                for (let start = 0; start < text.length;) {
                    let end = Math.min(start + LIMIT - 1, text.length);
                    // Never split a UTF-16 surrogate pair across native strings.
                    const code = text.charCodeAt(end - 1);
                    if (code >= 0xd800 && code <= 0xdbff) --end;
                    post((start === 0 ? '#' : end === text.length ? '=' : '+') + text.slice(start, end));
                    start = end;
                }
            } catch { fail(); }
        }
        receive = text => {
            if (closed) return;
            let args;
            try { args = JSON.parse(text); } catch { return; }
            if (!Array.isArray(args)) return;
            const name = args.shift();
            if (name === 'attached') {
                if (args[0] === documentId && pending) attached(args[1]);
            } else if (name === 'failed' && epoch && args[0] === epoch) {
                fail();
                window.location.reload();
            } else if (listeners[name]) {
                for (const listener of listeners[name]) listener(...args);
            }
        };
        return {
            requested: signal('requested'), cancelled: signal('cancelled'), covering: signal('covering'),
            attach(info, resolve) {
                if (closed || pending) return resolve({accepted: false, reason: 'stage'});
                pending = resolve;
                // Settle before nativePages.ready lets the web models start.
                timer = setTimeout(fail, 1350);
                send(['attach', documentId, info]);
            },
            publish: (epoch, topic, json) => send(['publish', epoch, topic, json]),
            answer: (epoch, id, ok, json) => send(['answer', epoch, id, ok, json])
        };
    }
    window.TigerestMobilePages = {create, receive: text => receive(text), fail: () => fail()};
})();

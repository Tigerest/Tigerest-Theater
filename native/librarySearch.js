(function () {
    'use strict';

    // Emby's own search reads a run of Chinese characters as one word and
    // matches a title only from its start, so 巨人 does not find 进击的巨人; it
    // also knows nothing of traditional and simplified forms or of pinyin.
    // This keeps a list of the signed-in user's own titles on the device,
    // matches a search against it, and adds what it finds to the server's
    // results. The server still supplies every item that is shown.
    const BASE = 0x3007, LAST = 0x9fff;
    const NAME_END = '\u0001', ITEM_END = '\u0000';
    const TYPE_NAMES = ['', 'Movie', 'Series', 'BoxSet', 'Video'];
    const TYPE_CODES = Object.fromEntries(TYPE_NAMES.map((name, code) => [name, code]));
    // A match's rank, lower first: where it sits (whole title, start, inside),
    // then the title before the original title, on top of how it matched.
    // A search typed in Chinese that only sounds like the title starts at
    // SOUNDS and loses a step of 8 for each further character that differs.
    // Below SOFT a title holds the search as it was typed, all of it or its
    // words apart (APART); from SOFT on it was reached by pinyin or by sound.
    const APART = 6, SOFT = 8, PINYIN = 8, PARTIAL = 16, INITIALS = 24, SOUNDS = 8, WORDS = 40, NONE = 255;
    const ITEM_BITS = 2 ** 21, LENGTH_CAP = 1023;

    let tables = null;
    function searchTables() {
        if (tables) return tables;
        const data = window.TigerestSearchData || {}, fold = new Map();
        const readings = new Array(LAST - BASE + 1), letters = new Uint32Array(LAST - BASE + 1), sounds = new Map();
        const pairs = String(data.fold || '');
        for (let at = 0; at + 1 < pairs.length; at += 2) fold.set(pairs[at], pairs[at + 1]);
        for (const group of String(data.pinyin || '').match(/[a-z]+[^a-z]+/g) || []) {
            const name = /^[a-z]+/.exec(group)[0], bit = 1 << (name.charCodeAt(0) - 97), slots = [];
            for (let at = name.length; at < group.length; at++) {
                const slot = group.charCodeAt(at) - BASE;
                if (slot < 0 || slot > LAST - BASE) continue;
                (readings[slot] ||= []).push(name);
                letters[slot] |= bit;
                slots.push(slot);
            }
            sounds.set(name, slots);
        }
        return tables = {fold, readings, letters, sounds, version: pairs.length + ':' + String(data.pinyin || '').length};
    }

    // The form titles and searches are compared in: letters and digits only,
    // lower case, full-width forms and accents removed, and traditional or
    // Japanese characters as their simplified ones.
    const ASCII = /^[\x20-\x7e]*$/;
    function fold(text) {
        const value = String(text ?? '');
        if (ASCII.test(value)) return value.toLowerCase().replace(/[^a-z0-9]+/g, '');
        const map = searchTables().fold;
        return value.normalize('NFKD').replace(/[\u0300-\u036f]/g, '').normalize('NFKC').toLowerCase()
            .replace(/[^\p{L}\p{N}\p{M}]+/gu, '').replace(/[\u3400-\u9fff]/g, char => map.get(char) || char);
    }

    // Where a pinyin search that has reached query[from] ends in the text
    // when it continues at text[at], or -1. A character takes a whole
    // syllable of one of its readings. From `loose` 1 the last syllable may
    // still be half typed; at 2 a character may also give just its first
    // letter (or zh, ch, sh). Anything that is not a Chinese character has
    // to be typed as it is.
    function walk(text, at, query, from, loose, readings) {
        if (from === query.length) return at;
        const code = text.charCodeAt(at), list = code >= BASE && code <= LAST ? readings[code - BASE] : undefined;
        if (!list) return code === query.charCodeAt(from) ? walk(text, at + 1, query, from + 1, loose, readings) : -1;
        const left = query.length - from, letter = query.charCodeAt(from);
        let first = false, second = false;
        for (const name of list) {
            if (name.charCodeAt(0) !== letter) continue;
            first = true;
            if (name.length <= left) {
                if (query.startsWith(name, from)) {
                    const end = walk(text, at + 1, query, from + name.length, loose, readings);
                    if (end >= 0) return end;
                }
            } else if (loose && name.startsWith(query.slice(from))) return at + 1;
            if (name.charCodeAt(1) === 104 && name.length > 2) second = true;
        }
        if (loose < 2 || !first) return -1;
        const end = walk(text, at + 1, query, from + 1, loose, readings);
        if (end >= 0 || !second || query.charCodeAt(from + 1) !== 104) return end;
        return walk(text, at + 1, query, from + 2, loose, readings);
    }

    // For a search with Chinese characters in it: for each of its characters,
    // which characters share one of its readings, tone aside (鲁, 路 and 露
    // all read lu). null where a character has no reading, and for the whole
    // search when it has nothing to hear or is a single character.
    function soundsLike(query) {
        const {readings, sounds} = searchTables(), same = [];
        let heard = false;
        for (let at = 0; at < query.length; at++) {
            const code = query.charCodeAt(at), list = code >= BASE && code <= LAST ? readings[code - BASE] : undefined;
            if (!list) { same.push(null); continue; }
            const slots = new Uint8Array(LAST - BASE + 1);
            for (const name of list) for (const slot of sounds.get(name)) slots[slot] = 1;
            same.push(slots);
            heard = true;
        }
        return heard && query.length > 1 ? same : null;
    }

    class TitleIndex {
        // ids: the item ids. types: one digit an item, an index into
        // TYPE_NAMES. text: for each item its folded title, then NAME_END and
        // the folded original title when that differs, then ITEM_END. One
        // long string costs a fraction of the memory of an object per title.
        constructor(ids, types, text) {
            const count = ids.length, starts = new Uint32Array(count + 1), splits = new Uint32Array(count);
            let item = 0, split = -1;
            for (let at = 0; at < text.length; at++) {
                const code = text.charCodeAt(at);
                if (code === 1) split = at;
                else if (code === 0) {
                    if (item >= count) throw new Error('title index: more titles than ids');
                    splits[item] = split < 0 ? at : split;
                    starts[++item] = at + 1;
                    split = -1;
                }
            }
            if (item !== count || types.length !== count || count >= ITEM_BITS) throw new Error('title index: parts do not match');
            Object.assign(this, {ids, types, text, starts, splits});
        }
        get count() { return this.ids.length; }
        static entry(item) {
            const name = fold(item.Name), original = fold(item.OriginalTitle);
            return (original && original !== name ? name + NAME_END + original : name) + ITEM_END;
        }
        static parts(items, into = {ids: [], types: [], text: []}) {
            for (const item of items) {
                into.ids.push(String(item.Id));
                into.types.push(TYPE_CODES[item.Type] || 0);
                into.text.push(TitleIndex.entry(item));
            }
            return into;
        }
        static from(parts) { return new TitleIndex(parts.ids, parts.types.join(''), parts.text.join('')); }
        static fromItems(items) { return TitleIndex.from(TitleIndex.parts(items)); }
        typeName(position) { return TYPE_NAMES[this.types.charCodeAt(position) - 48] || ''; }

        // The rank of every item for one folded word; NONE where it is absent.
        scan(query) {
            const {text, starts, splits} = this, ranks = new Uint8Array(this.count).fill(NONE);
            let item = 0;
            const note = (at, end, base) => {
                while (starts[item + 1] <= at) item++;
                const split = splits[item], original = at > split;
                const from = original ? split + 1 : starts[item], to = original ? starts[item + 1] - 1 : split;
                const rank = base + (at > from ? 4 : end < to ? 2 : 0) + (original ? 1 : 0);
                if (rank < ranks[item]) ranks[item] = rank;
            };
            for (let at = text.indexOf(query); at >= 0; at = text.indexOf(query, at + 1)) note(at, at + query.length, 0);
            const same = soundsLike(query);
            if (same) {
                // 鲁鲁修 finds 鲁路修: every character is the one typed or sounds like it.
                const size = query.length, last = text.length - size, first = same[0], typed = query.charCodeAt(0);
                item = 0;
                for (let at = 0; at <= last; at++) {
                    const code = text.charCodeAt(at);
                    if (first ? !(code >= BASE && code <= LAST && first[code - BASE]) : code !== typed) continue;
                    let differing = 0, step = 0;
                    for (; step < size; step++) {
                        const have = text.charCodeAt(at + step);
                        if (have === query.charCodeAt(step)) continue;
                        if (!same[step] || have < BASE || have > LAST || !same[step][have - BASE]) break;
                        differing++;
                    }
                    if (step === size && differing) note(at, at + size, SOUNDS + 8 * Math.min(differing - 1, 3));
                }
            }
            if (!/^[a-z0-9]{2,}$/.test(query) || !/[a-z]/.test(query)) return ranks;
            const {readings, letters} = searchTables(), first = query.charCodeAt(0), bit = first >= 97 ? 1 << (first - 97) : 0;
            item = 0;
            for (let at = 0; at < text.length; at++) {
                const code = text.charCodeAt(at);
                if (code >= BASE && code <= LAST ? !(letters[code - BASE] & bit) : code !== first) continue;
                // Whole syllables rank before a half-typed one, and that before initials.
                let loose = 0, end = -1;
                while (loose < 3 && (end = walk(text, at, query, 0, loose, readings)) < 0) loose++;
                if (end >= 0) note(at, end, [PINYIN, PARTIAL, INITIALS][loose]);
            }
            return ranks;
        }

        // Positions of the items that match, best first. Words separated by
        // spaces may also match apart from each other, in any order, unless
        // one of them is a single letter.
        search(term, options) { return this.match(term, options).positions; }
        // The same, with how many of them hold the search as it was typed.
        match(term, {types = null, limit = 200} = {}) {
            const words = String(term ?? '').trim().split(/\s+/).map(fold).filter(Boolean);
            const allowed = types && new Set(types.map(name => TYPE_CODES[name]).filter(Boolean)), found = [];
            if (!words.length || !this.count || (allowed && !allowed.size)) return {positions: [], typed: 0};
            const ranks = this.scan(words.join(''));
            // A letter alone is no word of its own: nearly every title holds it somewhere. It is a
            // syllable an input method has still to finish, which sends the letters it has not yet
            // turned into characters with spaces between them (x r h h on the way to 夏日幻魂).
            if (words.length > 1 && !words.some(word => /^[a-z]$/.test(word))) {
                const each = words.map(word => this.scan(word));
                for (let item = 0; item < ranks.length; item++) {
                    if (ranks[item] !== NONE) continue;
                    let worst = 0;
                    for (const one of each) worst = Math.max(worst, one[item]);
                    if (worst !== NONE) ranks[item] = worst < SOFT ? APART + (worst & 1) : WORDS + worst;
                }
            }
            for (let item = 0; item < ranks.length; item++) {
                if (ranks[item] === NONE || (allowed && !allowed.has(this.types.charCodeAt(item) - 48))) continue;
                const length = Math.min(LENGTH_CAP, this.splits[item] - this.starts[item]);
                found.push((ranks[item] * (LENGTH_CAP + 1) + length) * ITEM_BITS + item);
            }
            const best = Float64Array.from(found).sort().subarray(0, limit), step = (LENGTH_CAP + 1) * ITEM_BITS;
            return {positions: Array.from(best, key => key % ITEM_BITS), typed: best.filter(key => key < SOFT * step).length};
        }

        // This index with the given server items added or replaced.
        merged(items) {
            if (!items.length) return this;
            const ids = this.ids.slice(), types = this.types.split(''), text = this.text.split(ITEM_END);
            text.pop();
            const where = new Map(ids.map((id, position) => [id, position]));
            for (const item of items) {
                const id = String(item.Id), position = where.has(id) ? where.get(id) : ids.length;
                where.set(id, position);
                ids[position] = id;
                types[position] = String(TYPE_CODES[item.Type] || 0);
                text[position] = TitleIndex.entry(item).slice(0, -1);
            }
            return new TitleIndex(ids, types.join(''), text.map(entry => entry + ITEM_END).join(''));
        }
        // This index without the given ids.
        without(gone) {
            const keep = [];
            for (let position = 0; position < this.count; position++) if (!gone.has(this.ids[position])) keep.push(position);
            if (keep.length === this.count) return this;
            return new TitleIndex(keep.map(position => this.ids[position]), keep.map(position => this.types[position]).join(''),
                keep.map(position => this.text.slice(this.starts[position], this.starts[position + 1])).join(''));
        }
    }

    // The list is kept in IndexedDB of the server's own origin, one record
    // for each server and user.
    const browserStorage = {
        async run(mode, work) {
            const database = await new Promise((resolve, reject) => {
                const request = indexedDB.open('tigerest-library-search', 1);
                request.onupgradeneeded = () => request.result.createObjectStore('titles');
                request.onsuccess = () => resolve(request.result);
                request.onerror = () => reject(request.error);
            });
            try {
                return await new Promise((resolve, reject) => {
                    const transaction = database.transaction('titles', mode), request = work(transaction.objectStore('titles'));
                    transaction.oncomplete = () => resolve(request.result);
                    transaction.onerror = transaction.onabort = () => reject(transaction.error);
                });
            } finally { database.close(); }
        },
        read(key) { return this.run('readonly', store => store.get(key)); },
        write(key, value) { return this.run('readwrite', store => store.put(value, key)); },
        remove(key) { return this.run('readwrite', store => store.delete(key)); }
    };

    const FORMAT = 1, PAGE = 2000, HITS = 200;
    const LIST = {Recursive: true, IncludeItemTypes: TYPE_NAMES.filter(Boolean).join(','), Fields: 'OriginalTitle',
        EnableImages: false, EnableUserData: false, EnableTotalRecordCount: false, SortBy: 'SortName', SortOrder: 'Ascending'};
    const MINUTE = 60 * 1000, DAY = 24 * 60 * MINUTE;
    // Changed titles are asked for from a little before the last check, by the
    // server's clock where the response shows it.
    const OVERLAP = 10 * MINUTE, RECHECK = 15 * MINUTE, RETRY = 5 * MINUTE, RENEW = 30 * DAY, ENTRY_MS = 2 * MINUTE;
    // Options that choose how results are returned, not which items match.
    const SHAPING = new Set(['StartIndex', 'Limit', 'Fields', 'ImageTypeLimit', 'EnableImageTypes', 'EnableImages', 'EnableUserData',
        'EnableTotalRecordCount', 'SortBy', 'SortOrder', 'userId', 'IncludeSearchTypes']);
    // Beyond these, an option is a filter only the server can apply.
    const KNOWN = new Set(['SearchTerm', 'Recursive', 'IncludeItemTypes', 'GroupProgramsBySeries']);
    const set = value => value !== undefined && value !== null && value !== '';
    const idOf = item => String(item.Id);

    class LibrarySearch {
        constructor({connectionManager, events, storage = browserStorage, fetch = (...args) => window.fetch(...args), now = Date.now, poll = 2000} = {}) {
            Object.assign(this, {connectionManager, storage, fetch, now, account: null, index: null, meta: null, entries: new Map(),
                syncing: null, next: 0, stored: 0, lastKey: '', completing: 0});
            this.watch = this.watch.bind(this);
            this.signedOut = () => {
                const key = this.account?.key || this.lastKey;
                this.leave();
                this.lastKey = '';
                if (key) this.drop(key);
            };
            window.document?.addEventListener?.('input', event => this.completion(event.target), true);
            events?.on?.(connectionManager, 'localusersignedin', this.watch);
            events?.on?.(connectionManager, 'localusersignedout', this.signedOut);
            if (poll) this.timer = setInterval(this.watch, poll);
            this.watch();
        }
        enabled() { return window.jmpInfo?.settings?.main?.localSearch !== false; }

        drop(key) { Promise.resolve().then(() => this.storage.remove(key)).catch(() => {}); }

        // Follow the signed-in user: the list belongs to one user of one server.
        watch() {
            const api = this.connectionManager?.currentApiClient?.();
            const user = api && typeof api.getItems === 'function' && api.accessToken?.() ? api.getCurrentUserId?.() : '';
            const key = user ? api.serverId() + '|' + user : '';
            if (key && !this.enabled()) {
                // Switched off: the list is not kept on the device either.
                this.leave();
                if (this.dropped !== key) this.drop(this.dropped = key);
                return;
            }
            this.dropped = '';
            if (key === (this.account?.key || '') && (!key || this.account.api === api)) {
                // A first download that failed is tried again.
                if (key && this.account.started && !this.index) this.sync().catch(() => {});
                return;
            }
            this.leave();
            if (key) this.enter(api, String(user), key);
        }
        leave() {
            if (!this.account) return;
            this.account.abort.abort();
            clearTimeout(this.account.timer);
            this.lastKey = this.account.key;
            clearTimeout(this.saveTimer);
            Object.assign(this, {account: null, index: null, meta: null, syncing: null, next: 0, stored: 0});
            this.entries.clear();
        }
        enter(api, user, key) {
            const account = this.account = {api, user, key, abort: new AbortController(), timer: 0, started: false};
            this.wrap(api);
            this.ready = Promise.resolve().then(() => this.storage.read(key)).then(record => {
                if (this.account !== account || record?.format !== FORMAT || record.tables !== searchTables().version) return;
                this.index = new TitleIndex(record.ids, record.types, record.text);
                this.meta = {full: record.full, synced: record.synced, delta: record.delta};
                this.stored = record.synced;
            }).catch(() => {}).then(() => {
                // A first download starts at once; a check of a stored list lets the home page load first.
                if (this.account === account) account.timer = setTimeout(() => {
                    account.started = true;
                    this.sync().catch(() => {});
                }, this.index ? 5000 : 1500);
            });
        }

        async request(account, query) {
            const response = await this.fetch(account.api.getUrl('Users/' + account.user + '/Items', query),
                {headers: {'X-Emby-Token': account.api.accessToken(), Accept: 'application/json'}, signal: account.abort.signal});
            if (!response.ok) throw new Error('library list: HTTP ' + response.status);
            const stamp = Date.parse(response.headers?.get?.('Date') || '');
            return {data: await response.json(), at: Number.isFinite(stamp) ? stamp : this.now()};
        }
        async pages(account, query, each) {
            let at = 0;
            for (let start = 0; ; start += PAGE) {
                const page = await this.request(account, {...LIST, ...query, StartIndex: start, Limit: PAGE});
                if (!start) at = page.at;
                const items = page.data.Items || [];
                each(items);
                if (items.length < PAGE) return at;
            }
        }
        async total(account, query = {}) {
            const page = await this.request(account, {...LIST, ...query, EnableTotalRecordCount: true, Limit: 0});
            return Number(page.data.TotalRecordCount) || 0;
        }
        async download(account) {
            const parts = TitleIndex.parts([]), seen = new Set();
            const synced = await this.pages(account, {}, items => TitleIndex.parts(items.filter(item => !seen.has(item.Id) && seen.add(item.Id)), parts));
            // A server that ignores MinDateLastSaved would answer every check with the whole list.
            const delta = await this.total(account, {MinDateLastSaved: new Date(synced + 365 * DAY).toISOString()}) === 0;
            return {index: TitleIndex.from(parts), meta: {full: this.now(), synced, delta}};
        }
        async update(account, index, meta) {
            const changed = [];
            const synced = await this.pages(account, {MinDateLastSaved: new Date(meta.synced - OVERLAP).toISOString()}, items => changed.push(...items));
            const next = index.merged(changed), total = await this.total(account);
            // A title the server no longer has is dropped when a search meets
            // it; the list is read again once enough of them have piled up.
            const surplus = next.count - total;
            if (surplus < 0 || (surplus > Math.max(20, total / 50) && this.now() - meta.full > DAY)) return null;
            return {index: next, meta: {...meta, synced}, changed: next !== index};
        }
        // Bring the list up to date: all of it the first time, afterwards the
        // titles added or changed since the last check.
        sync(force = false) {
            const account = this.account;
            if (!account) return Promise.resolve(false);
            if (this.syncing) return this.syncing;
            if (!force && this.now() < this.next) return Promise.resolve(false);
            this.next = this.now() + RECHECK;
            const work = (async () => {
                const {index, meta} = this, age = index && meta ? this.now() - meta.full : Infinity;
                let result = null;
                if (age < RENEW && meta.delta) result = await this.update(account, index, meta);
                // Without a way to ask for changes, the count tells whether the list still holds.
                else if (age < DAY && await this.total(account) === index.count) result = {index, meta, changed: false};
                if (!result) result = {...await this.download(account), changed: true};
                if (this.account !== account) return false;
                Object.assign(this, {index: result.index, meta: result.meta});
                if (result.changed) {
                    this.entries.clear();
                    console.info('Tigerest Theater: library search knows ' + result.index.count + ' titles');
                }
                // An unchanged list is written again only to move its date along.
                if (result.changed || result.meta.synced - this.stored > DAY / 4) await this.save();
                return true;
            })().catch(error => {
                if (this.account === account) this.next = this.now() + RETRY;
                if (!account.abort.signal.aborted) console.warn('Tigerest Theater: library search list was not updated', String(error?.message || error));
                return false;
            }).finally(() => { if (this.syncing === work) this.syncing = null; });
            return this.syncing = work;
        }
        save() {
            const {account, index, meta} = this;
            if (!account || !index || !meta) return Promise.resolve();
            return Promise.resolve().then(() => this.storage.write(account.key, {format: FORMAT, tables: searchTables().version, ...meta,
                ids: index.ids, types: index.types, text: index.text})).then(() => { this.stored = meta.synced; }).catch(() => {});
        }
        // Titles the server no longer returns leave the list.
        forget(ids) {
            if (!this.index || !ids.length) return;
            this.index = this.index.without(new Set(ids));
            clearTimeout(this.saveTimer);
            this.saveTimer = setTimeout(() => this.save(), 2000);
        }

        wrap(api) {
            if (api.tigerestSearchItems) return;
            const search = this, getItems = api.tigerestSearchItems = api.getItems, getItemTypes = api.getItemTypes;
            api.getItems = function (user, options, signal) {
                const list = query => getItems.call(this, user, query, signal);
                if (!search.takesOver(this, user, options)) return list(options);
                // Emby's own call for the kinds found adds the user to this object afterwards.
                const given = {...options};
                return search.answer('items', {options: given, signal, native: () => list({...given}), list});
            };
            if (typeof getItemTypes === 'function') api.getItemTypes = function (user, options, signal) {
                // Emby's own call adds the user to the options it was given.
                const given = {...options}, list = query => getItems.call(this, user, query, signal);
                const native = () => getItemTypes.call(this, user, options, signal);
                return search.takesOver(this, user, given) ? search.answer('types', {options: given, signal, native, list}) : native();
            };
        }
        // Emby completes what is typed into the box at the top of its side
        // menu in a drop-down list of its own. That list keeps the server's
        // answers; the titles found here belong on the search page.
        completion(input) {
            if (!input?.classList?.contains('txtNavDrawerSearch') || typeof input.getItems !== 'function' || input.tigerestCompletion) return;
            const search = this, getItems = input.tigerestCompletion = input.getItems;
            input.getItems = function () {
                search.completing++;
                try { return getItems.apply(this, arguments); } finally { search.completing--; }
            };
        }
        takesOver(api, user, options) {
            return !!(this.index && !this.completing && this.account?.api === api && String(user) === this.account.user && this.enabled()
                && options && typeof options === 'object' && set(options.SearchTerm) && !set(options.Ids)
                && (options.Recursive === true || options.Recursive === 'true')
                // Limit 0 asks for a count, not for items.
                && !(set(options.Limit) && Number(options.Limit) === 0));
        }
        answer(kind, context) {
            const work = kind === 'items' ? this.items(context) : this.types(context);
            // The titles are a help; a failure here leaves the server's own answer.
            return work.catch(error => {
                if (context.signal?.aborted) throw error;
                console.warn('Tigerest Theater: library search fell back to the server', String(error?.message || error));
                return context.native();
            });
        }

        // What the list finds for one search, shared by the requests of one
        // results page: the best results, the kinds found, each kind's row.
        entry(context) {
            const {options} = context, names = Object.keys(options).filter(name => set(options[name]) && !SHAPING.has(name)).sort();
            const key = JSON.stringify(names.map(name => [name, String(options[name])]));
            let entry = this.entries.get(key);
            if (entry && entry.index === this.index && this.now() - entry.at < ENTRY_MS) return entry;
            const index = this.index, types = set(options.IncludeItemTypes) ? String(options.IncludeItemTypes).split(',').map(name => name.trim()) : null;
            const {positions, typed} = index.match(options.SearchTerm, {types, limit: HITS});
            entry = {index, at: this.now(), hits: positions.map(position => index.ids[position]),
                soft: new Set(positions.slice(typed).map(position => index.ids[position])),
                kinds: new Set(positions.map(position => index.typeName(position))), total: 0,
                plain: names.every(name => KNOWN.has(name)), settled: null, others: [], seen: 0, done: false, filling: Promise.resolve()};
            this.entries.delete(key);
            this.entries.set(key, entry);
            while (this.entries.size > 16) this.entries.delete(this.entries.keys().next().value);
            this.sync().catch(() => {});
            return entry;
        }
        // The server's items for these ids, in their order. It applies the
        // request's other options, so a filtered request drops what it excludes.
        async byIds(context, ids, shape = {}) {
            if (!ids.length) return [];
            const query = {...context.options, ...shape, Ids: ids.join(','), Limit: ids.length, EnableTotalRecordCount: false};
            for (const name of ['SearchTerm', 'StartIndex', 'SortBy', 'SortOrder', 'userId']) delete query[name];
            const found = new Map(((await context.list(query))?.Items || []).map(item => [idOf(item), item]));
            return ids.filter(id => found.has(id)).map(id => found.get(id));
        }
        // With filters the list knows nothing of (a library, favourites), ask
        // the server which of the titles found pass them.
        settle(context, entry) {
            if (entry.plain) return Promise.resolve();
            return entry.settled ||= (async () => {
                const kept = [];
                for (let at = 0; at < entry.hits.length; at += 100)
                    kept.push(...await this.byIds(context, entry.hits.slice(at, at + 100), {Fields: '', EnableImages: false, EnableUserData: false}));
                entry.hits = kept.map(idOf);
                entry.kinds = new Set(kept.map(item => item.Type));
            })();
        }
        // The server's own results that the list did not find, read as far as needed.
        fill(context, entry, wanted) {
            return entry.filling = entry.filling.catch(() => {}).then(async () => {
                const known = new Set(entry.hits);
                while (!entry.done && entry.hits.length - entry.soft.size + entry.others.length < wanted) {
                    const page = (await context.list({...context.options, StartIndex: entry.seen, Limit: 100, Fields: '',
                        EnableImages: false, EnableUserData: false, EnableTotalRecordCount: false}))?.Items || [];
                    entry.seen += page.length;
                    for (const item of page) if (!known.has(idOf(item))) entry.others.push(idOf(item));
                    if (page.length < 100) entry.done = true;
                }
            });
        }
        async items(context) {
            const {options} = context, entry = this.entry(context);
            if (entry.hits.length) await this.settle(context, entry);
            if (!entry.hits.length) return context.native();
            const start = Math.max(0, Number(options.StartIndex) || 0), limit = Number(options.Limit) > 0 ? Number(options.Limit) : Infinity;
            // The order of the results: titles that hold the search as typed,
            // then the server's own results, then the titles reached by
            // pinyin or by sound, which wait until the server's are all read.
            const isSoft = id => entry.soft.has(id), typed = entry.hits.filter(id => !isSoft(id)), soft = entry.hits.filter(isSoft);
            if (start > 0) {
                await this.fill(context, entry, start + limit);
                const all = typed.concat(entry.others, entry.done ? soft : []);
                const read = entry.hits.length + entry.others.length;
                // Not all read yet: more than this, or as many as the server said at first.
                return {Items: await this.byIds(context, all.slice(start, start + limit)), TotalRecordCount: entry.done ? read : Math.max(read + 1, entry.total)};
            }
            const wanted = typed.concat(soft).slice(0, limit);
            const [mine, theirs] = await Promise.all([this.byIds(context, wanted), typed.length < limit ? context.native() : null]);
            if (entry.plain && mine.length < wanted.length) {
                const found = new Set(mine.map(idOf)), gone = wanted.filter(id => !found.has(id));
                entry.hits = entry.hits.filter(id => !gone.includes(id));
                this.forget(gone);
            }
            const known = new Set(entry.hits), rest = (theirs?.Items || []).filter(item => !known.has(idOf(item)));
            entry.total = Number(theirs?.TotalRecordCount) || 0;
            if (theirs && !entry.seen) {
                entry.seen = theirs.Items?.length || 0;
                entry.others = rest.map(idOf);
                entry.done = entry.seen < limit;
            }
            const more = theirs && (theirs.Items?.length || 0) >= limit;
            const items = mine.filter(item => !isSoft(idOf(item))).concat(rest, more ? [] : mine.filter(item => isSoft(idOf(item))));
            return {...theirs, Items: items.slice(0, limit),
                TotalRecordCount: Math.max(entry.hits.length + rest.length, Number(theirs?.TotalRecordCount) || 0)};
        }
        // The kinds of item a search found; the results page shows a row for each.
        async types(context) {
            const entry = this.entry(context);
            const [native] = await Promise.all([context.native(), entry.hits.length ? this.settle(context, entry) : null]);
            const listed = new Set((native?.Items || []).map(type => type.Name));
            const added = TYPE_NAMES.filter(name => name && entry.hits.length && entry.kinds.has(name) && !listed.has(name));
            return added.length ? {...native, Items: added.map(Name => ({Name})).concat(native?.Items || [])} : native;
        }
        state() {
            return {enabled: this.enabled(), account: this.account?.key || '', titles: this.index?.count ?? null,
                synced: this.meta?.synced ?? null, full: this.meta?.full ?? null, syncing: !!this.syncing};
        }
    }

    window.TigerestLibrarySearch = {fold, TitleIndex, LibrarySearch, searchTables, instance: null};
    window._librarySearchPlugin = class extends LibrarySearch {
        constructor(options) { super(options); window.TigerestLibrarySearch.instance = this; }
    };
})();

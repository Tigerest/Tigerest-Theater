(function () {
    'use strict';
    // The home for the native pages (3.3.8): what homeGallery.js reads and says,
    // without a page. It runs only while TigerestNativePages.enabled(); the
    // gallery then starts and stops it with Emby's home view. Loaded after
    // homeData.js, homeGallery.js and nativePages.js. One model lives as long as
    // the document: coming back to the home shows what was there and reads it
    // again behind it.
    //
    // ---- page -> native: TigerestNativePages.send(topic, data) -----------------
    // A topic is sent when its content changed. All texts are plain text. reason
    // says why, for the motion: 'start' (asked for by home.start), 'open' (first
    // visit), 'data' (the server's content changed: no motion of the order), and,
    // for what the viewer did, 'folder', 'summary', 'order', 'retry'.
    //
    // home.status  {state, text, retry, retryText, hero}
    //     state 'loading' | 'ready' | 'empty' | 'failed' | 'signed-out'. All but
    //     'ready' cover the big picture with text; retry: with a button retryText
    //     that calls home.retry. hero 'keep' | 'recent': the row the big picture
    //     begins with, at its first work, when it shows none yet; '' if not ready.
    // home.prefs   {order, orders:[{value,text}], summary, summaries:[{value,text}],
    //               wall, organize}
    //     order 'resume' | 'recent' | 'release' | 'rating' (home.displayOrder);
    //     summary 'continue' | 'favorites' and summaries: the menu under the title
    //     of row keep, its last entry being organize (the text 整理首页); wall:
    //     whether the poster wall is on.
    // home.bar     {links:[{go,text,shown,enabled}], search}
    //     go 'home' | 'library' | 'schedule' | 'favorites', to be passed to
    //     home.go; search: whether there is a search page.
    // home.folders {reason, items:[{id,name,label,kind,type,art,focus:[x,y],visible}]}
    //     All folders in their order; only visible ones are on the home. kind
    //     'favorites' or ''; type: Emby's CollectionType or ''; art 'anime' |
    //     'movies' | 'series' | 'favorites': home-art/<art>.png, cropped around
    //     focus (percent, as in CSS object-position). The folder marked as chosen
    //     is the library of row recent.
    // home.banner  {id, picture, x, y}
    //     A picture of the viewer's own for the folder id: a data URL (JPEG, at
    //     most 1280 wide) cropped around x, y; picture '' = back to the drawing.
    // home.row     {reason, row, state, library:{id,name,kind,type}, title, sticker,
    //               more, text, retry, ids?, cards?}
    //     row 'keep' | 'recent'; state 'loading' | 'ready' | 'empty' | 'failed';
    //     library kind 'continue' | 'favorites' | ''; sticker: home-art/<sticker>.png;
    //     more: the text of the button at the right (home.library with the
    //     library's id), '' = no button; text: what to say while loading, empty or
    //     failed. ids: the whole row in order. cards: those that are new in this
    //     row or changed since the last message for it; every other id keeps its
    //     card. Without ids (loading) the works from before stay, dimmed.
    // home.card    {row, reason:'count', card}
    //     The episodes of one series were counted: the card in place of the old one.
    // home.today   {state, title, more, text, date, items:[{key,time,tip,title,
    //               number,state,tone,label,id,type,poster}]}
    //     state 'none' (no panel, the big picture takes its room) | 'loading' (text)
    //     | 'ready' | 'empty' (nothing today: text, date). tone 'new' | 'in' | 'wait' | ''; number '第 7 集' or ''; id ''
    //     = not in the library. more: 整周, calls home.go {to:'schedule'}.
    // home.ahead   {id, posters:[url]}
    //     The works of folder id are known by now: posters worth loading early.
    // home.top     {}          Emby asks the home to scroll to its beginning.
    //
    // A card:
    //   {id, type, year, name, line, badge, dot, percent, label, poster,
    //    unwatched: true|false|null, played: int|null, total: int|null,
    //    resume: {id, ticks, length, percent} | null,
    //    hero: {kicker, title, subtitle, overview, art, wide, ambient, label,
    //           meter: {percent, text} | null,
    //           primary: {act,text,icon}, secondary: {act,text}|null, tertiary: {act,text}|null}}
    //   line: the second line under the name ('' = keep its room); badge 'N 集未看';
    //   dot: unwatched, not counted yet; percent 0-100: the bar at the poster's
    //   foot, 0 = none; poster, art, ambient: addresses, '' = no picture; in the
    //   first two {width} stands for the width in device pixels, as in every address
    //   here (not on a server whose addresses are made in another way); wide false:
    //   art is a poster, for the right part of the panel; icon 'play' |
    //   'next'; act 'resume' -> home.play, 'detail' -> home.open, 'library' ->
    //   home.library with the row's library. Ticks are 100 ns.
    //   The same work can stand in both rows: key by row + id.
    //
    // ---- native -> page: TigerestNativePages.methods ---------------------------
    // Loading is told by the topics; the methods that load answer {} at once, and
    // a newer call takes the place of an older one.
    //
    // home.start   {}                 -> {active}   Sends every topic again with
    //     all it knows; to be called by a page that has just been made. active
    //     false: the home is not open. What is known is sent all the same; nothing
    //     if it belongs to another account, or if there is none yet: the topics
    //     follow when the home opens.
    // home.folder  {id}               row recent turns to this folder (hover, first
    //     tap). For the folder it showed before a turn under way: that is given up.
    // home.summary {value}            row keep shows 'continue' or 'favorites'; saved.
    // home.move    {id, to}           folder id takes the place of folder `to`; saved.
    // home.layout  {items:[{id, visible}]}   order and visibility of all; saved.
    // home.retry   {}                 what failed or is empty is read again.
    // home.refresh {}                 both rows are read again behind what is shown.
    // home.open    {id, row?}         -> {opened:true} when the work's page is there
    // home.play    {id, row?}         -> {accepted:true}; the course: topic playback.
    //     Without anything to go on with, or when it does not start, the work opens.
    // home.library {id}               -> {opened:true}
    // home.broadcast {key}            -> {opened:true}; the work, or the schedule
    // home.go      {to}               -> {opened:true}; library: the folder of row
    //     recent, else the first; schedule, favorites, search, settings.
    // Errors carry code: 'unavailable' (no home, or another account by now),
    // 'invalid' (no such work or folder), 'busy' (a page is changing), 'failed'.
    //
    // While the home is open, the topics userData and library make it read both rows
    // again (home.row, reason 'data'). The works shown here are known to the bridge's
    // items, so that open {to:'item', id} and menu {id} work for them.
    // Other scripts of the page (onboardingTour.js) read TigerestHomeModel.current,
    // null until the home was opened, and its state as in home.status.
    const Gallery = window.TigerestHomeGallery, Shared = Gallery?.shared, Home = window.TigerestHomeData;
    if (!Shared || !Home) return;
    // As on the page: a row older than FRESH_MS is read again behind what it
    // shows, and folders are read ahead at most once in AHEAD_MS.
    // The list of the folders that did not come behind what is shown is asked for
    // again after LIST_WAIT, then after twice as long, up to LIST_MOST.
    const LIST_WAIT = 10000, LIST_MOST = 300000;
    const MOVED_MS = 10000, FRESH_MS = 60000, AHEAD_MS = 600000, AHEAD_WAIT = 1800, TODAY_WAIT = 300, CHANGED_WAIT = 1200, POSITION_WAIT = 30000, BUSY_MS = 2500, AHEAD_POSTERS = 10, OVERVIEW = 400;
    const fail = (code, message = code) => Object.assign(new Error(message), {code});
    const settings = () => window.jmpInfo?.settings?.home || {};
    const send = (topic, data) => window.TigerestNativePages?.send?.(topic, data);
    const idle = work => window.requestIdleCallback ? window.requestIdleCallback(work, {timeout: 1500}) : setTimeout(work, 50);
    const sized = url => url.replace(/([?&]maxWidth=)\d+/i, '$1{width}');
    const shelfKey = (kind, library) => kind + ' ' + library.Id;
    const brief = library => library && {id: library.Id, name: library.Name || '', kind: library.kind || '', type: library.CollectionType || ''};
    const blank = kind => ({kind, library: null, state: '', shown: null, abort: null, token: 0, sent: new Map(), head: ''});
    let shared = null;

    class HomeModel {
        constructor() {
            Object.assign(this, {options: {}, active: false, generation: 0, session: '', api: null, data: null, order: 'resume', summary: null,
                said: new Map(), cache: new Map(), counts: new Map(), banners: new Map(), marks: new Map()});
            this.clear();
        }
        // Nothing kept from one account is shown to another.
        clear() {
            Object.assign(this, {candidates: [], layoutRows: null, libraries: [], layoutText: '', ahead: null, week: null, today: null, owed: false, checked: 0, state: 'loading', stateText: '', hero: '', missed: 0,
                rows: {keep: blank('keep'), recent: blank('recent')}});
            for (const known of [this.said, this.cache, this.counts, this.banners, this.marks]) known.clear();
        }
        valid(generation = this.generation) { return this.active && generation === this.generation && Shared.who(this.options.apiProvider()) === this.user; }

        async start({signal} = {}) {
            this.halt();
            const generation = ++this.generation, api = this.api = this.options.apiProvider(), session = Shared.identity(api);
            const order = Home.normalizeOrder(settings().displayOrder), sorted = order !== this.order;
            if (session !== this.session) this.clear(); else if (sorted) this.cache.clear();
            Object.assign(this, {active: true, session, user: Shared.who(api), order, abort: new AbortController()});
            signal?.addEventListener('abort', () => { if (generation === this.generation) this.stop(); }, {once: true, signal: this.abort.signal});
            if (!api || !api.getCurrentUserId()) { this.status('signed-out', '请先登录服务器。'); return; }
            this.movedTimer = setInterval(() => this.followServer(generation), MOVED_MS);
            this.data = new Home(api); this.summary = Home.summaryEntry();
            const first = !this.layoutRows;
            if (first || this.state === 'failed') this.status('loading', '正在载入媒体库…');
            this.tellPrefs(); this.tellBar();
            let candidates = null;
            try { candidates = await this.data.candidates(this.abort.signal); } catch (error) {
                if (!this.valid(generation) || error.name === 'AbortError') return;
                if (first) { this.status('failed', '媒体库加载失败，请重试。'); return; }
            }
            if (!this.valid(generation)) return;
            if (candidates) { this.listed = generation; this.missed = 0; } else {
                // The folders known from before serve, and what is in them is read again all the same.
                candidates = this.candidates.map(library => Shared.everywhere(library) ? this.summary : library);
                this.listTimer = setTimeout(() => this.start(), Math.min(LIST_WAIT * 2 ** this.missed++, LIST_MOST));
            }
            this.candidates = candidates;
            const layout = this.savedLayout();
            this.arrange(Home.arrange(candidates, Home.readLayout(Home.layoutKey(api))), first ? 'open' : layout === this.layoutText ? 'data' : 'order');
            this.prepareToday();
            const {recent} = this.rows, folder = this.folderById(recent.library?.Id) || this.firstFolder();
            const again = (kind, library, reason) => {
                const row = this.rows[kind], quiet = !sorted && row.library?.Id === library.Id && (row.state === 'ready' || row.state === 'empty');
                return this.load(kind, library, {refresh: true, quiet, reason: quiet ? 'data' : first ? 'open' : sorted ? 'order' : reason});
            };
            await Promise.all([again('keep', this.summary, 'summary'), folder && again('recent', folder, 'folder')]);
            if (!this.valid(generation)) return;
            this.aheadTimer = setTimeout(() => this.readAhead(generation), AHEAD_WAIT);
            this.todayTimer = setTimeout(() => idle(() => this.loadToday(generation)), TODAY_WAIT);
        }
        halt() {
            this.abort?.abort();
            for (const timer of [this.aheadTimer, this.todayTimer, this.changedTimer, this.listTimer, this.askTimer]) clearTimeout(timer);
            clearInterval(this.movedTimer);
            this.todayLeave?.(); this.todayLeave = this.ahead = null; this.changedDue = 0;
            for (const row of Object.values(this.rows)) { row.abort?.abort(); row.token++; }
        }
        stop() {
            this.halt(); this.active = false; ++this.generation;
            // The works stay known for the way back, to be read again when they are looked at. Where to go on is
            // only told once that is done, it may have been watched by then; the rows on show are read at once.
            const shown = Object.values(this.rows).map(row => row.shown?.cards);
            for (const shelf of this.cache.values()) {
                shelf.at = 0;
                if (!shown.includes(shelf.cards)) for (const card of shelf.cards) delete card.resumeItem;
            }
        }

        // ---- telling ----------------------------------------------------------------
        tell(topic, data, reason) {
            const text = JSON.stringify(data);
            if (this.said.get(topic) === text) return;
            this.said.set(topic, text);
            send(topic, reason ? {reason, ...data} : data);
        }
        status(state, text = '', hero = '') {
            Object.assign(this, {state, stateText: text, hero});
            this.tell('home.status', {state, text, retry: state === 'failed', retryText: '重试', hero});
            this.options.changed?.(this);
        }
        // From the rows: what the big picture can show.
        judge() {
            const {keep, recent} = this.rows, has = row => !!row.shown?.cards.length, busy = row => !row.library || row.state === 'loading';
            if (has(keep) || (has(recent) && !busy(keep))) this.status('ready', '', has(keep) ? 'keep' : 'recent');
            else if (!busy(keep) && !busy(recent)) {
                if (keep.state === 'failed' || recent.state === 'failed') this.status('failed', '作品加载失败，请重试。');
                else this.status('empty', '这里还没有可展示的作品。');
            }
        }
        tellPrefs() {
            this.tell('home.prefs', {order: this.order, orders: Object.entries(Home.orders).map(([value, text]) => ({value, text})),
                summary: this.summary.kind, summaries: [{value: 'continue', text: '继续观看'}, {value: 'favorites', text: '我的收藏'}],
                wall: !!window.TigerestAnimeIndex?.instance?.enabled?.(), organize: '整理首页'});
        }
        tellBar() {
            this.tell('home.bar', {links: Shared.LINKS.map(([go, text]) => ({go, text, shown: go !== 'schedule' || !!(this.week && window.TigerestAnimeWall?.showSchedule),
                enabled: go !== 'library' || this.libraries.length > 0})), search: Shared.searchable(this.options.router)});
        }
        tellFolders(reason) {
            const some = this.layoutRows.some(row => row.visible);
            this.tell('home.folders', {items: this.layoutRows.map((row, index) => {
                const library = Shared.folderOf(row.library), art = Shared.artKey(library), name = Shared.folderName(library, index);
                return {id: library.Id, name, label: name + '，' + (library.kind === 'favorites' ? '查看收藏' : '进入媒体库'), kind: library.kind || '', type: library.CollectionType || '',
                    art, focus: Shared.artFocus(art), visible: !some || row.visible};
            })}, reason);
        }
        tellRow(row, reason, whole = false) {
            const {library, state, shown} = row, out = {row: row.kind, state, library: brief(library), ...Shared.rowText(row.kind, library, this.order),
                text: state === 'loading' ? '正在载入作品…' : state === 'failed' ? '作品加载失败。' : state === 'empty' ? Shared.emptyText(library) : '', retry: state === 'failed'};
            const head = JSON.stringify(out);
            let same = head === row.head;
            if (state !== 'loading' || !shown || whole) {
                const views = shown ? shown.cards.map((card, index) => this.view(row.kind, shown.library, card, index)) : [];
                const next = new Map(views.map(view => [view.id, JSON.stringify(view)]));
                out.ids = [...next.keys()];
                out.cards = whole ? views : views.filter(view => row.sent.get(view.id) !== next.get(view.id));
                same = same && !out.cards.length && [...row.sent.keys()].join() === out.ids.join();
                row.sent = next;
            }
            if (same && !whole) return;
            row.head = head;
            send('home.row', {reason, ...out});
        }
        tellCard(row, card) {
            const index = row.shown?.cards.indexOf(card) ?? -1;
            if (index < 0) return;
            const view = this.view(row.kind, row.shown.library, card, index), text = JSON.stringify(view);
            if (row.sent.get(view.id) === text) return;
            row.sent.set(view.id, text);
            send('home.card', {row: row.kind, reason: 'count', card: view});
        }
        view(kind, library, card, index) {
            const {item, resumeItem: resume} = card, data = resume?.UserData || {}, count = Shared.counted(card), art = this.data.artwork(item, 'hero');
            const {meter, ...hero} = Shared.heroText(card, {keep: kind === 'keep', library, index, playable: !!resume && typeof this.options.playback?.play === 'function'});
            if (hero.overview.length > OVERVIEW) hero.overview = hero.overview.slice(0, OVERVIEW) + '…';
            return {id: item.Id, type: item.Type || '', year: item.ProductionYear || 0, ...Shared.coverText(card), poster: sized(this.data.artwork(item, 'poster')),
                unwatched: card.watchState?.unwatched ?? null, played: count?.played ?? null, total: count?.total ?? null,
                resume: resume ? {id: resume.Id, ticks: Number(data.PlaybackPositionTicks) || 0, length: Number(resume.RunTimeTicks) || 0, percent: Number(data.PlayedPercentage) || 0} : null,
                hero: {...hero, meter: meter.percent > 0 ? meter : null, art: sized(art), wide: Shared.hasBackdrop(item), ambient: art ? this.data.artwork(item, 'ambient') : ''}};
        }
        // The same server answers at another address: the pictures not loaded yet are asked for there.
        followServer(generation) {
            const session = Shared.identity(this.options.apiProvider());
            if (!this.valid(generation) || session === this.session) return;
            const api = this.options.apiProvider();
            this.session = session;
            if (api !== this.api) { this.api = api; this.data = new Home(api); }
            for (const row of Object.values(this.rows)) if (row.shown) this.tellRow(row, 'data');
            if (this.layoutRows) this.tellToday();      // before the folders are known it is still being read
            this.bannersChanged();
        }
        // Everything once more, for a native page that has just been made.
        tellAll() {
            this.said.clear();
            if (this.summary) this.tellPrefs();
            this.tellBar();
            if (this.layoutRows) this.tellFolders('start');
            for (const [id, {mark, ...banner}] of this.banners) if (banner.picture) send('home.banner', {id, ...banner});
            for (const row of Object.values(this.rows)) if (row.library) this.tellRow(row, 'start', true);
            this.tellToday();
            this.status(this.state, this.stateText, this.hero);
        }

        // ---- the folders ------------------------------------------------------------
        folderById(id) { return this.libraries.find(library => library.Id === id) || null; }
        firstFolder() { return this.libraries.find(library => library.kind !== 'favorites') || this.libraries[0] || null; }
        savedLayout() { return JSON.stringify(Home.readLayout(Home.layoutKey(this.api))); }
        arrange(rows, reason) {
            this.layoutRows = rows; this.layoutText = this.savedLayout();
            const shown = rows.filter(row => row.visible);
            this.libraries = (shown.length ? shown : rows).map(row => Shared.folderOf(row.library));
            this.tellFolders(reason); this.tellBar(); this.bannersChanged();
            this.options.changed?.(this);
        }
        applyLayout(rows, save) {
            if (!this.valid() || !this.layoutRows) return;
            if (save) Shared.saveHomeSetting('libraryLayout', Home.writeLayout(Home.layoutKey(this.api), rows));
            this.arrange(rows, 'order');
            const first = this.firstFolder();
            if (first && !this.folderById(this.rows.recent.library?.Id)) this.load('recent', first, {reason: 'order'});
        }
        rowsOf(ids) {
            const byId = new Map(this.layoutRows.map(row => [Shared.folderOf(row.library).Id, row]));
            return ids.map(id => { if (!byId.has(id)) throw fail('invalid', 'no such folder'); return byId.get(id); });
        }
        move({id, to}) {
            this.rowsOf([id, to]);
            const rows = this.layoutRows.slice(), ids = rows.map(row => Shared.folderOf(row.library).Id);
            if (id === to) return;
            rows.splice(ids.indexOf(to), 0, ...rows.splice(ids.indexOf(id), 1));
            this.applyLayout(rows, true);
        }
        setLayout({items = []}) {
            if (!items.some(item => item.visible)) throw fail('invalid', '首页至少保留一个媒体夹。');
            const named = this.rowsOf(items.map(item => item.id)).map((row, index) => ({library: row.library, visible: !!items[index].visible}));
            const rest = this.layoutRows.filter(row => !named.some(one => one.library === row.library));
            this.applyLayout(named.concat(rest), true);
        }
        // Banners are kept in this browser profile (homeGallery.js), so the page hands them over.
        async bannersChanged() {
            const {session, api} = this;
            await Promise.all(this.libraries.map(async library => {
                const known = this.banners.get(library.Id);
                let banner = null;
                try { banner = await Shared.bannerPicture(Gallery.prototype.bannerKey.call({api}, library), known); } catch (error) { /* The drawing serves. */ }
                if (session !== this.session || banner?.mark === known?.mark) return;
                if (banner) this.banners.set(library.Id, banner); else this.banners.delete(library.Id);
                send('home.banner', {id: library.Id, picture: banner?.picture || '', x: banner?.x ?? 50, y: banner?.y ?? 50});
            }));
        }

        // ---- the rows ---------------------------------------------------------------
        async load(kind, library, {reason, refresh = false, quiet = false}) {
            const row = this.rows[kind], key = shelfKey(kind, library);
            row.abort?.abort(); row.abort = new AbortController();
            const generation = this.generation, signal = row.abort.signal, token = ++row.token;
            const current = () => this.valid(generation) && !signal.aborted && token === row.token;
            const known = refresh ? null : this.cache.get(key);
            if (known) {
                this.turn(row, library, known.cards, reason);
                if (Date.now() - known.at < FRESH_MS) { this.count(row, signal); return; }
                quiet = true; reason = 'data';
            }
            if (!quiet) { row.library = library; row.state = 'loading'; this.tellRow(row, reason); }
            try {
                const cards = await (this.ahead?.key === key && !refresh ? this.ahead.cards : this.data.load(library, signal, this.order));
                if (!current()) return;
                this.cache.set(key, {cards, at: Date.now(), read: Date.now()});
                this.turn(row, library, cards, reason);
                this.count(row, signal);
            } catch (error) {
                // Behind what is shown a failure changes nothing.
                if (!current() || quiet) return;
                row.state = 'failed'; row.shown = null; this.tellRow(row, reason); this.judge();
            }
        }
        turn(row, library, cards, reason) {
            for (const card of cards) if (!Shared.counted(card)) card.lastCount = this.counts.get(card.item.Id);
            Object.assign(row, {library, shown: {library, cards}, state: cards.length ? 'ready' : 'empty'});
            window.TigerestNativePages?.items?.add?.(cards.flatMap(card => [card.item, card.latestEpisode, card.resumeItem]).filter(Boolean));
            this.tellRow(row, reason); this.judge();
        }
        count(row, signal) {
            const {cards} = row.shown;
            this.data.loadWatchProgress(cards, signal, card => {
                if (signal.aborted) return;
                this.counts.set(card.item.Id, card.watchState);
                if (this.valid()) this.tellCard(row, card);
            }).catch(error => { if (error.name !== 'AbortError') console.warn('Tigerest Theater: unable to refresh home watch progress', error); });
        }
        folder({id}) {
            const row = this.rows.recent, library = this.folderById(id);
            if (!library) throw fail('invalid', 'no such folder');
            if (row.library?.Id === id && (row.state === 'ready' || row.state === 'loading')) return;
            // Back before the row turned to the folder passed over: it is known, so it comes at once, and what
            // was being read for it goes on.
            this.load('recent', library, {reason: 'folder'});
        }
        useSummary({value}) {
            const next = Home.summaryEntry(value);
            if (!this.layoutRows || next.kind !== value) throw fail('invalid', 'no such row');
            if (next.Id === this.rows.keep.library?.Id) return;
            Shared.saveHomeSetting('summaryEntry', value);
            this.summary = next;
            this.candidates = this.candidates.map(library => Shared.everywhere(library) ? next : library);
            this.layoutRows = this.layoutRows.map(row => Shared.everywhere(row.library) ? {...row, library: next} : row);
            this.options.changed?.(this);
            this.tellPrefs();
            this.load('keep', next, {reason: 'summary'});
        }
        retry() {
            if (this.listed !== this.generation) { this.start(); return; }   // the folders did not come
            if (!this.today?.day) this.loadToday(this.generation);
            if (this.state !== 'ready') this.status('loading', '正在载入作品…');
            for (const row of Object.values(this.rows)) if (row.library && row.state !== 'loading' && !row.shown?.cards.length) this.load(row.kind, row.library, {refresh: true, reason: 'retry'});
        }
        refresh() {
            // What is known of the others is as old. So is what a row on show had, if it turns to another folder before it is read.
            for (const shelf of this.cache.values()) shelf.at = 0;
            for (const row of Object.values(this.rows)) if (row.state === 'ready' || row.state === 'empty') this.load(row.kind, row.library, {refresh: true, quiet: true, reason: 'data'});
        }
        // Playing and marking send several notices in a row. A film that plays on
        // another device tells its position every few seconds: that can wait.
        changed(wait = CHANGED_WAIT) {
            const due = Date.now() + wait;
            if (wait <= CHANGED_WAIT) this.owed = true;      // also while the home is not in front
            if (!this.active || (this.changedDue > Date.now() && this.changedDue <= due && wait > CHANGED_WAIT)) return;
            clearTimeout(this.changedTimer); this.changedDue = due;
            this.changedTimer = setTimeout(() => {
                this.changedDue = 0;
                if (this.valid()) { this.refresh(); this.askToday(); }
            }, wait);
        }
        marked(items = []) {
            let news = false;
            for (const {itemId, played, favorite, positionTicks} of items) {
                const mark = [played, favorite, positionTicks > 0].join();
                news = news || this.marks.get(itemId) !== mark; this.marks.set(itemId, mark);
            }
            this.changed(news ? CHANGED_WAIT : POSITION_WAIT);
        }
        // The native side drops all it knows with every other account, also when the
        // same one signs in again.
        account({key = ''} = {}) {
            if (key === this.key) return;
            this.key = key;
            if (!this.valid()) { this.halt(); this.clear(); this.session = this.user = ''; if (this.active) this.start(); }
            else if (Shared.identity(this.options.apiProvider()) !== this.session) this.start(); else this.tellAll();
        }
        // A pointer passes over the folders faster than they load, so their works
        // are read while the home rests: one at a time, none after a failure.
        async readAhead(generation) {
            for (const library of this.libraries.slice()) {
                await new Promise(idle);
                if (!this.valid(generation)) return;
                const key = shelfKey('recent', library), known = this.cache.get(key);
                if (this.rows.recent.library?.Id === library.Id || (known && Date.now() - known.read < AHEAD_MS)) continue;
                try {
                    this.ahead = {key, cards: this.data.load(library, this.abort.signal, this.order)};
                    const cards = await this.ahead.cards;
                    if (!this.valid(generation)) return;
                    if (this.cache.get(key) !== known) continue;   // looked at in the meantime
                    this.cache.set(key, {cards, at: Date.now(), read: Date.now()});
                    send('home.ahead', {id: library.Id, posters: cards.slice(0, AHEAD_POSTERS).map(card => sized(this.data.artwork(card.item, 'poster'))).filter(Boolean)});
                } catch (error) { return; } finally { if (this.ahead?.key === key) this.ahead = null; }
            }
        }
        // The settings window changed something of the home, or the wall's switch.
        settingsChanged() {
            if (!this.valid() || !this.layoutRows) return;   // start() reads them
            if (Home.normalizeOrder(settings().displayOrder) !== this.order) { this.start(); return; }
            const {kind} = Home.summaryEntry();
            if (kind !== this.summary.kind) this.useSummary({value: kind});
            if (this.savedLayout() !== this.layoutText) this.applyLayout(Home.arrange(this.candidates, Home.readLayout(Home.layoutKey(this.api))), false);
            const week = this.week;
            this.prepareToday(); this.tellPrefs();
            if (this.week && !week) this.loadToday(this.generation);
        }

        // ---- today's broadcasts -----------------------------------------------------
        prepareToday() {
            const enabled = !!window.TigerestAnimeIndex?.instance?.enabled?.();
            this.week = enabled ? Gallery.scheduleLibrary(this.candidates) : null;
            if (this.today && this.today.library.Id !== this.week?.Id) this.today = null;
            this.tellToday(); this.tellBar();
        }
        // What a message was about may be in the panel too. The shelf is checked at most every 20 s, and after a check
        // that had to read all of it again only 5 min later: what comes sooner waits for that, also until the next visit.
        askToday() {
            const store = window.TigerestAnimeIndex?.instance, shelf = this.week && store?.shelves?.get(String(this.week.Id)), generation = this.generation;
            if (!this.owed || !this.todayLeave || !shelf) return;
            clearTimeout(this.askTimer);
            this.askTimer = setTimeout(() => {
                if (!this.valid(generation)) return;
                this.owed = false; this.checked = store.now();
                const full = shelf.meta?.full;
                void Promise.resolve(shelf.refresh(true)).then(() => { if (shelf.failed || (full && shelf.meta?.full !== full)) this.checked = store.now() + 280e3; }, () => {});
            }, Math.max(0, 20e3 - (store.now() - Math.max(shelf.checked || 0, this.checked))));
        }
        loadToday(generation) {
            const index = window.TigerestAnimeIndex, store = index?.instance, library = this.week;
            if (!this.valid(generation) || !library) return;
            this.todayLeave?.(); this.todayLeave = null;
            let shelf = null, timer = 0;
            try { shelf = store.open({id: library.Id, name: library.Name || '', type: 'tvshows'}); } catch (error) { shelf = null; }
            const show = (day, quiet = false) => { this.today = {library, day, quiet}; this.tellToday(); };
            if (!shelf) { show(null); return; }
            const draw = async () => {
                const known = shelf.index;
                if (!this.valid(generation) || this.week !== library) return;
                if (!known) { if (shelf.failed || shelf.error) show(null); return; }
                const now = () => this.valid(generation) && this.week === library && shelf.index === known;
                const dayOf = answer => { try { return index.schedule({...known, clock: index.clockAt(store.now(), store.local)}, answer, {}).week.find(one => one.today); } catch (error) { return null; } };
                let answer = null, slow = 0;
                // A backend that does not answer: what it said before stands meanwhile. Without that the day would be told wrong.
                if (known.enriched) {
                    if (!this.today?.day) slow = setTimeout(() => { const kept = now() && store.keptSchedule(), day = kept && dayOf(kept); if (day?.items.length) show(day); }, 2000);
                    try { answer = await store.schedule(); } catch (error) { answer = null; } finally { clearTimeout(slow); }
                }
                if (!now()) return;
                const day = dayOf(answer);
                // Works that the backend is being asked about may be on today: what was said stands until it has answered.
                if (answer && !day?.items.length && shelf.learning) { shelf.learning.then(() => { if (now()) draw(); }); return; }
                // Without its answer there may be something that is not known.
                show(day, !!answer && index.keepsUp(known));
            };
            const off = shelf.on(() => { clearTimeout(timer); timer = setTimeout(draw, 250); });
            // The day turns, and what was to come today has been broadcast.
            const minutes = setInterval(draw, 60e3);
            this.todayLeave = () => { off?.(); clearTimeout(timer); clearInterval(minutes); };
            draw(); this.askToday();
        }
        broadcasts() {
            const seen = new Map();
            return (this.today?.day?.items || []).map(entry => {
                const name = [entry.card?.id || entry.subjectId || entry.title, entry.season?.i ?? ''].join('/'), again = seen.get(name) || 0;
                seen.set(name, again + 1);
                return {key: again ? name + '/' + again : name, entry};
            });
        }
        tellToday() {
            const items = this.broadcasts(), frame = {title: '今日放送', more: '整周', text: '', date: '', items: []};
            // Nothing today in a library that new episodes come to: the panel stays and says so.
            if (this.week && this.today?.quiet && this.today.day && !items.length) { this.tell('home.today', {state: 'empty', ...frame, text: Shared.NOTHING_TODAY, date: Shared.dayText(this.today.day)}); return; }
            if (!this.week || (this.today && !items.length)) { this.tell('home.today', {state: 'none', ...frame}); return; }
            if (!this.today) { this.tell('home.today', {state: 'loading', ...frame, text: '正在读取今日放送…'}); return; }
            this.tell('home.today', {state: 'ready', ...frame, date: Shared.dayText(this.today.day), items: items.map(({key, entry}) => {
                let poster = '';
                try { if (entry.poster) poster = sized(this.api.getImageUrl(entry.poster.id, {type: 'Primary', maxWidth: 160, tag: entry.poster.tag, quality: 90})); } catch (error) { /* No picture. */ }
                return {key, ...Shared.broadcastText(entry), id: entry.card?.id || '', type: !entry.card ? '' : entry.card.kind === 'movie' ? 'Movie' : 'Series', poster};
            })});
        }

        // ---- leaving the home ---------------------------------------------------------
        find(id, kind) {
            for (const row of kind ? [this.rows[kind]] : Object.values(this.rows)) {
                const card = row?.shown?.cards.find(one => String(one.item.Id) === String(id));
                if (card) return {card, library: row.shown.library};
            }
            throw fail('invalid', 'no such work');
        }
        // The way back is kept by homeMotion.js, as for the page's own cards.
        async leave(go) {
            for (let waited = 0; window.TigerestHomeMotion?.busy; waited += 50) {
                if (waited >= BUSY_MS) throw fail('busy', 'the page is still turning');
                await new Promise(resolve => setTimeout(resolve, 50));
            }
            await go(window.TigerestHomeMotion);
            return {opened: true};
        }
        openCard(card, library) {
            if (window.TigerestNativePages?.browse?.(card.item)) return Promise.resolve({opened: true});
            const server = this.api.serverId(), navigate = () => this.options.router.showItem({...card.item, ServerId: server}, server);
            return this.leave(motion => motion ? motion.openItem({card, library, source: null, navigate}) : navigate());
        }
        openLibrary(library, to = library?.kind === 'favorites' ? 'favorites' : undefined) {
            if (!library || library.kind === 'continue') throw fail('invalid', 'no such folder');
            if (window.TigerestNativePages?.browse?.(library, true)) return Promise.resolve({opened: true});
            const server = this.api.serverId(), {router, openFavorites} = this.options;
            const navigate = library.kind === 'favorites' ? () => openFavorites ? openFavorites() : router.showFavorites() : () => router.showItem({...library, ServerId: server}, server);
            return this.leave(motion => motion ? motion.openLibrary({library, navigate, to}) : navigate());
        }
        openSchedule() {
            const library = this.week || Gallery.scheduleLibrary(this.candidates), wall = window.TigerestAnimeWall;
            if (typeof wall?.showSchedule !== 'function') return this.openLibrary(library);
            if (!library) throw fail('invalid', 'no library of shows');
            const navigate = () => wall.showSchedule({...library, ServerId: this.api.serverId()});
            return this.leave(motion => motion ? motion.openLibrary({library, navigate, to: 'schedule'}) : navigate());
        }
        openBroadcast({key}) {
            const found = this.broadcasts().find(one => one.key === key);
            if (!found) throw fail('invalid', 'no such broadcast');
            const {card} = found.entry;
            if (!card) return this.openSchedule();
            const film = card.kind === 'movie';
            return this.openCard({item: {Id: card.id, Name: card.name, Type: film ? 'Movie' : 'Series', IsFolder: !film}}, this.today.library);
        }
        async play({id, row}, signal) {
            const {card, library} = this.find(id, row), item = card.resumeItem, {playback} = this.options, shell = window.TigerestNativePages?.methods?.play;
            if (!item || (!shell && typeof playback?.play !== 'function')) return this.openCard(card, library);
            const ticks = Number(item.UserData?.PlaybackPositionTicks) || 0;
            // When it does not start the work opens instead, unless the home was left by then.
            const instead = () => { if (this.valid()) this.openCard(card, library).catch(() => {}); };
            if (shell) return shell({id: item.Id, position: ticks > 0 ? ticks : 'resume'}, signal, instead);
            Promise.resolve(playback.play({ids: [item.Id], serverId: this.api.serverId(), fullscreen: true, ...(ticks > 0 ? {startPositionTicks: ticks} : {})}))
                .catch(error => { console.warn('Tigerest Theater: unable to resume from the home', String(error?.message || error)); instead(); });
            return {accepted: true};
        }
        async go({to}) {
            if (to === 'library') {
                const folder = this.rows.recent.library;
                return this.openLibrary(folder && folder.kind !== 'favorites' ? folder : this.firstFolder(), 'library');
            }
            if (to === 'schedule') return this.openSchedule();
            if (to === 'favorites') return this.openLibrary(Gallery.FAVORITES);
            if (to === 'search') {
                const pages = window.TigerestNativePages;
                if (pages?.browse) return {opened: pages.browse({Id: 'tigerest-search'})};
                await Shared.showSearch(this.options.router);
                return {opened: true};
            }
            if (to === 'settings' && window.tigerestOpenSettings) { await window.tigerestOpenSettings(); return {opened: true}; }
            throw fail('invalid', 'no such page');
        }
        toTop() { send('home.top', {}); }
    }

    // A native page made while nobody looks at the home is told what is known,
    // as long as it belongs to the account that is signed in.
    const mine = () => !!shared?.session && Shared.who(shared.options.apiProvider()) === shared.user;
    const live = work => (args, signal) => {
        if (!shared?.valid()) throw fail('unavailable', 'the home is not open');
        return work(shared, args || {}, signal);
    };
    const quick = work => live((model, args) => { work(model, args); return {}; });
    HomeModel.methods = {
        'home.start': async () => { if (!mine()) return {active: false}; shared.tellAll(); return {active: shared.active}; },
        'home.folder': quick((model, args) => model.folder(args)),
        'home.summary': quick((model, args) => model.useSummary(args)),
        'home.move': quick((model, args) => { if (!model.layoutRows) throw fail('unavailable'); model.move(args); }),
        'home.layout': quick((model, args) => { if (!model.layoutRows) throw fail('unavailable'); model.setLayout(args); }),
        'home.retry': quick(model => { model.retry(); }),
        'home.refresh': quick(model => model.refresh()),
        'home.open': live((model, {id, row}) => { const {card, library} = model.find(id, row); return model.openCard(card, library); }),
        'home.play': live((model, args, signal) => model.play(args, signal)),
        // The folder of a row may be one that is not shown among the folders.
        'home.library': live((model, {id}) => model.openLibrary(model.folderById(id) || Object.values(model.rows).map(row => row.library).find(library => library?.Id === id))),
        'home.broadcast': live((model, args) => model.openBroadcast(args)),
        'home.go': live((model, args) => model.go(args))
    };
    HomeModel.install = () => { const {methods} = window.TigerestNativePages || {}; if (methods) Object.assign(methods, HomeModel.methods); };
    HomeModel.attach = options => {
        if (!shared) {
            shared = new HomeModel();
            const pages = window.TigerestNativePages;
            window.jmpInfo?.settingsUpdate?.push?.(section => { if (section === 'home' || section === 'main') shared.settingsChanged(); });
            shared.key = pages?.session?.()?.key || '';
            for (const [topic, work] of [['session', data => shared.account(data)], ['userData', data => shared.marked(data.items)], ['library', () => shared.changed()]]) pages?.on?.(topic, work);
        }
        shared.options = options;
        return shared;
    };
    Object.defineProperty(HomeModel, 'current', {get: () => shared});
    window.TigerestHomeModel = HomeModel;
    HomeModel.install();
}());

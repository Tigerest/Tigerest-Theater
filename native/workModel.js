(function () {
    'use strict';
    // The work page and the episode page of the native client (Series, Season,
    // Episode, Movie): Emby's items in, finished texts out. Emby's own page
    // keeps running underneath; detailPage.js draws nothing on it meanwhile.
    //
    // Every message is sent with TigerestNativePages.send(topic, data) and
    // carries `view` (the viewId of the bridge's topic view, a number) and `id`
    // (the item it shows). One view can come to show another item: a message whose
    // view and id are not both the page's own belongs to a page that is gone.
    // `call` is always [method, arguments] for nativePages.call(); what it does
    // is decided here. Texts are plain. '' and false mean "nothing to show".
    //
    // work.open      the whole head of a page, with what is known when it is about
    //                to show (stage 'known', or 'full'). Again whenever the page
    //                comes back. All else follows as work.change, `stage` too.
    //   {view, id, type, stage, seriesId, favorite, played,
    //    back: {text: '番剧库', call},                 // the line above the title
    //    title, original, concealed,                   // concealed: spoiler protection is holding something back
    //    pictures: {hero, focus: [x, y], still: bool,  // still: the hero is the episode's own picture (16:9)
    //               ground, poster, logo, logoFor},    // ground: the hero, 320 px, to be blurred; logoFor: 'title' | 'back'
    //    facts: [{kind, text, note?, tip?, star?, box?, call?, parts?: [{text, call}], leftMs?}],
    //                  kinds: rating critic season episode year date seasons episodes runtime genres studio official 3d ends
    //                  ends: text is right now; it is `now + leftMs` later on
    //    tagline, overview, directors: [{text, call}],
    //    main: {act: 'resume'|'play'|'replay'|'none', text: '继续观看', chip: '第 4 集', tip, percent, left, enabled, pending, call},
    //    buttons: [{id, text, tip, place: 'row'|'menu', on?, command?, call}],
    //                  ids: restart watch favorite played trailer shuffle download more. `command`: Emby's own
    //                  menu (the answer of `menu`) has the same entry under this id, so show one of them
    //    tracks: null | {pending, fields: [{kind: 'version'|'video'|'audio'|'subtitle', label, text, tip, value, can, options: [{value, text, note}]}]},
    //    tabs: [{id: 'episodes'|'chapters'|'comments'|'cast'|'facts'|'related', text, count, sections: [name], empty, call?}]}
    //                  the first tab is the one to open. With `call` it is no tab but a button (the comments' drawer)
    // work.seasons   {view, id, selected, loading, seasons: [{id, text, special, seen, unwatched}]}
    //                `loading`: the season being read. It is chosen already; the rows are still those of `selected`
    // work.episodes  the whole season, in the order to show
    //   {view, id, season, state: 'ready'|'empty'|'failed', reason: 'open'|'season'|'order'|'data', order: 'asc'|'desc',
    //    layout: 'grid'|'list', current, error, empty, count: {seen, total, text: '3 / 28 集已看'}, rows: [Row]}
    //   Row {id, number: '04', title, name: '第 04 集 没有寄出的信', state: '已看到 10:42', kind: 'seen'|'begun'|'new'|'missing'|'unaired',
    //        detail: '已看 45% · 还剩 13 分钟', time: '24:00', position: '10:42', percent, picture, overview, badge,
    //        current, next, hidden, special, seen, say, open: call, play: call | null}
    // work.next      {view, id, episode: null | {id, place: '第 1 季 · 第 4 集', title, percent, left: '还剩 13 分钟', picture, open: call}}
    //                of a Series or a Season; the main button already says it
    // work.section   {view, id, section, title, state: 'loading'|'ready'|'empty'|'failed', rows: [...]}, asked for with work.load
    //   people       {key, id, name, note: '旅人', picture, open}
    //   similar lists extras parts upcoming
    //                {key, id, type, title, note, picture, shape: 'poster'|'wide', seen, unwatched, percent, open}
    //   chapters     {key, number, title, time: '10:42', picture, open}
    //   info         rows: [{title: '类型', links: [{text, call}]}], media: [{title, path, lines: [text],
    //                streams: [{kind: 'Video', title: '视频', text, rows: [[label, value]]}]}], split: null | {text, call}
    // work.change    what is different since; anything left out is as it was
    //   {view, id, reason: 'data'|'watched'|'track'|'settings', set: {<keys of work.open>}, rows: [Row], count,
    //    sections: {name: [row]}, show: 'comments'}
    //                rows replace the ones with the same id (or key) where they are. show: a message led to one
    //                of the comments and their drawer is not open yet: open it with ['ui', {open: 'comments', id}]
    //
    // Methods. `view` may be left out: the page in front. Unknown page: error 'gone'.
    //   work.get     {view}                           everything again (a page the native side had let go)
    //   work.season  {view, season?}                  read a season (again); → {season}
    //   work.order   {view, order: 'asc'|'desc'}      → work.episodes, reason 'order'
    //   work.layout  {view, layout: 'grid'|'list'}    kept on this device
    //   work.load    {view, section, again?}          → the work.section it also sends
    //   work.track   {view, kind, value}              kept with the page and given to play; → {tracks}
    //   work.play    {view, what: 'main'|'restart'|'shuffle'|'episode'|'item'|'chapter', id?, ticks?} → the answer of `play`
    //   work.split   {view}                           Emby's 拆分版本, with its confirmation in the web page

    const TYPES = new Set(['Series', 'Season', 'Episode', 'Movie']);
    const PAGES = 8, AGAIN = 160, SOON = 1500, WHOLE = 4000;
    const ITEM = {fields: 'ShareLevel,SyncStatus,ContainerSyncStatus', ExcludeFields: 'VideoChapters,VideoMediaSources,MediaStreams'};
    const CARD = 'PrimaryImageAspectRatio,ProductionYear,Status,EndDate';
    const EMPTY = {episodes: '暂无可显示的剧集', chapters: '暂无章节', comments: '暂无可用的评论区', cast: '暂无演职人员信息', facts: '暂无作品资料', related: '暂无相关推荐'};
    const TITLES = {people: '演职人员', info: '作品资料', similar: '其它类似', lists: '所属合集', extras: '附加篇', parts: '额外部分', upcoming: '电视直播预告', chapters: '章节'};
    const JOBS = {Actor: '演员', Director: '导演', Writer: '编剧', Producer: '制片', GuestStar: '客串', Composer: '作曲', Conductor: '指挥', Lyricist: '作词'};
    const LANGUAGES = {jpn: '日语', ja: '日语', eng: '英语', en: '英语', chi: '中文', zho: '中文', zh: '中文', yue: '粤语', kor: '韩语', ko: '韩语', fre: '法语', fra: '法语',
        ger: '德语', deu: '德语', spa: '西班牙语', ita: '意大利语', rus: '俄语', por: '葡萄牙语', tha: '泰语', vie: '越南语', ara: '阿拉伯语', ind: '印尼语'};
    const CODECS = {truehd: 'TrueHD', eac3: 'E-AC-3', ac3: 'AC-3', dca: 'DTS', opus: 'Opus', vorbis: 'Vorbis'};
    const REASONS = new Set(['watched', 'track', 'settings']);
    const LAYOUT = 'tigerest-work-layout';

    // ---- texts -----------------------------------------------------------------

    const rules = () => window.TigerestDetailPage.rules;
    const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
    const fault = code => Object.assign(new Error(code), {code});
    const folder = item => item.Type === 'Series' || item.Type === 'Season';
    const missing = row => !!(row.IsMissing || row.LocationType === 'Virtual' || row.IsVirtualUnaired);
    const position = item => Math.max(0, Number(item?.UserData?.PlaybackPositionTicks) || 0);
    const minutesOf = ticks => Math.floor(ticks / 600000000);
    const span = ticks => {
        const minutes = Math.max(1, minutesOf(ticks)), rest = minutes % 60;
        return minutes < 60 ? minutes + ' 分钟' : Math.floor(minutes / 60) + ' 小时' + (rest ? ' ' + rest + ' 分钟' : '');
    };
    const dateOf = value => { const date = new Date(Date.parse(value || '')); return Number.isNaN(date.getTime()) ? null : date; };
    const dayText = date => date ? `${date.getFullYear()} 年 ${date.getMonth() + 1} 月 ${date.getDate()} 日` : '';
    const timeText = date => String(date.getHours()).padStart(2, '0') + ':' + String(date.getMinutes()).padStart(2, '0');
    const ENTITIES = {amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: ' '};
    // Emby puts these texts into its page as HTML.
    const plain = html => String(html || '').replace(/<br\s*\/?>|<\/p>/gi, '\n').replace(/<[a-z/!][^>]*>/gi, '')
        .replace(/&(?:#(\d{1,7})|#x([0-9a-f]{1,6})|([a-z]{2,6}));/gi, (all, decimal, hex, name) => {
            const code = decimal ? Number(decimal) : hex ? parseInt(hex, 16) : 0;
            return name ? ENTITIES[name.toLowerCase()] ?? all : code > 0 && code < 0x110000 ? String.fromCodePoint(code) : all;
        }).replace(/[ \t\r]*\n[ \t\r]*/g, '\n').replace(/\n{3,}/g, '\n\n').trim();
    const cut = (text, length) => text.length > length ? text.slice(0, length).trimEnd() + '…' : text;
    const size = bytes => bytes >= 1073741824 ? (bytes / 1073741824).toFixed(2) + ' GB' : bytes >= 1048576 ? (bytes / 1048576).toFixed(1) + ' MB' : Math.round(bytes / 1024) + ' KB';
    const rate = bits => bits >= 1000000 ? (bits / 1000000).toFixed(1).replace('.0', '') + ' Mbps' : Math.round(bits / 1000) + ' kbps';
    // 第 4 集, or 第 4–5 集 for a file with two.
    const numbers = row => {
        const {number} = rules(), first = number(row.IndexNumber), last = number(row.IndexNumberEnd);
        return first === null ? '' : last !== null && last > first ? `第 ${first}–${last} 集` : `第 ${first} 集`;
    };
    // '' when the name only repeats the number.
    const episodeTitle = row => {
        const name = String(row.Name ? window.TigerestHomeGallery?.episodeTitle?.(row) ?? row.Name : '').trim();
        const again = /^(?:第\s*(\d+)\s*[集话話回]|ep(?:isode)?\.?\s*(\d+))$/i.exec(name);
        return again && Number(again[1] ?? again[2]) === row.IndexNumber ? '' : name;
    };
    const pick = (widths, wanted) => widths.find(width => width >= wanted) || widths[widths.length - 1];

    // The show's next episode among the ones of a season: the one stopped
    // midway, else the first after the last that was watched.
    function upcoming(rows) {
        const real = rows.filter(row => !missing(row)), fresh = row => !row.UserData?.Played;
        const begun = real.filter(row => fresh(row) && position(row) > 0)
            .sort((a, b) => String(b.UserData.LastPlayedDate || '').localeCompare(String(a.UserData.LastPlayedDate || '')))[0];
        const last = real.reduce((at, row, index) => fresh(row) ? at : index, -1);
        return begun || real.slice(last + 1).find(fresh) || real.find(fresh) || null;
    }

    // What the poster wall says of the work: Bangumi's score, by the wall's own
    // rules and from what the client already holds. Nothing is asked for here.
    function bangumi(series, seasons, season) {
        const index = window.TigerestAnimeIndex, store = index?.instance, works = store?.enabled?.() ? store.worksFor?.() : null;
        if (!works || !series?.ProviderIds) return null;
        // Before the seasons are read: the ones that are known by their numbers.
        if (!seasons.length) seasons = Object.keys(works.tv?.[Object.entries(series.ProviderIds).find(([name]) => /^tmdb$/i.test(name))?.[1]]?.seasons || {}).map(number => ({Id: 's' + number, IndexNumber: Number(number)}));
        const movie = series.Type === 'Movie', lists = movie ? {movies: [index.rows.movie(series)]}
            : {series: [index.rows.series(series)], seasons: seasons.map(row => index.rows.season({...row, SeriesId: series.Id}))};
        const library = index.assemble({id: '', name: '', type: movie ? 'movies' : 'tvshows'}, {...lists, complete: false});
        const card = index.build(library, works, index.clockAt(store.now(), store.local)).cards[0];
        if (!card?.matched) return null;
        const own = season && card.seasons.find(row => row.id === season), {score} = index.view({card, season: own || null}, {enriched: true});
        const from = own?.score ? own : card;
        return {studio: card.studios[0] || '', score: score && {text: score.text, tip: [from.rank ? 'Bangumi 排名 #' + from.rank : '', from.votes ? from.votes + ' 人评分' : ''].filter(Boolean).join(' · ')}};
    }

    // ---- tracks ----------------------------------------------------------------

    const streams = (source, type) => (source?.MediaStreams || []).filter(stream => stream.Type === type &&
        (type === 'Subtitle' || stream.Index !== -1 || stream.DisplayTitle != null || stream.Codec != null));
    const language = stream => {
        const words = [stream.Title, stream.DisplayTitle, stream.DisplayLanguage].filter(Boolean).join(' '), code = String(stream.Language || '').toLowerCase();
        const chinese = ['chi', 'zho', 'zh', 'zh-cn', 'zh-tw', 'zh-hans', 'zh-hant'].includes(code) || /中文|汉语|漢語|Chinese/i.test(words);
        if (chinese && stream.Type === 'Subtitle') {
            const simple = /简|簡(?!體|体)|simplified|\bch?s\b|\bsc\b|hans/i.test(words + ' ' + code) || code === 'zh-cn', full = /繁|traditional|\bch?t\b|\btc\b|hant/i.test(words + ' ' + code) || code === 'zh-tw';
            return simple && !full ? '简体中文' : full && !simple ? '繁体中文' : '中文';
        }
        return LANGUAGES[code] || (chinese ? '中文' : stream.DisplayLanguage || '');
    };
    const quality = (stream, source) => {
        const lines = Number(stream.Height) || 0, wide = Number(stream.Width) || 0;
        const named = /^(\d{3,4}[pi]|[48]K)\b/i.exec(stream.DisplayTitle || '')?.[1];
        const lined = lines ? (wide > 2600 || lines > 1600 ? '4K' : (wide > 1300 || lines > 800 ? '1080' : wide > 1100 || lines > 620 ? '720' : lines) + (stream.IsInterlaced ? 'i' : 'p')) : '';
        const range = stream.VideoRange && stream.VideoRange !== 'SDR' ? stream.VideoRange : '';
        const from = source?.VideoType === 'BluRay' || /\b(?:blu-?ray|bd-?(?:rip|remux)|bdmv)\b/i.test(source?.Name + ' ' + source?.Path) ? 'Blu-ray'
            : /\bweb-?(?:dl|rip)\b/i.test(source?.Name + ' ' + source?.Path) ? 'WEB' : String(stream.Codec || '').toUpperCase();
        return [named || lined, range, from].filter(Boolean).join(' · ') || stream.DisplayTitle || '';
    };
    const sound = stream => {
        const channels = {1: '1.0', 2: '2.0', 6: '5.1', 8: '7.1'}[stream.Channels] || '';
        return [language(stream), [CODECS[String(stream.Codec || '').toLowerCase()] || String(stream.Codec || '').toUpperCase(), channels].filter(Boolean).join(' ')].filter(Boolean).join(' · ') || stream.DisplayTitle || '';
    };

    // ---- the model -------------------------------------------------------------

    // Everything outside comes in through `host`:
    //   send(topic, data)   session() → {api, server, user, address, key} | null   play(options, signal)
    //   sources(item) → Promise<[MediaSource]>   settings() → Promise<Emby's user settings> | null
    //   from(item) → {id?, text} | null: the page underneath   known(id) → item | null   read(items)
    //   screen() → {width, ratio}   watch() → bool   module(path) → Promise   now()
    //   native() → whose pages the native side holds: with another key it has dropped them all
    class WorkModel {
        constructor(host) {
            Object.assign(this, {host, pages: new Map(), active: null, key: null, options: undefined, layout: 'grid'});
            try { if (window.localStorage?.getItem(LAYOUT) === 'list') this.layout = 'list'; } catch (_) { /* no storage: the grid */ }
        }

        // ---- pages ----

        // The signed-in user. Another one, or nobody: nothing of the last one stays.
        session() {
            const now = this.host.session();
            if ((now?.key || null) !== this.key) { this.reset(); this.key = now?.key || null; }
            // The same server at another address: the pages stay.
            else if (now && now.address !== this.address) for (const page of this.pages.values()) page.api = now.api;
            this.address = now?.address;
            return now;
        }
        reset() {
            for (const page of this.pages.values()) this.close(page);
            this.pages.clear();
            this.active = null;
        }
        close(page) { page.closed = true; page.abort.abort(); clearTimeout(page.timer); }
        forget(view) {
            const page = this.pages.get(view);
            if (!page) return;
            this.close(page);
            this.pages.delete(view);
            if (this.active === page) this.active = null;
        }
        live(page) { return !page.closed && page.key === this.session()?.key; }
        page(view) {
            this.session();
            const page = view ? this.pages.get(view) : this.active;
            if (!page) throw fault('gone');
            return page;
        }
        // An item the pages here have seen: what the router is given to open it.
        find(id) {
            if (!id) return null;
            id = String(id);
            for (const page of [...this.pages.values()].reverse()) for (const item of this.items(page)) if (String(item.Id) === id) return item;
            return this.host.known?.(id) || null;
        }
        *items(page) {
            yield page.item;
            yield* page.episodes || [];
            yield* page.seasons;
            if (page.next) yield page.next;
            for (const section of Object.values(page.sections)) if (section.items) yield* section.items;
        }
        includesSeries(id) { return !!this.active && this.live(this.active) && this.active.series.has(String(id)); }

        make(view, item, stage) {
            const now = this.session();
            this.forget(view);
            const {token} = rules(), series = item.Type === 'Series' ? item.Id : item.Type === 'Movie' ? '' : token(item.SeriesId);
            const page = {view, id: String(item.Id), item, stage, key: now.key, api: now.api, user: now.user, server: now.server, abort: new AbortController(), closed: false,
                parent: series, series: new Set([series].filter(Boolean)), seasons: [], selected: null, loading: '', episodes: null, failed: false, empty: false, error: '', order: 'asc', ticket: 0,
                next: undefined, own: null, sources: undefined, choice: {}, sections: {}, comments: null, show: '', started: false, left: false, stale: false, wanted: {}, timer: 0,
                from: this.host.from?.(item) || null, sent: {}};
            this.borrow(page);
            this.pages.set(view, page);
            for (const old of [...this.pages.values()]) if (this.pages.size > PAGES && old !== page && old !== this.active) this.forget(old.view);
            return page;
        }
        // An episode opened from its series has the same seasons and mostly the same rows: they are there at once.
        borrow(page) {
            if (!page.parent || page.item.Type === 'Series') return;
            const season = page.item.Type === 'Season' ? page.id : String(page.item.SeasonId || '');
            for (const other of [...this.pages.values()].reverse()) {
                if (other.key !== page.key || other.parent !== page.parent || !other.seasons.length) continue;
                page.seasons = other.seasons;
                page.series = other.series;
                if (other.selected?.Id !== season || !other.episodes) continue;
                Object.assign(page, {selected: other.selected, episodes: other.episodes, order: other.order});
                break;
            }
        }

        // The native page may have shown another visit meanwhile, of the same work or of another episode of the show: then all is told anew.
        shares(page) {
            const episode = page.item.Type === 'Episode';
            return [...this.pages.values()].some(other => other !== page && (other.id === page.id || episode && other.item.Type === 'Episode' && other.parent === page.parent));
        }
        // The page is about to show. `item` is what a list said of it, or null.
        before(view, id, item) {
            if (!this.session()) return;
            const page = this.pages.get(view);
            if (page?.id === String(id)) { this.active = page; page.sent = this.shares(page) ? {} : {...page.sent, open: null}; return this.sync(page, 'open'); }
            this.forget(view);
            item = item || this.find(id);
            if (!item || String(item.Id) !== String(id) || !TYPES.has(item.Type)) return;
            this.active = this.make(view, item, 'known');
            this.sync(this.active, 'open');
            this.start(this.active);
        }
        // Emby has read the item (itemshow, or a moment earlier when it asks for the media sources).
        item(view, item) {
            const now = this.session();
            if (!now || (item?.ServerId && now.server && String(item.ServerId) !== String(now.server))) return;
            if (!rules().token(item?.Id) || !TYPES.has(item.Type)) return this.forget(view);
            let page = this.pages.get(view);
            if (page && (page.id !== String(item.Id) || page.item.Type !== item.Type)) page = null;
            if (!page) page = this.make(view, item, 'full');
            Object.assign(page, {item, stage: 'full', api: now.api});
            page.coming?.done();
            this.active = page;
            this.sync(page, 'open');
            this.start(page);
            // Emby asks for the files itself in this very moment, see start() below.
            void Promise.resolve().then(() => { if (this.live(page)) this.media(page); });
        }
        shown(view, id) {
            const page = this.session() && this.pages.get(view);
            if (!page || (id && page.id !== String(id))) return;
            this.active = page;
            // The bridge reads the item again by itself on the way back.
            if (page.left || page.stale) this.again(page, {seasons: page.stale, episodes: true});
            page.left = page.stale = false;
            this.sync(page, 'data');
        }
        hidden(view) {
            const page = this.pages.get(view);
            if (!page) return;
            page.left = true;
            if (this.active === page) this.active = null;
        }

        // ---- reading ----

        start(page) {
            if (page.started) return;
            page.started = true;
            const {signal} = page.abort, {api, user, item} = page, settings = this.settings();
            const quiet = fn => Promise.resolve().then(fn).catch(() => null);
            if (item.Type !== 'Movie' && page.parent && typeof api.getEpisodes === 'function') void (async () => {
                const next = item.Type === 'Series' ? quiet(() => this.nextUp(page)) : null;
                const [seasons, resume] = await Promise.all([quiet(() => api.getSeasons(page.parent, {UserId: user, EnableImages: false}, signal)), next, settings]);
                if (!this.live(page)) return;
                if (item.Type === 'Series') page.next = resume;
                this.take(page, seasons);
                const season = page.item.Type === 'Series' && page.selected || rules().firstSeason(page.seasons, page.item, page.next);
                if (!season) { page.failed = true; page.empty = !!seasons; return this.sync(page, 'open'); }
                await this.season(page, season, 'open');
            })();
            else if (page.item.Type !== 'Movie') page.failed = page.empty = true;
            void settings.then(() => {
                if (!this.live(page)) return;
                this.sync(page, 'settings');
                // Tabs that exist only when they hold something.
                if (page.item.Type === 'Movie' || page.item.Type === 'Episode') for (const name of page.item.Type === 'Episode' ? ['extras', 'lists'] : ['extras']) void this.load(page, name).catch(() => {});
            });
        }
        take(page, answer) {
            const {seasonsOf, token} = rules();
            const seasons = seasonsOf(answer, page.item, page.parent, page.server);
            // A read that failed leaves the ones that are known.
            if (seasons.length && (answer || !page.seasons.length)) page.seasons = seasons;
            this.host.read?.(seasons);
            page.series = new Set([page.parent, ...page.seasons.map(row => token(row.SeriesId)).filter(Boolean)]);
        }
        async nextUp(page) {
            const answer = await page.api.getResumableItemsFromSeries({SeriesId: page.id, UserId: page.user, Limit: 1, ImageTypeLimit: 1, EnableTotalRecordCount: false}, page.abort.signal);
            this.host.read?.(answer?.Items || []);
            return answer?.Items?.[0] || null;
        }
        async season(page, season, reason) {
            const ticket = ++page.ticket, active = () => this.live(page) && page.ticket === ticket;
            page.loading = reason === 'data' ? '' : String(season.Id);
            page.error = '';
            if (reason !== 'data') this.sync(page, reason);
            try {
                const rows = await rules().readSeason({api: page.api, series: page.parent, season, seasons: page.seasons, user: page.user, server: page.server, signal: page.abort.signal, active, lenient: true,
                    fields: rules().EPISODE_FIELDS + ',PremiereDate'});
                if (!rows) return false;
                Object.assign(page, {selected: season, episodes: rows, failed: false});
                this.host.read?.(rows);
                if (page.item.Type === 'Season' && season.Id === page.id) page.own = rows;
            } catch (error) {
                if (!active()) return false;
                if (error.empty && reason !== 'data') Object.assign(page, {selected: season, episodes: [], failed: false});
                else if (page.episodes) page.error = '暂时无法加载，已保留' + rules().seasonLabel(page.selected) + '。'; else page.failed = true;
            }
            page.loading = '';
            this.sync(page, reason);
            return !page.failed && !page.error;
        }
        // Once more, a moment later: the server is still writing down what was watched when it says so.
        again(page, what, wait = AGAIN) {
            for (const [name, yes] of Object.entries(what)) if (yes) page.wanted[name] = true;
            clearTimeout(page.timer);
            page.timer = setTimeout(() => void this.read(page), wait);
        }
        async read(page) {
            const {item, seasons, episodes} = page.wanted;
            page.wanted = {};
            if (!this.live(page)) return;
            if (this.active !== page) { page.stale = true; return; }
            const {api, user, abort: {signal}} = page, quiet = fn => Promise.resolve().then(fn).catch(() => null);
            const [fresh, list, next] = await Promise.all([item && quiet(() => api.getItem(user, page.id, {...ITEM}, signal)),
                seasons && page.parent && quiet(() => api.getSeasons(page.parent, {UserId: user, EnableImages: false}, signal)),
                page.item.Type === 'Series' && episodes ? quiet(() => this.nextUp(page)) : undefined]);
            if (!this.live(page)) return;
            if (fresh && String(fresh.Id) === page.id && fresh.Type === page.item.Type) { Object.assign(page, {item: fresh, stage: 'full'}); page.coming?.done(); }
            if (list) this.take(page, list);
            if (next !== undefined) page.next = next;
            const selected = page.selected && (page.seasons.find(row => row.Id === page.selected.Id) || rules().firstSeason(page.seasons, page.item, page.next));
            if (episodes && page.loading === '' && selected) await this.season(page, selected, selected.Id === page.selected.Id ? 'data' : 'season');
            else this.sync(page, 'data');
        }
        // The people, the files and the chapters are only in the item Emby's page reads (stage 'full'). Until it has come
        // they are not known, which is not the same as none; when it stays away (the server, or that page) it is read here.
        whole(page, now) {
            if (page.stage === 'full' || page.item.People) return null;
            if (now) page.coming?.look();
            return (page.coming ||= (() => {
                const coming = {}, {api, user, id, abort: {signal}} = page;
                coming.promise = new Promise((resolve, reject) => {
                    const end = settle => value => { clearTimeout(timer); if (page.coming === coming) page.coming = null; settle(value); };
                    const timer = setTimeout(() => coming.look(), now ? 0 : WHOLE);
                    coming.done = end(resolve);
                    signal.addEventListener('abort', end(reject), {once: true});
                    coming.look = () => {
                        clearTimeout(timer);
                        coming.asked ||= Promise.resolve().then(() => api.getItem(user, id, {...ITEM}, signal)).then(item => {
                            if (page.stage === 'full' || !this.live(page)) return coming.done();
                            if (String(item?.Id) !== id || item.Type !== page.item.Type) throw fault('failed');
                            Object.assign(page, {item, stage: 'full'});
                            coming.done();
                            this.sync(page, 'data');
                            this.media(page);
                        }).catch(end(reject));
                    };
                });
                return coming;
            })()).promise;
        }
        settings() {
            if (this.options === undefined) {
                // Until they are read an unwatched episode shows nothing.
                const reading = this.host.settings?.() || null;
                this.options = reading ? null : {};
                this.reading = Promise.resolve(reading).then(settings => { this.options = settings || {}; }, () => { this.options = {hideEpisodeSpoilerInfo: () => true}; });
            }
            return this.reading;
        }
        option(name, fallback, ...rest) {
            try { const value = this.options?.[name]?.(...rest); return value === undefined ? fallback : value; } catch (_) { return fallback; }
        }
        spoilers() { return this.options ? !!this.option('hideEpisodeSpoilerInfo', typeof this.options.hideEpisodeSpoilerInfo === 'function') : true; }
        concealed(item) { return item.Type === 'Episode' && this.spoilers() && !item.UserData?.Played; }

        // ---- versions and tracks ----

        media(page, reading) {
            if (folder(page.item) || page.item.LocationType === 'Virtual' || (!reading && (page.sources || page.reading))) return;
            reading = page.reading = Promise.resolve(reading || this.host.sources?.(page.item) || []);
            reading.then(sources => sources || [], () => []).then(sources => {
                if (!this.live(page) || page.reading !== reading) return;
                page.sources = sources.filter(source => source?.Id);
                if (!page.sources.some(source => source.Id === page.choice.version)) page.choice = {};
                this.sync(page, 'data');
                if (Number(this.source(page)?.PartCount || page.item.PartCount) > 1) void this.load(page, 'parts').catch(() => {});
            });
        }
        source(page) { return page.sources?.find(source => source.Id === page.choice.version) || page.sources?.[0] || null; }
        chosen(page) {
            const source = this.source(page), audio = streams(source, 'Audio'), subtitle = streams(source, 'Subtitle');
            return {mediaSourceId: source?.Id, audio: page.choice.audio ?? source?.DefaultAudioStreamIndex ?? audio[0]?.Index,
                subtitle: subtitle.length ? page.choice.subtitle ?? source.DefaultSubtitleStreamIndex ?? -1 : undefined};
        }
        tracks(page) {
            if (folder(page.item) || page.item.LocationType === 'Virtual') return null;
            if (!page.sources) return {pending: true, fields: []};
            const source = this.source(page), now = this.chosen(page), fields = [];
            if (!source) return null;
            const video = streams(source, 'Video')[0], audio = streams(source, 'Audio'), subtitle = streams(source, 'Subtitle');
            const note = stream => {
                const name = stream.DisplayTitle || '', title = stream.Title && !name.includes(stream.Title) ? stream.Title : '';
                return stream.IsHearingImpaired && !/SDH/i.test(name + title) ? [title, 'SDH'].filter(Boolean).join(' · ') : title;
            };
            if (page.sources.length > 1) fields.push({kind: 'version', label: '版本', text: source.Name || (video ? quality(video, source) : ''), tip: source.Name || '', value: source.Id, can: true,
                options: page.sources.map(one => ({value: one.Id, text: one.Name || '', note: streams(one, 'Video')[0] ? quality(streams(one, 'Video')[0], one) : ''}))});
            else if (video) fields.push({kind: 'video', label: '视频', text: quality(video, source), tip: video.DisplayTitle || '', value: video.Index, can: false, options: []});
            const field = (kind, label, list, value, text) => {
                const current = list.find(stream => stream.Index === value);
                fields.push({kind, label, text: current ? text(current) : kind === 'subtitle' ? '字幕关' : '关', tip: current?.DisplayTitle || '', value, can: kind === 'subtitle' || list.length > 1,
                    options: [...(kind === 'subtitle' ? [{value: -1, text: '关', note: ''}] : []), ...list.map(stream => ({value: stream.Index, text: stream.DisplayTitle || text(stream), note: note(stream)}))]});
            };
            if (audio.length) field('audio', '音频', audio, now.audio, sound);
            if (subtitle.length) field('subtitle', '字幕', subtitle, now.subtitle, stream => language(stream) || stream.DisplayTitle || '字幕');
            return {pending: false, fields};
        }
        track(page, kind, value) {
            const source = this.source(page), has = type => streams(source, type).some(stream => stream.Index === value);
            if (kind === 'version' && page.sources?.some(one => one.Id === value)) {
                if (value !== source.Id) {
                    page.choice = {version: value};
                    if (page.sections.parts || Number(this.source(page).PartCount) > 1) void this.load(page, 'parts', true).catch(() => {});
                }
            } else if (kind === 'audio' && has('Audio')) page.choice.audio = value;
            else if (kind === 'subtitle' && (value === -1 || has('Subtitle'))) page.choice.subtitle = value;
            else throw fault('invalid');
            this.sync(page, 'track');
            return {tracks: this.tracks(page)};
        }

        // ---- playing: always one id, always through the bridge ----

        order(page, {what = 'main', id, ticks}) {
            const {item} = page, whole = folder(item), tracks = whole ? {} : this.chosen(page);
            const self = start => ({id: page.id, position: start, ...tracks});
            if ((what === 'episode' || what === 'item') && String(id) === page.id) what = 'main';
            switch (what) {
            case 'main': {
                const main = this.main(page);
                if (!main.enabled) throw fault('invalid');
                if (!whole) return self(main.act === 'resume' ? 'resume' : 'start');
                const next = main.act !== 'replay' && this.next(page);
                return next ? {id: String(next.Id), position: 'resume'} : {id: page.id, position: main.act === 'replay' || item.Type === 'Season' ? 'start' : 'resume'};
            }
            case 'restart': return self('start');
            case 'shuffle': if (!whole) throw fault('invalid'); return {id: page.id, shuffle: true};
            case 'chapter': if (whole || !(ticks >= 0)) throw fault('invalid'); return self(ticks > 0 ? ticks : 'start');
            case 'episode': case 'item': {
                const row = this.find(id);
                if (!row || missing(row)) throw fault('invalid');
                return {id: String(row.Id), position: 'resume'};
            }
            default: throw fault('invalid');
            }
        }

        // ---- the head of a page ----

        next(page) { return page.item.Type === 'Series' ? page.next : page.item.Type === 'Season' && page.own ? upcoming(page.own) : page.item.Type === 'Season' && page.failed ? null : undefined; }
        main(page) {
            const {item} = page, {clock} = rules(), data = item.UserData || {}, call = ['work.play', {view: page.view, what: 'main'}];
            const make = (act, text, more = {}) => ({act, text, chip: '', tip: text, percent: 0, left: '', enabled: act !== 'none', pending: false, call, ...more});
            const part = row => {
                const at = position(row), ticks = Number(row.RunTimeTicks) || 0;
                return at > 0 && ticks > at ? {percent: Math.round(at * 1000 / ticks) / 10, left: '还剩 ' + span(ticks - at)} : {};
            };
            if (!folder(item)) {
                if (missing(item)) return make('none', this.state(item).state);
                const at = position(item);
                if (at > 0) return make('resume', '继续观看', {chip: clock(at), tip: `从 ${clock(at)} 继续播放`, ...part(item)});
                return data.Played ? make('replay', '重播', {tip: '从头再看一遍'}) : make('play', '播放');
            }
            const next = this.next(page), rows = page.own || page.episodes || [];
            if (next === undefined) return make('play', '播放', {pending: true});
            const at = position(next), done = data.Played || (page.own && rows.length && rows.every(row => row.UserData?.Played || missing(row)) && rows.some(row => row.UserData?.Played));
            if ((!next || done) && !(at > 0)) {
                if (done) return make('replay', '重播', {tip: '从第一集再看一遍'});
                return item.Type === 'Season' && page.own ? make('none', '暂无可播放的内容') : make('play', '播放');
            }
            const season = next.ParentIndexNumber, episode = numbers(next), many = item.Type === 'Series';
            const chip = many && season === 0 ? ['特别篇', episode].filter(Boolean).join(' ') : many && season > 1 && episode ? `第 ${season} 季 ${episode}` : episode;
            const begun = at > 0 || data.PlayedPercentage > 0 || !!data.LastPlayedDate || rows.some(row => row.UserData?.Played) || (many && (season > 1 || next.IndexNumber > 1));
            const place = window.TigerestDetailPage.episodeIndex(next) || '下一集';
            return make(begun ? 'resume' : 'play', begun ? '继续观看' : '播放', {chip, tip: at > 0 ? `从 ${clock(at)} 继续播放${place}` : `播放${place}`, ...part(next)});
        }
        buttons(page) {
            const {item, view, stage} = page, data = item.UserData, id = page.id, out = [], whole = folder(item), gone = missing(item);
            const add = (id, text, tip, place, call, more) => out.push({id, text, tip, place, call, ...more});
            const watch = !gone && this.host.watch?.();
            if (!whole && !gone && position(item) > 0) add('restart', '从头播放', '从头播放', 'row', ['work.play', {view, what: 'restart'}], {command: 'playfrombeginning'});
            if (whole) add('restart', '从头播放', item.Type === 'Series' ? '从第一集开始播放' : '从这一季的第一集开始播放', 'menu', ['work.play', {view, what: 'restart'}], {command: 'playfrombeginning'});
            if (watch) add('watch', '一起看', '一起看', 'row', ['ui', {open: 'watchItem', id}]);
            if (data && item.Type !== 'Season') add('favorite', '收藏', data.IsFavorite ? '取消收藏' : '收藏', 'row', ['setFavorite', {id, favorite: !data.IsFavorite}], {on: !!data.IsFavorite, command: data.IsFavorite ? 'unfavorite' : 'favorite'});
            if (data) add('played', data.Played ? '已看' : '未看', data.Played ? '标记为未看' : '标记为已看', 'row', ['setPlayed', {id, played: !data.Played}], {on: !!data.Played, command: data.Played ? 'markunplayed' : 'markplayed'});
            if (stage === 'full') {
                if (item.LocalTrailerCount || item.RemoteTrailers?.length) add('trailer', '预告片', '播放预告片', watch ? 'menu' : 'row', ['trailer', {id}]);
                if (whole) add('shuffle', '随机播放', '随机播放', 'menu', ['work.play', {view, what: 'shuffle'}], {command: 'shuffle'});
                const source = this.source(page)?.Id;
                if (item.CanDownload && !window.tigerestAndroidApi) add('download', '下载', window.tigerestIPadApi ? '下载到这台设备' : '下载到这台电脑', 'menu', ['download', {id, ...(source ? {mediaSourceId: source} : {})}], {command: 'download'});
            }
            add('more', '更多', '更多', 'row', ['menu', {id, context: 'detail'}]);
            return out;
        }
        link(item, to) { return {text: item.Name, call: ['open', {to, id: String(item.Id), name: item.Name}]}; }
        facts(page) {
            const {item} = page, {number} = rules(), out = [], add = (kind, text, more) => { if (text) out.push({kind, text: String(text), ...more}); };
            const season = item.Type === 'Season', episode = item.Type === 'Episode', series = item.Type === 'Series', movie = item.Type === 'Movie';
            const about = episode ? null : this.about(page), ticks = Number(this.source(page)?.RunTimeTicks || item.RunTimeTicks) || 0;
            const rating = () => {
                if (about?.score) add('rating', about.score.text, {note: 'Bangumi', tip: about.score.tip, star: true});
                else if (item.CommunityRating > 0) add('rating', (Math.round(item.CommunityRating * 10) / 10).toFixed(1), {note: item.ProviderIds?.Tmdb ? 'TMDB' : '', star: true});
                if (item.CriticRating > 0) add('critic', item.CriticRating + '%', {tip: '影评人评分'});
            };
            if (episode) {
                const at = number(item.ParentIndexNumber);
                add('season', at === 0 ? '特别篇' : at === null ? '' : `第 ${at} 季`, item.SeasonId ? {call: ['open', {to: 'item', id: String(item.SeasonId)}]} : {});
                // Without a title of its own the number is the title.
                if (!this.concealed(item) && episodeTitle(item)) add('episode', numbers(item));
            }
            if (!episode) rating();
            const began = item.ProductionYear, ended = dateOf(item.EndDate)?.getFullYear();
            if (!episode) add('year', !began ? movie ? dateOf(item.PremiereDate)?.getFullYear() : '' : !series ? began : item.Status === 'Continuing' ? began + ' – 现在' : ended && ended !== began ? began + ' – ' + ended : began);
            if (series) add('seasons', item.ChildCount > 0 ? item.ChildCount + ' 季' : '');
            if (season) add('episodes', page.own ? '共 ' + page.own.length + ' 集' : '');
            if (!series && !season) add('runtime', ticks > 0 ? span(ticks) : '');
            if (episode) { add('date', dayText(dateOf(item.PremiereDate))); rating(); }
            // The design has two; a user who asked Emby for more gets those.
            const genres = (item.GenreItems || []).slice(0, Math.max(2, Number(this.option('genreLimitOnDetails', 2)) || 2)).map(genre => this.link(genre, 'genre'));
            if (genres.length) add('genres', genres.map(genre => genre.text).join('·'), {parts: genres});
            const studios = item.Studios || [], studio = about?.studio ? studios.find(one => one.Name === about.studio) || {Name: about.studio} : studios[0];
            if ((series || movie) && studio?.Name) add('studio', studio.Name, studio.Id ? {call: this.link(studio, 'studio').call} : {});
            add('official', item.OfficialRating, {box: true});
            if (item.Video3DFormat) add('3d', '3D', {box: true});
            if (!folder(item) && ticks > 0 && !missing(item) && this.option('showEndsAtOnDetails', true)) {
                const left = Math.max(0, Math.round((ticks - position(item)) / 10000));
                add('ends', '结束于 ' + timeText(new Date(this.host.now() + left)), {leftMs: left});
            }
            return out;
        }
        about(page) {
            const {item} = page, series = item.Type === 'Season' ? this.find(item.SeriesId) : item;
            try { return bangumi(series, page.seasons, item.Type === 'Season' ? page.id : ''); } catch (_) { return null; }
        }
        // width: in pixels of the screen. '' for a picture there is not.
        picture(page, art, width, quality = 90) {
            const {token} = rules();
            if (!art || !token(String(art.id ?? '')) || !token(art.tag) || typeof page.api.getImageUrl !== 'function') return '';
            try {
                const url = new URL(page.api.getImageUrl(art.id, {type: art.type, tag: art.tag, ...(art.index == null ? {} : {index: art.index}), maxWidth: width, quality,
                    format: /^Logo/.test(art.type) ? 'png' : 'jpg', adjustForPixelRatio: false}),
                    page.api.serverAddress?.() || undefined);
                return ['http:', 'https:'].includes(url.protocol) ? url.href : '';
            } catch (_) { return ''; }
        }
        wide(page, item) { const {width, ratio} = this.host.screen(); return this.picture(page, window.TigerestDetailPage.artOf(item), pick([640, 960, 1280], width * ratio * .2)); }
        tall(page, item) {
            const {width, ratio} = this.host.screen(), size = pick([320, 480, 640], width * ratio * .13);
            return this.picture(page, item.ImageTags?.Primary ? {id: item.Id, type: 'Primary', tag: item.ImageTags.Primary} : null, size)
                || this.picture(page, item.SeriesPrimaryImageTag ? {id: item.SeriesId, type: 'Primary', tag: item.SeriesPrimaryImageTag} : null, size);
        }
        pictures(page) {
            const {item} = page, {width, ratio} = this.host.screen(), art = this.concealed(item) ? null : window.TigerestDetailPage.artOf(item);
            const still = !!art && item.Type === 'Episode' && art.type === 'Primary';
            const out = {hero: this.picture(page, art, Math.min(3200, Math.max(960, Math.ceil(width * ratio * .75 / 160) * 160))), focus: item.Type === 'Episode' ? [.5, .36] : [.5, .42], still,
                ground: this.picture(page, art, 320, 70), poster: item.Type === 'Episode' ? this.tall(page, {...item, ImageTags: null}) : this.tall(page, item), logo: '', logoFor: ''};
            if (this.option('getEnableLogoAsTitle', false, this.host.locale?.() || '')) {
                const tags = item.ImageTags || {}, type = ['LogoLightColor', 'LogoLight', 'Logo'].find(name => tags[name]);
                out.logo = this.picture(page, type ? {id: item.Id, type, tag: tags[type]} : item.ParentLogoImageTag ? {id: item.ParentLogoItemId, type: 'Logo', tag: item.ParentLogoImageTag} : null, pick([480, 960], 480 * ratio));
                if (out.logo) out.logoFor = item.Type === 'Season' || item.Type === 'Episode' ? 'back' : 'title';
            }
            return out;
        }
        back({item, from, series: shows}) {
            const series = item.Type === 'Season' || item.Type === 'Episode' ? String(item.SeriesId || '') : '';
            // Reached some other way than through its series: the line still leads there, as the name above the title always did.
            if (series && item.SeriesName && from?.id !== series && !shows.has(from?.id)) return {text: item.SeriesName, call: ['open', {to: 'item', id: series}]};
            return {text: series && item.SeriesName || from?.text || '返回', call: ['back', {}]};
        }
        tabs(page) {
            const {item, sections} = page, type = item.Type, out = [], filled = name => sections[name]?.state === 'ready' && sections[name].items?.length > 0;
            const add = (id, text, list, more) => out.push({id, text, count: '', sections: list, empty: EMPTY[id], ...more});
            const comments = () => add('comments', '评论', [], {count: page.comments == null ? '' : String(page.comments), call: ['ui', {open: 'comments', id: page.id}]});
            const people = item.People?.length > 0, about = [item.GenreItems, item.TagItems, item.Studios].some(list => list?.length), chapters = this.chapters(page).length > 1;
            const more = [chapters && 'chapters', filled('parts') && 'parts', filled('extras') && 'extras'].filter(Boolean);
            if (type !== 'Movie') add('episodes', type === 'Episode' ? '同季剧集' : '剧集', type === 'Series' ? ['upcoming'] : []);
            if (type === 'Movie') add('cast', '演职人员', ['people']);
            if (more.length) add('chapters', chapters ? '章节' : '附加内容', more);
            comments();
            if (type === 'Episode') add('facts', '媒体信息', ['info']);
            if (type === 'Series' || type === 'Episode' || (type === 'Season' && people)) add('cast', '演职人员', ['people']);
            if (type === 'Series' || type === 'Movie' || (type === 'Season' && about)) add('facts', '作品资料', ['info']);
            if (type === 'Series' || type === 'Movie') add('related', '相关推荐', ['similar', 'lists']);
            else if (filled('lists')) add('related', '所属合集', ['lists']);
            return out;
        }
        head(page) {
            const {item, stage, view, id} = page, hidden = this.concealed(item), data = item.UserData || {};
            const title = item.Type === 'Episode' ? !hidden && episodeTitle(item) || numbers(item) || window.TigerestDetailPage.episodeIndex(item) || '单集'
                : String(item.Name || '').trim() || (item.Type === 'Season' ? rules().seasonLabel(item) : '');
            const original = String(item.OriginalTitle || '').trim();
            return {view, id, type: item.Type, stage, seriesId: page.parent, favorite: !!data.IsFavorite, played: !!data.Played, back: this.back(page), title,
                original: folder(item) || item.Type === 'Movie' ? original !== title ? original : '' : '', concealed: hidden, pictures: this.pictures(page), facts: this.facts(page),
                tagline: hidden ? '' : plain(item.Taglines?.[0]), overview: hidden ? '' : plain(item.Overview),
                directors: (item.People || []).filter(person => person.Type === 'Director' && person.Id).map(person => this.link(person, 'person')),
                main: this.main(page), buttons: this.buttons(page), tracks: this.tracks(page), tabs: this.tabs(page)};
        }

        // ---- episodes ----

        state(row) {
            const {clock} = rules(), data = row.UserData || {}, ticks = Number(row.RunTimeTicks) || 0, at = position(row), aired = dateOf(row.PremiereDate);
            if (missing(row)) {
                if (!row.IsVirtualUnaired && !(aired > this.host.now())) return {kind: 'missing', state: '尚未入库', percent: 0, detail: ''};
                return {kind: 'unaired', state: aired ? `${aired.getMonth() + 1} 月 ${aired.getDate()} 日播出` : '还没播出', percent: 0, detail: ''};
            }
            if (data.Played) return {kind: 'seen', state: '已看完', percent: 0, detail: ''};
            const percent = ticks > 0 && at > 0 ? at * 100 / ticks : Number(data.PlayedPercentage) || 0;
            if (!(percent > 0) && !(at > 0)) return {kind: 'new', state: '未观看', percent: 0, detail: ''};
            const whole = '已看 ' + Math.max(1, Math.min(Math.round(percent), 99)) + '%';
            return {kind: 'begun', state: at > 0 ? '已看到 ' + clock(at) : whole, percent: Math.min(100, Math.round(percent * 10) / 10),
                detail: whole + (at > 0 && at < ticks ? ' · 还剩 ' + Math.max(1, minutesOf(ticks - at)) + ' 分钟' : '')};
        }
        row(page, row, next) {
            const {number, clock} = rules(), {view, item} = page, state = this.state(row), seen = !!row.UserData?.Played, hidden = !seen && this.spoilers();
            const first = number(row.IndexNumber), last = number(row.IndexNumberEnd), pair = n => String(n).padStart(2, '0');
            const index = first === null ? '' : pair(first) + (last > first ? '–' + pair(last) : ''), own = hidden ? '' : episodeTitle(row);
            const title = own || (index ? '第 ' + index + ' 集' : '单集'), name = index && own ? '第 ' + index + ' 集 ' + title : title;
            const current = item.Type === 'Episode' && String(row.Id) === page.id, ticks = Number(row.RunTimeTicks) || 0, at = state.kind === 'begun' ? position(row) : 0;
            const special = row.ParentIndexNumber === 0 && page.selected?.IndexNumber !== 0;
            return {id: String(row.Id), number: own ? index : '', title, name, state: state.state, kind: state.kind, detail: state.detail, time: ticks > 0 ? clock(ticks) : '', position: at ? clock(at) : '',
                percent: state.percent, picture: hidden ? '' : this.wide(page, row), overview: hidden ? '' : cut(plain(row.Overview).replace(/\s+/g, ' '), page.episodes.length > 1000 ? 60 : 200),
                badge: current ? '当前集' : special ? '特别篇' : '', current, next: !!next && String(next.Id) === String(row.Id), hidden, special, seen,
                say: [name, hidden && '已隐藏剧透', current && '当前集', ticks > 0 && clock(ticks), state.state].filter(Boolean).join('，'),
                open: ['open', {to: 'item', id: String(row.Id)}], play: missing(row) ? null : ['work.play', {view, what: 'episode', id: String(row.Id)}]};
        }
        list(page, reason) {
            const {view, id, selected, episodes, order, failed} = page, seen = (episodes || []).filter(row => row.UserData?.Played).length, total = episodes?.length || 0, next = this.next(page);
            const rows = (episodes || []).map(row => this.row(page, row, next));
            return {view, id, season: String(selected?.Id || ''), state: total ? 'ready' : episodes || page.empty ? 'empty' : failed ? 'failed' : 'loading', reason, order, layout: this.layout,
                current: page.item.Type === 'Episode' ? id : '', error: episodes ? page.error : failed && !page.empty ? '暂时无法加载剧集。' : '', empty: EMPTY.episodes,
                count: {seen, total, text: total ? `${seen} / ${total} 集已看` : ''}, rows: order === 'desc' ? rows.reverse() : rows};
        }

        // ---- the other tabs ----

        chapters(page) {
            if (folder(page.item)) return [];
            return (this.source(page)?.Chapters || page.item.Chapters || []).map((chapter, index) => ({...chapter, at: chapter.ChapterIndex ?? index})).filter(chapter => !chapter.MarkerType || chapter.MarkerType === 'Chapter');
        }
        async load(page, name, again = false) {
            if (!TITLES[name]) throw fault('invalid');
            const {api, user, id, item} = page, {signal} = page.abort, known = page.sections[name];
            const local = ['people', 'info', 'chapters'].includes(name);
            if (known?.reading) { await known.reading; return this.section(page, name); }
            if (known?.state === 'ready' && !again) { this.sync(page, 'data'); return this.section(page, name); }
            const whole = local && this.whole(page, again), section = page.sections[name] = {state: local && !whole ? 'ready' : 'loading', items: known?.items};
            if (whole) {
                section.reading = whole.then(() => { section.state = 'ready'; }, () => { section.state = 'failed'; section.lacks = true; });
                await section.reading;
                section.reading = null;
            }
            if (name === 'info' && !this.admin) this.admin = Promise.resolve(api.getCurrentUser?.()).then(one => one?.Policy?.IsAdministrator === true).catch(() => false);
            if (name === 'info') section.admin = await this.admin;
            if (!local) {
                const fields = CARD, source = this.source(page)?.Id;
                const ask = {
                    similar: () => api.getSimilarItems(id, {Limit: 12, UserId: user, ImageTypeLimit: 1, Fields: fields, EnableTotalRecordCount: false}),
                    lists: () => api.getItems(user, {fields, IncludeItemTypes: 'Playlist,BoxSet', Recursive: true, SortBy: 'SortName', ListItemIds: id}, signal),
                    extras: () => api.getSpecialFeatures(user, id, {Fields: fields}),
                    parts: () => Number(this.source(page)?.PartCount || item.PartCount) > 1 ? api.getAdditionalVideoParts(user, id, source) : [],
                    upcoming: () => api.getLiveTvPrograms({UserId: user, HasAired: false, SortBy: 'StartDate', ImageTypeLimit: 1, EnableImageTypes: 'Primary,Thumb,Backdrop', EnableUserData: false, Fields: 'PrimaryImageAspectRatio,ChannelInfo', LibrarySeriesId: id})
                }[name];
                section.reading = Promise.resolve().then(ask).then(answer => {
                    const items = Array.isArray(answer) ? answer : answer?.Items || [], {onServer} = rules();
                    Object.assign(section, {state: 'ready', items: items.filter(row => onServer(row, page.server))});
                    this.host.read?.(section.items);
                }, () => { section.state = section.items ? 'ready' : 'failed'; });
                await section.reading;
                section.reading = null;
            }
            if (!this.live(page) || page.sections[name] !== section) throw fault('gone');
            this.sync(page, 'data');
            return this.section(page, name);
        }
        section(page, name) {
            const {view, id, item} = page, section = page.sections[name] || {state: 'loading'}, hidden = this.concealed(item);
            const out = {view, id, section: name, title: name === 'info' && item.Type === 'Episode' ? '媒体信息' : TITLES[name], state: section.state, rows: []};
            if (section.state !== 'ready') return out;
            if (name === 'people') out.rows = (item.People || []).map((person, at) => ({key: at + ':' + person.Id, id: String(person.Id), name: person.Name || '', note: person.Role || JOBS[person.Type] || '',
                picture: this.picture(page, person.PrimaryImageTag ? {id: person.Id, type: 'Primary', tag: person.PrimaryImageTag} : null, 320), open: this.link(person, 'person').call}));
            else if (name === 'chapters') out.rows = this.chapters(page).map(chapter => {
                const ticks = Number(chapter.StartPositionTicks) || 0;
                return {key: String(ticks), number: chapter.at + 1, title: hidden ? '第 ' + (chapter.at + 1) + ' 章' : chapter.Name || '第 ' + (chapter.at + 1) + ' 章', time: rules().clock(ticks),
                    picture: hidden ? '' : this.picture(page, chapter.ImageTag ? {id: chapter.ItemId || id, type: 'Chapter', tag: chapter.ImageTag, index: chapter.at} : null, 640), open: ['work.play', {view, what: 'chapter', ticks}]};
            });
            else if (name === 'info') Object.assign(out, this.info(page, section.admin));
            else out.rows = (section.items || []).map(row => this.card(page, name, row));
            if (!out.rows.length && !out.media?.length) out.state = 'empty';
            return out;
        }
        card(page, name, row) {
            const {clock} = rules(), data = row.UserData || {}, state = this.state(row), ticks = Number(row.RunTimeTicks) || 0, plays = name === 'extras' || name === 'parts', poster = name === 'similar' || name === 'lists';
            const starts = dateOf(row.StartDate), note = poster ? row.Type === 'BoxSet' ? '合集' : row.Type === 'Playlist' ? '播放列表' : String(row.ProductionYear || '')
                : name === 'upcoming' ? [starts ? `${starts.getMonth() + 1} 月 ${starts.getDate()} 日 ${timeText(starts)}` : '', row.ChannelName].filter(Boolean).join(' · ') : ticks > 0 ? clock(ticks) : '';
            return {key: String(row.Id), id: String(row.Id), type: row.Type, title: row.Name || '', note, picture: poster ? this.tall(page, row) : this.wide(page, row) || this.tall(page, row), shape: poster ? 'poster' : 'wide',
                seen: !!data.Played, unwatched: Number(data.UnplayedItemCount) || 0, percent: state.percent, open: plays ? ['work.play', {view: page.view, what: 'item', id: String(row.Id)}] : ['open', {to: 'item', id: String(row.Id)}]};
        }
        info(page, admin) {
            const {item} = page, groups = [['类型', item.GenreItems, 'genre'], ['标签', item.TagItems, 'tag'], ['工作室', item.Studios, 'studio']];
            const rows = groups.map(([title, list, to]) => ({title, links: (list || []).filter(one => one.Name && one.Id).map(one => this.link(one, to))})).filter(group => group.links.length);
            const sources = !folder(item) && this.option('showFullMediaInfoOnDetailScreen', true) ? page.sources || [] : [], added = dateOf(item.DateCreated);
            const media = sources.map(source => ({title: source.Name || '', path: admin ? source.Path || '' : '',
                lines: [source.Container?.toUpperCase(), source.Size ? size(source.Size) : '', added ? '添加于 ' + dayText(added) + ' ' + timeText(added) : ''].filter(Boolean),
                streams: (source.MediaStreams || []).filter(stream => stream.Type !== 'Data').map(stream => this.stream(stream))}));
            return {rows, media, split: admin && sources.some(source => source.Type === 'Grouping') ? {text: '拆分版本', call: ['work.split', {view: page.view}]} : null};
        }
        // Emby's own table of a stream, in its order.
        stream(stream) {
            const type = stream.Type, video = type === 'Video', still = String(stream.Codec).toLowerCase() === 'mjpeg', yes = value => value ? '是' : '否', rows = [];
            const add = (label, value) => { if (value) rows.push([label, String(value)]); };
            add('标题', stream.DisplayTitle);
            if (stream.Title !== stream.DisplayTitle) add('内嵌标题', stream.Title);
            if (!video) add('语言', stream.DisplayLanguage || stream.Language);
            add('编解码器', stream.Codec?.toUpperCase());
            if (stream.ExtendedVideoType === 'DolbyVision') add('杜比配置', stream.ExtendedVideoSubTypeDescription);
            add('编解码器标签', stream.CodecTag); add('配置', stream.Profile); add('等级', stream.Level);
            if (stream.Width || stream.Height) add('分辨率', stream.Width + 'x' + stream.Height);
            if (!still) add('宽高比', stream.AspectRatio);
            if (video) add('隔行', yes(stream.IsInterlaced));
            const frames = Number(stream.AverageFrameRate || stream.RealFrameRate);
            if (frames) add('帧率', Math.round(frames * 1000) / 1000);
            add('布局', stream.ChannelLayout);
            if (stream.Channels) add('频道', stream.Channels + ' ch');
            if (stream.BitRate && !still) add('比特率', rate(stream.BitRate));
            if (stream.SampleRate) add('采样率', stream.SampleRate + ' Hz');
            if (stream.VideoRange !== 'SDR') add('视频范围', stream.VideoRange);
            add('基色', stream.ColorPrimaries); add('色域', stream.ColorSpace); add('色彩转换', stream.ColorTransfer);
            if (stream.BitDepth) add('位深度', stream.BitDepth + ' bit');
            add('像素格式', stream.PixelFormat); add('参考帧', stream.RefFrames); add('旋转', stream.Rotation);
            if (!video && type !== 'Attachment') add('默认', yes(stream.IsDefault));
            if (type === 'Subtitle') { add('强制', yes(stream.IsForced)); if (stream.IsHearingImpaired != null) add('听力障碍', yes(stream.IsHearingImpaired)); }
            if (stream.IsExternal || type === 'Subtitle' || type === 'Attachment') add('外部', yes(stream.IsExternal));
            if ((stream.IsExternal || type === 'Attachment') && stream.Path) add('文件', stream.Path.split(/[\\/]/).pop());
            return {kind: type, title: {Video: '视频', Audio: '音频', Subtitle: '字幕', EmbeddedImage: '图像', Attachment: '附件'}[type] || type, text: stream.DisplayTitle || stream.Codec?.toUpperCase() || '', rows};
        }

        // ---- sending: what is different from what was sent ----

        sync(page, reason) {
            if (!this.live(page) || (this.active !== page && reason !== 'get')) return;
            // Also after the server went on at another address, when the pages here stay.
            const native = this.host.native?.() || '';
            if (page.native !== native) { page.native = native; page.sent = {}; }
            const {view, id, sent} = page, change = {view, id, reason: REASONS.has(reason) ? reason : 'data'}, head = this.head(page);
            if (!sent.open) { sent.open = head; this.host.send('work.open', head); }
            else {
                const keys = Object.keys(head).filter(key => !same(head[key], sent.open[key]));
                if (keys.length) change.set = Object.fromEntries(keys.map(key => [key, head[key]]));
                sent.open = head;
            }
            if (page.item.Type !== 'Movie') this.syncEpisodes(page, reason, change);
            // Not read only because the item was not: it is here by now, and what they show is in it.
            if (page.stage === 'full') for (const section of Object.values(page.sections)) if (section.lacks) Object.assign(section, {state: 'ready', lacks: false});
            for (const name of Object.keys(page.sections)) {
                const now = this.section(page, name), old = sent.sections?.[name];
                (sent.sections ||= {})[name] = now;
                const {rows, ...rest} = now, {rows: before, ...past} = old || {};
                if (!old || !same(rest, past) || now.section === 'info' ? !same(now, old) : !same(rows.map(row => row.key), before.map(row => row.key))) this.host.send('work.section', now);
                else { const other = rows.filter((row, at) => !same(row, before[at])); if (other.length) (change.sections ||= {})[name] = other; }
            }
            if (page.show) { change.show = page.show; page.show = ''; }
            if (Object.keys(change).length > 3) this.host.send('work.change', change);
        }
        syncEpisodes(page, reason, change) {
            const {view, id, sent} = page, data = {view, id, selected: String(page.selected?.Id || page.loading || ''), loading: page.loading, seasons: page.seasons.map(season => ({id: String(season.Id), text: rules().seasonLabel(season),
                special: season.IndexNumber === 0 || !!season.IsSpecialSeason, seen: !!season.UserData?.Played, unwatched: Number(season.UserData?.UnplayedItemCount) || 0}))};
            if (page.seasons.length && !same(data, sent.seasons)) { sent.seasons = data; this.host.send('work.seasons', data); }
            const next = this.next(page);
            if (next !== undefined && folder(page.item)) {
                const hidden = next && this.concealed(next), state = next && this.state(next), left = next ? Number(next.RunTimeTicks) - position(next) : 0;
                const message = {view, id, episode: next && {id: String(next.Id), place: window.TigerestDetailPage.episodeIndex(next), title: hidden ? '' : episodeTitle(next), percent: state.percent,
                    left: position(next) > 0 && left > 0 ? '还剩 ' + span(left) : '', picture: hidden ? '' : this.wide(page, next), open: ['open', {to: 'item', id: String(next.Id)}]}};
                if (!same(message, sent.next)) { sent.next = message; this.host.send('work.next', message); }
            }
            const list = this.list(page, reason), old = sent.episodes;
            if (list.state === 'loading') return;
            // The spoiler setting is waited for: a row is not shown first and taken back then.
            if (!this.options) return;
            const shape = ({season, state, order, layout, error, rows}) => [season, state, order, layout, error, rows.map(row => row.id)];
            sent.episodes = list;
            if (!old || !same(shape(list), shape(old))) {
                // Another season, or an order: said by whoever asked. Everything else is news from the server.
                if (old && old.season === list.season && reason !== 'order') list.reason = 'data';
                return this.host.send('work.episodes', list);
            }
            const rows = list.rows.filter((row, at) => !same(row, old.rows[at]));
            if (rows.length) change.rows = rows;
            if (!same(list.count, old.count)) change.count = list.count;
            if (rows.some(row => row.seen && !old.rows.find(one => one.id === row.id).seen)) change.reason = 'watched';
        }

        // ---- news ----

        // Emby's own message, also sent by the client itself right after a mark.
        message(message) {
            const data = message?.Data, now = this.session();
            if (!data || !now) return;
            if (message.MessageType === 'UserDataChanged') {
                if (data.UserId && data.UserId !== now.user) return;
                const news = new Map((data.UserDataList || []).map(row => [String(row.ItemId), row]));
                for (const page of this.pages.values()) {
                    let own = page.parent && [...page.series].some(id => news.has(id));
                    for (const item of new Set(this.items(page))) {
                        const row = news.get(String(item.Id));
                        if (!row) continue;
                        const {ItemId, ServerId, ...rest} = row;
                        item.UserData = {...item.UserData, PlayedPercentage: undefined, ...rest};
                        own ||= item === page.item || !!page.parent;
                    }
                    if (!own) continue;
                    if (page !== this.active) { page.stale = true; continue; }
                    this.sync(page, 'data');
                    if (page.parent) this.again(page, {episodes: true});
                }
            } else if (message.MessageType === 'LibraryChanged') {
                const list = name => (Array.isArray(data[name]) ? data[name] : []).map(String), added = list('ItemsAdded');
                const touched = new Set([...added, ...list('ItemsUpdated'), ...list('ItemsRemoved'), ...list('FoldersAddedTo'), ...list('FoldersRemovedFrom')]);
                for (const page of this.pages.values()) {
                    // A new episode is named by its own id alone on some versions: a show is then read again.
                    const own = (added.length && page.parent) || [...page.series].some(id => touched.has(id)) || [...this.items(page)].some(item => touched.has(String(item.Id)));
                    if (!own) continue;
                    if (page === this.active) this.again(page, {item: true, seasons: true, episodes: true}, SOON); else page.stale = true;
                }
            }
        }
        stopped(info) {
            const page = this.session() && this.active;
            if (page && !info?.nextMediaType) this.again(page, {item: true, episodes: true});
        }
        settingsChanged() { if (this.active) this.sync(this.active, 'settings'); }
        // The number of comments of an item, and whether a message asked for them.
        discussed(id, total, wanted) {
            const page = this.active;
            if (!page || page.id !== String(id)) return;
            if (total != null) page.comments = total;
            if (wanted) page.show = 'comments';
            this.sync(page, 'data');
        }

        // ---- what the native page asks for ----

        get methods() {
            const at = ({view}) => this.page(view);
            return {
                'work.get': args => { const page = at(args); page.sent = {}; this.sync(page, 'get'); return {view: page.view, id: page.id}; },
                'work.season': async args => {
                    const page = at(args), id = String(args.season || page.selected?.Id || '');
                    let season = page.seasons.find(row => String(row.Id) === id);
                    if (!season && args.season) throw fault('invalid');
                    if (!season) { page.started = page.failed = page.empty = false; this.start(page); return {season: ''}; }
                    const reading = this.season(page, season, 'season'), {ticket} = page;
                    if (!await reading) throw fault(this.live(page) && page.ticket === ticket ? 'failed' : 'cancelled');
                    return {season: id};
                },
                'work.order': args => { const page = at(args); page.order = args.order === 'desc' ? 'desc' : 'asc'; this.sync(page, 'order'); return {order: page.order}; },
                'work.layout': args => {
                    const page = at(args);
                    this.layout = args.layout === 'list' ? 'list' : 'grid';
                    try { window.localStorage?.setItem(LAYOUT, this.layout); } catch (_) { /* for this run only */ }
                    this.sync(page, 'order');
                    return {layout: this.layout};
                },
                'work.load': args => this.load(at(args), args.section, args.again === true),
                'work.track': args => this.track(at(args), args.kind, args.value),
                'work.play': (args, signal) => this.host.play(this.order(at(args), args), signal),
                'work.split': async args => {
                    const page = at(args), {admin} = page.sections.info || {};
                    if (!admin || !page.sources?.some(source => source.Type === 'Grouping')) throw fault('invalid');
                    const loaded = await this.host.module('./modules/common/dialogs/confirm.js'), confirm = loaded?.default || loaded;
                    try { await confirm('确定要把这些版本拆成单独的条目吗？'); } catch (_) { return {done: false}; }
                    await page.api.ungroupVersions(page.id);
                    if (this.live(page)) { page.sources = page.reading = undefined; this.media(page); this.again(page, {item: true}); }
                    return {done: true};
                }
            };
        }
    }

    // ---- in the page -------------------------------------------------------------

    let ask = null, model = null, services = null, last = null, coming = null, listening = null, panels = null, settingsRead = null;
    const bridge = () => window.TigerestNativePages;
    const on = () => bridge()?.enabled?.() === true;
    // Where the items here were come to from: a page made anew on the way back asks again.
    const origins = new Map();
    function session() {
        const api = services?.manager?.currentApiClient?.() || window.ApiClient;
        try {
            const server = String(api.serverId() || ''), user = api.getCurrentUserId();
            return user ? {api, server, user, address: api.serverAddress?.() || '', key: JSON.stringify([server, user])} : null;
        } catch (_) { return null; }
    }
    // The page underneath, for the line that leads back.
    function from(item) {
        const entry = window.TigerestHomeMotion?.entry, id = String(item.Id);
        const pressed = entry && String(entry.itemId) === id ? entry : null, before = coming?.id === id ? coming.from : null;
        // homeMotion.js decides where Back leads: from an episode opened over another one to
        // the page below both, and from the home it can be to the library of the poster.
        const found = pressed?.parent ? {id: String(pressed.parent.itemId), text: model.find(pressed.parent.itemId)?.Name || ''}
            : pressed?.origin === 'home' && pressed.library?.Name ? {text: pressed.library.Name} : before || origins.get(id) || (pressed?.library?.Name ? {text: pressed.library.Name} : null);
        origins.delete(id);
        if (found) origins.set(id, found);
        if (origins.size > 60) origins.delete(origins.keys().next().value);
        return found;
    }
    function place(view) {
        switch (view?.name) {
        case 'home': return {text: '首页'};
        case 'favorites': return {text: '收藏'};
        case 'schedule': return {text: '新番时间表'};
        case 'wall': return {text: bridge().items?.get(view.libraryId)?.Name || ''};
        case 'item': { const item = model.find(view.itemId); return item && {id: String(item.Id), text: item.Name || ''}; }
        default: return view?.params?.type === 'search' ? {text: '搜索'} : null;
        }
    }

    function follow() {
        const api = session()?.api, {events} = services || {};
        if (!events?.on || listening === api) return;
        if (listening) events.off(listening, 'message', onMessage);
        if (api) events.on(api, 'message', onMessage);
        listening = api || null;
    }
    function onMessage(event, message) { model.message(message); }
    const guard = fn => (...args) => { try { return fn(...args); } catch (error) { console.warn('Tigerest Theater: work page model', String(error?.message || error)); } };

    // The bridge says which page is in front; its ids are the ones the native side knows.
    const onView = guard(view => {
        const before = last;
        last = view;
        const item = view.name === 'item' && view.itemId;
        if (view.phase === 'before') {
            if (model.active && (!item || model.active.view !== view.viewId)) model.hidden(model.active.view);
            if (!item) { coming = null; return; }
            follow();
            coming = {view: view.viewId, id: String(item), from: view.isBack ? null : place(before)};
            model.before(view.viewId, item, null);
        } else if (item) {
            if (!model.pages.has(view.viewId)) model.before(view.viewId, item, null);
            model.shown(view.viewId, item);
        } else if (model.active) model.hidden(model.active.view);
        watchPanel();
    });
    const onItem = guard(({viewId, item}) => {
        follow();
        model.item(viewId, bridge().items?.get(item.Id) || item);
        if (coming?.view === viewId) coming = null;
        watchPanel();
    });

    // The comments stay a web panel (communityPlugin.js), made on the same
    // events a moment later. Its count and a message that points into it are
    // read here, wherever the panel stands.
    function watchPanel() {
        setTimeout(() => {
            const panel = document.getElementById('tigerest-community');
            if (panels?.panel !== panel) { panels?.observer.disconnect(); panels = null; }
            if (!panel || panels || last?.name !== 'item') return;
            const id = last.itemId;
            let target = null;
            const read = () => {
                // An episode's panel can also be turned to the comments of its work, and to the ones of before.
                const own = !panel.querySelector('[data-scope="episode"][aria-pressed="false"], .tc-channels:not([hidden]) [data-channel="public"][aria-pressed="false"]'), status = panel.querySelector('.tc-status');
                const total = own ? panel.querySelector('.tc-pagination:not([hidden]) [aria-live]')?.textContent.match(/共\s*(\d+)\s*条/)?.[1] : null;
                const now = panel.querySelector('.tc-highlight') || (/^目标(?:评论|回复)已不可用/.test(status?.textContent || '') ? status : null), wanted = !!now && now !== target && !panel.closest('#tigerest-community-drawer');
                target = now;
                if (total != null || wanted) model.discussed(id, total == null ? null : Number(total), wanted);
            };
            panels = {panel, observer: new MutationObserver(read)};
            panels.observer.observe(panel, {childList: true, subtree: true, attributes: true, attributeFilter: ['class', 'hidden']});
            read();
        }, 0);
    }

    // The native side has accepted this page: whatever is open already is its own from now on.
    const begin = guard(() => {
        window.TigerestDetailPage?.refresh?.();
        const view = bridge().view?.(), item = view?.name === 'item' && bridge().items?.get(view.itemId);
        if (!view || last) return;
        onView(view);
        if (item) onItem({viewId: view.viewId, item});
    });
    // On the first load this page may be there before either plugin of Emby is.
    let started = false;
    function start() {
        if (started || !services || !on()) return;
        started = true;
        void model.settings();
        const {playback, events} = services, read = playback?.getPlaybackMediaSources;
        if (typeof read === 'function') playback.getPlaybackMediaSources = function (item, options) {
            const reading = read.apply(this, arguments);
            // Emby's page asks for these right after the item and shows it only when they are here.
            guard(() => {
                if (options || !item) return;
                if (coming?.id === String(item.Id)) model.item(coming.view, item);
                if (model.active?.id === String(item.Id)) model.media(model.active, reading);
            })();
            return reading;
        };
        events?.on?.(playback, 'playbackstop', guard((event, info) => model.stopped(info)));
        bridge().on('view', onView);
        bridge().on('item', onItem);
        begin();
    }

    window.TigerestWorkModel = {
        WorkModel,
        // services: {router, manager, playback, events}, from detailPage.js.
        attach(bindings) { services ||= bindings; start(); },
        confirmWith(confirm) { ask = confirm || null; },
        find: id => model.find(id),
        includesSeries: id => model.includesSeries(id),
        _texts: {plain, span, quality, sound, language, upcoming, bangumi}, get _model() { return model; }
    };

    model = new WorkModel({
        send: (topic, data) => bridge().send(topic, data), session, from, now: () => Date.now(),
        play: (options, signal) => { const play = bridge().methods.play; if (!play) throw fault('unavailable'); return play(options, signal); },
        sources: item => services?.playback?.getPlaybackMediaSources?.(item),
        settings: () => typeof window.Emby?.importModule !== 'function' ? null : window.Emby.importModule('./modules/common/usersettings/usersettings.js').then(loaded => {
            const settings = loaded?.default || loaded || {};
            if (settingsRead !== settings) { settingsRead = settings; services?.events?.on?.(settings, 'change', guard(() => model.settingsChanged())); }
            return settings;
        }),
        known: id => bridge()?.items?.get(id) || null,
        read: rows => bridge()?.items?.add(rows),
        screen: () => ({width: window.innerWidth || 1440, ratio: window.devicePixelRatio || 1}),
        locale: () => document.documentElement?.lang || '',
        watch: () => !!window.TigerestWatch?.available,
        native: () => bridge()?.session?.()?.key,
        // Jellyfin has no modules to ask for; the one that is wanted here is its question (jellyfinPages.js).
        module: path => ask ? Promise.resolve(ask) : window.Emby.importModule(path)
    });
    // Phones, tablets and older clients have no bridge: nothing more happens there.
    if (bridge()) {
        Object.assign(bridge().methods, model.methods);
        bridge().on('attach', start);
    }
}());

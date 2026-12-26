// Emby's own settings, in the client's settings window (nativeshell.js).
//
// Emby keeps some options with the account on the server (which languages to
// play, what to hide) and some in this device's web storage (quality, picture
// size). They are read and written through Emby's own modules, as its pages
// do, so a choice made here is the same choice everywhere. Options that this
// client replaces or cannot use are not offered: Emby's home sections, its
// themes, its own video controls.
(function () {
    'use strict';
    const value = module => module?.default || module;
    const load = path => window.Emby.importModule(path).then(value);
    const flow = (list, keyOf, change, options) => window.TigerestMotion ? TigerestMotion.flow(list, keyOf, change, options) : change();
    const seconds = number => `${number} 秒`;
    const names = (() => { try { return new Intl.DisplayNames(['zh-CN'], {type: 'language', fallback: 'none', languageDisplay: 'standard'}); } catch (error) { return null; } })();
    const NAMED = {'zh-CN': '简体中文', 'zh-HK': '繁体中文（香港）', 'zh-TW': '繁体中文（台湾）', gsw: '瑞士德语'};
    const languageName = (code, fallback) => { if (NAMED[code]) return NAMED[code]; try { return names?.of(code) || fallback || code; } catch (error) { return fallback || code; } };

    // together: what the page holds beside the client's own options of the same name.
    const CATEGORIES = [
        {key: 'appearance', glyph: 'palette', title: '外观', subtitle: '剧透、详情页与语言', together: '主题色、剧透、详情页与语言'},
        {key: 'home', glyph: 'home', title: '首页设置', subtitle: '媒体库与看过的作品', together: '首页内容、启动全屏、媒体库与主题曲'},
        {key: 'playback', glyph: 'play', title: '播放', subtitle: '清晰度、接着播与跳过片头'},
        {key: 'audio', glyph: 'audio', title: '音频', subtitle: '音轨语言', together: '音轨语言、输出设备与直通'},
        {key: 'subtitles', glyph: 'subtitles', title: '字幕', subtitle: '字幕语言与显示时机', together: '字幕语言、字体、位置与 ASS 行为'},
        {key: 'account', glyph: 'person', title: '账号', subtitle: '头像、密码与登录'},
        {key: 'notifications', glyph: 'bell', title: '通知', subtitle: '服务器把消息发到哪里'}
    ];
    // The languages Emby's web client is translated into.
    const DISPLAY_LANGUAGES = 'zh-CN zh-HK zh-TW en-US en-GB ja ko sq ar bg ca hr cs da nl et fi fr fr-CA de el he hi hu id it kk lt ms nb no fa pl pt-BR pt-PT ro ru sk sl es es-419 es-MX es-US sv gsw tr uk vi'.split(' ');
    // Offered first when choosing a track's language.
    const COMMON_LANGUAGES = ['ja', 'zh', 'en', 'ko', 'yue', 'fr', 'de', 'ru', 'es', 'it', 'th'];
    const PICTURE_SIZES = [['', '默认'], ['extrasmall', '最小'], ['smaller', '更小'], ['small', '小'], ['large', '大'], ['larger', '更大'], ['extralarge', '最大']];
    const SUBTITLE_MODES = [
        ['Default', '默认', '按文件里的默认、强制标记和首选语言选择。'],
        ['Smart', '智能', '音频不是首选音轨语言时，才显示首选语言的字幕。'],
        ['OnlyForced', '只显示强制字幕', '只显示标记为强制的字幕，例如外语对白的翻译。'],
        ['HearingImpaired', '听障字幕', '优先选择带音效说明的听障字幕。', '4.8.0.67'],
        ['Always', '总是显示', '不管音频是什么语言，都显示首选语言的字幕。'],
        ['None', '不显示', '默认不加载字幕，播放时仍可手动打开。']
    ];
    const PAGES = {suggestions: '推荐', favorites: '收藏', collections: '合集', genres: '类型', tags: '标签', folders: '文件夹', movies: '电影', shows: '节目',
        studios: '电视网', videos: '视频', artists: '艺术家', albums: '专辑', albumartists: '专辑艺术家', composers: '作曲家', playlists: '播放列表',
        songs: '歌曲', guide: '节目指南', channels: '频道', photos: '照片', books: '书籍'};
    // The first page of each kind of library is Emby's default, stored as ''.
    const LANDING = {
        movies: 'movies suggestions favorites genres collections tags folders', tvshows: 'shows suggestions favorites collections genres tags studios folders',
        musicvideos: 'videos artists genres tags folders', music: 'suggestions albums albumartists artists composers playlists genres tags songs folders',
        audiobooks: 'suggestions albums artists playlists genres tags folders', livetv: 'suggestions guide channels tags',
        homevideos: 'videos photos tags folders', books: 'books folders', '': 'shows movies collections genres tags folders'
    };

    const STYLE = `
        .tgs-fold > summary { display: flex; align-items: center; gap: 10px; min-height: 60px; box-sizing: border-box; padding: 10px 18px; cursor: pointer; list-style: none; }
        .tgs-fold > summary::-webkit-details-marker { display: none; }
        .tgs-fold > summary > span { flex: 1; min-width: 0; }
        .tgs-fold-name { display: block; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-size: 15px; font-weight: 500; }
        .tgs-fold-state { display: block; color: var(--tgs-sub); font-size: 13px; line-height: 1.6; }
        .tgs-fold > summary > svg { flex: none; color: #7F8899; transition: transform .16s; }
        .tgs-fold[open] > summary > svg { transform: rotate(90deg); }
        .tgs-fold > summary:focus-visible { outline: 2px solid var(--tgs-accent, #FFB638); outline-offset: -2px; border-radius: 18px; }
        .tgs-fold-rows { margin: 0 12px 12px; border-radius: 14px; background: #ffffff0a; }
        .tgs-fold-rows > :not(:last-child) { border-bottom: 1px solid var(--tgs-line); }
        .tgs-languages { display: grid; gap: 10px; }
        .tgs-language-chips { display: flex; flex-wrap: wrap; gap: 8px; }
        .tgs-language-chip { display: inline-flex; align-items: center; min-height: 34px; padding: 0 5px 0 14px; border-radius: 17px; background: #ffffff14; font-size: 14px; }
        #tigerest-settings-overlay .tgs-language-chip button { display: inline-flex; align-items: center; justify-content: center; min-width: 28px; height: 28px; padding: 0; border: 0; border-radius: 50%; background: none; color: #A6AEBD; font-size: 15px; line-height: 1; }
        #tigerest-settings-overlay .tgs-language-chip button:hover { background: #ffffff1f; color: #fff; }
        .tgs-language-chip b { margin-left: 4px; }
        .tgs-languages .tgs-control { max-width: 300px; }
        .tgs-person { display: flex; align-items: center; gap: 18px; padding: 18px; }
        .tgs-person-face { flex: none; display: flex; align-items: center; justify-content: center; width: 84px; height: 84px; overflow: hidden; border-radius: 50%; background: #ffffff14; color: #A6AEBD; }
        .tgs-person-face img { width: 100%; height: 100%; object-fit: cover; }
        .tgs-person-text { min-width: 0; }
        .tgs-person-name { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-size: 20px; line-height: 1.4; font-weight: 660; }
        .tgs-person-text p { margin: 0; color: var(--tgs-sub); font-size: 13px; line-height: 1.6; }
        .tgs-person .tgs-actions { margin: 10px 0 0; }
        .tgs-form { display: grid; gap: 10px; max-width: 360px; }
        .tgs-form label { display: grid; gap: 4px; color: var(--tgs-sub); font-size: 13px; }
        .tgs-entry { display: flex; align-items: center; gap: 12px; min-height: 64px; box-sizing: border-box; padding: 11px 18px; }
        .tgs-entry > div { flex: 1; min-width: 0; }
        .tgs-entry-name { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-size: 15px; font-weight: 500; }
        .tgs-entry .tgs-help { display: -webkit-box; -webkit-box-orient: vertical; -webkit-line-clamp: 2; overflow: hidden; }
        #tigerest-settings-overlay .tgs-quiet { flex: none; min-height: 36px; padding: 0 14px; border: 0; border-radius: 18px; background: #ffffff12; font-size: 13px; }
        #tigerest-settings-overlay .tgs-quiet:hover { background: #ffffff24; }
        .tgs-editor { display: grid; gap: 22px; }
        .tgs-editor-title { display: flex; align-items: center; gap: 12px; }
        .tgs-editor-title h3 { margin: 0; font-size: 18px; line-height: 1.5; font-weight: 640; }
        .tgs-events { display: grid; grid-template-columns: repeat(auto-fill, minmax(230px, 1fr)); gap: 2px 18px; padding: 4px 18px 14px; }
        .tgs-tick { display: flex; align-items: center; gap: 10px; min-height: 38px; cursor: pointer; font-size: 14px; line-height: 1.5; }
        .tgs-tick input { flex: none; width: 18px; height: 18px; margin: 0; accent-color: var(--tgs-accent, #FFB638); cursor: pointer; }
        .tgs-events-title { padding: 12px 18px 0; font-size: 15px; font-weight: 600; }
        /* What a notification plugin of the server draws into the window. */
        .tgs-foreign { display: grid; gap: 14px; padding: 16px 18px; }
        .tgs-foreign .fieldDescription { color: var(--tgs-sub); font-size: 13px; line-height: 1.6; }
        .tgs-foreign :is(input:not([type=checkbox]):not([type=radio]), select, textarea) { box-sizing: border-box !important; width: 100% !important; min-height: 40px; margin: 0 !important; padding: 8px 14px !important; border: 1px solid var(--tgs-field-line) !important; border-radius: 12px !important; background: var(--tgs-field) !important; color: inherit !important; font: inherit !important; font-size: 14px !important; }
        @media (max-width: 760px) { .tgs-fold > summary { padding: 10px 16px; } .tgs-fold-rows { margin: 0 8px 10px; } .tgs-languages .tgs-control { max-width: none; } .tgs-form { max-width: none; } .tgs-entry { padding: 11px 14px; } }
    `;

    async function open({api, userId, parts, notify, confirm, signal, router, connections, refill}) {
        const {element, card, row, toggle, choice, glyph} = parts;
        const ownId = api.getCurrentUserId(), personId = userId || ownId, own = personId === ownId;
        const accountStore = () => own ? load('./modules/common/usersettings/usersettings.js')
            : load('./modules/common/usersettings/usersettingsbuilder.js').then(async Builder => {
                const store = new Builder();
                await store.setUserInfo(personId, api);
                return store;
            });
        const optional = promise => promise.catch(() => null);
        let user, signedIn;
        const [device, account, quality, connection, plugins, views, cultures, signedInUsers, pluginPages] = await Promise.all([
            load('./modules/common/appsettings.js'),
            accountStore(),
            optional(load('./modules/common/qualityoptions.js')),
            optional(load('./modules/common/qualitydetection.js')),
            optional(load('./modules/common/pluginmanager.js')),
            optional(api.getUserViews({IncludeHidden: true}, personId)),
            optional(api.getCultures()),
            optional(Promise.resolve(own && !connections?.isLoggedIntoConnect?.() ? connections?.getSignedInUsers?.(api) : [])),
            optional(Promise.resolve(api.getConfigurationPages?.({EnableInUserMenu: true, UserId: personId}))),
            Promise.all([api.getUser(personId, false), own ? null : api.getCurrentUser()]).then(([person, current]) => { user = person; signedIn = current || person; })
        ]);
        signal?.throwIfAborted?.();
        const config = user.Configuration ||= {}, manager = Boolean(signedIn.Policy?.IsAdministrator), mayChange = manager || Boolean(user.Policy?.EnableUserPreferenceAccess);
        const least = version => api.isMinServerVersion?.(version) !== false;
        const style = element('style', '', STYLE);
        document.head.appendChild(style);

        const failed = error => {
            console.warn('Tigerest Theater: the server did not take the setting', error);
            notify('没有存到服务器，请稍后再试。', 6000);
        };
        const saveConfig = async (field, next) => {
            const prior = config[field];
            config[field] = next;
            try { await api.updatePartialUserConfiguration(personId, {[field]: next}); notify('已保存到账号。'); return true; }
            catch (error) { config[field] = prior; failed(error); return false; }
        };
        // Where an option lives, with Emby's getter and setter in one method or in two.
        const owned = (store, name, get = name, set = name) => typeof store?.[get] === 'function' && typeof store?.[set] === 'function'
            ? {read: () => store[get](), write: next => { store[set](next); notify(store === device ? '已保存。' : '已保存到账号。'); return true; }, key: name} : null;
        const onDevice = name => own ? owned(device, name) : null;
        const onAccount = (name, get, set) => owned(account, name, get, set);
        const onConfig = (field, fallback) => ({read: () => config[field] ?? fallback, write: next => saveConfig(field, next), key: field});

        const line = (section, source, title, help, control, more = {}) => row({setting: `${section}.${source.key}`, title, help, control, ...more});
        const switched = (section, source, title, help, words) => source && line(section, source, title, help,
            toggle(Boolean(source.read()), async (next, input) => { if (!await source.write(next)) input.checked = !next; }), {words});
        const chosen = (section, source, options, title, help, {words, changed} = {}) => source && line(section, source, title, help,
            choice(options, source.read(), async (next, select) => {
                if (await source.write(next)) changed?.(next);
                else select.value = String(options.findIndex(option => option.value == source.read()));
            }), {words});
        const group = (title, rows, note, first = false) => {
            rows = rows.filter(Boolean);
            if (!rows.length) return null;
            const made = card(title, note);
            made.rows.append(...rows);
            return {node: made.node, first};
        };
        const durations = list => list.map(number => ({value: number, title: number ? seconds(number) : '不退回'}));
        const button = (label, className, action) => {
            const node = element('button', className, label);
            node.type = 'button';
            node.addEventListener('click', action);
            return node;
        };

        // ---- 外观
        const appearance = () => {
            const codes = known => [{value: '', title: '跟随系统'}, ...DISPLAY_LANGUAGES.map(code => ({value: code, title: languageName(code)})),
                ...(known && !DISPLAY_LANGUAGES.some(code => code.toLowerCase() === known.toLowerCase()) ? [{value: known, title: languageName(known)}] : [])];
            const language = name => {
                const source = onDevice(name);
                // Emby stores the code in lower case.
                return source && {...source, read: () => { const code = source.read() || ''; return codes(code).find(option => option.value.toLowerCase() === code.toLowerCase())?.value ?? ''; }};
            };
            const size = onDevice('cardSize'), count = Array.from({length: 11}, (unused, number) => ({value: number, title: number ? `${number} 个` : '不显示'}));
            const spoiler = onAccount('hideEpisodeSpoilerInfo'), logo = onAccount('enableLogoAsTitle', 'getEnableLogoAsTitle', 'setEnableLogoAsTitle');
            return [
                group('作品', [
                    switched('appearance', spoiler, '隐藏没看过的剧集信息', '没看过的一集不显示标题、简介和剧照，避免剧透。', '防剧透'),
                    switched('appearance', onAccount('enableAutoFolderJumpThrough'), '只有一项时直接打开', '文件夹或剧集里只有一个内容时，跳过列表直接进去。'),
                    switched('appearance', logo, '用徽标代替标题', '作品有徽标图时，用图代替文字标题。'),
                    switched('appearance', onAccount('showFullMediaInfoOnDetailScreen'), '显示完整的媒体信息', '在详情页列出视频、音频和字幕的全部参数。'),
                    chosen('appearance', onAccount('genreLimitOnDetails'), count, '详情页的类型数量', ''),
                    chosen('appearance', onAccount('genreLimitForListsOnDetails'), count, '合集与播放列表的类型数量', '')
                ], '这些选项跟着账号走，在其他设备上也一样。'),
                group('语言与列表', [
                    chosen('appearance', language('language'), codes(device.language?.()), '服务器页面的语言', '合集、人物等页面和菜单用的语言；客户端自己的界面只有中文。重新打开页面后生效。', {words: '显示语言 language'}),
                    chosen('appearance', language('dateTimeLocale'), codes(device.dateTimeLocale?.()), '日期和时间的格式', ''),
                    chosen('appearance', size && {...size, read: () => ['normal', 'default'].includes(size.read()) ? '' : size.read()},
                        PICTURE_SIZES.map(([code, title]) => ({value: code, title})), '列表里的图片大小', ''),
                    switched('appearance', onDevice('enableBackdrops'), '显示背景大图', '浏览合集、人物等页面时，用作品剧照作背景。', '壁纸 backdrop')
                ], '只影响这台设备。')
            ];
        };

        // ---- 首页
        const libraryId = view => view.Guid || view.Id;
        const libraryCard = () => {
            if (!views?.Items?.length) return null;
            const list = views.Items.slice(), made = card('服务器上的媒体库', '这里的顺序存在账号里，所有设备都会变。' + (own ? '只想改这台设备的首页，用上面的「首页媒体夹」。' : ''));
            // The poster wall opens these itself (animeWall.js).
            const onWall = type => own && window.TigerestAnimeWall && window.jmpInfo?.settings?.main?.animeWall !== false && ['tvshows', 'movies'].includes(type);
            const opened = new Set();
            const draw = focus => {
                flow(made.rows, row => row.dataset.library, () => made.rows.replaceChildren(...list.map((view, index) => {
                    const id = libraryId(view), type = view.CollectionType || '', fold = element('details', 'tgs-fold'), summary = element('summary'), text = element('span');
                    const state = element('small', 'tgs-fold-state'), rows = element('div', 'tgs-fold-rows');
                    const excluded = field => (config[field] || []).includes(id);
                    const exclude = field => ({key: `${field}.${id}`, read: () => !excluded(field),
                        write: shown => saveConfig(field, shown ? (config[field] || []).filter(other => other !== id) : [...(config[field] || []), id])});
                    const landingKey = `landing-${type === 'livetv' ? type : id}`;
                    // The native pages open every library themselves, except live TV.
                    const listed = type !== 'livetv' && window.TigerestNativePages?.enabled?.();
                    const pages = view.Type !== 'Channel' && !onWall(type) && !listed && LANDING[type]?.split(' ').map((page, place) => ({value: place || !['movies', 'tvshows', 'musicvideos', 'music', 'audiobooks', 'livetv'].includes(type) ? page : '', title: PAGES[page]}));
                    const landing = pages && typeof account.get === 'function' && {key: landingKey, read: () => account.get(landingKey) || pages[0].value,
                        write: next => { account.set(landingKey, next); notify('已保存到账号。'); return true; }};
                    const describe = () => {
                        state.textContent = [onWall(type) && '打开时进海报墙', landing && `打开时先看「${pages.find(page => page.value === landing.read())?.title || pages[0].title}」`,
                            excluded('MyMediaExcludes') && '不在媒体库列表里', excluded('LatestItemsExcludes') && '不在首页栏目里'].filter(Boolean).join(' · ');
                    };
                    const told = source => source && {...source, write: async next => { const saved = await source.write(next); describe(); return saved; }};
                    // A library itself is shown or hidden by the administrator; these three by the person.
                    const personal = ['boxsets', 'playlists'].includes(type) || view.Type === 'Channel';
                    rows.append(...[
                        landing && chosen('home', told(landing), pages, '打开时先看', '', {words: view.Name}),
                        personal && switched('home', told(exclude('MyMediaExcludes')), '显示在媒体库列表里', '关闭后，侧栏和首页都不再列出它。', view.Name),
                        !['playlists', 'livetv', 'boxsets', 'channels'].includes(type) && switched('home', told(exclude('LatestItemsExcludes')), '显示在首页的其他栏目里', '例如最新入库。', view.Name)
                    ].filter(Boolean));
                    text.append(element('span', 'tgs-fold-name', view.Name), state);
                    describe();
                    const move = (label, offset) => {
                        const node = button(label, 'tgs-library-move', async event => {
                            event.preventDefault();
                            const prior = list.slice();
                            [list[index], list[index + offset]] = [list[index + offset], list[index]];
                            draw([index + offset, offset]);
                            if (!await saveConfig('OrderedViews', list.map(libraryId))) { list.splice(0, list.length, ...prior); draw(); }
                        });
                        // The client's own list of home folders above has buttons named like these.
                        node.setAttribute('aria-label', `${label}：${view.Name}（账号里的顺序）`);
                        node.disabled = index + offset < 0 || index + offset >= list.length;
                        return node;
                    };
                    summary.append(text, move('上移', -1), move('下移', 1));
                    if (rows.childElementCount) { summary.insertAdjacentHTML('beforeend', glyph('next', 17)); fold.append(summary, rows); }
                    else { fold.append(summary); summary.addEventListener('click', event => event.preventDefault()); }
                    fold.dataset.library = id;
                    fold.open = opened.has(id);
                    fold.addEventListener('toggle', () => opened[fold.open ? 'add' : 'delete'](id));
                    return fold;
                })), {moved: focus && libraryId(list[focus[0]])});
                if (focus) {
                    const moves = made.rows.children[focus[0]].querySelectorAll('.tgs-library-move'), target = moves[focus[1] < 0 ? 0 : 1];
                    (target.disabled ? moves[focus[1] < 0 ? 1 : 0] : target).focus();
                }
            };
            draw();
            return {node: made.node};
        };
        const home = () => [
            group('看过的作品', [
                switched('home', onConfig('HidePlayedInLatest', true), '不出现在「最新入库」里', ''),
                switched('home', onConfig('HidePlayedInMoreLikeThis', false), '不出现在「相似作品」里', ''),
                switched('home', onConfig('HidePlayedInSuggestions', false), '不出现在「推荐」里', '')
            ], '跟着账号走，在其他设备上也一样。'),
            libraryCard(),
            group('主题曲', [switched('home', onDevice('repeatThemes'), '循环播放主题曲', '打开「播放主题曲」后，在详情页停留时一直重复。')])
        ];

        // ---- 播放
        const bitrate = (network, media, title, help) => {
            const list = quality?.[`get${media}QualityOptions`], rate = own && typeof device.maxStreamingBitrate === 'function' && typeof device.enableAutomaticBitrateDetection === 'function';
            if (!list || !rate) return null;
            const automatic = () => device.enableAutomaticBitrateDetection(network, media);
            const options = list({currentMaxBitrate: device.maxStreamingBitrate(network, media), isAutomaticBitrateEnabled: automatic(), enableAuto: true})
                .map(option => ({value: option.bitrate || 0, title: option.bitrate ? option.name : '自动（按网速）'})).sort((a, b) => !a.value ? -1 : !b.value ? 1 : 0);
            const limit = device.maxStreamingBitrate(network, media);
            if (!automatic() && !options.some(option => option.value == limit)) options.push({value: limit, title: `${Math.round(limit / 1e5) / 10} Mbps`});
            return chosen('playback', {key: `bitrate.${network}.${media}`, read: () => automatic() ? 0 : device.maxStreamingBitrate(network, media), write: next => {
                if (next) device.maxStreamingBitrate(network, media, next);
                device.enableAutomaticBitrateDetection(network, media, !next);
                notify('已保存；下一个视频起生效。');
                return true;
            }}, options, title, help, {words: '画质 清晰度 码率 质量 bitrate 转码'});
        };
        const playback = () => {
            const mobile = Boolean(connection?.supportsConnectionTypeDetection?.());
            // uosc and the phones' players draw their own; the next episode is uosc's too.
            const webControls = window.jmpInfo?.settings?.mpv?.enableUosc === false;
            const uosc = !webControls && typeof window.api?.player?.setPlaylistDetails === 'function';
            return [
                group('接着播', [
                    switched('playback', onConfig('EnableNextEpisodeAutoPlay', true), '自动播放下一集', '', '连播'),
                    chosen('playback', onConfig('IntroSkipMode', 'ShowButton'), [{value: 'ShowButton', title: '显示跳过按钮'}, {value: 'AutoSkip', title: '自动跳过'}, {value: 'None', title: '不跳过'}],
                        '片头', '服务器识别出片头时可用，需要服务器有 Emby Premiere。', {words: '跳过片头 intro op'}),
                    chosen('playback', onConfig('ResumeRewindSeconds', 0), durations([0, 5, 10, 15, 20]), '继续观看时退回', '从上次停下的位置往前退一点，方便接上剧情。'),
                    switched('playback', onAccount('enableStillWatching'), '长时间没有操作时停止播放', window.api?.system?.isMacos === true ? '连续播放四个小时、中间没有按过键，也没有点过，就当作没人在看，自动停下。' : '连续播放四个小时、中间一次操作也没有，就当作没人在看，自动停下。', '您还在看吗 询问'),
                    switched('playback', onDevice('enableCinemaMode'), '正片前播放预告和片头', '服务器装有影院片头时生效。', 'cinema intros 影院模式'),
                    (webControls || uosc) && switched('playback', onAccount('enableNextVideoInfoOverlay'), '片尾显示下一集预告', '最后十秒显示下一集的画面和标题，可以马上看，也可以留在片尾。'),
                    webControls && switched('playback', onAccount('enableRatingInfoOnPlaybackStart'), '开始播放时显示分级', '')
                ]),
                group('清晰度上限', [
                    bitrate('lan', 'Video', '家里的视频', '超过上限的视频由服务器转码后再播放。'),
                    bitrate('wan', 'Video', '外网的视频', '人在外面、经互联网连回服务器时用。'),
                    mobile && bitrate('cellular', 'Video', '移动网络的视频', ''),
                    bitrate('wan', 'Audio', '外网的音乐', ''),
                    mobile && bitrate('cellular', 'Audio', '移动网络的音乐', ''),
                    switched('playback', onDevice('allowDirectStreamLiveTV'), '电视直播不转码', '直接播放电视信号；放不出来时关掉它。', 'live tv')
                ], '只影响这台设备。'),
                group('快进与快退', [
                    chosen('playback', onAccount('skipForwardLength'), [5, 10, 15, 20, 25, 30].map(number => ({value: number * 1000, title: seconds(number)})), '快进', '遥控器、系统媒体键和网页控制条一次跳多远。键盘按键在「快捷键」里改。', {words: '步长 跳转'}),
                    chosen('playback', onAccount('skipBackLength'), [5, 10, 15, 20, 25, 30].map(number => ({value: number * 1000, title: seconds(number)})), '快退', '', {words: '步长 跳转'})
                ]),
                group('音乐与照片', [
                    chosen('playback', onAccount('nowPlayingAudioBackgroundStyle'), [{value: 'blur', title: '模糊的封面'}, {value: 'backdrop', title: '艺术家大图'}], '播放音乐时的背景', ''),
                    chosen('playback', onDevice('slideshowIntervalMs'), [5, 10, 15, 20, 25, 30].map(number => ({value: number * 1000, title: seconds(number)})), '照片放映的间隔', '', {words: '幻灯片'})
                ])
            ];
        };

        // ---- 音频与字幕：语言
        const languages = (section, field, title, help) => {
            // The server knows a language by two letters; older accounts hold three.
            const known = new Map();
            for (const culture of cultures || []) {
                const code = culture.TwoLetterISOLanguageName;
                if (code && !known.has(code)) known.set(code, {code, name: languageName(code, culture.DisplayName || culture.Name), three: [culture.ThreeLetterISOLanguageName, ...(culture.ThreeLetterISOLanguageNames || [])]});
            }
            const named = code => known.get(code)?.name || [...known.values()].find(entry => entry.three.includes(code))?.name || languageName(code);
            let list = String(config[field] || '').split(',').filter(Boolean);
            const node = element('div', 'tgs-languages'), chips = element('div', 'tgs-language-chips'), add = element('select', 'tgs-control');
            add.setAttribute('aria-label', `添加${title}`);
            const store = async next => {
                const prior = list;
                list = next; draw();
                if (!await saveConfig(field, next.join(','))) { list = prior; draw(); }
            };
            const draw = () => {
                chips.hidden = !list.length;
                flow(chips, chip => chip.dataset.code, () => chips.replaceChildren(...list.map((code, index) => {
                    const chip = element('span', 'tgs-language-chip', named(code));
                    chip.dataset.code = code;
                    const tail = element('b');
                    if (index) {
                        const forward = button('‹', '', () => { const next = list.slice(); next.splice(index - 1, 2, code, list[index - 1]); store(next); });
                        forward.title = '前移'; forward.setAttribute('aria-label', `前移：${named(code)}`);
                        tail.appendChild(forward);
                    }
                    const drop = button('×', '', () => store(list.filter(other => other !== code)));
                    drop.title = '去掉'; drop.setAttribute('aria-label', `去掉：${named(code)}`);
                    tail.appendChild(drop);
                    chip.appendChild(tail);
                    return chip;
                })));
                const left = [...known.values()].filter(entry => !list.includes(entry.code));
                const common = COMMON_LANGUAGES.map(code => left.find(entry => entry.code === code)).filter(Boolean);
                const option = entry => { const item = element('option', '', entry.name); item.value = entry.code; return item; };
                const label = element('option', '', list.length ? '再加一种语言…' : '不限语言，点这里选择…');
                label.value = '';
                const groups = [['常用', common], ['全部', left.filter(entry => !common.includes(entry)).sort((a, b) => a.name.localeCompare(b.name, 'zh-CN'))]].map(([name, entries]) => {
                    const part = element('optgroup'); part.label = name; part.append(...entries.map(option)); return part;
                });
                add.replaceChildren(label, ...groups);
                add.value = '';
                add.disabled = !known.size;
            };
            add.addEventListener('change', () => { if (add.value) store([...list, add.value]); });
            node.append(chips, add);
            draw();
            return row({setting: `${section}.${field}`, title, help, control: node, wide: true, words: '语言 language 首选'});
        };
        const forget = (section, what, name) => {
            const node = element('div', 'tgs-actions');
            node.appendChild(button('清除记录', 'tgs-action', async event => {
                if (!await confirm(`清除记住的${name}？`, `以后播放看过的作品时，重新按上面的规则选${name}。`, '清除')) return;
                event.target.disabled = true;
                try { await api.clearUserTrackSelections(personId, what); notify(`已清除记住的${name}。`); }
                catch (error) { failed(error); }
                event.target.disabled = false;
            }));
            return row({setting: `${section}.clear`, title: `清除记住的${name}`, help: '', control: node});
        };
        const note = '跟着账号走，在其他设备上也一样。';
        const audio = () => [group('选哪条音轨', [
            languages('audio', 'AudioLanguagePreference', '音轨语言', '按先后顺序找，都没有时用文件的默认音轨。'),
            switched('audio', onConfig('PlayDefaultAudioTrack', true), '总是用文件的默认音轨', '打开后不看上面的语言。'),
            switched('audio', onConfig('RememberAudioSelections', true), '记住每部作品选过的音轨', ''),
            typeof api.clearUserTrackSelections === 'function' && forget('audio', 'audio', '音轨')
        ], note, true)];
        const subtitles = () => {
            const modes = SUBTITLE_MODES.filter(([, , , version]) => !version || least(version));
            const said = mode => modes.find(([code]) => code === mode)?.[2] || '';
            const mode = onConfig('SubtitleMode', 'Default');
            const when = chosen('subtitles', mode, modes.map(([code, title]) => ({value: code, title})), '什么时候显示字幕', said(mode.read()) || ' ',
                {words: modes.map(entry => entry[1]).join(' '), changed: next => { when.querySelector('.tgs-help').textContent = said(next); }});
            return [group('选哪条字幕', [
                when,
                languages('subtitles', 'SubtitleLanguagePreference', '字幕语言', '按先后顺序找。'),
                switched('subtitles', onConfig('RememberSubtitleSelections', true), '记住每部作品选过的字幕', ''),
                typeof api.clearUserTrackSelections === 'function' && forget('subtitles', 'subtitles', '字幕')
            ], note, true)];
        };

        // ---- 账号
        const readUser = async () => { user = await api.getUser(personId, false); user.Configuration = Object.assign(config, user.Configuration); };
        // Emby takes PNG and JPEG only; any picture the system can open becomes a square JPEG.
        const squarePicture = async file => {
            const picture = await createImageBitmap(file), side = Math.min(picture.width, picture.height), size = Math.min(800, side);
            const canvas = element('canvas');
            canvas.width = canvas.height = size;
            const context = canvas.getContext('2d');
            context.fillStyle = '#191E28';
            context.fillRect(0, 0, size, size);
            context.drawImage(picture, (picture.width - side) / 2, (picture.height - side) / 2, side, side, 0, 0, size, size);
            picture.close();
            const blob = await new Promise((resolve, reject) => canvas.toBlob(made => made ? resolve(made) : reject(new Error('no picture')), 'image/jpeg', .92));
            return new File([blob], 'avatar.jpeg', {type: 'image/jpeg'});
        };
        const personCard = () => {
            const made = card(''), node = element('div', 'tgs-person'), face = element('div', 'tgs-person-face'), text = element('div', 'tgs-person-text');
            face.innerHTML = glyph('person', 44);
            if (user.PrimaryImageTag) {
                const picture = element('img');
                picture.alt = '';
                picture.addEventListener('load', () => face.replaceChildren(picture));
                picture.src = api.getUserImageUrl(user.Id, {height: 240, tag: user.PrimaryImageTag, type: 'Primary'});
            }
            text.append(element('div', 'tgs-person-name', user.Name), element('p', '', [user.Policy?.IsAdministrator && '管理员', api.serverName?.() || api.serverInfo?.()?.Name].filter(Boolean).join(' · ')));
            if (mayChange) {
                const pick = element('input'), actions = element('div', 'tgs-actions');
                pick.type = 'file'; pick.accept = 'image/*'; pick.hidden = true;
                const change = button(user.PrimaryImageTag ? '更换头像' : '上传头像', 'tgs-action', () => pick.click());
                pick.addEventListener('change', async () => {
                    const file = pick.files?.[0];
                    if (!file) return;
                    change.disabled = true;
                    let square;
                    try { square = await squarePicture(file); }
                    catch (error) { change.disabled = false; notify('这个文件不是能打开的图片。', 5000); return; }
                    try { await api.uploadUserImage(personId, 'Primary', square); await readUser(); refill('account'); notify('头像已更新。'); }
                    catch (error) { change.disabled = false; failed(error); }
                    pick.value = '';
                });
                actions.append(change, pick);
                if (user.PrimaryImageTag) actions.appendChild(button('移除头像', 'tgs-action', async event => {
                    if (!await confirm('移除头像？', '', '移除')) return;
                    event.target.disabled = true;
                    try { await api.deleteUserImage(personId, 'primary'); await readUser(); refill('account'); notify('头像已移除。'); }
                    catch (error) { event.target.disabled = false; failed(error); }
                }));
                text.appendChild(actions);
            }
            node.append(face, text);
            made.rows.appendChild(node);
            return {node: made.node};
        };
        const form = (fields, label, submit) => {
            const node = element('form', 'tgs-form'), inputs = fields.map(field => {
                const line = element('label', '', field.label), input = element('input', 'tgs-control');
                Object.assign(input, {type: field.type || 'password', autocomplete: field.autocomplete || 'new-password', required: Boolean(field.required), value: field.value || ''});
                if (field.digits) Object.assign(input, {maxLength: field.digits, inputMode: 'numeric'});
                line.appendChild(input);
                node.appendChild(line);
                return input;
            });
            const send = element('button', 'tgs-action', label), actions = element('div', 'tgs-actions');
            send.type = 'submit';
            actions.appendChild(send);
            node.appendChild(actions);
            node.addEventListener('submit', async event => {
                event.preventDefault();
                send.disabled = true;
                try { await submit(inputs.map(input => input.value), inputs); } finally { send.disabled = false; }
            });
            return node;
        };
        const passwordRow = () => {
            const asksCurrent = user.HasConfiguredPassword && !least('4.8.0.38'), must = Boolean(user.Policy?.IsAdministrator) && least('4.8.0.38');
            const fields = [...(asksCurrent ? [{label: '当前密码', autocomplete: 'current-password'}] : []), {label: '新密码', required: must}, {label: '再输一遍新密码', required: must}];
            const node = form(fields, '保存密码', async (values, inputs) => {
                const [again, next] = [values.pop(), values.pop()], current = values.pop() || '';
                if (next !== again) { notify('两次输入的新密码不一样。', 5000); inputs[inputs.length - 1].focus(); return; }
                if (!next && !await confirm('把密码清空？', '清空后，知道用户名的人不用密码就能登录。', '清空密码')) return;
                try { await api.updateUserPassword(personId, current, next); }
                catch (error) { notify(asksCurrent ? '密码没有改成，请检查当前密码。' : '密码没有改成，请稍后再试。', 6000); return; }
                await optional(readUser());
                refill('account');
                notify('密码已更新。');
            });
            return row({setting: 'account.password', title: user.HasConfiguredPassword ? '修改密码' : '设置密码', help: must ? '管理员账号不能没有密码。' : '', control: node, wide: true, words: 'password'});
        };
        const pinRow = () => user.HasConfiguredPassword && least('4.8.0.48') && typeof api.updateProfilePin === 'function' && row({setting: 'account.pin',
            title: '个人 PIN', help: '四位数字。设了以后，在这个客户端里换到这个账号要先输它；留空就是不用。', wide: true, words: 'pin 数字密码',
            control: form([{label: 'PIN', value: config.ProfilePin, digits: 4, autocomplete: 'off'}], '保存 PIN', async ([pin], [input]) => {
                if (pin && !/^\d{4}$/.test(pin)) { notify('PIN 要正好四位数字。', 5000); input.focus(); return; }
                try { await api.updateProfilePin(personId, pin); config.ProfilePin = pin || null; notify(pin ? 'PIN 已保存。' : 'PIN 已去掉。'); }
                catch (error) { failed(error); }
            })});
        const accountPage = () => {
            const startup = onDevice('autoLogin'), server = api.serverId();
            const leaveServer = element('div', 'tgs-actions');
            leaveServer.appendChild(button('退出登录', 'tgs-action is-danger', async () => {
                if (!await confirm('退出登录？', `这台设备不再记住「${user.Name}」，下次要重新登录。`, '退出登录')) return;
                router.logout(api);
            }));
            return [
                personCard(),
                group('启动与登录', [
                    startup && connections && chosen('account', startup, [{value: 'lastuser', title: '记住上次的账号'},
                        ...(signedInUsers || []).map(person => ({value: `${server}|${person.Id}`, title: `总是用「${person.Name}」`})), {value: 'showlogin', title: '每次都选择账号'}],
                    '打开客户端时', '只影响这台设备。', {words: '自动登录 启动'}),
                    own && typeof router?.logout === 'function' && row({setting: 'account.logout', title: '退出登录', help: '换成别的账号，也从这里退出再登录。', control: leaveServer, words: '注销 切换用户 登出'})
                ]),
                mayChange && group('密码', [passwordRow(), pinRow()])
            ];
        };

        // ---- 通知
        let entries = null, eventTypes = null, services = null, editing = null, notificationsFailed = false, reading = false;
        const getServer = (path, query) => api.getJSON(api.getUrl(path, {UserId: personId, ...query}));
        const readNotifications = async () => {
            notificationsFailed = false;
            reading = true;
            try {
                [entries, eventTypes] = await Promise.all([getServer('Notifications/Services/Configured'), api.getNotificationTypes({userId: personId})]);
                entries = Array.isArray(entries) ? entries : []; eventTypes = Array.isArray(eventTypes) ? eventTypes : [];
            } catch (error) { if (signal?.aborted) return; console.warn('Tigerest Theater: unable to read the notifications', error); notificationsFailed = true; }
            reading = false;
            if (!signal?.aborted) refill('notifications');
        };
        // The form of a kind of notification is the plugin's own: a module that
        // fills an element and reads it back.
        const editEntry = async (entry, isNew) => {
            try {
                if (entry.PluginId && plugins?.loadServerPluginTranslations) await optional(plugins.loadServerPluginTranslations(api, entry.PluginId));
                const Form = await new Promise((resolve, reject) => window.require([plugins.getConfigurationResourceUrl(entry.SetupModuleUrl)], resolve, reject));
                const plugin = Form.setFormValues ? Form : new Form({apiClient: api}), host = element('div', 'tgs-foreign');
                // The elements such a form is written with.
                await Promise.all(['input', 'select', 'checkbox', 'toggle', 'button', 'textarea'].map(name => optional(load(`./modules/emby-elements/emby-${name}/emby-${name}.js`))));
                await plugin.loadTemplate(host);
                const [people, libraries, devices] = await Promise.all([
                    manager ? optional(api.getUsersQueryResult({SortBy: 'SortName', SortOrder: 'Ascending', EnableImages: false})) : null,
                    optional(api.getVirtualFolders({SortBy: 'SortName', SortOrder: 'Ascending', EnableImages: false})),
                    least('4.8.0.45') ? optional(api.getDevices({})) : null]);
                if (signal?.aborted) return;
                editing = {entry, isNew, plugin, host, events: new Set(entry.EventIds || []), people: people?.Items, libraries: libraries?.Items, devices: devices?.Items,
                    picked: {UserIds: new Set(entry.UserIds || []), LibraryIds: new Set(entry.LibraryIds || []), DeviceIds: new Set(entry.DeviceIds || [])}, grouped: Boolean(entry.GroupItems)};
                refill('notifications');
                plugin.setFormValues(host, entry);
                host.closest('.tgs-content')?.scrollTo(0, 0);
            } catch (error) { console.warn('Tigerest Theater: unable to open the notification', error); notify('打不开这种通知的设置，请检查服务器上对应的插件。', 6000); }
        };
        const endEditing = () => { try { editing?.plugin.destroy?.(); } catch (error) { /* the plugin's own */ } editing = null; };
        const tick = (label, checked, changed) => {
            const node = element('label', 'tgs-tick'), input = element('input');
            input.type = 'checkbox'; input.checked = checked;
            input.addEventListener('change', () => changed(input.checked));
            node.append(input, element('span', '', label));
            return node;
        };
        const editor = () => {
            const {entry, isNew, plugin, host, events, picked} = editing, node = element('div', 'tgs-editor');
            const read = () => {
                const next = {...entry};
                plugin.setObjectValues(host, next);
                return Object.assign(next, {GroupItems: editing.grouped, EventIds: [...events], UserIds: [...picked.UserIds], LibraryIds: [...picked.LibraryIds], DeviceIds: [...picked.DeviceIds]});
            };
            const head = element('div', 'tgs-editor-title');
            head.append(button('返回列表', 'tgs-quiet', () => { endEditing(); refill('notifications'); }), element('h3', '', entry.ServiceName || entry.FriendlyName || '通知'));
            const where = card('发到哪里');
            where.rows.appendChild(host);
            const what = card('什么时候通知');
            for (const category of eventTypes) {
                const part = element('div'), list = element('div', 'tgs-events');
                for (const event of category.Events || []) list.appendChild(tick(event.Name, events.has(event.Id), on => events[on ? 'add' : 'delete'](event.Id)));
                part.append(element('div', 'tgs-events-title', category.Name), list);
                if (category.Id === 'library' && least('4.8.4')) list.appendChild(tick('同一部剧或专辑合并成一条', editing.grouped, on => { editing.grouped = on; }));
                what.rows.appendChild(part);
            }
            node.append(head, where.node, what.node);
            const limits = [['只通知这些用户的活动', editing.people, 'UserIds', person => person.Id], ['只通知这些媒体库', editing.libraries, 'LibraryIds', folder => folder.Guid || folder.Id], ['只通知这些设备', editing.devices, 'DeviceIds', device => device.Id]]
                .filter(([, items]) => items?.length);
            if (limits.length) {
                const only = card('范围', '一个都不勾，就是不限制。');
                for (const [title, items, field, id] of limits) {
                    const part = element('div'), list = element('div', 'tgs-events');
                    for (const item of items) list.appendChild(tick(item.Name, picked[field].has(id(item)), on => picked[field][on ? 'add' : 'delete'](id(item))));
                    part.append(element('div', 'tgs-events-title', title), list);
                    only.rows.appendChild(part);
                }
                node.appendChild(only.node);
            }
            const actions = element('div', 'tgs-actions');
            const working = async (target, work) => { target.disabled = true; try { await work(); } catch (error) { console.warn('Tigerest Theater: notification', error); notify('服务器没有接受，请检查上面填的内容。', 6000); } target.disabled = false; };
            actions.append(button(isNew ? '添加' : '保存', 'tgs-action is-primary', event => working(event.target, async () => {
                await api.saveUserNotification(read()); endEditing(); notify('已保存。'); await readNotifications();
            })), button('发一条测试通知', 'tgs-action', event => working(event.target, async () => { await api.sendTestUserNotification(read()); notify('测试通知已发出。'); })));
            node.appendChild(actions);
            return node;
        };
        const notifications = () => {
            if (editing) return [{node: editor()}];
            if (notificationsFailed) {
                const node = element('div', 'tgs-callout', '没有读到通知设置。'), actions = element('div', 'tgs-actions');
                actions.appendChild(button('重新读取', 'tgs-action', readNotifications));
                node.appendChild(actions);
                return [{node}];
            }
            if (!entries) return [{node: element('div', 'tgs-callout', '正在读取通知…')}];
            const made = card('已添加的通知'), actions = element('div', 'tgs-actions');
            for (const entry of entries) {
                const node = element('div', 'tgs-entry'), text = element('div');
                const about = eventTypes.filter(category => (category.Events || []).some(event => entry.EventIds?.includes(event.Id))).map(category => category.Name).join('、');
                text.append(element('div', 'tgs-entry-name', entry.FriendlyName || entry.ServiceName), element('div', 'tgs-help', [entry.FriendlyName && entry.ServiceName, about].filter(Boolean).join(' · ')));
                node.append(text, button('编辑', 'tgs-quiet', () => editEntry(entry, false)), button('删除', 'tgs-quiet', async event => {
                    if (!await confirm(`删除「${entry.FriendlyName || entry.ServiceName}」？`, '以后不再往这里发通知。', '删除')) return;
                    event.target.disabled = true;
                    try { await api.deleteUserNotifications([entry]); notify('已删除。'); } catch (error) { failed(error); }
                    await readNotifications();
                }));
                made.rows.appendChild(node);
            }
            const choose = element('div', 'tgs-actions');
            actions.appendChild(button('添加通知', 'tgs-action', async event => {
                event.target.disabled = true;
                try { services ||= await getServer('Notifications/Services'); } catch (error) { failed(error); }
                event.target.disabled = false;
                if (!services) return;
                choose.replaceChildren(...services.map(service => button(service.Name, 'tgs-action', async () => {
                    try { await editEntry(await getServer('Notifications/Services/Defaults', {NotifierKey: service.Id}), true); } catch (error) { failed(error); }
                })));
                if (!services.length) choose.replaceChildren(element('div', 'tgs-help', manager ? '服务器上没有能发通知的插件，可以用浏览器打开 Emby 的管理后台安装。' : '服务器上没有能发通知的插件，请联系管理员。'));
            }));
            const empty = element('div', 'tgs-callout', '还没有通知。添加以后，入库、播放、登录等消息会发到你选的地方，例如邮件、Telegram 或网络钩子。');
            return [{node: entries.length ? made.node : empty}, {node: actions}, {node: choose}];
        };

        const pages = {appearance, home, playback, audio, subtitles, account: accountPage, notifications};
        const go = path => () => router.show(path);
        // This client has no server administration of its own, and Emby leaves
        // out the routes it cannot open: nothing is offered that leads nowhere.
        const reachable = path => Boolean(path && router?.show && router.getRouteInfo?.(path[0] === '/' ? path : '/' + path));
        const links = [
            ...(Array.isArray(pluginPages) ? pluginPages : []).filter(page => !plugins?.allowPluginPages || plugins.allowPluginPages(page.PluginId)).map(page => {
                const path = page.Href || plugins?.getConfigurationPageUrl?.(page.Name);
                return reachable(path) && {glyph: 'plugin', title: page.DisplayName || page.Name, subtitle: '服务器插件自己的页面', open: go(`${path}${path.includes('?') ? '&' : '?'}userId=${encodeURIComponent(personId)}`)};
            }).filter(Boolean),
            ...(own && manager && reachable(router?.getRouteUrl?.('manageserver')) ? [{glyph: 'server', title: '管理 Emby 服务器', subtitle: 'Emby 自己的管理后台', open: go(router.getRouteUrl('manageserver'))}] : [])
        ];
        return {
            person: own ? '' : user.Name, links,
            cards: section => (pages[section]?.() || []).filter(Boolean),
            // Its page is open: what only that page needs is read now.
            shown: section => { if (section === 'notifications' && !entries && !reading) readNotifications(); },
            dispose() {
                endEditing();
                // The window is still to be seen as it goes.
                if (window.TigerestMotion) TigerestMotion.afterwards(() => style.remove());
                else style.remove();
            }
        };
    }

    window.TigerestEmbySettings = Object.freeze({
        // Only over Emby's own web client, with someone signed in.
        supports: api => Boolean(window.Emby?.importModule && !window.TigerestServer?.isJellyfin?.() && api?.getCurrentUserId?.() && api.updatePartialUserConfiguration),
        // Another person's window holds only what belongs to the account.
        categories: () => CATEGORIES,
        open
    });
})();

// A made-up library with every kind of thing the two pages show.
const TICKS = 1e7, minutes = value => value * 60 * TICKS;
const NAMES = ['启程的早晨', '河边的旧磨坊', '没有寄出的信', '山的那一边', '雨停之前', '会说谎的地图', '第一场雪', '守塔人', '借来的灯', '沉默的镇子', '两个人的晚饭', '桥', '远处的钟声', '走失的羊', '春天的路标', '渡口',
    '旧日的朋友', '一百级台阶', '风从北方来', '夜里的面包房', '不回头的人', '海雾', '最后一张车票', '麦田', '再见，磨坊', '长夜', '黎明以前', '回到家的那天'];
const TEXTS = ['师徒二人离开村子，沿着河往北走。路过磨坊时，他们遇见了一个等信等了十年的老人。', '下雨的一天，谁也没有出门。她把地图铺在桌上，一条路一条路地讲给他听。', '镇上的钟停了。大家都说没关系，只有守塔人每天晚上仍旧爬上去看一眼。',
    '他们终于翻过了山，山的那一边和这一边没有什么不同，只是风更大一些。'];
const image = id => ({ImageTags: {Primary: 'p-' + id}, PrimaryImageAspectRatio: 1.7777777777777777});
const people = [['旅人', 'Actor', '林见'], ['徒弟', 'Actor', '苏小满'], ['守塔人', 'Actor', '顾长风'], ['', 'Director', '周野'], ['', 'Writer', '江北'], ['', 'Composer', '何川']]
    .map(([Role, Type, Name], at) => ({Id: 'person-' + at, Name, Role, Type, ...(at < 4 ? {PrimaryImageTag: 'pp-' + at} : {})}));
const genres = [{Id: 'g1', Name: '奇幻'}, {Id: 'g2', Name: '冒险'}, {Id: 'g3', Name: '剧情'}], studios = [{Id: 's1', Name: '北窗动画'}];

function episode(series, season, number, data = {}, more = {}) {
    const id = `${season.Id}-e${number}`;
    return {Id: id, Type: 'Episode', MediaType: 'Video', Name: NAMES[(number - 1) % NAMES.length], IndexNumber: number, ParentIndexNumber: season.IndexNumber, SeriesId: series.Id, SeriesName: series.Name, SeasonId: season.Id, SeasonName: season.Name,
        ServerId: 'fixture', RunTimeTicks: minutes(24), PremiereDate: new Date(Date.UTC(2023, 8, 29 + (number - 1) * 7, 15)).toISOString(), Overview: TEXTS[number % TEXTS.length], SeriesPrimaryImageTag: series.ImageTags?.Primary,
        ...(series.BackdropImageTags?.length ? {ParentBackdropItemId: series.Id, ParentBackdropImageTags: series.BackdropImageTags} : {}), CanDownload: true, SupportsResume: true, ...image(id),
        UserData: {Played: false, PlaybackPositionTicks: 0, IsFavorite: false, ...data}, ...more};
}
const season = (series, number, name, more = {}) => ({Id: `${series.Id}-s${number}`, Type: 'Season', Name: name, IndexNumber: number, SeriesId: series.Id, SeriesName: series.Name, ServerId: 'fixture', ProductionYear: 2023 + Math.max(0, number - 1),
    ImageTags: {Primary: `p-${series.Id}-s${number}`}, SeriesPrimaryImageTag: series.ImageTags?.Primary, ...(series.BackdropImageTags?.length ? {ParentBackdropItemId: series.Id, ParentBackdropImageTags: series.BackdropImageTags} : {}),
    CanDownload: false, UserData: {Played: false, UnplayedItemCount: 0}, ...more});
const series = (id, name, more = {}) => ({Id: id, Type: 'Series', IsFolder: true, Name: name, ServerId: 'fixture', ProductionYear: 2023, EndDate: '2024-03-22T00:00:00Z', Status: 'Ended', CommunityRating: 8.52, OfficialRating: 'TV-14', ChildCount: 2,
    ProviderIds: {Tmdb: '900001'}, GenreItems: genres, Studios: studios, TagItems: [{Id: 't1', Name: '旅行'}, {Id: 't2', Name: '治愈'}], People: people, ImageTags: {Primary: 'p-' + id, Logo: 'l-' + id}, BackdropImageTags: ['b-' + id],
    Overview: '勇者的故事结束以后，魔法使带着新收的徒弟再次上路。<br>她们沿着旧日的足迹往北走，去找一个能和故人说话的地方。', CanDownload: false, RemoteTrailers: [{Url: 'https://example.invalid/t'}],
    UserData: {Played: false, IsFavorite: true, UnplayedItemCount: 25}, ...more});

const audio = (Index, Language, DisplayTitle, more = {}) => ({Type: 'Audio', Index, Language, DisplayTitle, Codec: 'flac', Channels: 2, ChannelLayout: 'stereo', SampleRate: 48000, BitDepth: 24, IsDefault: Index === 1, ...more});
const text = (Index, Language, DisplayTitle, more = {}) => ({Type: 'Subtitle', Index, Language, DisplayTitle, Codec: 'ass', IsDefault: Index === 3, IsForced: false, IsExternal: false, ...more});
const source = (Id, more = {}) => ({Id, Name: '1080p BluRay', Container: 'mkv', Size: 1503238553, Path: '/media/fixture/' + Id + '.mkv', RunTimeTicks: minutes(24), DefaultAudioStreamIndex: 1, DefaultSubtitleStreamIndex: 3,
    MediaStreams: [{Type: 'Video', Index: 0, DisplayTitle: '1080p HEVC', Codec: 'hevc', Profile: 'Main 10', Level: 120, Width: 1920, Height: 1080, AspectRatio: '16:9', AverageFrameRate: 23.976, BitRate: 7800000, BitDepth: 10, VideoRange: 'SDR', PixelFormat: 'yuv420p10le'},
        audio(1, 'jpn', '日语 FLAC stereo (默认)'), audio(2, 'chi', '中文 AAC stereo', {Codec: 'aac', Title: '国语配音', BitDepth: 0}), text(3, 'chi', '简体中文 (默认 ASS)'), text(4, 'chi', '繁体中文 (ASS)'), text(5, 'jpn', '日语 (ASS)', {IsExternal: true, Path: '/media/fixture/' + Id + '.ja.ass'})],
    Chapters: [0, 1.5, 11, 13, 22.5].map((at, index) => ({StartPositionTicks: minutes(at), Name: ['序幕', '片头', '上半', '下半', '片尾'][index], ImageTag: 'c-' + index, ChapterIndex: index, MarkerType: 'Chapter'})), ...more});

module.exports = function library() {
    const show = series('show', '远山来信', {OriginalTitle: '遠い山からの手紙'}), one = season(show, 1, '第 1 季', {UserData: {Played: false, UnplayedItemCount: 25}}), two = season(show, 2, '第 2 季', {UserData: {Played: false, UnplayedItemCount: 6}}), extra = season(show, 0, '特别篇', {UserData: {Played: false, UnplayedItemCount: 3}});
    const first = Array.from({length: 28}, (_, at) => episode(show, one, at + 1, at < 3 ? {Played: true, LastPlayedDate: '2026-12-20T12:00:00Z'} : at === 3 ? {PlaybackPositionTicks: 642 * TICKS, PlayedPercentage: 44.6, LastPlayedDate: '2026-12-21T12:00:00Z'} : {}));
    const second = Array.from({length: 12}, (_, at) => episode(show, two, at + 1, {}, {Name: at < 6 ? '北境 · ' + NAMES[at] : '第 ' + (at + 1) + ' 集', PremiereDate: new Date(Date.UTC(2026, 10, 12 + at * 7, 15)).toISOString(),
        ...(at < 6 ? {} : {LocationType: 'Virtual', ImageTags: {}, Overview: '', RunTimeTicks: 0, CanDownload: false})}));
    second[5] = {...second[5], LocationType: 'Virtual', ImageTags: {}, RunTimeTicks: 0, CanDownload: false};
    const specials = [episode(show, extra, 1, {Played: true}, {Name: '总集篇', RunTimeTicks: minutes(48)}), episode(show, extra, 2, {}, {IndexNumberEnd: 3, Name: '两篇小故事'}), episode(show, extra, 4, {}, {IndexNumber: null, Name: '片场的一天', RunTimeTicks: minutes(6.5)})];

    const film = {...series('film', '海边的最后一班车', {OriginalTitle: 'The Last Bus by the Sea'}), Type: 'Movie', MediaType: 'Video', IsFolder: false, SupportsResume: true, CanDownload: true, ProductionYear: 2025, EndDate: undefined, Status: undefined, ChildCount: undefined, RunTimeTicks: minutes(112), CriticRating: 91,
        ProviderIds: {Tmdb: '900002'}, OfficialRating: 'PG-12', Taglines: ['末班车从来不等人。'], Overview: '小镇的末班车就要停运了。开了三十年车的司机决定，最后一趟要把每一站都停一遍。', UserData: {Played: false, PlaybackPositionTicks: 2905 * TICKS, PlayedPercentage: 43.2, IsFavorite: false}, PartCount: 2};
    const wide = source('film-4k', {Name: '4K HDR', RunTimeTicks: minutes(112), Size: 32212254720, PartCount: 2}), small = source('film-1080', {Name: '1080p WEB-DL', RunTimeTicks: minutes(112), DefaultSubtitleStreamIndex: undefined});
    wide.MediaStreams = [{...wide.MediaStreams[0], DisplayTitle: '4K HEVC HDR10', Width: 3840, Height: 1606, VideoRange: 'HDR 10', ColorPrimaries: 'bt2020', ColorTransfer: 'smpte2084'}, audio(1, 'jpn', '日语 TrueHD 7.1 (默认)', {Codec: 'truehd', Channels: 8, ChannelLayout: '7.1'}), text(3, 'chi', '简体中文 (PGS)', {Codec: 'pgssub'})];

    const plain = series('bare', '没有资料的旧录像', {ProductionYear: undefined, EndDate: undefined, Status: undefined, CommunityRating: undefined, OfficialRating: undefined, ChildCount: 1, ProviderIds: {}, GenreItems: [], Studios: [], TagItems: [], People: [], ImageTags: {}, BackdropImageTags: [], Overview: undefined, RemoteTrailers: [], UserData: {Played: false, IsFavorite: false}});
    const tape = season(plain, 1, '第 1 季', {ImageTags: {}, ProductionYear: undefined}), tapes = Array.from({length: 5}, (_, at) => episode(plain, tape, at + 1, {}, {Name: '第 ' + (at + 1) + ' 集', ImageTags: {}, Overview: undefined, PremiereDate: undefined}));

    const long = series('long', '在一个谁也不记得名字的边境小镇上，曾经的英雄开了一家只在下雨天营业的旧书店，而每一位客人都会留下一个没有结局的故事 第二幕', {OriginalTitle: 'The Used Bookstore at the Edge of the World That Opens Only on Rainy Days, and the Stories Nobody Ever Finished Telling: Act Two',
        Status: 'Continuing', EndDate: undefined, ChildCount: 1, GenreItems: ['超自然现象与日常', '黑暗奇幻', '历史架空', '群像剧'].map((Name, at) => ({Id: 'lg' + at, Name})), Studios: [{Id: 'ls', Name: 'Long Winding Road Animation Works & Pictures'}], Overview: TEXTS.join('').repeat(5), UserData: {Played: false, IsFavorite: false}});
    const shelf = season(long, 1, '第一季 雨天营业的旧书店与没有结局的故事'), stories = Array.from({length: 13}, (_, at) => episode(long, shelf, at + 1, at === 0 ? {PlaybackPositionTicks: 4000 * TICKS} : {}, {Name: at % 3 ? NAMES[at] : '下雨的第' + (at + 1) + '天，一位不肯说出名字的客人带来了一本被水泡过的日记，和一把早就生锈的钥匙', RunTimeTicks: minutes(at === 0 ? 94 : 24), Overview: TEXTS.join('').repeat(2)}));

    const poster = (id, Name, more = {}) => ({Id: id, Type: 'Series', Name, ServerId: 'fixture', ProductionYear: 2022, ImageTags: {Primary: 'p-' + id}, PrimaryImageAspectRatio: 2 / 3, UserData: {}, ...more});
    const alike = ['雪国的邮差', '夏日的灯塔', '会飞的图书馆', '星星修理店', '猫与旧船票', '云端牧场', '月光邮局', '北纬三十度'].map((name, at) => poster('alike-' + at, name, {ProductionYear: 2015 + at, UserData: at === 2 ? {Played: true} : at === 4 ? {UnplayedItemCount: 7} : {}}));
    const now = episode(show, one, 4).Id;
    return {
        items: [show, film, plain, long, ...alike],
        seasons: {show: [extra, one, two], bare: [tape], long: [shelf]},
        episodes: {[one.Id]: first, [two.Id]: second, [extra.Id]: specials, [tape.Id]: tapes, [shelf.Id]: stories},
        next: {show: now, bare: tapes[0].Id, long: stories[0].Id},
        sources: {...Object.fromEntries(first.map(row => [row.Id, [source(row.Id)]])), film: [wide, small], ...Object.fromEntries(tapes.map(row => [row.Id, [source(row.Id, {MediaStreams: [], Chapters: []})]]))},
        similar: {show: alike, film: alike.slice(0, 5)}, lists: {show: [poster('box', '远山系列', {Type: 'BoxSet', ProductionYear: undefined})]},
        extras: {film: [{Id: 'film-x', Type: 'Video', MediaType: 'Video', Name: '拍摄花絮', RunTimeTicks: minutes(18), ServerId: 'fixture', ...image('film-x'), UserData: {}}]},
        parts: {film: [{Id: 'film-2', Type: 'Video', MediaType: 'Video', Name: '海边的最后一班车 第二部分', RunTimeTicks: minutes(41), ServerId: 'fixture', ImageTags: {}, UserData: {}}]},
        upcoming: {}
    };
};
// What the client holds of the show on Bangumi, for the score with its source.
module.exports.works = () => ({format: 3, tv: {900001: {seasons: {1: [{subject: 501, episodes: null, match: 'exact'}], 2: [{subject: 502, episodes: null, match: 'exact'}]}}}, movie: {}, names: {},
    subjects: {501: {id: 501, name: '遠い山からの手紙', nameCn: '远山来信', platform: 'TV', date: '2023-09-29', eps: 28, score: 8.5, rank: 21, votes: 18234, studios: ['北窗动画'], tags: []}, 502: {id: 502, name: '遠い山からの手紙 第2期', nameCn: '远山来信 第二季', platform: 'TV', date: '2026-11-12', eps: 12, score: 8.1, rank: 88, votes: 2210, studios: ['北窗动画'], tags: []}}});

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const {open} = require('./fixtures/native-pages/work/harness.cjs');
const library = require('./fixtures/native-pages/work/library.cjs');

const of = (list, topic) => list.filter(one => one.topic === topic).map(one => one.data);
const last = (list, topic) => of(list, topic).at(-1);
// The page as the native side has it after all these messages.
function page(list, was = {}) {
    const at = {open: null, sections: {}, ...was};
    for (const {topic, data} of list) {
        const kind = topic.slice(5);
        if (kind === 'section') at.sections[data.section] = data;
        else if (kind !== 'change') at[kind] = data;
        else {
            if (data.set) at.open = {...at.open, ...data.set};
            if (data.count) at.episodes = {...at.episodes, count: data.count};
            for (const row of data.rows || []) at.episodes = {...at.episodes, rows: at.episodes.rows.map(one => one.id === row.id ? row : one)};
            for (const [name, rows] of Object.entries(data.sections || {})) at.sections[name] = {...at.sections[name], rows: at.sections[name].rows.map(one => rows.find(row => row.key === one.key) || one)};
        }
    }
    return at;
}
const facts = view => view.open.facts.map(fact => fact.kind + ' ' + fact.text + (fact.note ? ' ' + fact.note : ''));
const button = (view, id) => view.open.buttons.find(one => one.id === id);
const start = async (id, options = {}) => { const home = open({data: library(), works: library.works(), ...options}); await home.visit(id); return home; };

test('a series: known at once, completed, and its episodes', async () => {
    const home = open({data: library(), works: library.works()});
    await home.visit('show', {half: true});
    const known = home.take();
    assert.deepEqual(known.map(one => one.topic), ['work.open']);
    assert.equal(known[0].data.stage, 'known'); assert.equal(known[0].data.title, '远山来信'); assert.equal(known[0].data.main.pending, true);
    await home.arrive();
    const list = home.take(), view = page(list, page(known));
    assert.deepEqual(of(list, 'work.open'), [], 'one opening for each visit');
    assert.equal(view.open.stage, 'full');
    assert.deepEqual(facts(view), ['rating 8.1 Bangumi', 'year 2023 – 2024', 'seasons 2 季', 'genres 奇幻·冒险', 'studio 北窗动画', 'official TV-14']);
    assert.deepEqual(view.open.facts[0].tip, 'Bangumi 排名 #88 · 2210 人评分');
    assert.deepEqual(view.open.facts[3].parts[1], {text: '冒险', call: ['open', {to: 'genre', id: 'g2', name: '冒险'}]});
    const {act, text, chip, tip, left, percent, pending} = view.open.main;
    assert.deepEqual([act, text, chip, tip, left, percent, pending], ['resume', '继续观看', '第 4 集', '从 10:42 继续播放第 1 季 · 第 4 集', '还剩 13 分钟', 44.6, false]);
    assert.deepEqual(view.open.buttons.filter(one => one.place === 'row').map(one => one.id), ['watch', 'favorite', 'played', 'more']);
    assert.deepEqual(view.open.buttons.filter(one => one.place === 'menu').map(one => one.id), ['restart', 'trailer', 'shuffle']);
    assert.deepEqual(view.open.tabs.map(one => one.text), ['剧集', '评论', '演职人员', '作品资料', '相关推荐']);
    assert.deepEqual(view.seasons.seasons.map(one => one.text), ['特别篇', '第 1 季', '第 2 季']); assert.equal(view.seasons.selected, 'show-s1');
    assert.equal(view.episodes.rows.length, 28); assert.deepEqual(view.episodes.count, {seen: 3, total: 28, text: '3 / 28 集已看'});
    assert.deepEqual(view.episodes.rows.slice(2, 5).map(one => [one.number, one.kind, one.state, one.next]), [['03', 'seen', '已看完', false], ['04', 'begun', '已看到 10:42', true], ['05', 'new', '未观看', false]]);
    assert.equal(view.episodes.rows[3].detail, '已看 45% · 还剩 13 分钟');
    assert.deepEqual([view.next.episode.id, view.next.episode.place], ['show-s1-e4', '第 1 季 · 第 4 集']);
    assert.ok(list.every(one => one.data.view === 1 && one.data.id === 'show'));
});

test('every way to play gives one id and says how', async () => {
    const home = await start('show'), played = async (args, id = 'show') => { home.calls.length = 0; await home.call('work.play', args); return home.calls[0]?.[1]; };
    assert.deepEqual(await played({what: 'main'}), {id: 'show-s1-e4', position: 'resume'});
    assert.deepEqual(await played({what: 'restart'}), {id: 'show', position: 'start'});
    assert.deepEqual(await played({what: 'shuffle'}), {id: 'show', shuffle: true});
    assert.deepEqual(await played({what: 'episode', id: 'show-s1-e9'}), {id: 'show-s1-e9', position: 'resume'});
    await assert.rejects(home.call('work.play', {what: 'chapter', ticks: 5}), {code: 'invalid'});
    await assert.rejects(home.call('work.play', {view: 7}), {code: 'gone'});
    await home.call('work.season', {season: 'show-s2'});
    await assert.rejects(home.call('work.play', {what: 'episode', id: 'show-s2-e9'}), {code: 'invalid'}, 'not there yet');
    await home.visit('show-s1-e4', {viewId: 2}); 
    assert.deepEqual(await played({}), {id: 'show-s1-e4', position: 'resume', mediaSourceId: 'show-s1-e4', audio: 1, subtitle: 3});
    assert.deepEqual(await played({what: 'chapter', ticks: 6600000000}), {id: 'show-s1-e4', position: 6600000000, mediaSourceId: 'show-s1-e4', audio: 1, subtitle: 3});
    assert.deepEqual(await played({what: 'chapter', ticks: 0}), {id: 'show-s1-e4', position: 'start', mediaSourceId: 'show-s1-e4', audio: 1, subtitle: 3});
    await home.call('work.track', {kind: 'audio', value: 2}); await home.call('work.track', {kind: 'subtitle', value: -1});
    assert.deepEqual(await played({what: 'restart'}), {id: 'show-s1-e4', position: 'start', mediaSourceId: 'show-s1-e4', audio: 2, subtitle: -1});
    assert.deepEqual(await played({what: 'episode', id: 'show-s1-e5'}), {id: 'show-s1-e5', position: 'resume'}, 'the choice belongs to this episode');
    await assert.rejects(home.call('work.track', {kind: 'audio', value: 9}), {code: 'invalid'});
});

test('what the main button does, by what has been watched', async () => {
    const main = async (id, change) => { const data = library(); change(data); const home = open({data}); await home.visit(id); const {act, text, chip, enabled} = page(home.take()).open.main; home.calls.length = 0; if (enabled) await home.call('work.play'); return [act, text, chip, home.calls[0]?.[1].id, home.calls[0]?.[1].position]; };
    const find = (data, id) => [...data.items, ...Object.values(data.episodes).flat()].find(item => item.Id === id);
    assert.deepEqual(await main('show', data => { data.next.show = 'show-s2-e3'; }), ['resume', '继续观看', '第 2 季 第 3 集', 'show-s2-e3', 'resume']);
    assert.deepEqual(await main('show', data => { data.next.show = 'show-s0-e2'; }), ['resume', '继续观看', '特别篇 第 2–3 集', 'show-s0-e2', 'resume']);
    assert.deepEqual(await main('bare', () => {}), ['play', '播放', '第 1 集', 'bare-s1-e1', 'resume']);
    assert.deepEqual(await main('show', data => { delete data.next.show; find(data, 'show').UserData.Played = true; }), ['replay', '重播', '', 'show', 'start']);
    assert.deepEqual(await main('show', data => { delete data.next.show; }), ['play', '播放', '', 'show', 'resume'], 'the server says no more: it decides');
    assert.deepEqual(await main('film', () => {}), ['resume', '继续观看', '48:25', 'film', 'resume']);
    assert.deepEqual(await main('film', data => { find(data, 'film').UserData = {Played: true}; }), ['replay', '重播', '', 'film', 'start']);
    assert.deepEqual(await main('film', data => { find(data, 'film').UserData = {}; }), ['play', '播放', '', 'film', 'start']);
    assert.deepEqual(await main('show-s1', () => {}), ['resume', '继续观看', '第 4 集', 'show-s1-e4', 'resume']);
    assert.deepEqual(await main('show-s2', () => {}), ['play', '播放', '第 1 集', 'show-s2-e1', 'resume']);
    assert.deepEqual(await main('show-s1', data => { for (const row of data.episodes['show-s1']) row.UserData = {Played: true}; }), ['replay', '重播', '', 'show-s1', 'start']);
    assert.deepEqual(await main('show-s2-e6', () => {}), ['none', '尚未入库', '', undefined, undefined]);
    assert.deepEqual(await main('show-s2-e8', () => {}), ['none', '12 月 31 日播出', '', undefined, undefined]);
});

test('an episode: facts, back, tracks, chapters and the files of its version', async () => {
    const home = await start('show-s1-e4', {data: {...library(), admin: true}}), view = page(home.take());
    assert.equal(view.open.title, '山的那一边'); assert.equal(view.open.seriesId, 'show');
    assert.deepEqual(facts(view), ['season 第 1 季', 'episode 第 4 集', 'runtime 24 分钟', 'date 2023 年 10 月 20 日', 'ends 结束于 20:13']);
    assert.equal(view.open.facts.at(-1).leftMs, 798000); assert.deepEqual(view.open.facts[0].call, ['open', {to: 'item', id: 'show-s1'}]);
    assert.deepEqual(view.open.back, {text: '远山来信', call: ['open', {to: 'item', id: 'show'}]});
    assert.deepEqual([view.open.pictures.still, view.open.pictures.focus], [true, [.5, .36]]);
    assert.deepEqual(view.open.tracks.fields.map(one => [one.kind, one.text, one.can]), [['video', '1080p · Blu-ray', false], ['audio', '日语 · FLAC 2.0', true], ['subtitle', '简体中文', true]]);
    assert.deepEqual(view.open.tracks.fields[1].options[1], {value: 2, text: '中文 AAC stereo', note: '国语配音'});
    assert.deepEqual(view.open.tabs.map(one => one.text), ['同季剧集', '章节', '评论', '媒体信息', '演职人员']);
    assert.deepEqual([view.episodes.current, view.episodes.rows[3].badge, view.episodes.rows[3].current], ['show-s1-e4', '当前集', true]);
    assert.deepEqual(button(view, 'restart').place, 'row');
    assert.deepEqual(home.playback.asked, ['show-s1-e4'], 'the files are asked for once, by Emby');
    const chapters = await home.call('work.load', {section: 'chapters'});
    assert.deepEqual(chapters.rows.map(one => one.title + ' ' + one.time), ['序幕 00:00', '片头 01:30', '上半 11:00', '下半 13:00', '片尾 22:30']);
    assert.match(chapters.rows[2].picture, /\/Images\/Chapter\/2\?/);
    const info = await home.call('work.load', {section: 'info'});
    assert.equal(info.title, '媒体信息'); assert.equal(info.media[0].path, '/media/fixture/show-s1-e4.mkv'); assert.deepEqual(info.media[0].lines, ['MKV', '1.40 GB']);
    assert.deepEqual(info.media[0].streams.map(one => one.kind), ['Video', 'Audio', 'Audio', 'Subtitle', 'Subtitle', 'Subtitle']);
    assert.ok(info.media[0].streams[0].rows.some(row => row[0] === '帧率' && row[1] === '23.976'));
    assert.equal(info.media[0].streams[5].rows.at(-1)[1], 'show-s1-e4.ja.ass');
    const other = await start('show-s1-e4');
    assert.equal((await other.call('work.load', {section: 'info'})).media[0].path, '', 'only an administrator sees where a file lies');
});

test('a film with two versions: the choice, its parts and its extras', async () => {
    const home = await start('film'), view = page(home.take());
    assert.deepEqual(facts(view), ['rating 8.5 TMDB', 'critic 91%', 'year 2025', 'runtime 1 小时 52 分钟', 'genres 奇幻·冒险', 'studio 北窗动画', 'official PG-12', 'ends 结束于 21:03']);
    assert.deepEqual([view.open.tagline, view.open.back.text, view.open.directors[0].text], ['末班车从来不等人。', '返回', '周野']);
    assert.deepEqual(view.open.tabs.map(one => one.text), ['演职人员', '章节', '评论', '作品资料', '相关推荐']);
    assert.deepEqual(view.open.tabs[1].sections, ['chapters', 'parts', 'extras']);
    assert.deepEqual(view.open.tracks.fields.map(one => [one.kind, one.text, one.options.length]), [['version', '4K HDR', 2], ['audio', '日语 · TrueHD 7.1', 1], ['subtitle', '简体中文', 2]]);
    const {tracks} = await home.call('work.track', {kind: 'version', value: 'film-1080'});
    assert.deepEqual(tracks.fields.map(one => [one.kind, one.value]), [['version', 'film-1080'], ['audio', 1], ['subtitle', -1]]);
    assert.equal(tracks.fields[2].text, '字幕关', 'next to the language of the sound, 关 alone says nothing');
    const list = home.take(); assert.equal(last(list, 'work.change').reason, 'track'); assert.deepEqual(last(list, 'work.change').set.tracks, tracks);
    home.calls.length = 0; await home.call('work.play', {what: 'item', id: 'film-x'}); assert.deepEqual(home.calls[0][1], {id: 'film-x', position: 'resume'});
    assert.deepEqual(button(view, 'download').call, ['download', {id: 'film', mediaSourceId: 'film-4k'}]);
});

test('subtitles for the hard of hearing say so', async () => {
    const data = library(), list = data.sources['show-s1-e4'][0].MediaStreams.filter(one => one.Type === 'Subtitle');
    list[0].IsHearingImpaired = true; list[1].IsHearingImpaired = true; list[1].DisplayTitle = '繁體中文 SDH (ASS)';
    const home = await start('show-s1-e4', {data}), field = page(home.take()).open.tracks.fields.find(one => one.kind === 'subtitle');
    assert.deepEqual(field.options.map(one => /SDH/.test(one.text + one.note)), [false, true, true, false]);
    assert.equal(field.options[1].note, 'SDH'); assert.equal(field.options[2].note, '');
});

test('a season page is about that season', async () => {
    const home = await start('show-s2'), view = page(home.take());
    assert.deepEqual([view.open.title, view.open.back.text, view.seasons.selected], ['第 2 季', '远山来信', 'show-s2']);
    assert.deepEqual(facts(view), ['year 2024', 'episodes 共 12 集']);
    assert.deepEqual(view.episodes.rows.slice(4, 8).map(one => [one.kind, one.state, one.play === null]), [['new', '未观看', false], ['missing', '尚未入库', true], ['unaired', '12 月 24 日播出', true], ['unaired', '12 月 31 日播出', true]]);
    assert.equal(view.episodes.rows[7].name, '第 08 集', 'a name that is the number again is not said twice');
    assert.equal(button(view, 'favorite'), undefined);
    await home.call('work.season', {season: 'show-s0'});
    const next = page(home.take(), view);
    assert.deepEqual(next.episodes.rows.map(one => [one.number, one.title]), [['01', '总集篇'], ['02–03', '两篇小故事'], ['', '片场的一天']]);
    assert.equal(next.open.main.chip, '第 1 集', 'the button stays with the season of the page');
});

test('seasons, order and layout', async () => {
    const home = await start('show'), view = page(home.take());
    assert.deepEqual(await home.call('work.season', {season: 'show-s2'}), {season: 'show-s2'});
    let list = home.take();
    assert.deepEqual(of(list, 'work.seasons').map(one => [one.selected, one.loading]), [['show-s1', 'show-s2'], ['show-s2', '']]);
    assert.deepEqual([last(list, 'work.episodes').reason, last(list, 'work.episodes').season], ['season', 'show-s2']);
    await home.call('work.order', {order: 'desc'});
    list = home.take(); assert.deepEqual([list.length, list[0].data.reason, list[0].data.rows[0].id], [1, 'order', 'show-s2-e12']);
    await home.call('work.layout', {layout: 'list'}); assert.equal(last(home.take(), 'work.episodes').layout, 'list'); assert.equal(home.lists['tigerest-work-layout'], 'list');
    // The one asked for last wins, however late the other answers.
    let release; home.api.gate = (name, id, query) => name === 'episodes' && query.SeasonId === 'show-s0' ? new Promise(resolve => { release = resolve; }) : null;
    const slow = home.call('work.season', {season: 'show-s0'}), fast = home.call('work.season', {season: 'show-s1'});
    assert.deepEqual(await fast, {season: 'show-s1'}); release(); await assert.rejects(slow, {code: 'cancelled'});
    assert.equal(last(home.take(), 'work.episodes').season, 'show-s1');
    home.api.gate = name => { if (name === 'episodes') throw new Error('offline'); };
    await assert.rejects(home.call('work.season', {season: 'show-s2'}), {code: 'failed'});
    list = home.take(); assert.deepEqual([last(list, 'work.episodes').season, last(list, 'work.episodes').error], ['show-s1', '暂时无法加载，已保留第 1 季。']);
    await assert.rejects(home.call('work.season', {season: 'nowhere'}), {code: 'invalid'});
    // Not even the seasons: asked for again from the start.
    const lost = open({data: library()}); lost.api.gate = () => { throw new Error('offline'); }; await lost.visit('show');
    assert.deepEqual([last(lost.take(), 'work.episodes').state, last(lost.sent, 'work.seasons')], ['failed', undefined]);
    lost.api.gate = null; await lost.call('work.season'); await lost.settle(); assert.equal(last(lost.take(), 'work.episodes').rows.length, 28);
    assert.equal(view.episodes.order, 'asc');
});

test('a season the server cuts into pages is read whole or not at all', async () => {
    const data = library(); data.episodes['show-s1'] = Array.from({length: 230}, (_, at) => ({...data.episodes['show-s1'][5], Id: 'many-' + at, IndexNumber: 230 - at})); data.next.show = 'many-229';
    let home = open({data}); await home.visit('show');
    let view = page(home.take()); assert.equal(view.episodes.rows.length, 230); assert.equal(view.episodes.rows[0].id, 'many-229');
    home.api.asked.length = 0; data.episodes['show-s1'][120] = {...data.episodes['show-s1'][120], ServerId: 'elsewhere'};
    await assert.rejects(home.call('work.season', {}), {code: 'failed'}); view = page(home.take(), view); assert.equal(view.episodes.rows.length, 230); assert.match(view.episodes.error, /已保留第 1 季/);
    const other = library(); home = open({data: other}); home.api.gate = name => { if (name === 'episodes') throw new Error('offline'); };
    await home.visit('show'); view = page(home.take());
    assert.deepEqual([view.episodes.state, view.episodes.error, view.episodes.rows.length], ['failed', '暂时无法加载剧集。', 0]);
    home.api.gate = null; other.episodes['show-s2'] = [];
    await home.call('work.season', {season: 'show-s2'}); view = page(home.take(), view); assert.deepEqual([view.episodes.state, view.episodes.error, view.episodes.season], ['empty', '', 'show-s2']);
    await home.call('work.season', {season: 'show-s1'}); view = page(home.take(), view); assert.deepEqual([view.episodes.state, view.episodes.rows.length], ['ready', 28]);
});

test('episodes the server gives for a season are shown, though one is of another folder, given twice or no episode at all', async () => {
    const data = library(), rows = data.episodes['show-s1'], ids = rows.map(row => row.Id);
    // Two folders of one show, merged by Emby: the other one's seasons are not among those listed.
    rows.splice(5, 0, {...rows[4]}, {...rows[4], Id: 'trailer', Type: 'Video'});
    rows.push({...rows[4], Id: 'copy-s1-e29', IndexNumber: 29, SeasonId: 'copy-s1', SeriesId: 'copy'});
    const home = open({data}); await home.visit('show');
    let view = page(home.take());
    assert.deepEqual([view.episodes.state, view.episodes.error], ['ready', '']);
    assert.deepEqual(view.episodes.rows.map(row => row.id), [...ids, 'copy-s1-e29']);
    // In pieces, what was left out still counts for where the next piece begins.
    home.api.asked.length = 0; data.episodes['show-s1'] = [...Array.from({length: 130}, () => rows[0]), ...rows.slice(1)];
    assert.ok(await home.call('work.season', {})); view = page(home.take(), view);
    assert.deepEqual([view.episodes.error, view.episodes.rows.map(row => row.id)], ['', [...ids, 'copy-s1-e29']]);
    data.episodes['show-s1'] = [{...rows[0], Type: 'Video'}];
    const other = open({data}); await other.visit('show'); assert.equal(page(other.take()).episodes.state, 'empty', 'nothing to show is not a failure');
});

test('an unwatched episode gives nothing away until it is watched', async () => {
    const data = library(), home = open({data, settings: {hideEpisodeSpoilerInfo: () => true}});
    await home.visit('show-s1-e5');
    const list = home.take(); let view = page(list);
    assert.ok(!JSON.stringify(list).includes('雨停之前') && !JSON.stringify(list).includes('Items/show-s1-e5/'), 'neither its title nor its picture is in any message');
    assert.deepEqual([view.open.title, view.open.concealed, view.open.overview, view.open.pictures.hero], ['第 5 集', true, '', '']);
    assert.ok(facts(view).includes('season 第 1 季')); assert.deepEqual([view.episodes.rows[4].hidden, view.episodes.rows[4].name, view.episodes.rows[0].hidden], [true, '第 05 集', false]);
    assert.deepEqual((await home.call('work.load', {section: 'chapters'})).rows.map(one => one.title + one.picture), ['第 1 章', '第 2 章', '第 3 章', '第 4 章', '第 5 章']);
    view = page(home.take(), view); data.episodes['show-s1'][4].UserData = {Played: true, PlaybackPositionTicks: 0};
    home.message('UserDataChanged', {UserId: 'viewer', UserDataList: [{ItemId: 'show-s1-e5', Played: true, PlaybackPositionTicks: 0}]});
    const news = home.take(), change = last(news, 'work.change');
    assert.deepEqual([news.length, change.reason, change.set.title, change.set.concealed, change.rows.map(one => one.title), change.count.text], [1, 'watched', '雨停之前', false, ['雨停之前'], '4 / 28 集已看']);
    assert.equal(change.sections.chapters[0].title, '序幕');
    view = page(news, view); assert.deepEqual([view.open.main.act, view.open.played], ['replay', true]);
    // Until the setting is read it counts as on, and the rows wait for it.
    const unread = open({data: library(), unread: true}); await unread.visit('show-s1-e5');
    const early = unread.take(); assert.equal(page(early).open.concealed, true); assert.deepEqual(of(early, 'work.episodes'), []);
});

test('news from the server: only what is different, and read again a moment later', async () => {
    const data = library(), home = open({data}); await home.visit('show'); let view = page(home.take());
    const watched = {Played: true, PlaybackPositionTicks: 0, PlayedPercentage: 0}; home.api.asked.length = 0;
    data.episodes['show-s1'][3].UserData = watched; data.next.show = 'show-s1-e5';
    home.message('UserDataChanged', {UserId: 'someone', UserDataList: [{ItemId: 'show-s1-e4', ...watched}]}); assert.deepEqual(home.take(), [], 'another user');
    home.message('UserDataChanged', {UserId: 'viewer', UserDataList: [{ItemId: 'elsewhere', Played: true}]}); assert.deepEqual(home.take(), []);
    home.message('UserDataChanged', {UserId: 'viewer', UserDataList: [{ItemId: 'show-s1-e4', ...watched}, {ItemId: 'show', UnplayedItemCount: 24, Played: false}]});
    let list = home.take(); assert.deepEqual(last(list, 'work.change').rows.map(one => [one.id, one.state]), [['show-s1-e4', '已看完']]); view = page(list, view);
    await home.settle(240); list = home.take(); view = page(list, view);
    assert.deepEqual([view.open.main.chip, view.next.episode.id, view.episodes.rows.filter(one => one.next).map(one => one.id)], ['第 5 集', 'show-s1-e5', ['show-s1-e5']]);
    assert.deepEqual(of(list, 'work.episodes'), [], 'the rows stay where they are');
    assert.equal(home.api.asked.filter(one => one[0] === 'episodes').length, 1);
    // A new episode.
    data.episodes['show-s1'].push({...data.episodes['show-s1'][27], Id: 'show-s1-e29', IndexNumber: 29, Name: '后日谈', UserData: {}});
    home.message('LibraryChanged', {ItemsAdded: ['show-s1-e29'], ItemsUpdated: [], ItemsRemoved: []}); await home.settle(1700);
    list = home.take(); assert.deepEqual([last(list, 'work.episodes').reason, last(list, 'work.episodes').rows.length], ['data', 29]);
    home.stop({}); await home.settle(240); assert.deepEqual(home.take(), [], 'nothing changed: nothing is said');
});

test('leaving and coming back', async () => {
    const data = library(), home = open({data});
    home.go('home'); await home.visit('show'); assert.equal(page(home.take()).open.back.text, '首页');
    await home.visit('show-s1-e4', {viewId: 2}); const list = home.take(), view = page(list);
    assert.deepEqual(view.open.back, {text: '远山来信', call: ['back', {}]}, 'its series lies underneath');
    assert.equal(of(list, 'work.episodes')[0].rows.length, 28); assert.ok(list.findIndex(one => one.topic === 'work.episodes') <= 3, 'the rows of the series are there at once');
    // One over the other: Back leads to the series below both.
    home.window.TigerestHomeMotion = {entry: {itemId: 'show-s1-e5', origin: 'detail', parent: {itemId: 'show'}}};
    await home.visit('show-s1-e5', {viewId: 3}); assert.deepEqual(page(home.take()).open.back, {text: '远山来信', call: ['back', {}]}); home.window.TigerestHomeMotion = null;
    data.episodes['show-s1'][3].UserData = {Played: true};
    home.go('player'); home.message('UserDataChanged', {UserId: 'viewer', UserDataList: [{ItemId: 'show-s1-e4', Played: true, PlaybackPositionTicks: 0}]});
    assert.deepEqual(home.take(), [], 'a page that is not in front says nothing');
    await home.visit('show', {viewId: 1, isBack: true}); const back = home.take();
    assert.deepEqual([back[0].topic, back[0].data.stage, back[0].data.back.text], ['work.open', 'full', '首页']); assert.equal(of(back, 'work.change').some(one => one.rows?.[0].id === 'show-s1-e4'), true);
    home.take(); await home.call('work.get', {view: 1}); assert.deepEqual(home.take().map(one => one.topic), ['work.open', 'work.seasons', 'work.next', 'work.episodes']);
    assert.equal(home.window.TigerestDetailPage.includesSeries('show'), true); home.go('wall'); assert.equal(home.window.TigerestDetailPage.includesSeries('show'), false);
    home.signOut(); await assert.rejects(home.call('work.get', {view: 1}), {code: 'gone'}, 'nothing of a user stays');
});

test('going back to an older visit of the same work', async () => {
    // The native side has one page for a work, whichever visit is in front: what the newer one told stands there.
    const home = open({data: library(), works: library.works()}); let shown;
    const hear = () => { shown = page(home.take().filter(one => one.data.id === 'show'), shown); return [shown.open.view, shown.seasons.view, shown.seasons.selected, shown.next.view, shown.episodes.view, shown.episodes.season, shown.episodes.rows.length, shown.episodes.rows[0].play[1].view, shown.sections.similar.view]; };
    await home.visit('show'); await home.call('work.season', {season: 'show-s2'}); await home.call('work.load', {section: 'similar'});
    assert.deepEqual(hear(), [1, 1, 'show-s2', 1, 1, 'show-s2', 12, 1, 1]);
    await home.visit('film', {viewId: 2}); await home.visit('show', {viewId: 3}); await home.call('work.load', {view: 3, section: 'similar'});
    assert.deepEqual(hear(), [3, 3, 'show-s1', 3, 3, 'show-s1', 28, 3, 3], 'opened anew it begins where one watches');
    await home.visit('film', {viewId: 2, isBack: true}); home.api.asked.length = 0; await home.visit('show', {viewId: 1, isBack: true});
    assert.deepEqual(hear(), [1, 1, 'show-s2', 1, 1, 'show-s2', 12, 1, 1], 'the season that was chosen in this visit'); assert.equal(home.api.asked.some(one => one[0] === 'similar'), false, 'from memory');
    // Asked for again it says nothing new. Whoever asks finds it in the answer (WorkPage.qml, load()).
    const similar = await home.call('work.load', {view: 1, section: 'similar'}); assert.deepEqual(home.take(), []);
    assert.deepEqual([similar.section, similar.view, similar.state, similar.rows.length], ['similar', 1, 'ready', 8]);
});

test('the other tabs are read when they are asked for', async () => {
    const home = await start('show'); home.take(); home.api.asked.length = 0;
    const people = await home.call('work.load', {section: 'people'}); assert.deepEqual(home.api.asked, []);
    assert.deepEqual(people.rows.map(one => one.name + ' ' + one.note), ['林见 旅人', '苏小满 徒弟', '顾长风 守塔人', '周野 导演', '江北 编剧', '何川 作曲']); assert.equal(people.rows[5].picture, '');
    const similar = await home.call('work.load', {section: 'similar'}); assert.deepEqual([similar.rows.length, similar.rows[0].shape, similar.rows[0].note, similar.rows[2].seen, similar.rows[4].unwatched], [8, 'poster', '2015', true, 7]);
    assert.deepEqual((await home.call('work.load', {section: 'lists'})).rows.map(one => one.title + ' ' + one.note), ['远山系列 合集']);
    assert.equal((await home.call('work.load', {section: 'upcoming'})).state, 'empty');
    home.api.asked.length = 0; await home.call('work.load', {section: 'similar'}); assert.deepEqual(home.api.asked, [], 'once');
    home.api.gate = () => { throw new Error('offline'); };
    assert.equal((await home.call('work.load', {section: 'similar', again: true})).rows.length, 8, 'what was read stays');
    const other = await start('film'); other.api.gate = () => { throw new Error('offline'); }; assert.equal((await other.call('work.load', {section: 'similar'})).state, 'failed');
    other.api.gate = null; assert.equal((await other.call('work.load', {section: 'similar'})).state, 'ready', 'asked for again');
    await assert.rejects(home.call('work.load', {section: 'secrets'}), {code: 'invalid'});
});

test('people who are not known yet are not said to be none', async () => {
    const home = open({data: library(), works: library.works()}), film = {...home.item('film')}; delete film.People; delete film.MediaSources; delete film.Chapters;
    await home.visit('film', {seen: film, half: true}); home.take(); home.api.asked.length = 0;
    // Emby's page brings the item.
    let said = null; const asked = home.call('work.load', {section: 'people'}).then(one => said = one); await home.settle(60);
    assert.equal(said, null, 'it waits'); assert.equal(home.api.asked.some(one => one[0] === 'item'), false);
    await home.arrive(); await asked; assert.equal(said.state, 'ready'); assert.ok(said.rows.length > 0);
    // It does not: asked for here, and what fails says so.
    const away = open({data: library(), works: library.works()}); away.api.gate = () => { throw new Error('offline'); };
    await away.visit('film', {seen: film, half: true}); assert.equal((await away.call('work.load', {section: 'people'})).state, 'failed');
    assert.equal((await away.call('work.load', {section: 'info', again: true})).state, 'failed'); away.take();
    away.api.gate = null; const again = await away.call('work.load', {section: 'people', again: true}); assert.equal(again.state, 'ready'); assert.ok(again.rows.length > 0);
    assert.equal(page(away.take(), {open: {}}).open.stage, 'full', 'the head has the rest too');
    // Emby's page brings it later on: what waited for it comes with it, what failed by itself waits for the viewer.
    const late = open({data: library(), works: library.works()}); late.api.gate = () => { throw new Error('offline'); };
    await late.visit('film', {seen: film, half: true});
    for (const section of ['people', 'info', 'chapters', 'similar']) assert.equal((await late.call('work.load', {section, again: true})).state, 'failed', section);
    late.api.gate = null; late.take(); late.api.asked.length = 0;
    await late.arrive(); let view = page(late.take(), {open: {}});
    for (const section of ['people', 'info', 'chapters']) { assert.equal(view.sections[section]?.state, 'ready', section); assert.ok(view.sections[section].rows.length > 0, section); }
    assert.equal(view.sections.similar, undefined); assert.equal((await late.call('work.load', {section: 'similar'})).state, 'ready');
    await late.settle(60); assert.equal(late.api.asked.some(one => one[0] === 'item'), false, 'nothing is read for it');
    // The page is left meanwhile.
    const left = open({data: library(), works: library.works()}); await left.visit('film', {seen: film, half: true});
    const gone = assert.rejects(left.call('work.load', {section: 'people'}), {code: 'gone'}); left.signOut(); await gone;
});

test('a work without pictures and texts, and one with too much of them', async () => {
    let home = await start('bare'), view = page(home.take());
    assert.deepEqual([view.open.pictures.hero, view.open.pictures.poster, view.open.overview, facts(view)], ['', '', '', ['seasons 1 季']]);
    assert.deepEqual([view.episodes.rows[0].name, view.episodes.rows[0].picture, view.next.episode.title], ['第 01 集', '', '']);
    home = await start('long'); view = page(home.take()); assert.ok(view.episodes.rows.every(row => row.overview.length <= 201)); assert.ok(facts(view).includes('year 2023 – 现在'));
    const {_texts} = home.window.TigerestWorkModel;
    assert.equal(_texts.plain('一<br>二 &amp; 三&#8230;<b>四</b><script>x()</script> a < b'), '一\n二 & 三…四x() a < b');
});

test('the comments: their number, and a message that leads to one', async () => {
    const home = await start('show'); home.take(); const {WorkModel} = home.Model; assert.equal(typeof WorkModel, 'function');
    const model = home.Model._model; model.discussed('other', 5, true); assert.deepEqual(home.take(), []);
    model.discussed('show', 128, false); assert.equal(last(home.take(), 'work.change').set.tabs[1].count, '128');
    model.discussed('show', 128, true); assert.deepEqual(home.take().map(one => [one.topic, one.data.show, one.data.set]), [['work.change', 'comments', undefined]]);
});

test('back at an episode whose native page went on to another episode of the show', async () => {
    const home = open({data: library()}), topics = () => home.take().map(one => one.topic);
    await home.visit('show-s1-e4'); await home.visit('show-s1-e5', {viewId: 2}); await home.call('work.season', {view: 2, season: 'show-s2'}); home.take();
    await home.visit('show-s1-e4', {isBack: true}); const told = topics();
    assert.ok(told.includes('work.seasons') && told.includes('work.episodes'), told.join(' '));
});

test('the server is reached at another address while the page is open: it goes on, with pictures from there', async () => {
    const home = await start('film'), pictures = list => [...new Set(JSON.stringify(list).match(/http:\/\/[^/"]+/g))]; home.take();
    home.api.address = 'http://other.invalid';
    assert.equal((await home.call('work.play', {view: 1, what: 'main'})).accepted, true);
    assert.equal((await home.call('work.get', {view: 1})).view, 1);
    const list = home.take(); assert.ok(list.some(one => one.topic === 'work.open')); assert.deepEqual(pictures(list), ['http://other.invalid']);
});

test('the server went on at another address: the native side has dropped its pages, and what one comes back to is told whole', async () => {
    for (const [id, other] of [['show', 'film'], ['show-s1-e4', 'film'], ['film', 'show']]) for (const early of [false, true]) {
        const home = open({data: library()}), topics = () => [...new Set(home.take().filter(one => one.data.id === id).map(one => one.topic))].filter(topic => topic !== 'work.change').sort();
        await home.visit(id); const first = topics();
        // early: the model comes across the new address before the bridge does, which only then drops the pages.
        home.api.told = home.api.address; home.api.address = 'http://other.invalid';
        if (early) { await home.call('work.get', {view: 1}); home.take(); }
        delete home.api.told;
        await home.visit(other, {viewId: 2}); home.take();
        await home.visit(id, {isBack: true});
        assert.deepEqual(topics(), first, `${id}${early ? ', seen early' : ''}`);
    }
});

test('without the native pages nothing of this runs', async () => {
    for (const options of [{bridge: false}, {enabled: false}]) {
        const home = open({data: library(), ...options}), read = home.playback.getPlaybackMediaSources;
        assert.equal([...home.bus.list.values()].flat().length, 0); assert.equal(home.playback.getPlaybackMediaSources, read); assert.deepEqual(home.api.asked, []); assert.deepEqual(home.sent, []);
        assert.equal(home.window.TigerestDetailPage.includesSeries('show'), false);
    }
    const source = fs.readFileSync(path.join(__dirname, '../native/workModel.js'), 'utf8'); assert.ok(!source.includes('\r'));
});

test('the samples of the preview are what the model says today', async () => {
    const folder = path.join(__dirname, 'fixtures/native-pages/work'), files = await require('./fixtures/native-pages/work/make.cjs').madeUp();
    for (const [name, text] of Object.entries(files)) assert.ok(fs.readFileSync(path.join(folder, name), 'utf8').replace(/\r\n/g, '\n') === text, name + ' is out of date: node tests/fixtures/native-pages/work/make.cjs');
    const engine = vm.createContext({}), answer = (method, args) => JSON.parse(vm.runInContext(`JSON.stringify(answer(${JSON.stringify(method)}, ${JSON.stringify(args)}))`, engine));
    vm.runInContext(files['episode/answers.js'], engine);
    let view = page(JSON.parse(files['episode/start.json']).filter(one => one.topic.startsWith('work.')));
    const after = got => { view = page(got.messages, view); return got; };
    assert.equal(after(answer('work.season', {view: 2, season: 'show-s2'})).season, 'show-s2'); assert.equal(view.episodes.season, 'show-s2'); assert.equal(view.seasons.selected, 'show-s2');
    after(answer('work.order', {order: 'desc'})); assert.equal(view.episodes.rows[0].id, 'show-s2-e12');
    after(answer('work.track', {kind: 'audio', value: 2})); assert.equal(view.open.tracks.fields[1].text, '中文 · AAC 2.0');
    after(answer('work.load', {section: 'chapters'})); assert.equal(view.sections.chapters.rows.length, 5);
    after(answer('setPlayed', {id: 'show-s2-e1', played: true})); assert.equal(view.episodes.count.text, '1 / 12 集已看');
    assert.equal(answer('work.get', {view: 9}).error.code, 'gone');
});

test('versions are split after a question: Emby\'s own, or the one that was handed over', async () => {
    const grouped = () => ({...library(), admin: true, sources: {...library().sources, 'show-s1-e4': [{Id: 'a', Type: 'Default', MediaStreams: []}, {Id: 'b', Type: 'Grouping', MediaStreams: []}]}});
    const asked = home => home.api.asked.filter(([name]) => name === 'ungroup').length;
    const emby = await start('show-s1-e4', {data: grouped()}); await emby.call('work.load', {section: 'info'});
    assert.deepEqual([await emby.call('work.split', {view: 1}), asked(emby), emby.calls.some(([name, module]) => name === 'module' && module.includes('confirm'))], [{done: true}, 1, true]);
    // Jellyfin has no modules to ask for (jellyfinPages.js).
    const home = await start('show-s1-e4', {data: grouped()}), questions = []; let answer = Promise.reject(new Error('no'));
    delete home.window.Emby;
    home.Model.confirmWith(text => { questions.push(text); return answer; });
    await home.call('work.load', {section: 'info'});
    assert.deepEqual([await home.call('work.split', {view: 1}), asked(home), questions.length], [{done: false}, 0, 1]);
    answer = Promise.resolve();
    assert.deepEqual([await home.call('work.split', {view: 1}), asked(home), questions.length], [{done: true}, 1, 2]);
});

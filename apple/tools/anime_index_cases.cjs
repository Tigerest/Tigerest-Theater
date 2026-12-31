#!/usr/bin/env node
'use strict';

// Writes what native/animeIndex.js makes of a made-up library: the rows it
// keeps of Emby's items, the merged library, the cards, every filter with its
// counts, the orders, the texts on the cards and the weekly schedule.
// AppleCore's Swift port of the poster wall's index must give the same
// answers (AnimeIndexTests.swift reads the file), so run this again after
// changing a rule in native/animeIndex.js:
//
//   node apple/tools/anime_index_cases.cjs
//
// tests/test_anime_index.js fails while the file is out of date. The library
// is invented here; nothing in it comes from a real server.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const root = path.join(__dirname, '../..');
const FILE = path.join(root, 'apple/Core/Tests/AppleCoreTests/Fixtures/anime-index-cases.json');
const NOW = Date.parse('2026-12-09T12:40:00Z');           // Wednesday 20:40 in Shanghai
const ZONE = 'Asia/Shanghai', OTHER_ZONE = 'America/Los_Angeles';

// more: what the page would give the script (the reading part needs a console, timers and so on).
function load(more = {}) {
    const context = {...more};
    context.window = context;
    vm.createContext(context);
    vm.runInContext(fs.readFileSync(path.join(root, 'native/animeIndex.js'), 'utf8'), context, {filename: 'animeIndex.js'});
    return context.TigerestAnimeIndex;
}
// Values made inside the script's context have that context's prototypes.
const plain = value => JSON.parse(JSON.stringify(value));

// mulberry32: the same choices on every run.
function randomness(seed) {
    let state = seed;
    const random = () => {
        state = (state + 0x6d2b79f5) | 0;
        let t = Math.imul(state ^ (state >>> 15), 1 | state);
        t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
        return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
    const whole = (from, to) => from + Math.floor(random() * (to - from + 1));
    const pick = list => list[Math.floor(random() * list.length)];
    const some = (list, count) => { const left = [...list], out = []; while (out.length < count && left.length) out.push(left.splice(Math.floor(random() * left.length), 1)[0]); return out; };
    return {random, whole, pick, some, chance: odds => random() < odds};
}

const addDays = (day, count) => new Date(Date.parse(day + 'T00:00:00Z') + count * 86400e3).toISOString().slice(0, 10);
const TAGS = ['奇幻', '战斗', '日常', '治愈', '校园', '恋爱', '科幻', '搞笑', '悬疑', '运动', '音乐', '机战'];
const STUDIOS = ['工房甲', '工房乙', '动画社丙', '映像丁', '制作戊', '画室己'];
const DIRECTORS = ['监督一', '监督二', '监督三', '监督四', '监督五', '监督六', '监督七'];
const SOURCES = ['漫画', '轻小说', '原创', '游戏', '小说', '其他'];
const GENRES = ['动画', '剧情', '喜剧', '冒险', '家庭'];

// ---- the made-up server -----------------------------------------------------

function fixture() {
    const {whole, pick, some, chance} = randomness(20261209);
    const today = '2026-12-09';
    let seriesId = 1000, seasonId = 2000, episodeId = 30000, movieId = 5000, subjectId = 700;
    const image = id => 'tag' + id;
    // Emby writes an air date as midnight UTC, or as the server's own midnight.
    const airDate = (day, local) => local ? addDays(day, -1) + 'T16:00:00.0000000Z' : day + 'T00:00:00.0000000Z';
    const works = {tv: {}, movie: {}, subjects: {}, names: {'工房甲': ['こうぼうこう', 'Studio Kou'], '监督一': ['Kantoku Ichi']}, checkedAt: '2026-12-09T06:00:00Z'};
    const schedule = {quarter: '2026-10', items: [], checkedAt: '2026-12-09T06:00:00Z'};

    const subject = (name, nameCn, more = {}) => {
        const id = String(++subjectId);
        works.subjects[id] = {name, nameCn, platform: 'TV', date: '', eps: 12, score: 7.2, rank: 1500, votes: 800, collects: 3000, tags: some(TAGS, 4), source: pick(SOURCES),
            studios: [pick(STUDIOS)], directors: [pick(DIRECTORS)], aliases: [nameCn + ' 别名', name + ' alt'], summary: nameCn + '的简介。', ...more};
        return id;
    };
    const onAir = (id, subjectDate, start, count, more = {}) => schedule.items.push({subject: id, name: works.subjects[id]?.name || more.name, nameCn: works.subjects[id]?.nameCn || more.nameCn,
        broadcast: start ? {start, period: 'P7D'} : undefined, episodes: Array.from({length: count}, (unused, at) => ({sort: (more.from || 1) + at, airdate: addDays(subjectDate, at * 7)})),
        image: more.image, carried: more.carried});

    function library(id, name, type) {
        const lists = {series: [], seasons: [], episodes: [], movies: [], strayTmdb: {}};
        // show: {name, original, tmdb, rating, fav, year, seasons: [season]}
        // season: {i, first, count, step, days, have, watched, played, added, local, pairs, loose, under, rowless, future}
        function show(spec) {
            const id = spec.id || String(++seriesId), first = spec.seasons.filter(season => season.i > 0)[0]?.first || spec.seasons[0].first;
            let unplayed = 0, total = 0;
            for (const season of spec.seasons) {
                const under = season.under || id, sid = String(++seasonId), step = season.step || 7;
                if (!season.rowless) lists.seasons.push({Id: sid, SeriesId: under, SeriesName: spec.name, IndexNumber: season.i, PremiereDate: airDate(season.first, season.local),
                    ImageTags: season.plain ? {} : {Primary: image(sid)}});
                const numbers = season.have || Array.from({length: season.count}, (unused, at) => at + 1);
                for (const number of numbers) {
                    const day = season.days ? season.days[number - 1] : addDays(season.first, (number - 1) * step);
                    if (day > today && !season.future) continue;
                    const pair = (season.pairs || []).find(one => one[0] === number), covered = (season.pairs || []).some(one => number > one[0] && number <= one[1]);
                    if (covered) continue;
                    const seen = Array.isArray(season.watched) ? season.watched.includes(number) : number <= (season.watched || 0);
                    const created = (season.added || day) + 'T15:20:00.0000000Z';
                    total++;
                    if (!seen) unplayed++;
                    lists.episodes.push({Id: String(++episodeId), SeriesId: under, SeriesName: spec.name, SeasonId: season.rowless ? undefined : sid, ParentIndexNumber: season.i, IndexNumber: number,
                        IndexNumberEnd: pair ? pair[1] : undefined, PremiereDate: airDate(day, season.local), DateCreated: created,
                        UserData: {Played: seen, LastPlayedDate: seen && season.played ? season.played + 'T13:05:09.0000000Z' : undefined}});
                }
                for (let at = 0; at < (season.loose || 0); at++) lists.episodes.push({Id: String(++episodeId), SeriesId: under, SeriesName: spec.name, SeasonId: sid, ParentIndexNumber: season.i,
                    DateCreated: (season.added || season.first) + 'T15:30:00.0000000Z', UserData: {Played: false}});
            }
            if (spec.stray) return id;
            lists.series.push({Id: id, Name: spec.name, OriginalTitle: spec.original || '', SortName: spec.sort || spec.name, ProductionYear: spec.year || Number(first.slice(0, 4)), PremiereDate: airDate(first, false),
                EndDate: spec.ended ? airDate(spec.ended, false) : undefined, CommunityRating: spec.rating, ProviderIds: spec.tmdb ? {Tmdb: spec.tmdb, Tvdb: '1' + spec.tmdb} : {},
                DateCreated: (spec.created || first) + 'T10:00:00.0000000Z', ImageTags: {Primary: image(id)}, BackdropImageTags: spec.plain ? [] : [image('b' + id)],
                UserData: {Played: total > 0 && !unplayed, UnplayedItemCount: unplayed, IsFavorite: Boolean(spec.fav)}});
            return id;
        }
        function movie(spec) {
            const id = String(++movieId);
            lists.movies.push({Id: id, Name: spec.name, OriginalTitle: spec.original || '', SortName: spec.name, ProductionYear: Number(spec.day.slice(0, 4)), PremiereDate: airDate(spec.day, spec.local),
                CommunityRating: spec.rating, ProviderIds: spec.tmdb ? {Tmdb: spec.tmdb} : {}, DateCreated: spec.created + 'T09:00:00.0000000Z', ImageTags: {Primary: image(id)}, BackdropImageTags: [image('b' + id)],
                RunTimeTicks: spec.minutes * 6e8, Genres: spec.genres, Studios: spec.studios.map(Name => ({Name, Id: 1})), People: spec.directors.map(Name => ({Name, Type: 'Director'})).concat({Name: '配音某', Type: 'Actor'}),
                UserData: {Played: Boolean(spec.played), IsFavorite: Boolean(spec.fav), LastPlayedDate: spec.played ? spec.played + 'T12:00:00.0000000Z' : undefined}});
            return id;
        }
        return {view: {id, name, type}, lists, show, movie};
    }
    // As the backend answers: with the days the subject began and ended, where it knows them.
    const match = (tmdb, season, id, range, grade = 'high') => {
        const began = works.subjects[id]?.date;
        (((works.tv[tmdb] ||= {seasons: {}}).seasons)[season] ||= []).push({subject: id, episodes: range, ...(began ? {airs: [began, addDays(began, Math.max(0, range[1] - range[0]) * 7)]} : {}), match: grade});
    };

    // ---- the anime library ----
    const anime = library('11', '番剧', 'tvshows');
    {
        let id;
        // Airing, watched in part, with episodes that arrived this fortnight; this week's goes out tonight.
        id = subject('ほしうみ旅団', '星海旅团', {date: '2026-10-07', score: 7.8, votes: 900, rank: 640, collects: 5200, tags: ['奇幻', '战斗', '日常'], source: '漫画', studios: ['工房甲'], directors: ['监督一'], broadcast: {start: '2026-10-07T14:00:00Z', period: 'P7D'}});
        anime.show({name: '星海旅团', original: 'ほしうみ旅団', tmdb: '9001', rating: 7.1, seasons: [{i: 1, first: '2026-10-07', count: 9, watched: 7, played: '2026-12-03'}]});
        match('9001', 1, id, [1, 12]); onAir(id, '2026-10-07', '2026-10-07T14:00:00Z', 12);
        // A late-night slot: 00:30 on Sunday belongs to Saturday, 24:30. Nothing watched.
        id = subject('よるかぜ喫茶', '夜风咖啡馆', {date: '2026-10-03', score: 6.9, votes: 400, rank: 2400, tags: ['日常', '治愈'], source: '原创', studios: ['工房乙'], directors: ['监督二'], broadcast: {start: '2026-10-03T16:30:00Z', period: 'P7D'}});
        anime.show({name: '夜风咖啡馆', original: 'よるかぜ喫茶', tmdb: '9002', rating: 6.5, seasons: [{i: 1, first: '2026-10-04', count: 10, local: true}]});
        match('9002', 1, id, [1, 12]); onAir(id, '2026-10-03', '2026-10-03T16:30:00Z', 12);
        // Airing, everything so far watched, this week's already in the library.
        id = subject('てつばね少女', '铁羽少女', {date: '2026-10-05', score: 8.3, votes: 2100, rank: 90, collects: 9800, tags: ['战斗', '科幻', '机战'], source: '原创', studios: ['工房甲'], directors: ['监督三'], broadcast: {start: '2026-10-05T13:00:00Z', period: 'P7D'}});
        anime.show({name: '铁羽少女', original: 'てつばね少女', tmdb: '9003', rating: 8.0, fav: true, seasons: [{i: 1, first: '2026-10-05', count: 10, watched: 10, played: '2026-12-08'}]});
        match('9003', 1, id, [1, 12]); onAir(id, '2026-10-05', '2026-10-05T13:00:00Z', 12);
        // Airing, last week's episode not in the library, a few watched long ago: still followed, since it airs.
        id = subject('あめかがみ', '雨镜', {date: '2026-10-08', score: 7.0, votes: 55, rank: 3100, tags: ['悬疑', '恋爱'], source: '小说', studios: ['动画社丙'], directors: ['监督二'], broadcast: {start: '2026-10-08T15:00:00Z', period: 'P7D'}});
        anime.show({name: '雨镜', original: 'あめかがみ', tmdb: '9004', rating: 6.8, seasons: [{i: 1, first: '2026-10-08', count: 8, watched: 3, played: '2026-10-25'}]});
        match('9004', 1, id, [1, 12]); onAir(id, '2026-10-08', '2026-10-08T15:00:00Z', 12);
        // Two seasons, the second airing with new episodes.
        const first = subject('はなまち物語', '花城物语', {date: '2024-04-06', score: 7.5, votes: 3000, rank: 800, tags: ['日常', '校园', '恋爱'], source: '轻小说', studios: ['映像丁'], directors: ['监督四'], end: '2024-06-22T09:30:00Z', broadcast: {start: '2024-04-06T09:00:00Z', period: 'P7D'}});
        id = subject('はなまち物語 2期', '花城物语 第二季', {date: '2026-10-10', score: 7.9, votes: 1200, rank: 520, tags: ['日常', '校园', '音乐'], source: '轻小说', studios: ['映像丁'], directors: ['监督四'], broadcast: {start: '2026-10-10T09:00:00Z', period: 'P7D'}});
        anime.show({name: '花城物语', original: 'はなまち物語', tmdb: '9005', rating: 7.4, seasons: [{i: 1, first: '2024-04-06', count: 12, watched: 12, played: '2024-07-01'}, {i: 2, first: '2026-10-10', count: 9, watched: 5, played: '2026-11-10'}]});
        match('9005', 1, first, [1, 12]); match('9005', 2, id, [1, 12]); onAir(id, '2026-10-10', '2026-10-10T09:00:00Z', 12);
        // A score too few people voted on.
        id = subject('ゆめのしま', '梦之岛', {date: '2026-10-06', score: 8.9, votes: 30, rank: 0, tags: ['奇幻', '治愈'], source: '游戏', studios: ['制作戊'], directors: ['监督五'], broadcast: {start: '2026-10-06T11:30:00Z', period: 'P7D'}});
        anime.show({name: '梦之岛', original: 'ゆめのしま', tmdb: '9006', rating: 7.7, seasons: [{i: 1, first: '2026-10-06', count: 10}]});
        match('9006', 1, id, [1, 12]); onAir(id, '2026-10-06', '2026-10-06T11:30:00Z', 12);
        // Airing by Emby's dates alone: the backend does not know it.
        anime.show({name: '雪歌', original: 'ゆきうた', tmdb: '9008', rating: 6.2, seasons: [{i: 1, first: '2026-10-09', count: 9, watched: 9, played: '2026-12-05'}]});
        // A low match is no match. Its episodes came out on no fixed weekday.
        id = subject('もりのつるぎ', '森之剑', {date: '2025-01-05', score: 6.1});
        anime.show({name: '森之剑', original: 'もりのつるぎ', tmdb: '9009', rating: 5.9, seasons: [{i: 1, first: '2025-01-05', count: 12, step: 6, watched: 2, played: '2025-02-01'}]});
        match('9009', 1, id, [1, 12], 'low');
        // Not on air yet: one file dated next month.
        id = subject('ひかり機関', '光之机关', {date: '2027-01-08', score: 0, votes: 0, rank: 0, tags: ['科幻', '机战'], source: '原创', studios: ['工房乙'], directors: ['监督三'], broadcast: {start: '2027-01-08T14:00:00Z', period: 'P7D'}});
        anime.show({name: '光之机关', original: 'ひかり機関', tmdb: '9010', seasons: [{i: 1, first: '2027-01-08', count: 1, future: true, added: '2026-12-01'}]});
        match('9010', 1, id, [1, 12]);
        // Finished last quarter, complete, all watched.
        id = subject('うみねこ亭', '海猫亭', {date: '2026-07-03', score: 7.6, votes: 700, rank: 900, tags: ['搞笑', '日常'], source: '漫画', studios: ['工房甲'], directors: ['监督一'], end: '2026-09-18T15:30:00Z', broadcast: {start: '2026-07-03T15:00:00Z', period: 'P7D'}});
        anime.show({name: '海猫亭', original: 'うみねこ亭', tmdb: '9011', rating: 7.3, ended: '2026-09-18', seasons: [{i: 1, first: '2026-07-03', count: 12, watched: 12, played: '2026-09-20'}]});
        match('9011', 1, id, [1, 12]);
        // Three episodes short, shelved months ago.
        id = subject('まちとうた', '城与歌', {date: '2026-04-05', score: 6.6, votes: 300, rank: 2900, tags: ['音乐', '校园'], source: '原创', studios: ['画室己'], directors: ['监督六'], end: '2026-06-21T14:30:00Z', broadcast: {start: '2026-04-05T14:00:00Z', period: 'P7D'}});
        anime.show({name: '城与歌', original: 'まちとうた', tmdb: '9012', rating: 6.4, seasons: [{i: 1, first: '2026-04-05', count: 12, have: [1, 2, 3, 5, 6, 7, 9, 10, 11], watched: 3, played: '2026-05-01'}]});
        match('9012', 1, id, [1, 12]);
        // One Emby season in two cours: two subjects, two quarters. Watched lately, so followed.
        const early = subject('ほしの旅人', '星之旅人', {date: '2025-01-08', score: 8.1, votes: 5000, rank: 150, collects: 12000, tags: ['奇幻', '战斗', '悬疑'], source: '漫画', studios: ['动画社丙'], directors: ['监督七'], end: '2025-03-26T15:30:00Z'});
        id = subject('ほしの旅人 第2クール', '星之旅人 第二部分', {date: '2025-07-09', score: 8.4, votes: 4200, rank: 70, collects: 9000, tags: ['奇幻', '战斗', '悬疑'], source: '漫画', studios: ['动画社丙'], directors: ['监督七'], end: '2025-09-24T15:30:00Z'});
        anime.show({name: '星之旅人', original: 'ほしの旅人', tmdb: '9013', rating: 8.2, seasons: [{i: 1, first: '2025-01-08', count: 24, days: Array.from({length: 24}, (unused, at) => at < 12 ? addDays('2025-01-08', at * 7) : addDays('2025-07-09', (at - 12) * 7)),
            watched: 20, played: '2026-11-01', added: '2025-10-02'}]});
        match('9013', 1, early, [1, 12]); match('9013', 1, id, [13, 24]);
        // Three seasons and specials; the third never started; shelved.
        const parts = [['2019-10-04', 13], ['2021-07-02', 12], ['2023-01-06', 12]].map(([date, eps], at) => subject('かぜはな 第' + (at + 1) + '期', '风花雪月 第' + (at + 1) + '季',
            {date, eps, score: 7 + at * 0.3, votes: 1500, rank: 1200 - at * 300, tags: ['恋爱', '日常', '校园'], source: '轻小说', studios: ['映像丁'], directors: ['监督四'], end: addDays(date, eps * 7) + 'T15:00:00Z'}));
        anime.show({name: '风花雪月', original: 'かぜはな', tmdb: '9014', rating: 7.0, seasons: [{i: 0, first: '2020-03-01', count: 2, step: 30, added: '2023-04-01'}, {i: 1, first: '2019-10-04', count: 13, watched: 13, played: '2023-05-10', added: '2023-04-01'},
            {i: 2, first: '2021-07-02', count: 12, watched: 12, played: '2023-06-02', added: '2023-04-01'}, {i: 3, first: '2023-01-06', count: 12, added: '2023-04-01'}]});
        parts.forEach((part, at) => match('9014', at + 1, part, [1, at ? 12 : 13]));
        // No TMDB id: only Emby knows it. A favourite.
        anime.show({name: '猫与镜', original: 'ねことかがみ', rating: 7.9, fav: true, seasons: [{i: 1, first: '2016-04-03', count: 24, added: '2024-02-10'}]});
        // Before every year bucket; all watched.
        id = subject('てつのもり', '铁之森', {date: '1998-04-02', eps: 26, score: 8.6, votes: 9000, rank: 30, collects: 20000, tags: ['科幻', '机战', '战斗'], source: '原创', studios: ['制作戊'], directors: ['监督五'], end: '1998-09-24T10:00:00Z'});
        anime.show({name: '铁之森', original: 'てつのもり', tmdb: '9016', rating: 8.5, seasons: [{i: 1, first: '1998-04-02', count: 26, watched: 26, played: '2024-01-15', added: '2023-12-01', local: true}]});
        match('9016', 1, id, [1, 26]);
        // A long run with a double-length first file.
        id = subject('よるのゆめ', '夜之梦', {date: '2003-10-05', eps: 50, score: 7.4, votes: 2500, rank: 1000, tags: ['奇幻', '悬疑'], source: '小说', studios: ['画室己'], directors: ['监督六'], end: '2004-09-26T09:00:00Z'});
        anime.show({name: '夜之梦', original: 'よるのゆめ', tmdb: '9017', rating: 7.2, seasons: [{i: 1, first: '2003-10-05', count: 50, pairs: [[1, 2]], watched: 30, played: '2026-10-01', added: '2025-03-03'}]});
        match('9017', 1, id, [1, 50]);
        // A short one, with two files Emby gave no number.
        id = subject('はなあめ', '花雨', {date: '2010-01-10', eps: 5, score: 6.8, votes: 200, rank: 3500, tags: ['治愈'], source: '漫画', studios: ['工房乙'], directors: ['监督二'], end: '2010-02-07T16:00:00Z'});
        anime.show({name: '花雨', original: 'はなあめ', tmdb: '9018', rating: 6.6, seasons: [{i: 1, first: '2010-01-10', count: 5, loose: 2, added: '2022-08-08'}]});
        match('9018', 1, id, [1, 5]);
        // Specials and nothing else.
        anime.show({name: '机梦', original: 'きかいのゆめ', tmdb: '9019', rating: 6.0, seasons: [{i: 0, first: '2015-08-01', count: 3, step: 30, added: '2022-08-08'}]});
        // The same show in two folders, which Emby keeps as two Series items; the second is not listed.
        // Season 1 is in both: an episode watched in either counts as watched.
        const sword = [subject('つるぎじま', '剑岛', {date: '2021-04-04', score: 7.3, votes: 1800, tags: ['战斗', '奇幻'], source: '漫画', studios: ['工房甲'], directors: ['监督一'], end: '2021-06-20T15:00:00Z'}),
            subject('つるぎじま 2期', '剑岛 第二季', {date: '2022-04-03', score: 7.6, votes: 1600, tags: ['战斗', '奇幻'], source: '漫画', studios: ['工房甲'], directors: ['监督一'], end: '2022-06-19T15:00:00Z'})];
        anime.show({name: '剑岛', original: 'つるぎじま', tmdb: '9020', rating: 7.5, seasons: [{i: 1, first: '2021-04-04', count: 12, watched: 4, played: '2026-09-30', added: '2024-05-05'}]});
        anime.show({stray: true, id: '1920', name: '剑岛', seasons: [{i: 1, under: '1920', first: '2021-04-04', count: 6, watched: [5, 6], played: '2026-10-02', added: '2023-01-01', plain: true},
            {i: 2, under: '1920', first: '2022-04-03', count: 12, added: '2023-01-01'}]});
        anime.lists.strayTmdb['1920'] = '9020';
        match('9020', 1, sword[0], [1, 12]); match('9020', 2, sword[1], [1, 12]);
        // The same, found by name: neither item has a TMDB id.
        anime.show({name: '镜之城', original: 'かがみのまち', rating: 6.9, seasons: [{i: 1, first: '2018-01-07', have: [1, 2, 3, 4, 5, 6], count: 12, added: '2022-02-02'}]});
        anime.show({stray: true, id: '1921', name: '镜之城', seasons: [{i: 1, under: '1921', first: '2018-01-07', have: [7, 8, 9, 10, 11, 12], count: 12, added: '2022-03-03'}]});
        // Episodes of an item that is in no list and matches nothing are left out.
        anime.show({stray: true, id: '1922', name: '不在列表里的剧', seasons: [{i: 1, under: '1922', first: '2020-01-01', count: 3}]});
        anime.lists.strayTmdb['1922'] = '9999';
        // Still running by Bangumi's dates (began this summer, no end), though nothing aired lately in the library.
        id = subject('はねのうた', '羽之歌', {date: '2026-07-01', eps: 0, score: 7.1, votes: 150, tags: ['音乐'], source: '原创', studios: ['映像丁'], directors: ['监督三'], broadcast: {start: '2026-07-01T12:00:00Z', period: 'P7D'}});
        anime.show({name: '羽之歌', original: 'はねのうた', tmdb: '9023', rating: 6.7, seasons: [{i: 1, first: '2026-07-01', count: 12, watched: 1, played: '2026-07-05'}]});
        match('9023', 1, id, [1, 0]);
        // Began over a year ago with no end date: taken as over.
        id = subject('ひかりゆき', '光雪', {date: '2025-10-01', eps: 0, score: 6.5, votes: 90, tags: ['治愈', '日常'], source: '漫画', studios: ['工房乙'], directors: ['监督二'], broadcast: {start: '2025-10-01T12:00:00Z', period: 'P7D'}});
        anime.show({name: '光雪', original: 'ひかりゆき', tmdb: '9024', rating: 6.3, seasons: [{i: 1, first: '2025-10-01', count: 12}]});
        match('9024', 1, id, [1, 0]);
        // Ended last week by Bangumi's end date, though its last episode aired within three weeks.
        id = subject('たびねこ', '旅猫', {date: '2026-10-03', eps: 10, score: 7.7, votes: 600, tags: ['治愈', '搞笑'], source: '漫画', studios: ['画室己'], directors: ['监督六'], end: '2026-12-05T15:30:00Z', broadcast: {start: '2026-10-03T15:00:00Z', period: 'P7D'}});
        anime.show({name: '旅猫', original: 'たびねこ', tmdb: '9025', rating: 7.6, seasons: [{i: 1, first: '2026-10-03', count: 10, watched: 6, played: '2026-11-20'}]});
        match('9025', 1, id, [1, 10]); onAir(id, '2026-10-03', '2026-10-03T15:00:00Z', 10);
        // Every episode is in: over, with or without an end date.
        id = subject('うたのしま', '歌岛', {date: '2026-09-20', eps: 12, score: 7.0, votes: 480, tags: ['音乐', '日常'], source: '原创', studios: ['制作戊'], directors: ['监督五'], broadcast: {start: '2026-09-20T10:00:00Z', period: 'P7D'}});
        anime.show({name: '歌岛', original: 'うたのしま', tmdb: '9026', rating: 6.9, seasons: [{i: 1, first: '2026-09-20', count: 12}]});
        match('9026', 1, id, [1, 12]); onAir(id, '2026-09-20', '2026-09-20T10:00:00Z', 12, {carried: true});
        // A season with no Season item: its episodes say which season they are.
        anime.show({name: '岛之雨', original: 'しまのあめ', tmdb: '9027', rating: 6.1, seasons: [{i: 1, first: '2017-07-02', count: 12, rowless: true, added: '2022-06-06'}]});
        // A spread of older shows.
        const words = ['星', '海', '风', '夜', '光', '花', '雪', '城', '歌', '梦', '森', '羽'];
        for (let at = 0; at < 9; at++) {
            const year = 2014 + at + (at > 5 ? 2 : 0), month = pick([1, 4, 7, 10]), day = year + '-' + String(month).padStart(2, '0') + '-' + String(whole(1, 27)).padStart(2, '0');
            const count = pick([11, 12, 12, 13, 24]), name = pick(words) + pick(words) + '第' + (at + 1) + '话', watched = pick([0, 0, count, count, whole(1, count - 1)]);
            id = subject(name + ' JP', name, {date: day, eps: chance(0.8) ? count : count + 1, score: whole(58, 88) / 10, votes: chance(0.85) ? whole(60, 6000) : whole(5, 49), rank: whole(100, 5000), collects: whole(100, 9000),
                end: addDays(day, count * 7) + 'T15:00:00Z'});
            anime.show({name, original: name + ' JP', tmdb: String(9100 + at), rating: whole(55, 85) / 10, fav: chance(0.2), seasons: [{i: 1, first: day, count, watched, played: watched ? pick(['2026-10-20', '2026-03-01', '2025-06-06']) : undefined,
                added: pick(['2026-11-30', '2025-01-10', '2024-09-09']), local: chance(0.5)}]});
            if (at !== 4) match(String(9100 + at), 1, id, [1, count]);
        }
        // This quarter's shows the library does not have.
        for (const [name, start, from, count] of [
            ['未入库甲', '2026-10-07T15:30:00Z', '2026-10-07', 12], ['未入库乙', '2026-10-09T17:00:00Z', '2026-10-09', 12], ['未入库丙', '2026-10-11T08:30:00Z', '2026-10-11', 13],
            ['已播完丁', '2026-10-01T14:00:00Z', '2026-10-01', 8], ['未开播戊', '2026-12-25T14:00:00Z', '2026-12-25', 2], ['没有时间己', '', '2026-10-06', 12]]) {
            id = String(++subjectId);
            onAir(id, from, start, count, {name: name + ' JP', nameCn: name, image: 'https://img.example/' + id + '.jpg'});
        }
        // One with no episode this week: a break between two dated runs.
        id = String(++subjectId);
        schedule.items.push({subject: id, name: '停播庚 JP', nameCn: '停播庚', broadcast: {start: '2026-10-08T12:00:00Z', period: 'P7D'}, image: 'https://img.example/' + id + '.jpg',
            episodes: [1, 2, 3, 4, 5, 6, 7, 8].map(sort => ({sort, airdate: addDays('2026-10-08', (sort - 1) * 7)})).concat([{sort: 9, airdate: '2026-12-17'}, {sort: 10, airdate: ''}])});
    }

    // ---- the film library ----
    const films = library('22', '动画电影', 'movies');
    for (let at = 0; at < 14; at++) {
        const name = pick(['海', '风', '光', '雪', '梦']) + pick(['之城', '的约定', '与少年', '物语']) + (at + 1), day = (2012 + at) + '-' + String(whole(1, 12)).padStart(2, '0') + '-' + String(whole(1, 27)).padStart(2, '0');
        const tmdb = at === 3 ? '' : String(9500 + at);
        films.movie({name, original: name + ' JP', tmdb, day, local: chance(0.5), rating: whole(50, 88) / 10, minutes: whole(60, 140), created: pick(['2026-11-20', '2025-05-05', '2024-01-01']),
            genres: some(GENRES, whole(1, 3)), studios: some(['院线社一', '院线社二', '院线社三'], whole(0, 2)), directors: some(['导演甲', '导演乙', '导演丙'], whole(0, 2)), played: chance(0.5) ? pick(['2026-11-01', '2025-01-01']) : '', fav: chance(0.25)});
        if (tmdb && at % 4 !== 1) {
            const id = String(++subjectId);
            works.subjects[id] = {name: name + ' JP', nameCn: name, platform: '剧场版', date: day, eps: 1, score: whole(60, 90) / 10, rank: whole(50, 4000), votes: at === 6 ? 20 : whole(60, 8000), collects: whole(100, 9000),
                tags: some(TAGS, 3), source: pick(SOURCES), studios: at % 3 ? [pick(STUDIOS)] : [], directors: at % 3 ? [pick(DIRECTORS)] : [], aliases: [name + ' 剧场版'], summary: name + '的简介。'};
            works.movie[tmdb] = {subject: id, match: at === 9 ? 'medium' : 'high'};
        }
    }

    // ---- live action: the backend knows none of it ----
    const live = library('33', '看剧', 'tvshows');
    for (let at = 0; at < 6; at++) {
        const day = (2019 + at) + '-0' + (at + 2) + '-1' + at;
        live.show({name: '真人剧' + (at + 1), original: 'Drama ' + (at + 1), tmdb: String(9700 + at), rating: whole(60, 90) / 10, fav: at === 2,
            seasons: [{i: 1, first: day, count: 8 + at, watched: [0, 3, 8, 0, 12, 2][at], played: at === 5 ? '2026-11-28' : '2024-03-03', added: '2024-02-02'}].concat(at === 1 ? [{i: 2, first: '2026-11-04', count: 6, watched: 0}] : [])});
    }

    // ---- seasons whose cours lie years apart: TMDB counts them as one ----
    const across = library('44', '跨年番剧', 'tvshows');
    [['远行的人', ['2023-10-06', '2026-01-09']], ['山道赛车', ['2023-10-02', '2024-10-07', '2026-01-05']], ['雨夜列车', ['2026-10-07']], ['年年秋天', ['2025-10-08', '2026-10-07']]].forEach(([name, starts], at) => {
        const tmdb = String(9801 + at), days = starts.flatMap(start => Array.from({length: 12}, (unused, week) => addDays(start, week * 7)));
        across.show({name, original: name + ' JP', tmdb, rating: 7.5, seasons: [{i: 1, first: starts[0], count: days.length, days, watched: at ? 0 : 99, played: '2026-04-01'}]});
        starts.forEach((date, cour) => match(tmdb, 1, subject(name + ' JP ' + (cour + 1), name + ' ' + (cour + 1), {date}), [cour * 12 + 1, cour * 12 + 12]));
    });
    // Two seasons of one cour each, in the same two quarters.
    across.show({name: '雪国', original: '雪国 JP', tmdb: '9805', rating: 7.5, seasons: [{i: 1, first: '2023-10-04', count: 12}, {i: 2, first: '2026-01-07', count: 12}]});
    ['2023-10-04', '2026-01-07'].forEach((date, at) => match('9805', at + 1, subject('雪国 JP ' + (at + 1), '雪国 ' + (at + 1), {date}), [1, 12]));

    return {now: NOW, today, works: plain(works), schedule: plain(schedule), libraries: [anime, films, live].map(one => ({view: one.view, items: plain(one.lists)})), across: {view: across.view, items: plain(across.lists)}};
}

// ---- which subjects a season is -----------------------------------------------

// The backend lays a show's subjects out by TMDB's seasons; the library's own air dates have the last
// word (partsOfShow in native/animeIndex.js). One show to a case: its seasons as the library holds them
// ([number, premiere, [[episode, air day]…]]), what the backend answered for it, and the subjects each
// season ends up with.
const weekly = (first, from, to) => Array.from({length: to - from + 1}, (unused, at) => [from + at, addDays(first, at * 7)]);
const sameDay = (day, from, to) => weekly(day, from, to).map(([number]) => [number, day]);
const undated = (from, to) => weekly('2026-01-01', from, to).map(([number]) => [number, '']);
const part = (subject, from, to, began, grade = 'medium') => ({subject, episodes: [from, to], ...(began ? {airs: [began, addDays(began, (to - from) * 7)]} : {}), match: grade});
const listed = (subject, began) => ({subject, airs: [began, addDays(began, 77)]});
const PART_CASES = [
    {name: 'a part that began when its first episode aired stands',
        seasons: [[1, '2026-01-08', weekly('2026-01-08', 1, 12)]], answer: {seasons: {1: [part('801', 1, 12, '2026-01-07')]}}, expect: [[1, ['801']]]},
    {name: 'three weeks apart still stands, a month does not',
        seasons: [[1, '', weekly('2026-01-28', 1, 12)], [2, '', weekly('2026-08-10', 1, 12)]], answer: {seasons: {1: [part('801', 1, 12, '2026-01-07')], 2: [part('802', 1, 12, '2026-07-08')]}}, expect: [[1, ['801']], [2, []]]},
    {name: 'where the library lacks the first episodes, a weekly run is allowed for, and so is a release in one go',
        seasons: [[1, '', weekly('2026-02-11', 6, 12)], [2, '', sameDay('2026-07-08', 6, 12)], [3, '', weekly('2026-12-16', 6, 12)]],
        answer: {seasons: {1: [part('801', 1, 12, '2026-01-07')], 2: [part('802', 1, 12, '2026-07-08')], 3: [part('803', 1, 12, '2026-10-07')]}}, expect: [[1, ['801']], [2, ['802']], [3, []]]},
    {name: 'episodes shown ahead of the run do not unseat a part: most of the season aired where the run puts it',
        seasons: [[1, '2026-01-21', sameDay('2026-01-21', 1, 2).concat(weekly('2026-04-15', 3, 12))]], answer: {seasons: {1: [part('801', 1, 12, '2026-04-01')]}}, expect: [[1, ['801']]]},
    {name: 'nor do first episodes the server dates wrongly',
        seasons: [[1, '2025-10-02', weekly('2026-04-08', 1, 2).concat(weekly('2025-10-15', 3, 13))]], answer: {seasons: {1: [part('801', 1, 25, '2025-10-01')]}}, expect: [[1, ['801']]]},
    {name: 'a part dated from a later release, or given a wrong first day, stands by its last episode, a weekly run allowed for where the library lacks the last ones',
        seasons: [[1, '2026-01-10', [[1, '2026-01-10'], [2, '2026-06-06'], [3, '2026-12-05']]], [2, '2027-07-02', weekly('2027-07-02', 1, 11)]],
        answer: {seasons: {1: [{subject: '801', episodes: [1, 3], airs: ['2026-02-08', '2026-12-05'], match: 'medium'}], 2: [{subject: '802', episodes: [1, 13], airs: ['2027-06-03', '2027-09-24'], match: 'medium'}]}},
        expect: [[1, ['801']], [2, ['802']]]},
    {name: 'a sequel that began as the season ended stays out',
        seasons: [[1, '2026-01-08', weekly('2026-01-08', 1, 12)]], answer: {seasons: {1: [part('802', 1, 12, '2026-04-09')]}}, expect: [[1, []]]},
    {name: 'and half is not most: two of four episodes aired where the run puts them, the last long after it ended',
        seasons: [[1, '2025-09-20', [[1, '2025-09-20'], [2, '2025-12-20'], [3, '2025-12-27'], [4, '2026-09-26']]]],
        answer: {seasons: {1: [{subject: '801', episodes: [1, 4], airs: ['2025-12-13', '2026-05-02'], match: 'medium'}]}}, expect: [[1, []]]},
    {name: 'a later cour the library has no episode of is left out',
        seasons: [[1, '2026-01-08', weekly('2026-01-08', 1, 12)]], answer: {seasons: {1: [part('801', 1, 12, '2026-01-07'), part('802', 13, 24, '2026-07-08')]}}, expect: [[1, ['801']]]},
    {name: 'two cours in one season, both in the library',
        seasons: [[1, '2026-01-08', weekly('2026-01-08', 1, 12).concat(weekly('2026-07-09', 13, 24))]], answer: {seasons: {1: [part('801', 1, 12, '2026-01-07'), part('802', 13, 24, '2026-07-08')]}}, expect: [[1, ['801', '802']]]},
    {name: 'each cour kept as a season of its own',
        seasons: [[1, '2026-01-08', weekly('2026-01-08', 1, 12)], [2, '2026-07-09', weekly('2026-07-09', 1, 12)]], answer: {seasons: {1: [part('801', 1, 12, '2026-01-07'), part('802', 13, 24, '2026-07-08')]}}, expect: [[1, ['801']], [2, ['802']]]},
    {name: 'a season TMDB does not count takes the nearest of the subjects listed on the show, and the specials take none from it',
        seasons: [[0, '', [[1, '2026-01-09']]], [1, '', weekly('2025-01-09', 1, 12)], [2, '', weekly('2026-01-10', 1, 12)]],
        answer: {seasons: {1: [part('801', 1, 12, '2025-01-08')]}, others: [listed('803', '2026-01-02'), listed('804', '2026-01-09')]}, expect: [[1, ['801']], [2, ['804']]]},
    {name: 'one subject goes to one season',
        seasons: [[1, '', weekly('2025-01-09', 1, 12)], [2, '', weekly('2026-01-10', 1, 12)], [3, '', weekly('2026-01-12', 1, 12)]],
        answer: {seasons: {1: [part('801', 1, 12, '2025-01-08')]}, others: [listed('804', '2026-01-11')]}, expect: [[1, ['801']], [2, ['804']], [3, []]]},
    {name: 'an administrator\'s match is not questioned',
        seasons: [[1, '2026-01-08', weekly('2026-01-08', 1, 12)]], answer: {seasons: {1: [part('801', 1, 12, '2020-04-01', 'manual')]}}, expect: [[1, ['801']]]},
    {name: 'a guess stands like any other, and what is marked low never does',
        seasons: [[1, '', weekly('2026-01-08', 1, 12)], [2, '', weekly('2026-07-09', 1, 12)]], answer: {seasons: {1: [part('801', 1, 12, '2026-01-07', 'guess')], 2: [part('802', 1, 12, '2026-07-08', 'low')]}}, expect: [[1, ['801']], [2, []]]},
    {name: 'without air dates the season\'s premiere stands in; with neither, nothing is questioned',
        seasons: [[1, '2026-01-08', undated(1, 12)], [2, '', undated(1, 12)]], answer: {seasons: {1: [part('801', 1, 12, '2024-04-03')], 2: [part('802', 1, 12, '2024-10-02')]}}, expect: [[1, []], [2, ['802']]]},
    {name: 'a part the backend gives no start day for is not questioned',
        seasons: [[1, '2026-01-08', weekly('2026-01-08', 1, 12)]], answer: {seasons: {1: [part('801', 1, 12, '')]}}, expect: [[1, ['801']]]},
    {name: 'while the episodes are still being read, the backend\'s layout is taken as it is', complete: false,
        seasons: [[1, '2026-01-08', weekly('2026-01-08', 1, 12)]], answer: {seasons: {1: [part('801', 1, 12, '2024-04-03'), part('802', 13, 24, '2024-10-02')]}}, expect: [[1, ['801', '802']]]},
];
function partCases(A) {
    const clock = A.clockAt(NOW, A.zoneTime(ZONE));
    const subjects = Object.fromEntries(['801', '802', '803', '804'].map((id, at) => [id, {name: '作品' + (at + 1) + ' JP', nameCn: '作品' + (at + 1), platform: 'TV', date: '', eps: 12, score: 7, rank: 1000, votes: 500, collects: 900, tags: [], source: '',
        studios: [], directors: [], aliases: [], summary: ''}]));
    return PART_CASES.map(one => {
        // An episode is [number, air day, minute added, watched, minute last watched, last number it covers].
        const library = {id: 'L', name: '', type: 'tvshows', complete: one.complete !== false, series: [{id: '1', n: '剧', o: '', s: '剧', y: 2026, p: '', r: 0, tmdb: '77', dc: '2026-01-01T00:00', img: '', bd: '', ud: null,
            seasons: one.seasons.map(([i, p, episodes]) => ({i, id: 's' + i, p, img: '', eps: episodes.map(([number, day]) => [number, day, '2026-01-01T00:00', 0, '', 0])}))}]};
        const works = {tv: {77: one.answer}, movie: {}, subjects, names: {}};
        const built = A.build(library, works, clock).cards[0].seasons;
        // seasons: as in the cards of the indexes below, [number, [[the part's first day, its subject or ''], …]].
        return {name: one.name, library, works, expect: one.expect, seasons: built.map(season => [season.i, season.parts.map(found => [found.first, found.subject ? found.subject.id : ''])])};
    });
}

// ---- the answers --------------------------------------------------------------

const CARD = ['kind', 'id', 'library', 'name', 'original', 'sortName', 'year', 'img', 'backdrop', 'tmdb', 'tmdbRating', 'created', 'fav', 'genres', 'minutes', 'premiere', 'specials', 'count', 'files', 'watched', 'unwatched',
    'lastPlayed', 'lastAdded', 'lastAired', 'airing', 'my', 'score', 'rank', 'votes', 'collects', 'tags', 'studios', 'directors', 'source', 'nameCn', 'aliases', 'summary', 'next', 'matched'];
const SEASON = ['i', 'id', 'img', 'first', 'count', 'files', 'maxIndex', 'lastAired', 'lastCreated', 'lastPlayed', 'watched', 'unwatched', 'expected', 'lastNumber', 'missing', 'airing', 'upcoming', 'weekday', 'time', 'clock', 'late',
    'minutes', 'subjectId', 'score', 'rank', 'votes'];
const only = (from, keys) => Object.fromEntries(keys.map(key => [key, from[key]]));
const cardOf = card => ({...only(card, CARD), latest: card.latest ? card.latest.i : null,
    seasons: card.seasons.map(season => ({...only(season, SEASON), parts: season.parts.map(part => [part.first, part.subject ? part.subject.id : '']), quarters: season.quarters.map(quarter => quarter.key), matches: season.matches.map(one => one.id)}))});

// The rows a library is assembled from, as the index keeps them.
function rowsOf(A, items) {
    return {series: items.series.map(A.rows.series), seasons: items.seasons.map(A.rows.season), episodes: items.episodes.map(A.rows.episode), movies: items.movies.map(A.rows.movie), strayTmdb: items.strayTmdb};
}

const indexCase = (A, index, plan) => ({...plan, today: index.clock.today, enriched: index.enriched, complete: index.complete, cards: index.cards.map(cardOf),
    facets: index.facets.map(facet => ({key: facet.key, label: facet.label, level: facet.level, open: Boolean(facet.open), all: Boolean(facet.all), single: Boolean(facet.single), shown: facet.shown || 0, columns: facet.columns || 0,
        note: facet.note || '', options: facet.options.map(option => [option.value, option.label, option.hint || ''])})),
    presets: plain(A.presets(index))});

function make() {
    const A = load(), data = fixture(), {whole, some} = randomness(20261210);
    const cases = {version: 1, now: data.now, zone: ZONE, today: data.today};

    cases.days = ['2026-01-09T00:00:00.0000000Z', '2026-01-08T16:00:00.0000000Z', '2026-01-09T00:00:00Z', '2026-01-09T00:00:00.000+00:00', '2026-01-09T08:00:00.0000000+08:00', '2026-01-09', '2025-12-31T16:00:00.0000000Z',
        '2024-02-28T16:00:00.0000000Z', '2024-02-29T12:00:00.0000000Z', '', null, 'not a date'].map(value => [value, A.day(value)]);
    cases.minutes = ['2026-01-08T16:32:11.1230000Z', '2026-01-08T16:32', '', null].map(value => [value, A.minute(value)]);
    cases.quarters = ['2026-01-01', '2026-03-19', '2026-03-20', '2026-03-31', '2026-04-01', '2026-06-19', '2026-06-20', '2026-07-15', '2026-09-20', '2026-10-05', '2026-12-19', '2026-12-20', '2026-12-31']
        .map(value => { const quarter = A.quarterOf(value); return [value, quarter.key, quarter.label]; });
    cases.slots = [];
    for (const zone of [ZONE, OTHER_ZONE, 'Asia/Tokyo', 'UTC'])
        for (const start of ['2026-10-03T16:30:00Z', '2026-10-07T14:00:00Z', '2026-10-07T20:59:00Z', '2026-10-07T21:00:00Z', '2026-10-04T15:59:00Z', '2026-10-04T16:00:00.000Z', '2026-03-08T09:30:00Z', '2026-11-01T08:30:00Z', '', 'x'])
            for (const near of [null, data.now]) cases.slots.push([zone, start, near, plain(A.slotOf(start, A.zoneTime(zone), near))]);
    cases.daysBetween = [['2026-12-09', '2026-11-18'], ['2026-03-09', '2026-03-07'], ['2024-03-01', '2024-02-28'], ['2026-01-01', '2026-12-31']].map(([later, earlier]) => [later, earlier, A.daysBetween(later, earlier)]);

    // The rows kept of Emby's items: the first and last few of each kind.
    cases.rows = [];
    const libraries = data.libraries.map(({view, items}) => {
        for (const [kind, list] of [['series', items.series], ['season', items.seasons], ['episode', items.episodes], ['movie', items.movies]])
            for (const item of list.slice(0, 3).concat(list.slice(-2))) cases.rows.push({kind, item, row: plain(A.rows[kind](item))});
        return {view, lists: plain(rowsOf(A, items))};
    });
    // The same anime library while its episodes are still being read: seasons, and what aired in the last 120 days.
    const since = new Date(data.now - 120 * 86400e3).toISOString().slice(0, 10);
    libraries.push({view: libraries[0].view, lists: {...libraries[0].lists, episodes: libraries[0].lists.episodes.filter(row => row.v[1] >= since), complete: false}});
    // Lists come in no particular order.
    cases.libraries = libraries.map(({view, lists}) => {
        const mixed = {...lists, series: some(lists.series, lists.series.length), seasons: some(lists.seasons, lists.seasons.length), episodes: some(lists.episodes, lists.episodes.length), movies: some(lists.movies, lists.movies.length)};
        return {view, lists: mixed, strays: plain(A.strays(mixed)), assembled: plain(A.assemble(view, mixed))};
    });
    cases.works = data.works;
    cases.schedule = data.schedule;
    cases.parts = partCases(A);

    // [library, with the backend's data, time zone, choices drawn]
    const plans = [[0, true, ZONE, 44], [0, false, ZONE, 14], [1, true, ZONE, 16], [1, false, ZONE, 8], [2, true, ZONE, 4], [0, true, OTHER_ZONE, 6], [3, true, ZONE, 10]];
    cases.indexes = [];
    cases.queries = [];
    cases.schedules = [];
    plans.forEach(([at, backed, zone, count], number) => {
        const library = A.assemble(cases.libraries[at].view, cases.libraries[at].lists), clock = A.clockAt(data.now, A.zoneTime(zone));
        const index = A.build(library, backed ? data.works : null, clock);
        cases.indexes.push(indexCase(A, index, {library: at, works: backed, zone}));
        // Nothing chosen, every option on its own, then choices in two to four groups at once.
        const selections = [{}];
        for (const facet of index.facets) for (const option of facet.options.slice(0, number ? 3 : facet.open ? 4 : 99)) selections.push({[facet.key]: [option.value]});
        const every = selections.length;
        for (let drawn = 0; drawn < count; drawn++) {
            const selection = {};
            for (const facet of some(index.facets, whole(2, 4))) selection[facet.key] = some(facet.options, facet.single ? 1 : whole(1, 2)).map(option => option.value);
            selections.push(selection);
        }
        selections.push({year: ['2025'], quarter: ['7']}, {my: ['following', 'shelved']}, {my: ['nothing'], nowhere: ['1']});
        const ids = index.cards.map(card => card.id);
        selections.forEach((selection, nth) => {
            // Some with a search's hits as well.
            const allowed = nth >= every && nth % 5 === 0 ? some(ids, Math.ceil(ids.length * 0.6)).sort() : null;
            const result = A.query(index, selection, allowed && new Set(allowed));
            const entry = {index: number, selection, allowed, list: result.list.map(found => [found.card.id, found.season ? found.season.i : null]), counts: Object.fromEntries([...result.counts].map(([key, row]) => [key, [...row]]))};
            if (nth % 4 === 0 || (nth >= every && nth % 2 === 0)) {
                entry.sorts = {};
                for (const rule of A.SORTS) {
                    if (rule.value === 'name' || (rule.enriched && !index.enriched)) continue;
                    const sorted = A.sort(result.list.slice(), rule.value, {enriched: index.enriched, selection});
                    entry.sorts[rule.value] = rule.value === 'premiere' ? sorted.map(found => [found.card.id, found.premiere, A.groupOf(found.premiere)]) : sorted.map(found => found.card.id);
                }
            }
            if (nth % 6 === 0) entry.views = result.list.map(found => plain(A.view(found, {enriched: index.enriched, selection, complete: index.complete})));
            cases.queries.push(entry);
        });
        // The tags' switch (单选 / 同时满足 / 满足其一): "any" with one tag is how the
        // wall asks while tags go one at a time, so a tag's number is what is left
        // with it in place of the chosen one. Picked, not drawn: the draws above stay as they were.
        const tags = index.facets.find(facet => facet.key === 'tag'), other = index.facets.find(facet => facet.key !== 'tag' && facet.level !== 'season' && facet.options.length);
        if (tags && tags.options.length >= 3) {
            const [first, second, third] = tags.options.map(option => option.value), half = ids.slice(0, Math.ceil(ids.length / 2)).sort();
            const moded = [[{tag: [first]}, 'any'], [{tag: [first]}, 'all'], [{tag: [first, second]}, 'any'], [{tag: [first, second]}, 'all'], [{tag: [first, second, third]}, 'any'], [{}, 'all'], [{}, 'any']];
            if (other) moded.push([{tag: [first, second], [other.key]: [other.options[0].value]}, 'any'], [{tag: [second, third], [other.key]: [other.options[0].value]}, 'all']);
            moded.push([{tag: [second]}, 'any', half], [{tag: [first, third]}, 'any', half]);
            for (const [selection, mode, allowed = null] of moded) {
                const result = A.query(index, selection, allowed && new Set(allowed), {tag: mode});
                cases.queries.push({index: number, selection, allowed, modes: {tag: mode}, list: result.list.map(found => [found.card.id, found.season ? found.season.i : null]),
                    counts: Object.fromEntries([...result.counts].map(([key, row]) => [key, [...row]]))});
            }
        }
        if (index.type !== 'tvshows') return;
        for (const [mine, all] of [[false, false], [true, false], [false, true], [true, true]]) {
            const model = A.schedule(index, index.enriched ? data.schedule : null, {mine, all});
            const told = item => ({at: item.at, title: item.title, minutes: item.minutes, time: item.time, timeTitle: item.timeTitle,
                number: item.number, state: item.state, card: item.card ? item.card.id : null, season: item.season ? item.season.i : null, mine: item.mine, carried: item.carried, poster: item.poster, image: item.image, subjectId: item.subjectId});
            cases.schedules.push({index: number, mine, all, enriched: model.enriched, quarter: model.quarter, totals: model.totals, finished: model.finished, later: model.later,
                beside: {finished: model.beside.finished.map(told), later: model.beside.later.map(told)},
                week: model.week.map(day => ({weekday: day.weekday, day: day.day, today: day.today, past: day.past, items: day.items.map(told)}))});
        }
    });

    // A year and a quarter hold for one and the same cour. Picked, not drawn, and last: the draws above stay as they were.
    {
        const {view} = data.across, lists = plain(rowsOf(A, data.across.items)), library = A.assemble(view, lists), number = cases.indexes.length;
        const index = A.build(library, data.works, A.clockAt(data.now, A.zoneTime(ZONE)));
        cases.indexes.push(indexCase(A, index, {library: cases.libraries.length, works: true, zone: ZONE}));
        cases.libraries.push({view, lists, strays: plain(A.strays(lists)), assembled: plain(library)});
        for (const selection of [{year: ['2026'], quarter: ['10']}, {year: ['2026'], quarter: ['1']}, {year: ['2023'], quarter: ['10']}, {year: ['2024'], quarter: ['1']}, {year: ['2024', '2026'], quarter: ['10']},
            {year: ['2026'], quarter: ['1', '10']}, {year: ['2026']}, {quarter: ['10']}, {year: ['2026'], quarter: ['10'], air: ['finished']}, {year: ['2026'], quarter: ['10'], my: ['done']}, {year: ['2023'], quarter: ['1'], air: ['airing']}]) {
            const result = A.query(index, selection), sorted = A.sort(result.list.slice(), 'premiere', {enriched: index.enriched, selection});
            cases.queries.push({index: number, selection, allowed: null, list: result.list.map(found => [found.card.id, found.season ? found.season.i : null]), counts: Object.fromEntries([...result.counts].map(([key, row]) => [key, [...row]])),
                sorts: {premiere: sorted.map(found => [found.card.id, found.premiere, A.groupOf(found.premiere)])}, views: result.list.map(found => plain(A.view(found, {enriched: index.enriched, selection, complete: index.complete})))});
        }
    }
    return plain(cases);
}

// One case to a line, so a change of a rule shows as the lines it changed.
function serialize(cases) {
    const parts = Object.entries(cases).map(([key, value]) => Array.isArray(value) && value.length && typeof value[0] === 'object' && value[0] !== null
        ? JSON.stringify(key) + ': [\n' + value.map(item => '  ' + JSON.stringify(item)).join(',\n') + '\n]' : JSON.stringify(key) + ': ' + JSON.stringify(value));
    return '{\n' + parts.join(',\n') + '\n}\n';
}

module.exports = {make, fixture, rowsOf, load, partCases, FILE, ZONE, OTHER_ZONE, NOW};

if (require.main === module) {
    const args = Object.fromEntries(process.argv.slice(2).map(arg => arg.replace(/^--/, '').split('=')));
    const cases = make(), out = args.out || FILE;
    fs.mkdirSync(path.dirname(out), {recursive: true});
    fs.writeFileSync(out, serialize(cases));
    console.log(`${path.relative(root, out)}: ${cases.libraries.length} libraries, ${cases.indexes.length} indexes (${cases.indexes.map(index => index.cards.length).join(', ')} cards), `
        + `${cases.queries.length} queries, ${cases.schedules.length} schedules, ${Math.round(fs.statSync(out).size / 1024)} KB`);
}

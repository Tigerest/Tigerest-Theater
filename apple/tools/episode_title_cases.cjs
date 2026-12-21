#!/usr/bin/env node
'use strict';

// Writes what `episodeTitle` of native/homeGallery.js answers for made-up
// episode names. AppleCore's Swift port must give the same answers
// (EmbyHomeDataTests.swift reads the file), so run this again after
// changing that function:
//
//   node apple/tools/episode_title_cases.cjs
//
// --cases and --seed change the size and the random choices; --out writes
// elsewhere, for a larger one-off comparison (EPISODE_TITLE_CASES=<file>).
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const root = path.join(__dirname, '../..');
const args = Object.fromEntries(process.argv.slice(2).map(arg => arg.replace(/^--/, '').split('=')));
const CASES = Number(args.cases) || 240;
const out = args.out || path.join(root, 'apple/Core/Tests/AppleCoreTests/Fixtures/episode-title-cases.json');

// The script builds no page before a gallery is made; what it touches while loading stands in here.
const context = {console, MutationObserver: class { observe() {} disconnect() {} }, matchMedia: () => ({matches: false, addEventListener() {}}),
    addEventListener() {}, setTimeout: () => 0, clearTimeout() {}, document: {addEventListener() {}, documentElement: {}, body: null, head: null}};
context.window = context;
vm.createContext(context);
vm.runInContext(fs.readFileSync(path.join(root, 'native/homeGallery.js'), 'utf8'), context, {filename: 'homeGallery.js'});
const {episodeTitle} = context.TigerestHomeGallery;

// mulberry32: the same choices on every run.
let state = Number(args.seed) || 20261220;
function random() {
    state = (state + 0x6d2b79f5) | 0;
    let t = Math.imul(state ^ (state >>> 15), 1 | state);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
}
const pick = list => list[Math.floor(random() * list.length)];
const chance = odds => random() < odds;
const pad = (number, width) => String(number).padStart(width, '0');

const SHOWS = ['灯火之海', 'Sea of Lamps', 'Sea.of.Lamps', 'ランプの海', '灯火之海 2', 'S4 League', 'Class7E'];
const IDS = ['', '', ' [tmdbid=100001]', ' {tmdb-100001}', ' (tvdbid=7)', ' [IMDB = tt1234567]', ' {imdbid-tt1}', ' [组名]'];
const TITLES = ['', '', '冬日的约定', 'A Winter Promise', 'A.Winter.Promise', 'A Web of Lights', '第二封信', '2160 盏灯', 'Episode 3.5', '雨　夜', '海 (前篇)', 'x264', '4K 修复的记忆', 'Pokémon', '👨‍👩‍👧 的夜'];
const RELEASES = ['', '', '', ' 1080p WEB-DL', '.1080p.WEB-DL.x265-GROUP', ' [BD 1080p]', ' 2160p HDR10 {字幕组}', '.BluRay', ' - 720p', ' WebRip AAC', ' H.264', ' 10bit', ' UHD'];
const TAILS = ['', '', '', '.mkv', '.mp4', '.strm', '.M2TS', '.txt'];
const SPLIT = [' - ', ' ', '.', '_', ' – ', ' — ', '  '];

function made() {
    const season = Math.floor(random() * 4), number = 1 + Math.floor(random() * 130);
    // Now and then the name counts differently from the server.
    const named = chance(.12) ? number + 1 : number, inSeason = chance(.12) ? season + 1 : season;
    const code = pick(['S', 's']) + pad(inSeason, pick([1, 2, 2, 3])) + pick(['', '', '', ' ', '.', '_']) + pick(['E', 'e']) + pad(named, pick([1, 2, 2, 3]));
    const again = chance(.4) ? pick(['第' + named + '集', '第' + pad(named, 2) + '话', '第 ' + named + ' 話', '第' + (named + 1) + '集']) : '';
    const body = [again, pick(TITLES)].filter(Boolean).join(pick(SPLIT));
    const name = chance(.1) ? pick(['第' + number + '话 冬日', '冬日的约定', '冬日的约定' + pick(IDS), '  ', 'EP' + number, ''])
        : pick(SHOWS) + (chance(.4) ? ' (2023)' : '') + pick(IDS) + pick(SPLIT) + code + (body && pick(SPLIT) + body) + pick(RELEASES) + pick(TAILS);
    const item = {Name: name, IndexNumber: number, ParentIndexNumber: season};
    if (chance(.08)) delete item.ParentIndexNumber;
    if (chance(.05)) delete item.IndexNumber;
    return item;
}

const cases = Array.from({length: CASES}, made).map(item => ({item, title: episodeTitle(item)}));
fs.writeFileSync(out, JSON.stringify({cases}, null, 1) + '\n');
const changed = cases.filter(one => one.title !== String(one.item.Name).trim()).length;
console.log(`${cases.length} names, ${changed} of them cleaned, ${cases.filter(one => !one.title).length} left without a title: ${path.relative(process.cwd(), out)}`);

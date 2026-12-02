#!/usr/bin/env node
'use strict';

// Writes what native/librarySearch.js answers for a made-up library and a set
// of searches. AppleCore's Swift port of the search must give the same
// answers (LibrarySearchTests.swift reads the file), so run this again after
// changing native/librarySearch.js or the tables:
//
//   node apple/tools/library_search_cases.cjs
//
// --titles, --cases and --seed change the size and the random choices; --out
// writes elsewhere, for a larger one-off comparison (LIBRARY_SEARCH_CASES=<file>).
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const root = path.join(__dirname, '../..');
const args = Object.fromEntries(process.argv.slice(2).map(arg => arg.replace(/^--/, '').split('=')));
const TITLES = Number(args.titles) || 400, CASES = Number(args.cases) || 320;
const out = args.out || path.join(root, 'apple/Core/Tests/AppleCoreTests/Fixtures/library-search-cases.json');

const context = {console: {info() {}, warn() {}}, setTimeout: () => 0, clearTimeout() {}, setInterval: () => 0, clearInterval() {}, jmpInfo: {settings: {main: {}}}};
context.window = context;
vm.createContext(context);
for (const name of ['librarySearchData.js', 'librarySearch.js'])
    vm.runInContext(fs.readFileSync(path.join(root, 'native', name), 'utf8'), context, {filename: name});
const {fold, TitleIndex, searchTables} = context.TigerestLibrarySearch;
const tables = searchTables();

// mulberry32: the same choices on every run.
let state = Number(args.seed) || 20261202;
function random() {
    state = (state + 0x6d2b79f5) | 0;
    let t = Math.imul(state ^ (state >>> 15), 1 | state);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
}
const pick = list => list[Math.floor(random() * list.length)];
const chance = odds => random() < odds;
const times = (count, make) => Array.from({length: count}, make);

// Characters with a reading, most of them common; the variants the fold table knows; other scripts.
const read = [];
for (let slot = 0; slot < tables.readings.length; slot++) if (tables.readings[slot]) read.push(String.fromCharCode(0x3007 + slot));
const common = Array.from('的一是不了人我在有他这中大来上国个到说们为子和你地出道也时年得就那要下以生会自着去之过家学对可她里后小么心多天而能好都然没日于起还发成事只作当想看文无开手十用主行方又如前所本见经头面公同三已老从动两长知民样现分将外但身些与高意进把法此实回二理美点月明其种声全工己话儿者向情部正名定女问力机给等几很业最间新什打便位因重被走电四第门相次东政海口使教西再平真听世气信北少关并内加化由却代军产入先山五太水万市眼体别处总才场师书比住员九笑性通目华报立马命张活难神数件安表原车白应路期叫死常提感金何更反合放做系计或司利受光王果亲界及今京务制解各任至清物台象记边共风战干接它许八特觉望直服毛林题建南度统色字请交爱让认算论百吃义科怎元社术结六功指思非流每青管夫连远资队带花快条院变联言权往展该领传近留红治决周保达办运武半候七必城父强步完革深区即求品士转量空甚众技轻程告江语英基派满式李息写呢识极令黄德收脸钱党倒未持取设始版双历越史商千片容研像找友孩站广改议形委早房音火际则首单据导影失拿网香似斯专石若兵弟谁校读志飞观争究包组造落视济喜离虽坏段终剧场巨击鲁修航绿皮森庆乾隆芸汐零异闻录篇叛');
const variants = Array.from(tables.fold.keys());
const kana = Array.from('のをはがにでとしてるいうえおかきくけこさすせそたちつなぬねひふへほまみむめもやゆよらりれろわんアイウエオカキクケコサシスセソタチツテトナニヌネノルレロー');
const latin = ['the', 'Dark', 'Knight', 'Re', 'ONE', 'PIECE', 'Pokémon', 'Movie', 'Zero', 'Über', 'Ａ', 'ＸＹ', 'Ⅲ', 'ǅ', 'ΟΔΟΣ', 'İstanbul', 'ﬁlm', 'Straße', 'Ångström', 'naïve', 'Привет', '한국', 'ｶﾞﾝﾀﾞﾑ', 'x²', '３', '2001', '７'];
const marks = [' ', ' ', ':', '：', '・', '!', '！', '-', '—', '。', '、', '【', '】', '(', ')', '～', '　', '…', '\'', '’'];
const types = ['Movie', 'Movie', 'Series', 'Series', 'BoxSet', 'Video', 'Episode'];

function han() { return chance(0.86) ? pick(common) : chance(0.6) ? pick(variants) : pick(read); }
function title() {
    let text = '';
    for (let part = 1 + Math.floor(random() * 3); part > 0; part--) {
        const kind = random();
        if (kind < 0.72) text += times(1 + Math.floor(random() * 5), han).join('');
        else if (kind < 0.84) text += pick(latin) + (chance(0.4) ? ' ' + pick(latin) : '');
        else if (kind < 0.93) text += times(1 + Math.floor(random() * 4), () => pick(kana)).join('');
        else text += String(Math.floor(random() * 30));
        if (part > 1 || chance(0.15)) text += pick(marks);
    }
    return text;
}
const works = times(TITLES, (_, at) => {
    const name = title();
    return {Id: String(1000 + at), Type: pick(types), Name: name, OriginalTitle: chance(0.3) ? (chance(0.2) ? name : title()) : ''};
});
// A few close neighbours, so that ranking has something to order.
for (const [at, name] of ['时间', '事件', '时件', '时间旅行', '云霄', '云溪', '芸汐传', '月下', '居人', 'Juren', '巨人', '进击的巨人', '進撃の巨人', '长安三万里', '長安十二時辰'].entries())
    works.push({Id: String(100 + at), Type: at % 2 ? 'Series' : 'Movie', Name: name, OriginalTitle: ''});
const index = TitleIndex.fromItems(works);

const readingsOf = char => tables.readings[char.charCodeAt(0) - 0x3007];
const initial = name => /^[zcs]h/.test(name) && chance(0.6) ? name.slice(0, 2) : name[0];
function piece(text, least = 1, most = 4) {
    const chars = Array.from(text);
    if (!chars.length) return '';
    const size = Math.min(chars.length, least + Math.floor(random() * (most - least + 1)));
    const from = Math.floor(random() * (chars.length - size + 1));
    return chars.slice(from, from + size).join('');
}
// The way a title could be typed in pinyin: whole syllables, initials, a mix, the last syllable unfinished.
function pinyin(text, style) {
    const chars = Array.from(fold(text));
    return chars.map((char, at) => {
        const list = readingsOf(char);
        if (!list) return char;
        const name = pick(list);
        if (style === 'initials' || (style === 'mixed' && chance(0.5))) return initial(name);
        if (style === 'partial' && at === chars.length - 1 && name.length > 1) return name.slice(0, 1 + Math.floor(random() * (name.length - 1)));
        return name;
    }).join('');
}
// The same sounds in other characters.
function sounding(text, changes) {
    const chars = Array.from(text);
    for (let tries = 0; tries < 12 && changes > 0; tries++) {
        const at = Math.floor(random() * chars.length), list = readingsOf(chars[at]);
        if (!list) continue;
        const others = tables.sounds.get(pick(list)).map(slot => String.fromCharCode(0x3007 + slot));
        chars[at] = pick(others);
        changes--;
    }
    return chars.join('');
}
const unfolded = new Map(Array.from(tables.fold, ([from, to]) => [to, from]));
const traditional = text => Array.from(text, char => chance(0.7) && unfolded.get(char) || char).join('');

const makers = [
    work => piece(work.Name, 1, 5),
    work => piece(work.Name, 2, 3),
    work => piece(work.OriginalTitle || work.Name, 2, 6),
    work => traditional(piece(work.Name, 2, 4)),
    work => pinyin(piece(work.Name, 2, 5), 'whole'),
    work => pinyin(piece(work.Name, 2, 6), 'initials'),
    work => pinyin(piece(work.Name, 2, 5), 'mixed'),
    work => pinyin(piece(work.Name, 2, 4), 'partial'),
    work => pinyin(work.Name, 'initials'),
    work => sounding(piece(work.Name, 2, 4), 1),
    work => sounding(piece(work.Name, 3, 5), 2),
    work => sounding(work.Name, 4),
    work => piece(work.Name, 1, 3) + pick([' ', '  ', '　', '\t']) + piece(work.Name, 1, 3),
    work => pinyin(piece(work.Name, 2, 3), 'whole') + ' ' + piece(work.Name, 1, 2),
    // As an input method sends what it has not yet turned into characters: a space after every syllable.
    work => Array.from(fold(piece(work.Name, 2, 5)), char => { const list = readingsOf(char); return list ? pick(list)[0] : char; }).join(' '),
    work => Array.from(fold(piece(work.Name, 2, 4)), char => { const list = readingsOf(char); return list ? pick(list) : char; }).join(' '),
    work => Array.from(fold(piece(work.Name, 2, 4)), (char, at) => { const list = readingsOf(char); return list ? (at % 2 ? pick(list)[0] : pick(list)) : char; }).join(' '),
    work => sounding(piece(work.Name, 2, 3), 1) + ' ' + sounding(piece(work.Name, 2, 3), 1),
    work => piece(work.Name, 1, 2) + piece(pick(works).Name, 1, 2),
    work => piece(work.Name, 2, 4).toUpperCase(),
    () => pick(['de', 'yi', 'sh', 'zh', 'j', '3', '20', 'a', 'x2', 'the', 'ΟΔΟΣ', 'οδοσ', 'ISTANBUL', 'film', 'strasse', 'ガンダム', '한국', '   ', '。', '']),
    () => times(2 + Math.floor(random() * 3), () => pick(common)).join(''),
    () => times(2 + Math.floor(random() * 5), () => pick('abcdefghijklmnopqrstuwxyz')).join('')
];
const filters = [null, null, null, ['Movie'], ['Series'], ['Movie', 'Series', 'Video'], ['BoxSet', 'Series'], ['Episode'], ['MusicAlbum']];
const cases = [];
const seen = new Set();
for (let tries = 0; cases.length < CASES && tries < CASES * 20; tries++) {
    const term = makers[tries % makers.length](pick(works)), kinds = pick(filters), limit = pick([200, 200, 200, 50, 5, 1]);
    const key = JSON.stringify([term, kinds, limit]);
    if (seen.has(key)) continue;
    seen.add(key);
    const {positions, typed} = index.match(term, {types: kinds, limit});
    // Mostly searches that find something; a share of those that do not.
    if (!positions.length && !chance(0.25)) continue;
    cases.push({term, ...(kinds ? {types: kinds} : {}), limit, ids: Array.from(positions, position => index.ids[position]), typed});
}
const strings = [...works.flatMap(work => [work.Name, work.OriginalTitle]), ...latin, ...marks, 'ǅ', 'ΣΑΣ', 'ΟΔΟΣ ', 'İ', 'é', 'é', 'ｅ́', '㌀', '①', '²', '½', '𝐀', '𠀀', '👍', 'a‍b', 'A\tB\nC', ' x ', 'ℌ', 'ſ', 'ẞ', 'Ǆ', 'ϓ', 'ά', 'が', 'ｶﾞ', '漢字', '髙', '﨑'];
const folds = [...new Set(strings)].filter(Boolean).map(text => [text, fold(text)]);

const result = {tables: tables.version, titles: works.map(work => [work.Id, work.Type, work.Name, work.OriginalTitle]), cases, folds};
fs.writeFileSync(out, JSON.stringify(result) + '\n');
const hits = cases.filter(entry => entry.ids.length).length;
console.log(`${out}: ${works.length} titles, ${cases.length} searches (${hits} with results), ${folds.length} folded strings, ${fs.statSync(out).size} bytes`);

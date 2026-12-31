(function () {
    'use strict';

    // The poster wall's own picture of a library. Emby keeps a show as a
    // series, its seasons and their episodes, and knows what the signed-in
    // user has watched; the backend adds what Bangumi knows about each season
    // (docs/backend-anime-metadata.md). This file turns the two into cards and
    // does every filter, count and sort, and the weekly schedule, on the device.
    //
    // This part only computes: no network, no storage, no page. The Apple TV
    // client carries the same rules in Swift and is checked against cases
    // generated from here (apple/tools/anime_index_cases.cjs), so a change of
    // a rule needs those cases generated again and committed with it;
    // tests/test_anime_index.js fails until they are.
    //
    // Texts are compared by their UTF-16 code units (JavaScript's < on
    // strings) everywhere but in the order by name, and every sort below has
    // a last key that leaves no two items equal, so the results do not depend
    // on the platform's sort.

    const DAY = 86400e3, HOUR = 3600e3;
    const SEASON_NAMES = {1: '冬', 4: '春', 7: '夏', 10: '秋'};
    const WEEKDAYS = ['周日', '周一', '周二', '周三', '周四', '周五', '周六'];
    const WEEK_ORDER = [1, 2, 3, 4, 5, 6, 0];
    const DAY_STARTS = 5;                   // the schedule's day runs 05:00 to 05:00
    const AIRING_WINDOW = 21;               // days since the newest episode aired
    const RUNNING_WINDOW = 200;             // days a broadcast without an end date is taken to run
    const KEEPS_UP = 120;                   // days since anything in it was broadcast: a quarter, and the weeks before the next one begins
    const FOLLOWING_WINDOW = 90;            // days since the user last watched it
    const NEW_WINDOW = 14;                  // days an unwatched episode counts as new
    const VOTES = 50;                       // a Bangumi score with fewer votes is not shown
    const MATCHED_SHARE = 0.2;              // a library with a smaller share of matched works is shown from Emby alone

    const pad = number => String(number).padStart(2, '0');
    const text = (a, b) => a < b ? -1 : a > b ? 1 : 0;
    const whole = value => Number.isInteger(value);

    // ---- days and clocks -----------------------------------------------------

    // A day is the text 'YYYY-MM-DD' and days are compared as texts. Arithmetic
    // on them goes through UTC, so no time zone and no change of clocks moves one.
    const dayAt = day => Date.UTC(Number(day.slice(0, 4)), Number(day.slice(5, 7)) - 1, Number(day.slice(8, 10)));
    const dayText = ms => new Date(ms).toISOString().slice(0, 10);
    const daysBetween = (later, earlier) => Math.round((dayAt(later) - dayAt(earlier)) / DAY);
    const weekdayOf = day => new Date(dayAt(day)).getUTCDay();
    const addDays = (day, count) => dayText(dayAt(day) + count * DAY);
    const maxOf = (list, pick) => list.reduce((best, item) => { const value = pick(item); return value > best ? value : best; }, '');

    // Emby writes an air date as midnight UTC or as the server's own midnight
    // (16:00 the day before, for UTC+8). Half a day on, both fall on the day meant.
    const day = value => { const ms = Date.parse(value || ''); return Number.isFinite(ms) ? dayText(ms + 12 * HOUR) : ''; };
    const minute = value => value ? String(value).slice(0, 16) : '';

    // What a moment is on this device's clock. Tests and the cross-check with
    // Swift pass zoneTime(name) instead, so their results hold on any machine.
    const deviceTime = ms => {
        const at = new Date(ms);
        return {year: at.getFullYear(), month: at.getMonth() + 1, date: at.getDate(), hours: at.getHours(), minutes: at.getMinutes(), weekday: at.getDay()};
    };
    const zoneTime = zone => {
        const format = new Intl.DateTimeFormat('en-US', {timeZone: zone, hourCycle: 'h23', year: 'numeric', month: 'numeric', day: 'numeric', hour: 'numeric', minute: 'numeric', weekday: 'short'});
        const days = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
        return ms => {
            const parts = Object.fromEntries(format.formatToParts(new Date(ms)).map(part => [part.type, part.value]));
            return {year: Number(parts.year), month: Number(parts.month), date: Number(parts.day), hours: Number(parts.hour) % 24, minutes: Number(parts.minute), weekday: days.indexOf(parts.weekday)};
        };
    };
    const localDay = at => at.year + '-' + pad(at.month) + '-' + pad(at.date);
    const clockAt = (now = Date.now(), local = deviceTime) => ({now, today: localDay(local(now)), local});

    // A show that starts in the last days of March, June, September or
    // December belongs to the quarter that follows.
    function quarterOf(day) {
        let year = Number(day.slice(0, 4));
        const month = Number(day.slice(5, 7)), date = Number(day.slice(8, 10));
        let start = Math.floor((month - 1) / 3) * 3 + 1;
        if (month % 3 === 0 && date >= 20) { start += 3; if (start > 12) { start = 1; year++; } }
        return {key: year + '-' + pad(start), year, month: start, label: year + ' ' + SEASON_NAMES[start]};
    }

    // When a weekly broadcast falls on this device: the weekday of the day it
    // belongs to (01:30 belongs to the day before) and its clock time. label
    // counts the hour on from that day, 25:30 for 01:30. near: a moment; the
    // broadcast of the week around it is the one read, so that where clocks
    // change in spring and autumn the time is this week's and not the first
    // episode's.
    function slotOf(start, local = deviceTime, near = null) {
        const began = Date.parse(start || '');
        if (!Number.isFinite(began)) return null;
        const ms = near === null ? began : began + Math.round((near - began) / (7 * DAY)) * 7 * DAY;
        const at = local(ms), late = at.hours < DAY_STARTS;
        return {weekday: local(ms - DAY_STARTS * HOUR).weekday, minutes: (late ? 1440 : 0) + at.hours * 60 + at.minutes,
            time: pad(at.hours) + ':' + pad(at.minutes), label: pad(at.hours + (late ? 24 : 0)) + ':' + pad(at.minutes), late};
    }

    // ---- from Emby's lists to a library ---------------------------------------

    // What the index keeps of an item. An episode is
    // [number, air day, minute it entered the library, watched, minute last watched, last number it covers].
    const tmdbOf = item => String(item.ProviderIds?.Tmdb || item.ProviderIds?.tmdb || '');
    const userData = data => data ? {played: data.Played ? 1 : 0, unplayed: whole(data.UnplayedItemCount) ? data.UnplayedItemCount : null,
        fav: data.IsFavorite ? 1 : 0, last: minute(data.LastPlayedDate)} : null;
    const work = item => ({id: String(item.Id), n: item.Name || '', o: item.OriginalTitle || '', s: item.SortName || '', y: item.ProductionYear || 0, p: day(item.PremiereDate),
        r: Number(item.CommunityRating) || 0, tmdb: tmdbOf(item), dc: minute(item.DateCreated), img: item.ImageTags?.Primary || '', bd: item.BackdropImageTags?.[0] || '', ud: userData(item.UserData)});
    const rows = {
        series: item => ({...work(item), e: day(item.EndDate)}),
        season: item => ({id: String(item.Id), sid: String(item.SeriesId || ''), sn: item.SeriesName || '', i: whole(item.IndexNumber) ? item.IndexNumber : -1, p: day(item.PremiereDate), img: item.ImageTags?.Primary || ''}),
        episode: item => ({id: String(item.Id), sid: String(item.SeriesId || ''), sn: item.SeriesName || '', season: String(item.SeasonId || ''), si: whole(item.ParentIndexNumber) ? item.ParentIndexNumber : -1,
            v: [whole(item.IndexNumber) ? item.IndexNumber : -1, day(item.PremiereDate), minute(item.DateCreated), item.UserData?.Played ? 1 : 0, minute(item.UserData?.LastPlayedDate), whole(item.IndexNumberEnd) ? item.IndexNumberEnd : 0]}),
        movie: item => ({...work(item), min: Math.round((item.RunTimeTicks || 0) / 6e8), g: item.Genres || [], studios: (item.Studios || []).map(studio => studio.Name).filter(Boolean),
            directors: (item.People || []).filter(person => person.Type === 'Director').map(person => person.Name).filter(Boolean)}),
    };

    // One show can be several Series items on the server (one for each
    // folder). The library's list shows one of them, while seasons and
    // episodes keep the id of the item they sit under. These are the ids the
    // list does not show; their TMDB ids are then asked for, to find the
    // listed item each belongs to.
    function strays({series = [], seasons = [], episodes = []}) {
        const listed = new Set(series.map(row => row.id)), out = new Set();
        for (const row of seasons) if (row.sid && !listed.has(row.sid)) out.add(row.sid);
        for (const row of episodes) if (row.sid && !listed.has(row.sid)) out.add(row.sid);
        return [...out].sort();
    }

    // The library as the wall uses it: every listed series with its seasons,
    // the seasons of its other Series items filed under it (by TMDB id, then
    // by name), seasons of one number merged, and an episode that is in two
    // folders counted once: watched if either was, in the library since the
    // earlier one. Rows are taken in the order of their ids, so the result
    // does not depend on the order the server answered in.
    //
    // complete: false while the episodes are still being read (the first time
    // a library is opened): seasons are then kept without their episodes, and
    // what is counted from episodes is left out further on.
    function assemble(view, {series = [], seasons = [], episodes = [], movies = [], strayTmdb = {}, complete = true} = {}) {
        const order = (a, b) => text(a.id, b.id);
        if (view.type !== 'tvshows') return {id: view.id, name: view.name, type: view.type, complete: true, movies: [...movies].sort(order)};
        const listed = [...series].sort(order), known = new Set(listed.map(row => row.id)), byTmdb = new Map(), byName = new Map(), hidden = {};
        for (const row of listed) {
            if (row.tmdb && !byTmdb.has(row.tmdb)) byTmdb.set(row.tmdb, row.id);
            if (row.n && !byName.has(row.n)) byName.set(row.n, row.id);
        }
        const home = (sid, name) => {
            if (known.has(sid)) return sid;
            if (hidden[sid]) return hidden[sid];
            const found = byTmdb.get(strayTmdb[sid] || '') || byName.get(name || '') || '';
            if (found) hidden[sid] = found;
            return found;
        };
        const shows = new Map(listed.map(row => [row.id, new Map()])), seasonRows = new Map([...seasons].sort(order).map(row => [row.id, row]));
        const merged = (sid, number) => {
            const of = shows.get(sid);
            if (!of.has(number)) of.set(number, {i: number, id: '', p: '', img: '', eps: new Map(), loose: []});
            return of.get(number);
        };
        for (const row of seasonRows.values()) {
            const sid = home(row.sid, row.sn);
            if (!sid) continue;
            const season = merged(sid, row.i);
            if (!season.id || (!season.img && row.img)) { season.id = row.id; season.img = row.img; }
            if (row.p && (!season.p || row.p < season.p)) season.p = row.p;
        }
        let unfiled = 0;
        for (const row of [...episodes].sort(order)) {
            const under = seasonRows.get(row.season);
            const sid = (under && home(under.sid, under.sn)) || home(row.sid, row.sn);
            if (!sid) { unfiled++; continue; }
            const season = merged(sid, under ? under.i : row.si), one = row.v;
            if (one[0] < 0) { season.loose.push(one.slice()); continue; }
            const had = season.eps.get(one[0]);
            if (!had) { season.eps.set(one[0], one.slice()); continue; }
            had[3] = had[3] || one[3];
            if (one[4] > had[4]) had[4] = one[4];
            if (one[2] && (!had[2] || one[2] < had[2])) had[2] = one[2];
            if (one[1] && (!had[1] || one[1] < had[1])) had[1] = one[1];
            if (one[5] > had[5]) had[5] = one[5];
        }
        return {id: view.id, name: view.name, type: view.type, complete, hidden, unfiled, series: listed.map(row => ({...row,
            seasons: [...shows.get(row.id).values()].sort((a, b) => a.i - b.i)
                .map(season => ({i: season.i, id: season.id, p: season.p, img: season.img, eps: season.loose.concat([...season.eps.values()].sort((a, b) => a[0] - b[0]))}))
                .filter(season => season.eps.length || !complete)}))};
    }

    // ---- cards ----------------------------------------------------------------

    const span = episode => episode[5] > episode[0] ? episode[5] - episode[0] + 1 : 1;

    // Which Bangumi subjects each season of a show is. The backend lays a show's subjects out by TMDB's
    // seasons and says the day each began (airs); it cannot see the library, so the library's own air
    // dates have the last word:
    //  - a part stands when its first episode in the library aired within three weeks of the day the
    //    part began (or, where the library lacks the part's first episodes, no later than a weekly run would put it).
    //    An episode shown ahead of the run, or one the server or Bangumi dates wrongly, does not unseat it: the
    //    part also stands when most of its episodes in the library aired where the run puts them, or the last of
    //    them within three weeks of the day the part ended;
    //  - a later part the library has no episode of does not: TMDB often counts a show's every cour in
    //    one season, where the library holds the first alone, or keeps the others as seasons of their own;
    //  - a season left with none takes whichever of the show's subjects began when it did, from those the
    //    backend put at no season (others) or at a season where they did not stand.
    // An administrator's match is not questioned, and neither is one there is no date to hold against.
    // While a library's episodes are still being read (whole is false) the dates are not all there, and
    // the backend's layout is taken as it is.
    const PART_FITS = 21, OTHER_FITS = 21, MOVED_FITS = 10;     // days
    const numberedOf = season => season.eps.filter(episode => episode[0] > 0);
    function partsOfShow(show, seasons, subjects, whole) {
        const known = match => Boolean(match && subjects?.[match.subject]) && match.match !== 'low';
        const apart = (match, day) => match.airs?.[0] && day ? Math.abs(daysBetween(match.airs[0], day)) : null;
        const placed = new Map(), free = [];        // free: [season, part] that did not stand at that season
        for (const season of seasons) {
            const numbered = numberedOf(season), kept = [];
            (show?.seasons?.[season.i] || []).filter(known).forEach((match, at) => {
                if (match.match === 'manual' || !whole) { kept.push(match); return; }
                const from = match.episodes?.[0] || 1, to = match.episodes?.[1] || 0, held = numbered.filter(episode => (episode[5] || episode[0]) >= from), dated = held.find(episode => episode[1]);
                let fits = true;
                if (at && !held.length) fits = false;
                else if (match.airs?.[0] && dated) {
                    // Days from the part's start to an episode: a weekly run puts episode n at (n - first) weeks, a release in one go at none.
                    const begins = episode => { const after = daysBetween(episode[1], match.airs[0]); return after >= -PART_FITS && after <= PART_FITS + 7 * Math.max(0, episode[0] - from); };
                    fits = begins(dated);
                    if (!fits) {
                        // Days from the last episode here to the part's end: none, or a week for each episode the library lacks after it.
                        const own = held.filter(episode => episode[1] && (!to || episode[0] <= to)), last = own[own.length - 1];
                        const before = last && match.airs[1] ? daysBetween(match.airs[1], last[1]) : null;
                        fits = own.filter(begins).length * 2 > own.length || (before !== null && before >= -PART_FITS && before <= PART_FITS + 7 * Math.max(0, to - (last[5] || last[0])));
                    }
                } else if (!at && !dated) { const off = apart(match, season.p); fits = off === null || off <= PART_FITS; }
                if (fits) kept.push(match); else free.push([season.i, match]);
            });
            placed.set(season.i, kept);
        }
        if (!whole) return placed;
        const taken = new Set();
        for (const season of seasons) {
            if (season.i < 1 || placed.get(season.i).length) continue;
            const numbered = numberedOf(season), day = numbered.find(episode => episode[1])?.[1] || season.p || '';
            if (!day) continue;
            let best = null;
            const offer = (match, within) => {
                const off = known(match) && match.match !== 'manual' && !taken.has(String(match.subject)) ? apart(match, day) : null;
                if (off !== null && off <= within && (!best || off < best.off)) best = {off, match};
            };
            for (const match of show?.others || []) offer(match, OTHER_FITS);
            for (const [from, match] of free) if (from !== season.i) offer(match, MOVED_FITS);
            if (!best) continue;
            taken.add(String(best.match.subject));
            const last = numbered.reduce((max, episode) => Math.max(max, episode[5] || episode[0]), 0);
            placed.set(season.i, [{subject: best.match.subject, episodes: [1, Math.max(last, 1)], airs: best.match.airs, match: 'medium'}]);
        }
        return placed;
    }

    function buildSeason(series, season, works, clock, whole, placed) {
        const numbered = numberedOf(season);
        const aired = numbered.filter(episode => episode[1] && episode[1] <= clock.today);
        const matches = (placed.get(season.i) || [])
            .map(match => ({id: String(match.subject), range: match.episodes || [1, 0], match: match.match, data: works.subjects[match.subject]}));
        const firstOwn = numbered.find(episode => episode[1])?.[1] || season.p || '';
        // A season in two cours is two Bangumi subjects, each with its own start.
        const parts = matches.length > 1
            ? matches.map(match => ({first: numbered.find(episode => episode[0] >= match.range[0] && episode[1])?.[1] || match.data.date || firstOwn, subject: match}))
            : [{first: firstOwn || matches[0]?.data.date || '', subject: matches[0] || null}];
        const count = numbered.reduce((sum, episode) => sum + span(episode), 0);
        const maxIndex = numbered.reduce((max, episode) => Math.max(max, episode[5] || episode[0]), 0);
        const lastAired = maxOf(aired, episode => episode[1]);
        const latest = matches.length ? matches[matches.length - 1] : null;
        const expected = matches.length && matches.every(match => match.data.eps) ? matches.reduce((sum, match) => sum + match.data.eps, 0) : 0;
        const recently = Boolean(lastAired) && daysBetween(clock.today, lastAired) <= AIRING_WINDOW;
        const upcoming = Boolean(firstOwn) && firstOwn > clock.today && !aired.length;
        const lastNumber = latest?.data.eps ? latest.range[0] - 1 + latest.data.eps : 0;
        let airing = recently;
        if (latest && !upcoming) {
            const data = latest.data, began = data.broadcast ? Date.parse(data.broadcast.start) : NaN;
            const ended = Boolean(data.end) && Date.parse(data.end) < clock.now - 2 * DAY;
            const complete = lastNumber > 0 && maxIndex >= lastNumber && !numbered.some(episode => episode[1] > clock.today);
            const running = began <= clock.now && !data.end && began >= clock.now - RUNNING_WINDOW * DAY;
            airing = !ended && !complete && (recently || running);
        }
        const slot = latest?.data.broadcast ? slotOf(latest.data.broadcast.start, clock.local, clock.now) : null;
        let weekday = slot ? slot.weekday : null;
        if (weekday === null) {
            // Without a broadcast time: the weekday the last three episodes share.
            const days = aired.slice(-3).map(episode => weekdayOf(episode[1]));
            if (days.length === 3 && days.every(one => one === days[0])) weekday = days[0];
        }
        const scored = [...matches].reverse().find(match => match.data.score) || null;
        const watched = numbered.reduce((sum, episode) => sum + (episode[3] ? 1 : 0), 0);
        return {
            i: season.i, id: season.id, img: season.img, first: parts[0].first, parts, quarters: parts.filter(part => part.first).map(part => quarterOf(part.first)),
            count, files: numbered.length, maxIndex, lastAired, lastCreated: maxOf(season.eps, episode => episode[2]), lastPlayed: maxOf(season.eps, episode => episode[4]),
            watched, unwatched: numbered.length - watched, expected, lastNumber, missing: whole && !airing && !upcoming && expected > count ? expected - count : 0,
            airing, upcoming, weekday, time: slot?.label || '', clock: slot?.time || '', late: Boolean(slot?.late), minutes: slot ? slot.minutes : null,
            subject: latest?.data || null, subjectId: latest?.id || '', matches, score: scored?.data.score || 0, rank: scored?.data.rank || 0, votes: scored?.data.votes || 0, eps: season.eps,
        };
    }

    // The values the subjects of a show share most: the commonest first, then
    // the one that stands earlier in its subject's list, then the one met first.
    function gather(subjects, pick, limit) {
        const seen = new Map();
        subjects.forEach(subject => (pick(subject) || []).forEach((value, at) => {
            const entry = seen.get(value) || {value, count: 0, at, met: seen.size};
            entry.count++;
            seen.set(value, entry);
        }));
        return [...seen.values()].sort((a, b) => b.count - a.count || a.at - b.at || a.met - b.met).slice(0, limit).map(entry => entry.value);
    }
    const namesOf = subject => [subject.name, subject.nameCn, ...(subject.aliases || [])].filter(Boolean);

    // The first episode not watched after the last one that was.
    function nextEpisode(seasons) {
        const all = seasons.flatMap(season => season.eps.filter(episode => episode[0] > 0).map(episode => ({season: season.i, episode})));
        let last = -1;
        all.forEach((entry, at) => { if (entry.episode[3]) last = at; });
        const next = all.slice(last + 1).find(entry => !entry.episode[3]);
        return next ? {s: next.season, e: next.episode[0], started: last >= 0} : null;
    }

    // whole: the library's episodes are all read. Until then a card knows its
    // seasons and what aired lately, but not what the user has watched.
    function seriesCard(series, works, clock, library, whole) {
        const placed = partsOfShow(works?.tv?.[series.tmdb], series.seasons, works?.subjects, whole);
        const all = series.seasons.map(season => buildSeason(series, season, works, clock, whole, placed));
        const seasons = all.filter(season => season.i > 0 && (season.files || !whole));
        const specials = all.filter(season => season.i <= 0).reduce((sum, season) => sum + season.eps.length, 0);
        const subjects = seasons.flatMap(season => season.matches.map(match => match.data));
        const watched = seasons.reduce((sum, season) => sum + season.watched, 0), unwatched = seasons.reduce((sum, season) => sum + season.unwatched, 0);
        const lastPlayed = maxOf(all, season => season.lastPlayed), airing = seasons.some(season => season.airing);
        // Watched in part comes in three kinds; "new" can hold together with "following".
        const partly = watched > 0 && unwatched > 0;
        const following = partly && (airing || (Boolean(lastPlayed) && daysBetween(clock.today, lastPlayed) <= FOLLOWING_WINDOW));
        const fresh = partly && seasons.some(season => season.eps.some(episode => episode[0] > 0 && !episode[3] && episode[2] && daysBetween(clock.today, episode[2]) <= NEW_WINDOW));
        const scored = [...seasons].reverse().find(season => season.score) || null;
        const my = [];
        if (whole) {
            if (following) my.push('following');
            if (fresh) my.push('new');
            if (partly && !following) my.push('shelved');
            if (!watched) my.push('unseen');
            if (watched && !unwatched) my.push('done');
        } else if (series.ud?.played) my.push('done');
        if (series.ud?.fav) my.push('fav');
        return {
            kind: 'series', id: series.id, library, name: series.n, original: series.o, sortName: series.s || series.n, year: series.y, img: series.img, backdrop: series.bd,
            tmdb: series.tmdb, tmdbRating: series.r || 0, created: series.dc, fav: Boolean(series.ud?.fav), genres: [], minutes: 0, premiere: series.p,
            seasons, specials, latest: seasons[seasons.length - 1] || null, count: seasons.reduce((sum, season) => sum + season.count, 0), files: watched + unwatched, watched, unwatched,
            lastPlayed, lastAdded: maxOf(all, season => season.lastCreated) || series.dc, lastAired: maxOf(seasons, season => season.lastAired), airing, my,
            score: scored?.score || 0, rank: scored?.rank || 0, votes: scored?.votes || 0, collects: subjects.reduce((max, subject) => Math.max(max, subject.collects || 0), 0),
            tags: gather(subjects, subject => subject.tags, 8), studios: gather(subjects, subject => subject.studios, 3), directors: gather(subjects, subject => subject.directors, 3),
            source: subjects.find(subject => subject.source)?.source || '', nameCn: subjects[0]?.nameCn || '', aliases: gather(subjects, namesOf, 16),
            summary: subjects[subjects.length - 1]?.summary || '', next: whole && unwatched ? nextEpisode(seasons) : null, matched: subjects.length > 0,
        };
    }

    function movieCard(movie, works, clock, library) {
        const found = works?.movie?.[movie.tmdb], subject = (found && found.match !== 'low' && works.subjects?.[found.subject]) || null, played = Boolean(movie.ud?.played);
        return {
            kind: 'movie', id: movie.id, library, name: movie.n, original: movie.o, sortName: movie.s || movie.n, year: movie.y, img: movie.img, backdrop: movie.bd,
            tmdb: movie.tmdb, tmdbRating: movie.r || 0, created: movie.dc, fav: Boolean(movie.ud?.fav), genres: movie.g || [], minutes: movie.min || 0, premiere: movie.p,
            seasons: [], specials: 0, latest: null, count: 1, files: 1, watched: played ? 1 : 0, unwatched: played ? 0 : 1,
            lastPlayed: movie.ud?.last || '', lastAdded: movie.dc, lastAired: movie.p, airing: false, my: [played ? 'done' : 'unseen', ...(movie.ud?.fav ? ['fav'] : [])],
            score: subject?.score || 0, rank: subject?.rank || 0, votes: subject?.votes || 0, collects: subject?.collects || 0,
            tags: subject?.tags?.slice(0, 8) || [], studios: subject?.studios?.length ? subject.studios.slice(0, 3) : (movie.studios || []).slice(0, 3),
            directors: subject?.directors?.length ? subject.directors.slice(0, 3) : (movie.directors || []).slice(0, 3), source: subject?.source || '', nameCn: subject?.nameCn || '',
            aliases: subject ? namesOf(subject) : [], summary: subject?.summary || '', next: null, matched: Boolean(subject),
        };
    }

    // ---- what can be filtered by --------------------------------------------

    const MY = [['following', '在追'], ['new', '有新集'], ['shelved', '搁置'], ['unseen', '没看过'], ['done', '看完'], ['fav', '收藏']];
    const SOURCES = ['漫画', '轻小说', '原创', '游戏', '小说'];

    function yearBuckets(clock) {
        const thisYear = Number(clock.today.slice(0, 4)), buckets = [];
        for (let year = thisYear; year > thisYear - 8; year--) buckets.push({value: String(year), label: String(year), from: year, to: year});
        // The last of these starts at 2000, so that 'older' is the same years whatever year it is (inBucket).
        for (let to = thisYear - 8; to >= 2000; to -= 5) {
            const from = Math.max(2000, to - 4);
            buckets.push({value: from + '-' + to, label: from === to ? String(to) : from + '–' + to, from, to});
        }
        const last = buckets[buckets.length - 1];
        buckets.push({value: 'older', label: (last.from - 1) + ' 以前', from: 0, to: last.from - 1});
        return buckets;
    }
    const lengthOf = total => total <= 6 ? 'short' : total <= 13 ? 'one' : total <= 26 ? 'two' : 'long';
    // A Bangumi score counts once enough people voted; without Bangumi, TMDB's.
    const scoreOf = (card, enriched) => enriched && card.score ? (card.votes >= VOTES ? card.score : 0) : card.tmdbRating;

    // Each group of options, and for a card (or one of its seasons) which of
    // them it has: as bits for the small groups, as lists of option numbers
    // for the open-ended ones (tags, studios, people).
    function describe(cards, {type, enriched, clock, complete}) {
        const facets = [], series = type === 'tvshows';
        const add = (facet, values) => {
            facet.index = new Map(facet.options.map((option, at) => [option.value, at]));
            facet.values = values;
            facets.push(facet);
        };
        add({key: 'my', label: '我的状态', level: 'card', options: MY.filter(([value]) => series || ['unseen', 'done', 'fav'].includes(value)).map(([value, label]) => ({value, label}))}, card => card.my);
        if (series) {
            const air = [{value: 'airing', label: '放送中'}, {value: 'finished', label: '已完结'}];
            if (cards.some(card => card.seasons.some(season => season.upcoming))) air.push({value: 'upcoming', label: '即将开播'});
            add({key: 'air', label: '放送', level: 'season', options: air}, season => [season.upcoming ? 'upcoming' : season.airing ? 'airing' : 'finished']);
        }
        const years = yearBuckets(clock), bucketOf = year => years.find(bucket => year >= bucket.from && year <= bucket.to)?.value;
        if (series) {
            add({key: 'year', label: '年份', level: 'season', options: years, columns: 4}, season => season.quarters.map(quarter => bucketOf(quarter.year)));
            add({key: 'quarter', label: '季度', level: 'season', columns: 4, options: [1, 4, 7, 10].map(month => ({value: String(month), label: month + ' 月', hint: SEASON_NAMES[month]}))},
                season => season.quarters.map(quarter => String(quarter.month)));
            add({key: 'weekday', label: '每周几', level: 'season', columns: 7, note: '放送中的', options: WEEK_ORDER.map(one => ({value: String(one), label: WEEKDAYS[one].slice(1)}))},
                season => season.airing && season.weekday !== null ? [String(season.weekday)] : []);
        } else {
            add({key: 'year', label: '年份', level: 'card', options: years, columns: 4}, card => [bucketOf(card.year)]);
        }
        const open = (key, label, pick, more) => {
            const counts = new Map();
            for (const card of cards) for (const value of pick(card)) counts.set(value, (counts.get(value) || 0) + 1);
            const options = [...counts.entries()].sort((a, b) => b[1] - a[1] || text(a[0], b[0])).map(([value]) => ({value, label: value}));
            if (options.length) add({key, label, level: 'card', open: true, shown: 12, options, ...more}, pick);
        };
        if (enriched) {
            open('tag', '标签', card => card.tags, {all: true, note: '同时满足'});
            const sources = SOURCES.filter(source => cards.some(card => card.source === source));
            if (sources.length) add({key: 'source', label: '原作', level: 'card', options: sources.map(value => ({value, label: value}))}, card => card.source ? [card.source] : []);
        } else if (!series) {
            open('tag', '类型', card => card.genres, {});
        }
        if (enriched || !series) {
            open('studio', series ? '动画制作' : '制作公司', card => card.studios, {});
            open('director', series ? '监督' : '导演', card => card.directors, {shown: 8});
        }
        add({key: 'score', label: enriched ? '评分' : '评分（TMDB）', level: 'card', single: true, options: [{value: '8', label: '8 分以上'}, {value: '7', label: '7 分以上'}, {value: '6', label: '6 分以上'}]},
            card => ['8', '7', '6'].filter(value => scoreOf(card, enriched) >= Number(value)));
        if (series && complete) {
            add({key: 'length', label: '集数', level: 'season', options: [{value: 'short', label: '短篇', hint: '≤ 6'}, {value: 'one', label: '1 季度', hint: '≤ 13'}, {value: 'two', label: '2 季度', hint: '≤ 26'}, {value: 'long', label: '长篇', hint: '> 26'}]},
                season => [lengthOf(Math.max(season.expected, season.count))]);
            if (enriched) add({key: 'gap', label: '片库', level: 'season', options: [{value: 'gap', label: '缺集'}]}, season => season.missing ? ['gap'] : []);
        }
        const numbers = (facet, of) => facet.values(of).map(value => facet.index.get(value)).filter(at => at !== undefined);
        const bits = list => list.reduce((sum, at) => sum | (1 << at), 0);
        for (const card of cards) {
            card.bits = {};
            card.lists = {};
            for (const facet of facets) {
                if (facet.level === 'season') continue;
                if (facet.open) card.lists[facet.key] = numbers(facet, card); else card.bits[facet.key] = bits(numbers(facet, card));
            }
            for (const season of card.seasons) {
                season.bits = {};
                for (const facet of facets) if (facet.level === 'season') season.bits[facet.key] = bits(numbers(facet, season));
                // Year and quarter together, once for each cour. A year without an option of its own stands for no option.
                const [year, quarter] = ['year', 'quarter'].map(key => facets.find(facet => facet.key === key));
                season.cours = season.quarters.map(one => ({year: bits(numbers(year, {quarters: [one]})), quarter: bits(numbers(quarter, {quarters: [one]}))}));
            }
        }
        return facets;
    }

    // library: what assemble() returns. works: the backend's answer for it
    // (tv, movie, subjects, names), or null to go by Emby alone. A library the
    // backend knows almost nothing of (live action, or before its first
    // answer) is shown from Emby alone as well.
    function build(library, works, clock) {
        const series = library.type === 'tvshows', complete = library.complete !== false;
        const make = from => series ? library.series.map(one => seriesCard(one, from, clock, library.id, complete)).filter(card => card.seasons.length || card.specials)
            : library.movies.map(one => movieCard(one, from, clock, library.id));
        let cards = make(works), enriched = Boolean(works);
        if (enriched && cards.filter(card => card.matched).length < cards.length * MATCHED_SHARE) { enriched = false; cards = make(null); }
        const index = {cards, type: library.type, library: library.id, enriched, complete, clock, names: enriched ? works.names || {} : {}, byId: new Map(cards.map(card => [card.id, card]))};
        index.facets = describe(cards, index);
        return index;
    }

    // selection: {group key: [values]}. allowed: null, or a set (or map) of the
    // card ids a search found. modes: {group key: 'all' or 'any'} for a group
    // the person switches between wanting all its choices and any of them
    // (the tags); a group left out keeps its own rule. Returns the cards that pass, each with the
    // season that made it pass when a season-level group is in use, and for
    // every option how many cards there would be with it chosen. Season-level
    // choices have to hold for one and the same season, a year and a quarter for
    // one and the same cour of it: autumn 2023 and winter 2026 are no autumn 2026.
    function query(index, selection = {}, allowed = null, modes = {}) {
        const {cards, facets} = index;
        const wantsAll = facet => modes[facet.key] ? modes[facet.key] === 'all' : Boolean(facet.all);
        const cardFacets = facets.filter(facet => facet.level !== 'season'), seasonFacets = facets.filter(facet => facet.level === 'season');
        const chosen = new Map();
        for (const facet of facets) {
            const numbers = (selection[facet.key] || []).map(value => facet.index.get(value)).filter(at => at !== undefined);
            if (numbers.length) chosen.set(facet.key, facet.open ? numbers : numbers.reduce((bits, at) => bits | (1 << at), 0));
        }
        const counts = new Map(facets.map(facet => [facet.key, new Uint32Array(facet.options.length)]));
        const activeSeason = seasonFacets.filter(facet => chosen.has(facet.key));
        const beside = {year: 'quarter', quarter: 'year'}, group = facet => beside[facet.key] ? 'cour' : facet.key;
        // What a season has of a group; of the years only those of the chosen quarters, and the other way round.
        const held = (season, key) => {
            const other = beside[key], want = other && chosen.get(other);
            return want === undefined ? season.bits[key] : season.cours.reduce((bits, cour) => cour[other] & want ? bits | cour[key] : bits, 0);
        };
        const passes = (facet, card) => {
            const want = chosen.get(facet.key);
            if (want === undefined) return true;
            if (!facet.open) return (card.bits[facet.key] & want) !== 0;
            const has = card.lists[facet.key];
            return wantsAll(facet) ? want.every(at => has.includes(at)) : want.some(at => has.includes(at));
        };
        const list = [];
        for (const card of cards) {
            if (allowed && !allowed.has(card.id)) continue;
            let failed = null, failures = 0;
            for (const facet of cardFacets) if (!passes(facet, card)) { failed = facet; if (++failures > 1) break; }
            if (failures > 1) continue;
            // Seasons: which pass every season-level choice, and which fail just one.
            let shown = null, seasonOk = !activeSeason.length;
            const nearly = [];                 // [season, the one group it fails; year and quarter are one]
            if (seasonFacets.length && card.seasons.length) {
                for (let at = card.seasons.length - 1; at >= 0; at--) {
                    const season = card.seasons[at];
                    const misses = new Set(activeSeason.filter(facet => !(held(season, facet.key) & chosen.get(facet.key))).map(group));
                    if (!misses.size) { seasonOk = true; if (!shown) shown = season; nearly.push([season, null]); } else if (misses.size === 1) nearly.push([season, [...misses][0]]);
                }
            }
            if (failures === 0 && seasonOk) list.push({card, season: activeSeason.length ? shown : null});
            if (failures === 0) {
                for (const facet of seasonFacets) {
                    let bits = 0;
                    for (const [season, miss] of nearly) if (!miss || miss === group(facet)) bits |= held(season, facet.key);
                    if (!activeSeason.length) for (const season of card.seasons) bits |= season.bits[facet.key];
                    const row = counts.get(facet.key);
                    for (let at = 0; bits; at++, bits >>>= 1) if (bits & 1) row[at]++;
                }
            }
            if (!seasonOk) continue;
            for (const facet of cardFacets) {
                if (failed && failed !== facet) continue;
                const row = counts.get(facet.key);
                if (facet.open) {
                    const has = card.lists[facet.key], want = chosen.get(facet.key);
                    // With "all of these", a further option only counts for cards that hold the chosen ones.
                    if (wantsAll(facet) && want && !want.every(at => has.includes(at))) continue;
                    for (const at of has) row[at]++;
                } else {
                    for (let at = 0, bits = card.bits[facet.key]; bits; at++, bits >>>= 1) if (bits & 1) row[at]++;
                }
            }
        }
        return {list, counts};
    }

    // ---- order ----------------------------------------------------------------

    const inBucket = (year, value) => {
        if (/^\d{4}$/.test(value)) return year === Number(value);
        const range = /^(\d{4})-(\d{4})$/.exec(value);
        return range ? year >= Number(range[1]) && year <= Number(range[2]) : value === 'older' ? year < 2000 : true;
    };
    // A season in two cours sits in two quarters: the one that was asked for.
    function quarterShown(season, selection = {}) {
        const years = selection.year || [], months = selection.quarter || [];
        if (season.quarters.length > 1 && (years.length || months.length)) {
            const hit = season.quarters.find(quarter => (!months.length || months.includes(String(quarter.month))) && (!years.length || years.some(value => inBucket(quarter.year, value))));
            if (hit) return hit;
        }
        return season.quarters[0] || null;
    }
    // The day an entry started airing, for the order by start and its groups.
    function premiereOf(entry, selection = {}) {
        const season = entry.season || entry.card.latest;
        if (!season) return entry.card.premiere || (entry.card.year ? String(entry.card.year) : '');
        const quarter = quarterShown(season, selection);
        return season.parts.find(part => part.first && quarterOf(part.first).key === quarter?.key)?.first || season.first || '';
    }
    const groupOf = premiere => premiere.length >= 10 ? quarterOf(premiere).label : premiere.slice(0, 4) || '时间不明';

    // descending: the direction an order has by itself. The other one can be asked for (sort).
    const SORTS = [
        {value: 'recent', label: '最近更新', key: entry => entry.card.lastAdded, descending: true},
        {value: 'premiere', label: '开播时间', descending: true, grouped: true},
        {value: 'rank', label: 'Bangumi 排名', key: entry => entry.season?.rank || entry.card.rank, enriched: true},
        {value: 'score', label: '评分', descending: true},
        {value: 'collects', label: '收藏人数', key: entry => entry.card.collects, descending: true, enriched: true},
        {value: 'played', label: '最近观看', key: entry => entry.card.lastPlayed, descending: true},
        {value: 'added', label: '入库时间', key: entry => entry.card.created, descending: true},
        {value: 'name', label: '片名', key: entry => entry.card.sortName, text: true},
    ];
    const FEW = -1;                         // the key of a score with too few votes
    const sortScore = (entry, enriched) => !enriched ? entry.card.tmdbRating : !entry.card.score ? 0 : entry.card.votes >= VOTES ? (entry.season?.score || entry.card.score) : FEW;
    // The direction an order stands in: 'asc' or 'desc'. direction: '' for the order's own.
    const directionOf = (value, direction) => direction === 'asc' || direction === 'desc' ? direction : SORTS.find(rule => rule.value === value)?.descending ? 'desc' : 'asc';

    // direction: 'asc', 'desc', or '' for the order's own. It turns only what has
    // a value: works without one (no rank, no score, no date, never watched) come
    // last both ways, and before them those whose score has too few votes. Equal
    // keys fall back to the sort name and then the id, ascending both ways, so
    // the order is the same everywhere. Only the order by name depends on the
    // platform: it uses the platform's own Chinese collation.
    // tests/fixtures/anime-index/sort-directions.json has the cases every
    // platform's port is checked against.
    function sort(list, value, {enriched = false, selection = {}, direction = ''} = {}) {
        const rule = SORTS.find(candidate => candidate.value === value) || SORTS[0], turn = directionOf(rule.value, direction) === 'desc' ? -1 : 1;
        const key = rule.value === 'premiere' ? entry => (entry.premiere = premiereOf(entry, selection)) : rule.value === 'score' ? entry => sortScore(entry, enriched) : rule.key;
        const collator = rule.text && typeof Intl !== 'undefined' ? new Intl.Collator('zh-CN') : null;
        // [0 with a value, 1 with too few votes, 2 without; the value; the entry]
        const keyed = list.map(entry => { const own = key(entry); return [!own ? 2 : own === FEW ? 1 : 0, own, entry]; });
        keyed.sort((a, b) => a[0] - b[0] || (a[0] ? 0 : turn * (collator ? collator.compare(a[1], b[1]) : text(a[1], b[1])))
            || text(a[2].card.sortName, b[2].card.sortName) || text(a[2].card.id, b[2].card.id));
        return keyed.map(one => one[2]);
    }

    // The shortcuts above the wall, each with how many cards it leaves. An order one names stands in its own direction.
    function presets(index) {
        const list = [], today = index.clock.today, series = index.type === 'tvshows';
        if (series) {
            const month = Math.floor((Number(today.slice(5, 7)) - 1) / 3) * 3 + 1;
            list.push({key: 'new', label: '追番更新', selection: {my: ['new']}, sort: 'recent'});
            list.push({key: 'quarter', label: '本季新番', selection: {year: [today.slice(0, 4)], quarter: [String(month)]}, sort: 'recent'});
            list.push({key: 'following', label: '在追', selection: {my: ['following']}, sort: 'played'});
            list.push({key: 'partly', label: '没看完的', selection: {my: ['following', 'shelved']}, sort: 'played'});
        }
        list.push({key: 'unseen', label: '没看过的高分', selection: {my: ['unseen'], score: ['7']}, sort: 'score'});
        for (const preset of list) preset.count = query(index, preset.selection, null).list.length;
        list.push({key: 'added', label: '最近入库', selection: {}, sort: 'added'});
        list.push({key: 'random', label: '随机一部', random: true});
        return list;
    }

    // ---- what a card shows ------------------------------------------------------

    // A score to one decimal, a half rounded up, the same on every platform.
    const one = value => (Math.round(value * 10) / 10).toFixed(1);

    // The image of a card: the show's own poster, the one Emby's library and
    // the page a card opens show, also when the card stands for one season.
    // A season's poster stands in only for a show that has none. The platform
    // makes the address.
    const posterOf = (card, season) => card.img ? {id: card.id, tag: card.img} : season?.img && season.id ? {id: season.id, tag: season.img} : null;

    // entry: {card, season} from query(). The texts and marks of its card.
    // complete: false leaves out what is counted from episodes (see assemble).
    function view(entry, {enriched = false, selection = {}, complete = true} = {}) {
        const card = entry.card, season = entry.season || card.latest;
        const out = {title: card.name, score: null, ribbon: '', kind: '', unwatched: 0, fresh: false, progress: 0, meta: '', tags: '', done: card.watched > 0 && !card.unwatched, poster: posterOf(card, entry.season)};
        // A Bangumi score needs its votes to be shown; a card Bangumi does not know falls back to TMDB.
        const picked = enriched && entry.season?.score ? entry.season : card;
        if (enriched && card.matched) { if (picked.score && picked.votes >= VOTES) out.score = {text: one(picked.score), tmdb: false, top: picked.score >= 8}; }
        else if (card.tmdbRating) out.score = {text: one(card.tmdbRating), tmdb: true, top: false};
        if (!complete) out.done = card.my.includes('done');
        else if (card.watched && card.unwatched) { out.unwatched = card.unwatched; out.fresh = card.my.includes('new'); out.progress = card.watched / card.files; }
        if (card.kind === 'movie') {
            out.meta = [card.year || '', card.minutes ? card.minutes + ' 分钟' : ''].filter(Boolean).join(' · ');
        } else if (season) {
            const many = card.seasons.length > 1, lead = entry.season || (season.airing && many) ? `第 ${season.i} 季 · ` : '';
            if (season.upcoming) { out.ribbon = lead + season.first.slice(5).replace('-', '/') + ' 开播'; out.kind = 'soon'; }
            else if (season.airing) { out.ribbon = lead + '更新至 ' + pad(season.maxIndex) + (season.lastNumber >= season.maxIndex ? ' / ' + season.lastNumber : ''); out.kind = 'airing'; }
            else if (!complete) out.ribbon = many && !entry.season ? `${card.seasons.length} 季` : entry.season ? `第 ${season.i} 季` : '';
            else if (season.missing && (entry.season || !many)) { out.ribbon = lead + `片库 ${season.count} / ${season.expected} 集`; out.kind = 'gap'; }
            else if (many && !entry.season) out.ribbon = `${card.seasons.length} 季 · ${card.count} 集`;
            else out.ribbon = lead + `全 ${season.count} 集`;
            const quarter = quarterShown(season, selection);
            if (season.airing) out.meta = [quarter?.label, season.weekday !== null ? WEEKDAYS[season.weekday] + (season.time ? ' ' + season.time : '') : ''].filter(Boolean).join(' · ');
            else if (many && !entry.season) {
                const first = card.seasons[0].quarters[0]?.year, last = card.latest.quarters[card.latest.quarters.length - 1]?.year;
                out.meta = first && last && first !== last ? first + '–' + last : String(first || card.year || '');
            } else out.meta = quarter?.label || String(card.year || '');
        }
        out.tags = enriched ? (card.tags.slice(0, 2).join(' · ') || card.studios[0] || '') : '';
        return out;
    }

    // ---- the weekly schedule ----------------------------------------------------

    // Seven days from Monday, a day running 05:00 to 05:00 on this device.
    function weekOf(clock) {
        const at = clock.local(clock.now - DAY_STARTS * HOUR), today = localDay(at), monday = addDays(today, -((at.weekday + 6) % 7));
        return WEEK_ORDER.map((weekday, offset) => {
            const day = addDays(monday, offset);
            return {weekday, day, today: day === today, past: day < today, items: []};
        });
    }

    function libraryState(card, season, episode, aired, day, label) {
        if (episode) {
            if (episode[3]) return ['in', '已入库 · 看过了'];
            return card.watched ? ['new', `已入库 · 还有 ${season.unwatched} 集没看`] : ['in', '已入库'];
        }
        if (aired) return ['wait', '已播出 · 等待入库'];
        return day.today && label ? ['wait', `今天 ${label} 播出`] : ['', '还没播出'];
    }

    // How far the viewer is with a season that has finished.
    const seenOf = season => !season.watched ? ['in', '已入库'] : season.unwatched ? ['wait', `还有 ${season.unwatched} 集没看`] : ['in', '看完了'];

    // schedule: the backend's answer for the quarter ({quarter, items}), or
    // null when there is only Emby to go by. mine: only what the user follows.
    // all: also this quarter's shows the library does not have.
    // finished, later: the titles that have no day this week. beside: the same works as entries, what finished last and
    // what begins first in front. all: every entry by its `at`, those of the week before those beside it.
    function schedule(index, answer, {mine = false, all = false} = {}) {
        const clock = index.clock, week = weekOf(clock), days = new Map(week.map(one => [one.weekday, one])), entries = [], finished = [], later = [], beside = {finished: [], later: []};
        const totals = {all: 0, library: 0, mine: 0};
        const following = card => card.my.includes('following') || card.my.includes('new');
        const shown = (card, isMine) => (all || Boolean(card)) && (!mine || isMine);
        const put = (day, entry) => {
            totals.all++;
            if (entry.card) totals.library++;
            if (entry.mine) totals.mine++;
            if (!shown(entry.card, entry.mine)) return;
            entry.at = entries.length;
            entries.push(entry);
            day.items.push(entry);
        };
        // Minutes counted from one fixed day, to tell whether this week's broadcast has gone out.
        const nowAt = clock.local(clock.now), nowMinutes = dayAt(localDay(nowAt)) / 6e4 + nowAt.hours * 60 + nowAt.minutes;
        if (answer) {
            const owner = new Map();
            for (const card of index.cards) for (const season of card.seasons) for (const match of season.matches) if (!owner.has(match.id)) owner.set(match.id, {card, season, match});
            for (const item of answer.items || []) {
                const slot = slotOf(item.broadcast?.start, clock.local, clock.now);
                if (!slot) continue;
                const day = days.get(slot.weekday), found = owner.get(String(item.subject)) || null;
                const dated = (item.episodes || []).filter(episode => episode.airdate);
                const title = found?.card.name || item.nameCn || item.name || '';
                // Bangumi dates a late-night episode by either of its two days.
                const place = dated.map((episode, at) => ({at, off: Math.abs(daysBetween(episode.airdate, day.day))})).filter(one => one.off <= 1).sort((a, b) => a.off - b.off || a.at - b.at)[0];
                if (!place) {
                    const listed = shown(found?.card, Boolean(found) && following(found.card));
                    const aside = (kind, date, said, state) => {
                        beside[kind].push({title, day: date, minutes: 0, time: `${Number(date.slice(5, 7))}/${Number(date.slice(8, 10))} ${said}`, timeTitle: '', number: 0, state: found ? state : ['', '片库里没有'],
                            card: found?.card || null, season: found?.season || null, mine: Boolean(found) && following(found.card), carried: Boolean(item.carried),
                            poster: found ? posterOf(found.card, found.season) : null, image: found ? '' : item.image || '', subjectId: String(item.subject)});
                    };
                    if (dated.length && dated[dated.length - 1].airdate < week[0].day) { if (listed) { finished.push(title); aside('finished', dated[dated.length - 1].airdate, '播完', found && seenOf(found.season)); } continue; }
                    if (dated.length && dated[0].airdate > week[6].day) { if (listed) { later.push(title + ' ' + dated[0].airdate.slice(5).replace('-', '/')); aside('later', dated[0].airdate, '开播', ['', '还没播出']); } continue; }
                }
                const aired = Boolean(place) && dayAt(day.day) / 6e4 + slot.minutes <= nowMinutes;
                // Bangumi numbers on across seasons; Emby's number is counted from where the match starts.
                const number = place ? (found ? found.match.range[0] + place.at : dated[place.at].sort) : 0;
                const episode = found && number ? found.season.eps.find(one => one[0] === number || (one[5] && one[0] <= number && one[5] >= number)) || null : null;
                const state = !place ? ['', '这周停播'] : found ? libraryState(found.card, found.season, episode, aired, day, slot.label) : ['', '片库里没有'];
                put(day, {title, minutes: slot.minutes, time: slot.label, timeTitle: slot.late ? `次日 ${slot.time}` : '', number, state,
                    card: found?.card || null, season: found?.season || null, mine: Boolean(found) && following(found.card), carried: Boolean(item.carried),
                    poster: found ? posterOf(found.card, found.season) : null, image: found ? '' : item.image || '', subjectId: String(item.subject)});
            }
        } else {
            // Emby alone: what is airing in the library, on the weekday its last three episodes share.
            for (const card of index.cards) for (const season of card.seasons) {
                if (!season.airing || season.weekday === null) continue;
                const day = days.get(season.weekday), episode = season.eps.find(one => one[0] > 0 && one[1] === day.day) || null, due = day.past || day.today;
                const state = episode ? libraryState(card, season, episode, true, day, '') : [due ? 'wait' : '', due ? '这周的还没入库' : `更新至第 ${season.maxIndex} 集`];
                put(day, {title: card.name, minutes: 0, time: '', timeTitle: '', number: episode ? episode[0] : 0, state, card, season, mine: following(card), carried: false,
                    poster: posterOf(card, season), image: '', subjectId: ''});
            }
        }
        for (const one of week) one.items.sort((a, b) => a.minutes - b.minutes || text(a.title, b.title) || text(a.subjectId, b.subjectId) || text(a.card?.id || '', b.card?.id || '') || (a.season?.i || 0) - (b.season?.i || 0));
        // Two parts of one season are one work here: where it goes on, or what is to come of it, is what counts.
        const once = (list, ...others) => list.filter((one, at) => !one.season || ![...list.slice(0, at), ...others.flat()].some(other => other.season === one.season));
        const byTitle = (a, b) => text(a.title, b.title) || text(a.subjectId, b.subjectId);
        beside.finished.sort((a, b) => (a.day < b.day ? 1 : a.day > b.day ? -1 : 0) || byTitle(a, b));
        beside.later.sort((a, b) => (a.day < b.day ? -1 : a.day > b.day ? 1 : 0) || byTitle(a, b));
        beside.later = once(beside.later, entries);
        beside.finished = once(beside.finished, entries, beside.later);
        const every = [...entries, ...beside.finished, ...beside.later];
        every.forEach((entry, at) => { entry.at = at; });
        return {week, entries, finished, later, beside, all: every, totals, enriched: Boolean(answer), quarter: answer?.quarter || ''};
    }

    // Whether the library is one that new episodes come to: something of it is on the air, is about to begin or was
    // broadcast not long ago, over the weeks between two quarters too. A shelf of old works has no days to look at.
    const keepsUp = index => index.cards.some(card => card.airing || card.seasons.some(season => season.upcoming) || Boolean(card.lastAired) && daysBetween(index.clock.today, card.lastAired) <= KEEPS_UP);

    // ---- reading and keeping -----------------------------------------------------
    //
    // From here on the script talks to the server and to the device: it reads
    // a library's lists from Emby, keeps them in IndexedDB of the server's own
    // origin for the signed-in user, afterwards reads only what changed, and
    // asks the backend what it knows of the library's TMDB ids. The Apple TV
    // client does this part its own way.

    const MINUTE = 60e3, FORMAT = 1, PAGE = 5000, STRAYS = 40, BATCH = 500, RETRIES = 3;
    const RECENT = 120 * DAY;               // what aired this lately is read first, so the wall can open
    const OVERLAP = 10 * MINUTE;            // changes are asked for from a little before the last check
    const RENEW = 30 * DAY;                 // a library is read in full again this often
    // Jellyfin before 10.11 answers the first of these alone with an error 500 (it forgets to fill in
    // the date), and its second one asks for the same thing: together they work on all of its versions.
    const changedSince = date => window.TigerestServer?.isJellyfin?.() ? {MinDateLastSaved: date, MinDateLastSavedForUser: date} : {MinDateLastSaved: date};
    const REFRESH = 20e3;                   // two checks of one library are at least this far apart
    const WORKS_TTL = 7 * DAY, AIRING_TTL = DAY, SCHEDULE_TTL = 6 * HOUR, FORGET = 30 * DAY;
    const BACKEND_RETRY = 30 * MINUTE, BACKEND_TIMEOUT = 20e3;

    const LISTS = {
        Series: {IncludeItemTypes: 'Series', EnableUserData: true, ImageTypeLimit: 1, EnableImageTypes: 'Primary,Backdrop',
            Fields: 'OriginalTitle,SortName,ProductionYear,PremiereDate,EndDate,CommunityRating,ProviderIds,DateCreated'},
        Season: {IncludeItemTypes: 'Season', EnableUserData: false, ImageTypeLimit: 1, EnableImageTypes: 'Primary', Fields: 'PremiereDate'},
        Episode: {IncludeItemTypes: 'Episode', EnableUserData: true, EnableImages: false, Fields: 'PremiereDate,DateCreated,UserDataLastPlayedDate'},
        Movie: {IncludeItemTypes: 'Movie', EnableUserData: true, ImageTypeLimit: 1, EnableImageTypes: 'Primary,Backdrop',
            Fields: 'OriginalTitle,SortName,ProductionYear,PremiereDate,CommunityRating,ProviderIds,DateCreated,Genres,Studios,People,UserDataLastPlayedDate'},
    };
    // Only what this user has watched or marked: no images, and of the fields
    // the one without which Emby 4.10 leaves the time of watching out.
    const STATE = {EnableUserData: true, EnableImages: false, Fields: 'UserDataLastPlayedDate'};
    const SHELVES = {Series: ['series', 'series'], Season: ['season', 'seasons'], Episode: ['episode', 'episodes'], Movie: ['movie', 'movies']};
    const TYPES = {tvshows: ['Series', 'Season', 'Episode'], movies: ['Movie']};
    const emptyRows = () => ({series: new Map(), seasons: new Map(), episodes: new Map(), movies: new Map(), strayTmdb: {}});
    // Takes these out, and what belongs to them. Says whether there was any.
    const without = (held, gone) => {
        let any = false;
        if (gone.size) for (const list of ['series', 'movies', 'seasons', 'episodes']) for (const row of [...held[list].values()])
            if (gone.has(row.id) || gone.has(row.sid) || gone.has(row.season)) { held[list].delete(row.id); any = true; }
        return any;
    };
    const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

    // One record for each library of each user of each server, and one for
    // what the backend answered.
    const browserStorage = {
        async run(mode, work) {
            const database = await new Promise((resolve, reject) => {
                const request = indexedDB.open('tigerest-anime-index', 1);
                request.onupgradeneeded = () => request.result.createObjectStore('records');
                request.onsuccess = () => resolve(request.result);
                request.onerror = () => reject(request.error);
            });
            try {
                return await new Promise((resolve, reject) => {
                    const transaction = database.transaction('records', mode), request = work(transaction.objectStore('records'));
                    transaction.oncomplete = () => resolve(request.result);
                    transaction.onerror = transaction.onabort = () => reject(transaction.error);
                });
            } finally { database.close(); }
        },
        read(key) { return this.run('readonly', store => store.get(key)); },
        write(key, value) { return this.run('readwrite', store => store.put(value, key)); },
        // Every record whose key starts with this.
        clear(prefix) { return this.run('readwrite', store => store.delete(IDBKeyRange.bound(prefix, prefix + String.fromCharCode(0xffff)))); }
    };

    // One library of the signed-in user: its rows, the index built from them,
    // and whoever wants to hear when the index changes.
    class Shelf {
        constructor(store, account, view) {
            Object.assign(this, {store, account, view: {id: String(view.id), name: view.name || '', type: view.type}, rows: null, complete: false, meta: null, index: null,
                hidden: {}, error: '', failed: false, unbuilt: false, busy: false, listeners: new Set(), started: null, refreshing: null, learning: null, checked: 0, stored: 0});
        }
        get key() { return this.account.key + '|' + this.view.id; }
        live() { return this.store.account === this.account && this.store.shelves.get(this.view.id) === this; }
        on(listener) { this.listeners.add(listener); return () => this.listeners.delete(listener); }
        emit() {
            for (const listener of [...this.listeners]) {
                try { listener(this); } catch (error) { console.warn('Tigerest Theater: poster wall listener failed', String(error?.message || error)); }
            }
        }
        fail(error) {
            this.busy = false;
            this.reading = null;
            if (this.account.abort.signal.aborted) return;
            // Rows a check had already taken before the failure are shown: the next check finds them
            // the same as the server's and would not build the index again.
            if (this.unbuilt && this.rows && this.live()) this.rebuild();
            // A library not read to the end stays so until it is read again (retry).
            this.failed = !this.complete;
            this.error = String(error?.message || error);
            console.warn('Tigerest Theater: the library was not read for the poster wall', this.error);
            this.emit();
        }

        async request(query) {
            const {api, user, abort} = this.account, jellyfin = window.TigerestServer?.isJellyfin?.();
            // Jellyfin has the user in the query, takes its token from one header only, and knows its fields by a list.
            const url = jellyfin ? api.getUrl('Items', {...query, ...(query.Fields ? {Fields: window.TigerestServer.fields(query.Fields)} : {}), userId: user}) : api.getUrl('Users/' + user + '/Items', query);
            const response = await this.store.fetch(url, {headers: {...(jellyfin ? {Authorization: `MediaBrowser Token="${api.accessToken()}"`} : {'X-Emby-Token': api.accessToken()}), Accept: 'application/json'}, signal: abort.signal});
            if (!response.ok) throw Object.assign(new Error('library list: HTTP ' + response.status), {status: response.status});
            const stamp = Date.parse(response.headers?.get?.('Date') || '');
            return {data: await response.json(), at: Number.isFinite(stamp) ? stamp : this.store.now()};
        }
        // Every item of one type under this library. Returns the server's time of the first answer.
        async pages(type, query, each) {
            let at = 0;
            for (let start = 0; ; start += PAGE) {
                const page = await this.request({ParentId: this.view.id, Recursive: true, EnableTotalRecordCount: false, SortBy: 'SortName', SortOrder: 'Ascending', ...LISTS[type], ...query, StartIndex: start, Limit: PAGE});
                if (!start) at = page.at;
                const items = page.data.Items || [];
                each(items);
                if (items.length < PAGE) return at;
            }
        }
        async total(type, query = {}) {
            const page = await this.request({ParentId: this.view.id, Recursive: true, IncludeItemTypes: type, EnableImages: false, EnableUserData: false, ...query, EnableTotalRecordCount: true, Limit: 0});
            return Number(page.data.TotalRecordCount) || 0;
        }
        take(into, type, items) {
            const [kind, list] = SHELVES[type];
            for (const item of items) into[list].set(String(item.Id), rows[kind](item));
        }
        // The TMDB ids of Series items that hold seasons or episodes without being listed.
        async strays(into) {
            const unknown = strays({series: [...into.series.values()], seasons: [...into.seasons.values()], episodes: [...into.episodes.values()]}).filter(id => !(id in into.strayTmdb));
            for (let at = 0; at < unknown.length; at += STRAYS) {
                const batch = unknown.slice(at, at + STRAYS);
                const found = (await this.request({Ids: batch.join(','), EnableImages: false, EnableUserData: false, Fields: 'ProviderIds'})).data.Items || [];
                // One that has no TMDB id is not asked about again: its name decides.
                for (const id of batch) into.strayTmdb[id] = '';
                for (const item of found) into.strayTmdb[String(item.Id)] = tmdbOf(item);
            }
        }

        rebuild() {
            const from = this.rows;
            const lists = {series: [...from.series.values()], seasons: [...from.seasons.values()], episodes: [...from.episodes.values()], movies: [...from.movies.values()], strayTmdb: from.strayTmdb, complete: this.complete};
            const library = assemble(this.view, lists);
            this.hidden = library.hidden;
            this.index = build(library, this.store.worksFor(), clockAt(this.store.now(), this.store.local));
            this.unbuilt = false;
            // An answer from the backend rebuilds the index too: a library still not read to the end keeps saying so.
            if (this.complete) this.failed = false;
            if (!this.failed) this.error = '';
            this.emit();
        }
        // The Emby id of one episode of a card, for playing it: the copy not
        // watched yet when the library holds the episode twice.
        episodeId(card, season, number) {
            const rows = this.rows, hidden = this.hidden || {}, owner = id => hidden[id] || id;
            let seen = '';
            for (const row of rows?.episodes.values() || []) {
                if (row.v[0] !== number) continue;
                const under = rows.seasons.get(row.season);
                if ((under ? under.i : row.si) !== season || (owner(under?.sid || row.sid) !== card && owner(row.sid) !== card)) continue;
                if (!row.v[3]) return row.id;
                seen ||= row.id;
            }
            return seen;
        }

        // Once more from the start, after a first reading that failed part of the way.
        retry() {
            if (this.busy || !this.live()) return this.started || Promise.resolve();
            Object.assign(this, {error: '', failed: false, started: null});
            this.emit();
            return this.start();
        }

        // From the device's record when there is one, else from the server.
        start() {
            return this.started ||= (async () => {
                const record = await Promise.resolve().then(() => this.store.storage.read(this.key)).catch(() => null);
                if (!this.live()) return;
                if (record?.format === FORMAT && record.type === this.view.type) {
                    this.rows = {series: new Map(record.series.map(row => [row.id, row])), seasons: new Map(record.seasons.map(row => [row.id, row])),
                        episodes: new Map(record.episodes.map(row => [row.id, row])), movies: new Map(record.movies.map(row => [row.id, row])), strayTmdb: record.strayTmdb || {}};
                    this.meta = {full: record.full, synced: record.synced, delta: record.delta, userDelta: record.userDelta, skew: record.skew || TYPES[this.view.type].map(() => 0)};
                    this.stored = record.synced;
                    this.complete = true;
                    this.rebuild();
                    this.store.learn(this);
                    await this.refresh(true);
                } else await this.download();
            })().catch(error => this.fail(error));
        }

        // All of it. The first time, what makes a wall comes first (the shows,
        // their seasons, what aired lately) and every episode follows.
        async download() {
            const fresh = emptyRows(), first = !this.rows, types = TYPES[this.view.type], reading = this.reading = {gone: new Set(), cut: false};
            const clean = () => { if (without(fresh, reading.gone)) reading.cut = true; };
            this.busy = true;
            let synced;
            if (this.view.type === 'movies') synced = await this.pages('Movie', {}, items => this.take(fresh, 'Movie', items));
            else {
                const since = new Date(this.store.now() - RECENT).toISOString();
                [synced] = await Promise.all([this.pages('Series', {}, items => this.take(fresh, 'Series', items)), this.pages('Season', {}, items => this.take(fresh, 'Season', items)),
                    first ? this.pages('Episode', {MinPremiereDate: since}, items => this.take(fresh, 'Episode', items)) : 0]);
                await this.strays(fresh);
                if (!this.live()) return;
                if (first) {
                    clean();
                    Object.assign(this, {rows: fresh, complete: false});
                    this.rebuild();
                    this.store.learn(this);
                }
                const every = emptyRows();
                await this.pages('Episode', {}, items => this.take(every, 'Episode', items));
                fresh.episodes = every.episodes;
                await this.strays(fresh);
            }
            // A server that ignores these two would answer every check with the whole list.
            const ahead = new Date(synced + 365 * DAY).toISOString();
            const answers = async (type, query) => {
                try { return await this.total(type, query) === 0; } catch (error) {
                    if (error?.status !== 500) throw error;
                    return false;                   // it cannot do it: the lists and counts have to tell
                }
            };
            const delta = await answers(types.join(','), changedSince(ahead));
            // Jellyfin takes the second one for the date of the item itself: it says nothing about what was watched.
            const userDelta = this.view.type === 'tvshows' && !window.TigerestServer?.isJellyfin?.() && await answers('Episode', {MinDateLastSavedForUser: ahead});
            // How far the server's own counts are from what its lists gave. Nothing, as a rule;
            // a server where they differ is not read in full again at every check because of it.
            const counts = await Promise.all(types.map(type => this.total(type)));
            // What was deleted meanwhile can still be in the lists, not in the counts; and behind it a page may have
            // been cut short. No difference of such a reading is the server's own: the next check reads once more.
            clean();
            const skew = types.map((type, at) => reading.cut ? 0 : counts[at] - fresh[SHELVES[type][1]].size);
            if (!this.live()) return;
            Object.assign(this, {rows: fresh, complete: true, busy: false, reading: null, meta: {full: this.store.now(), synced, delta, userDelta, skew}});
            this.rebuild();
            this.store.learn(this);
            console.info('Tigerest Theater: poster wall knows ' + (fresh.series.size || fresh.movies.size) + ' works of one library');
            await this.save();
        }

        // What changed on the server since the last check, and what this user
        // has watched or marked since. force: check now, even right after another.
        refresh(force = false) {
            // A first reading that failed is not checked for changes: it is read again.
            if (this.failed && !this.busy && this.live()) return this.retry().then(() => true);
            if (!this.rows || !this.complete || !this.live()) return Promise.resolve(false);
            if (this.refreshing) return this.refreshing;
            if (!force && this.store.now() - this.checked < REFRESH) return Promise.resolve(false);
            this.checked = this.store.now();
            const work = (async () => {
                const {meta, rows: held} = this, types = TYPES[this.view.type], series = this.view.type === 'tvshows';
                if (this.store.now() - meta.full > RENEW) { await this.download(); return true; }
                let changed = false, synced = meta.synced;
                const put = (list, id, row) => { if (!same(held[list].get(id), row)) { held[list].set(id, row); changed = this.unbuilt = true; } };
                if (meta.delta) {
                    const since = new Date(meta.synced - OVERLAP).toISOString();
                    const stamps = await Promise.all(types.map(type => this.pages(type, changedSince(since), items => { for (const item of items) put(SHELVES[type][1], String(item.Id), rows[SHELVES[type][0]](item)); })));
                    synced = stamps[0];
                }
                // Favourites, and for a film whether it was watched.
                const marks = async type => this.pages(type, STATE, items => {
                    for (const item of items) { const row = held[SHELVES[type][1]].get(String(item.Id)); if (row) put(SHELVES[type][1], row.id, {...row, ud: userData(item.UserData)}); }
                });
                const watched = async query => this.pages('Episode', {...STATE, ...query}, items => {
                    for (const item of items) {
                        const row = held.episodes.get(String(item.Id));
                        if (row) put('episodes', row.id, {...row, v: [row.v[0], row.v[1], row.v[2], item.UserData?.Played ? 1 : 0, minute(item.UserData?.LastPlayedDate), row.v[5]]});
                    }
                });
                if (!series) await marks('Movie');
                else {
                    const since = new Date(meta.synced - OVERLAP).toISOString();
                    await Promise.all([marks('Series'), meta.userDelta ? watched({MinDateLastSavedForUser: since}) : null]);
                    // The count of watched episodes tells whether that was all of it.
                    const playedCount = () => { let count = 0; for (const row of held.episodes.values()) if (row.v[3]) count++; return count; };
                    if (!meta.userDelta || await this.total('Episode', {IsPlayed: true}) !== playedCount()) {
                        const seen = new Set();
                        await this.pages('Episode', {...STATE, IsPlayed: true}, items => {
                            for (const item of items) {
                                const row = held.episodes.get(String(item.Id));
                                seen.add(String(item.Id));
                                if (row) put('episodes', row.id, {...row, v: [row.v[0], row.v[1], row.v[2], 1, minute(item.UserData?.LastPlayedDate), row.v[5]]});
                            }
                        });
                        for (const row of [...held.episodes.values()]) if (row.v[3] && !seen.has(row.id)) put('episodes', row.id, {...row, v: [row.v[0], row.v[1], row.v[2], 0, row.v[4], row.v[5]]});
                    }
                }
                // Items that are gone, or that the changes did not bring: the counts no longer agree.
                const totals = await Promise.all(types.map(type => this.total(type)));
                if (!this.live()) return false;
                if (types.some((type, at) => totals[at] - held[SHELVES[type][1]].size !== meta.skew[at])) { await this.download(); return true; }
                await this.strays(held);
                if (!this.live()) return false;
                this.meta = {...meta, synced};
                this.error = '';
                if (changed || this.unbuilt) this.rebuild();
                // An unchanged library is written again only to move its date along.
                if (changed || synced - this.stored > DAY / 4) await this.save();
                this.store.learn(this);
                return changed;
            })().catch(error => { this.fail(error); return false; }).finally(() => { if (this.refreshing === work) this.refreshing = null; });
            return this.refreshing = work;
        }

        // The server says these are gone: they leave the wall at once, and the check behind it finds its counts in order
        // instead of reading the whole library again.
        remove(ids) {
            if (!this.live()) return;
            const {reading} = this;                 // one under way has perhaps got them already
            for (const id of ids) reading?.gone.add(id);
            const any = this.rows && without(this.rows, new Set(ids));
            if (any && reading) reading.cut = true;
            if (any) this.rebuild();
            if (!any && !reading) return;
            void Promise.all([this.started, this.refreshing]).then(() => this.refresh(true)).then(() => this.save());
        }

        save() {
            const {rows: held, meta} = this;
            if (!held || !meta || !this.complete || !this.live()) return Promise.resolve();
            return Promise.resolve().then(() => this.store.storage.write(this.key, {format: FORMAT, type: this.view.type, name: this.view.name, ...meta, series: [...held.series.values()], seasons: [...held.seasons.values()],
                episodes: [...held.episodes.values()], movies: [...held.movies.values()], strayTmdb: held.strayTmdb})).then(() => { this.stored = meta.synced; }).catch(() => {});
        }
    }

    class AnimeStore {
        constructor({connectionManager, events, storage = browserStorage, fetch = (...args) => window.fetch(...args), now = Date.now, local = deviceTime, poll = 2000} = {}) {
            Object.assign(this, {connectionManager, events, storage, fetch, now, local, account: null, shelves: new Map(), works: null, lastKey: '', dropped: '', backendRetry: 0, listeners: new Set()});
            this.watch = this.watch.bind(this);
            // What the server says of its libraries: the next look at any of them checks what is new, however soon it comes.
            this.heard = (event, message) => {
                if (message?.MessageType !== 'LibraryChanged') return;
                const gone = (message.Data?.ItemsRemoved || []).map(String);
                for (const shelf of this.shelves.values()) { shelf.checked = 0; if (gone.length) shelf.remove(gone); }
            };
            this.signedOut = () => {
                const key = this.account?.key || this.lastKey;
                this.leave();
                this.lastKey = '';
                if (key) this.drop(key + '|');
            };
            events?.on?.(connectionManager, 'localusersignedin', this.watch);
            events?.on?.(connectionManager, 'localusersignedout', this.signedOut);
            if (poll) this.timer = setInterval(this.watch, poll);
            this.watch();
        }
        // On Jellyfin the wall is a native page only; without those its library pages stay as they are.
        enabled() { return window.jmpInfo?.settings?.main?.animeWall !== false && (!window.TigerestServer?.isJellyfin?.() || window.TigerestNativePages?.enabled?.() === true); }
        // Whether there are native pages is said a moment after the start.
        undecided() { const pages = window.TigerestNativePages; return Boolean(pages && window.TigerestServer?.isJellyfin?.() && window.jmpInfo?.settings?.main?.animeWall !== false && !pages.enabled?.() && !pages.refused?.()); }
        metadata() { return window.jmpInfo?.settings?.main?.animeMetadata !== false; }
        drop(prefix) { Promise.resolve().then(() => this.storage.clear(prefix)).catch(() => {}); }
        on(listener) { this.listeners.add(listener); return () => this.listeners.delete(listener); }

        // Follow the signed-in user: what is kept belongs to one user of one server.
        watch() {
            const api = this.connectionManager?.currentApiClient?.();
            const user = api && typeof api.getUrl === 'function' && api.accessToken?.() ? api.getCurrentUserId?.() : '';
            const key = user ? api.serverId() + '|' + user : '';
            if (key && !this.enabled()) {
                if (this.undecided()) return;
                // Switched off: nothing of it stays on the device either.
                this.leave();
                if (this.dropped !== key) this.drop((this.dropped = key) + '|');
                return;
            }
            this.dropped = '';
            if (key !== (this.account?.key || '') || (key && this.account.api !== api)) {
                this.leave();
                if (key) this.enter(api, String(user), key);
            }
            // The backend's part goes when its own setting is switched off, and comes back with it.
            const account = this.account;
            if (account?.works && this.metadata() !== account.asking) {
                account.asking = this.metadata();
                if (!account.asking) { this.works = null; this.drop(account.key + '|#works'); } else this.works = this.blank();
                this.backendRetry = 0;
                for (const shelf of this.shelves.values()) if (shelf.rows) { shelf.rebuild(); this.learn(shelf); }
            }
        }
        leave() {
            if (!this.account) return;
            this.account.abort.abort();
            this.events?.off?.(this.account.api, 'message', this.heard);
            this.lastKey = this.account.key;
            clearTimeout(this.saveTimer);
            Object.assign(this, {account: null, works: null, backendRetry: 0});
            this.shelves.clear();
            for (const listener of [...this.listeners]) listener();
        }
        enter(api, user, key) {
            const account = this.account = {api, user, key, abort: new AbortController(), asking: this.metadata(), works: false};
            this.events?.on?.(api, 'message', this.heard);
            account.ready = Promise.resolve().then(() => account.asking ? this.storage.read(key + '|#works') : null).catch(() => null).then(record => {
                if (this.account !== account) return;
                account.works = true;
                this.works = !this.metadata() ? null : record?.format === FORMAT ? record : this.blank();
            });
        }
        blank() { return {format: FORMAT, tv: {}, movie: {}, subjects: {}, names: {}, schedule: null}; }

        // The library of one of the user's views: {id, name, type}, type being
        // Emby's CollectionType. null when nobody is signed in, the wall is
        // switched off, or the view is no library of shows or films.
        open(view) {
            this.watch();
            const account = this.account;
            if (!account || !TYPES[view?.type]) return null;
            let shelf = this.shelves.get(String(view.id));
            if (!shelf) this.shelves.set(String(view.id), shelf = new Shelf(this, account, view));
            // A library opened again in the same session is checked for what changed since (at most every REFRESH).
            account.ready.then(() => shelf.started ? shelf.refresh() : shelf.start());
            return shelf;
        }

        // ---- the backend ----

        worksFor() { return this.metadata() ? this.works : null; }
        // The community service's address: the one on the home network when the
        // server itself is reached there, the public one otherwise.
        base() { return window.TigerestCommunityClient?.baseFor?.(this.account?.api?.serverAddress?.()) || ''; }
        imageUrl(subject) { const base = this.base(); return base && subject ? base + '/anime/images/' + encodeURIComponent(subject) : ''; }
        async backend(path, options = {}) {
            const base = this.base(), account = this.account;
            if (!base || !account) throw new Error('no backend');
            const controller = new AbortController(), stop = () => controller.abort(), timer = setTimeout(stop, BACKEND_TIMEOUT);
            account.abort.signal.addEventListener('abort', stop, {once: true});
            try {
                // Nothing of the Emby session goes along: no token, no server id, no user id.
                const response = await this.fetch(base + path, {...options, credentials: 'omit', redirect: 'error', cache: 'no-store', signal: controller.signal});
                if (!response.ok) throw new Error('anime data: HTTP ' + response.status);
                const body = await response.json();
                return body?.data || body;
            } finally {
                clearTimeout(timer);
                account.abort.signal.removeEventListener('abort', stop);
            }
        }
        unreachable(error) {
            this.backendRetry = this.now() + BACKEND_RETRY;
            if (!this.account?.abort.signal.aborted) console.info('Tigerest Theater: no anime data from the backend for now', String(error?.message || error));
        }
        // Ask the backend about what this library holds and the device does not
        // know yet, or has known for long enough. Only TMDB ids and season
        // numbers are sent.
        learn(shelf) {
            const works = this.works, account = this.account;
            if (!this.metadata() || !works || !shelf.index || this.now() < this.backendRetry) return Promise.resolve(false);
            if (shelf.learning) return shelf.learning;
            const now = this.now(), tv = [], movie = [];
            // "retry": the backend was still finding out about this one and said when to ask again.
            const due = known => !known || Boolean(known.retry && now >= known.retry);
            // Two cards can carry one TMDB id (a library that lists a later season as a show of its own),
            // and other libraries keep theirs in the same record: one question per id, with every season
            // any of them holds, so that an answer never drops what another card needs.
            const shows = new Map(), films = new Set();
            for (const card of shelf.index.cards) {
                // An id is whatever the library's owner typed into Emby; only a TMDB number is worth asking about.
                if (!/^[1-9]\d{0,9}$/.test(card.tmdb || '')) continue;
                if (card.kind === 'movie') { films.add(card.tmdb); continue; }
                const show = shows.get(card.tmdb) || {seasons: new Set(), current: false};
                for (const season of card.seasons) if (Number.isInteger(season.i) && season.i >= 0 && season.i <= 999) show.seasons.add(season.i);
                show.current ||= Boolean(card.airing || card.seasons.some(season => season.upcoming));
                shows.set(card.tmdb, show);
            }
            for (const id of films) if (due(works.movie[id]) || now - works.movie[id].at > WORKS_TTL) movie.push(id);
            for (const [id, show] of shows) {
                const known = works.tv[id];
                if (!show.seasons.size || !(due(known) || now - known.at > (show.current ? AIRING_TTL : WORKS_TTL) || [...show.seasons].some(number => !known.asked.includes(number)))) continue;
                for (const number of known?.asked || []) show.seasons.add(number);
                tv.push({id, seasons: [...show.seasons].sort((a, b) => a - b)});
            }
            if (!tv.length && !movie.length) return Promise.resolve(false);
            const work = (async () => {
                const asked = [...tv.map(one => ['tv', one]), ...movie.map(id => ['movie', id])];
                let again = 0;
                for (let at = 0; at < asked.length; at += BATCH) {
                    const batch = asked.slice(at, at + BATCH), body = {tv: batch.filter(one => one[0] === 'tv').map(one => one[1]), movie: batch.filter(one => one[0] === 'movie').map(one => one[1])};
                    const answer = await this.backend('/anime/works', {method: 'POST', headers: {'Content-Type': 'application/json'}, body: JSON.stringify(body)});
                    if (this.account !== account || this.works !== works) return false;
                    // An id the backend has nothing for is remembered too, and not asked about again for a week,
                    // unless the backend says it is still finding out ("again", in seconds): then once more after
                    // that, and no more than three times over.
                    const retry = Number(answer.again) > 0 ? now + Math.min(3600, Math.max(60, Number(answer.again))) * 1000 : 0;
                    const marked = had => { const tries = (had?.tries || 0) + 1; if (!retry || tries > RETRIES) return {}; again = retry; return {retry, tries}; };
                    for (const one of body.tv) {
                        const got = answer.tv?.[one.id], lacks = one.seasons.some(number => number > 0 && !got?.seasons?.[number]);
                        works.tv[one.id] = {at: now, asked: one.seasons, seasons: got?.seasons || null, others: got?.others || null, ...(lacks ? marked(works.tv[one.id]) : {})};
                    }
                    for (const id of body.movie) works.movie[id] = {at: now, ...(answer.movie?.[id] || marked(works.movie[id]))};
                    Object.assign(works.subjects, answer.subjects || {});
                    Object.assign(works.names, answer.names || {});
                }
                for (const open of this.shelves.values()) if (open.rows) open.rebuild();
                this.saveWorks();
                if (again) setTimeout(() => { if (shelf.live()) this.learn(shelf); }, again - now + 1000);
                return true;
            })().catch(error => { this.unreachable(error); return false; }).finally(() => { if (shelf.learning === work) shelf.learning = null; });
            // What the library came to hold while that was under way (the seasons only its episodes tell of).
            work.then(answered => { if (answered && shelf.live()) this.learn(shelf); });
            return shelf.learning = work;
        }
        // The quarter of today, as the backend names it: 2026-10. It begins with the schedule's day, at five: in the night
        // before, the list is still of the evening's broadcasts.
        quarter() { const {today} = clockAt(this.now() - DAY_STARTS * HOUR, this.local); return today.slice(0, 4) + '-' + pad(Math.floor((Number(today.slice(5, 7)) - 1) / 3) * 3 + 1); }
        // What is known of this quarter without asking.
        keptSchedule() { const kept = this.works?.schedule; return kept?.quarter === this.quarter() ? kept : null; }
        // This quarter's broadcasts as the backend lists them, or null.
        async schedule() {
            const works = this.works;
            if (!this.metadata() || !works) return null;
            const quarter = this.quarter(), kept = this.keptSchedule();
            if ((kept && this.now() - kept.at < SCHEDULE_TTL) || this.now() < this.backendRetry) return kept;
            try {
                const answer = await this.backend('/anime/schedule?quarter=' + quarter);
                if (this.works !== works) return null;
                works.schedule = {quarter, items: answer.items || [], at: this.now()};
                this.saveWorks();
                return works.schedule;
            } catch (error) {
                this.unreachable(error);
                return kept;
            }
        }
        saveWorks() {
            clearTimeout(this.saveTimer);
            this.saveTimer = setTimeout(() => {
                const works = this.works, account = this.account, now = this.now();
                if (!works || !account) return;
                // What no library has asked about for a month goes, and with it the subjects only it used.
                const used = new Set();
                for (const [id, one] of Object.entries(works.tv)) {
                    if (now - one.at > FORGET) { delete works.tv[id]; continue; }
                    for (const matches of Object.values(one.seasons || {})) for (const match of matches) used.add(String(match.subject));
                    for (const match of one.others || []) used.add(String(match.subject));
                }
                for (const [id, one] of Object.entries(works.movie)) { if (now - one.at > FORGET) delete works.movie[id]; else if (one.subject) used.add(String(one.subject)); }
                for (const id of Object.keys(works.subjects)) if (!used.has(id)) delete works.subjects[id];
                Promise.resolve().then(() => this.storage.write(account.key + '|#works', works)).catch(() => {});
            }, 1500);
        }
        state() {
            return {enabled: this.enabled(), metadata: this.metadata(), account: this.account?.key || '', libraries: [...this.shelves.values()].map(shelf => ({id: shelf.view.id, type: shelf.view.type,
                works: shelf.index?.cards.length ?? null, complete: shelf.complete, enriched: shelf.index?.enriched ?? null, synced: shelf.meta?.synced ?? null, error: shelf.error})),
                known: this.works ? Object.keys(this.works.tv).length + Object.keys(this.works.movie).length : null};
        }
    }

    window.TigerestAnimeIndex = {rows, strays, assemble, build, query, sort, directionOf, SORTS, presets, view, posterOf, schedule, keepsUp, quarterOf, quarterShown, premiereOf, groupOf, slotOf,
        clockAt, zoneTime, daysBetween, day, minute, WEEKDAYS, WEEK_ORDER, SEASON_NAMES, DAY_STARTS, AnimeStore, instance: null};
    window._animeIndexPlugin = class extends AnimeStore {
        constructor(options) { super(options); window.TigerestAnimeIndex.instance = this; }
    };
})();

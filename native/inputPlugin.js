(function() {
const remap = {
    "play_pause": "playpause",
    "seek_forward": "fastforward",
    "seek_backward": "rewind",
    "host:fullscreen": "togglefullscreen",
    "cycle_audio": "changeaudiotrack",
    "cycle_subtitles": "changesubtitletrack",
    "increase_volume": "volumeup",
    "decrease_volume": "volumedown",
    "step_backward": "previouschapter",
    "step_forward": "nextchapter",
    "enter": "select",
}

// ---- the order of a show's specials ----
// Emby lists season 0 by air date, and episodes released on one day (an OVA
// with two to a disc) come in no particular order.
const isSpecial = item => item?.Type === 'Episode' && item.ParentIndexNumber === 0;

// Every unbroken run of specials by episode number. A special Emby lists
// between two regular episodes stays between them.
function sortSpecials(items, special = isSpecial) {
    const out = [];
    for (let at = 0; at < items.length;) {
        if (!special(items[at])) { out.push(items[at++]); continue; }
        const run = [];
        while (at < items.length && special(items[at])) run.push(items[at++]);
        const number = item => Number.isInteger(item.IndexNumber) ? item.IndexNumber : 1e9;
        out.push(...run.sort((a, b) => number(a) - number(b)));
    }
    return out;
}

// Move specials that carry on from a season to the end of that season.
// `answer` is the backend's (docs/backend-anime-metadata.md): which Bangumi
// subject each range of episodes is, and which subject is whose sequel. What
// the relations or the library's own air dates do not bear out stays put.
const AIR_SLACK = 21 * 86400e3;
function placeSpecials(items, show, subjects) {
    const aired = item => Date.parse(item.PremiereDate || '');
    const parts = Object.entries(show?.seasons || {}).flatMap(([season, matches]) => (matches || [])
        .filter(match => subjects?.[match.subject] && match.match !== 'low')
        .map(match => {
            const from = match.episodes?.[0] || 1, to = match.episodes?.[1] || Infinity;
            return {id: String(match.subject), special: Number(season) === 0, manual: match.match === 'manual',
                begins: Date.parse(match.airs?.[0] || ''), ends: Date.parse(match.airs?.[1] || ''), relations: subjects[match.subject].relations || [],
                own: items.filter(item => item.Type === 'Episode' && item.ParentIndexNumber === Number(season) && item.IndexNumber >= from && item.IndexNumber <= to)};
        })).filter(part => part.own.length);
    const fits = (part, item) => part.manual || (aired(item) >= part.begins - AIR_SLACK && aired(item) <= part.ends + AIR_SLACK);
    const related = (part, type, id) => part.relations.some(one => one.type === type && String(one.subject) === id);
    let out = items;
    const tails = new Map();        // subject -> the episode the next sequel goes after
    for (const part of parts.filter(one => one.special).sort((a, b) => a.begins - b.begins)) {
        if (!part.own.every(item => fits(part, item))) continue;
        const before = parts.find(one => one !== part && (!one.special || tails.has(one.id)) &&
            (related(part, '前传', one.id) || related(one, '续集', part.id)));
        if (!before) continue;
        const last = before.own[before.own.length - 1];
        if (!fits(before, last) || !(aired(last) <= aired(part.own[0]))) continue;
        const rest = out.filter(item => !part.own.includes(item)), at = rest.indexOf(tails.get(before.id) || last) + 1;
        // Released after the next season had begun: whether it is watched before that one is not known.
        const next = rest.slice(at).find(item => !isSpecial(item));
        if (next && !(aired(next) >= aired(part.own[0]))) continue;
        out = [...rest.slice(0, at), ...part.own, ...rest.slice(at)];
        const tail = part.own[part.own.length - 1];
        tails.set(part.id, tail);
        tails.set(before.id, tail);
    }
    return out;
}

// Puts Emby's own play queue in order, so that the episode list, previous /
// next and what plays by itself after an episode all agree. Only a queue Emby
// filled in from one episode, season or show is touched, once, as it starts;
// playlists, hand-picked episodes and shuffled queues keep their order.
class SpecialOrder {
    constructor(playbackManager, connectionManager) {
        Object.assign(this, {playbackManager, connectionManager, started: null, asked: null, asked_before: null, shows: new Map()});
        this.play = playbackManager.play;
        if (typeof this.play !== 'function') return;
        const order = this;
        this.wrapped = playbackManager.play = function(options) {
            const asked = options?.items?.map(item => item?.Id) || options?.ids || [];
            const one = asked.length === 1 && asked[0] && !options.shuffle ? String(asked[0]) : null;
            order.asked_before = order.asked;
            order.asked = {id: one, before: new Set(order.items().map(item => item.PlaylistItemId))};
            order.started = one ? order.asked : null;
            return order.play.apply(this, arguments);
        };
    }
    destroy() {
        this.started = null;
        if (this.wrapped && this.playbackManager.play === this.wrapped) this.playbackManager.play = this.play;
    }
    items() { return this.playbackManager._playQueueManager?.getPlaylist?.() || []; }

    // The episodes of a queue Emby filled in by itself from one episode, season
    // or show, or null: not a playlist, episodes picked by hand or a shuffled queue.
    filledIn(items) {
        const episodes = items.filter(item => item.Type === 'Episode'), first = episodes[0];
        // While the next queue is being fetched the old one is still there.
        const asked = this.asked?.before.has(items[0]?.PlaylistItemId) ? this.asked_before : this.asked;
        if (!first?.SeriesId || !asked?.id || this.playbackManager._playQueueManager.getShuffle?.()) return null;
        if (episodes.some(item => item.SeriesId !== first.SeriesId) || new Set(episodes.map(item => item.Id)).size !== episodes.length) return null;
        return [first.SeriesId, ...episodes.flatMap(item => [item.Id, item.SeasonId])].some(id => String(id) === asked.id) ? episodes : null;
    }

    // Called whenever the queue may have changed; `changed` is told of an order that comes later.
    check(changed) {
        const started = this.started, queue = this.playbackManager._playQueueManager;
        if (!started || typeof queue?.movePlaylistItem !== 'function') return;
        const items = this.items(), current = items.find(item => item.PlaylistItemId === this.playbackManager.getCurrentPlaylistItemId());
        // The queue before this one is still there, or an intro is playing ahead of the episode.
        if (!current || current.Type !== 'Episode' || started.before.has(current.PlaylistItemId)) return;
        this.started = null;
        const episodes = items.filter(item => item.Type === 'Episode');
        if (!current.SeriesId || episodes.length < 2 || !episodes.some(isSpecial) || queue.getShuffle?.() ||
            ![current.Id, current.SeasonId, current.SeriesId].map(String).includes(started.id) ||
            episodes.some(item => item.SeriesId !== current.SeriesId) || new Set(episodes.map(item => item.Id)).size !== episodes.length) return;
        const sorted = sortSpecials(items);
        this.arrange(items, sorted);
        if (episodes.every(isSpecial)) return;
        this.ask(current, episodes).then(answer => {
            if (!answer || queue.getShuffle?.() || this.started) return;
            const now = this.items();
            // Changed by the user, or another queue, in the meantime.
            if (now.length !== sorted.length || now.some((item, i) => item.PlaylistItemId !== sorted[i].PlaylistItemId)) return;
            if (this.arrange(now, placeSpecials(now, answer.show, answer.subjects))) changed();
        }).catch(error => console.info('PlayerMedia: no anime data for the order of the specials', String(error?.message || error)));
    }
    arrange(items, target) {
        const queue = this.playbackManager._playQueueManager, held = items.map(item => item.PlaylistItemId);
        let moved = false;
        target.forEach(({PlaylistItemId: id}, at) => {
            if (held[at] === id) return;
            queue.movePlaylistItem(id, at);
            held.splice(at, 0, held.splice(held.indexOf(id), 1)[0]);
            moved = true;
        });
        // Emby's own screens and its report to the server read the queue again.
        const player = this.playbackManager._currentPlayer;
        if (moved && player) window.Events?.trigger?.(player, 'playlistitemmove', []);
        return moved;
    }
    // What the backend knows about this show, or null. Only its TMDB id and
    // season numbers are sent, and nothing with 「获取番剧资料」 switched off.
    ask(episode, episodes) {
        if (window.jmpInfo?.settings?.main?.animeMetadata === false || typeof window.fetch !== 'function') return Promise.resolve(null);
        const api = this.connectionManager?.getApiClient?.(episode), base = window.TigerestCommunityClient?.baseFor?.(api?.serverAddress?.());
        if (!base || typeof api?.getItem !== 'function') return Promise.resolve(null);
        const seasons = [...new Set(episodes.map(item => item.ParentIndexNumber))].filter(n => Number.isInteger(n) && n >= 0 && n <= 999).sort((a, b) => a - b).slice(0, 200);
        const key = [episode.ServerId, episode.SeriesId, seasons.join()].join('/');
        if (!this.shows.has(key)) {
            const asking = (async () => {
                const series = await api.getItem(api.getCurrentUserId(), episode.SeriesId);
                const id = String(Object.entries(series?.ProviderIds || {}).find(([name]) => name.toLowerCase() === 'tmdb')?.[1] || '');
                if (!/^[1-9]\d{0,9}$/.test(id)) return null;
                // The backend knows anime only.
                if (series.Genres?.length && !series.Genres.some(name => /anim|动画|動畫|アニメ|卡通/i.test(name))) return null;
                const controller = new AbortController(), timer = setTimeout(() => controller.abort(), 20000);
                try {
                    const response = await window.fetch(base + '/anime/works', {method: 'POST', headers: {'Content-Type': 'application/json'},
                        body: JSON.stringify({tv: [{id, seasons}], movie: []}), credentials: 'omit', redirect: 'error', cache: 'no-store', signal: controller.signal});
                    if (!response.ok) throw new Error('HTTP ' + response.status);
                    const body = await response.json(), data = body?.data || body;
                    return data?.tv?.[id] ? {show: data.tv[id], subjects: data.subjects || {}} : null;
                } finally { clearTimeout(timer); }
            })();
            this.shows.set(key, asking);
            asking.catch(() => this.shows.delete(key));
        }
        return this.shows.get(key);
    }
}

// ---- what the player's episode page shows ----
// uosc draws the season beside the picture. The queue gives it names and
// numbers; this asks Emby for each episode's plot, length and still. Addresses
// go to the client, which hands uosc pixels and never an address.
class QueueDetails {
    constructor(playbackManager, connectionManager) {
        this.playbackManager = playbackManager;
        this.connectionManager = connectionManager;
        this.items = new Map();     // item id -> what Emby said about it
        this.key = '';
    }

    static async settings() {
        const module = await window.Emby.importModule('./modules/common/usersettings/usersettings.js');
        return module.default || module;
    }

    // `entries` is the offered list, `playlist` Emby's queue with full items.
    async update(player, entries, currentId, playlist, force) {
        if (typeof player.setPlaylistDetails !== 'function' || window.jmpInfo?.settings?.mpv?.enableUosc === false) return;
        const key = JSON.stringify([entries.map(entry => entry.PlaylistItemId), currentId]);
        if (key === this.key && force !== true) return;
        this.key = key;
        // Until the next playback they may be watched somewhere else, or somebody else signs in.
        if (!entries.length) { this.items = new Map(); this.watching = null; }
        const at = entries.findIndex(entry => entry.PlaylistItemId === currentId);
        const full = playlist.find(item => item.PlaylistItemId === currentId) || playlist[0];
        if (at < 0 || !full || full.MediaType === 'Audio' || !full.ServerId) return player.setPlaylistDetails({});
        try {
            const apiClient = this.connectionManager?.getApiClient?.(full);
            if (!apiClient) return;
            // A long queue is asked for in part; it moves along with playback.
            if (this.watching && this.watching !== entries[at].Id) this.items.delete(this.watching);    // it may be watched now
            this.watching = entries[at].Id;
            const near = entries.slice(Math.max(0, at - 30), at + 31), known = this.items;
            const unknown = [...new Set(near.map(entry => entry.Id))].filter(id => id && !known.has(id));
            const [settings, user, answer] = await Promise.all([
                QueueDetails.settings().catch(() => null),
                apiClient.getCurrentUser().catch(() => null),
                unknown.length ? apiClient.getItems(apiClient.getCurrentUserId(), {Ids: unknown.join(','), Fields: 'Overview,PremiereDate', EnableImageTypes: 'Primary,Thumb,Backdrop', EnableUserData: true}) : {Items: []}
            ]);
            for (const item of answer?.Items || []) known.set(item.Id, item);
            if (this.key !== key || this.items !== known) return;       // the queue moved on, or playback ended, meanwhile
            const hide = !!settings?.hideEpisodeSpoilerInfo?.();
            const items = {};
            near.forEach(entry => {
                const item = known.get(entry.Id);
                if (!item) return;
                const played = !!item.UserData?.Played || !!item.UserData?.PlaybackPositionTicks;
                const secret = hide && item.Type === 'Episode' && !played && entry.PlaylistItemId !== currentId;
                const detail = items[entry.PlaylistItemId] = {played: !!item.UserData?.Played};
                if (item.RunTimeTicks > 0) detail.minutes = item.RunTimeTicks / 600000000;
                const day = QueueDetails.day(item.PremiereDate);
                if (day) detail.date = day;
                if (!secret && item.Overview) detail.plot = item.Overview.replace(/<[^>]*>/g, ' ').trim().slice(0, 600);
                const still = secret ? null : QueueDetails.still(item);
                if (still) {
                    detail.picture = apiClient.getImageUrl(item.Id, Object.assign({maxWidth: 640}, still));
                    detail.large = apiClient.getImageUrl(item.Id, Object.assign({maxWidth: 1920}, still));
                }
            });
            const current = known.get(entries[at].Id) || full;
            player.setPlaylistDetails({
                series: current.SeriesName || '',
                // The conditions of Emby's own "next video" panel.
                offerNext: current.Type === 'Episode' && settings?.enableNextVideoInfoOverlay?.() !== false && this.playbackManager.getRepeatMode?.() !== 'RepeatOne',
                autoNext: user?.Configuration?.EnableNextEpisodeAutoPlay !== false,
                items
            });
        } catch (error) {
            // The list works without; the next change of the queue asks again.
            console.warn('PlayerMedia: episode details are unavailable:', error?.message || error);
        }
    }

    // The local day of a premiere, as Emby's own pages have it.
    static day(value) {
        const date = value ? new Date(value) : null;
        return date && date > 0 ? [date.getFullYear(), date.getMonth() + 1, date.getDate()].map(part => String(part).padStart(2, '0')).join('-') : '';
    }

    // An episode's own picture is a still. A film's is a poster: it has wide ones beside it.
    static still(item) {
        if (item.Type === 'Episode' || item.Type === 'Video' || item.Type === 'MusicVideo')
            return item.ImageTags?.Primary ? {type: 'Primary', tag: item.ImageTags.Primary} : null;
        if (item.ImageTags?.Thumb) return {type: 'Thumb', tag: item.ImageTags.Thumb};
        return item.BackdropImageTags?.[0] ? {type: 'Backdrop', index: 0, tag: item.BackdropImageTags[0]} : null;
    }
}

class inputPlugin {
    constructor({ inputManager, playbackManager, connectionManager }) {
        this.name = 'Input Plugin';
        this.type = 'input';
        this.id = 'inputPlugin';

        this.durationCheckInterval = null;
        this.positionUpdateInterval = null;
        this.attachedPlayer = null;
        this.streamingBitrateSignal = null;
        this.onStreamingBitrateRequested = null;
        this.streamingBitratePending = false;
        this.qualityOver = null;
        this.qualityNext = null;
        this.selectTrack = null;
        const specials = this.specials = new SpecialOrder(playbackManager, connectionManager);
        const details = new QueueDetails(playbackManager, connectionManager);

        (async () => {
            const api = await window.apiPromise;

            // For another quality or sound track of a transcode, and for subtitles that are burnt into its picture, the web clients
            // get another stream. What is chosen while one is on its way they would switch in the one before it, and of two on
            // their way the slower one would stay. So there is one change at a time, and the newest of each kind waits for it.
            const waiting = new Map();
            let changing = false, owed = null; // a text that Jellyfin has forgotten, because no stream came in place of this one
            const change = async (kind, value, take, replaced) => {
                waiting.get(kind)?.replaced?.();
                waiting.delete(kind);
                waiting.set(kind, {value, take, replaced});
                if (changing) return;
                changing = true;
                const done = {};
                while (waiting.size && this.selectTrack) {
                    const [next, one] = waiting.entries().next().value;
                    waiting.delete(next);
                    if (done[next] === one.value) continue; // chosen again while it was on its way
                    delete done[next];
                    try {
                        if (await one.take()) done[next] = one.value;
                    } catch (error) {
                        console.error('PlayerMedia: change failed:', error);
                    }
                }
                changing = false;
            };
            // True with the next stream of what plays, or with the web client's own answer (Emby gives one); false when something
            // else plays by then, or nothing. Jellyfin does not tell that no stream comes; a late one would undo what is chosen by then.
            const answered = (player, before, answer) => new Promise((resolve, reject) => {
                let over = false, rounds = 0;
                const end = (tell, value) => { over = true; tell(value); };
                const look = () => {
                    const now = player._currentPlayOptions;
                    if (over) return;
                    if (!this.selectTrack || playbackManager._currentPlayer !== player || now && now.item?.Id !== before.item?.Id) end(resolve, false);
                    else if (now && now !== before) {
                        if (owed?.playing === before && playbackManager.getSubtitleStreamIndex?.(player) < 0) playbackManager.setSubtitleStreamIndex(owed.index, player);
                        owed = null;
                        end(resolve, true);
                    }
                    else if (++rounds > (answer?.then ? 600 : 150)) end(reject, new Error('no new stream'));
                    else setTimeout(look, 200);
                };
                if (answer?.then) answer.then(() => end(resolve, true), error => end(reject, error));
                if (before) look();
            });

            // UOSC owns only the quality picker. Emby Web owns the stream
            // change so it can re-run PlaybackInfo with the current position,
            // media source, audio/subtitle tracks and play session.
            this.streamingBitrateSignal = api.player.streamingBitrateRequested;
            this.onStreamingBitrateRequested = (requestedBitrate) => {
                const bitrate = Number(requestedBitrate);
                let told = false, next = false;
                const report = (success, message = '') => {
                    if (told) return;
                    told = true;
                    this.streamingBitratePending = false;
                    this.qualityOver = this.qualityNext = null;
                    api.player.notifyStreamingBitrateResult(bitrate, success, message);
                };

                if (this.streamingBitratePending) {
                    api.player.notifyStreamingBitrateResult(bitrate, false, '上一次品质切换尚未完成');
                    return;
                }
                if (!Number.isSafeInteger(bitrate) || bitrate < 0) {
                    report(false, '无效的码率档位');
                    return;
                }

                const currentPlayer = playbackManager._currentPlayer;
                if (!currentPlayer || typeof playbackManager.setMaxStreamingBitrate !== 'function') {
                    report(false, '当前没有可切换的 Emby 播放流');
                    return;
                }

                change('Quality', bitrate, async () => {
                    this.streamingBitratePending = true;
                    const player = playbackManager._currentPlayer, playing = player?._currentPlayOptions;
                    if (!player) return report(false, '当前没有可切换的 Emby 播放流');
                    // Emby gives no answer when the viewer declines the new stream, or stops the film before it has come.
                    // The next episode is asked for with the new quality all the same: its start is the answer. Emby names one
                    // that waits also when it ends with an error, which it then says itself, and when it does not go on to it.
                    const over = () => report(false, '播放已经停止，没有切换品质');
                    this.qualityOver = goesOn => { next = goesOn; if (goesOn) setTimeout(over, 30000); else over(); };
                    this.qualityNext = () => { if (next) report(true); };
                    let answer;
                    try {
                        answer = playbackManager.setMaxStreamingBitrate({
                            enableAutomaticBitrateDetection: bitrate === 0,
                            maxBitrate: bitrate,
                        }, player);
                    } catch (error) {
                        console.error('PlayerMedia: streaming bitrate switch failed:', error);
                        return report(false, error?.message || '无法发起品质切换');
                    }
                    Promise.resolve(answer).then(() => {
                        report(true);
                    }).catch(error => {
                        console.error('PlayerMedia: streaming bitrate switch failed:', error);
                        report(false, error?.message || 'Emby 服务器拒绝了品质切换');
                    });
                    if (answer?.then || playing) await answered(player, playing, answer).catch(() => {});
                }, () => api.player.notifyStreamingBitrateResult(bitrate, true, ''));
            };
            this.streamingBitrateSignal.connect(this.onStreamingBitrateRequested);

            // A sound track or subtitle chosen in the player's own menu. Emby and
            // Jellyfin keep what their playback manager was asked for: for another
            // quality, the next episode and the next visit. It switches a track the
            // stream has in place and gets another stream only for one it lacks.
            // False: no player of this page takes it.
            const takeTrack = async (type, index, player, item) => {
                const name = 'set' + type + 'StreamIndex', playing = player._currentPlayOptions, transcode = playing?.playMethod === 'Transcode';
                if (playbackManager._currentPlayer !== player || playing?.item?.Id !== item) return false; // it was for what played before
                const held = () => playbackManager.getSubtitleStreamIndex?.(player) ?? -1, left = held();
                const burnt = at => transcode && !!playing.mediaSource?.MediaStreams?.some(one =>
                    one.Type === 'Subtitle' && one.Index === at && one.DeliveryMethod === 'Encode');
                // From burnt-in subtitles to a text they get a stream without any and forget the text. Emby can be told to
                // get it with the text; Jellyfin is asked for none, and for the text once that stream is there.
                const out = type === 'Subtitle' && index >= 0 && burnt(left) && !burnt(index), knows = playbackManager[name].length > 2;
                if (type === 'Subtitle') owed = null;
                try {
                    const answer = !out ? playbackManager[name](index, player)
                        : knows ? playbackManager[name](index, player, true) : playbackManager[name](-1, player);
                    const comes = transcode && (type === 'Audio' || burnt(index) || burnt(left));
                    if ((answer?.then || comes) && !await answered(player, playing, answer)) return false;
                    if (out && !knows) {
                        if (waiting.has(type) || held() >= 0) return false; // a newer choice, here or on another device
                        await playbackManager[name](index, player);
                    }
                    return true;
                } catch (error) {
                    console.error('PlayerMedia: track selection failed:', error);
                    if (out && !knows) owed = {playing, index};
                    if (player._currentPlayOptions !== playing || waiting.has(type)) return false; // another stream or choice by now
                    // A transcode has only the tracks it was made with: they play on.
                    if (transcode) api.player.showMessage?.(`没有换成这条${type === 'Audio' ? '音轨' : '字幕'}，请稍后再试`, 4000);
                    else player[name](index);
                    return false;
                }
            };
            this.selectTrack = window.tigerestSelectTrack = (type, index) => {
                const player = playbackManager?._currentPlayer, name = 'set' + type + 'StreamIndex';
                if (typeof player?.[name] !== 'function' || typeof playbackManager[name] !== 'function') return false;
                const item = player._currentPlayOptions?.item?.Id;
                change(type, index, () => takeTrack(type, index, player, item));
                return true;
            };

            // Started from a show, Emby queues the episode that is next to watch
            // and those after it, or that one alone. The episode list then offers
            // the rest of its season as well; choosing one of these starts that
            // episode as Emby's new queue.
            const seasonItemPrefix = 'season-episode:';
            let season = {key: '', episodes: []};
            const queuedEpisodes = (playlist) => {
                if (playlist.length === 1) return playlist[0].Type === 'Episode' && playlist[0].SeriesId ? playlist : [];
                return specials.filledIn(playlist) || [];
            };
            const seasonKey = (episode) => [episode.ServerId, episode.SeriesId, episode.SeasonId || ''].join('/');
            const loadSeason = (playlist, loaded) => {
                const episode = queuedEpisodes(playlist)[0];
                if (!episode || season.key === seasonKey(episode)) return;
                // Begun in the middle of its queue: the earlier episodes are in it.
                const current = playlist.find(item => item.PlaylistItemId === playbackManager.getCurrentPlaylistItemId());
                if (current?.Type === 'Episode' && current !== episode) return;
                const apiClient = connectionManager?.getApiClient?.(episode);
                if (!apiClient) return;
                const key = seasonKey(episode);
                const query = {UserId: apiClient.getCurrentUserId(), IsMissing: false, IsVirtualUnaired: false};
                if (episode.SeasonId) query.SeasonId = episode.SeasonId;
                season = {key, episodes: []};
                Promise.resolve().then(() => apiClient.getEpisodes(episode.SeriesId, query)).then(result => {
                    if (season.key !== key) return;
                    season.episodes = sortSpecials((result?.Items || []).filter(entry => entry?.Id && entry.LocationType !== 'Virtual'), entry => entry.ParentIndexNumber === 0)
                        .map(({Id, Name, IndexNumber, ParentIndexNumber}) => ({Id, Name, IndexNumber, ParentIndexNumber}));
                    loaded();
                }).catch(error => {
                    console.error('PlayerMedia: season episode list failed:', error);
                });
            };
            // Emby's queue with what it lacks of the season around it, or null
            // while the queue itself is the list.
            const seasonEntries = (playlist) => {
                const episodes = queuedEpisodes(playlist), first = episodes[0];
                if (!first || season.key !== seasonKey(first)) return null;
                const at = season.episodes.findIndex(entry => entry.Id === first.Id);
                if (at < 0) return null;
                const queued = new Set(episodes.map(item => item.Id));
                const missing = (entries) => entries.filter(entry => !queued.has(entry.Id))
                    .map(entry => Object.assign({}, entry, {PlaylistItemId: seasonItemPrefix + entry.Id}));
                const before = missing(season.episodes.slice(0, at));
                const after = episodes.length === 1 ? missing(season.episodes.slice(at + 1)) : [];
                return playlist.length > 1 && !before.length && !after.length ? null : [...before, ...playlist, ...after];
            };
            const currentPosition = (entries) => entries.findIndex(entry => entry.PlaylistItemId === playbackManager.getCurrentPlaylistItemId());

            const selectPlaylistItem = (id) => {
                const player = playbackManager._currentPlayer;
                const playlist = playbackManager._playQueueManager?.getPlaylist() || [];
                if (!player || typeof id !== 'string') return;
                const at = playlist.findIndex(item => item.PlaylistItemId === id);
                if (at >= 0) {
                    // Only on its way to the next or previous one does Jellyfin keep the sound track and the subtitles.
                    const by = at - playlist.findIndex(item => item.PlaylistItemId === playbackManager.getCurrentPlaylistItemId());
                    const step = playbackManager.getRepeatMode?.(player) === 'RepeatOne' ? '' : {1: 'nextTrack', '-1': 'previousTrack'}[by];
                    Promise.resolve().then(() => step && playbackManager[step] ? playbackManager[step](player) : playbackManager.setCurrentPlaylistItem(id, player)).catch(error => {
                        console.error('PlayerMedia: episode selection failed:', error);
                    });
                    return;
                }
                const episode = id.startsWith(seasonItemPrefix) ? seasonEntries(playlist)?.find(entry => entry.PlaylistItemId === id) : null;
                if (!episode) return;
                Promise.resolve().then(() => playbackManager.play({ids: [episode.Id], serverId: playlist[0].ServerId, fullscreen: true})).catch(error => {
                    console.error('PlayerMedia: episode selection failed:', error);
                });
            };
            // Previous / next move through the offered season as well. Within its
            // own queue Emby moves by itself.
            const stepSeason = (delta) => {
                const entries = seasonEntries(playbackManager._playQueueManager?.getPlaylist() || []);
                const at = entries ? currentPosition(entries) : -1, target = at < 0 ? null : entries[at + delta];
                if (!target?.PlaylistItemId.startsWith(seasonItemPrefix)) return false;
                selectPlaylistItem(target.PlaylistItemId);
                return true;
            };
            if ((api.system.isAndroid || api.system.isIPad) && api.input.playlistItemRequested) {
                api.input.playlistItemRequested.connect(selectPlaylistItem);
            }

            api.input.hostInput.connect((actions) => {
                if (window.TigerestStart?.takesInput()) return;
                // The usage tour takes remote and gamepad keys while it is open.
                if (window.TigerestTour?.active) actions = actions.filter(action => !window.TigerestTour.hostAction(action));
                // A native page takes these itself (NativePages::hostActions).
                if (window.TigerestNativePages?.active?.()) actions = actions.filter(action => !['left', 'right', 'up', 'down', 'enter', 'back', 'home', 'search'].includes(action));
                actions.forEach(action => {
                    if (typeof action === 'string' && action.startsWith('playlist-item:')) {
                        selectPlaylistItem(action.slice('playlist-item:'.length));
                    } else if ((action === 'next' || action === 'previous') && stepSeason(action === 'next' ? 1 : -1)) {
                        // Moved within the offered season.
                    } else if (action === 'shuffle') {
                        playbackManager.setQueueShuffleMode('Shuffle');
                    } else if (action === 'sorted') {
                        playbackManager.setQueueShuffleMode('Sorted');
                    } else if (action === 'previous') {
                        const currentPlayer = playbackManager._currentPlayer;
                        if (currentPlayer && playbackManager.isPlayingAudio(currentPlayer)) {
                            const currentTime = playbackManager.currentTime(currentPlayer);
                            const currentIndex = playbackManager.getCurrentPlaylistIndex(currentPlayer);

                            if (currentTime >= 5 * 1000 || currentIndex <= 0) {
                                playbackManager.seekPercent(0, currentPlayer);
                            } else {
                                playbackManager.previousTrack(currentPlayer);
                            }
                        } else if (currentPlayer) {
                            playbackManager.previousTrack(currentPlayer);
                        }
                    } else {
                        if (remap.hasOwnProperty(action)) {
                            action = remap[action];
                        }
                        inputManager.handleCommand(action, {});
                    }
                });
            });

            let lastQueueSnapshot = '';
            const updateQueueState = function(force = false) {
                try {
                    if (!api || !api.player) {
                        return;
                    }

                    specials.check(updateQueueState);
                    const rawPlaylist = playbackManager._playQueueManager?.getPlaylist();
                    const playlist = Array.isArray(rawPlaylist) ? rawPlaylist : [];
                    loadSeason(playlist, updateQueueState);
                    const offered = seasonEntries(playlist);

                    if (typeof api.player.setWebPlaylist === 'function') {
                        // Emby owns the streams and queue order. Native controls need
                        // only identity and labels, not full media/source metadata.
                        const items = (offered || playlist).map(({PlaylistItemId, Id, Name, IndexNumber, ParentIndexNumber}) =>
                            ({PlaylistItemId, Id, Name, IndexNumber, ParentIndexNumber}));
                        const currentId = playbackManager.getCurrentPlaylistItemId() || '';
                        const snapshot = JSON.stringify([items, currentId]);
                        if (force === true || snapshot !== lastQueueSnapshot) {
                            lastQueueSnapshot = snapshot;
                            api.player.setWebPlaylist(items, currentId);
                        }
                        details.update(api.player, items, currentId, playlist, force);
                    }

                    const currentIndex = playbackManager._playQueueManager?.getCurrentPlaylistIndex();
                    if (currentIndex === undefined || currentIndex === null || currentIndex < 0) {
                        api.player.notifyQueueChange(false, false);
                        return;
                    }

                    if (offered) {
                        const position = currentPosition(offered);
                        api.player.notifyQueueChange(position < offered.length - 1, position > 0);
                        return;
                    }

                    const canNext = currentIndex < playlist.length - 1;

                    const state = playbackManager.getPlayerState();
                    const isMusic = state?.NowPlayingItem?.MediaType === 'Audio';
                    const canPrevious = isMusic ? true : currentIndex > 0;

                    api.player.notifyQueueChange(canNext, canPrevious);
                } catch (e) {
                    console.error('PlayerMedia: Error in updateQueueState:', e);
                }
            };

            let globalListenersAttached = false;
            let lastReportedPosition = 0;

            if (!globalListenersAttached) {
                let lastFullscreenState = window.jmpInfo.settings.main.fullscreen;
                window.jmpInfo.settingsUpdate.push(function(section) {
                    if (section === 'main') {
                        const currentFullscreenState = window.jmpInfo.settings.main.fullscreen;
                        if (currentFullscreenState !== lastFullscreenState) {
                            lastFullscreenState = currentFullscreenState;
                            const currentPlayer = playbackManager._currentPlayer;
                            if (currentPlayer) {
                                window.Events.trigger(currentPlayer, 'fullscreenchange');
                            }
                        }
                    }
                });

                if (window.api && window.api.player) {
                    window.api.player.playbackRateChanged.connect(function(rate) {
                        const currentPlayer = playbackManager._currentPlayer;

                        if (currentPlayer && currentPlayer._playRate !== undefined) {
                            // A room moves the speed a little to close a gap: that is not the viewer's, and not for the next film.
                            currentPlayer._playRate = window.TigerestWatch?.ownRate?.(rate) ? 1 : rate;
                        }

                        if (window.Events && currentPlayer) {
                            window.Events.trigger(currentPlayer, 'ratechange');
                        }
                    });
                } else {
                    console.log('SystemMedia: Cannot attach playbackRateChanged listener - api:', !!window.api, 'player:', !!window.api?.player);
                }

                if (window.api && window.api.input) {
                    window.api.input.volumeChanged.connect(function(volume) {
                        const currentPlayer = playbackManager._currentPlayer;
                        if (currentPlayer && typeof currentPlayer.setVolume === 'function') {
                            currentPlayer.setVolume(volume);
                        }
                    });

                    window.api.input.rateChanged.connect(function(rate) {
                        const currentPlayer = playbackManager._currentPlayer;
                        if (currentPlayer && typeof currentPlayer.setPlaybackRate === 'function') {
                            currentPlayer.setPlaybackRate(rate);
                        }
                    });

                    // WORKAROUND: MPRIS spec has no "Buffering" playback state
                    // During seek buffering, we set Rate to 0.0 to stop MPRIS clients from
                    // auto-incrementing position. Once buffering completes, we restore Rate to 1.0.

                    window.api.input.positionSeek.connect(function(positionMs) {
                        const currentPlayer = playbackManager._currentPlayer;
                        if (currentPlayer) {
                            const duration = playbackManager.duration();
                            if (duration) {
                                const percent = (positionMs * 10000) / duration * 100;
                                playbackManager.seekPercent(percent, currentPlayer);
                            }
                        }

                        api.player.notifyPosition(Math.floor(positionMs));
                        lastReportedPosition = positionMs;

                        api.player.notifyRateChange(0.0);
                    });
                }

                window.Events.on(playbackManager, 'playlistitemremove', updateQueueState);
                window.Events.on(playbackManager, 'playlistitemadd', updateQueueState);
                window.Events.on(playbackManager, 'playlistitemchange', updateQueueState);

                window.Events.on(playbackManager, 'playbackstop', (e, playbackStopInfo) => {
                    updateQueueState();

                    const isNavigating = !!(playbackStopInfo && playbackStopInfo.nextMediaType);
                    this.qualityOver?.(isNavigating);
                    api.player.notifyPlaybackStop(isNavigating);
                });

                globalListenersAttached = true;
            }

            window.Events.on(playbackManager, 'playbackstart', (e, player) => {
                if (!player) return;
                this.qualityNext?.();
                // The native playing signal can precede Emby's playbackstart.
                // Publish here as well, after Emby has established queue identity.
                updateQueueState(true);

                const state = playbackManager.getPlayerState();
                if (state && state.NowPlayingItem) {
                    api.player.notifyMetadata(state.NowPlayingItem);

                    const initialPos = playbackManager.currentTime();
                    if (initialPos !== undefined && initialPos !== null) {
                        api.player.notifyPosition(Math.floor(initialPos));
                        lastReportedPosition = initialPos;
                    }

                    if (player && typeof player.getVolume === 'function') {
                        const volume = player.getVolume();
                        api.player.notifyVolumeChange(volume / 100.0);
                    }
                }

                let lastDuration = 0;
                const checkDuration = function() {
                    updateQueueState();
                    const duration = playbackManager.duration();
                    if (duration && duration !== lastDuration) {
                        lastDuration = duration;
                        const durationMs = Math.floor(duration / 10000);
                        api.player.notifyDurationChange(durationMs);
                    }
                };
                if (this.durationCheckInterval) clearInterval(this.durationCheckInterval);
                checkDuration();
                this.durationCheckInterval = setInterval(checkDuration, 1000);

                if (player !== this.attachedPlayer) {
                    if (this.attachedPlayer) {
                        window.Events.off(this.attachedPlayer, 'shufflequeuemodechange');
                        window.Events.off(this.attachedPlayer, 'repeatmodechange');
                        window.Events.off(this.attachedPlayer, 'playing');
                        window.Events.off(this.attachedPlayer, 'pause');
                        window.Events.off(this.attachedPlayer, 'playbackstop');
                        window.Events.off(this.attachedPlayer, 'volumechange');
                        window.Events.off(this.attachedPlayer, 'ratechange');
                        window.Events.off(this.attachedPlayer, 'timeupdate');
                    }

                    this.attachedPlayer = player;

                    window.Events.on(player, 'shufflequeuemodechange', () => {
                    const mode = playbackManager.getQueueShuffleMode();
                    const enabled = (mode === 'Shuffle');
                    api.player.notifyShuffleChange(enabled);
                });

                window.Events.on(player, 'repeatmodechange', () => {
                    const mode = playbackManager.getRepeatMode();
                    api.player.notifyRepeatChange(mode);
                });

                window.Events.on(player, 'playing', () => {
                    api.player.notifyPlaybackState('Playing');

                    updateQueueState(true);

                    api.player.notifyRateChange(1.0);

                    if (this.durationCheckInterval) {
                        clearInterval(this.durationCheckInterval);
                    }
                    checkDuration();
                    this.durationCheckInterval = setInterval(checkDuration, 1000);

                    const initialPos = playbackManager.currentTime();
                    if (initialPos !== undefined && initialPos !== null) {
                        api.player.notifyPosition(Math.floor(initialPos));
                    }

                    if (this.positionUpdateInterval) {
                        clearInterval(this.positionUpdateInterval);
                    }
                    this.positionUpdateInterval = setInterval(() => {
                        const positionMs = playbackManager.currentTime();
                        if (positionMs !== undefined && positionMs !== null) {
                            const positionDiff = Math.abs(positionMs - lastReportedPosition);
                            if (lastReportedPosition > 0 && positionDiff > 2000) {
                                api.player.notifyRateChange(0.0);
                                api.player.notifySeek(Math.floor(positionMs));
                            } else {
                                api.player.notifyPosition(Math.floor(positionMs));
                            }
                            lastReportedPosition = positionMs;
                        }
                    }, 500);
                });

                window.Events.on(player, 'pause', () => {
                    api.player.notifyPlaybackState('Paused');
                    api.player.notifyRateChange(0.0);

                    if (this.durationCheckInterval) {
                        clearInterval(this.durationCheckInterval);
                        this.durationCheckInterval = null;
                    }

                    const currentPos = playbackManager.currentTime();
                    if (currentPos !== undefined && currentPos !== null) {
                        lastReportedPosition = currentPos;
                    }
                });

                window.Events.on(player, 'playbackstop', () => {
                    if (this.durationCheckInterval) {
                        clearInterval(this.durationCheckInterval);
                        this.durationCheckInterval = null;
                    }

                    if (this.positionUpdateInterval) {
                        clearInterval(this.positionUpdateInterval);
                        this.positionUpdateInterval = null;
                    }

                    lastDuration = 0;
                    lastReportedPosition = 0;
                });

                    window.Events.on(player, 'volumechange', () => {
                        if (player && typeof player.getVolume === 'function') {
                            const volume = player.getVolume();
                            api.player.notifyVolumeChange(volume / 100.0);
                        }
                    });

                    window.Events.on(player, 'ratechange', () => {
                        if (player && typeof player.getPlaybackRate === 'function') {
                            const rate = player.getPlaybackRate();
                            api.player.notifyRateChange(rate);
                        }
                    });

                    window.Events.on(player, 'timeupdate', () => {
                        const positionMs = playbackManager.currentTime();
                        if (positionMs !== undefined && positionMs !== null) {
                            const positionDiff = Math.abs(positionMs - lastReportedPosition);
                            if (lastReportedPosition > 0 && positionDiff > 2000) {
                                // Player-initiated seek - set rate to 0 during buffering
                                api.player.notifyRateChange(0.0);
                                api.player.notifySeek(Math.floor(positionMs));
                            } else if (positionDiff > 100) {
                                api.player.notifyPosition(Math.floor(positionMs));
                            }
                            lastReportedPosition = positionMs;
                        }
                    });
                }
            });

            api.system.hello("jmpInputPlugin");
        })();
    }

    destroy() {
        this.specials.destroy();
        if (this.streamingBitrateSignal && this.onStreamingBitrateRequested) {
            this.streamingBitrateSignal.disconnect(this.onStreamingBitrateRequested);
            this.streamingBitrateSignal = null;
            this.onStreamingBitrateRequested = null;
        }
        if (this.selectTrack && window.tigerestSelectTrack === this.selectTrack) delete window.tigerestSelectTrack;
        this.selectTrack = null;

        if (this.durationCheckInterval) {
            clearInterval(this.durationCheckInterval);
            this.durationCheckInterval = null;
        }

        if (this.positionUpdateInterval) {
            clearInterval(this.positionUpdateInterval);
            this.positionUpdateInterval = null;
        }

        if (this.attachedPlayer) {
            window.Events.off(this.attachedPlayer, 'shufflequeuemodechange');
            window.Events.off(this.attachedPlayer, 'repeatmodechange');
            window.Events.off(this.attachedPlayer, 'playing');
            window.Events.off(this.attachedPlayer, 'pause');
            window.Events.off(this.attachedPlayer, 'playbackstop');
            window.Events.off(this.attachedPlayer, 'volumechange');
            window.Events.off(this.attachedPlayer, 'timeupdate');
            this.attachedPlayer = null;
        }

        if (window.playbackManager) {
            window.Events.off(window.playbackManager, 'playlistitemremove');
            window.Events.off(window.playbackManager, 'playlistitemadd');
            window.Events.off(window.playbackManager, 'playlistitemchange');
            window.Events.off(window.playbackManager, 'playbackstop');
        }

        console.log('SystemMedia: inputPlugin destroyed and cleaned up');
    }
}

inputPlugin.QueueDetails = QueueDetails;
window._inputPlugin = inputPlugin;
})();

// Written by tests/fixtures/native-pages/work/make.cjs; what it may return is said there.
var answer = (function logic(SAMPLE) {
    var sections = {}, open = null, seasons = null, next = null, episodes = null;
    function merge(data) { return Object.assign.apply(Object, [{}].concat(Array.prototype.slice.call(arguments))); }
    function news(data) { return {topic: 'work.change', data: merge({view: SAMPLE.view, id: SAMPLE.id, reason: 'data'}, data)}; }
    function set(keys, more) { open = merge(open, keys); return news(merge({set: keys}, more)); }
    SAMPLE.start.forEach(function (one) {
        var data = one.data;
        if (one.topic === 'work.open') open = data;
        else if (one.topic === 'work.seasons') seasons = data;
        else if (one.topic === 'work.next') next = data;
        else if (one.topic === 'work.episodes') episodes = data;
        else if (one.topic === 'work.section') sections[data.section] = data;
        else if (one.topic === 'work.change') {
            open = merge(open, data.set);
            if (data.rows) episodes = merge(episodes, {rows: episodes.rows.map(function (row) { return data.rows.filter(function (one) { return one.id === row.id; })[0] || row; })});
        }
    });
    function laid(data, reason) {
        var turned = data.order !== episodes.order;
        return merge(data, {reason: reason, order: episodes.order, layout: episodes.layout, rows: turned ? data.rows.slice().reverse() : data.rows});
    }
    // The rows with one of them watched, or not, by hand.
    function mark(played) {
        return function (row) { return merge(row, played ? {kind: 'seen', state: '已看完', seen: true, hidden: false} : {kind: 'new', state: '未观看', seen: false}, {detail: '', position: '', percent: 0}); };
    }
    function counted(rows) { var seen = rows.filter(function (row) { return row.seen; }).length; return {seen: seen, total: rows.length, text: seen + ' / ' + rows.length + ' 集已看'}; }
    function buttons(id, change) { return open.buttons.map(function (one) { return one.id === id ? merge(one, change) : one; }); }
    return function (method, args) {
        args = args || {};
        if (method.indexOf('work.') === 0 && args.view && args.view !== SAMPLE.view) return {error: {code: 'gone', message: 'gone'}};
        if (method === 'work.get') return {view: SAMPLE.view, id: SAMPLE.id, messages: [['work.open', open], ['work.seasons', seasons], ['work.next', next], ['work.episodes', episodes]].concat(Object.keys(sections).map(function (name) { return ['work.section', sections[name]]; }))
            .filter(function (one) { return one[1]; }).map(function (one) { return {topic: one[0], data: one[1]}; })};
        if (method === 'work.season') {
            var season = args.season || (seasons && seasons.selected), rows = SAMPLE.seasons[season];
            if (!rows) return {error: {code: 'failed', message: 'failed'}};
            var reading = {topic: 'work.seasons', data: merge(seasons, {loading: season})};
            seasons = merge(seasons, {selected: season, loading: ''});
            episodes = laid(rows, 'season');
            return {season: season, messages: [reading, {topic: 'work.seasons', data: seasons, after: 260, key: 'seasons'}, {topic: 'work.episodes', data: episodes, after: 260, key: 'episodes'}]};
        }
        if (method === 'work.order' || method === 'work.layout') {
            if (!episodes) return {error: {code: 'invalid', message: 'no episodes'}};
            var turned = method === 'work.order' && args.order !== episodes.order;
            episodes = merge(episodes, method === 'work.order' ? {order: args.order} : {layout: args.layout}, {reason: 'order', rows: turned ? episodes.rows.slice().reverse() : episodes.rows});
            return {order: episodes.order, layout: episodes.layout, messages: [{topic: 'work.episodes', data: episodes}]};
        }
        if (method === 'work.load') {
            var section = SAMPLE.sections[args.section];
            if (!section) return {error: {code: 'invalid', message: 'no such section'}};
            sections[args.section] = section;
            return merge(section, {messages: [{topic: 'work.section', data: merge(section, {state: 'loading', rows: []})}, {topic: 'work.section', data: section, after: 200, key: args.section}]});
        }
        if (method === 'work.track') {
            var tracks = args.kind === 'version' ? SAMPLE.versions[args.value] : open.tracks && merge(open.tracks, {fields: open.tracks.fields.map(function (field) {
                if (field.kind !== args.kind) return field;
                return merge(field, {value: args.value, text: SAMPLE.short[args.kind + ' ' + args.value] || field.options.filter(function (one) { return one.value === args.value; })[0].text});
            })});
            return tracks ? {tracks: tracks, messages: [set({tracks: tracks}, {reason: 'track'})]} : {error: {code: 'invalid', message: 'no such track'}};
        }
        if (method === 'setFavorite') return {itemId: args.id, favorite: args.favorite, messages: args.id !== SAMPLE.id ? [] : [set({favorite: args.favorite,
            buttons: buttons('favorite', {on: args.favorite, tip: args.favorite ? '取消收藏' : '收藏', command: args.favorite ? 'unfavorite' : 'favorite', call: ['setFavorite', {id: args.id, favorite: !args.favorite}]})})]};
        if (method === 'setPlayed') {
            var own = args.id === SAMPLE.id, whole = own && (open.type === 'Series' || open.type === 'Season'), changed = [];
            if (episodes) {
                episodes = merge(episodes, {rows: episodes.rows.map(function (row) { if ((!whole && row.id !== args.id) || !row.play) return row; var now = mark(args.played)(row); changed.push(now); return now; })});
                episodes.count = counted(episodes.rows);
            }
            var data = {reason: args.played ? 'watched' : 'data', rows: changed};
            if (episodes) data.count = episodes.count;
            return {itemId: args.id, played: args.played, messages: [own ? set({played: args.played, buttons: buttons('played', {on: args.played, text: args.played ? '已看' : '未看', tip: args.played ? '标记为未看' : '标记为已看',
                command: args.played ? 'markunplayed' : 'markplayed', call: ['setPlayed', {id: args.id, played: !args.played}]})}, data) : news(data)]};
        }
        if (method === 'menu') return {item: null, commands: [['playfrombeginning', '从头播放'], ['shuffle', '随机播放'], [open.favorite ? 'unfavorite' : 'favorite', open.favorite ? '取消收藏' : '收藏'], [open.played ? 'markunplayed' : 'markplayed', open.played ? '标记为未看' : '标记为已看', true], ['addtoplaylist', '添加到播放列表'], ['addtocollection', '添加到合集', true],
            ['edit', '编辑元数据'], ['editimages', '编辑图像'], ['refresh', '刷新元数据']].map(function (one) { return {id: one[0], name: one[1], icon: '', divider: !!one[2]}; })};
        if (method === 'menuRun') return {command: args.command, updated: false};
        if (method === 'work.play' || method === 'play' || method === 'trailer') return {accepted: true};
        if (method === 'open') return {seq: 2, moved: true};
        if (method === 'back') return {handled: true};
        if (method === 'ui') return {opened: true};
        if (method === 'download') return {queued: true};
        if (method === 'work.split') return {done: true};
        return {error: {code: 'unavailable', message: 'no method ' + method}};
    };
})({"view":2,"id":"show","start":[{"topic":"view","data":{"seq":3,"name":"item","phase":"before","path":"/item?id=show","params":{"id":"show"},"isBack":false,"isRestored":false,"viewId":2,"itemId":"show","itemType":"Series","from":null}},{"topic":"work.open","data":{"view":2,"id":"show","type":"Series","stage":"known","seriesId":"show","favorite":true,"played":false,"back":{"text":"首页","call":["back",{}]},"title":"远山来信","original":"遠い山からの手紙","concealed":false,"pictures":{"hero":"sample:backdrop/show","focus":[0.5,0.42],"still":false,"ground":"sample:backdrop/show","poster":"sample:poster/%E8%BF%9C%E5%B1%B1%E6%9D%A5%E4%BF%A1","logo":"","logoFor":""},"facts":[{"kind":"rating","text":"8.1","note":"Bangumi","tip":"Bangumi 排名 #88 · 2210 人评分","star":true},{"kind":"year","text":"2023 – 2024"},{"kind":"seasons","text":"2 季"},{"kind":"genres","text":"奇幻·冒险","parts":[{"text":"奇幻","call":["open",{"to":"genre","id":"g1","name":"奇幻"}]},{"text":"冒险","call":["open",{"to":"genre","id":"g2","name":"冒险"}]}]},{"kind":"studio","text":"北窗动画","call":["open",{"to":"studio","id":"s1","name":"北窗动画"}]},{"kind":"official","text":"TV-14","box":true}],"tagline":"","overview":"勇者的故事结束以后，魔法使带着新收的徒弟再次上路。\n她们沿着旧日的足迹往北走，去找一个能和故人说话的地方。","directors":[{"text":"周野","call":["open",{"to":"person","id":"person-3","name":"周野"}]}],"main":{"act":"play","text":"播放","chip":"","tip":"播放","percent":0,"left":"","enabled":true,"pending":true,"call":["work.play",{"view":2,"what":"main"}]},"buttons":[{"id":"restart","text":"从头播放","tip":"从第一集开始播放","place":"menu","call":["work.play",{"view":2,"what":"restart"}],"command":"playfrombeginning"},{"id":"watch","text":"一起看","tip":"一起看","place":"row","call":["ui",{"open":"watchItem","id":"show"}]},{"id":"favorite","text":"收藏","tip":"取消收藏","place":"row","call":["setFavorite",{"id":"show","favorite":false}],"on":true,"command":"unfavorite"},{"id":"played","text":"未看","tip":"标记为已看","place":"row","call":["setPlayed",{"id":"show","played":true}],"on":false,"command":"markplayed"},{"id":"more","text":"更多","tip":"更多","place":"row","call":["menu",{"id":"show","context":"detail"}]}],"tracks":null,"tabs":[{"id":"episodes","text":"剧集","count":"","sections":["upcoming"],"empty":"暂无可显示的剧集"},{"id":"comments","text":"评论","count":"","sections":[],"empty":"暂无可用的评论区","call":["ui",{"open":"comments","id":"show"}]},{"id":"cast","text":"演职人员","count":"","sections":["people"],"empty":"暂无演职人员信息"},{"id":"facts","text":"作品资料","count":"","sections":["info"],"empty":"暂无作品资料"},{"id":"related","text":"相关推荐","count":"","sections":["similar","lists"],"empty":"暂无相关推荐"}]}}],"seasons":{},"sections":{},"versions":{},"short":{}});

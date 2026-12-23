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
})({"view":2,"id":"bare","start":[{"topic":"view","data":{"seq":3,"name":"item","phase":"before","path":"/item?id=bare","params":{"id":"bare"},"isBack":false,"isRestored":false,"viewId":2,"itemId":"bare","itemType":"Series","from":null}},{"topic":"work.open","data":{"view":2,"id":"bare","type":"Series","stage":"known","seriesId":"bare","favorite":false,"played":false,"back":{"text":"首页","call":["back",{}]},"title":"没有资料的旧录像","original":"","concealed":false,"pictures":{"hero":"","focus":[0.5,0.42],"still":false,"ground":"","poster":"","logo":"","logoFor":""},"facts":[{"kind":"seasons","text":"1 季"}],"tagline":"","overview":"","directors":[],"main":{"act":"play","text":"播放","chip":"","tip":"播放","percent":0,"left":"","enabled":true,"pending":true,"call":["work.play",{"view":2,"what":"main"}]},"buttons":[{"id":"restart","text":"从头播放","tip":"从第一集开始播放","place":"menu","call":["work.play",{"view":2,"what":"restart"}],"command":"playfrombeginning"},{"id":"watch","text":"一起看","tip":"一起看","place":"row","call":["ui",{"open":"watchItem","id":"bare"}]},{"id":"favorite","text":"收藏","tip":"收藏","place":"row","call":["setFavorite",{"id":"bare","favorite":true}],"on":false,"command":"favorite"},{"id":"played","text":"未看","tip":"标记为已看","place":"row","call":["setPlayed",{"id":"bare","played":true}],"on":false,"command":"markplayed"},{"id":"more","text":"更多","tip":"更多","place":"row","call":["menu",{"id":"bare","context":"detail"}]}],"tracks":null,"tabs":[{"id":"episodes","text":"剧集","count":"","sections":["upcoming"],"empty":"暂无可显示的剧集"},{"id":"comments","text":"评论","count":"","sections":[],"empty":"暂无可用的评论区","call":["ui",{"open":"comments","id":"bare"}]},{"id":"cast","text":"演职人员","count":"","sections":["people"],"empty":"暂无演职人员信息"},{"id":"facts","text":"作品资料","count":"","sections":["info"],"empty":"暂无作品资料"},{"id":"related","text":"相关推荐","count":"","sections":["similar","lists"],"empty":"暂无相关推荐"}]}},{"topic":"work.seasons","data":{"view":2,"id":"bare","selected":"bare-s1","loading":"bare-s1","seasons":[{"id":"bare-s1","text":"第 1 季","special":false,"seen":false,"unwatched":0}]}},{"topic":"work.next","data":{"view":2,"id":"bare","episode":{"id":"bare-s1-e1","place":"第 1 季 · 第 1 集","title":"","percent":0,"left":"","picture":"","open":["open",{"to":"item","id":"bare-s1-e1"}]}}},{"topic":"work.change","data":{"view":2,"id":"bare","reason":"data","set":{"main":{"act":"play","text":"播放","chip":"第 1 集","tip":"播放第 1 季 · 第 1 集","percent":0,"left":"","enabled":true,"pending":false,"call":["work.play",{"view":2,"what":"main"}]}}}},{"topic":"work.seasons","data":{"view":2,"id":"bare","selected":"bare-s1","loading":"","seasons":[{"id":"bare-s1","text":"第 1 季","special":false,"seen":false,"unwatched":0}]}},{"topic":"work.episodes","data":{"view":2,"id":"bare","season":"bare-s1","state":"ready","reason":"open","order":"asc","layout":"grid","current":"","error":"","empty":"暂无可显示的剧集","count":{"seen":0,"total":5,"text":"0 / 5 集已看"},"rows":[{"id":"bare-s1-e1","number":"","title":"第 01 集","name":"第 01 集","state":"未观看","kind":"new","detail":"","time":"24:00","position":"","percent":0,"picture":"","overview":"","badge":"","current":false,"next":true,"hidden":false,"special":false,"seen":false,"say":"第 01 集，24:00，未观看","open":["open",{"to":"item","id":"bare-s1-e1"}],"play":["work.play",{"view":2,"what":"episode","id":"bare-s1-e1"}]},{"id":"bare-s1-e2","number":"","title":"第 02 集","name":"第 02 集","state":"未观看","kind":"new","detail":"","time":"24:00","position":"","percent":0,"picture":"","overview":"","badge":"","current":false,"next":false,"hidden":false,"special":false,"seen":false,"say":"第 02 集，24:00，未观看","open":["open",{"to":"item","id":"bare-s1-e2"}],"play":["work.play",{"view":2,"what":"episode","id":"bare-s1-e2"}]},{"id":"bare-s1-e3","number":"","title":"第 03 集","name":"第 03 集","state":"未观看","kind":"new","detail":"","time":"24:00","position":"","percent":0,"picture":"","overview":"","badge":"","current":false,"next":false,"hidden":false,"special":false,"seen":false,"say":"第 03 集，24:00，未观看","open":["open",{"to":"item","id":"bare-s1-e3"}],"play":["work.play",{"view":2,"what":"episode","id":"bare-s1-e3"}]},{"id":"bare-s1-e4","number":"","title":"第 04 集","name":"第 04 集","state":"未观看","kind":"new","detail":"","time":"24:00","position":"","percent":0,"picture":"","overview":"","badge":"","current":false,"next":false,"hidden":false,"special":false,"seen":false,"say":"第 04 集，24:00，未观看","open":["open",{"to":"item","id":"bare-s1-e4"}],"play":["work.play",{"view":2,"what":"episode","id":"bare-s1-e4"}]},{"id":"bare-s1-e5","number":"","title":"第 05 集","name":"第 05 集","state":"未观看","kind":"new","detail":"","time":"24:00","position":"","percent":0,"picture":"","overview":"","badge":"","current":false,"next":false,"hidden":false,"special":false,"seen":false,"say":"第 05 集，24:00，未观看","open":["open",{"to":"item","id":"bare-s1-e5"}],"play":["work.play",{"view":2,"what":"episode","id":"bare-s1-e5"}]}]}},{"topic":"work.change","data":{"view":2,"id":"bare","reason":"data","set":{"stage":"full","buttons":[{"id":"restart","text":"从头播放","tip":"从第一集开始播放","place":"menu","call":["work.play",{"view":2,"what":"restart"}],"command":"playfrombeginning"},{"id":"watch","text":"一起看","tip":"一起看","place":"row","call":["ui",{"open":"watchItem","id":"bare"}]},{"id":"favorite","text":"收藏","tip":"收藏","place":"row","call":["setFavorite",{"id":"bare","favorite":true}],"on":false,"command":"favorite"},{"id":"played","text":"未看","tip":"标记为已看","place":"row","call":["setPlayed",{"id":"bare","played":true}],"on":false,"command":"markplayed"},{"id":"shuffle","text":"随机播放","tip":"随机播放","place":"menu","call":["work.play",{"view":2,"what":"shuffle"}],"command":"shuffle"},{"id":"more","text":"更多","tip":"更多","place":"row","call":["menu",{"id":"bare","context":"detail"}]}]}}},{"topic":"view","data":{"seq":3,"name":"item","phase":"shown","path":"/item?id=bare","params":{"id":"bare"},"isBack":false,"isRestored":false,"viewId":2,"itemId":"bare","itemType":"Series","from":null}}],"seasons":{},"sections":{"people":{"view":2,"id":"bare","section":"people","title":"演职人员","state":"empty","rows":[]},"info":{"view":2,"id":"bare","section":"info","title":"作品资料","state":"empty","rows":[],"media":[],"split":null},"similar":{"view":2,"id":"bare","section":"similar","title":"其它类似","state":"empty","rows":[]},"lists":{"view":2,"id":"bare","section":"lists","title":"所属合集","state":"empty","rows":[]},"upcoming":{"view":2,"id":"bare","section":"upcoming","title":"电视直播预告","state":"empty","rows":[]}},"versions":{},"short":{}});

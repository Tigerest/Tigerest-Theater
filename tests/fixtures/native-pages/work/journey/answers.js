// A walk through several works in one window: the samples beside this folder, each with a view of its own as the
// web page would give it. `open` leads to a work (an episode of the show, the film; anything else is the show),
// `back` to where one came from. A view is told `late` ms after the call, what is known of the work with it.
// On the way back only its opening and what is new: the rest was told before (work.get tells it again), unless
// the work or another episode of its show was also seen in another view (shares() in native/workModel.js).
var worlds = {}, late = 140, all = [];
["series", "episode", "movie"].forEach(function (name) { load("../" + name + "/answers.js"); worlds[name] = {answer: answer, start: readJson("../" + name + "/start.json")}; });
var seq = 1, views = 10, stack = [];
function copy(data) { return JSON.parse(JSON.stringify(data)); }
function typeOf(id) { return /-e\d+$/.test(id) ? "Episode" : id === "film" ? "Movie" : "Series"; }

// What the sample says, said of this page.
function told(page, topic, data) {
    data = JSON.parse(JSON.stringify(data).replace(/"view":2\b/g, '"view":' + page.view)); data.view = page.view; data.id = page.id;
    if (page.type !== "Episode") return data;
    if (topic === "work.episodes") data.rows.forEach(function (row) { row.current = row.id === page.id; row.badge = row.current ? "当前集" : ""; if (row.current) page.row = row; });
    if (topic === "work.open" && page.row) {
        var row = page.row;
        data.title = row.title; data.overview = row.overview; data.pictures.hero = data.pictures.ground = row.picture;
        data.facts[1].text = "第 " + Number(row.number) + " 集"; data.played = row.seen;
        if (page.id !== "show-s1-e4") { data.main.act = row.seen ? "replay" : "play"; data.main.text = row.seen ? "重新播放" : "播放"; data.main.chip = ""; data.main.percent = 0; data.main.left = ""; data.buttons = data.buttons.filter(function (one) { return one.id !== "restart"; }); }
        data.buttons.forEach(function (one) { if (one.id === "played") one.on = row.seen; });
    }
    if (topic === "work.change" && data.set && page.id !== "show-s1-e4") delete data.set.main;
    return data;
}
function show(page, back, delay) {
    send("view", {seq: ++seq, name: "item", phase: "before", isBack: back, isRestored: false, viewId: page.view, itemId: page.id, itemType: page.type, params: {id: page.id}}, delay);
    var world = worlds[page.world], at = delay;
    world.start.forEach(function (one) {
        if (one.topic === "work.episodes" && page.type === "Episode") told(page, one.topic, one.data);
    });
    var brief = back && !all.some(function (other) { return other !== page && (other.id === page.id || other.type === "Episode" && page.type === "Episode"); });
    world.start.forEach(function (one) {
        at += one.delay || 0;
        if (brief && one.topic !== "work.open" && one.topic !== "work.change") return;
        if (one.topic.indexOf("work.") === 0) send(one.topic, told(page, one.topic, one.data), at);
    });
    send("view", {seq: ++seq, name: "item", phase: "shown", isBack: back, isRestored: false, viewId: page.view, itemId: page.id, itemType: page.type, params: {id: page.id}}, at + 40);
}
function go(id, delay) {
    var type = typeOf(id), page = {view: ++views, id: id, type: type, world: type === "Episode" ? "episode" : type === "Movie" ? "movie" : "series"};
    stack.push(page); all.push(page);
    show(page, false, delay);
}
function start() { go("show", 0); }
// What was asked last comes back as the topic "asked" (sections that are loaded: "loaded"), for steps to check.
answer = function (method, args) {                        // the samples have put theirs in its place
    if (method !== "anchors") send(method === "work.load" ? "loaded" : "asked", method + " " + JSON.stringify(args || {}));
    var page = stack[stack.length - 1];
    if (method === "open" && args.to === "item") { go(args.id, late); return {moved: true}; }
    if (method === "back") {
        if (stack.length < 2) return {handled: false};
        stack.pop();
        show(stack[stack.length - 1], true, late);
        return {handled: true};
    }
    args = copy(args || {});
    if (args.view !== undefined) { if (args.view !== page.view) return {error: {code: "gone", message: "gone"}}; args.view = 2; }
    if (args.id === page.id && page.type === "Series") args.id = "show";
    var result = worlds[page.world].answer(method, args);
    if (result && result.messages) result.messages = result.messages.map(function (one) { one = copy(one); one.data = told(page, one.topic, one.data); return one; });
    return result;
};

// A web page with a history of its own, and libraries that are looked into without it (home.browse, wall.browse).
var seq = 1, trail = [{name: "home"}], loved = ["s1", "s2", "book"];
var types = {s1: "Series", s2: "Series", far: "Series", person: "Person"};
function say(back, delay) {
  var view = {seq: ++seq, phase: "shown", isBack: back === true};
  for (var key in trail[trail.length - 1]) view[key] = trail[trail.length - 1][key];
  send("view", view, delay || 60);
  return {};
}
function go(place, delay) {
  var now = trail[trail.length - 1];
  if (now.name === place.name && now.itemId === place.itemId) return {moved: false};      // it is there already, and says nothing
  trail.push(place);
  return say(false, delay);
}
function song(n) { return {id: "t" + n, title: "第 " + n + " 首", type: "Audio", kind: "audio", seconds: 200, percent: 0}; }
function photo(n) { return {id: "f" + n, title: "第 " + n + " 张", type: "Photo", kind: "photo", picture: "sample:still/f" + n + "/x", full: "sample:still/f" + n + "/x"}; }
var torn = 3;                          // so often the second part of this album cannot be read
function rowsOf(id) {
  if (id === "photos") { var album = [photo(1), photo(2), {id: "v1", title: "一段视频", type: "Video", kind: "video", seconds: 60, percent: 0}]; for (var at = 3; at <= 70; ++at) album.push(photo(at)); return album; }
  if (id === "torn") return rowsOf("a1");
  if (id === "shelves" || id === "deep") { var boxes = []; for (var box = 1; box <= 60; ++box) boxes.push({id: (id === "deep" ? "in" : "box") + box, title: "第 " + box + " 盒", type: "Folder", kind: "folder"}); return boxes; }
  if (id.indexOf("box") === 0) return [{id: "deep", title: "里面还有", type: "Folder", kind: "folder"}];
  if (id === "music") return [{id: "a1", title: "专辑", type: "MusicAlbum", kind: "folder"}, {id: "p1", title: "歌单", type: "Playlist", kind: "folder"}];
  if (id === "a1") { var all = []; for (var n = 1; n <= 70; ++n) all.push(song(n)); return all; }
  if (id === "p1") return [song(3), song(1), song(2)];
  if (id === "tigerest-favorites") return loved.map(function (one) { return one === "book" ? {id: one, title: "一本书", type: "Book", kind: "file", reads: true, favorite: true} : {id: one, title: one, type: types[one], kind: "folder", favorite: true}; });
  return [{id: "s1", title: "s1", type: "Series", kind: "folder"}, {id: "s2", title: "s2", type: "Series", kind: "folder"}, {id: "far", title: "far", type: "Series", kind: "folder"}];
}
function answer(method, args) {
  if (method !== "menu" && method !== "back" && method.indexOf("home.") && method.indexOf("work.")) send("asked", method + " " + JSON.stringify(args));
  if (method === "back") { if (trail.length < 2) return {handled: false}; trail.pop(); say(true); return {handled: true}; }
  if (method === "wall.browse") {
    if (args.id === "torn" && args.offset && torn-- > 0) return {error: {code: "server", message: "no answer"}};
    var rows = rowsOf(args.id), end = Math.min(rows.length, args.offset + 60);
    return {rows: rows.slice(args.offset, end), total: rows.length, next: end < rows.length ? end : -1};
  }
  if (method === "menu") return {commands: [{id: "play", name: "播放"}, {id: "shuffle", name: "随机播放"}, {id: "delete", name: "删除"}]};
  if (method !== "open") return {};
  if (args.to === "item") return go({name: "item", itemId: args.id, itemType: types[args.id]}, args.id === "far" ? 700 : 120);
  if (args.to === "home") return go({name: "home"});
  if (args.to === "favorites") send("home.browse", {id: "tigerest-favorites", kind: "favorites", title: "我的收藏"});
  else if (args.to === "person") send("home.browse", {id: "person", kind: "folder", type: "Person", title: "某人"});
  else if (args.to === "library") send("home.browse", {id: args.id, kind: "folder", type: args.id, title: "音乐"});
  else return go({name: "other"});
  return {moved: true};
}

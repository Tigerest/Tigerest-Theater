// The least a web page does: goes where it is told, and says so a little later.
var seq = 1;
function show(view, delay) { view.seq = ++seq; view.phase = "shown"; send("view", view, delay || 60); return {}; }
function answer(method, args) {
  if (method === "back") return show({name: "home", isBack: true});
  if (method !== "open") return {};
  if (args.to === "item") return args.id === "nowhere" ? {moved: false} : show({name: "item", itemId: args.id, itemType: "Series"}, 200);
  if (args.to === "library") return show({name: "wall", params: {parentId: args.id}});
  if (args.to === "schedule") return show({name: "schedule", libraryId: "7"});
  return show({name: args.to});
}

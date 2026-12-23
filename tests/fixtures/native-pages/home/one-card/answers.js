// Written by tests/fixtures/native-pages/home/make.cjs; what it may return is said there.
var answer = (function logic(SAMPLE) {
  var now = {}, order = [];
  function keep(topic, data) {
      var name = topic + (topic === 'home.row' ? ' ' + data.row : topic === 'home.banner' ? ' ' + data.id : '');
      if (order.indexOf(name) < 0) order.push(name);
      now[name] = {topic: topic, data: data};
      return {topic: topic, data: data};
  }
  SAMPLE.start.forEach(function (one) { keep(one.topic, one.data); });
  function because(data, reason) { return Object.assign({}, data, {reason: reason}); }
  function turn(row, key, reason) {
      var data = SAMPLE.rows[row + ' ' + key], head = because(data, reason);
      delete head.ids; delete head.cards; head.state = 'loading'; head.text = '正在载入作品…'; head.retry = false;
      var ready = keep('home.row', because(data, reason));
      ready.after = 260; ready.key = 'row ' + row;
      return {messages: [{topic: 'home.row', data: head, key: 'row ' + row}, ready]};
  }
  function folders(items) { return {messages: [keep('home.folders', {reason: 'order', items: items})]}; }
  function place(items, id) { for (var i = 0; i < items.length; i++) if (items[i].id === id) return i; return -1; }
  return function (method, args) {
      args = args || {};
      var shown = now['home.folders'], items = shown ? shown.data.items.slice() : [];
      if (method === 'home.start') return {active: true, messages: order.map(function (name) { var one = now[name]; return {topic: one.topic, data: one.data.reason ? because(one.data, 'start') : one.data}; })};
      if (method === 'home.folder') {
          if (SAMPLE.rows['recent ' + args.id]) return turn('recent', args.id, 'folder');
          var folder = items[place(items, args.id)], last = now['home.row recent'];
          if (!folder || !last) return {error: {code: 'invalid', message: 'no such folder'}};
          return {messages: [keep('home.row', Object.assign({}, last.data, {reason: 'folder', title: folder.name + ' · 继续观看', library: {id: folder.id, name: folder.name, kind: folder.kind, type: folder.type}}))]};
      }
      if (method === 'home.summary') {
          if (!SAMPLE.rows['keep ' + args.value]) return {error: {code: 'invalid', message: 'no such row'}};
          var prefs = keep('home.prefs', Object.assign({}, now['home.prefs'].data, {summary: args.value})), row = turn('keep', args.value, 'summary');
          row.messages.unshift(prefs);
          return row;
      }
      if (method === 'home.move') {
          var from = place(items, args.id), to = place(items, args.to);
          if (from < 0 || to < 0) return {error: {code: 'invalid', message: 'no such folder'}};
          items.splice(to, 0, items.splice(from, 1)[0]);
          return folders(items);
      }
      if (method === 'home.layout') {
          if (!args.items.some(function (one) { return one.visible; })) return {error: {code: 'invalid', message: '首页至少保留一个媒体夹。'}};
          var named = args.items.map(function (one) { return Object.assign({}, items[place(items, one.id)], {visible: one.visible}); });
          return folders(named.concat(items.filter(function (one) { return place(named, one.id) < 0; })));
      }
      if (method === 'home.retry') {
          var known = now['home.status'].data, wait = Object.assign({}, known, {state: 'loading', text: '正在载入作品…', retry: false});
          return {messages: [{topic: 'home.status', data: wait}, {topic: 'home.status', data: known, after: 900}]};
      }
      if (method === 'home.refresh') {
          // As if something had been watched elsewhere: the last work comes to the front.
          var recent = now['home.row recent'];
          if (!recent || recent.data.ids.length < 2) return {};
          var ids = recent.data.ids.slice(), told; ids.unshift(ids.pop());
          told = keep('home.row', Object.assign({}, recent.data, {reason: 'data', ids: ids}));
          return {messages: [{topic: 'home.row', data: Object.assign({}, told.data, {cards: []}), after: 300}]};
      }
      // Emby's own menu: for a work, and what it keeps behind the picture of the user.
      if (method === 'menu') return {item: null, commands: (args.context === 'bar' ? [['dashboard', '管理服务器'], ['signout', '退出登录']]
          : [['resume', '继续播放'], ['playfrombeginning', '从头播放'], ['markplayed', '标记为已看', true], ['favorite', '收藏'], ['refresh', '刷新元数据'], ['delete', '删除']]).map(function (one) { return {id: one[0], name: one[1], icon: '', divider: !!one[2]}; })};
      if (method === 'menuRun') return {command: args.command, updated: false};
      return method === 'home.play' ? {accepted: true} : {opened: true};
  };
})({"start": [
{"topic":"home.prefs","data":{"order":"resume","orders":[{"value":"resume","text":"继续观看"},{"value":"recent","text":"最近入库"},{"value":"release","text":"发行时间"},{"value":"rating","text":"评分"}],"summary":"continue","summaries":[{"value":"continue","text":"继续观看"},{"value":"favorites","text":"我的收藏"}],"wall":false,"organize":"整理首页"}},
{"topic":"home.bar","data":{"links":[{"go":"home","text":"首页","shown":true,"enabled":true},{"go":"library","text":"媒体库","shown":true,"enabled":true},{"go":"schedule","text":"新番时间表","shown":false,"enabled":true},{"go":"favorites","text":"收藏","shown":true,"enabled":true}],"search":true}},
{"topic":"home.folders","data":{"reason":"start","items":[{"id":"anime","name":"番剧","label":"番剧，进入媒体库","kind":"","type":"tvshows","art":"anime","focus":[73,50],"visible":true},{"id":"tigerest-favorites","name":"我的收藏","label":"我的收藏，查看收藏","kind":"favorites","type":"","art":"favorites","focus":[92,50],"visible":true}]}},
{"topic":"home.row","data":{"reason":"start","row":"keep","state":"ready","library":{"id":"tigerest-continue","name":"继续观看","kind":"continue","type":""},"title":"继续观看","sticker":"reel","more":"","text":"","retry":false,"ids":["anime-0"],"cards":[{"id":"anime-0","type":"Series","year":2026,"name":"风的收件人","line":"已看 0 / 12 集","badge":"12 集未看","dot":false,"percent":45,"label":"查看作品：风的收件人，未看，已看 0 / 12 集","poster":"sample:Primary/anime-0","unwatched":true,"played":0,"total":12,"resume":{"id":"anime-0-r","ticks":6480000000,"length":14400000000,"percent":45},"hero":{"kicker":"上次播放","title":"风的收件人","subtitle":"第 1 季 · 第 4 集　灯塔之下","overview":"灯塔熄灭的第三年，守塔人的女儿收到了一封没有寄件人的信。她沿着信里画的海岸线往北走，路上遇到的人都说见过同一束光。","primary":{"act":"resume","text":"从 10:48 继续","icon":"play"},"secondary":{"act":"detail","text":"作品详情"},"tertiary":null,"label":"正在观看：风的收件人，未看，已看 0 / 12 集","meter":{"percent":45,"text":"还剩 13 分钟"},"art":"sample:Backdrop/anime-0","wide":true,"ambient":"sample:Backdrop/anime-0"}}]}},
{"topic":"home.row","data":{"reason":"start","row":"recent","state":"ready","library":{"id":"anime","name":"番剧","kind":"","type":"tvshows"},"title":"番剧 · 继续观看","sticker":"parcel","more":"进入媒体库","text":"","retry":false,"ids":["anime-0"],"cards":[{"id":"anime-0","type":"Series","year":2026,"name":"风的收件人","line":"已看 0 / 12 集","badge":"12 集未看","dot":false,"percent":45,"label":"查看作品：风的收件人，未看，已看 0 / 12 集","poster":"sample:Primary/anime-0","unwatched":true,"played":0,"total":12,"resume":{"id":"anime-0-r","ticks":6480000000,"length":14400000000,"percent":45},"hero":{"kicker":"番剧","title":"风的收件人","subtitle":"已看 0 / 12 集　·　2026　·　最新入库 · S1:E12　·　入库 2026-12-20","overview":"灯塔熄灭的第三年，守塔人的女儿收到了一封没有寄件人的信。她沿着信里画的海岸线往北走，路上遇到的人都说见过同一束光。","primary":{"act":"resume","text":"从 10:48 继续","icon":"play"},"secondary":{"act":"detail","text":"作品详情"},"tertiary":{"act":"library","text":"进入媒体库"},"label":"正在观看：风的收件人，未看，已看 0 / 12 集","meter":{"percent":45,"text":"还剩 13 分钟"},"art":"sample:Backdrop/anime-0","wide":true,"ambient":"sample:Backdrop/anime-0"}}]}},
{"topic":"home.today","data":{"state":"none","title":"今日放送","more":"整周","text":"","date":"","items":[]}},
{"topic":"home.status","data":{"state":"ready","text":"","retry":false,"retryText":"重试","hero":"keep"}}
],
"rows": {
"recent anime": {"reason":"start","row":"recent","state":"ready","library":{"id":"anime","name":"番剧","kind":"","type":"tvshows"},"title":"番剧 · 继续观看","sticker":"parcel","more":"进入媒体库","text":"","retry":false,"ids":["anime-0"],"cards":[{"id":"anime-0","type":"Series","year":2026,"name":"风的收件人","line":"已看 0 / 12 集","badge":"12 集未看","dot":false,"percent":45,"label":"查看作品：风的收件人，未看，已看 0 / 12 集","poster":"sample:Primary/anime-0","unwatched":true,"played":0,"total":12,"resume":{"id":"anime-0-r","ticks":6480000000,"length":14400000000,"percent":45},"hero":{"kicker":"番剧","title":"风的收件人","subtitle":"已看 0 / 12 集　·　2026　·　最新入库 · S1:E12　·　入库 2026-12-20","overview":"灯塔熄灭的第三年，守塔人的女儿收到了一封没有寄件人的信。她沿着信里画的海岸线往北走，路上遇到的人都说见过同一束光。","primary":{"act":"resume","text":"从 10:48 继续","icon":"play"},"secondary":{"act":"detail","text":"作品详情"},"tertiary":{"act":"library","text":"进入媒体库"},"label":"正在观看：风的收件人，未看，已看 0 / 12 集","meter":{"percent":45,"text":"还剩 13 分钟"},"art":"sample:Backdrop/anime-0","wide":true,"ambient":"sample:Backdrop/anime-0"}}]},
"recent tigerest-favorites": {"reason":"start","row":"recent","state":"empty","library":{"id":"tigerest-favorites","name":"我的收藏","kind":"favorites","type":""},"title":"我的收藏","sticker":"album","more":"查看收藏","text":"还没有收藏作品。","retry":false,"ids":[],"cards":[]},
"keep favorites": {"reason":"start","row":"keep","state":"empty","library":{"id":"tigerest-favorites","name":"收藏","kind":"favorites","type":""},"title":"我的收藏","sticker":"album","more":"查看收藏","text":"还没有收藏作品。","retry":false,"ids":[],"cards":[]},
"keep continue": {"reason":"start","row":"keep","state":"ready","library":{"id":"tigerest-continue","name":"继续观看","kind":"continue","type":""},"title":"继续观看","sticker":"reel","more":"","text":"","retry":false,"ids":["anime-0"],"cards":[{"id":"anime-0","type":"Series","year":2026,"name":"风的收件人","line":"已看 0 / 12 集","badge":"12 集未看","dot":false,"percent":45,"label":"查看作品：风的收件人，未看，已看 0 / 12 集","poster":"sample:Primary/anime-0","unwatched":true,"played":0,"total":12,"resume":{"id":"anime-0-r","ticks":6480000000,"length":14400000000,"percent":45},"hero":{"kicker":"上次播放","title":"风的收件人","subtitle":"第 1 季 · 第 4 集　灯塔之下","overview":"灯塔熄灭的第三年，守塔人的女儿收到了一封没有寄件人的信。她沿着信里画的海岸线往北走，路上遇到的人都说见过同一束光。","primary":{"act":"resume","text":"从 10:48 继续","icon":"play"},"secondary":{"act":"detail","text":"作品详情"},"tertiary":null,"label":"正在观看：风的收件人，未看，已看 0 / 12 集","meter":{"percent":45,"text":"还剩 13 分钟"},"art":"sample:Backdrop/anime-0","wide":true,"ambient":"sample:Backdrop/anime-0"}}]}
}});

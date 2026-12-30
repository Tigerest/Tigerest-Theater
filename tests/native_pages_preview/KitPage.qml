import QtQuick
import Tigerest.Native
import "kit"

// Every part of the kit in every state: native_pages_preview --page kit. Read as if it lay in src/ui/native.
FocusScope {
    id: page
    property real zoom: 1
    property string part: ""                       // "wall": the wall alone, for measuring
    readonly property var names: ["葬送的芙莉莲", "孤独摇滚！", "药屋少女的呢喃 第二季", "迷宫饭", "Girls Band Cry", "无职转生 ～到了异世界就拿出真本事～", "摇曳露营△", "化物语", "乱马1/2 第三季", "青之芦苇 第二季", "冰之城墙", "败犬女主太多了！", "关于我转生变成史莱姆这档事", "CLANNAD ～AFTER STORY～", "小市民系列", "黄泉的使者"]
    property var works: names.map((name, at) => ({id: "w" + at, name: name, poster: "sample:poster/" + name + "/" + at, line: "已看 " + (at + 1) + " / 12 集", badge: at % 3 === 0 ? (at + 2) + " 集未看" : "", done: at % 5 === 4, progress: at % 3 === 1 ? .2 + at / 24 : 0}))
    property var episodes: Array.from({length: 10}, (_, at) => ({id: "e" + at, name: String(at + 1).padStart(2, "0") + "  " + ["冒险的终点", "不一定非得是魔法", "杀人的魔法", "灵魂长眠之地", "死者的幻影", "村里的英雄"][at % 6], still: "sample:still/e" + at, line: at < 3 ? "已看完" : at === 3 ? "已看到 10:42" : "未观看", done: at < 3, progress: at === 3 ? .44 : 0}))
    property int turn: 0
    property alias notice: overlay
    function shuffle() {
        ++turn;
        const next = names.map((_, at) => at).filter(at => (at + turn) % 4 !== 0).sort((a, b) => (a * 7 + turn * 3) % 16 - (b * 7 + turn * 3) % 16);
        rail.model = next.map(at => ({id: "w" + at, name: names[at], poster: "sample:poster/" + names[at] + "/" + at, line: "已看 " + (at + 1) + " / 12 集", badge: at % 3 === 0 ? (at + 2) + " 集未看" : "", done: at % 5 === 4, progress: at % 3 === 1 ? .2 + at / 24 : 0}));
        const list = episodes.slice(); list.reverse(); if (turn % 2) list.splice(2, 2); episodes = list;
    }
    function handleBack() { return Ui.handleBack() }

    Binding { target: Theme; property: "width"; value: inside.width }
    Binding { target: Theme; property: "height"; value: inside.height }
    Binding { target: Theme; property: "prefs"; value: nativePages.prefs }
    Component.onCompleted: { Ui.host = nativePages; Ui.stage = page; Ui.layer = overlay; if (Kit.pictures) Kit.pictures.zoom = zoom }

    Item {
        id: inside
        width: page.width / page.zoom; height: page.height / page.zoom
        scale: page.zoom; transformOrigin: Item.TopLeft
        Ground { id: ground; anchors.fill: parent; picture: "sample:backdrop/ground"; plain: page.part === "wall" }

        ScrollArea {
            id: area
            objectName: "page"
            anchors.fill: parent
            focus: true
            visible: page.part !== "wall"
            barTop: Theme.bar
            Column {
                width: area.width
                topPadding: Theme.bar + 20; bottomPadding: 60; spacing: 26

                Row {
                    x: Theme.homeEdge; spacing: 12
                    Pill { objectName: "main"; look: "main"; glyph: "play"; text: "从 10:42 继续"; note: "第 4 集" }
                    Pill { text: "作品详情" }
                    Pill { text: "一起看"; glyph: "group" }
                    Pill { look: "accent"; text: "主题色"; glyph: "check" }
                    Pill { look: "quiet"; text: "整周"; glyph: "calendar" }
                    Pill { text: "载入中"; glyph: "play"; waiting: true }
                    Pill { text: "不可用"; enabled: false }
                    Pill { objectName: "menu"; text: "第 1 季"; more: true; onClicked: Ui.menu(this, [{id: "a", text: "第 1 季", checked: true, note: "28 集"}, {id: "b", text: "第 2 季", checked: false, note: "10 集"}, {id: "c", text: "特别篇", checked: false, divider: true}, {id: "d", text: "标记为已播放", icon: "check"}, {id: "e", text: "编辑元数据", icon: "tune", disabled: true}, {id: "f", text: "删除", icon: "close", danger: true}], id => Ui.say("选了 " + id)) }
                    IconButton { anchors.verticalCenter: parent.verticalCenter; objectName: "heart"; filled: true; width: 49; glyph: "heart"; tip: "收藏"; onClicked: lit = !lit }
                    IconButton { anchors.verticalCenter: parent.verticalCenter; filled: true; width: 49; glyph: "heart-on"; lit: true; tip: "已收藏" }
                    IconButton { anchors.verticalCenter: parent.verticalCenter; glyph: "bell"; dot: true; tip: "消息中心，3 条未读消息" }
                }
                Row {
                    x: Theme.homeEdge; spacing: 9
                    Chip { text: "全部"; chosen: true }
                    Chip { text: "在追"; count: "12" }
                    Chip { text: "高分"; glyph: "star" }
                    Chip { text: "标签：奇幻"; closable: true }
                    Chip { text: "也许是 制作：MADHOUSE"; outlined: true; glyph: "plus" }
                    Segment { id: segment; property string way: "poster"; current: way; items: [{id: "poster", glyph: "grid", tip: "海报"}, {id: "list", glyph: "rows", tip: "列表"}, {id: "days", glyph: "days", tip: "时间表"}]; onChosen: id => way = id }
                    Segment { property string way: "a"; current: way; items: [{id: "a", text: "全部满足"}, {id: "b", text: "满足一个"}]; onChosen: id => way = id }
                    Field { objectName: "field"; hint: "搜索片名、拼音、别名、标签或制作公司"; key: "/" }
                }
                Tabs { objectName: "tabs"; x: Theme.homeEdge; width: area.width - x * 2; property string way: "a"; current: way; onChosen: id => way = id; items: [{id: "a", text: "剧集"}, {id: "b", text: "评论", count: 128}, {id: "c", text: "演职人员"}, {id: "d", text: "作品资料"}, {id: "e", text: "相关推荐"}] }

                Column {
                    spacing: 12
                    Row {
                        x: Theme.homeEdge; spacing: 14
                        Label { text: "继续观看"; font.pixelSize: Theme.size.row; weight: Font.Bold; anchors.verticalCenter: parent.verticalCenter }
                        Pill { objectName: "shuffle"; height: 34; look: "quiet"; glyph: "refresh"; text: "换一换"; onClicked: page.shuffle() }
                    }
                    Rail {
                        id: rail
                        objectName: "rail"
                        width: area.width; edge: Theme.homeEdge
                        cellWidth: Math.floor((width - edge * 2 - gap * 7) / 8); cellHeight: cellWidth * 1.5 + 70; arrowAt: cellWidth * .75
                        model: page.works
                        delegate: Cover {
                            property var modelData
                            property int index
                            source: modelData.poster; title: modelData.name; line: modelData.line; badge: modelData.badge; done: modelData.done; progress: modelData.progress; chosen: index === 0
                            onMenuWanted: at => Ui.menu(this, [{id: "x", text: "从头播放", icon: "play"}, {id: "y", text: "收藏", icon: "heart"}], id => Ui.say(id), {point: at})
                        }
                    }
                }
                FlowRepeater {
                    id: grid
                    x: Theme.homeEdge; width: area.width - x * 2; height: implicitHeight
                    columns: 5; gapX: Theme.gap; gapY: 26
                    cellHeight: cellWidthNow / 16 * 9 + 66
                    model: page.episodes
                    view: Qt.rect(0, area.contentY - y, width, area.height)
                    delegate: Cover {
                        property var modelData
                        property int index
                        aspect: 16 / 9; playable: true; corner: "24:00"
                        source: modelData.still; title: modelData.name; line: modelData.line; done: modelData.done; progress: modelData.progress
                    }
                }
                Row {
                    x: Theme.homeEdge; spacing: 30
                    Panel {
                        width: 380; height: 210
                        Column { x: 24; y: 22; spacing: 12; Repeater { model: 4; Row { required property int index; spacing: 14; Skeleton { width: 40; height: 32; order: index } Skeleton { width: 260 - index * 30; height: 16; order: index + 1; anchors.verticalCenter: parent.verticalCenter } } } }
                    }
                    Notice { width: 260; height: 210; text: "正在读取媒体库…"; loading: true }
                    Notice { width: 300; height: 210; text: "作品加载失败，请重试。"; retry: "重试" }
                    Notice { width: 260; height: 230; text: "这里还没有可展示的作品。"; picture: "empty" }
                }
                // Pictures with all they can have
                Row {
                    x: Theme.homeEdge; spacing: 26
                    Picture { width: 420; height: 230; source: "sample:backdrop/hero"; radius: 20; shadeLeft: Qt.vector4d(.96, .42, .55, .9); shadeLow: Qt.vector4d(.55, .3, .2, .7); line: "#16ffffff"; Label { x: 26; y: 120; text: "葬送的芙莉莲"; font.pixelSize: 34; font.family: Theme.serif; weight: Font.Bold } }
                    Picture { width: 150; height: 225; source: "sample:poster/葬送的芙莉莲/0"; radius: 12; ring: Theme.accent; ringGap: 2; shadow: "#a0000000"; shadowBlur: 40; shadowAt: Qt.point(0, 20) }
                    Picture { width: 150; height: 225; source: "sample:poster/葬送的芙莉莲/0"; radius: 12; saturation: .2; brightness: .7; progress: .4; progressFrom: Theme.accentDeep; progressTo: Theme.accentHi; progressHeight: 5 }
                    Picture { width: 300; height: 225; source: "sample:backdrop/soft"; feather: Qt.vector4d(0, .4, 0, .5) }
                    Picture { width: 150; height: 225; source: "sample:missing"; radius: 12; color: "#29303e"; colorTo: "#18202b"; colorAngle: 140; line: "#16ffffff"; Label { anchors.centerIn: parent; text: parent.failed ? "没有图片" : "…"; color: Theme.muted } }
                }
                Flow {
                    x: Theme.homeEdge; width: area.width - x * 2; spacing: 18
                    Repeater { model: page.icons; Column { required property string modelData; width: 74; spacing: 6; Icon { anchors.horizontalCenter: parent.horizontalCenter; name: modelData; color: Theme.tool } Label { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: modelData; font.pixelSize: 10; color: Theme.faint } } }
                }
                Column {
                    x: Theme.homeEdge; spacing: 6
                    Label { text: "作品标题 葬送的芙莉莲 Frieren"; font.family: Theme.serif; font.pixelSize: Theme.size.title; weight: Font.Bold }
                    Label { text: "首页标题 葬送的芙莉莲 Frieren 0123456789"; font.pixelSize: Theme.size.hero; weight: Font.Bold }
                    Label { width: 720; text: "讨伐魔王的旅程结束了。对寿命漫长的精灵魔法使芙莉莲来说，十年不过一瞬。直到与勇者辛美尔重逢，她才决定重新出发，去了解人类。"; font.pixelSize: Theme.size.prose; color: Theme.link; wrapMode: Text.Wrap; leading: 1.8 }
                }
            }
        }
        TopBar { id: bar; objectName: "bar"; property string way: "home"; width: parent.width; current: way; solid: area.scrolled; back: way !== "home"; visible: page.part !== "wall"; onBackWanted: way = "home"; handled: what => { if (["home", "schedule", "favorites", "library"].includes(what)) { bar.way = what; return true } return false } }

        // ---- The wall, as a page drives it
        ScrollArea {
            id: wall
            anchors.fill: parent
            visible: page.part === "wall"
            contentHeight: field.contentHeight
            PosterField {
                id: field
                objectName: "field"
                y: wall.contentY; width: wall.width; height: wall.height
                scrollY: wall.contentY; busy: Ui.busy
                edge: 24; topPad: 20; bottomPad: 40
                accent: Theme.accent; accentHi: Theme.accentHi; accentDeep: Theme.accentDeep; families: Theme.families
                zoom: page.zoom; motion: Theme.motion
                Component.onCompleted: page.fill(PosterField.Enter)
            }
        }
        Overlay { id: overlay; anchors.fill: parent; z: 10 }
    }
    property var icons: ["next", "back", "down", "play", "search", "gear", "tune", "bars", "check", "close", "plus", "image", "refresh", "home", "library", "calendar", "heart", "heart-on", "star", "palette", "watch", "video", "audio", "subtitles", "chat", "keyboard", "person", "bell", "desktop", "plugin", "server", "out", "list", "update", "download", "folder", "group", "fullscreen", "windowed", "grid", "rows", "days", "return", "track-video", "track-audio", "track-subtitles", "sort", "sort-up", "tiles", "lines", "hidden", "seen", "dice", "info", "warning", "more"]
    function fill(change) {
        const from = turn * 11, all = [];
        for (let at = 0; at < 731; ++at) {
            const one = (at + from) % 731, name = names[one % names.length] + (one >= names.length ? " " + one : "");
            if (turn && (one + turn) % 5 === 0) continue;
            all.push({key: "k" + one, poster: "sample:poster/" + encodeURIComponent(name) + "/" + one, title: name, meta: (2005 + one % 21) + " 年 · 周三 23:30", tags: "日常 · 芳文社", ribbon: ["第 3 季 · 更新至 08 / 24", "片库 11 / 12 集", "01/08 开播", "全 12 集", "全 12 集"][one % 5], kind: ["airing", "gap", "soon", "", ""][one % 5], score: {text: (6 + one % 33 / 10).toFixed(1), top: one % 33 > 19, tmdb: one % 7 === 0}, unwatched: one % 4 === 1 ? 1 + one % 23 : 0, fresh: one % 12 === 1, done: one % 4 === 2, progress: one % 4 === 1 ? one % 90 / 100 : 0});
        }
        field.setCards(all, change, 0, 0);
        wall.jumpTo(0);
    }
    function filter() { ++turn; fill(PosterField.Reorder) }
}

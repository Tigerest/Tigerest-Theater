import QtQuick
import Tigerest.Native
import "../kit"

// The week: seven days beside each other, each with what is on, today's with a line that stands where
// the present time is. It is loaded by WallPage, which has the bar above it and the strip below; what
// is chosen here comes into that strip (wall.scheduleFocus). What has no day this week, because it has
// finished or is yet to begin, is a line each below the days, folded; its works stand under it.
//
//   page            the WallPage: its openWork, askMenu and pictureOf are used. Without it (alone in the
//                   preview) the bridge is called straight away.
//   view, current, busy, enter(how), handleBack(), placeOf(id), setAway(id, away)   as of any page;
//                   places are in this item.
FocusScope {
    id: week
    property var page: null
    property var view: ({})
    property bool current: false
    property bool busy: false
    property real topInset: 0
    readonly property string library: view && view.libraryId || plan.lib || ""

    property var plan: ({})                        // wall.schedule
    readonly property var days: plan.days || []
    readonly property var entries: plan.entries || []
    readonly property string mineTip: plan.mineTip || ""
    readonly property int today: days.findIndex(day => day.today)
    readonly property var beside: plan.beside || []         // the lines below the days
    readonly property string open_: plan.open || ""         // the one that is unfolded
    readonly property var outside: { const one = beside.find(one => one.key === open_); return one ? one.items : [] }
    readonly property int below: 7                          // where these stand among the days, for the keys
    function itemsOf(day) { return day === below ? outside : days[day] ? days[day].items : [] }
    function call(name, args, done) { return Ui.call("wall." + name, Object.assign({lib: library}, args || {}), done || (() => {})) }
    function keyOf(entry) { return entry.id ? entry.id + "/" + entry.season : "subject-" + (entry.subject || entry.title) }

    Topic {
        name: "wall.schedule"
        onSaid: data => {
            if (week.view && week.view.libraryId && data.lib !== week.view.libraryId) return;
            const again = week.plan.seq !== undefined && week.plan.lib === data.lib && week.current, had = week.open_;
            week.plan = data;
            const chosen = data.entries[data.focus];
            if (chosen) week.here = week.keyOf(chosen); else if (!data.entries.some(one => week.keyOf(one) === week.here)) week.here = "";
            week.settled = week.settled && again;
            week.deal(again ? FlowRepeater.Reorder : FlowRepeater.Quiet);
            const unfolds = again && week.open_ && week.open_ !== had;
            cards.show(week.outside.map(at => Object.assign({key: week.keyOf(week.entries[at]), at: at}, week.entries[at])), unfolds ? FlowRepeater.Enter : again ? FlowRepeater.Reorder : FlowRepeater.Quiet);
            if (unfolds) { shelf.due = true; Qt.callLater(() => { if (week) shelf.show() }) }
            week.tick();
            if (!again) week.begin();
        }
    }
    property string order: ""
    readonly property alias crossing: flowing.running     // cards are passing each other
    Timer { id: flowing; interval: 430 }
    function deal(change) {
        // Made ahead of time the days come one by one; the last of them deals.
        for (let day = 0; day < columns.count; ++day) if (!columns.itemAt(day)) return;
        const now = days.map(day => day.items.map(at => keyOf(entries[at])).join()).join("|");
        if (change === FlowRepeater.Reorder && order !== now && !busy && Theme.motion !== Kit.Off) flowing.restart();
        order = now;
        // Today first, then day after day, a frame each: together they would hold a frame up. A work that
        // comes back has to find its card at once.
        const all = Array.from({length: columns.count}, (_, day) => day), first = all.splice(Math.max(0, today), 1);
        const apart = flowing.running || change === FlowRepeater.Quiet && Theme.motion !== Kit.Off && !(view && view.isBack);
        waiting = first.concat(all); how = change;
        if (apart) { dealDay(); dealing.restart() } else while (waiting.length) dealDay();
    }
    property var waiting: []
    property int how: 0
    Timer { id: dealing; interval: 5; repeat: true; onTriggered: { if (week.waiting.length) week.dealDay(); if (!week.waiting.length) stop() } }
    function dealDay() {
        const day = waiting.shift();
        columns.itemAt(day).list.show(days[day] ? days[day].items.map(at => Object.assign({key: keyOf(entries[at]), at: at}, entries[at])) : [], how);
    }
    function pictureOf(entry) { return entry.image || (entry.poster ? page && page.pictureOf ? page.pictureOf(entry) : template.replace("{id}", entry.poster[0]).replace("{tag}", entry.poster[1]) : "") }
    property string template: ""
    Topic { name: "wall.open"; onSaid: data => { if (data.images && data.images.template) week.template = data.images.template } }

    // ---- What is chosen ---------------------------------------------------------------------
    property string here: ""                       // by its key
    property bool keyed: false
    function choose(entry) { here = keyOf(entry); call("scheduleFocus", {at: entry.at, rev: plan.rev}) }
    function press(entry, selectOnly) {
        keyed = false; rest.stop();
        grid.forceActiveFocus(Qt.MouseFocusReason);
        choose(entry);
        if (!selectOnly) open(entry);
    }
    function open(entry) {
        if (!entry.id) return;
        if (page && page.openWork) return page.openWork(entry.id, null);
        Ui.openItem({id: entry.id, type: "Series", title: entry.title, picture: pictureOf(entry), radius: 5, method: "wall.open", args: {lib: library, id: entry.id}, origin: "schedule"});
    }
    function menu(entry, item, at) {
        keyed = keyed && !at;
        choose(entry);
        if (!entry.id) return;
        if (page && page.askMenu) return page.askMenu(entry.id, item, at || null);
        Ui.askMenu(item, {ask: ["wall.menu", {lib: library, id: entry.id}], own: [{id: "open", text: "作品详情", icon: Ui.menuIcon("open")}],
            chosen: (what, one) => one.command ? week.call("menuCommand", {id: entry.id, command: one.command}) : open(entry)}, Object.assign({title: entry.title}, at ? {point: at} : {}));
    }
    // The strip follows a pointer that has come to rest: 280 ms within 8 px.
    property Item resting: null
    property point restingAt
    function rests(card, at) {
        if (busy) return;
        if (resting === card && Math.hypot(at.x - restingAt.x, at.y - restingAt.y) < 8) return;
        resting = card; restingAt = at; rest.restart();
    }
    function leaves(card) { if (resting === card) { resting = null; rest.stop() } }
    Timer { id: rest; interval: 280; onTriggered: if (week.resting && week.resting.hot && week.keyOf(week.resting.modelData) !== week.here) { week.keyed = false; week.choose(week.resting.modelData) } }
    onBusyChanged: if (busy) { rest.stop(); resting = null; Ui.hideTip(about) }
    onMovingChanged: if (moving) Ui.hideTip(about)

    // ---- The present time ---------------------------------------------------------------------
    property int minute: -1                        // of the day that began at 05:00, as the schedule counts: 25:30 is 1530. A test may set it (fixed)
    property bool fixed: false
    property bool settled: false                   // the line and what it moves may glide
    readonly property real lineRoom: 28
    readonly property var line: {                  // where it stands: before the entry `at` of today's column
        const all = plan.entries || [], day = (plan.days || []).find(one => one.today);
        if (!day || minute < 0) return null;
        const times = day.items.map(at => minutesOf(all[at])).filter(one => one >= 0);
        if (!times.length || times.length < day.items.length) return null;
        let at = 0;
        while (at < times.length && times[at] <= minute) ++at;
        const last = at ? times[at - 1] : Math.min(300, times[0]), next = at < times.length ? times[at] : -1;
        return {at: at, share: next < 0 ? 1 : Math.max(0, Math.min(1, (minute - last) / Math.max(1, next - last))), left: next < 0 ? -1 : next - minute};
    }
    function minutesOf(entry) { const found = /^(\d+):(\d+)/.exec(entry.time || ""); return found ? found[1] * 60 + Number(found[2]) : -1 }
    function lineAfter(card) { return line !== null && card.day === today && card.index >= line.at }
    function tick() {
        if (fixed) return;
        const now = new Date(), early = now.getHours() < 5, day = early ? new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1) : now;
        const on = days[today];
        minute = on && on.date === (day.getMonth() + 1) + "/" + day.getDate() ? (now.getHours() + (early ? 24 : 0)) * 60 + now.getMinutes() : -1;
    }
    Timer { interval: 60000 - new Date().getSeconds() * 1000 + 200; repeat: true; running: week.current && !week.busy && week.today >= 0; triggeredOnStart: true; onTriggered: { week.tick(); interval = 60000 - new Date().getSeconds() * 1000 + 200 } }
    function clockText(minute) { return Math.floor(minute / 60) + ":" + String(minute % 60).padStart(2, "0") }
    function leftText(minutes) { return minutes < 60 ? "还有 " + minutes + " 分" : "还有 " + (minutes < 600 && minutes % 60 >= 30 ? Math.floor(minutes / 60) + ".5" : Math.round(minutes / 60)) + " 小时" }

    // ---- Sizes --------------------------------------------------------------------------------
    readonly property real edge: Theme.narrow ? 14 : 26
    readonly property real gap: width < 1500 ? 10 : 14
    readonly property real letter: Math.round(Theme.scaled(13, .58, 15))
    readonly property int fits: { const room = width - 2 * edge + gap, least = width < 560 ? 172 : 138; return Math.max(1, Math.min(7, Math.floor(room / (least + gap)))) }
    // The words of a card are drawn once into a picture (see ScheduleCard). It lies on whole pixels of the
    // screen: sizes that can be divided by four, places rounded to them.
    readonly property bool whole: !Ui.stage || Ui.stage.zoom === 1
    readonly property real dots: Screen.devicePixelRatio
    function onDot(at) { return whole ? Math.round(at * dots) / dots : at }
    readonly property real step: (width - 2 * edge + gap) / fits
    readonly property real columnWidth: Math.floor((step - gap) / 4) * 4
    readonly property real pictureWidth: Math.round(Math.max(3.9 * letter, Math.min(66, columnWidth * .25)))
    readonly property real cardHeight: Math.round(pictureWidth * 1.5 / 4) * 4 + 16
    readonly property real cardGap: 8
    readonly property bool moving: area.moving || pan.active || snap.running
    readonly property bool sliding: fits < 7
    property int anchorDay: 0                      // remember it through a wider layout, e.g. when rotating
    readonly property int first: limitDay(anchorDay)
    property real offset: 0                        // in days, including a partial day under the finger
    function limitDay(day) { return Math.max(0, Math.min(7 - fits, day)) }
    // The side margins are wider than the gaps. Hide the sliver of an
    // adjacent day that would otherwise remain in the margin at rest.
    function inView(day) { return day + 1 > offset && day < offset + fits }
    onFitsChanged: { snap.stop(); offset = limitDay(anchorDay) }
    function slideTo(day) {
        snap.stop();
        const target = limitDay(Math.round(day));
        anchorDay = target;
        if (!settled || Theme.motion === Kit.Off || Math.abs(offset - target) < .001) offset = target;
        else { snap.to = target; snap.start() }
    }
    NumberAnimation {
        id: snap
        target: week; property: "offset"
        duration: Theme.time(300, "move")
        easing { type: Easing.BezierSpline; bezierCurve: Theme.ease }
    }
    function showDay(day) { if (day < first) slideTo(day); else if (day >= first + fits) slideTo(day - fits + 1) }

    // ---- The entrance: one day after another ----------------------------------------------------
    property real intro: 2000
    function part(delay, ms) { if (intro >= 2000) return 1; const t = Math.max(0, Math.min(1, (intro - delay) / ms)); return 1 - Math.pow(1 - t, 4) }
    NumberAnimation { id: introducing; target: week; property: "intro"; from: 0; to: 1100; duration: 1100; onFinished: week.intro = 2000 }
    function enter(how) {
        if (how === "back" || busy || Theme.motion === 2) return;
        for (let day = 0; day < columns.count; ++day) columns.itemAt(day).entered = false;
        intro = 0; introducing.restart();
    }
    // Where it opens: today in sight, and the line of the present time.
    function begin() {
        if (sliding && today >= 0) slideTo(today - (fits > 2 ? 1 : 0));
        area.jumpTo(0);
        Qt.callLater(() => {
            if (!week) return;
            if (week.line && week.line.at > 0) { const y = week.line.at * (week.cardHeight + week.cardGap); if (y + week.cardHeight * 1.5 > area.height) area.jumpTo(y - area.height * .4) }
            week.settled = true;
        });
    }
    function handleBack() { return false }

    function columnOf(id) { for (let day = 0; day < days.length; ++day) for (const at of days[day].items) if (entries[at].id === id) return [columns.itemAt(day), keyOf(entries[at])]; for (const at of outside) if (entries[at].id === id) return [shelf, keyOf(entries[at])]; return null }
    function placeOf(id) {
        const found = columnOf(id), card = found ? found[0].list.itemAt(found[0].list.indexOf(found[1])) : null;
        if (!card) return null;
        const box = week.mapFromItem(card.picture, 0, 0, card.picture.width, card.picture.height);
        return box.y + box.height > area.y && box.y < area.y + area.height && box.x >= 0 && box.x < width ? box : null;
    }
    function setAway(id, away) { const found = columnOf(id); if (found) found[0].list.setAway(found[1], away) }
    function radiusOf() { return 5 }

    // ---- What week it is, and which part of it --------------------------------------------------
    Item {
        id: head
        y: week.topInset; x: week.edge; width: week.width - 2 * week.edge; height: week.stacked ? 88 : 50
        opacity: week.part(0, 400); transform: Translate { y: Theme.full ? -12 * (1 - week.part(0, 400)) : 0 }
        Row {
            id: summary
            height: 50; spacing: 0
            Repeater {
                model: [week.plan.spanParts || []].concat(week.plan.summaryParts || [])
                Row {
                    id: bit
                    required property var modelData
                    required property int index
                    height: parent.height
                    visible: index === 0 || !Theme.narrow
                    HoverHandler {
                        enabled: !!week.mineTip && bit.modelData.some(part => String(part[0]).startsWith("我在追"))      // which works count as that
                        onHoveredChanged: if (hovered) Ui.showTip(bit, week.mineTip); else Ui.hideTip(bit)
                    }
                    Item { visible: bit.index > 0; width: 25; height: parent.height; Rectangle { anchors.centerIn: parent; width: 1; height: 13; color: "#26ffffff" } }
                    Repeater { model: bit.modelData; Label { required property var modelData; height: 50; text: modelData[0]; font.pixelSize: week.letter + (bit.index ? 0 : 1); color: modelData[1] ? Theme.text : Theme.muted; weight: modelData[1] ? Font.DemiBold : Font.Normal } }
                }
            }
        }
        IconButton {
            id: about
            readonly property bool said: Ui.tipFor === about
            property bool closes: false            // the finger went down on it while its words were there: they went with that
            objectName: "schedule-note"; visible: !note.visible && !!week.plan.note; x: summary.width + 6; y: 9; width: 32; height: 32; reach: [7, 9, 5, 3]; glyph: "info"; glyphSize: 17; tip: (Theme.narrow ? week.plan.summary || [] : []).concat(week.plan.note || []).join("\n")
            onSaidChanged: if (!said) closes = pressed && Kit.touchInput
            onClicked: { if (closes) closes = false; else Ui.showTip(about, tip) }
            onCanceled: closes = false
        }
        Label { id: note; x: summary.width + 22; width: chips.x - x - 24; height: 50; visible: !Theme.narrow && !week.sliding && implicitWidth <= width; text: week.plan.note || ""; font.pixelSize: week.letter - 1; color: Theme.faint }
        Row {
            id: chips
            x: week.stacked ? 0 : parent.width - width; y: week.stacked ? 48 : 9; spacing: 8
            Chip { objectName: "schedule-mine"; reach: week.stacked ? [4, 4, 4, 8] : [4, 6, 4, 6]; text: "只看我在追的"; glyph: "heart"; chosen: week.plan.mine === true; onClicked: week.call("scheduleToggle", {mine: !week.plan.mine}, null) }
            Chip { objectName: "schedule-all"; reach: week.stacked ? [4, 4, 4, 8] : [4, 6, 4, 6]; visible: week.plan.canAll === true; text: "展示全部当季新番"; glyph: "calendar"; chosen: week.plan.all === true; onClicked: week.call("scheduleToggle", {all: !week.plan.all}, null) }
        }
    }
    readonly property bool stacked: width < 860
    // The way to the other days, when not all are in sight.
    Row {
        visible: week.sliding
        x: week.stacked ? week.width - week.edge - width : head.x + chips.x - width - 14; y: head.y + 9; spacing: 6
        IconButton { objectName: "schedule-before"; width: 32; height: 32; reach: [9, 9, 3, 3]; glyph: "back"; filled: true; enabled: week.first > 0; tip: "前面几天"; onClicked: week.slideTo(week.first - Math.max(1, week.fits - 1)) }
        IconButton { objectName: "schedule-after"; width: 32; height: 32; reach: [3, 9, 9, 3]; glyph: "next"; filled: true; enabled: week.first < 7 - week.fits; tip: "后面几天"; onClicked: week.slideTo(week.first + Math.max(1, week.fits - 1)) }
    }

    // ---- The days -------------------------------------------------------------------------------
    Item {
        id: frame
        y: head.y + head.height; width: week.width; height: week.height - y
        clip: week.sliding
        // How far what has no day has come up to the names of the days: they are not its days, and give way.
        readonly property real past: folds.visible ? Math.max(0, Math.min(1, (area.contentY - Math.max(0, folds.y - 40)) / 40)) : 0
        // Today has a ground of its own, from its name down.
        Rectangle {
            id: light
            visible: week.today >= 0 && week.inView(week.today)
            x: week.onDot(track.x + week.today * week.step) - 7; y: 0; width: week.columnWidth + 14
            height: Math.min(parent.height + 20, folds.visible ? Math.max(50, 50 + folds.y - 12 - area.contentY) : Infinity)       // it ends above what has no day
            opacity: week.part(week.today * 55, 500) * (1 - frame.past)
            radius: 14
            gradient: Gradient { GradientStop { position: 0; color: Theme.fade(Theme.accent, .13) } GradientStop { position: .5; color: Theme.fade(Theme.accent, .05) } GradientStop { position: 1; color: Theme.fade(Theme.accent, .02) } }
        }
        Item {
            id: track
            x: week.edge - week.offset * week.step
            width: 7 * week.step; height: 50; z: 3
            visible: opacity > 0; opacity: 1 - frame.past
            Repeater {
                model: 7
                Item {
                    id: name
                    required property int index
                    readonly property var day: week.days[index] || null
                    readonly property bool on: index === week.today
                    x: week.onDot(index * week.step); width: week.columnWidth; height: 50
                    visible: day !== null && week.inView(index)
                    opacity: week.part(index * 55, 320) * (day && day.past ? .72 : 1)
                    transform: Translate { y: Theme.full ? 26 * (1 - week.part(name.index * 55, 420)) : 0 }
                    Label { id: what; x: 4; height: 46; text: name.day ? name.day.name : ""; font.pixelSize: week.letter + 4; weight: Font.Bold; color: name.on ? Theme.accentHi : Theme.text }
                    Label { id: date; x: what.x + what.implicitWidth + 8; anchors.baseline: what.baseline; text: name.day ? name.day.date : ""; font.pixelSize: week.letter; color: name.on ? Theme.accentHi : Theme.muted }
                    Rectangle { id: mark; visible: name.on; x: date.x + date.implicitWidth + 8; y: 14; width: now_.implicitWidth + 12; height: 19; radius: 9.5; color: Theme.accent; Label { id: now_; anchors.centerIn: parent; text: "今天"; font.pixelSize: 11; weight: Font.Bold; color: Theme.ink } }
                    Label { visible: x > (mark.visible ? mark.x + mark.width : date.x + date.implicitWidth) + 6; x: parent.width - implicitWidth - 4; anchors.baseline: what.baseline; text: name.day ? name.day.count : ""; font.pixelSize: week.letter - 1; color: Theme.faint }
                    Rectangle { y: 45; width: parent.width; height: name.on ? 2 : 1; radius: 1; color: name.on ? Theme.accent : "#1fffffff" }
                }
            }
        }
        // In their place whose works these are, and the way to fold them again.
        Fold {
            objectName: "schedule-fold-top"
            modelData: week.open_; index: 0
            x: week.edge; y: 9; z: 3
            visible: about !== null && opacity > 0; opacity: Math.max(0, Math.min(1, (area.contentY - folds.y) / 32))
            focusPolicy: Qt.NoFocus; activeFocusOnTab: false
        }
        ScrollArea {
            id: area
            objectName: "schedule-area"
            y: 50; width: parent.width; height: parent.height - y
            clip: true
            busy: week.busy
            focus: true
            contentHeight: sheet.height
            property real above: 0                         // in the window
            onHeightChanged: above = mapToItem(null, 0, 0).y
            readonly property real nudge: { const y = above + 10 - contentY; return week.onDot(y) - y }
            onMovingChanged: if (!moving && week.resting) rest.restart()
            FocusScope {
                id: sheet
                width: area.width; height: Math.max(area.height, shelf.y + (folds.visible ? shelf.height + 26 : 0))
                focus: true
                Item {
                    id: grid
                    objectName: "schedule-grid"
                    readonly property rect walkRect: Qt.rect(0, area.contentY, area.width, area.height)
                    property real tallest: 0
                    width: parent.width; height: tallest + 12
                    transform: Translate { y: area.nudge }
                    focus: true; activeFocusOnTab: true
                    Accessible.role: Accessible.List
                    Accessible.name: week.plan.title || ""
                    onActiveFocusChanged: if (!activeFocus) week.keyed = false
                    Keys.onPressed: event => {
                        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return;
                        const way = {[Qt.Key_Left]: [-1, 0], [Qt.Key_Right]: [1, 0], [Qt.Key_Up]: [0, -1], [Qt.Key_Down]: [0, 1]}[event.key];
                        event.accepted = way ? week.move(way[0], way[1]) : week.does(event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space ? "enter" : event.key === Qt.Key_Menu ? "menu" : event.key === Qt.Key_Home ? "home" : event.key === Qt.Key_End ? "end" : "", event.isAutoRepeat);
                    }
                    function hostAction(action) { const way = {left: [-1, 0], right: [1, 0], up: [0, -1], down: [0, 1]}[action]; return way ? week.move(way[0], way[1]) : week.does(action === "select" ? "enter" : action, false) }
                    Repeater {
                        id: columns
                        model: 7
                        onItemAdded: if (count === 7) Qt.callLater(() => { if (week) week.deal(FlowRepeater.Quiet) })       // the page may be gone by then
                        Item {
                            id: column
                            required property int index
                            readonly property var day: week.days[index] || null
                            readonly property alias list: flow
                            property bool entered: true
                            readonly property bool begun: week.intro > index * 55
                            onBegunChanged: if (begun && !entered) { entered = true; flow.enter() }
                            x: week.onDot(track.x + index * week.step); y: 10; width: week.columnWidth; height: Math.max(flow.implicitHeight, nobody.off ? nobody.height : 0)
                            visible: week.inView(index)
                            opacity: begun ? day && day.past ? .8 : 1 : 0
                            onHeightChanged: Qt.callLater(column.measure)
                            function measure() { let most = 0; for (let at = 0; at < columns.count; ++at) { const one = columns.itemAt(at); if (one) most = Math.max(most, one.height + (at === week.today && week.line ? week.lineRoom : 0)) } grid.tallest = most }
                            Connections { target: week; function onLineChanged() { if (column.index === week.today) column.measure() } }
                            FlowRepeater {
                                id: flow
                                width: parent.width; height: implicitHeight
                                keyRole: "key"
                                columns: 1; cellHeight: week.cardHeight; gapY: week.cardGap
                                view: Qt.rect(0, area.contentY - column.y - (column.index === week.today ? week.lineRoom : 0), width, area.height + (column.index === week.today ? week.lineRoom : 0))
                                busy: week.busy
                                delegate: ScheduleCard { day: column.index; week: week_.it }
                            }
                            // Nothing on this day: who keeps its place.
                            Item {
                                id: nobody
                                objectName: "schedule-off-" + column.index
                                readonly property var off: column.day ? column.day.off || null : null
                                property var said: ({})              // stands while it fades
                                onOffChanged: if (off) said = off
                                visible: opacity > 0; opacity: off ? 1 : 0
                                y: 8; width: parent.width; height: y + words.y + words.implicitHeight + 6
                                Behavior on opacity { NumberAnimation { duration: Theme.time(260) } }
                                Maid { id: figure; objectName: "schedule-maid-" + column.index; visible: !!nobody.said.art; width: Math.min(150, parent.width * .86); height: visible ? width * 4 / 3 : 0; x: Math.round((parent.width - width) / 2); source: visible ? "qrc:/web-client/extension/home-art/" + nobody.said.art + ".png" : "" }
                                Label { id: words; y: figure.height + (figure.visible ? 8 : 10); width: parent.width; horizontalAlignment: Text.AlignHCenter; text: nobody.said.text || ""; font.pixelSize: week.letter; color: Theme.faint }
                            }
                        }
                    }
                    // Now. It goes on a little every minute, from the last work towards the next.
                    Item {
                        id: present
                        readonly property bool on: week.line !== null
                        property real to: on ? week.line.at * (week.cardHeight + week.cardGap) : 0
                        x: week.onDot(track.x + week.today * week.step); y: 10 + to - week.cardGap / 2; width: week.columnWidth; height: week.lineRoom + week.cardGap
                        visible: opacity > 0 && week.inView(week.today); opacity: on ? week.part(week.today * 55 + 320, 400) : 0
                        Behavior on y { enabled: week.settled; NumberAnimation { duration: Theme.time(620, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } }
                        Label { id: nowText; x: 2; height: parent.height; text: week.minute >= 0 ? "现在 " + week.clockText(week.minute) : ""; font.pixelSize: week.letter - 1.5; weight: Font.Bold; color: Theme.accentHi }
                        Label { id: leftText; visible: week.line !== null && week.line.left > 0 && week.columnWidth > 168; anchors.right: parent.right; anchors.rightMargin: 2; height: parent.height; text: visible ? week.leftText(week.line.left) : ""; font.pixelSize: week.letter - 2; color: Theme.muted }
                        Item {
                            id: rule
                            property real share: week.line ? week.line.share : 0
                            x: nowText.implicitWidth + 11; width: parent.width - x - (leftText.visible ? leftText.implicitWidth + 11 : 3); height: parent.height
                            Behavior on share { enabled: week.settled; NumberAnimation { duration: Theme.time(620, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } }
                            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 2; radius: 1; color: Theme.fade(Theme.accent, .24) }
                            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 2; radius: 1; color: Theme.accent; transform: Scale { xScale: rule.share } }
                            Rectangle { x: rule.share * rule.width - 4; anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 4; color: Theme.accentHi; Rectangle { anchors.centerIn: parent; width: 16; height: 16; radius: 8; color: Theme.fade(Theme.accent, .28); z: -1 } }
                        }
                    }
                }
                // What has no day this week.
                Flow {
                    id: folds
                    objectName: "schedule-folds"
                    visible: week.beside.length > 0
                    x: week.edge; y: grid.height + 20; width: parent.width - 2 * week.edge
                    spacing: 8
                    opacity: week.part(420, 400)
                    Repeater { id: lines; model: ["finished", "later"]; Fold {} }        // always both: one that is made anew loses the focus
                }
                Item {
                    id: shelf
                    objectName: "schedule-shelf"
                    readonly property alias list: cards
                    readonly property real room: { const rows = Math.ceil(week.outside.length / week.fits); return rows ? rows * (week.cardHeight + week.cardGap) - week.cardGap : 0 }
                    x: week.edge; y: folds.y + folds.height + 12; width: parent.width - x; height: room
                    visible: height > 0
                    transform: Translate { y: area.nudge }
                    // The area scrolls no farther than its content reaches: once the shelf has grown to what is to be seen.
                    property bool due: false
                    readonly property real seen: Math.min(room, 2.4 * week.cardHeight)
                    function show() { if (!due || height < seen) return; due = false; if (week.open_) area.reveal(folds.y, folds.height + 12 + seen, 10, 0) }
                    onHeightChanged: show()
                    Behavior on height { enabled: week.settled && shelf.room === 0; NumberAnimation { duration: Theme.time(240, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } }
                    FlowRepeater {
                        id: cards
                        width: parent.width; height: implicitHeight
                        keyRole: "key"
                        columns: week.fits; cellWidth: week.columnWidth; cellHeight: week.cardHeight; gapX: week.step - week.columnWidth; gapY: week.cardGap
                        view: Qt.rect(0, area.contentY - shelf.y, width, area.height)
                        busy: week.busy
                        delegate: ScheduleCard { x: { const at = index % week_.it.fits * week_.it.step; return week_.it.onDot(at) - at } day: week_.it.below; week: week_.it }       // below the days' own cards, to the dot
                    }
                }
            }
        }
        // The other days, when not all are in sight.
        // Over the area and not a WheelHandler: the area's takes for a tenth of a second all that comes after what it wanted.
        MouseArea {
            property real sum: 0
            anchors.fill: parent
            enabled: week.sliding && !Kit.mac; acceptedButtons: Qt.NoButton; cursorShape: undefined
            onWheel: event => {
                if (Math.abs(event.angleDelta.x) <= Math.abs(event.angleDelta.y)) { event.accepted = false; return }
                sum += event.angleDelta.x;
                if (Math.abs(sum) >= 120) { week.slideTo(week.first - Math.sign(sum)); sum = 0 }
            }
        }
        // The same on a Mac: a day soon, one more for each column the fingers go on; what runs on after them moves none.
        // Over the area: that one takes what goes more up and down than to the side.
        Swipe {
            property real sum: 0
            property bool moved: false
            anchors.fill: parent
            sideways: true; takes: by => week.sliding
            onStroked: (by, momentum) => {
                if (momentum) { sum = 0; return }
                const far = moved ? week.columnWidth : 50;
                sum += by;
                if (Math.abs(sum) < far) return;
                week.slideTo(week.first + Math.sign(sum));
                sum -= Math.sign(sum) * far; moved = true;
            }
            onRunningChanged: { sum = 0; moved = false }
            onNotched: by => week.slideTo(week.first + Math.sign(by))
        }
        // The heading, the cards and today's highlight all use the same track.
        // Work in scene coordinates so an Android surface scaled by the host
        // travels exactly as far as the finger. Leave vertical drags to area.
        DragHandler {
            id: pan
            enabled: week.sliding && !week.busy && !area.flickable.draggingVertically
            acceptedDevices: PointerDevice.TouchScreen
            target: null
            yAxis.enabled: false
            property real from: 0
            property real stride: 1
            property real speed: 0
            property double movedAt: 0
            function follow() {
                const distance = centroid.scenePosition.x - centroid.scenePressPosition.x;
                week.offset = week.limitDay(from - distance / stride);
                speed = -centroid.velocity.x / stride;
                movedAt = Date.now();
            }
            onTranslationChanged: if (active) follow()
            onActiveChanged: {
                if (active) {
                    snap.stop();
                    rest.stop();
                    from = week.offset;
                    stride = Math.max(1, frame.mapToItem(null, week.step, 0).x - frame.mapToItem(null, 0, 0).x);
                    follow();
                } else {
                    // A flick can carry on to the next day. A finger held still
                    // before release always lands on the nearest column.
                    const delta = week.offset - from;
                    const flick = enabled && Date.now() - movedAt < 100 && Math.abs(delta) > .1 && delta * speed > 0;
                    const extra = flick ? Math.max(-.85, Math.min(.85, speed * .12)) : 0;
                    week.slideTo(week.offset + extra);
                }
            }
        }
    }
    QtObject { id: week_; readonly property Item it: week }

    component Fold: Press {
        id: fold
        required property string modelData
        required property int index
        readonly property var about: week.beside.find(one => one.key === modelData) || null
        readonly property bool on: visible && modelData === week.open_
        readonly property color front: on ? Theme.accentHi : hot ? Theme.text : Theme.link
        objectName: "schedule-fold-" + modelData
        visible: about !== null
        height: 32; reach: [4, 6, 4, 6]
        implicitWidth: Math.ceil(said.implicitWidth) + 26
        Accessible.name: name.text + "，" + count.text
        Accessible.checkable: true; Accessible.checked: on
        background: Rectangle {
            radius: fold.radius; color: fold.on ? Theme.fade(Theme.accent, fold.hot ? .26 : .17) : fold.hot ? Theme.fillHi : "#14ffffff"
            Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } }
        }
        contentItem: Item {
            Row {
                id: said
                anchors.centerIn: parent
                spacing: 6
                Label { id: name; text: fold.about ? fold.about.name : ""; color: fold.front; font.pixelSize: week.letter; anchors.verticalCenter: parent.verticalCenter }
                Label { id: count; text: fold.about ? fold.about.count : ""; color: Theme.fade(fold.front, .62); font.pixelSize: week.letter - 1; anchors.verticalCenter: parent.verticalCenter }
                Icon { name: "down"; width: 14; height: 14; color: Theme.fade(fold.front, .8); anchors.verticalCenter: parent.verticalCenter; rotation: fold.on ? 180 : 0; Behavior on rotation { NumberAnimation { duration: Theme.time(220, "move"); easing.type: Easing.OutCubic } } }
            }
        }
        onClicked: week.call("scheduleToggle", {beside: modelData}, null)
        Keys.onPressed: event => {
            if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return;
            const way = {[Qt.Key_Left]: "left", [Qt.Key_Right]: "right", [Qt.Key_Up]: "up", [Qt.Key_Down]: "down"}[event.key];
            event.accepted = way ? hostAction(way) : false;
        }
        function hostAction(action) {
            const beside = action === "left" ? lines.itemAt(index - 1) : action === "right" ? lines.itemAt(index + 1) : null;
            if (beside && beside.visible) { beside.forceActiveFocus(Qt.TabFocusReason); return true }
            if (action === "up") return week.toDays();
            if (action === "down") return week.outside.length > 0 && week.toCard(week.below, 0);
            if (action === "select" || action === "enter") { click(); return true }
            return action === "left" || action === "right";
        }
    }

    // ---- Keys ------------------------------------------------------------------------------------
    function spot() { for (let day = 0; day <= below; ++day) { const at = itemsOf(day).findIndex(at => keyOf(entries[at]) === here); if (at >= 0) return [day, at] } return null }
    function topOf(day, at) { return day === below ? shelf.y + cards.rectOf(at).y : at * (cardHeight + cardGap) + (day === today && line && at >= line.at ? lineRoom : 0) + 10 }
    function toCard(day, at) { grid.forceActiveFocus(Qt.TabFocusReason); return goTo(day, at) }
    // To the lines below the days, and back up to the last work of the day one came from.
    function toFolds() { const line = open_ === "later" || !lines.itemAt(0).visible ? lines.itemAt(1) : lines.itemAt(0); if (!line.visible) return false; line.forceActiveFocus(Qt.TabFocusReason); return true }
    property int left_: -1
    function toDays() {
        const day = left_ >= 0 && itemsOf(left_).length ? left_ : days[today] && days[today].items.length ? today : days.findIndex(one => one.items.length);
        return day >= 0 && toCard(day, days[day].items.length - 1);
    }
    function goTo(day, at) {
        const place = itemsOf(day)[at], entry = Object.assign({key: keyOf(entries[place]), at: place}, entries[place]);
        keyed = true;
        if (day < below) { left_ = day; showDay(day) }
        const y = topOf(day, at);
        if (at === 0 && day < below) area.glideTo(0); else area.reveal(y, cardHeight, cardHeight * .7, cardHeight * .7);
        choose(entry);
        return true;
    }
    // false: there is nothing that way in here.
    function move(dx, dy) {
        const from = spot();
        if (!from || !keyed && !inSight(from)) { const day = from ? from[0] : days[today] && days[today].items.length ? today : days.findIndex(one => one.items.length); if (day < 0) return dy > 0 && toFolds(); return goTo(day, from ? from[1] : line && day === today ? Math.min(line.at, days[day].items.length - 1) : 0) }
        if (from[0] === below) { const to = cards.next(from[1], dx, dy); return to >= 0 ? goTo(below, to) : dy < 0 && toFolds() }
        if (dy) { const to = from[1] + dy; return to >= 0 && to < days[from[0]].items.length ? goTo(from[0], to) : dy > 0 && toFolds() }
        for (let day = from[0] + dx; day >= 0 && day < 7; day += dx) if (days[day] && days[day].items.length) return goTo(day, Math.min(from[1], days[day].items.length - 1));
        return false;
    }
    function inSight(where) { const y = topOf(where[0], where[1]); return y + cardHeight > area.contentY && y < area.contentY + area.height }
    function does(what, again) {
        const from = spot(), list = from ? itemsOf(from[0]) : [], entry = from ? Object.assign({at: list[from[1]]}, entries[list[from[1]]]) : null;
        if (what === "home" || what === "end") { const day = from ? from[0] : today; if (day < 0 || !itemsOf(day).length) return false; return goTo(day, what === "home" ? 0 : itemsOf(day).length - 1) }
        if (!entry || !what) return false;
        if (what === "enter") { if (!again) open(entry); return true }
        if (what === "menu") { const card = (from[0] === below ? shelf : columns.itemAt(from[0])).list.itemAt(from[1]); if (card) menu(entry, card, null); return true }
        return false;
    }
}

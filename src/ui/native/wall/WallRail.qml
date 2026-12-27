import QtQuick
import Tigerest.Native
import "../kit"

// The filters at the left of the wall.
FocusScope {
    id: rail
    property var page
    // The groups stay when the library gets newer data, also when there is one more of them.
    ListModel { id: names }
    property var infos: ({})
    readonly property var works: page.works
    onWorksChanged: {
        const list = works.facets || [], all = {};
        for (const one of list) all[one[0]] = {key: one[0], label: one[1], columns: one[2], note: one[3], open: one[4] === 1, shown: one[5], single: one[6] === 1, options: one[7]};
        infos = all;
        list.forEach((one, place) => {
            let at = place;
            while (at < names.count && names.get(at).key !== one[0]) ++at;
            if (at === names.count) names.insert(place, {key: one[0]}); else if (at !== place) names.move(at, place, 1);
        });
        if (names.count > list.length) names.remove(list.length, names.count - list.length);
        fresh();
    }
    // What is new goes to the groups a few at a time, from the top down: all at once cost the first frame of
    // every reordering.
    readonly property var now: page.controls.rail || []
    property int next: 0
    onNowChanged: fresh()
    function fresh() { next = 0; if (page.busy) while (feed()) {} else feeding.start() }
    function feed() {
        const group = groups.itemAt(next++), key = group ? group.key : "";
        if (group && infos[key]) group.take(infos[key], now.find(one => one[0] === key) || null);
        return next < groups.count;
    }
    FrameAnimation { id: feeding; onTriggered: if (!rail.feed() || !rail.feed()) stop() }
    readonly property int active: page.controls.active || 0

    Rectangle { anchors { fill: parent; leftMargin: -Theme.overLeft; bottomMargin: -Theme.overBottom } color: "#24040609" }
    Rectangle { anchors.right: parent.right; width: 1; height: parent.height + Theme.overBottom; color: "#14ffffff" }
    ScrollArea {
        id: area
        anchors.fill: parent; clip: true
        busy: rail.page.busy
        notch: 120
        Item {
            width: area.width; height: list.implicitHeight + 40
            Keys.onPressed: event => rail.page.keyed(event)
            Column {
                id: list
                x: 26; y: 16; width: parent.width - 26 - 18
                spacing: 16
                Press {
                    id: all
                    objectName: "all-filters"
                    width: parent.width; height: 40; radius: Theme.radius.item; give: .98
                    text: "全部筛选"; tip: "在一个窗口里看所有条件"
                    transform: Translate { x: -28 * (1 - rail.page.part(rail.page.dealing, 90, 460)) }
                    background: Rectangle { radius: all.radius; color: all.hot ? "#26ffffff" : "#12ffffff"; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
                    contentItem: Item {
                        Icon { x: 13; width: 17; height: 17; anchors.verticalCenter: parent.verticalCenter; name: "tune"; color: rail.active ? Theme.accent : Theme.tool }
                        Label { x: 40; height: parent.height; text: all.text; weight: Font.DemiBold }
                        Rectangle {
                            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                            width: Math.max(20, many.implicitWidth + 12); height: 20; radius: 10; color: Theme.accent
                            scale: rail.active ? 1 : 0; visible: scale > 0
                            Behavior on scale { NumberAnimation { duration: Theme.time(300, "move"); easing.type: Easing.OutBack } }
                            WallRolling { id: many; anchors.centerIn: parent; text: String(rail.active || 1); color: Theme.ink; weight: Font.Bold; size: 12 }
                        }
                        Icon { visible: !rail.active; anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter } width: 14; height: 14; name: "next"; color: Theme.faint }
                    }
                    onClicked: rail.page.edit("", all)
                }
                Repeater {
                    id: groups
                    model: names
                    WallFacet {
                        required property string key
                        required property int index
                        readonly property real come: rail.page.part(rail.page.dealing, 90 + 42 * Math.min(index + 1, 9), 460)
                        width: list.width
                        page: rail.page
                        Component.onCompleted: info = rail.infos[key]
                        opacity: come
                        transform: Translate { x: Theme.full ? -28 * (1 - come) : 0 }
                    }
                }
            }
        }
    }
}

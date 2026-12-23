import QtQuick
import Tigerest.Native

// The ground of the stage. picture: what the glow takes its colours from; wall: the poster wall's own ground.
GroundArt {
    property string picture
    property bool plain: false
    source: picture
    accent: Theme.accent; accentHi: Theme.accentHi; accentDeep: Theme.accentDeep; accentCool: Theme.cool
    fade: Theme.time(plain ? 1100 : 850)
    wall: plain ? 1 : 0
    Behavior on wall { NumberAnimation { duration: Theme.time(420); easing { type: Easing.BezierSpline; bezierCurve: Theme.dissolve } } }
}

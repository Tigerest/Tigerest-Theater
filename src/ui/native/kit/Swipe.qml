import QtQuick
import Tigerest.Native

// The wheel and the touchpad on a Mac, for one thing that scrolls. It lies under that thing and is as large as what is
// seen of it; what the things above leave alone comes here.
// There neither of Qt's own ways will do. A WheelHandler turns a stroke down, because the system made it, and after the
// first stroke also the notches of a wheel, because mouse and touchpad are one device. A Flickable takes a stroke that
// began elsewhere as soon as it comes under the pointer, and goes on from where its last one began. So where Kit.mac
// is set both are switched off beside this one; everywhere else this one is. A Flickable that the mouse can pull is
// switched on by Kit.pulls: from the press of a button until the wheel or the touchpad is used again.
MouseArea {
    id: swipe
    property bool sideways: false
    property bool eitherNotch: false               // a wheel that is not turned sideways moves it as well
    property var takes: by => true                 // is there somewhere to go? Asked at the beginning of a stroke, and for each notch
    property bool running: false                   // not the timer's own: that one is off for a moment at each restart()
    signal stroked(real by, bool momentum)         // points, towards the end; momentum: the fingers have left (its first event does not say so)
    signal notched(real by)                        // notches, towards the end

    function goesOn() { running = true; rest.restart() }

    function way(point) { return -(sideways ? point.x : point.y) }
    enabled: Kit.mac
    acceptedButtons: Qt.NoButton
    cursorShape: undefined                         // what is under it says which; left out it would be the arrow
    onWheel: event => {
        const phased = event.phase !== Qt.NoScrollPhase;
        // Points without a phase: a mouse whose wheel is made smooth by a program. Each event stands for itself.
        if (phased || Kit.finelyTurned()) {
            const by = way(event.pixelDelta), other = Math.abs(sideways ? event.pixelDelta.y : event.pixelDelta.x);
            const wants = by !== 0 && takes(by) === true;
            event.accepted = phased ? Kit.takesStroke(swipe, sideways, wants) : wants && Math.abs(by) > other;
            if (!event.accepted || by === 0) return;
            goesOn();
            stroked(by, event.phase === Qt.ScrollMomentum);
            return;
        }
        const by = way(event.angleDelta) || (eitherNotch || sideways && event.modifiers & Qt.ShiftModifier ? -(event.angleDelta.x || event.angleDelta.y) : 0);
        event.accepted = by !== 0 && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) && takes(by) === true;
        if (event.accepted) notched(by / 120);
    }
    // Nobody says for certain that it is over: the page may change before the last event.
    Timer { id: rest; interval: 160; onTriggered: swipe.running = false }
}

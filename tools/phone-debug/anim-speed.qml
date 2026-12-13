// Animation speed and frame rate of a Qt 5 app (docs/roadmap-release.md, item 21).
// A rectangle turns 360 degrees in 2000 ms, so 180 degrees a second at the real speed. Every
// second it prints the degrees turned and the frames swapped in that second. Without
// tools/qtubuntu's patch Qt takes the screen for 60 Hz and steps animations 16.67 ms per frame,
// so at 120 Hz it turns about 360 degrees a second and counts half the frames.
//   QT_LOGGING_RULES=qt.scenegraph.general=true qmlscene anim-speed.qml
// (that logging rule makes Qt print "Animation Driver: using vsync: X ms")
import QtQuick 2.12
import QtQuick.Window 2.12

Rectangle {
    id: root
    width: 400; height: 400
    color: "black"
    property real total: 0          // degrees turned, unwrapped
    property real lastAngle: 0
    property real lastTotal: 0
    property int frames: 0

    Rectangle {
        id: box
        anchors.centerIn: parent
        width: 200; height: 200
        color: "orange"
        RotationAnimation on rotation {
            from: 0; to: 360; duration: 2000
            loops: Animation.Infinite
        }
        onRotationChanged: {
            var d = rotation - root.lastAngle;
            if (d < 0) d += 360;
            root.total += d;
            root.lastAngle = rotation;
        }
    }

    Connections {
        target: root.Window.window
        function onFrameSwapped() { root.frames++ }
    }

    Timer {
        interval: 1000; repeat: true; running: true
        onTriggered: {
            console.log("anim-speed: " + (root.total - root.lastTotal).toFixed(1) + " degrees/s, "
                        + root.frames + " frames/s");
            root.lastTotal = root.total;
            root.frames = 0;
        }
    }
}

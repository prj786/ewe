import QtQuick
import qs

// An icon that answers the pointer: something IN it moves — the logo's windows
// part, a letter comes out of its envelope, a key turns — and goes back when the
// pointer leaves. The icon itself keeps its size and its place.
//
// ewe (0.60) hands out such an icon's layers with where each goes
// (Shell.iconParts); an icon without any, an older ewe, or Reduce motion: the
// plain picture and nothing else. The layers are drawn only while they are on
// their way or there — at rest it is always the plain picture.
Item {
    id: li
    property string source: ""
    property int px: width          // the size the picture is drawn for
    property bool live: false       // the pointer is on its button

    readonly property var parts: (!Theme.reduceMotion && li.source !== "" && "iconParts" in Shell) ? Shell.iconParts(li.source) : []
    // loaded the first time the pointer comes, not with the dock
    property bool met: false
    onLiveChanged: if (li.live) li.met = true

    // 0 at rest, 1 under the pointer. A Behavior: leaving half-way turns round
    // where it is
    property real t: (li.live && li.parts.length > 0) ? 1 : 0
    Behavior on t { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.durSlow; easing.type: Theme.easeSlow } }

    Image {
        anchors.fill: parent
        visible: li.t === 0 || li.parts.length === 0
        sourceSize.width: 2 * li.px; sourceSize.height: 2 * li.px; mipmap: true
        source: li.source
    }
    Repeater {
        model: li.met ? li.parts : []
        delegate: Image {
            id: layer
            required property var modelData
            width: li.width; height: li.height
            visible: li.t > 0
            sourceSize.width: 2 * li.px; sourceSize.height: 2 * li.px; mipmap: true
            source: layer.modelData.source
            transform: [
                // what hangs on a turning part swings first, then goes with it
                Rotation { origin.x: layer.modelData.thenX * li.width; origin.y: layer.modelData.thenY * li.height; angle: layer.modelData.then * li.t },
                Rotation { origin.x: layer.modelData.atX * li.width; origin.y: layer.modelData.atY * li.height; angle: layer.modelData.turn * li.t },
                Translate { x: layer.modelData.moveX * li.width * li.t; y: layer.modelData.moveY * li.height * li.t }
            ]
        }
    }
}

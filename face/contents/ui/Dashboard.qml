/*
    Dashboard mode: the traffic map, live and trend charts and the apps using the network, each a System Monitor
    face (loaded with Faces.FaceLoader, as KDE's own Grid face does), in split panes resized by dragging the
    handles between them. A System Monitor page cannot do that itself: a row only has a height mode, and the
    columns of a row always share its width equally.

    Each pane keeps its settings in the page under [Face-...][<group>]; pane sizes are kept as fractions in
    ~/.config/trafficmap-layout.conf.
*/
import QtQuick
import QtQuick.Controls
import QtCore

import org.kde.kirigami as Kirigami
import org.kde.ksysguard.faces as Faces

Item {
    id: root

    property var face                                // the SensorFace this dashboard is shown in

    Settings {
        id: sizes
        location: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/trafficmap-layout.conf"
        property real map: 0.58          // share of the height
        property real charts: 0.2        // share of the height
        property real live: 0.5          // share of the charts row's width
    }

    function remember() {
        if (root.height > 0) {
            sizes.map = mapPane.height / root.height
            sizes.charts = charts.height / root.height
        }
        if (charts.width > 0)
            sizes.live = livePane.width / charts.width
    }

    // A handle you can see and grab: 8 px, a grip line in the middle, lit while hovered or dragged.
    component Grip: Rectangle {
        id: grip
        readonly property bool across: SplitHandle.hovered || SplitHandle.pressed
        readonly property real reach: Kirigami.Units.smallSpacing     // extra grab zone on each side
        implicitWidth: Kirigami.Units.smallSpacing * 2
        implicitHeight: Kirigami.Units.smallSpacing * 2
        containmentMask: Item {
            x: grip.width > grip.height ? 0 : -grip.reach
            y: grip.width > grip.height ? -grip.reach : 0
            width: grip.width + (grip.width > grip.height ? 0 : grip.reach * 2)
            height: grip.height + (grip.width > grip.height ? grip.reach * 2 : 0)
        }
        color: SplitHandle.pressed ? Qt.rgba(Kirigami.Theme.highlightColor.r, Kirigami.Theme.highlightColor.g, Kirigami.Theme.highlightColor.b, 0.35)
             : SplitHandle.hovered ? Qt.rgba(Kirigami.Theme.highlightColor.r, Kirigami.Theme.highlightColor.g, Kirigami.Theme.highlightColor.b, 0.18)
             : "transparent"
        Rectangle {
            anchors.centerIn: parent
            readonly property bool horizontal: parent.width > parent.height
            width: horizontal ? Kirigami.Units.gridUnit * 3 : 2
            height: horizontal ? 2 : Kirigami.Units.gridUnit * 3
            radius: 1
            color: parent.across ? Kirigami.Theme.highlightColor
                                 : Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.35)
        }
    }

    component Pane: Control {
        id: pane
        property string group
        property string faceId
        property var sensors: []
        padding: Kirigami.Units.smallSpacing
        clip: true
        background: Rectangle {
            radius: Kirigami.Units.cornerRadius
            color: Kirigami.Theme.backgroundColor
            border.color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.15)
        }
        Faces.FaceLoader {
            id: loader
            parentController: root.face.controller
            groupName: pane.group
            faceId: pane.faceId
            sensors: pane.sensors
            colors: root.face.controller.sensorColors
            labels: root.face.controller.sensorLabels
            updateRateLimit: root.face.controller.updateRateLimit
        }
        contentItem: loader.controller ? loader.controller.fullRepresentation : null
    }

    SplitView {
        anchors.fill: parent
        orientation: Qt.Vertical
        handle: Grip {}
        onResizingChanged: if (!resizing) root.remember()

        Pane {
            id: mapPane
            SplitView.preferredHeight: root.height * sizes.map
            SplitView.minimumHeight: Kirigami.Units.gridUnit * 8
            group: "Map"
            faceId: "dev.melb.trafficmap"
        }

        SplitView {
            id: charts
            orientation: Qt.Horizontal
            handle: Grip {}
            SplitView.preferredHeight: root.height * sizes.charts
            SplitView.minimumHeight: Kirigami.Units.gridUnit * 5
            onResizingChanged: if (!resizing) root.remember()

            Pane {
                id: livePane
                SplitView.preferredWidth: charts.width * sizes.live
                SplitView.minimumWidth: Kirigami.Units.gridUnit * 10
                group: "Live"
                faceId: "org.kde.ksysguard.linechart"
                sensors: ["network/all/download", "network/all/upload"]
            }
            Pane {
                SplitView.fillWidth: true
                SplitView.minimumWidth: Kirigami.Units.gridUnit * 10
                group: "Trend"
                faceId: "org.kde.ksysguard.linechart"
                sensors: ["network/all/download", "network/all/upload"]
            }
        }

        Pane {
            SplitView.fillHeight: true
            SplitView.minimumHeight: Kirigami.Units.gridUnit * 5
            group: "Apps"
            faceId: "org.kde.ksysguard.processtable"
        }
    }
}

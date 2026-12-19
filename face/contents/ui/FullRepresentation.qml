/*
    Traffic map face. Two modes ("dashboard" setting):
      off  the map and the busiest countries (TrafficMap.qml), for any System Monitor page or widget;
      on   the whole Network dashboard (Dashboard.qml): the map, live and trend charts and the apps using the
           network, in panes resized by dragging the handles between them.
*/
import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.ksysguard.faces as Faces

Faces.SensorFace {
    id: root

    readonly property var config: controller ? controller.faceConfiguration : null
    readonly property bool dashboard: !!(config && config.dashboard)

    Layout.minimumWidth: Kirigami.Units.gridUnit * 24
    Layout.minimumHeight: Kirigami.Units.gridUnit * (dashboard ? 20 : 8)
    Layout.preferredHeight: Kirigami.Units.gridUnit * 22

    // The face is passed while the item is created, so its panes connect to System Monitor straight away.
    contentItem: Loader {
        id: loader
        function load() { setSource(root.dashboard ? "Dashboard.qml" : "TrafficMap.qml", { face: root }) }
        Component.onCompleted: load()
    }
    onDashboardChanged: loader.load()
}

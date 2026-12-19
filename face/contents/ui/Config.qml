import QtQuick
import QtQuick.Controls as Controls
import org.kde.kirigami as Kirigami

Kirigami.FormLayout {
    property alias cfg_dashboard: dashboard.checked
    property string cfg_source
    property alias cfg_collectorUrl: url.text
    property alias cfg_listLength: length.value

    Controls.CheckBox {
        id: dashboard
        Kirigami.FormData.label: "Layout:"
        text: "Whole network dashboard (map, charts and apps, resizable)"
    }
    Controls.ComboBox {
        Kirigami.FormData.label: "Data:"
        textRole: "text"
        valueRole: "value"
        model: [
            { text: "Collector if installed, otherwise ss", value: "auto" },
            { text: "Collector only (includes UDP)", value: "collector" },
            { text: "ss only (TCP, no setup)", value: "ss" }
        ]
        Component.onCompleted: currentIndex = Math.max(0, indexOfValue(cfg_source))
        onActivated: cfg_source = currentValue
    }
    Controls.TextField { id: url; Kirigami.FormData.label: "Collector address:" }
    Controls.SpinBox { id: length; from: 3; to: 30; Kirigami.FormData.label: "Countries listed:" }
}

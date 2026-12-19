import QtQuick
import QtQuick.Controls
import org.kde.kirigami as Kirigami
import org.kde.ksysguard.faces as Faces

Faces.CompactSensorFace {
    id: root
    contentItem: Label {
        text: "Traffic map"
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }
}

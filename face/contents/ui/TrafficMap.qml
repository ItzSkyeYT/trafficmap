/*
    Traffic map: where this computer's traffic goes, per country, receiving and sending.

    Two ways to get the data, tried in this order ("source" setting, default auto):
      1. the optional trafficmap collector at 127.0.0.1:7356 (root, kernel connection tracking): everything,
         UDP included. Install it from the project's GitHub page; nothing else needs it.
      2. `ss`, which any user can run: every TCP connection with its byte counters. UDP traffic (QUIC, calls,
         games) is then shown as one figure, not split by country.
    Data is only read while the map is on screen.

    Map: Natural Earth 1:110m countries (public domain). Countries: IP Geolocation by DB-IP (CC BY 4.0).
*/
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Window
import QtQuick.Controls as QQC2

import org.kde.kirigami as Kirigami
import org.kde.ksysguard.sensors as Sensors
import org.kde.plasma.plasma5support as P5Support

import "World.js" as World
import "Net.js" as Net

Item {
    id: root

    property var face                                // the SensorFace this map is shown in

    readonly property color rxColor: "#3daee9"     // receiving: Breeze blue, as on the Network page's charts
    readonly property color txColor: "#f67400"     // sending: Breeze orange
    readonly property var config: face && face.controller ? face.controller.faceConfiguration : null
    readonly property string url: (config && config.collectorUrl) || "http://127.0.0.1:7356/flows"
    readonly property string source: (config && config.source) || "auto"    // auto, collector or ss
    readonly property int listLength: (config && config.listLength) || 10

    property var flows: null
    property string problem: ""
    property real clock: 0                          // seconds, drives the moving dots

    // On screen: this page shown and the window not minimised. Only then is the collector asked anything.
    readonly property bool onScreen: root.visible && root.Window.window !== null && root.Window.window.visible
                                     && root.Window.window.visibility !== Window.Minimized

    property var sampler: new Net.Sampler()
    property string home: ""                         // country code from the time zone
    property real collectorRetry: 0                  // auto: when to ask the collector again after it failed

    // The machine's total traffic, to show how much the TCP counters do not cover (UDP).
    Sensors.Sensor { id: totalDown; sensorId: "network/all/download"; updateRateLimit: 1000 }
    Sensors.Sensor { id: totalUp; sensorId: "network/all/upload"; updateRateLimit: 1000 }

    P5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: (sourceName, data) => {
            disconnectSource(sourceName)
            if (sourceName === Net.HOME_COMMAND)
                root.home = (data["stdout"] || "").trim()
            else
                root.useSs(data["stdout"] || "", data["exit code"])
        }
    }
    Component.onCompleted: exec.connectSource(Net.HOME_COMMAND)

    function localeCountry() {
        const parts = Qt.locale().name.split("_")
        return parts.length > 1 ? parts[1] : ""
    }
    function named(list) {
        for (const c of list)
            if (!c.name)
                c.name = c.cc === "??" ? "Unknown" : (World.labels[c.cc] ? World.labels[c.cc][2] : c.cc)
        return list
    }

    // Demo data, for screenshots: made-up traffic to a few countries (setting "demo", not in the settings page).
    function demoFlows() {
        const t = Date.now() / 1000, wave = x => 0.55 + 0.45 * Math.sin(t / 3 + x)
        const rows = [["US", 2.1e6, 1.4e5, 21], ["DE", 6.4e5, 9e4, 9], ["NL", 3.1e5, 2.2e5, 6], ["GB", 1.6e5, 3e4, 4],
                      ["JP", 8e4, 1.1e4, 2], ["BR", 4.2e4, 6e3, 1], ["SG", 2.5e4, 4e3, 1], ["AU", 9e3, 2e3, 1]]
        const countries = rows.map(([cc, rx, tx, n], i) => ({ cc: cc, rx_bps: rx * wave(i), tx_bps: tx * wave(i + 1),
                                                             rx: rx * 140, tx: tx * 140, connections: n }))
        const down = countries.reduce((a, c) => a + c.rx_bps, 0), up = countries.reduce((a, c) => a + c.tx_bps, 0)
        return { source: "demo", home: { cc: "FR" }, countries: named(countries),
                 local: { rx_bps: 4.2e4, tx_bps: 1.5e4 }, unplaced: { rx_bps: 3.1e5, tx_bps: 2.4e4 },
                 total: { rx_bps: down + 3.5e5, tx_bps: up + 3.9e4 } }
    }

    function tick() {
        if (config && config.demo) {
            root.flows = demoFlows()
            return
        }
        if (root.source === "ss" || (root.source === "auto" && Date.now() < root.collectorRetry))
            exec.connectSource(Net.COMMAND)
        else
            root.fetchCollector()
    }

    function fetchCollector() {
        const x = new XMLHttpRequest()
        x.onreadystatechange = function () {
            if (x.readyState !== XMLHttpRequest.DONE)
                return
            let flows = null
            if (x.status === 200) {
                try { flows = JSON.parse(x.responseText) } catch (e) { flows = null }
            }
            if (flows && flows.countries) {
                flows.source = "collector"
                named(flows.countries)
                root.flows = flows
                root.problem = ""
            } else if (root.source === "auto") {
                root.collectorRetry = Date.now() + 60000    // use ss, and look for the collector again in a minute
                exec.connectSource(Net.COMMAND)
            } else {
                root.problem = "No traffic collector answering at " + root.url + "."
            }
        }
        x.open("GET", root.url)
        x.send()
    }

    function useSs(stdout, exitCode) {
        if (!stdout.trim() && exitCode !== 0) {
            root.problem = "Could not list connections with ss (part of iproute2)."
            return
        }
        const f = root.sampler.sample(stdout, Date.now(), root.home || root.localeCountry())
        const down = Number(totalDown.value) || 0, up = Number(totalUp.value) || 0
        f.total = { rx_bps: Math.max(down, f.counted.rx_bps), tx_bps: Math.max(up, f.counted.tx_bps) }
        f.unplaced = { rx_bps: Math.max(0, down - f.counted.rx_bps), tx_bps: Math.max(0, up - f.counted.tx_bps) }
        named(f.countries)
        root.flows = f
        root.problem = ""
    }

    Timer {
        interval: 2000; repeat: true; triggeredOnStart: true
        running: root.onScreen
        onTriggered: root.tick()
    }
    Timer {
        interval: 33; repeat: true
        running: root.onScreen && root.flows !== null
        onTriggered: { root.clock += interval / 1000; arcs.requestPaint() }
    }

    function human(bytes, perSecond) {
        const units = ["B", "kB", "MB", "GB", "TB"]
        let v = bytes, i = 0
        while (v >= 1000 && i < units.length - 1) { v /= 1000; i++ }
        return (i === 0 ? Math.round(v) : v.toFixed(v < 10 ? 1 : 0)) + " " + units[i] + (perSecond ? "/s" : "")
    }
    function strength(bps) {                         // 0..1, logarithmic: 1 kB/s is visible, 10 MB/s is full
        return bps > 0 ? Math.min(1, Math.log(1 + bps / 1000) / Math.log(10001)) : 0
    }
    function rgba(c, a) {
        return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + a + ")"
    }
    function placed(cc) {                            // has a point on the map (not every country code does)
        return !!World.labels[cc] && World.labels[cc][0] !== null
    }
    function homeCode() {
        const cc = root.flows && root.flows.home ? root.flows.home.cc : ""
        return root.placed(cc) ? cc : (root.placed(root.localeCountry()) ? root.localeCountry() : "")
    }
    function countryFill(cc) {
        const t = Kirigami.Theme.textColor
        if (cc === root.homeCode())
            return Qt.rgba(Kirigami.Theme.highlightColor.r, Kirigami.Theme.highlightColor.g, Kirigami.Theme.highlightColor.b, 0.35)
        if (root.flows) {
            for (const c of root.flows.countries) {
                if (c.cc === cc) {
                    const s = Math.max(0.15, root.strength(c.rx_bps + c.tx_bps))
                    return Qt.rgba(root.rxColor.r, root.rxColor.g, root.rxColor.b, 0.12 + 0.33 * s)
                }
            }
        }
        return Qt.rgba(t.r, t.g, t.b, 0.07)
    }

    function paintArcs(ctx, k) {
        ctx.reset()
        if (!root.flows || !root.homeCode())
            return
        const home = World.labels[root.homeCode()]
        const hx = home[0] * k, hy = home[1] * k
        const fontPx = Math.max(10, Math.round(Kirigami.Theme.smallFont.pointSize * 1.35))
        ctx.font = fontPx + "px sans-serif"
        const busy = root.flows.countries.filter(c => root.placed(c.cc) && c.cc !== root.homeCode())

        busy.forEach((c, rank) => {
            const p = World.labels[c.cc]
            const x = p[0] * k, y = p[1] * k
            const dx = x - hx, dy = y - hy
            const dist = Math.sqrt(dx * dx + dy * dy) || 1
            let nx = -dy / dist, ny = dx / dist
            if (ny > 0) { nx = -nx; ny = -ny }        // arcs bulge upwards on the map
            const lanes = [[c.rx_bps, root.rxColor, 0.30, true], [c.tx_bps, root.txColor, 0.18, false]]
            for (const [bps, color, bulge, incoming] of lanes) {
                const s = root.strength(bps)
                const cx = (hx + x) / 2 + nx * dist * bulge, cy = (hy + y) / 2 + ny * dist * bulge
                const width = 1 + 4 * s
                ctx.lineWidth = width
                ctx.strokeStyle = root.rgba(color, bps > 0 ? 0.35 + 0.5 * s : 0.12)
                ctx.beginPath()
                ctx.moveTo(hx, hy)
                ctx.quadraticCurveTo(cx, cy, x, y)
                ctx.stroke()
                if (bps <= 0)
                    continue
                const dots = 3, speed = 0.12 + 0.35 * s   // trips per second
                ctx.fillStyle = root.rgba(color, 0.95)
                for (let i = 0; i < dots; i++) {
                    const u = (root.clock * speed + i / dots) % 1
                    const t = incoming ? 1 - u : u          // receiving: dots travel home; sending: away
                    const a = (1 - t) * (1 - t), b = 2 * (1 - t) * t, d = t * t
                    ctx.beginPath()
                    ctx.arc(a * hx + b * cx + d * x, a * hy + b * cy + d * y, 1.2 + width * 0.7, 0, 2 * Math.PI)
                    ctx.fill()
                }
            }
            ctx.fillStyle = root.rgba(Kirigami.Theme.textColor, 0.9)
            ctx.beginPath()
            ctx.arc(x, y, 2.5, 0, 2 * Math.PI)
            ctx.fill()
            if (rank < 6 && c.rx_bps + c.tx_bps > 0)
                ctx.fillText(c.name, x + 5, y - 5)
        })

        // home: a dot with a slow ring, bigger while traffic stays inside the country
        const pulse = (root.clock * 0.6) % 1
        ctx.strokeStyle = root.rgba(Kirigami.Theme.highlightColor, 1 - pulse)
        ctx.lineWidth = 1.5
        ctx.beginPath()
        ctx.arc(hx, hy, 4 + 14 * pulse, 0, 2 * Math.PI)
        ctx.stroke()
        ctx.fillStyle = root.rgba(Kirigami.Theme.highlightColor, 1)
        ctx.beginPath()
        ctx.arc(hx, hy, 4, 0, 2 * Math.PI)
        ctx.fill()
    }

    RowLayout {
        anchors.fill: parent
        spacing: Kirigami.Units.largeSpacing

        Item {
            id: mapBox
            Layout.fillWidth: true
            Layout.fillHeight: true

            Item {
                id: map
                readonly property real k: Math.max(0.01, Math.min(mapBox.width / World.width, mapBox.height / World.height))
                width: World.width * k
                height: World.height * k
                anchors.centerIn: parent

                Item {
                    width: World.width
                    height: World.height
                    transform: Scale { xScale: map.k; yScale: map.k }

                    Repeater {
                        model: Object.keys(World.paths)
                        delegate: Shape {
                            required property string modelData
                            anchors.fill: parent
                            ShapePath {
                                strokeWidth: 0.8 / map.k
                                strokeColor: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.22)
                                fillColor: root.countryFill(modelData)
                                PathSvg { path: World.paths[modelData] }
                            }
                        }
                    }
                }

                Canvas {
                    id: arcs
                    anchors.fill: parent
                    renderTarget: Canvas.FramebufferObject
                    onPaint: root.paintArcs(getContext("2d"), map.k)
                }
            }

            QQC2.Label {
                anchors.centerIn: parent
                width: parent.width * 0.8
                visible: root.problem.length > 0 || root.flows === null
                text: root.problem || "Reading connections…"
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                color: Kirigami.Theme.disabledTextColor
            }
        }

        ColumnLayout {
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16
            Layout.maximumWidth: Kirigami.Units.gridUnit * 18
            Layout.fillHeight: true
            spacing: Kirigami.Units.smallSpacing

            Kirigami.Heading {
                level: 4
                text: root.flows ? "Right now" : ""
            }
            RowLayout {
                visible: root.flows !== null
                spacing: Kirigami.Units.largeSpacing
                QQC2.Label { text: "↓ " + root.human(root.flows ? root.flows.total.rx_bps : 0, true); color: root.rxColor; font.bold: true }
                QQC2.Label { text: "↑ " + root.human(root.flows ? root.flows.total.tx_bps : 0, true); color: root.txColor; font.bold: true }
            }
            Kirigami.Separator { Layout.fillWidth: true; visible: root.flows !== null }
            QQC2.Label {
                visible: root.flows !== null
                text: "Busiest countries · small print: totals since this page opened"
                font: Kirigami.Theme.smallFont
                color: Kirigami.Theme.disabledTextColor
            }

            // A list rather than a stack of rows, so the panel can be made small: it shows the countries
            // that fit and scrolls for the rest, instead of forcing the whole face to stay tall.
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: Kirigami.Units.gridUnit * 2
                clip: true
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                spacing: Kirigami.Units.smallSpacing
                model: root.flows ? root.flows.countries.slice(0, root.listLength) : []
                QQC2.ScrollBar.vertical: QQC2.ScrollBar { id: countryScroll; policy: QQC2.ScrollBar.AsNeeded }
                delegate: RowLayout {
                    required property var modelData
                    width: ListView.view.width - (countryScroll.visible ? countryScroll.width + Kirigami.Units.smallSpacing : 0)
                    spacing: Kirigami.Units.smallSpacing

                    Rectangle {
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 1.8
                        Layout.preferredHeight: Kirigami.Units.gridUnit * 1.1
                        radius: Kirigami.Units.cornerRadius
                        color: Qt.rgba(root.rxColor.r, root.rxColor.g, root.rxColor.b,
                                       0.15 + 0.5 * root.strength(modelData.rx_bps + modelData.tx_bps))
                        QQC2.Label {
                            anchors.centerIn: parent
                            text: modelData.cc === "??" ? "?" : modelData.cc
                            font: Kirigami.Theme.smallFont
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        QQC2.Label {
                            Layout.fillWidth: true
                            text: modelData.name
                            elide: Text.ElideRight
                        }
                        QQC2.Label {
                            Layout.fillWidth: true
                            text: "↓ " + root.human(modelData.rx, false) + "  ↑ " + root.human(modelData.tx, false)
                                  + "  · " + modelData.connections + " conn."
                            font: Kirigami.Theme.smallFont
                            color: Kirigami.Theme.disabledTextColor
                            elide: Text.ElideRight
                        }
                    }
                    ColumnLayout {
                        spacing: 0
                        QQC2.Label { Layout.alignment: Qt.AlignRight; text: "↓ " + root.human(modelData.rx_bps, true); color: root.rxColor }
                        QQC2.Label { Layout.alignment: Qt.AlignRight; text: "↑ " + root.human(modelData.tx_bps, true); color: root.txColor }
                    }
                }
            }

            Kirigami.Separator { Layout.fillWidth: true; visible: root.flows !== null }
            QQC2.Label {
                Layout.fillWidth: true
                visible: root.flows !== null
                text: !root.flows ? ""
                      : "Not on the map: local network  ↓ " + root.human(root.flows.local.rx_bps, true)
                        + "  ↑ " + root.human(root.flows.local.tx_bps, true)
                        + (root.flows.unplaced ? "\nUDP (video, calls, QUIC), not split by country  ↓ "
                           + root.human(root.flows.unplaced.rx_bps, true) + "  ↑ " + root.human(root.flows.unplaced.tx_bps, true) : "")
                font: Kirigami.Theme.smallFont
                color: Kirigami.Theme.disabledTextColor
                wrapMode: Text.WordWrap
            }
        }
    }
}

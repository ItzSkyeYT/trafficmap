// Run: QT_QPA_PLATFORM=offscreen qml6 tests/test_net.qml   (exit code 0 and "net test ok" when it passes)
import QtQuick
import "../face/contents/ui/Net.js" as Net

Item {
    function sample(github, cloudfront, google, ssh) {
        let s = "0      0      10.0.0.2:50000      140.82.121.6:443\n"
              + "\t cubic wscale:7,7 rto:204 bytes_sent:" + github[1] + " bytes_acked:" + github[1] + " bytes_received:" + github[0] + "\n"
              + "0      0      [2a01:e0a:bc6:81b0::2]:50002      [2600:9000:262b:800::1]:443\n"
              + "\t bytes_acked:" + cloudfront[1] + " bytes_received:" + cloudfront[0] + "\n"
              + "0      0      10.0.0.2:50001      10.0.0.7:22\n"
              + "\t bytes_acked:" + ssh[1] + " bytes_received:" + ssh[0] + "\n"
              + "0      0      127.0.0.1:1      127.0.0.1:2\n"
              + "\t bytes_acked:99999 bytes_received:99999\n"
        if (google)
            s += "0      0      10.0.0.2:50003      8.8.8.8:443\n\t bytes_acked:" + google[1] + " bytes_received:" + google[0] + "\n"
        return s + "@@UDP@@\n"
                 + "0      0      10.0.0.2:40000      [2a06:98c1:52::3]:443\n"
                 + "0      0      10.0.0.2%wlan0:68      10.0.0.1:67\n"
    }

    Component.onCompleted: {
        const fails = []
        function eq(what, got, want) { if (got !== want) fails.push(what + ": got " + got + ", want " + want) }

        eq("GitHub", Net.classify("140.82.121.6"), "GB")
        eq("Google DNS", Net.classify("8.8.8.8"), "US")
        eq("French ISP over IPv6", Net.classify("2a01:e0a:bc6:81b0::1"), "FR")
        eq("IPv4-mapped IPv6", Net.classify("::ffff:8.8.8.8"), "US")
        eq("LAN", Net.classify("192.168.1.20"), "local")
        eq("Tailscale IPv4", Net.classify("100.101.1.2"), "local")
        eq("Tailscale IPv6", Net.classify("fd7a:115c:a1e0::1"), "local")
        eq("link-local", Net.classify("fe80::1"), "local")
        eq("loopback 6", Net.classify("::1"), "loopback")
        eq("loopback 4", Net.classify("127.0.0.1"), "loopback")
        eq("endpoint parsing", Net.host("[2a01::1%wlan0]:443"), "2a01::1")

        const s = new Net.Sampler()
        const first = s.sample(sample([5000, 1000], [20, 10], null, [200, 300]), 1000, "FR")
        eq("first sample only sets the starting point", first.ready, false)
        const f = s.sample(sample([9000, 1500], [20, 10], [400, 100], [1200, 300]), 3000, "FR")
        const by = {}
        for (const c of f.countries) by[c.cc] = c
        eq("UK receive rate", by.GB.rx_bps, 2000)          // (9000 - 5000) bytes over 2 s
        eq("UK send rate", by.GB.tx_bps, 250)
        eq("UK connections, TCP and UDP", by.GB.connections, 2)
        eq("new socket counted in full", by.US.rx_bps, 200)  // 400 bytes, opened during the interval
        eq("US connections", by.US.connections, 2)
        eq("local receive rate", f.local.rx_bps, 500)
        eq("loopback left out", f.counted.rx_bps, 2700)
        eq("busiest first", f.countries[0].cc, "GB")
        eq("totals since the start", by.GB.rx, 4000)

        if (fails.length) {
            for (const m of fails) console.log("FAIL", m)
            Qt.exit(1)
        } else {
            console.log("net test ok")
            Qt.exit(0)
        }
    }
}

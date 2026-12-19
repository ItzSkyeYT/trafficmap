.pragma library
.import "Geo.js" as Geo

/*
    Traffic per country without root, from `ss`:
      ss -tinH state established   every TCP connection with its byte counters (bytes_received, bytes_acked)
      ss -unH                      connected UDP sockets: their peers, but no byte counters
    The kernel gives any user these for every socket, so nothing has to be installed. UDP volume (QUIC, calls,
    games) cannot be split by country this way; the face shows it as one "not placed" figure, which is the
    machine's total traffic minus the TCP counted here.
*/

var COMMAND = "ss -tinH state established; echo @@UDP@@; ss -unH";
// The country of this computer, from its time zone; empty when it cannot be worked out.
var HOME_COMMAND = "tz=$(readlink -f /etc/localtime); tz=${tz#*zoneinfo/}; tz=${tz#posix/}; tz=${tz#right/}; "
                 + "awk -F'\\t' -v z=\"$tz\" '$1 !~ /^#/ && $3 == z {print $1; exit}' /usr/share/zoneinfo/zone.tab";

// ---- country lookup -------------------------------------------------------------------------------------

var tables = null;

var B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

function base64(text) {                                    // -> Uint8Array (Qt.atob does not return raw bytes)
    var value = new Uint8Array(128), i, j = 0;
    for (i = 0; i < 64; i++) value[B64.charCodeAt(i)] = i;
    var pad = text.charAt(text.length - 1) === "=" ? (text.charAt(text.length - 2) === "=" ? 2 : 1) : 0;
    var out = new Uint8Array(text.length / 4 * 3 - pad);
    for (i = 0; i < text.length; i += 4) {
        var n = (value[text.charCodeAt(i)] << 18) | (value[text.charCodeAt(i + 1)] << 12)
              | (value[text.charCodeAt(i + 2)] << 6) | value[text.charCodeAt(i + 3)];
        out[j++] = (n >> 16) & 255;
        if (j < out.length) out[j++] = (n >> 8) & 255;
        if (j < out.length) out[j++] = n & 255;
    }
    return out;
}

function decode(packed) {
    var bytes = base64(packed), n = 0, i, starts, codes, prev = 0, k = 0;
    for (i = 0; i < bytes.length; i++)                    // count entries: a varint ends where the top bit is 0,
        if (!(bytes[i] & 0x80)) { n++; i++; }             // then one country byte follows
    starts = new Float64Array(n);
    codes = new Uint8Array(n);
    i = 0;
    while (i < bytes.length) {
        var v = 0, mul = 1, b;
        do { b = bytes[i++]; v += (b & 0x7f) * mul; mul *= 128; } while (b & 0x80);
        prev += v;
        starts[k] = prev;
        codes[k++] = bytes[i++];
    }
    return { starts: starts, codes: codes };
}

function lookup(table, key) {
    var lo = 0, hi = table.starts.length - 1, found = -1;
    while (lo <= hi) {
        var mid = (lo + hi) >> 1;
        if (table.starts[mid] <= key) { found = mid; lo = mid + 1; } else hi = mid - 1;
    }
    if (found < 0) return "";
    var cc = Geo.codes[table.codes[found]];
    return cc === "ZZ" ? "" : cc;
}

// ---- addresses ------------------------------------------------------------------------------------------

function v4parts(ip) {
    var p = ip.split(".");
    if (p.length !== 4) return null;
    for (var i = 0; i < 4; i++) { p[i] = parseInt(p[i], 10); if (!(p[i] >= 0 && p[i] <= 255)) return null; }
    return p;
}

function v6groups(ip) {                                    // eight numbers, or null
    var tail = [], parts, head, rest, i;
    if (ip.indexOf(".") >= 0) {                            // ends in a dotted IPv4 (::ffff:1.2.3.4)
        var last = ip.lastIndexOf(":"), v4 = v4parts(ip.slice(last + 1));
        if (!v4) return null;
        tail = [v4[0] * 256 + v4[1], v4[2] * 256 + v4[3]];
        ip = ip.slice(0, last) + (ip.charAt(last - 1) === ":" ? ":" : "");
    }
    parts = ip.split("::");
    if (parts.length > 2) return null;
    head = parts[0] ? parts[0].split(":") : [];
    rest = parts.length === 2 && parts[1] ? parts[1].split(":") : [];
    var fill = 8 - tail.length - head.length - rest.length;
    if (parts.length === 1 && fill !== 0) return null;
    var g = [];
    for (i = 0; i < head.length; i++) g.push(parseInt(head[i], 16));
    for (i = 0; i < fill; i++) g.push(0);
    for (i = 0; i < rest.length; i++) g.push(parseInt(rest[i], 16));
    g = g.concat(tail);
    for (i = 0; i < 8; i++) if (!(g[i] >= 0 && g[i] <= 0xffff)) return null;
    return g;
}

// "local" (this machine's network, VPNs, containers), "loopback", a country code, or "" for unknown.
function classify(ip) {
    var p = v4parts(ip);
    if (!p) {
        var g = v6groups(ip);
        if (!g) return "";
        if (g[0] === 0 && g[1] === 0 && g[2] === 0 && g[3] === 0 && g[4] === 0 && g[5] === 0xffff)
            return classify((g[6] >> 8) + "." + (g[6] & 255) + "." + (g[7] >> 8) + "." + (g[7] & 255));
        if (g.slice(0, 7).every(function (x) { return x === 0; }) && g[7] <= 1) return "loopback";
        if ((g[0] & 0xffc0) === 0xfe80 || (g[0] & 0xfe00) === 0xfc00 || (g[0] & 0xff00) === 0xff00) return "local";
        if (!tables) tables = { v4: decode(Geo.v4), v6: decode(Geo.v6) };
        return lookup(tables.v6, g[0] * 4294967296 + g[1] * 65536 + g[2]);
    }
    if (p[0] === 127) return "loopback";
    if (p[0] === 10 || p[0] === 0 || p[0] >= 224 || (p[0] === 172 && p[1] >= 16 && p[1] < 32)
        || (p[0] === 192 && p[1] === 168) || (p[0] === 169 && p[1] === 254)
        || (p[0] === 100 && p[1] >= 64 && p[1] < 128))     // 100.64/10: carrier NAT, Tailscale
        return "local";
    if (!tables) tables = { v4: decode(Geo.v4), v6: decode(Geo.v6) };
    return lookup(tables.v4, p[0] * 65536 + p[1] * 256 + p[2]);
}

function host(endpoint) {                                  // "[2a01::1%wlan0]:443" or "1.2.3.4:443" -> address
    var a = endpoint.slice(0, endpoint.lastIndexOf(":"));
    if (a.charAt(0) === "[") a = a.slice(1, -1);
    var pct = a.indexOf("%");
    return pct >= 0 ? a.slice(0, pct) : a;
}

// ---- sampling -------------------------------------------------------------------------------------------

function Sampler() {
    this.previous = null;    // socket -> {rx, tx} at the last sample
    this.lastTime = 0;
    this.totals = {};        // cc -> {rx, tx} since the first sample
}

// stdout of COMMAND -> the same shape the collector sends, minus `total` and `unplaced`, which need the
// machine's total traffic and are filled in by the face.
Sampler.prototype.sample = function (stdout, nowMs, home) {
    var halves = stdout.split("@@UDP@@"), tcp = (halves[0] || "").split("\n"), udp = (halves[1] || "").split("\n");
    var seen = {}, countries = {}, local = { rx: 0, tx: 0 }, counted = { rx: 0, tx: 0 };
    var first = this.previous === null, dt = first ? 0 : Math.max(0.2, (nowMs - this.lastTime) / 1000);
    var current = null, i, cols, m;

    function country(cc) {
        if (!countries[cc]) countries[cc] = { cc: cc, rx: 0, tx: 0, connections: 0 };
        return countries[cc];
    }
    var self = this;
    function finish(sock) {
        if (!sock) return;
        var rx = sock.rx, tx = sock.tx, before = first ? null : self.previous[sock.key];
        seen[sock.key] = { rx: rx, tx: tx };
        // A socket seen for the first time opened during this interval, so all of its bytes are new
        // (except on the very first sample, which only sets the starting point).
        var drx = first ? 0 : (before && rx >= before.rx ? rx - before.rx : rx);
        var dtx = first ? 0 : (before && tx >= before.tx ? tx - before.tx : tx);
        if (sock.kind === "loopback") return;
        counted.rx += drx; counted.tx += dtx;
        if (sock.kind === "local") { local.rx += drx; local.tx += dtx; return; }
        var c = country(sock.kind || "??");
        c.rx += drx; c.tx += dtx; c.connections++;
    }

    for (i = 0; i < tcp.length; i++) {
        var line = tcp[i];
        if (!line.trim()) continue;
        if (/^\s/.test(line)) {                            // the info line of the socket above
            if (!current) continue;
            m = /bytes_received:(\d+)/.exec(line); if (m) current.rx = Number(m[1]);
            m = /bytes_acked:(\d+)/.exec(line) || /bytes_sent:(\d+)/.exec(line); if (m) current.tx = Number(m[1]);
            continue;
        }
        finish(current);
        cols = line.trim().split(/\s+/);
        if (cols.length < 4) { current = null; continue; }
        current = { key: cols[2] + ">" + cols[3], kind: classify(host(cols[3])), rx: 0, tx: 0 };
    }
    finish(current);

    for (i = 0; i < udp.length; i++) {                     // peers only: counted as connections
        cols = udp[i].trim().split(/\s+/);
        if (cols.length < 4 || cols[3].indexOf("*") >= 0) continue;
        var kind = classify(host(cols[3]));
        if (kind && kind !== "local" && kind !== "loopback") country(kind).connections++;
        else if (!kind) country("??").connections++;
    }

    var list = [], cc;
    for (cc in countries) {
        var c = countries[cc], t = this.totals[cc] || (this.totals[cc] = { rx: 0, tx: 0 });
        t.rx += c.rx; t.tx += c.tx;
        list.push({ cc: cc, rx_bps: dt ? c.rx / dt : 0, tx_bps: dt ? c.tx / dt : 0,
                    rx: t.rx, tx: t.tx, connections: c.connections });
    }
    for (cc in this.totals)                                // countries with no open connection now
        if (!countries[cc] && this.totals[cc].rx + this.totals[cc].tx > 0)
            list.push({ cc: cc, rx_bps: 0, tx_bps: 0, rx: this.totals[cc].rx, tx: this.totals[cc].tx, connections: 0 });
    list.sort(function (a, b) {
        return (b.rx_bps + b.tx_bps) - (a.rx_bps + a.tx_bps) || (b.rx + b.tx) - (a.rx + a.tx) || b.connections - a.connections;
    });

    this.previous = seen;
    this.lastTime = nowMs;
    return {
        source: "ss",
        home: { cc: home },
        countries: list,
        local: { rx_bps: dt ? local.rx / dt : 0, tx_bps: dt ? local.tx / dt : 0 },
        counted: { rx_bps: dt ? counted.rx / dt : 0, tx_bps: dt ? counted.tx / dt : 0 },
        ready: !first
    };
};

#!/usr/bin/env python3
"""Traffic map collector: how much this computer sends to and receives from each country, right now.

Started by systemd on the first request to 127.0.0.1:7356 (trafficmap.socket) and gone again after
IDLE_EXIT seconds without one, so it runs only while System Monitor's Network page is open.

Where the numbers come from: the kernel's connection tracker (/proc/net/nf_conntrack, root only), which
the firewall keeps anyway, with its byte counting switched on (net.netfilter.nf_conntrack_acct=1, set by
the service before this starts). Every tracked connection then carries bytes in each direction, TCP and
UDP alike. The remote address of each connection is looked up in the offline GeoIP country database
(geoiplookup, /usr/share/GeoIP): nothing leaves the machine.

GET /flows returns JSON:
  {"time", "home": {"cc", "name"}, "interval",
   "countries": [{"cc", "name", "rx_bps", "tx_bps", "rx", "tx", "connections"}],   busiest first
   "local": {...same fields...},       private, LAN, Tailscale and container traffic, not on the map
   "total": {"rx_bps", "tx_bps", "rx", "tx"}}
rx/tx are bytes since this collector started (since the page was opened); *_bps are bytes per second.
"""
import ipaddress, json, os, re, socket, subprocess, sys, time
from http.server import BaseHTTPRequestHandler, HTTPServer

PORT = 7356
IDLE_EXIT = 30            # seconds without a request before the collector exits
MIN_SAMPLE = 1.0          # never read the connection table more often than this
CONNTRACK = os.environ.get('TRAFFICMAP_CONNTRACK', '/proc/net/nf_conntrack')   # overridable for tests
FIELD = re.compile(r'(src|dst|sport|dport|packets|bytes)=(\S+)')


# ---------------------------------------------------------------- where is home

def home_country():
    """The country of the system timezone (Europe/Paris -> FR), from zone.tab. No network lookup."""
    try:
        tz = os.path.realpath('/etc/localtime').split('/zoneinfo/', 1)[1]
    except IndexError:
        return {'cc': '??', 'name': 'Unknown'}
    for tab in ('/usr/share/zoneinfo/zone.tab', '/usr/share/zoneinfo/zone1970.tab'):
        try:
            for line in open(tab, encoding='utf-8'):
                parts = line.split('\t')
                if len(parts) >= 3 and parts[2].strip() == tz:
                    cc = parts[0].split(',')[0]
                    return {'cc': cc, 'name': lookup_name(cc)}
        except OSError:
            continue
    return {'cc': '??', 'name': 'Unknown'}


# ---------------------------------------------------------------- IP -> country

_country_cache = {}
_names = {}


def lookup_name(cc):
    return _names.get(cc, cc)


def country_of(ip):
    """(cc, name) from the offline GeoIP database; ('??', 'Unknown') when it has no answer (anycast CDNs often)."""
    hit = _country_cache.get(ip)
    if hit:
        return hit
    tool = 'geoiplookup6' if ':' in ip else 'geoiplookup'
    cc, name = '??', 'Unknown'
    try:
        out = subprocess.run([tool, ip], capture_output=True, text=True, timeout=5).stdout
        m = re.search(r'Edition: ([A-Z0-9]{2}), (.+)', out)
        if m and m.group(1) not in ('--', 'A1', 'A2', 'O1'):
            cc, name = m.group(1), m.group(2).strip()
            _names[cc] = name
    except (OSError, subprocess.TimeoutExpired):
        pass
    _country_cache[ip] = (cc, name)
    return cc, name


# ---------------------------------------------------------------- the connection table

def is_public(ip):
    try:
        return ipaddress.ip_address(ip).is_global
    except ValueError:
        return False


def read_flows():
    """{flow key: (remote ip or None, tx bytes, rx bytes, is_public)} for every tracked connection.
    The first src/dst/bytes on a line are the original direction (whoever opened the connection),
    the second the reply."""
    flows = {}
    try:
        lines = open(CONNTRACK, encoding='ascii', errors='replace').read().splitlines()
    except OSError as e:
        raise SystemExit(f'cannot read {CONNTRACK}: {e}')
    for line in lines:
        fields = FIELD.findall(line)
        orig, reply = {}, {}
        for k, v in fields:
            (orig if k not in orig else reply)[k] = v
        try:
            osrc, odst = orig['src'], orig['dst']
            obytes, rbytes = int(orig.get('bytes', 0)), int(reply.get('bytes', 0))
        except (KeyError, ValueError):
            continue
        proto = line.split()[2] if len(line.split()) > 2 else '?'
        key = (proto, osrc, odst, orig.get('sport'), orig.get('dport'))
        if ipaddress.ip_address(osrc).is_loopback:
            continue
        if is_public(odst):            # this machine (or a container behind it) opened it: we sent the original
            flows[key] = (odst, obytes, rbytes, True)
        elif is_public(osrc):          # someone on the internet opened it towards us
            flows[key] = (osrc, rbytes, obytes, True)
        else:                          # LAN, Tailscale, containers: both ends private
            flows[key] = (odst, obytes, rbytes, False)
    return flows


# ---------------------------------------------------------------- aggregation between samples

class Collector:
    def __init__(self):
        self.home = home_country()
        self.prev = None           # flow key -> (tx, rx) at the last sample
        self.prev_time = None
        self.session = {}          # cc -> [rx, tx] since start
        self.local_session = [0, 0]
        self.last = None

    def sample(self):
        now = time.monotonic()
        if self.last and now - self.prev_time < MIN_SAMPLE:
            return self.last
        flows = read_flows()
        first = self.prev is None
        rates, local_rate = {}, [0, 0, 0]
        conns = {}
        for key, (remote, tx, rx, public) in flows.items():
            ptx, prx = (tx, rx) if first else (self.prev.get(key) or (0, 0))
            dtx, drx = max(0, tx - ptx), max(0, rx - prx)
            if public:
                cc, _ = country_of(remote)
                r = rates.setdefault(cc, [0, 0])
                r[0] += drx
                r[1] += dtx
                conns[cc] = conns.get(cc, 0) + 1
                s = self.session.setdefault(cc, [0, 0])
                s[0] += drx
                s[1] += dtx
            else:
                local_rate[0] += drx
                local_rate[1] += dtx
                local_rate[2] += 1
                self.local_session[0] += drx
                self.local_session[1] += dtx
        dt = (now - self.prev_time) if self.prev_time else 0
        self.prev = {k: (v[1], v[2]) for k, v in flows.items()}
        self.prev_time = now

        def bps(n):
            return round(n / dt) if dt > 0 else 0

        countries = []
        for cc in set(self.session) | set(rates):
            r = rates.get(cc, [0, 0])
            s = self.session.get(cc, [0, 0])
            if not conns.get(cc) and not any(s):
                continue
            countries.append({'cc': cc, 'name': 'Unknown or CDN' if cc == '??' else lookup_name(cc),
                              'rx_bps': bps(r[0]), 'tx_bps': bps(r[1]), 'rx': s[0], 'tx': s[1],
                              'connections': conns.get(cc, 0)})
        countries.sort(key=lambda c: (c['rx_bps'] + c['tx_bps'], c['rx'] + c['tx']), reverse=True)
        self.last = {
            'time': time.time(), 'interval': round(dt, 2), 'home': self.home, 'countries': countries,
            'local': {'cc': 'LAN', 'name': 'Local network, Tailscale and containers', 'rx_bps': bps(local_rate[0]),
                      'tx_bps': bps(local_rate[1]), 'rx': self.local_session[0], 'tx': self.local_session[1],
                      'connections': local_rate[2]},
            'total': {'rx_bps': sum(c['rx_bps'] for c in countries), 'tx_bps': sum(c['tx_bps'] for c in countries),
                      'rx': sum(c['rx'] for c in countries), 'tx': sum(c['tx'] for c in countries)},
        }
        return self.last


# ---------------------------------------------------------------- the tiny HTTP side

COLLECTOR = Collector()


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.split('?')[0] != '/flows':
            self.send_error(404)
            return
        body = json.dumps(COLLECTOR.sample(), separators=(',', ':')).encode()
        self.send_response(200)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


class Server(HTTPServer):
    timeout = IDLE_EXIT

    def handle_timeout(self):
        raise SystemExit(0)     # nobody is looking: exit; systemd keeps the socket and starts us again


def make_server():
    if os.environ.get('LISTEN_FDS') == '1' and os.environ.get('LISTEN_PID') == str(os.getpid()):
        sock = socket.socket(fileno=3)
        server = Server(sock.getsockname()[:2], Handler, bind_and_activate=False)
        server.socket = sock
        return server
    return Server(('127.0.0.1', PORT), Handler)       # run by hand, for testing


if __name__ == '__main__':
    srv = make_server()
    try:
        while True:
            srv.handle_request()
    except SystemExit:
        pass
    finally:
        srv.server_close()
    sys.exit(0)

# Traffic map for KDE System Monitor

Where your traffic goes, live: a world map with an arc from home to every country your computer is
receiving from (blue) or sending to (orange), thicker and faster for more traffic, and the busiest countries
listed beside it. As a full page it is a network dashboard: the map, live and 30-minute charts and the apps
using the network, in panes you resize by dragging the handles between them.

![The Network page](screenshots/dashboard.png)

No root, nothing to set up, nothing running in the background: it reads your connections only while the map
is on screen, and looks countries up offline. No address ever leaves your computer.

## Install

**From System Monitor** (Plasma 6):

1. Install the display style: *Edit Page*, open any chart's settings, *Display Style* → *Get New Display
   Styles…*, and install **Traffic map**.
2. Install the page: open the menu (☰) → *Get New Pages…*, and install **Network traffic map**.

**From this repository:**

```sh
git clone https://github.com/ItzSkyeYT/trafficmap && cd trafficmap
./install.sh            # with System Monitor closed
```

The display style also works on its own: add a chart to any page, or a System Monitor widget to the
desktop or panel, and pick *Traffic map* as its display style. Its settings switch between the map alone and
the whole dashboard.

## How it works

The map runs `ss`, the standard socket tool from iproute2, every two seconds while it is on screen. The kernel
gives any user the byte counters of every TCP connection, so the map turns those into rates per remote
address and looks each address up in a country table bundled with it (DB-IP's free country database).
Your own country comes from the system time zone. Local network, VPN and container traffic is counted but not
drawn.

**UDP is not placed on the map.** Without root the kernel lists UDP connections but not their byte counts, so
video, calls, games and QUIC (HTTP/3: much of Google, YouTube and Cloudflare) show up as one figure under the
map: your total traffic minus the TCP counted.

**Optional collector, for UDP too.** `./install.sh --collector` adds a small service (root, sandboxed) that
reads the kernel's connection tracker instead, with its byte counting switched on
(`net.netfilter.nf_conntrack_acct=1`), which covers every protocol. It listens on 127.0.0.1:7356, starts only
when the map asks, and exits 30 seconds after the map stops asking. The map uses it automatically when it
answers.

Countries come from the address alone. Big networks such as Cloudflare, Google or Akamai use the same
addresses everywhere, so their traffic may be shown under their registration country while it really comes
from a server near you.

## Remove

```sh
./install.sh --uninstall
```

Or remove the page and the display style from System Monitor's *Get New* windows.

## Development

```sh
QT_QPA_PLATFORM=offscreen qml6 tests/test_net.qml     # the ss reader: addresses, countries, rates
python3 tests/test_collector.py                      # the optional collector
tools/package.sh                                     # dist/: the display style archive and the page
```

The bundled data is generated:

```sh
python3 -I tools/build_world.py ne_110m_admin_0_countries.geojson face/contents/ui/World.js
python3 -I tools/build_geo.py dbip-country-lite-YYYY-MM.csv.gz       # writes face/contents/ui/Geo.js
```

The world outline is Natural Earth's [1:110m countries](https://github.com/nvkelso/natural-earth-vector)
(`geojson/ne_110m_admin_0_countries.geojson`), the country table [DB-IP's IP to Country Lite](https://db-ip.com/db/download/ip-to-country-lite),
and country names come from the system's `iso-codes`.

## Credits and licence

MIT, see [LICENSE](LICENSE). Map: [Natural Earth](https://www.naturalearthdata.com), public domain.
[IP Geolocation by DB-IP](https://db-ip.com), CC BY 4.0.

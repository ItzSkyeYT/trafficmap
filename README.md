# Traffic map

![Plasma 6](https://img.shields.io/badge/Plasma-6-1d99f3?logo=kde&logoColor=white)
![License: GPL-3.0-or-later](https://img.shields.io/badge/license-GPL--3.0--or--later-blue)

A world map for KDE System Monitor that shows where your network traffic is going, live.

![Screenshot](screenshots/dashboard.png)

## Features

- Arcs from your country to every country you're talking to: blue for download, orange for upload
- The busiest countries with their current speed and totals
- A full Network page with the map, live and 30-minute graphs and per-app usage, all resizable
- Works without root and doesn't run anything in the background
- Country lookup is offline, so your connections stay on your machine

## Where to get it

There are two pieces. You need the first one; the second adds the ready-made Network page.

| | What it is | KDE Store | GitHub |
|---|---|---|---|
| **Traffic map** | The display style: the map itself, and the dashboard | [store.kde.org/p/2384803](https://store.kde.org/p/2384803/) | [trafficmap-1.0.1.tar.gz](https://github.com/ItzSkyeYT/trafficmap/releases/latest) |
| **Network traffic map** | The Network page that uses it | [store.kde.org/p/2384804](https://store.kde.org/p/2384804/) | [Network.page](https://github.com/ItzSkyeYT/trafficmap/releases/latest) |

The optional UDP collector (see below) is only in this repository.

## Install

### From System Monitor

System Monitor has two download buttons: one for display styles (the map) and one for pages. You
need both, display style first.

**1. The display style**

1. Click **Edit Page** in the top right corner.
2. Click any chart on the page. A **Configure** panel opens on the right.
3. In that panel, click **⋮** and pick **Get New Display Styles…**.
4. Search for **Traffic map** and click **Install**.
5. Close the window, then click **Discard Changes** to leave edit mode. Your page stays as it was.

**2. The page**

1. Open the **☰** menu in the top left corner and pick **Get New Pages…**.
2. Search for **Network traffic map** and click **Install**.

A **Network** page shows up in the sidebar.

### From downloaded files

If you grabbed the files from the store website or the GitHub release:

```sh
kpackagetool6 --type KSysguard/SensorFace --install trafficmap-1.0.1.tar.gz
```

Then add the page from System Monitor's ☰ menu with **Import Page…** and pick the `.page` file.

### From this repository

Close System Monitor first, then:

```sh
git clone https://github.com/ItzSkyeYT/trafficmap
cd trafficmap
./install.sh
```

Open System Monitor again and you'll find a new **Network** page in the sidebar.

You can also use the map on its own: add a chart to any page (or a System Monitor widget to your
panel) and pick **Traffic map** as its display style.

## UDP traffic

Without root, Linux only gives out byte counts for TCP connections. UDP traffic (video calls, games,
and QUIC, which a lot of Google and YouTube traffic uses) is still counted, but it's shown as a single
line under the list instead of being placed on the map.

If you want it on the map too, install the optional collector:

```sh
./install.sh --collector
```

It's a small root service that reads the kernel's connection tracker. It only starts when the map asks
for data and stops 30 seconds after you close the page. The map picks it up on its own.

## Good to know

- Countries are guessed from IP addresses. Big CDNs like Cloudflare or Google use the same addresses
  all over the world, so their traffic sometimes shows up under the wrong country.
- Your own country comes from your system time zone.
- Local network, VPN and Docker traffic is counted separately and isn't drawn.

## Uninstall

If you installed from System Monitor, open the same **Get New…** windows and click **Uninstall**.
If you used the repository:

```sh
./install.sh --uninstall
```

## Development

```sh
QT_QPA_PLATFORM=offscreen qml6 tests/test_net.qml   # connection parsing and country lookup
python3 tests/test_collector.py                    # the optional collector
tools/package.sh                                   # builds the store files into dist/
```

`World.js` is built from Natural Earth's
[110m countries](https://github.com/nvkelso/natural-earth-vector/blob/master/geojson/ne_110m_admin_0_countries.geojson)
with `tools/build_world.py`, and `Geo.js` from DB-IP's
[IP to Country Lite](https://db-ip.com/db/download/ip-to-country-lite) with `tools/build_geo.py`.

## Credits

- Map data from [Natural Earth](https://www.naturalearthdata.com) (public domain)
- [IP Geolocation by DB-IP](https://db-ip.com) (CC BY 4.0)

## License

[GPL-3.0-or-later](LICENSE). The bundled map outline is public domain (Natural Earth) and the country
table is CC BY 4.0 (DB-IP).

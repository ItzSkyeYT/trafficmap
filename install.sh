#!/bin/bash
# Install the traffic map for this user, from a clone of the repository.
#
#   ./install.sh               the display style and the Network page (no root, nothing runs in the background)
#   ./install.sh --collector   also the optional collector, which sees UDP traffic too (asks for sudo)
#   ./install.sh --uninstall   remove all of it
#
# System Monitor writes its pages back when it closes, so the page is only installed while it is closed.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
faces=$HOME/.local/share/ksysguard/sensorfaces
pages=$HOME/.local/share/plasma-systemmonitor
rc=$HOME/.config/systemmonitorrc

monitor_open() { ps -eo args | grep -q '^/usr/bin/plasma-systemmonitor'; }

install_face() {
    mkdir -p "$faces"
    rm -rf "${faces:?}/dev.melb.trafficmap"
    cp -r "$here/face" "$faces/dev.melb.trafficmap"
    echo "display style installed: $faces/dev.melb.trafficmap"
}

install_page() {
    if monitor_open; then
        echo "System Monitor is open: close it, then run this again to add the Network page." >&2
        return
    fi
    install -D -m 644 "$here/pages/Network.page" "$pages/Network.page"
    if [ -f "$rc" ] && grep -q '^pageOrder=' "$rc" && ! grep -q 'Network.page' "$rc"; then
        sed -i 's/^\(pageOrder=.*\)$/\1,Network.page/' "$rc"
    fi
    echo "page installed: Network"
}

install_collector() {
    sudo install -D -m 644 "$here/trafficmapd.py" /usr/local/lib/trafficmap/trafficmapd.py
    sudo install -m 644 "$here/systemd/trafficmap.socket" "$here/systemd/trafficmap.service" /etc/systemd/system/
    sudo systemctl daemon-reload
    sudo systemctl enable --now trafficmap.socket
    sudo systemctl try-restart trafficmap.service
    echo "collector: listening on 127.0.0.1:7356, started when the map asks, stops 30 s after it stops asking"
}

uninstall() {
    rm -rf "${faces:?}/dev.melb.trafficmap"
    if monitor_open; then
        echo "System Monitor is open: close it and run --uninstall again to remove the page." >&2
    else
        rm -f "$pages/Network.page"
        if [ -f "$rc" ]; then sed -i 's/,Network\.page//' "$rc"; fi
    fi
    rm -f "$HOME/.config/trafficmap-layout.conf"
    if [ -f /etc/systemd/system/trafficmap.socket ]; then
        sudo systemctl disable --now trafficmap.socket trafficmap.service || true
        sudo rm -f /etc/systemd/system/trafficmap.socket /etc/systemd/system/trafficmap.service
        sudo rm -rf /usr/local/lib/trafficmap
        sudo systemctl daemon-reload
    fi
    echo "removed"
}

case "${1:-}" in
    "") install_face; install_page ;;
    --collector) install_face; install_page; install_collector ;;
    --uninstall) uninstall ;;
    *) echo "usage: $0 [--collector | --uninstall]" >&2; exit 2 ;;
esac

#!/bin/bash
# Build what goes on the KDE Store and GitHub releases:
#   dist/trafficmap-<version>.tar.gz   the display style (a KPackage: metadata.json and contents/ at the root)
#   dist/Network.page                  the System Monitor page that uses it
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
version=$(python3 -I -c 'import json, sys; print(json.load(open(sys.argv[1]))["KPlugin"]["Version"])' "$here/face/metadata.json")
mkdir -p "$here/dist"
tar -C "$here/face" --owner=0 --group=0 --sort=name -czf "$here/dist/trafficmap-$version.tar.gz" metadata.json contents
cp "$here/pages/Network.page" "$here/dist/Network.page"
ls -la "$here/dist"

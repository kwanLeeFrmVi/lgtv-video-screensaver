#!/bin/sh
# Builds dist/<id>_<version>_all.ipk, its Homebrew Channel manifest, and
# apps.json (this repo as a Homebrew Channel repository). No webOS SDK needed.
# An .ipk is an ar archive of debian-binary, control.tar.gz and data.tar.gz.
set -e
cd "$(dirname "$0")"
REPO=kwanLeeFrmVi/lgtv-video-screensaver
field() { sed -n "s/.*\"$1\": *\"\(.*\)\".*/\1/p" app/appinfo.json; }
ID=$(field id) VERSION=$(field version)
IPK="${ID}_${VERSION}_all.ipk"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# Owned by root in the archive, and without macOS "._" files.
if tar --version | grep -q GNU; then OWNER="--owner=0 --group=0"
else OWNER="--no-xattrs --uid 0 --gid 0 --uname root --gname root"; fi
export COPYFILE_DISABLE=1

APP="$WORK/usr/palm/applications/$ID"
mkdir -p "$APP" dist
cp -R app/. "$APP"
cp LICENSE "$APP"
find "$APP" -name .DS_Store -delete
cat > "$WORK/control" <<EOF
Package: $ID
Version: $VERSION
Section: misc
Priority: optional
Architecture: all
Installed-Size: $(find "$APP" -type f -exec cat {} + | wc -c | tr -d ' ')
Maintainer: kwanLeeFrmVi <https://github.com/$REPO>
Description: $(field title)
webOS-Package-Format-Version: 2
webOS-Packager-Version: x.y.x
EOF
echo 2.0 > "$WORK/debian-binary"
tar $OWNER -C "$WORK" -czf "$WORK/control.tar.gz" control
tar $OWNER -C "$WORK" -czf "$WORK/data.tar.gz" usr
rm -f "dist/$IPK"
OUT="$PWD/dist/$IPK"
( cd "$WORK" && ar rcS "$OUT" debian-binary control.tar.gz data.tar.gz )

MANIFEST=$(cat <<EOF
{
  "id": "$ID",
  "version": "$VERSION",
  "type": "web",
  "title": "$(field title)",
  "appDescription": "$(field appDescription)",
  "iconUri": "https://raw.githubusercontent.com/$REPO/main/app/largeIcon-v2.png",
  "sourceUrl": "https://github.com/$REPO",
  "rootRequired": true,
  "ipkUrl": "https://github.com/$REPO/releases/download/v$VERSION/$IPK",
  "ipkHash": { "sha256": "$(shasum -a 256 "dist/$IPK" | cut -d' ' -f1)" }
}
EOF
)
echo "$MANIFEST" > "dist/$ID.manifest.json"
cat > apps.json <<EOF
{
  "paging": { "page": 1, "count": 1, "maxPage": 1, "itemsTotal": 1 },
  "packages": [{
    "id": "$ID",
    "title": "$(field title)",
    "iconUri": "https://raw.githubusercontent.com/$REPO/main/app/largeIcon-v2.png",
    "manifestUrl": "https://github.com/$REPO/releases/latest/download/$ID.manifest.json",
    "shortDescription": "$(field appDescription)",
    "manifest": $MANIFEST
  }]
}
EOF
echo "built dist/$IPK"

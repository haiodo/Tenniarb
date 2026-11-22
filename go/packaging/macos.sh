#!/usr/bin/env bash
# Builds Tenniarb.app from the gowt bundle script, then aligns the plist with the Swift app's Info.plist
# so Finder associations match. Usage: macos.sh <binary> <out-dir> <gowt-dir> <short-version> <build> <embed-js> [mcp-proxy]
set -euo pipefail
bin=$1; out=$2; gowt=$3; ver=$4; build=$5; embed=$6; mcp=${7:-}
# An empty gowt dir shifts every argument left, and the build would sign the wrong plist instead.
[ -n "$gowt" ] || { echo "macos.sh: the gowt directory is empty" >&2; exit 2; }
root=$(cd "$(dirname "$0")/../.." && pwd)
# The source .icns carries a resource fork and Finder info, which codesign refuses; cat drops them.
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
icon=$tmp/TennIco.icns
cat "$root/Tenniarb/TennIco.icns" >"$icon"
# The app icon is the Swift app's asset-catalog icon; TennIco.icns stays the document icon.
# iconutil rejects every .iconset on macOS 27; build the icns from the 1024 px catalog icon instead.
for size in 16 32 64 128 256 512 1024; do
	sips -z "$size" "$size" "$root/Tenniarb/Assets.xcassets/AppIcon.appiconset/Icon-v3.png" --out "$tmp/icon-$size.png" >/dev/null
done
python3 - "$tmp" <<'PY'
import struct
import sys
from pathlib import Path

tmp = Path(sys.argv[1])
types = [
    ("icp4", 16), ("icp5", 32), ("icp6", 64),
    ("ic07", 128), ("ic08", 256), ("ic09", 512), ("ic10", 1024),
    ("ic11", 32), ("ic12", 64), ("ic13", 256), ("ic14", 512),
]
out = bytearray(b"icns\x00\x00\x00\x00")
for kind, size in types:
    png = (tmp / f"icon-{size}.png").read_bytes()
    out += kind.encode("ascii") + struct.pack(">I", 8 + len(png)) + png
struct.pack_into(">I", out, 4, len(out))
(tmp / "AppIcon.icns").write_bytes(out)
PY
ICON="$tmp/AppIcon.icns" \
	DOC_EXTS=tenn DOC_NAME="Tenniarb file" DOC_ICON=$icon DOC_UTI=tenniarb.tenn \
	bash "$gowt/tooling/darwin/mkapp.sh" "$bin" "$out" Tenniarb >/dev/null # the module cache drops the exec bit
app=$out/Tenniarb.app
plist=$app/Contents/Info.plist
pb() { /usr/libexec/PlistBuddy -c "$1" "$plist"; }
pb "Set :CFBundleIdentifier andrey.sobolev.Tenniarb"
pb "Set :CFBundleShortVersionString $ver"
pb "Set :CFBundleVersion $build"
pb "Add :CFBundleDisplayName string Tenniarb"
pb "Add :LSApplicationCategoryType string public.app-category.productivity"
pb "Add :NSHumanReadableCopyright string 'Copyright © 2026 Andrey Sobolev'"
# Swift declares the type as public.text, mime text/plain, icon on the UTI.
pb "Set :UTExportedTypeDeclarations:0:UTTypeConformsTo:0 public.text"
pb "Add :UTExportedTypeDeclarations:0:UTTypeIconFile string TennIco.icns"
pb "Add :UTExportedTypeDeclarations:0:UTTypeTagSpecification:public.mime-type array"
pb "Add :UTExportedTypeDeclarations:0:UTTypeTagSpecification:public.mime-type: string text/plain"
pb "Add :CFBundleDocumentTypes:0:CFBundleTypeMIMETypes array"
pb "Add :CFBundleDocumentTypes:0:CFBundleTypeMIMETypes: string text/plain"
# The tenniarb:// scheme of the links (docs/links.md); Launch Services learns it from the plist.
pb "Add :CFBundleURLTypes array"
pb "Add :CFBundleURLTypes:0 dict"
pb "Add :CFBundleURLTypes:0:CFBundleURLName string andrey.sobolev.Tenniarb"
pb "Add :CFBundleURLTypes:0:CFBundleURLSchemes array"
pb "Add :CFBundleURLTypes:0:CFBundleURLSchemes:0 string tenniarb"
plutil -lint "$plist" >/dev/null
mkdir -p "$app/Contents/Resources"
cp "$embed" "$app/Contents/Resources/"
# The libraries of the application: icons and C4 are mounted by "tenniarb-library://<name>", and the
# finder looks for them beside the executable and in Resources (go/library/find.go).
rm -rf "$app/Contents/Resources/libraries"
cp -R "$root/libraries" "$app/Contents/Resources/libraries"
# The MCP proxy ships inside the app: Help > Install MCP for Agents registers this path, and an app
# update replaces it with the app.
if [ -n "$mcp" ]; then
	cp "$mcp" "$app/Contents/MacOS/tenniarb-mcp"
	chmod +x "$app/Contents/MacOS/tenniarb-mcp"
	codesign --force --sign - "$app/Contents/MacOS/tenniarb-mcp" >/dev/null 2>&1
fi
# Ad hoc again: the plist and Resources changed after mkapp.sh signed. No Developer ID, no notarization.
codesign --force --sign - "$app" >/dev/null 2>&1
echo "$app"

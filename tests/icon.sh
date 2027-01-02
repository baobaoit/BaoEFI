#!/bin/bash
# Draw the icon on a Mac, to look at it: as Finder shows that of the finished app, and in the other looks of macOS 26.
# Usage: tests/icon.sh <BaoEFI.zip> <new folder for the pictures>
set -euo pipefail
ZIP=$1 OUT=$2; mkdir "$OUT"; OUT=$(cd "$OUT" && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
ditto -x -k "$ZIP" "$W"
cd "$(dirname "$0")/.."
# shellcheck source=tests/watchdog.sh
. tests/watchdog.sh
watchdog 240   # the CI step is stopped after 5 minutes

cat > "$W/finder.swift" <<'S'
import AppKit
for size in [16, 32, 64, 256, 1024] {
    var icon = NSWorkspace.shared.icon(forFile: CommandLine.arguments[1])
    // The first time, macOS may give an empty frame and make the picture in the background.
    var wanted = NSRect(x: 0, y: 0, width: size, height: size)
    _ = icon.cgImage(forProposedRect: &wanted, context: nil, hints: nil)
    Thread.sleep(forTimeInterval: 3)
    icon = NSWorkspace.shared.icon(forFile: CommandLine.arguments[1])
    let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: picture)
    icon.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
    try picture.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(CommandLine.arguments[2])/finder-\(size).png"))
}
S
swift "$W/finder.swift" "$W/BaoEFI.app" "$OUT"

TOOL="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
for look in Default Dark ClearLight ClearDark TintedLight TintedDark; do
  "$TOOL" App/Icon/BaoEFI.icon --export-image --output-file "$OUT/$look.png" --platform macOS --rendition "$look" --width 512 --height 512 --scale 1
done

# In the log too, for whoever can read the log but not download files.
for picture in "$OUT"/*.png; do
  name=$(basename "$picture" .png)
  sips -Z 512 "$picture" --out "$W/$name.png" >/dev/null
  echo "::group::$name"
  echo "PICTURE $name"; base64 -b 160 -i "$W/$name.png"; echo "END $name"
  echo "::endgroup::"
done

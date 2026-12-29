#!/bin/zsh
# Builds Salle Verte, packages it as a macOS app with its assets, and opens it.
#   ./run.sh                      build + open
#   ./run.sh --build              build only (build/Salle Verte.app)
#   ./run.sh --ipad               build the iPad app for the simulator (build/ios/Build/Products/...); needs xcodegen
#   ./run.sh --plates [samples] [camera ...]   re-render the printed surfaces and the Blender plates first
#                                 (all of them: about two and a half hours at 96 samples on M-series)
set -e
cd "$(dirname "$0")"

MACHINES=($(python3 -c 'import json; print(*[m["id"] for m in json.load(open("Assets/machines.json"))["machines"]])'))
CAMERAS=($MACHINES lobby lobby_cards lobby_poker lobby_machines lobby_video table wheel betting blackjack craps dice baccarat threecard sicbo bigsix bigsix_wheel uth caribbean letitride dragontiger war mississippi holdem)

if [[ "$1" == "--plates" ]]; then
  B=/Applications/Blender.app/Contents/MacOS/Blender
  SAMPLES=${2:-96}
  [[ $# -gt 2 ]] && LIST=(${@:3}) || LIST=(env $CAMERAS)
  mkdir -p build_assets
  # every printed surface first (felts, chip faces, the machines' glass, screens and reels)
  swift tools/gen_layout.swift build_assets/layout.png
  swift tools/gen_bj_felt.swift build_assets/bj_felt.png
  swift tools/gen_craps_felt.swift build_assets/craps_felt.png
  swift tools/gen_card_felts.swift build_assets
  swift tools/gen_carpet.swift build_assets/carpet.png
  python3 tools/machine_cameras.py
  swift build -c release
  ROULETTE_DEMO=1 ROULETTE_EXPORT_ART=build_assets .build/release/RouletteApp
  ROULETTE_DEMO=1 ROULETTE_EXPORT_CHIPS=build_assets/chips.png .build/release/RouletteApp
  swiftc -O tools/pack_plates.swift -o build_assets/pack_plates
  # one at a time: two Blender jobs sharing the graphics chip can spoil each other's picture
  for mode in $LIST; do
    "$B" -b --factory-startup -P tools/blender_scene.py -- $mode build_assets $SAMPLES | grep -E "^(PLATE|ENV)"
    if [[ $mode == env ]]; then cp build_assets/env.rplt Assets/
    else build_assets/pack_plates build_assets Assets/plates $mode; rm -f build_assets/plate_$mode.rplt; fi
  done
fi

for f in env.rplt plates/${^CAMERAS}.rpb; do
  [[ -f Assets/$f ]] || { echo "Missing Assets/$f: run ./run.sh --plates first"; exit 1; }
done

if [[ "$1" == "--ipad" ]]; then
  cd ios && xcodegen --quiet --spec project.yml
  exec xcodebuild -quiet -project SalleVerte.xcodeproj -scheme SalleVerte -configuration Release \
    -destination 'generic/platform=iOS Simulator' ARCHS=arm64 -derivedDataPath ../build/ios build
fi

swift build -c release
APP="build/Salle Verte.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/RouletteApp "$APP/Contents/MacOS/Salle Verte"
rsync -a --exclude '*.exr' --exclude 'plate_*.rplt' Assets "$APP/Contents/Resources/"
cp Assets/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Salle Verte</string>
  <key>CFBundleDisplayName</key><string>Salle Verte</string>
  <key>CFBundleIdentifier</key><string>com.slipperysign.salleverte</string>
  <key>CFBundleExecutable</key><string>Salle Verte</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.casino-games</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
# signed with the Mac's development certificate when there is one
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force --options runtime --sign "${ID:--}" "$APP"
[[ "$1" == "--build" || "$1" == "--plates" ]] || open "$APP"

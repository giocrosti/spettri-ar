#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
BUILD="$ROOT/Build"
# tutto | core | ui | ipa. In CI le tre parti girano su macchine diverse.
FASE="${FASE:-tutto}"
fase() { [[ "$FASE" == tutto || "$FASE" == "$1" ]]; }
mkdir -p "$BUILD/Logs"
LOGS="$(mktemp -d "$BUILD/Logs/run-XXXXXX")"

for tool in xcodebuild xcodegen swift python3 xcrun plutil; do
    command -v "$tool" >/dev/null || { echo "Dipendenza mancante: $tool" >&2; exit 1; }
done

{
    xcodebuild -version
    xcodegen --version
    swift --version
    python3 --version
    xcodebuild -showsdks
    plutil -lint App/Info.plist
    xcodegen generate --spec project.yml
    test -f VectorAR.xcodeproj/xcshareddata/xcschemes/VectorAR.xcscheme
} 2>&1 | tee "$LOGS/environment.log"

if fase core; then
    python3 -m unittest discover -s Tests -p 'test_*.py' -v 2>&1 | tee "$LOGS/packaging-tests.log"
    swift test --package-path Core 2>&1 | tee "$LOGS/swift-tests.log"
    # Senza ottimizzazioni il tempo della stoffa non direbbe niente del telefono.
    swift test --package-path Core -c release -Xswiftc -enable-testing --scratch-path "$BUILD/CoreRelease" \
        --filter GhostPerformanceTests 2>&1 | tee "$LOGS/swift-performance.log"
fi

if fase ui && [[ "${RUN_SIMULATOR_TESTS:-false}" == "true" ]]; then
    xcrun simctl list devices available 2>&1 | tee "$LOGS/simulator-devices.log"
    esito=0
    xcodebuild \
        -project VectorAR.xcodeproj \
        -scheme VectorAR \
        -configuration Debug \
        -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=18.5' \
        -parallel-testing-enabled NO \
        -derivedDataPath "$BUILD/SimulatorDerivedData" \
        -resultBundlePath "$LOGS/SimulatorTests.xcresult" \
        test 2>&1 | tee "$LOGS/simulator-tests.log" || esito=$?
    # Le schermate servono soprattutto quando qualcosa fallisce.
    xcrun xcresulttool export attachments --path "$LOGS/SimulatorTests.xcresult" --output-path "$LOGS/Screenshots"
    # Se l'app si e' chiusa da sola, il motivo sta solo qui. Si tengono i rapporti del gioco, non quelli del Mac.
    for rapporto in "$HOME"/Library/Logs/DiagnosticReports/VectorAR*.ips; do
        [[ -f "$rapporto" ]] && cp "$rapporto" "$LOGS/$(basename "$rapporto" .ips)-chiusura.log"
    done
    test "$(find "$LOGS/Screenshots" -type f -iname '*.png' | wc -l)" -ge 2
    [[ "$esito" == 0 ]] || exit "$esito"
fi

fase ipa || exit 0

xcodebuild \
    -project VectorAR.xcodeproj \
    -scheme VectorAR \
    -configuration Release \
    -sdk iphoneos \
    -destination 'generic/platform=iOS' \
    -derivedDataPath "$BUILD/DerivedData" \
    -resultBundlePath "$LOGS/DeviceBuild.xcresult" \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= \
    build 2>&1 | tee "$LOGS/device-build.log"

APP="$BUILD/DerivedData/Build/Products/Release-iphoneos/VectorAR.app"
EXECUTABLE="$APP/VectorAR"
test -x "$EXECUTABLE"
{
    plutil -lint "$APP/Info.plist"
    archs="$(xcrun lipo -archs "$EXECUTABLE")"
    echo "Architetture: $archs"
    test "$archs" = arm64
    xcrun vtool -show-build "$EXECUTABLE" | tee "$LOGS/macho.log"
    grep -Eq '^[[:space:]]*platform[[:space:]]+IOS[[:space:]]*$' "$LOGS/macho.log"
} 2>&1 | tee "$LOGS/device-validation.log"

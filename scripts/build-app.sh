#!/usr/bin/env bash
# Builds build/BootStick.app (the window app and the command line in one binary) and build/bootstick (the command line
# alone) from Sources/ with swiftc. It needs only the Command Line Tools: no Xcode, and no Swift Package Manager (the
# manifest API of some Command Line Tools releases does not even link).
#
#   scripts/build-app.sh [--run]      --run opens the new build
#
# Environment, all optional:
#   BOOTSTICK_VERSION   version shown to the user         (default: the VERSION file)
#   BOOTSTICK_BUILD     build number                      (default: 1)
#   ARCHS               "arm64", "x86_64", or both separated by a space for a universal app (default: this machine's)
#   SIGN_IDENTITY       codesign identity                 (default: "-", an ad-hoc signature that runs on this Mac only)
#   OUT_DIR             where the app is put              (default: build)
#   SWIFTFLAGS          extra flags for swiftc, e.g. -warnings-as-errors
#   SDKROOT             the SDK to compile against        (default: the active one, or an older one if it cannot compile SwiftUI)
set -euo pipefail
cd "$(dirname "$0")/.."

NAME=BootStick
VERSION="${BOOTSTICK_VERSION:-$(tr -d '[:space:]' < VERSION)}"
BUILD="${BOOTSTICK_BUILD:-1}"
ARCHS="${ARCHS:-$(uname -m)}"
IDENTITY="${SIGN_IDENTITY:--}"
OUT_DIR="${OUT_DIR:-build}"
APP="$OUT_DIR/$NAME.app"
MIN_MACOS=13.0 # keep in Info.plist (LSMinimumSystemVersion)

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# The macOS 27 SDK of some Command Line Tools declares @State as a macro whose plugin is not installed: probe, and fall
# back to an SDK that compiles.
probe() {
  printf 'import SwiftUI\nstruct V: View { @State var x = 0; var body: some View { Text("\\(x)") } }\n' > "$work/probe.swift"
  swiftc -swift-version 5 -sdk "$1" -typecheck "$work/probe.swift" >/dev/null 2>&1
}
SDK="${SDKROOT:-$(xcrun --show-sdk-path)}"
if ! probe "$SDK"; then
  for candidate in /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk \
    /Library/Developer/CommandLineTools/SDKs/MacOSX15.2.sdk; do
    if [[ -d "$candidate" ]] && probe "$candidate"; then SDK="$candidate"; break; fi
  done
fi
echo "SDK: $SDK"

# compile <name> <sources…>: one binary per architecture, joined with lipo when there is more than one
compile() {
  local name="$1"
  shift
  local slices=()
  for arch in $ARCHS; do
    echo "Compiling $name ($arch)…"
    # shellcheck disable=SC2086 # SWIFTFLAGS is a list of flags on purpose
    swiftc -O -swift-version 5 -sdk "$SDK" -target "$arch-apple-macos$MIN_MACOS" ${SWIFTFLAGS:-} "$@" -o "$work/$name-$arch"
    slices+=("$work/$name-$arch")
  done
  if [[ ${#slices[@]} -gt 1 ]]; then
    lipo -create "${slices[@]}" -output "$work/$name"
  else
    mv "${slices[0]}" "$work/$name"
  fi
}

# sources <dir>…: every .swift file below the directories, in a stable order
sources() { find "$@" -name '*.swift' | sort; }
gui_sources=()
while IFS= read -r file; do gui_sources+=("$file"); done < <(sources Sources/Core Sources/CLI Sources/App)
cli_sources=()
while IFS= read -r file; do cli_sources+=("$file"); done < <(sources Sources/Core Sources/CLI Sources/CLIMain)

compile gui "${gui_sources[@]}"
compile cli "${cli_sources[@]}"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$work/gui" "$APP/Contents/MacOS/$NAME"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# The texts the system shows for the app, one folder per language (Resources/<language>.lproj)
cp -R Resources/*.lproj "$APP/Contents/Resources/"
# The boot-menu theme (made by `make theme`), written to the drive by `bootstick install` and `bootstick theme`
cp -R Resources/theme "$APP/Contents/Resources/theme"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$BUILD" "$APP/Contents/Info.plist"

# Hardened runtime on every build (a notarized app needs it, and it is better to meet it early).
sign=(--force --options runtime --sign "$IDENTITY")
if [[ "$IDENTITY" == "-" ]]; then sign+=(--timestamp=none); else sign+=(--timestamp); fi
codesign "${sign[@]}" --entitlements Resources/BootStick.entitlements "$APP"
codesign --verify --strict "$APP"

cp "$work/cli" "$OUT_DIR/bootstick"
rm -rf "$OUT_DIR/theme"
cp -R Resources/theme "$OUT_DIR/theme" # the standalone tool looks for a `theme` folder next to itself
codesign "${sign[@]}" "$OUT_DIR/bootstick"

echo "Built $APP and $OUT_DIR/bootstick  (version $VERSION, build $BUILD, $ARCHS, signed with ${IDENTITY/#-/ad hoc})"

if [[ "${1:-}" == "--run" ]]; then
  pkill -x "$NAME" 2>/dev/null || true
  sleep 0.5
  open "$APP"
fi

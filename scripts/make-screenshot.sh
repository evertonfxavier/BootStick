#!/usr/bin/env bash
# Renders assets/screenshot.png from the REAL window (SwiftUI, native controls) with sample disks, using the Ventoy
# package in the cache. It captures only that window, never the screen. Needs the Screen Recording permission for the
# terminal the first time (System Settings > Privacy & Security).
#
#   scripts/make-screenshot.sh
#   SHOT_MODE=copy SHOT_OUT=/tmp/copy.png BOOTSTICK_LANG=pt scripts/make-screenshot.sh   (install|update|copy|settings)
set -euo pipefail
cd "$(dirname "$0")/.."

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# the same SDK fallback as scripts/build-app.sh
probe() {
  printf 'import SwiftUI\nstruct V: View { @State var x = 0; var body: some View { Text("\\(x)") } }\n' > "$work/probe.swift"
  swiftc -swift-version 5 -sdk "$1" -typecheck "$work/probe.swift" >/dev/null 2>&1
}
SDK="${SDKROOT:-$(xcrun --show-sdk-path)}"
if ! probe "$SDK"; then
  for candidate in /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk; do
    if [[ -d "$candidate" ]] && probe "$candidate"; then SDK="$candidate"; break; fi
  done
fi

# the Ventoy package must be in the cache: `bootstick fetch` (make app first)
if [[ -x build/bootstick ]]; then build/bootstick fetch; fi

sources=()
while IFS= read -r file; do sources+=("$file"); done < <(find Sources/Core Sources/App -name '*.swift' ! -name main.swift | sort)
swiftc -swift-version 5 -sdk "$SDK" "${sources[@]}" scripts/screenshot/main.swift -o "$work/screenshot"

# the window must be in front when it is captured (inactive windows draw grey controls): try a few times
captured=false
for attempt in 1 2 3 4 5 6 7 8 9 10; do
  if BOOTSTICK_LANG="${BOOTSTICK_LANG:-en}" "$work/screenshot" "$work/window.png" "${SHOT_MODE:-install}"; then captured=true; break; fi
  echo "window was not in front (attempt $attempt), trying again…" >&2
done
[[ "$captured" == true ]] || { echo "error: could not capture the window in front" >&2; exit 1; }
mkdir -p assets
OUT="${SHOT_OUT:-assets/screenshot.png}"
cp "$work/window.png" "$OUT"
echo "Wrote $OUT"

#!/usr/bin/env bash
# Compiles Sources/Core and Sources/CLI (everything but the SwiftUI window) together with Tests/ and runs the tests. Like
# scripts/build-app.sh it uses swiftc alone, so it works with the Command Line Tools or with Xcode, and it is what the
# pipeline runs. (Swift Package Manager is not used: see the README, "Why swiftc".)
#
#   scripts/test.sh [name-filter]      e.g. scripts/test.sh e2e   (only the disk-image tests)
#
# Compiling only Core and CLI is also a check of the architecture: they cannot reach the views, or this does not build.
#
# Environment, all optional:
#   SWIFTFLAGS   extra flags for swiftc, e.g. -warnings-as-errors
set -euo pipefail
cd "$(dirname "$0")/.."

sources=()
while IFS= read -r file; do sources+=("$file"); done < <(find Sources/Core Sources/CLI Tests -name '*.swift' | sort)

mkdir -p .build
# shellcheck disable=SC2086 # SWIFTFLAGS is a list of flags on purpose
swiftc -swift-version 5 -Onone ${SWIFTFLAGS:-} "${sources[@]}" -o .build/bootstick-tests
# the generated boot-menu theme, for the BootTheme tests and the install tests
export BOOTSTICK_THEME_DIR="$PWD/Resources/theme"
.build/bootstick-tests "$@"

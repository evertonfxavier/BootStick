# One entry point for the project: the macOS app and the command line (Swift, built with swiftc). `make` lists the targets.

.DEFAULT_GOAL := help
.PHONY: help app cli run test lint format check dmg theme icons fixture screenshot clean

help: ## list the targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{ printf "  make %-12s %s\n", $$1, $$2 }'

# ---------- build ----------

app: ## build build/BootStick.app and build/bootstick
	scripts/build-app.sh

cli: app ## the command line alone: build/bootstick

run: ## build and open the app
	scripts/build-app.sh --run

dmg: app ## build the disk image, build/BootStick-v<version>.dmg
	scripts/make-dmg.sh

# ---------- checks ----------

test: ## run every test (the end-to-end ones use real disk images, never a real disk)
	SWIFTFLAGS=-warnings-as-errors scripts/test.sh

lint: ## what the pipeline checks before it tests
	swift format lint --strict --configuration .swift-format --recursive Sources Tests
	node --test scripts/release.test.mjs

format: ## format the Swift sources
	swift format --in-place --configuration .swift-format --recursive Sources Tests

check: lint test ## lint, test and compile the app with warnings as errors, as the pipeline does
	OUT_DIR=build/check SWIFTFLAGS=-warnings-as-errors scripts/build-app.sh
	@rm -rf build/check # only a compile check: leave no second copy of the app for Spotlight to list

# ---------- other ----------

theme: ## regenerate the boot menu theme in Resources/theme (PREVIEW=1 with UNIFONT=<unicode.pf2> also renders assets/boot-menu.png)
	scripts/make-theme.sh $(if $(PREVIEW),--preview assets/boot-menu.png --unifont $(UNIFONT))

icons: ## render the icon again from assets/icon-app.svg (Chrome or librsvg)
	scripts/make-icons.sh

fixture: ## regenerate Tests/Fixture.swift, the synthetic Ventoy package of the tests (needs xz: brew install xz)
	scripts/make-test-fixture.sh

screenshot: ## render assets/screenshot.png from the real window
	scripts/make-screenshot.sh

clean: ## remove what the builds made
	rm -rf build .build

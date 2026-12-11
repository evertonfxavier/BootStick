# Contributing to BootStick

Thanks for helping. Bug reports, ideas and pull requests are all welcome.

## Before you start

- For a bug, open an issue with the template; for a larger change, open an issue first so we can agree on the shape
  before you write it.
- For a security problem, **do not open an issue**: see [SECURITY.md](SECURITY.md).

## What you need

- macOS 13 or later with the Xcode **Command Line Tools** (full Xcode is not needed: the app is built with `swiftc`,
  see the README, "Why swiftc").
- Node.js, only to run the tests of the release numbering script.
- A spare USB stick, if you change what is written to the disk (see below). Everything else is tested without one.

## The workflow

`make` lists every target. The ones you will use:

```bash
make run        # build the app and open it
make test       # every test, warnings are errors
make check      # everything the pipeline checks: format, tests and a warnings-as-errors build
make format     # format the Swift sources
make screenshot # render assets/screenshot.png from the real window
make theme      # regenerate the boot menu theme (Resources/theme) from scripts/theme and assets/theme/fonts
```

A pull request should pass `make check`. The pipeline runs the same on every pull request.

## Layout

| Where | What |
| --- | --- |
| `Sources/Core` | everything that is not a view or the command line: layout, MBR, the Ventoy package, disks, the installer, elevation. No SwiftUI here, so it is testable. |
| `Sources/Core/Localization` | every text the user reads, in English, Portuguese and Spanish side by side |
| `Sources/CLI` | the command line (`bootstick …`), also what the app runs as administrator |
| `Sources/App` | the SwiftUI window |
| `Tests/` | the test runner, the unit tests and the end-to-end tests on disk images |
| `scripts/` | build, test, disk image, notarization, icons, release numbering; `scripts/theme` makes the boot menu theme |
| `Resources/theme/` | the generated boot menu theme, committed (change `scripts/theme`, then `make theme`) |
| `assets/` | the icon, as SVG, and the screenshot |

## Rules of thumb

- **This tool erases disks. Never run a test against a real one.** The end-to-end tests attach a raw disk **image**
  (`hdiutil`) and install into it; that exercises the whole write path except the device itself. Keep new tests there.
- **A change to what is written** (the layout, the MBR, the partition table, the order of the steps) must say, in the
  pull request, which stick you tried it on, from which macOS, and whether a PC booted it. Disk images cannot prove
  that. The golden test of the partition table (`Tests/LayoutAndMBRTests.swift`) exists so such a change is deliberate.
- **Safety checks only get stricter.** Do not loosen what `DiskSafety` refuses or the size confirmation without a
  reason in the pull request and a test that shows the new boundary.
- **Tests come with the change.** If it is hard to test, say why in the pull request.
- **No new dependency** without a reason in the pull request. The app has none: only Apple frameworks.
- **Keep the pull request small and about one thing.** Commit messages in the imperative ("Refuse disks with a mounted
  system volume").
- **Texts the user reads go in `Sources/Core/Localization/L.swift`**, in English, Portuguese and Spanish side by side
  (it does not compile with a language missing; a test checks the arguments agree, and another looks for a text left in
  the views). Use `L.something.string` (or `.format(...)` for a text with `%@`). To add a language: a case in the
  language list, a text in every `L` member, and a `Resources/<language>.lproj/InfoPlist.strings`. Code, comments and
  docs are in English.

## Releases

Merging into `main` publishes a release; the patch number is automatic. Only a change to the major or minor number in
`VERSION` is a decision for the maintainer. See [docs/RELEASING.md](docs/RELEASING.md).

## License

By contributing you agree that your contribution is licensed under the [MIT License](LICENSE).

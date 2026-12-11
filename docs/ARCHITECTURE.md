# Architecture

```text
Sources/
  Core/           everything that is not a view or the command line: it is also what the tests compile, so it cannot reach the UI
    Layout        DiskLayout: where the partitions go for any disk size, MBR or GPT (pure)
    MBR           builds and reads sector 0: boot code, the stick's identity, partition table (pure)
    GPT           CRC-32, GUIDs, the GPT header and tables, primary and backup (pure)
    Assets        VentoyAssets: the three blobs of the Ventoy package, validated; GRUB's area per partition style
    PackageStore  the latest release (GitHub API), download, SHA-256, extraction, cache
    XZ            .xz decompression through the Compression framework (macOS ships no `xz`)
    FAT16         a small FAT16 reader/editor for the EFI partition (find, read, delete, rename), on any BlockStore
    VentoyEFI     what the EFI partition says (version, Secure Boot) and the Secure Boot switch
    StickInfo     what a stick says about itself, read from the raw disk
    Disks         DiskInfo, `diskutil` parsing, DiskSafety (what is refused) and the size confirmation
    RawIO         offset-based reads and writes on /dev/rdiskN or an image file
    Installer     install, update, verify and info: the steps and the read-back check
    ISOCopier     copies images onto the stick's volume with a SHA-256 read-back
    VentoyConfig  the ventoy.json model (the stick's menu and plugins) and its validation
    BootTheme     the BootStick look of Ventoy's boot menu: /ventoy/theme, menu_class and menu_tip in ventoy.json
    Elevation     runs a command as administrator through osascript
    Shell         runs an external binary (stdout and stderr read in parallel)
    Localization/ L and LConfig: every text, in English, Portuguese and Spanish side by side
  CLI/            `bootstick …`: the command line, and the progress file the app reads
  CLIMain/        main.swift of the standalone command line (the app has its own)
  App/            the SwiftUI window: model, views, the ventoy.json editor, and main.swift that picks window or command line
Tests/            the test runner, unit tests, end-to-end tests on disk images, Fixture.swift (a synthetic Ventoy package)
Resources/theme/  the generated boot menu theme (PNGs, the Inter bitmap font), committed; copied into the app
scripts/          build, test, disk image, notarization, icons, screenshot, release numbering, scripts/theme (its generator)
assets/           the icon, as SVG, the screenshots, and the fonts the theme is made from (assets/theme/fonts)
```

## What an installation writes

BootStick reproduces what Ventoy's own installer does on Windows and Linux, from the files of the official Linux package
(`boot.img`, `core.img`, `ventoy.disk.img`). It was learned by reading Ventoy's open installer scripts and tools; the code
here is written again, not copied. 512-byte sectors:

| | MBR (default) | GPT |
| --- | --- | --- |
| sector 0 | `boot.img` (boot code), a fresh disk signature, the stick's identity, the partition table | the same, with one protective `0xEE` entry and `boot.img`'s kernel sector set to 34 |
| sectors 1–33 | GRUB (it starts at 1) | the GPT header and 128 entries of 128 bytes |
| GRUB `core.img` | sectors 1–2047, padded with zeros | sectors 34–2047 (its first 2014 sectors), with the byte that locates its second part changed from 2 to 35 |
| partition 1, from sector 2048 (1 MiB) | type `07`, active, formatted exFAT by `diskutil eraseVolume` | "Ventoy", Microsoft basic data, exFAT |
| partition 2, 65 536 sectors (32 MiB) | type `EF`, `ventoy.disk.img`: FAT16 `VTOYEFI` | "VTOYEFI", Microsoft basic data with the "do not automount" attribute |
| after partition 2 | the optional reserve (`--reserve`), never touched | the optional reserve, then the backup table and header (33 sectors) |

Partition 2 starts on a 4 KiB boundary, as close to the end as the reserve allows. MBR entries carry real CHS values when
they fit (cylinder ≤ 1023) and `FE FF FF` when they do not. The first MiB is written whole (zeros where nothing goes), so
nothing of an old table or GRUB survives in it; on an MBR stick whose tail is not covered by partition 2, the last 34
sectors are zeroed so an old GPT's backup header cannot confuse the system.

**The stick's identity** is 16 random bytes in sector 0 at offset 384. Ventoy's tools and its Windows boot path use it to find
the right disk once an ISO is running. **Sectors 2040–2047** hold data Ventoy keeps between versions.

The golden test in `Tests/LayoutAndMBRTests.swift` pins the exact bytes of the MBR partition table for a 31.5 GB stick: the
layout of a stick that was written by hand with `dd` while this project was being designed. Neither that stick nor the
output of this project has been booted on real hardware yet (see the README, "Known limits").

## Secure Boot support

Ventoy's EFI partition keeps the real GRUB as `/EFI/BOOT/grubx64_real.efi` and boots it through a signed shim
(`BOOTX64.EFI`), with a key manager and the key to enroll. That is "Secure Boot support on": it is how the stick's state is
told, by whether `grubx64_real.efi` exists. Turning it off puts the real GRUB at `BOOTX64.EFI` (and `BOOTIA32.EFI` for
32-bit firmware) and removes the shim, the key manager and the key.

BootStick does that on a **copy of the EFI image, before writing** (`VentoyEFI.imageWithoutSecureBoot`), with its own FAT16
editor (`FAT16Volume`): delete the shim and friends, rename the real GRUB's directory entry. It never creates clusters, so
it cannot fragment or run out of space. The write path is then the normal one, and `verify` compares the disk with the
image that matches the stick's own setting. The tests build FAT16 images, run the switch on them, and ask the system's
`fsck_msdos` whether the result is a sound filesystem; when the official Ventoy image is in the cache it is converted too.

## The operations

**Install** (erases): validate the disk → build sector 0 (and the GPT, for GPT) → unmount → write the first MiB → copy the EFI
image → write the backup GPT or zero the tail → `fsync` → wait for the kernel to show partition 1 with the expected size →
`diskutil eraseVolume ExFAT` → read everything back and compare (`verifyChecks`).

**Update** (keeps the ISOs): `StickInfo.read` proves it is a Ventoy stick (partition 1 at 1 MiB, partition 2 of 32 MiB inside
the disk, the `VTOYEFI` label on its first sector; for GPT, valid CRCs and names) and reads its Ventoy version, style and
Secure Boot state. If it already has this version or a newer one and Secure Boot is not being changed, **nothing is written**
(unless forced). Otherwise: rewrite the first 440 bytes of sector 0 (boot code) keeping the **identity** (a stick without
one gets one), the **disk signature and the partition table**; rewrite GRUB; put **sectors 2040–2047** back; write the EFI
image; for GPT set the EFI attribute and repair both CRCs; move the active flag back to partition 1 if an old tool left it on
partition 2. Partition 1 is never written. The same read-back check follows.

**Verify** (read only): compares the table (MBR, or GPT with its backup), the boot code, GRUB (up to sector 2039: the rest is
Ventoy's own), the stick's identity and the whole EFI partition with the package. **Info** prints what `StickInfo` read.

Every check has a stable `id`; the localized `name` and `detail` are for the person.

## Copying ISOs

`ISOCopier` copies each file to a hidden temporary name next to its destination, hashing the source while it reads; flushes
it to the device (`F_FULLFSYNC`); reads it back **without the cache** (`F_NOCACHE`) and compares the SHA-256; and only then
renames it into place. A failure or a cancel removes the temporary file, so Ventoy never lists a half-written image and a
file being replaced is untouched until the swap. It writes through plain file descriptors, so no extended attributes are
copied and no `._` files appear. Free space is asked from `statfs` (the system caches the capacity resource value), and a
replacement needs its full size free, because the old copy stays until the swap. It needs no administrator rights: the
volume belongs to the person.

## The ventoy.json editor

`VentoyConfig` wraps the parsed JSON so unknown keys and unknown `control` entries survive a save. It validates what Ventoy's
documentation states (paths start with `/`, folder paths have no trailing slash, the allowed values of each option), refuses
to touch a file it cannot parse strictly (comments and trailing commas make Ventoy's simple parser fail), writes UTF-8 with
no BOM and no `\/` escapes, atomically, and keeps the previous file as `ventoy.json.bootstick-backup`. The view
(`ConfigEditorView`) is shown in a sheet for the stick's mounted data volume.

## The boot menu theme

Ventoy reads `/ventoy/ventoy.json` on the data partition and, from its `theme` section, a GRUB theme (`theme.txt`, images,
`.pf2` fonts) on that same partition. `BootTheme` uses that supported route, so nothing in Ventoy's own EFI partition is
edited:

| What | Where | Why |
| --- | --- | --- |
| background, cards, selection, scroll bar, footer, icons | `/ventoy/theme/*.png`, `theme.txt` | the look |
| Inter as a GRUB bitmap font | `/ventoy/theme/fonts/Inter-SemiBold-26.pf2`, `theme.fonts` | GRUB reads only `.pf2` (1 bit per pixel) |
| one icon per kind of image | `menu_class` (file-name keywords → class) and `/ventoy/theme/icons/<class>.png` | Ventoy looks icons up by class; `vtoyiso`, `vtoydir`… are its own |
| a line of facts per image | `menu_tip` (`image` → `tip`), positioned by `left`/`top`/`color` | the only per-image text a theme can show |
| Ventoy's version text moved away | `theme.ventoy_left`/`ventoy_top` = `110%` | it is drawn by Ventoy in a fixed place |

`BootTheme.apply` reads `ventoy.json` first (a file it cannot parse stops everything before a file is written), writes the
theme folder, merges the sections (the person's `menu_class` entries stay first because Ventoy gives earlier entries
priority; hand-written tips are never replaced: only lines matching the generated format are), saves with the editor's
atomic write and a backup, and removes the `._*` sidecar files macOS makes on exFAT. `refreshInfo` redoes only the lines;
`remove` takes out what `apply` added.

**The generator.** `scripts/theme/main.swift` (`make theme`) draws every PNG with CoreGraphics, builds the `.pf2` from
`assets/theme/fonts/Inter.ttf` with its own PF2 writer, and writes `Resources/theme/`, which is committed so a normal build
needs no fonts or generator. The layout numbers there (menu at 18% / 23% of the screen, 80 px items, 7 visible) must match
`BootTheme.themeText()`, because the background has the logo, the waves and the info bar painted around them. With
`--preview` it also composes `assets/boot-menu.png`, drawing the names with the generated `.pf2` and the info line with
Ventoy's own `unicode.pf2` (extract it from the Ventoy package: it is xz-compressed). The tests check that every file the
`theme.txt` names exists, the sizes the layout expects, and the structure of the `.pf2`.

**What is not verified:** no GRUB has rendered it. The properties used were checked to exist in the strings of Ventoy's GRUB
binary, which proves the names, not the behaviour.

## Disks and images

`Target` is `.disk("disk4")` or `.image(url)`. A disk goes through `DiskUtil.info` and `DiskSafety.check` (whole disk,
external or removable, physical, 512-byte sectors, not a system volume) and the size confirmation, then is written through
`/dev/rdisk4`. An image is a plain file written the same way; for the formatting step it is attached with
`hdiutil attach -nomount` and handled as the disk it then is. That is how the end-to-end tests run the real write path,
`diskutil` included, without hardware, and how macOS itself is asked what it makes of the partition table that was written.

## Running as administrator

The window writes to a raw disk only through its own binary. `AppModel.start()` builds the argument list of `BootStick install
disk4 --package … --confirm-size … --progress-file …` and runs it through `Elevation.runAsAdmin`, which is `osascript` with
`do shell script … with administrator privileges`: the macOS prompt is the consent, nothing is installed, nothing keeps
running as root. `Sources/App/main.swift` decides at launch: a CLI verb as first argument means command line, anything
else opens the window. The root process writes one JSON object per line to the progress file (`phase`, `fraction`,
`message`, and at the end `mountPoint`, `version`, and for updates `from` and `wrote`, or an `error`), and the window polls it.
Reading a stick (`info --json`) needs the same prompt, because the raw disk is root-only.

The download, the SHA-256 check and the unpacking happen in the window's process, **before** the prompt; the root process
only receives a directory of validated files.

## Why one test runner of our own

`swift test` cannot evaluate a package manifest with every Command Line Tools release, so the tests are an ordinary
executable (`Tests/main.swift` and a small `Harness.swift`) compiled with `swiftc` together with `Sources/Core` and
`Sources/CLI`, run by `scripts/test.sh`. `scripts/make-test-fixture.sh` builds the synthetic Ventoy package the tests
unpack, and `Tests/FATSupport.swift` builds FAT16 images, so no test needs the network.

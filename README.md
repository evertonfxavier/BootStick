# BootStick

<img src="assets/icon-app.svg" width="96" align="right" alt="BootStick icon">

[![CI/CD](https://github.com/evertonfxavier/bootstick-mac/actions/workflows/pipeline.yml/badge.svg?branch=main)](https://github.com/evertonfxavier/bootstick-mac/actions/workflows/pipeline.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Make a multi-ISO boot stick in the **[Ventoy](https://www.ventoy.net/) format** from a Mac. **BootStick is based on
Ventoy**: Ventoy, by longpanda, does the actual booting.

Ventoy's own installer only exists for Windows and Linux. BootStick does on macOS what that installer does, using the files
of the official Ventoy release: you install once, then copy ISOs onto the stick and pick one from a menu when a PC boots
from it.

<p align="center"><img src="assets/screenshot.png" width="460" alt="The BootStick window: the stick, what to do, the Ventoy version and the Install button"></p>

- **Install:** erases a USB stick and sets it up as a Ventoy stick: GRUB, a 32 MB EFI partition and an exFAT partition for
  your ISOs. **MBR or GPT**, **Secure Boot support on or off**, a volume name of your choice and optional free space at the
  end of the stick.
- **Update:** swaps the Ventoy boot files of a stick you already have and **keeps your ISOs**. It skips the write when the
  stick is already up to date, and keeps the stick's Secure Boot setting unless you change it.
- **A boot menu of its own:** the stick shows a dark, modern menu with icons, a scrolling list, key hints in your language
  and a line of facts about the highlighted image. See [The boot menu](#the-boot-menu).
- **Copy ISOs:** copies images onto the stick's volume, checks each one with **SHA-256** (it reads the copy back), never
  leaves a half-copied file for Ventoy to list, and creates no `._` files. No password needed.
- **Settings:** an editor for the stick's `ventoy.json`: menu options, theme, menu names, automatic install and persistence
  entries. Anything it does not know is kept as it is.
- **Verify and info:** compares a stick with the official package byte by byte, and tells you its Ventoy version, partition
  style and Secure Boot state (read only).
- **Safe by construction:** it refuses anything that is not a whole, external, physical disk; asks for the stick's size back
  before writing; reads everything back after. See [Safety](#safety).
- **Window or command line:** the same binary does both. The window asks for your password or Touch ID only when it is
  time to write to the raw disk.
- **No dependencies:** Apple frameworks only. It downloads the Ventoy release from GitHub, and checks its SHA-256.

The interface is in **English, Portuguese and Spanish**: it follows the system's language (English when the system speaks
none of the three). This document quotes the English names of the buttons.

> **Based on Ventoy.** BootStick is **not** part of, affiliated with or endorsed by the Ventoy project, and it says so
> where you see it: the boot menu, the app's window and About panel, and `bootstick --version` all credit Ventoy. It does not include Ventoy: it downloads
> the official release when you use it. Ventoy is [GPL-3.0](https://github.com/ventoy/Ventoy/blob/master/COPYING);
> BootStick itself is MIT. What BootStick does was learned by reading Ventoy's open scripts and tools, and written again
> in Swift; no Ventoy code is copied.

## The boot menu

<p align="center"><img src="assets/boot-menu.png" width="760" alt="The BootStick boot menu: the BootStick logo, a list of ISOs with icons and a highlighted one, a line with its architecture, type, size and date, and key hints at the bottom"></p>

That is what the PC shows when it boots the stick, instead of Ventoy's plain menu. It is a [GRUB theme](https://www.gnu.org/software/grub/manual/grub/html_node/Theme-file-format.html)
that Ventoy loads from `/ventoy/theme` on the stick, so Ventoy's own files are not touched.

- A card with an icon for each image (Windows, Linux, tools, other), a highlighted one, and a **scroll bar** when there
  are more images than fit.
- The **Inter** font for the names (converted to the bitmap format GRUB reads), **Montserrat** in the logo.
- A footer with the keys Ventoy really answers to (↑↓, Enter, F1 Memdisk, F2 Power, F3 Tree view, F4 Local boot, F5 Tools,
  F6 menu), in English, Portuguese or Spanish.
- **A line of facts for the highlighted image**: architecture (when the file name says it), type, size and date. Ventoy
  shows one static line per image, so BootStick writes them when it installs, when you copy ISOs with it, and when you
  press *Refresh the image info line* in *Settings* (`bootstick theme /Volumes/Ventoy --refresh`) after adding files by hand.
- Credit to Ventoy under the logo. Ventoy's own version text is moved off the screen by the theme.

It is **always applied** when you install from the window (the command line has `--no-theme` for the rare case), and it can
be added to or taken off a stick you already have: *Settings > Apply the BootStick boot menu look*, or `bootstick theme <volume>` /
`bootstick theme <volume> --remove`. A stick that cannot take the theme still boots with Ventoy's own menu.

> The picture above is a **preview rendered from the theme's own images and font**, not a photograph of a PC: it has not
> been booted on real hardware by the project yet (see [Known limits](#known-limits)). It was made with
> `make theme PREVIEW=1 UNIFONT=<unicode.pf2>`, see [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#the-boot-menu-theme).
> What GRUB's theme format cannot do is not in it: there are no per-image logos or detail panel, and the list shows
> file names (one line each).

## Install

Download the disk image of the [latest release](https://github.com/evertonfxavier/bootstick-mac/releases/latest):
`BootStick-v<version>.dmg` (macOS 13 or later, Apple silicon and Intel). Open it and drag BootStick to Applications.

**If macOS refuses to open the app** (a build that was not notarized, see [docs/RELEASING.md](docs/RELEASING.md)): run
`xattr -dr com.apple.quarantine /Applications/BootStick.app` once, or use *System Settings > Privacy & Security > Open
Anyway*.

## Use it

**The window.** Plug in the stick, open BootStick and pick it. Then choose:

- *Install*: erases everything and sets Ventoy up. Confirm, then enter your password or Touch ID.
- *Update*: keeps the ISOs. *Check the stick* shows what it has and whether there is something newer.
- *Copy ISOs*: pick the files (`.iso`, `.wim`, `.img`, `.vhd`, `.vhdx`, `.efi`), optionally a folder on the stick, and copy.
- *Settings*: edit the Ventoy menu and plugins, and add the BootStick look to a stick or refresh its image info line.

**Then, on a PC:** boot from the stick (usually F12, F11, F8 or Esc opens the boot menu). Ventoy lists the ISOs; pick one.
With Secure Boot on, Ventoy asks once to enroll its key (*Enroll Key* in the blue screen), or install with Secure Boot
support off and turn Secure Boot off in the PC's firmware.

**The command line.** The app's binary is also the tool: `/Applications/BootStick.app/Contents/MacOS/BootStick`, or
`build/bootstick` after `make app`. Shown here as `bootstick`:

```sh
bootstick list                                   # the external disks it could use
bootstick fetch                                  # download the latest Ventoy into the cache
sudo bootstick install disk4 --label Ventoy      # asks you to type "disk4" before it erases anything
sudo bootstick install disk4 --gpt --no-secure-boot --reserve 2048
sudo bootstick info    disk4                     # Ventoy version, partition style, Secure Boot (read only)
sudo bootstick update  disk4 --confirm-size 31457280000
sudo bootstick verify  disk4                     # read only
bootstick copy debian.iso win11.iso --to /Volumes/Ventoy/ISO   # no sudo; --overwrite, --no-verify
bootstick theme /Volumes/Ventoy                  # the BootStick boot menu on a stick you already have (--refresh, --remove)
bootstick install test.img --create-size 600     # no hardware: build the layout in a file
```

`--confirm-size` is the size in bytes shown by `bootstick list`; scripts use it instead of the typed confirmation.
`bootstick help` has the rest.

## What it writes

512-byte sectors, as Ventoy's installer does:

| | MBR (default) | GPT |
| --- | --- | --- |
| sector 0 | boot code of `boot.img` + the stick's identity + partition table | the same, with one protective `0xEE` entry |
| sectors 1–33 | GRUB's `core.img` starts at 1 | the GPT header and its 128 entries |
| GRUB | sectors 1–2047 | sectors 34–2047 (and `boot.img` points at 34) |
| data, from 1 MiB | type `07`, active, **exFAT** (formatted by `diskutil`) | partition "Ventoy", exFAT |
| EFI, 32 MiB | type `EF`, FAT16 `VTOYEFI` | partition "VTOYEFI" (no-automount flag) |
| end of the disk | the optional reserve, never touched | the optional reserve, then the backup GPT |

The stick's identity is 16 random bytes in sector 0 (offset 384) that Ventoy and the Windows boot path use to find the right
disk again. Sectors 2040–2047 hold data Ventoy keeps between versions: an update puts them back. With Secure Boot support
off, the EFI partition has the real GRUB as `BOOTX64.EFI` (and `BOOTIA32.EFI`) and no signed shim, key manager or key to
enroll. More in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## What is not covered, compared with Ventoy's own installer

- **Non-destructive install** (`-n`, shrinking an existing partition) and **installing to disks that are not USB sticks.**
- **Choosing the data filesystem** (it is always exFAT, which Windows, macOS and Linux read and write).
- **Creating persistence files** (they need ext4, which macOS cannot make) and **Plugson**, Ventoy's web editor (a Linux
  program): the built-in *Settings* editor replaces part of it. It covers the `control` options, `theme`, `menu_alias`,
  `auto_install` and `persistence` entries; other sections (`password`, `injection`, `conf_replace`, `dud`,
  `image_list`…) are preserved when you save but not editable. (`menu_class` and `menu_tip` are written by the boot menu
  theme, and preserved too.)
- **4Kn disks** (4096-byte sectors), which the official installer does not support either.

## Safety

BootStick erases a disk, so it is strict about which one:

- It accepts only a **whole disk** (`disk4`, never `disk4s1`) that is **external or removable, physical** and has 512-byte
  sectors. It refuses the internal disk, the system volume, virtual disks and anything it cannot identify, and it does so
  *before* it asks for your password.
- The caller must give back the **size** the person saw (`--confirm-size`, or typing the disk's name in the terminal). If
  the disk is not that size any more, nothing is written.
- It runs as administrator only for the one command that writes or reads the raw disk: no helper is installed and nothing
  stays running. Copying ISOs and editing `ventoy.json` need no administrator rights at all.
- It **reads the disk back** and compares the boot code, GRUB, the partition table and the EFI partition with what it meant
  to write.
- An update first proves the stick is a Ventoy stick (partition layout and the `VTOYEFI` label) and refuses otherwise.
- Ventoy is downloaded over HTTPS and its SHA-256 is checked before anything is unpacked. See [SECURITY.md](SECURITY.md)
  for what that does and does not protect.

## Build it

You need the Xcode Command Line Tools (`xcode-select --install`). Nothing else.

```sh
make app          # build/BootStick.app and build/bootstick
make run          # build it and open it
make dmg          # build/BootStick-v<version>.dmg
make theme        # regenerate the boot menu theme (Resources/theme) from scripts/theme
make test         # every test, warnings are errors
make check        # what the pipeline checks: format, tests, and the whole app compiling without warnings
make              # the rest of the targets
```

`scripts/build-app.sh` takes the version, the architectures (`ARCHS="arm64 x86_64"`) and the signing identity
(`SIGN_IDENTITY`) from the environment; each script says what it reads at the top.

### Why swiftc, and not the Swift Package Manager

The app is built by `swiftc` directly (`scripts/build-app.sh`), and its tests by `swiftc` too (`scripts/test.sh`). The
Command Line Tools of some macOS releases have a Swift Package Manager whose manifest library does not even link, so a
`Package.swift` would not work for people who have no Xcode. The pipeline runs these same scripts, so what is built on a
laptop is what is built there. The tests are a small runner of their own for the same reason.

### The tests

They run without hardware and without the network. Besides the unit tests, the **end-to-end tests attach real raw disk
images** (`hdiutil`), install, update and verify into them, format them with `diskutil` and mount them, so the whole write
path is exercised except the device itself. macOS reads the GPT and the partition scheme of those images, and its own
`fsck_msdos` judges the FAT16 edits behind the Secure Boot switch. A synthetic Ventoy package (`Tests/Fixture.swift`) and a
small FAT16 image builder stand in for the download.

## Known limits

- **The BootStick boot menu has never run in a real GRUB.** The theme uses only properties that Ventoy's GRUB contains and
  its files are checked (sizes, the font's structure, every file the `theme.txt` names), but nobody has seen it render on
  a PC. If the theme does not load, Ventoy shows its own menu; `bootstick theme <volume> --remove` takes it off.
  Moving Ventoy's version text off the screen, the font, and where the info line lands are the parts most likely to need
  a fix.
- **It has not been booted on real hardware by the project yet.** The layout matches what Ventoy's installer writes and
  the tests check it byte by byte, but a disk image cannot prove that a given PC's firmware boots the stick. If yours does
  not, please open an issue with the details the template asks for.
- **A Mac does not boot it:** Apple silicon Macs do not boot x86 ISOs from a Ventoy stick, and Intel Macs only partly.
  The stick is for PCs.
- **MBR sticks go up to 2 TiB;** use GPT above that. The GPT layout is read correctly by macOS in the tests, but UEFI and
  legacy-BIOS firmware differ in how they treat GPT sticks: say which PC if one does not boot.
- **Replacing a file when copying** needs room for the new copy next to the old one (it is swapped in at the end), so on a
  nearly full stick delete the old file first.
- Writing to a real stick through the window (the password prompt and the raw write) is covered by the tests only up to
  the command it runs; that last step is tried by hand.
- The build is signed ad hoc unless the maintainer's certificate is configured, and then notarized (see
  [docs/RELEASING.md](docs/RELEASING.md)).

## Documentation

- [Architecture](docs/ARCHITECTURE.md): what is written, the operations, and how the window runs as administrator
- [Releasing](docs/RELEASING.md): versions, the pipeline, signing and notarization
- [Third-party notices](THIRD_PARTY_NOTICES.md): Ventoy, and the Inter and Montserrat fonts
- [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [License](LICENSE) (MIT)

Issues and pull requests are welcome. For a security problem, see [SECURITY.md](SECURITY.md) and do not open a public
issue.

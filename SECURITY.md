# Security policy

## What to know about BootStick's attack surface

BootStick writes to raw disks, so it is worth knowing exactly what it does and what it trusts. It is not sandboxed:
the sandbox forbids raw disk access, `diskutil` and `hdiutil`.

- **It writes to a whole disk as administrator.** The window app runs its own binary (`BootStick install …`) through
  `osascript … with administrator privileges`, so the macOS password or Touch ID prompt is the consent. No privileged
  helper is installed and nothing stays running as root. Only that one command line runs as root; the network and the
  unpacking happen before, without privileges.
- **It checks the disk before it writes**, as root, again: a whole disk (`diskN`, never a partition), external or
  removable, physical, 512-byte sectors, not the system disk, not a disk with a mounted system volume. The caller must
  also pass the size it showed to the person (`--confirm-size`); if the disk is not that size any more, nothing is
  written. After writing it reads the disk back and compares it with what it meant to write.
- **It downloads Ventoy** from `api.github.com` and `github.com` over HTTPS (https only: a release asset on any other
  scheme is refused) and checks the SHA-256 from the same release (`sha256.txt`, or the digest GitHub reports for the
  asset) before it unpacks anything. Be clear about what that protects: it detects a corrupted or altered download, not
  a compromised Ventoy release or account, which would also change the hash. It refuses to go on without a hash. Only
  three named files are extracted from the archive (`boot.img`, `core.img.xz`, `ventoy.disk.img.xz`), and their size
  and format are validated before use.
- **The package directory is read by the root process.** The app hands it a folder in the user's cache. A local process
  running as the same user could swap the files there between the download and the prompt. What the root process does
  with them is only to copy them to the disk the person chose, after validating their structure, and an attacker
  running as the same user can already do more than that (see "out of scope"). `--package` with a local tarball and no
  `--sha256` is accepted on structure alone, on purpose, for people who built their own.
- **It runs `diskutil`, `hdiutil`, `tar` and `osascript`** from their fixed paths in `/usr`, with arguments passed as
  an array, never through a shell, except for the one `do shell script` line of the administrator prompt, where every
  argument is single-quoted (tested against a real `/bin/sh`).
- **Copying ISOs and editing `ventoy.json` run with no administrator rights**, as the person, on the stick's mounted
  volume. The copy goes to a hidden temporary file and is renamed into place only after a SHA-256 read-back, and a folder
  name the person types is refused if it is absolute or contains `.` or `..` components, so a copy cannot leave the stick.
  The editor writes only `/ventoy/ventoy.json` (and one backup next to it) on that volume.
- **The boot menu look writes to the stick's data volume**, as the person (or as root during an install, onto the volume it
  has just made): `/ventoy/theme/` and the `theme`, `menu_class` and `menu_tip` sections of `ventoy.json`. The theme files
  come from the app's own bundle. It never touches Ventoy's EFI partition or boot code.
- **Turning Secure Boot support off edits a temporary copy of the EFI image**, with BootStick's own FAT16 code, never the
  disk. The package is read from the user's cache folder and the copy is made in a temporary folder with a random name that is removed
  afterwards. A stick's own FAT16 partition is read (never written) when its version or Secure Boot state is asked for.
- **Reading a stick needs the raw disk**, so `info` and `verify` on a real disk ask for administrator rights too, even though
  they write nothing.

## Supported versions

Only the [latest release](https://github.com/evertonfxavier/bootstick-mac/releases/latest) gets fixes.

## Reporting a vulnerability

Please **do not open a public issue** for a security problem. Use GitHub's private reporting instead: *Security* tab >
*Report a vulnerability* ([direct link](https://github.com/evertonfxavier/bootstick-mac/security/advisories/new)).

Helpful in a report: the BootStick version, the macOS version and chip, what an attacker needs (a malicious release? a
local process? a crafted disk image?), and steps to reproduce.

This is a volunteer project: expect an answer within about a week, and a fix as soon as it can be made and tested.
Reporters are credited in the release notes unless they prefer not to be.

Things that are **in scope**: a way to make BootStick write to a disk the person did not choose (a different disk, a
partition, the system disk, a size confirmation that does not hold), a way to run something as root other than the one
command it is meant to, a download or unpacking that accepts what it should refuse, anything that makes it leak data off
the machine.

Things that are **out of scope**: other processes running as the same user (they can already do what BootStick can,
including running `diskutil eraseDisk` themselves), a compromised Ventoy release or GitHub account, and the ad hoc
signature of unofficial builds. Problems in Ventoy itself belong to [the Ventoy project](https://github.com/ventoy/Ventoy).

# Releasing

`.github/workflows/pipeline.yml`:

| On | What happens |
| --- | --- |
| a pull request | the app is format-checked, tested (including the end-to-end tests on disk images), built (universal) and put in a disk image. The image comes out as an artifact of the run. |
| a push to `main` | the same, then a GitHub release `v<major>.<minor>.<patch>` with the disk image and `SHA256SUMS.txt`. |

The version: the file `VERSION` holds `major.minor.patch`; only the first two numbers are chosen by hand. On `main` the
patch counts up from the releases that already exist, so a merge never needs a version bump (`scripts/release.mjs`,
tested by `scripts/release.test.mjs`). The same number goes in the app (`Info.plist`, by `scripts/build-app.sh`).

**Signing and notarization** switch on by themselves when these repository secrets exist (*Settings > Secrets and
variables > Actions*), and only for a push to `main`: a pull request never gets the secrets, not even one from this
repository, and each secret goes only to the step that uses it. Without them the release still builds, signed ad hoc.
If the secrets are there but the certificate cannot be imported, the run fails instead of releasing an ad hoc build.

| Secret | What |
| --- | --- |
| `MACOS_CERTIFICATE` | the *Developer ID Application* certificate, exported as `.p12` and base64 encoded: `base64 -i certificate.p12 \| pbcopy` |
| `MACOS_CERTIFICATE_PASSWORD` | the password chosen when exporting it |
| `NOTARY_APPLE_ID` | the Apple ID that belongs to the developer account |
| `NOTARY_TEAM_ID` | the ten characters of the team |
| `NOTARY_PASSWORD` | an [app-specific password](https://support.apple.com/102654) for that Apple ID |

The macOS runner is `macos-15`. To try another image without a commit, set the repository variable `MACOS_RUNNER`.

## Before the first release

1. Create the repository and push `main`. The first push publishes `v0.1.0`.
2. Turn on *Security > Private vulnerability reporting* (`SECURITY.md` points there).
3. Optionally add the five secrets above; without them the app is ad hoc signed and users need the `xattr` command
   from the README.

## Building a release by hand

```bash
ARCHS="arm64 x86_64" BOOTSTICK_VERSION=0.1.0 scripts/build-app.sh
scripts/make-dmg.sh
# with a Developer ID certificate in the keychain:
SIGN_IDENTITY="Developer ID Application: …" ARCHS="arm64 x86_64" scripts/build-app.sh
NOTARY_APPLE_ID=… NOTARY_TEAM_ID=… NOTARY_PASSWORD=… scripts/notarize.sh build/BootStick.app
scripts/make-dmg.sh && scripts/notarize.sh build/BootStick-v0.1.0.dmg
```

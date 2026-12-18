# Releasing MigMouse

MigMouse is distributed outside the Mac App Store. Use Developer ID signing and Apple notarization when an authorized signing identity is available. An explicitly labeled ad hoc build is also supported when no developer account is available; users must approve its first launch manually.

## Without a developer account

```sh
./scripts/release_adhoc.sh
```

This runs the unit tests, builds for Apple silicon and Intel without requesting an Apple account, applies an ad hoc signature, checks both architectures and the bundled license, and verifies the ZIP after extraction. Outputs are kept separate from notarized artifacts:

```text
dist/v<VERSION>-adhoc/MigMouse-v<VERSION>-adhoc.zip
dist/v<VERSION>-adhoc/MigMouse-v<VERSION>-adhoc.zip.sha256
```

The ZIP includes bilingual `INSTALL.txt` instructions. Describe it as **ad hoc signed, not notarized** in release notes and include the [installation instructions](INSTALL-ADHOC.txt). An ad hoc signature verifies integrity, not publisher identity, and will not pass the Developer ID Gatekeeper checks below. Changing to this signature, and subsequent ad hoc updates, may require users to remove and re-add Accessibility and Input Monitoring permissions. Managed Macs may disallow manual approval.

Follow the source-distribution requirements under **Publish** for ad hoc builds as well. Do not replace an existing notarized asset with an ad hoc package under the same filename.

## Expired or revoked certificates

[Apple documents](https://developer.apple.com/help/account/certificates/create-developer-id-certificates) that an expired membership or certificate does not normally prevent installation of an app correctly signed while its Developer ID certificate was valid. A **revoked** Developer ID certificate prevents installation and launch. Inspect a failing app with `codesign --verify --deep --strict --verbose=2`: `CSSMERR_TP_CERT_REVOKED` means revocation, not expiration.

Neither an Apple Development certificate nor a self-signed certificate replaces Developer ID for notarization. Obtaining a new Developer ID certificate requires Apple Developer Program membership and an authorized account. Do not reuse a revoked identity or assume that an old stapled ticket restores its validity.

Changing from Developer ID to ad hoc signing changes the app's code identity even when its bundle identifier and installation path stay the same. Old Accessibility or Input Monitoring entries can remain enabled in System Settings while TCC rejects the current binary. If logs report `Failed to match existing code requirement` for MigMouse, quit all copies, use the app-scoped reset commands in [INSTALL-ADHOC.txt](INSTALL-ADHOC.txt), then let the user grant access to the installed version and relaunch it. Do not reset all applications, edit the TCC database, or pretend that a successful signature integrity check proves that privacy permissions have been granted.

## Prerequisites

- An active Apple Developer Program membership
- Xcode signed in to the release team's Apple Account
- Permission for Xcode to manage Developer ID certificates
- Developer team ID `W7QQ8937A7`, or set `MIGMOUSE_TEAM_ID` to another team

No Apple Account password, app-specific password, certificate, or private key belongs in this repository. Xcode retrieves the signing identity and submits the archive using its signed-in account.

## Build and notarize

Update `CFBundleShortVersionString` and `CFBundleVersion` in `MigMouse/Supporting/Info.plist`, update `CHANGELOG.md`, then run:

```sh
./scripts/release_macos.sh
```

The script runs unit tests, creates a universal Release archive, signs it with Developer ID, uploads it to Apple, waits for notarization, exports the stapled app, checks it with Gatekeeper, and creates:

```text
dist/v<VERSION>/MigMouse-v<VERSION>.zip
dist/v<VERSION>/MigMouse-v<VERSION>.zip.sha256
```

For a Developer ID release, do not publish an artifact unless all three checks succeed:

- `codesign --verify --deep --strict`
- `spctl` reports `accepted` and `source=Notarized Developer ID`
- `stapler validate` reports that validation worked

## Publish

Build from the release commit with no uncommitted changes to tracked files. Create an annotated tag named `v<VERSION>` from that same commit and publish a GitHub Release with the ZIP and SHA-256 file.

For releases under AGPL-3.0-only, provide the complete corresponding source for the exact binary version at no additional charge. Verify that the release's automatically generated **Source code (zip)** and **Source code (tar.gz)** downloads contain the matching source, Xcode project, build scripts, and `LICENSE`. Add a direct link to that tag's source archive beside the binary download in the release notes, and keep the source available for as long as the binary is offered. Do not substitute a link to the changing default branch.

The app bundle includes the license text at `MigMouse.app/Contents/Resources/LICENSE`; retain it when packaging the app, along with the copyright information and required notices. If a modified version supports remote user interaction over a computer network, section 13 also requires prominently offering those users free access to that version's corresponding source. Earlier releases published under MIT retain their original license and permissions.

Download the ZIP from GitHub again and repeat the signature and checksum checks on the downloaded artifact. For Developer ID releases, also repeat the Gatekeeper and stapler checks; ad hoc builds are not expected to pass those checks. Verify that the bundled `LICENSE` matches the release tag and that the linked source archive can be downloaded.

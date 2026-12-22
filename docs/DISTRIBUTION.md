# Building and distributing Multi-Pascal Mac

**Maintainer:** Amirali Yazdani

Multi-Pascal Mac is a direct-distribution macOS application; it does not need to be published in the Mac App Store. The project includes local DMG scripts and a tag-triggered GitHub Actions release workflow.

## 1. Build a local app and DMG

On macOS with Xcode command-line tools installed, run from the repository root:

```sh
chmod +x BuildMacApp.command PackageDMG.command
./PackageDMG.command
```

The scripts build `Multi-Pascal Mac.app`, generate its `.icns` icon family from `Sources/MultiPascalMac/Resources/AppIcon.png`, and write:

```text
dist/Multi-Pascal-Mac-1.1.0-Amirali-Yazdani.dmg
```

The version can be overridden without editing the scripts:

```sh
VERSION=1.2.0 ./PackageDMG.command
```

The DMG includes the app and an `Applications` shortcut for drag-and-drop installation. Without signing variables, it is an **unsigned development build**; macOS may warn when a user first opens it. Do not present an unsigned development artifact as a signed public release.

## 2. Sign and notarize manually

For the standard trusted direct-distribution path, you need a **Developer ID Application** certificate and Apple notarization credentials. A Developer ID identity is separate from App Store submission.

Find the identity in your Keychain:

```sh
security find-identity -v -p codesigning
```

Look for an identity similar to:

```text
Developer ID Application: Your Name (TEAMID)
```

Store a notary profile (replace placeholders; do not put the password in a script or commit it):

```sh
xcrun notarytool store-credentials "MultiPascalNotary" \
  --apple-id "you@example.com" \
  --team-id "TEAMID" \
  --password "APP_SPECIFIC_PASSWORD"
```

Then build the signed and notarized DMG:

```sh
SIGNING_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE="MultiPascalNotary" \
./PackageDMG.command
```

The script signs the app with the hardened runtime, verifies it, submits it for notarization, staples the app ticket, creates/signs the DMG, submits the DMG, and staples its ticket. If `SIGNING_IDENTITY` is set without `NOTARY_PROFILE`, the result is signed but not notarized. A notary profile without a signing identity is rejected.

## 3. Automated GitHub Releases

The workflow at `.github/workflows/release.yml` runs when a version tag matching `v*` is pushed. For example:

```sh
git tag -a v1.1.0 -m "Multi-Pascal Mac 1.1.0"
git push origin v1.1.0
```

The workflow checks out the tag and:

1. Runs `swift test`.
2. Builds `MPWinCore`, `mpwin`, and `MultiPascalMac` in release configuration.
3. Compares exact output for all six bundled sample programs and runs CLI integration checks.
4. Builds the app and DMG using the version extracted from the tag.
5. Writes a SHA-256 checksum file beside the DMG.
6. Creates a GitHub Release with generated release notes and attaches both files.

### Optional signing secrets

Configure all five of the following in **Repository → Settings → Secrets and variables → Actions** to make the workflow sign and notarize its release:

| Secret | Value |
| --- | --- |
| `MACOS_CERTIFICATE_P12_BASE64` | Base64-encoded Developer ID `.p12` certificate export. |
| `MACOS_CERTIFICATE_PASSWORD` | Password used to export the `.p12`. |
| `APPLE_ID` | Apple Account email used for notarization. |
| `APPLE_APP_SPECIFIC_PASSWORD` | App-specific password for that Apple Account. |
| `APPLE_TEAM_ID` | Developer Team ID associated with the certificate. |

Create the base64 value on a Mac using:

```sh
base64 -i DeveloperIDApplication.p12 | tr -d '\n' | pbcopy
```

Paste the clipboard content into `MACOS_CERTIFICATE_P12_BASE64`. Never commit the certificate, password, keychain, or app-specific password. The workflow creates a temporary CI keychain and removes the temporary certificate export after import.

If any of the five secrets is missing, the workflow deliberately builds and publishes an **unsigned development DMG**. Check the release workflow log and clearly state the signing status in the release description. A signed artifact should be notarized and stapled before public distribution.

## 4. Verify the artifact on macOS

For a signed and notarized build:

```sh
codesign --verify --deep --strict --verbose=2 "Multi-Pascal Mac.app"
spctl --assess --type execute --verbose=4 "Multi-Pascal Mac.app"
xcrun stapler validate "Multi-Pascal Mac.app"
xcrun stapler validate "dist/Multi-Pascal-Mac-1.1.0-Amirali-Yazdani.dmg"
```

The `stapler validate` checks require tickets to have been stapled. Also test the actual downloaded DMG on a separate Mac user account or test machine with normal Gatekeeper settings: mount it, drag the app to Applications, eject it, then launch the app from Applications. Do not tell users to disable Gatekeeper globally.

Verify the SHA-256 checksum with:

```sh
shasum -a 256 dist/Multi-Pascal-Mac-1.1.0-Amirali-Yazdani.dmg
```

Compare the result with the `.sha256` file published alongside the DMG.

## 5. Compatibility and validation boundary

The Swift package deployment target and app bundle minimum are **macOS 14**. The GitHub Actions CI matrix currently builds/tests on `macos-15`, `macos-26`, and `macos-26-intel`. GitHub retired its hosted `macos-14` runner on November 2, 2026, so the current hosted matrix cannot perform a macOS 14 runtime test. Building with a macOS 15 SDK and a macOS 14 deployment target checks deployment compatibility at compile/link time; it does not replace a manual launch test on macOS 14.

The `macos-26` runner is also where CI packages the DMG. The standard `macos-26` label is Apple Silicon (arm64); CI additionally compiles and tests the app on `macos-26-intel`, but the automated release currently publishes only the arm64 DMG. It is not a universal binary. Intel users can build natively from source on an Intel Mac; a separately packaged Intel download would require a second release artifact. GitHub documents the runner architecture labels in its [hosted runner reference](https://docs.github.com/en/actions/reference/runners/github-hosted-runners). GitHub's [macOS 14 runner retirement announcement](https://github.blog/changelog/2026-10-01-github-actions-macos-14-runner-image-retirement/) confirms that the hosted `macos-14` image retired on November 2, 2026. Local app signing, Gatekeeper assessment, notarization, and actual installation should be verified before a public release.

## Apple references

- [Distribute outside the Mac App Store](https://help.apple.com/xcode/mac/current/en.lproj/dev033e997ca.html)
- [Notarizing macOS software before distribution](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)
- [Packaging Mac software for distribution](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution)
- [Create Developer ID certificates](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/)

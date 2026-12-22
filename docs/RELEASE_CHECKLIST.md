# Release checklist

**Maintainer:** Amirali Yazdani

## Before tagging a version

- [ ] Run `swift test` and `swift build -c release` on macOS.
- [ ] Run `Scripts/check-golden.sh .build/release/mpwin` and `Scripts/check-cli.sh .build/release/mpwin`; run `Scripts/benchmark.sh` when profiling changes.
- [ ] Launch the built app and verify editor input/focus, line-number scrolling, search, open/save, compile diagnostics, and window resizing.
- [ ] Verify System / Light / Dark appearance, all four accent colors, and all four editor themes; quit and relaunch to confirm persistence.
- [ ] Verify breakpoint placement and hit counts, pause identity, variable snapshots, channel queue/receiver metadata, watch expressions, Step Into, Step Over, Continue, Stop, and Reset.
- [ ] Verify process selection updates debugger variables and Activity filtering; select a timeline event and confirm that the source line is revealed.
- [ ] Verify that the Output pane explains a paused state even when the program has printed nothing.
- [ ] Capture real screenshots using [`SCREENSHOT_GUIDE.md`](SCREENSHOT_GUIDE.md); review all README image links.
- [ ] Check the app icon in the built app bundle, Finder, and Dock.
- [ ] Review supported-language notes and update `docs/COMPATIBILITY.md` if behavior changed.
- [ ] Review the staged diff for credentials, private files, build output, and unrelated changes.
- [ ] Update `CHANGELOG.md`, `CITATION.cff`, package version metadata, and the DMG version consistently.

## Before a public DMG release

- [ ] Configure the optional GitHub Actions Developer ID / notarization secrets, or clearly identify the artifact as unsigned.
- [ ] Verify the app signature and hardened runtime.
- [ ] Notarize and staple the app and DMG when signing credentials are configured.
- [ ] Validate stapled tickets and run Gatekeeper assessment.
- [ ] Install the downloaded DMG on a separate macOS user account or test Mac with standard Gatekeeper settings.
- [ ] Generate and publish the SHA-256 checksum.
- [ ] Confirm that the GitHub Release includes the DMG, checksum, generated release notes, minimum macOS version, and source/license links.

## Publish an automated release

1. Merge the tested release changes to the default branch.
2. Create and push an annotated semantic-version tag, for example:

   ```sh
   git tag -a v1.1.0 -m "Multi-Pascal Mac 1.1.0"
   git push origin v1.1.0
   ```

3. The `Publish macOS release` workflow runs tests, exact golden-output and CLI integration checks on `macos-26`, builds all products, packages the DMG, calculates SHA-256, and creates a GitHub Release with generated notes.
4. Without all five signing secrets, the workflow publishes an unsigned development DMG. With the secrets present, it imports the Developer ID certificate, signs the app, notarizes/staples the app and DMG, then publishes the signed artifact.

The five repository Actions secrets are `MACOS_CERTIFICATE_P12_BASE64`, `MACOS_CERTIFICATE_PASSWORD`, `APPLE_ID`, `APPLE_APP_SPECIFIC_PASSWORD`, and `APPLE_TEAM_ID`. See [`DISTRIBUTION.md`](DISTRIBUTION.md) for certificate preparation and local verification.

# Releasing Holler

Push a tag `vX.Y.Z` on `main`. `.github/workflows/release.yml` calls the shared workflow in
[fermium-kit](https://github.com/Fermium/fermium-kit), which tests, signs, notarises, makes the GitHub Release,
publishes to fermium.ltd.uk and bumps the cask. How it works, the secrets and local signing are in the kit's
[docs/RELEASING.md](https://github.com/Fermium/fermium-kit/blob/main/docs/RELEASING.md).

What is specific to Holler:

- The name lives in `Sources/AnnouncerCore/Brand.swift`. `scripts/build-app.sh` fills `Resources/Info.plist` from it
  (`__NAME__`, `__SLUG__`, `__BUNDLE_ID__`), so the plist in the repo is a template that the release still stamps with
  the version and build number.
- `packaging/release.conf` names the app and the artifact stem (`Holler`).
- The Kokoro models (about 93 MB) are not in git. `scripts/fetch-kokoro.sh` downloads the pinned release, checks its
  SHA-256 and the build copies the English voices into `Contents/Resources/Kokoro`.
- `Resources/App.entitlements` allows Apple Events, which pause and resume Music and Spotify under the hardened runtime.
- `SPARKLE_ED_KEY` is Holler's own EdDSA key; the public half is `SUPublicEDKey` in `Resources/Info.plist`, and the
  private half also lives in the login keychain (`generate_keys --account holler`).
- Release notes come from `RELEASE_NOTES.md`, one `## X.Y.Z` section per release.
- The cask is `packaging/homebrew/holler.rb`.

Locally, from the repo root, with the identity and the `fermium-notary` profile in the login keychain:

    SIGN_IDENTITY="Developer ID Application: <the Fermium identity>" NOTARIZE=0 .build/checkouts/fermium-kit/scripts/package-release.sh 1.2.3

then notarise the app and the DMG with `xcrun notarytool submit ... --keychain-profile fermium-notary` and staple both.

Launch a build from an agent or script with a clean environment, so it outlives the session that started it:

    env -i HOME=$HOME USER=$USER LOGNAME=$LOGNAME PATH=/usr/bin:/bin:/usr/sbin:/sbin TMPDIR=$TMPDIR /usr/bin/open -a ~/Applications/Holler.app

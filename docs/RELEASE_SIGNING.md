# Releasing, signing and Homebrew

Same setup as redtick: the macOS app is signed with the **Developer ID
Application** certificate from a `.p12` secret, notarized with an App Store
Connect API key and stapled. Without the secrets (forks) the `.dmg` is unsigned.

## Release

1. Set `version:` in `pubspec.yaml` and tag: `git tag v1.0.0 && git push origin v1.0.0`.
2. `release.yml` runs the tests, builds the universal app, signs, notarizes and
   attaches `hue-configurator-v1.0.0.dmg` to a **draft** GitHub Release.
3. Publish the draft. `update-cask.yml` then writes the new `version` and
   `sha256` into `Casks/hue-configurator.rb` on the default branch.

## Repository secrets

The same values as redtick work (the certificate and API key are account-wide).

| Secret | Contents |
|---|---|
| `MACOS_CERT_P12_BASE64` | base64 of the Developer ID Application `.p12` (certificate and key) |
| `MACOS_CERT_PASSWORD` | that `.p12`'s password |
| `MACOS_KEYCHAIN_PASSWORD` | any random string (temporary CI keychain) |
| `ASC_KEY_P8_BASE64` | base64 of the App Store Connect API key `.p8` |
| `ASC_KEY_ID` | its Key ID |
| `ASC_ISSUER_ID` | its Issuer ID |

`gh secret set MACOS_CERT_P12_BASE64 --repo syky27/hue-configurator --body "$(base64 -i DeveloperID.p12 | tr -d '\n')"`

The bundle id stays `io.github.syky27.hueSetup`: changing it would move where
the app keeps its pairing, backups and undo history. Developer ID signing does
not need it registered.

## Check a release

- `codesign --verify --deep --strict --verbose=2 "Hue Configurator.app"`
- `spctl -a -vvv -t install "Hue Configurator.app"` says *Notarized Developer ID*
- `xcrun stapler validate` on the app and the `.dmg`

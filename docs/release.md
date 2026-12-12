# Release (Developer ID + notarization)

`.github/workflows/release.yml` builds Kore on a GitHub-hosted macOS runner, signs it with a
Developer ID Application certificate, notarizes a DMG with `notarytool`, staples it, and publishes it
as a GitHub Release. It is not TestFlight: Mac TestFlight and the Mac App Store require App Sandbox,
and a sandboxed app cannot use the Accessibility APIs that Kore needs to read the element under the
cursor (Apple DTS, developer.apple.com/forums/thread/805556 and /854711).

Signing with a certificate also pins the app's designated requirement to that certificate, so the
Accessibility and Screen Recording grants survive new releases. Ad-hoc builds
(`scripts/bundle.sh` alone) are signed per build and lose the grants on every rebuild.

## Until a Developer ID build exists

On a Mac with an Apple Development certificate, `scripts/bundle.sh` signs with it (run it in that
Mac's Terminal), and the grants survive rebuilds. An ad-hoc build has a new code hash, so macOS drops the
Accessibility grant and asks again (the list may still show Kore as on). Deferred by the owner on
2026-12-12 until Developer ID signing is set up. After a rebuild:

```
tccutil reset Accessibility be.ohno.kore
```

then quit and reopen Kore and turn it on in System Settings.

## One-time setup (owner)

1. Create a **Developer ID Application** certificate in the Apple Developer account (Account Holder
   only) and export it with its private key as a `.p12` with a non-empty password.
2. Create the GitHub environment `release`: required reviewer = the owner, deployment branches = `main`
   only.
3. Add these environment secrets:

| Secret | Content |
| --- | --- |
| `ASC_KEY_ID` | App Store Connect API key ID |
| `ASC_ISSUER_ID` | team issuer UUID |
| `ASC_KEY_P8` | the `.p8` PEM text (not base64) |
| `APPLE_TEAM_ID` | 10-character team ID |
| `DEVELOPER_ID_P12_BASE64` | base64 of the `.p12` |
| `DEVELOPER_ID_P12_PASSWORD` | the `.p12` password |

Apple does not document which API key role `notarytool` needs; use a key that can submit
notarizations and check the first run.

## Run

```
gh workflow run release.yml --ref main -f version=0.1.0
```

The owner approves the `release` environment; the job then runs: origin/main tip check, secrets
validation, `swift test`, `scripts/bundle.sh`, temporary keychain import, `codesign` (Hardened Runtime,
secure timestamp), DMG, `notarytool submit --wait`, `stapler staple`, `spctl` assessment, then
`gh release create v<version>`. Private files and the keychain are removed in an `always()` step.

Verify a downloaded DMG on a Mac:

```
spctl -a -t open --context context:primary-signature -vv Kore-0.1.0.dmg
xcrun stapler validate Kore-0.1.0.dmg
shasum -a 256 -c Kore-0.1.0.dmg.sha256
```

## Local dry run

```
bash scripts/bundle.sh
KORE_SIGN_IDENTITY="Developer ID Application: Name (TEAMID)" KORE_VERSION=0.1.0 \
  KORE_SKIP_NOTARIZE=1 bash scripts/release/sign-and-notarize.sh
```

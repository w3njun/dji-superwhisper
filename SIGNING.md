# Local signing on macOS

Run `./build.sh` for an ad hoc build. The script writes only the local candidate
at `build/DJI Superwhisper.app` and never launches it or updates Applications.
Ad hoc signatures can change with each rebuild. macOS may then stop recognizing
a previously approved copy even when its bundle ID is unchanged.

## Reuse a certificate

If you already have a valid code signing identity and its private key, obtain
the certificate’s 40-character SHA-1 fingerprint from Keychain Access. Remove
spaces and separators. Supply that exact fingerprint on every build. Replace
the placeholder below before running the command.

```sh
./build.sh --sign '<40 hexadecimal digits>'
```

Only this option lists valid code signing identities and requests use of your
selected private key. macOS may prompt to authorize signing. The script creates
no keys and saves no selection. It rejects missing, duplicate or invalid
matches. It verifies the staged bundle strictly and checks the signing
certificate against the fingerprint before replacing the previous app.
Signing or verification failure stops the build without an ad hoc retry.

## Migration and recovery

- Before the first switch from ad hoc signing, keep a backup of the working
  copy. A valid ad hoc build can be replaced directly with a signed candidate.
  If you later choose to use it, macOS may require fresh approval. Check Input
  Monitoring for the exact running app. If access remains stale, quit, remove
  the old entry, add the intended copy and reopen it. Check Accessibility only
  if you use optional Send.
- Once the local output is certificate-signed, reuse the same fingerprint.
  If the certificate is unavailable, check its validity and private key access.
  For deliberate certificate rotation, a return to ad hoc builds or an
  unverifiable old bundle, move the old app somewhere safe first. The guard
  covers only the existing output in this checkout. A clean build directory
  has no identity history.
- After a hard interruption, confirm no build is active. Move
  `build/.building` aside intact. If the output is missing and the saved
  directory contains `previous`, restore that bundle under the original app
  name before retrying.

Reusing a certificate cannot guarantee privacy grants across builds. This
local workflow does not notarize the app or test permission retention.

## Offline checks

Run `bash Tests/Signing.sh` from the project root. Expect
`20 signing checks passed`. The suite uses a disposable directory and fake
compiler, icon and signing tools. It cleans up on exit. No Keychain or actual
macOS trust decisions are exercised.

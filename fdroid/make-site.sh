#!/usr/bin/env bash
# Writes the GitHub Pages landing page (index.html + QR code) for the F-Droid
# repo. Runs inside scrcpy-fdroid:dev (needs keytool + qrencode) from the
# fdroidserver workdir, after `fdroid update`. Called by publish.sh.
#
# Usage: make-site.sh --repo-url=URL --keystore=P12 --alias=ALIAS --out-dir=DIR
# The keystore password comes from FDROID_KEYSTORE_PASS (same env as config.yml).
set -euo pipefail

repo_url="" keystore="" alias="" out_dir=""
for arg in "$@"; do
  case "$arg" in
    --repo-url=*) repo_url="${arg#*=}" ;;
    --keystore=*) keystore="${arg#*=}" ;;
    --alias=*)    alias="${arg#*=}" ;;
    --out-dir=*)  out_dir="${arg#*=}" ;;
    *) echo "make-site.sh: unknown argument $arg" >&2; exit 2 ;;
  esac
done
for v in repo_url keystore alias out_dir; do
  [ -n "${!v}" ] || { echo "make-site.sh: --${v//_/-} is required" >&2; exit 2; }
done
: "${FDROID_KEYSTORE_PASS:?FDROID_KEYSTORE_PASS must be set}"

# The F-Droid client identifies a repo by the SHA-256 of its signing
# certificate (DER), upper-case hex without separators.
fingerprint="$(keytool -exportcert -keystore "$keystore" -storetype PKCS12 \
  -storepass "$FDROID_KEYSTORE_PASS" -alias "$alias" \
  | sha256sum | cut -d' ' -f1 | tr 'a-f' 'A-F')"
add_url="${repo_url}?fingerprint=${fingerprint}"

mkdir -p "$out_dir"
qrencode -t SVG -o "$out_dir/repo-qr.svg" "$add_url"
printf '%s\n' "$fingerprint" > "$out_dir/fingerprint.txt"

cat > "$out_dir/index.html" <<EOF
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>scrcpy-mobile (Android WIP) F-Droid repo</title>
<style>
  body { font-family: sans-serif; max-width: 42rem; margin: 2rem auto; padding: 0 1rem; line-height: 1.5; }
  code { word-break: break-all; background: #f2f2f2; padding: 0.1rem 0.3rem; }
  img { width: 16rem; height: 16rem; }
</style>
</head>
<body>
<h1>scrcpy-mobile (Android WIP) F-Droid repo</h1>
<p>Work-in-progress builds of the Android controller app from the
<a href="https://github.com/d33mobile/scrcpy-mobile/tree/android-controls-android">android-controls-android</a>
branch. The APK contains arm64-v8a and x86_64 native code. It is proven on
x86_64 emulators only; arm64 has not been tested on real hardware yet.</p>
<h2>Add the repo in F-Droid</h2>
<p>Scan the QR code with the F-Droid client, or open this link on the phone:</p>
<p><a href="${add_url}">${add_url}</a></p>
<p><img src="repo-qr.svg" alt="QR code with the repo URL and fingerprint"></p>
<p>Repo URL: <code>${repo_url}</code></p>
<p>Repo signing key fingerprint (SHA-256): <code>${fingerprint}</code></p>
</body>
</html>
EOF
echo "make-site.sh: wrote $out_dir/index.html (fingerprint $fingerprint)"

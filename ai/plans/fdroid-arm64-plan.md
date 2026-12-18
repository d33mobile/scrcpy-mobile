# F-Droid repo with an arm64 build (operator request 2026-12-18)

Operator: "give me an F-Droid repo with what already exists so I can test it. arm."

## Goal (definition of done)

A public F-Droid repository URL that the operator can add in the F-Droid client
on a real arm64 phone, which lists the scrcpy-mobile Android controller app and
installs it. Concretely:

1. An APK of `android-app` (`net.scrcpy.android`) that contains
   `lib/arm64-v8a/*.so` (full native stack: libscrcpy.so, libSDL2.so,
   libc++_shared.so, plus whatever else the x86_64 build stages) and ALSO
   `lib/x86_64/*.so` (universal APK, so the install path can be smoke-tested on
   the x86_64 emulator here; arm64 itself cannot be run on this host).
2. The APK is signed with a **persistent release key** (not a throwaway debug
   key), so future versions published to the same repo update in place.
   Key + passwords live OUTSIDE git, on d-claude under
   `/srv/work/scrcpy-fdroid/keys/` (chmod 600), with a backup copy in
   `/tank/backup/scrcpy-fdroid/`. Never commit keys or passwords.
3. versionName carries the git short SHA (e.g. `0.1.0-wip+<sha>`), versionCode
   is a monotonically increasing integer (e.g. commit count). Make
   `android-app/app/build.gradle.kts` accept these via Gradle properties /
   env, with the current values as defaults so `e2e/run.sh` keeps working
   unchanged.
4. An F-Droid repo generated with `fdroidserver` (`fdroid init` + `fdroid
   update -c`), repo keystore also persistent and outside git (same keys dir),
   app metadata: name "scrcpy-mobile (Android WIP)", summary, description that
   honestly says WIP / emulator-proven only / arm64 untested on hardware /
   SW decode / no audio, license Apache-2.0, source code URL = the fork branch.
5. Hosted on **GitHub Pages of `d33mobile/scrcpy-mobile`** from an orphan
   branch `fdroid-pages` (binaries must NOT go into `android-controls-android`).
   Repo URL expected: `https://d33mobile.github.io/scrcpy-mobile/fdroid/repo`.
   Enable Pages via `gh api` (source: branch `fdroid-pages`, path `/`). Add a
   tiny `index.html` with the repo URL, fingerprint and a QR code if easy.
6. A reusable script `fdroid/publish.sh` (committed on `android-controls-android`)
   that does build-arm64+x86_64 natives → assemble signed release APK →
   fdroid update → push `fdroid-pages`. Runs the heavy parts inside the
   existing `scrcpy-e2e:dev` image on d-claude (natives + Gradle are baked there;
   build with `--offline` if possible, network allowed if a release dep is missing).
   fdroidserver can run in a separate `debian:trixie` container with
   `apt install fdroidserver`.

## Verification (all required, with evidence in STATE)

- `apksigner verify --print-certs` on the published APK; `unzip -l` shows both
  `lib/arm64-v8a/` and `lib/x86_64/` with the full .so set; `readelf -h` on the
  arm64 libscrcpy.so says AArch64.
- `aapt dump badging` shows package/versionCode/versionName.
- `curl` the public URL: `index-v1.jar`/`index-v2.json` (whatever fdroidserver
  emits) download, the APK downloads, and its sha256 matches the index.
- Install the APK **downloaded from the public repo URL** on an x86_64 emulator
  (reuse e2e/run.sh helpers or a simple boot) and confirm the launcher activity
  starts without crashing (`pidof net.scrcpy.android`, no FATAL in logcat).
  Bonus: run the tap e2e against that APK.
- Tell the operator: repo URL, repo fingerprint, and that arm64 is untested on
  real hardware (what to report back: logcat if it crashes).

## Constraints

- d-claude: ONE heavy job at a time (RAM ~8 GB, forgejo-ci VM + mf-e2e/redroid/
  ws-scrcpy must not be touched). Check no other scrcpy-e2e container is running
  before starting.
- English-only in code/docs/commits. Never `git add -A`, never force-push,
  never `--no-verify`. Commit + push to `fork android-controls-android`.
- Follow `/home/user/ai/coding-practices/CHECKLIST.md`.
- Update `README.md` (status table: arm64 APK published, untested on hardware;
  "Try it" section with the F-Droid repo URL) and `e2e/README.md` if touched.

## Progress / state

Track in `ai/plans/STATE-fdroid.md` (append-only log, task checkboxes).

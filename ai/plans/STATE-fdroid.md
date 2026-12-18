# STATE: F-Droid arm64 repo

Plan: `ai/plans/fdroid-arm64-plan.md`. Loop: `ai/plans/fdroid-loop.md`.

## Tasks

- [x] T1 Version/signing plumbing in `android-app/app/build.gradle.kts`
      (versionCode/versionName overridable, release signingConfig from env/props,
      defaults keep e2e/run.sh unchanged).
- [x] T2 Persistent release key + F-Droid repo key on d-claude
      (`/srv/work/scrcpy-fdroid/keys/`, backup in `/tank/backup/scrcpy-fdroid/`).
- [x] T3 Build arm64-v8a + x86_64 natives, assemble signed universal release APK
      in `scrcpy-e2e:dev`; verify ABIs, AArch64 ELF, signature, badging.
- [x] T4 `fdroid/publish.sh` + fdroidserver metadata; generate repo; push orphan
      `fdroid-pages` branch; enable GitHub Pages; verify public URL + sha256.
- [ ] T5 Install the APK downloaded from the public repo on an x86_64 emulator;
      app launches, no FATAL in logcat.
- [ ] T6 README "Try it" section + status table; commit + push.
- [ ] T7 Tap e2e (`bash e2e/run-on-d-claude.sh`) regression after the 2026-12-18
      d-claude reboot: first run FAILED on B with
      `Application Not Responding: com.android.systemui`, TargetActivity never got
      focus (09:52:11 in the run log). The host now also runs a `forgejo-ci-vm`
      qemu (2.5 GB RAM) that did not exist in June. Re-run; if it repeats,
      find the cause (RAM/CPU pressure, ANR dialog dismissal) and fix it so the
      e2e is green again. Must also run green with the new build.gradle.kts.
- [ ] T8 Final audit (separate foreground subagent).

## Log

- 2026-12-18: Plan written. d-claude post-reboot check: KVM ok (nested=Y),
  `scrcpy-e2e:dev` image + `scrcpy-gradle-cache` volume present, ~3.9 GB RAM
  available, 176 GB free on /srv/work. Tap e2e: build OK, both emulators booted,
  FAILED at target-app focus (systemui ANR on B), see T7.
- 2026-12-18 T1 DONE: build.gradle.kts reads `-PscrcpyVersionCode` / `-PscrcpyVersionName`
  (defaults 1 / 0.1-wip) and env SCRCPY_RELEASE_KEYSTORE(+_PASSWORD, _KEY_ALIAS,
  _KEY_PASSWORD); each consumed input is logged, passwords masked as `****`. Verified in
  scrcpy-e2e:dev (--network none, offline Gradle): (a) assembleDebug without inputs ->
  aapt2 badging `versionCode='1' versionName='0.1-wip'` (e2e defaults unchanged);
  (b) keystore set without password -> configuration fails with
  "SCRCPY_RELEASE_KEYSTORE_PASSWORD must be set when SCRCPY_RELEASE_KEYSTORE is set";
  (c) assembleRelease with release.env + overrides -> `versionCode='999'
  versionName='0.1.0-wip+test'`, apksigner V2 DN `CN=scrcpy-mobile Android fork,
  O=d33mobile`, cert SHA-256 339bbafb...ff16bb, lib/arm64-v8a + lib/x86_64 each with
  libSDL2/libc++_shared/libscrcpy. Offline release first failed in
  lintVitalAnalyzeRelease (lint jars not in the baked Gradle home) -> added
  `lint { checkReleaseBuilds = false }`.
- 2026-12-18 T2 DONE: d-claude `/srv/work/scrcpy-fdroid/keys/` (dir 700, files 600):
  release.p12 (alias scrcpy-mobile, RSA 4096, valid to 2054, SHA-256
  33:9B:BA:FB:...:FF:16:BB) + release.env; fdroid-repo.p12 (alias scrcpy-mobile-fdroid,
  RSA 4096) + fdroid.env. Copied to `/tank/backup/scrcpy-fdroid/` (sha256 of all 4 files
  identical). Caveat: /tank/backup and /srv/work are both on the same ZFS pool `tank`, so
  the backup protects against deletion, not disk loss. `fdroid init` was not used (it put
  its keystore in the workdir); the repo config is committed as fdroid/config.yml with
  passwords read via `{env: ...}`.
- 2026-12-18: arm64-v8a natives built by the coordinator (container scrcpy-arm64-natives,
  rc=0) into /srv/work/scrcpy-mobile-e2e/output/android/arm64-v8a, copied to
  /srv/work/scrcpy-fdroid/src/output/android/arm64-v8a.
- 2026-12-18 note: the plan says license Apache-2.0, but the repo LICENSE is MIT, so the
  F-Droid metadata says MIT.
- 2026-12-18 T3+T4 DONE: `bash fdroid/publish.sh` at 9a80280 built the signed universal
  release APK (scrcpy-e2e:dev, --network none, offline Gradle), ran `fdroid update` in
  scrcpy-fdroid:dev (fdroidserver 2.4.2, debian:trixie), pushed the orphan branch
  `fdroid-pages` (new branch), and Pages was enabled with
  `gh api -X POST repos/d33mobile/scrcpy-mobile/pages source[branch]=fdroid-pages path=/`
  (status went to `built`, https_enforced=true).
  Public checks (curl from the dev machine): index.html, fdroid/repo/index-v1.jar,
  index-v2.json, entry.jar, net.scrcpy.android_220.apk all HTTP 200; APK 45,525,334 B,
  sha256 0efbad0fb9c56816b7e2eb93228c735122a21ccfddda6faaff65922174d9dc92 = index-v2.json
  `file.sha256`; index-v2 nativecode ['arm64-v8a','x86_64'].
  On the downloaded APK: apksigner `Verifies` (v2), DN `CN=scrcpy-mobile Android fork,
  O=d33mobile`, cert SHA-256 339bbafb...ff16bb (= release.p12); aapt2 badging
  `name='net.scrcpy.android' versionCode='220' versionName='0.1.0-wip+9a80280'`,
  `native-code: 'arm64-v8a' 'x86_64'`, launchable MainActivity; unzip -l: lib/arm64-v8a and
  lib/x86_64 each with libSDL2.so, libc++_shared.so, libscrcpy.so; readelf -h arm64
  libscrcpy.so `Machine: AArch64`, x86_64 one `X86-64`.
  Repo fingerprint: 7F07F31D67AEB4FA05A4B4B47950E1A4F393B386862F41218DDFAA0E80A99C1F
  (fdroid update log, make-site.sh, and `keytool -printcert -jarfile` on the downloaded
  index-v1.jar and entry.jar all agree).
  Repo URL: https://d33mobile.github.io/scrcpy-mobile/fdroid/repo
- 2026-12-18: Matrix notification "repo live" SENT to @d33tah-test:matrix.org (event
  $_fEP3ayl8qw-5Cy0t3czOtazbQ9B5_ku7YPCM2dKd2Q), with URL, fingerprint, arm64-untested
  caveat. Do not repeat; next ping is at FINAL AUDIT PASS.

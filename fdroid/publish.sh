#!/usr/bin/env bash
# Builds a signed universal (arm64-v8a + x86_64) release APK of android-app,
# adds it to the F-Droid repo and publishes the repo on GitHub Pages.
#
# Runs on the developer machine (needs git + push access to the fork). The heavy
# work happens on the build host over ssh, in Docker:
#   1. rsync this tree to the build host (same excludes as e2e/run-on-d-claude.sh);
#   2. native stack per ABI, only if libscrcpy.so is missing (scrcpy-e2e:dev, offline);
#   3. stage natives for both ABIs + `gradlew assembleRelease` signed with the
#      persistent release key (scrcpy-e2e:dev, offline);
#   4. `fdroid update` in the persistent fdroidserver workdir + landing page
#      (scrcpy-fdroid:dev, built from fdroid/Dockerfile);
#   5. copy the repo back and push it to the orphan `fdroid-pages` branch.
#
# Keys never leave the build host. Expected in --keys-dir there (chmod 600):
#   release.p12 + release.env    APK signing key; release.env sets SCRCPY_RELEASE_*
#                                (keystore path as seen in the container: /keys/...)
#   fdroid-repo.p12 + fdroid.env repo index signing key; fdroid.env sets
#                                FDROID_KEYSTORE_PASS + FDROID_KEY_PASS
#
# Usage: fdroid/publish.sh [--host=d-claude] [--remote-dir=/srv/work/scrcpy-fdroid]
#                          [--no-push]
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST="d-claude"
REMOTE_BASE="/srv/work/scrcpy-fdroid"
PUSH=1
PAGES_BRANCH="fdroid-pages"
PAGES_REMOTE_URL="https://github.com/d33mobile/scrcpy-mobile.git"
REPO_URL="https://d33mobile.github.io/scrcpy-mobile/fdroid/repo"
E2E_IMAGE="scrcpy-e2e:dev"
FDROID_IMAGE="scrcpy-fdroid:dev"
ABIS=(arm64-v8a x86_64)

for arg in "$@"; do
  case "$arg" in
    --host=*)       HOST="${arg#*=}" ;;
    --remote-dir=*) REMOTE_BASE="${arg#*=}" ;;
    --no-push)      PUSH=0 ;;
    *) echo "publish.sh: unknown argument $arg" >&2; exit 2 ;;
  esac
done

log() { printf '%s [publish] %s\n' "$(date '+%H:%M:%S')" "$*" >&2; }

SRC="$REMOTE_BASE/src"
KEYS="$REMOTE_BASE/keys"
WORK="$REMOTE_BASE/work"
PAGES_DIR="${FDROID_PAGES_DIR:-$HOME/.cache/scrcpy-fdroid-pages}"
log "host=$HOST remote=$REMOTE_BASE pages_dir=$PAGES_DIR push=$PUSH"

# --- Version: commit count is monotonic on this branch; the SHA names the build.
sha="$(git -C "$REPO_ROOT" rev-parse --short HEAD)"
version_code="$(git -C "$REPO_ROOT" rev-list --count HEAD)"
version_name="0.1.0-wip+$sha"
if [ -n "$(git -C "$REPO_ROOT" status --porcelain --untracked-files=no)" ]; then
  log "ERROR: tracked files have uncommitted changes; the published versionName would lie about its source"
  exit 1
fi
log "versionCode=$version_code versionName=$version_name"

# --- 1. Sync the tree.
# shellcheck disable=SC2029  # SC2029 = "expands on the client side": intended, the paths are local config.
ssh "$HOST" "mkdir -p '$SRC' '$WORK'"
rsync -az --delete \
  --exclude '.git/' \
  --exclude 'e2e/artifacts/' \
  --exclude 'output/' \
  --exclude 'porting/build/' \
  --exclude 'porting/libs/' \
  --exclude 'android-app/build/' \
  --exclude 'android-app/.gradle/' \
  --exclude 'android-app/app/build/' \
  --exclude 'android-app/app/src/main/jniLibs/' \
  --exclude 'android-app/app/src/main/assets/scrcpy-server' \
  --exclude 'android-app/local.properties' \
  --exclude 'e2e/target-app/build/' \
  --exclude 'e2e/target-app/.gradle/' \
  --exclude 'e2e/target-app/app/build/' \
  "$REPO_ROOT/" "$HOST:$SRC/"

# --- 2-4. Build + index on the host. Values are passed as positional args to a
# quoted heredoc so nothing is expanded locally inside the remote script.
ssh "$HOST" bash -s -- "$SRC" "$KEYS" "$WORK" "$E2E_IMAGE" "$FDROID_IMAGE" \
  "$version_code" "$version_name" "$REPO_URL" "${ABIS[@]}" <<'REMOTE'
set -euo pipefail
SRC="$1" KEYS="$2" WORK="$3" E2E_IMAGE="$4" FDROID_IMAGE="$5"
VERSION_CODE="$6" VERSION_NAME="$7" REPO_URL="$8"
shift 8
ABIS=("$@")
log() { printf '%s [publish@%s] %s\n' "$(date '+%H:%M:%S')" "$(hostname)" "$*" >&2; }

for f in release.p12 release.env fdroid-repo.p12 fdroid.env; do
  [ -f "$KEYS/$f" ] || { log "ERROR: missing $KEYS/$f"; exit 1; }
done

if ! docker image inspect "$FDROID_IMAGE" >/dev/null 2>&1; then
  log "building $FDROID_IMAGE"
  docker build -t "$FDROID_IMAGE" "$SRC/fdroid"
fi

for abi in "${ABIS[@]}"; do
  if [ -f "$SRC/output/android/$abi/libscrcpy.so" ]; then
    log "natives for $abi present, skipping native build"
    continue
  fi
  log "building native stack for $abi (long)"
  docker run --rm --network none -v "$SRC:/workspace" "$E2E_IMAGE" bash -c \
    "cd /workspace/porting && TARGET_ABI=$abi ANDROID_NDK_ROOT=/opt/android-sdk/ndk/27.2.12479018 make android-libs"
done

log "assembling signed release APK"
docker run --rm --network none \
  -v "$SRC:/workspace" -v "$KEYS:/keys:ro" --env-file "$KEYS/release.env" \
  "$E2E_IMAGE" bash -c '
    set -euo pipefail
    cd /workspace/android-app
    rm -rf app/src/main/jniLibs
    for abi in '"${ABIS[*]}"'; do ./stage-natives.sh /workspace/output/android/$abi $abi; done
    ./gradlew --no-daemon --offline assembleRelease \
      -PscrcpyVersionCode='"$VERSION_CODE"' -PscrcpyVersionName='"$VERSION_NAME"'
  '
apk="$SRC/android-app/app/build/outputs/apk/release/app-release.apk"
[ -f "$apk" ] || { log "ERROR: $apk not produced"; exit 1; }

log "updating F-Droid repo in $WORK"
mkdir -p "$WORK/repo" "$WORK/metadata"
install -m 600 "$SRC/fdroid/config.yml" "$WORK/config.yml"
cp "$SRC/fdroid/metadata/"*.yml "$WORK/metadata/"
cp "$apk" "$WORK/repo/net.scrcpy.android_${VERSION_CODE}.apk"
docker run --rm --network none \
  -v "$WORK:/fdroid" -v "$KEYS:/keys:ro" -v "$SRC/fdroid:/scripts:ro" \
  --env-file "$KEYS/fdroid.env" -w /fdroid "$FDROID_IMAGE" bash -c '
    set -euo pipefail
    fdroid update --verbose
    rm -rf /fdroid/site
    bash /scripts/make-site.sh --repo-url='"$REPO_URL"' \
      --keystore=/keys/fdroid-repo.p12 --alias=scrcpy-mobile-fdroid --out-dir=/fdroid/site
  '
REMOTE

# --- 5. Publish to the orphan Pages branch (history is append-only).
if [ ! -d "$PAGES_DIR/.git" ]; then
  if git ls-remote --exit-code --heads "$PAGES_REMOTE_URL" "$PAGES_BRANCH" >/dev/null; then
    git clone --branch "$PAGES_BRANCH" --single-branch "$PAGES_REMOTE_URL" "$PAGES_DIR"
  else
    git init -q "$PAGES_DIR"
    git -C "$PAGES_DIR" checkout -q --orphan "$PAGES_BRANCH"
    git -C "$PAGES_DIR" remote add origin "$PAGES_REMOTE_URL"
  fi
elif git -C "$PAGES_DIR" ls-remote --exit-code --heads origin "$PAGES_BRANCH" >/dev/null; then
  git -C "$PAGES_DIR" pull -q --ff-only origin "$PAGES_BRANCH"
fi

mkdir -p "$PAGES_DIR/fdroid/repo"
rsync -a --delete "$HOST:$WORK/repo/" "$PAGES_DIR/fdroid/repo/"
rsync -a "$HOST:$WORK/site/" "$PAGES_DIR/"
# Skip the Pages Jekyll build so files are served byte-for-byte as fdroidserver wrote them.
touch "$PAGES_DIR/.nojekyll"

git -C "$PAGES_DIR" add .nojekyll index.html repo-qr.svg fingerprint.txt fdroid/repo
if git -C "$PAGES_DIR" diff --cached --quiet; then
  log "pages branch unchanged"
else
  git -C "$PAGES_DIR" commit -q -m "fdroid: publish net.scrcpy.android $version_name (versionCode $version_code)"
fi
if [ "$PUSH" = "1" ]; then
  git -C "$PAGES_DIR" push origin "$PAGES_BRANCH"
  log "pushed $PAGES_BRANCH; repo: $REPO_URL"
else
  log "--no-push: pages commit left in $PAGES_DIR"
fi
log "fingerprint: $(cat "$PAGES_DIR/fingerprint.txt")"

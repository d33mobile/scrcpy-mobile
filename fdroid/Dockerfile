# fdroidserver toolchain for fdroid/publish.sh (index generation + signing only;
# the APK itself is built in scrcpy-e2e:dev). Debian's packaged fdroidserver pulls
# in apksigner/aapt and a JDK, which `fdroid update` needs.
FROM debian:trixie

RUN apt-get update \
 && apt-get install -y --no-install-recommends fdroidserver qrencode \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /fdroid

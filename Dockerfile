# ---- Build stage: compile the Flutter web app ----
# The SDK is cloned from its flutter/flutter release tag, the same release CI
# tests against: ci.yml passes its FLUTTER_VERSION in as a build arg, and the
# default here follows .fvmrc. No prebuilt Flutter image any more —
# ghcr.io/cirruslabs/flutter:stable stopped at 3.44.0 in May 2026, so the
# production image quietly built with an older SDK than the one CI had tested.
FROM debian:trixie-slim AS build
ARG FLUTTER_VERSION=3.50.4
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl git unzip xz-utils \
 && rm -rf /var/lib/apt/lists/*
RUN git clone --depth 1 --branch "$FLUTTER_VERSION" \
      https://github.com/flutter/flutter.git /sdks/flutter
ENV PATH="/sdks/flutter/bin:$PATH"
RUN flutter config --no-analytics && flutter precache --web
WORKDIR /app

# Generic build: NO backend is baked in. The default server is resolved at
# *runtime* from window.hinataDefaultServer (see web/config.js), which the
# runtime entrypoint below regenerates from the HINATA_DEFAULT_SERVER env on
# every container start. The image on ghcr is therefore server-agnostic — the
# operator sets the backend purely at deployment.

# Copy the full source first: the app has path dependencies under packages/,
# so `pub get` needs them present. pubspec.lock is checked in, so the image
# resolves exactly the versions CI tested.
COPY . .
RUN flutter pub get
# WasmGC build (ships a JS fallback bundle for browsers without WasmGC). Fixes a
# class of canvas/UI rendering glitches vs. the CanvasKit JS build.
#
# Nothing on the page may load from a third party: --no-web-resources-cdn ships
# the engine (CanvasKit/skwasm) with the build instead of from www.gstatic.com,
# and the engine's fallback fonts are mirrored next to it, where
# web/flutter_bootstrap.js points the engine.
RUN flutter build web --wasm --release --no-web-resources-cdn \
 && deploy/mirror-font-fallbacks.sh /sdks/flutter build/web

# ---- busybox, built from Alpine's own recipe ----
# aports 3.24-stable, its test suite included. Alpine has published 1.37.0-r35
# for x86_64 only so far, the ARM64 package is still r32. Drop this stage and
# the mount below once Alpine 3.24 ships r35 or later for aarch64.
FROM docker.io/library/alpine:3.24@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf AS busybox
RUN apk update && apk upgrade && apk add alpine-sdk && adduser -D -G abuild build
USER build
WORKDIR /home/build
RUN abuild-keygen -a -n -q \
 && mkdir keys && find . -path ./keys -prune -o -name '*.rsa.pub' -exec cp {} keys/ \;
USER root
RUN cp keys/*.rsa.pub /etc/apk/keys/
USER build
RUN git init -q aports && cd aports \
 && git remote add origin https://github.com/alpinelinux/aports.git \
 && git sparse-checkout set main/busybox \
 && git fetch -q --depth 1 --filter=blob:none origin 6886ccb041fe43c9cf0f1a76ad3d9a1f2a24785c \
 && git checkout -q FETCH_HEAD \
 && cd main/busybox && REPODEST=/home/build/packages abuild -r

# ---- Platform runtime (k3s on the Mac mini): build with `--target platform` ----
# Unprivileged nginx on port 8080 with a read-only root filesystem. The two
# files written at start (config.js and the Connect-challenge include) live in
# /tmp (an emptyDir in the cluster) and are linked into place. The legacy stage
# below stays the default target, so existing Compose deployments are unaffected.
FROM docker.io/nginxinc/nginx-unprivileged:1.31.7-alpine@sha256:b5047b9b76845eac124358373c6852377c52e4b05834a47647e955dd91cb8f1e AS platform
USER root
# apk takes the highest version on offer, so a newer package from Alpine wins
# over the one built above.
RUN --mount=type=bind,from=busybox,source=/home/build,target=/mnt/busybox \
    cp /mnt/busybox/keys/*.rsa.pub /etc/apk/keys/ \
 && apk upgrade --no-cache --repository /mnt/busybox/packages/main \
 && (cd /mnt/busybox/keys && for key in *.rsa.pub; do rm "/etc/apk/keys/$key"; done)
COPY deploy/nginx.conf /etc/nginx/conf.d/default.conf
RUN sed -i -e 's/listen       80;/listen       8080;/' -e '/listen       \[::\]:80;/d' /etc/nginx/conf.d/default.conf \
 && grep -q 'listen       8080;' /etc/nginx/conf.d/default.conf
COPY --from=build /app/build/web /usr/share/nginx/html
COPY deploy/well-known/ /usr/share/nginx/html/.well-known/
COPY deploy/docker-entrypoint.d/40-hinata-config.sh /docker-entrypoint.d/40-hinata-config.sh
RUN chmod +x /docker-entrypoint.d/40-hinata-config.sh \
 && rm -f /usr/share/nginx/html/config.js && ln -s /tmp/config.js /usr/share/nginx/html/config.js \
 && ln -s /tmp/hinata-challenge.inc /etc/nginx/conf.d/hinata-challenge.inc
USER 101
EXPOSE 8080

# ---- Runtime stage: serve the static build via nginx ----
FROM nginx:1.30-alpine
# apk takes the highest version on offer, so a newer package from Alpine wins
# over the one built above.
RUN --mount=type=bind,from=busybox,source=/home/build,target=/mnt/busybox \
    cp /mnt/busybox/keys/*.rsa.pub /etc/apk/keys/ \
 && apk upgrade --no-cache --repository /mnt/busybox/packages/main \
 && (cd /mnt/busybox/keys && for key in *.rsa.pub; do rm "/etc/apk/keys/$key"; done)
COPY deploy/nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /app/build/web /usr/share/nginx/html
# Deep-link association files (Option B). Served from the web root so
# https://<your web host>/.well-known/* verifies Android App Links + iOS
# Universal Links. assetlinks.json carries the release signing fingerprint.
COPY deploy/well-known/ /usr/share/nginx/html/.well-known/
# Runtime config: regenerate /config.js from $HINATA_DEFAULT_SERVER
# on every container start. nginx:alpine runs every executable *.sh in this dir
# before starting nginx, so no custom ENTRYPOINT is needed. Unset/empty env ⇒
# the app shows the connect screen.
COPY deploy/docker-entrypoint.d/40-hinata-config.sh /docker-entrypoint.d/40-hinata-config.sh
# Pre-create the Connect-challenge include (regenerated by the entrypoint from
# HINATA_DEFAULT_SERVER) so the nginx config is valid even before first start.
RUN chmod +x /docker-entrypoint.d/40-hinata-config.sh \
 && touch /etc/nginx/conf.d/hinata-challenge.inc
EXPOSE 80
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s \
  CMD wget -qO- http://127.0.0.1/ >/dev/null 2>&1 || exit 1

# koya: one image with the server; SQLite and uploaded media live under /data.
# Published as ghcr.io/skyizwhite/koya (see docs/operations.md). Run it with
# port 3100 exposed, a volume at /data, and KOYA_SECRET and KOYA_BASE_URL set.

# --- build: dependencies, stylesheet, and the server saved as one executable ---
FROM fukamachi/qlot:1.8.12@sha256:79b865c49fba6963ac9d36c863bfa548031d261951b58f7a49c01d0e293932a5 AS build

ARG TARGETARCH
ARG TW_VERSION=4.3.0
ARG TW_SHA256_X64=73f0e5459054e5cfaa8ab6f3b940f3fbe0f13cc7fd83bc24e7c655033c203400
ARG TW_SHA256_ARM64=8f48dcb72be3b351c10563c5329b4638ba8516820dc3b3a1609625a166e87cbd

RUN apt-get update \
  && apt-get install -y --no-install-recommends build-essential curl libev-dev libsqlite3-dev \
  && rm -rf /var/lib/apt/lists/*

RUN case "${TARGETARCH:-amd64}" in \
      amd64) tw=x64 sum=$TW_SHA256_X64 ;; \
      arm64) tw=arm64 sum=$TW_SHA256_ARM64 ;; \
      *) echo "no Tailwind binary for ${TARGETARCH}" >&2; exit 1 ;; \
    esac \
  && curl -fsSL "https://github.com/tailwindlabs/tailwindcss/releases/download/v${TW_VERSION}/tailwindcss-linux-${tw}" \
       -o /usr/local/bin/tailwindcss \
  && echo "${sum}  /usr/local/bin/tailwindcss" | sha256sum -c - \
  && chmod +x /usr/local/bin/tailwindcss

WORKDIR /app

# The whole project before qlot install: koya is a package-inferred system, so
# which Quicklisp releases it needs is only known from the sources. Without them
# qlot installs the locked dists but not every release the systems load.
COPY . /app
RUN qlot install

# The heap the executable gets is the one this process starts with: the saved
# image keeps its runtime options and reads none from its own command line. It
# is named here so that it is not whatever the build image's SBCL defaults to;
# nothing in koya needs more than a few uploads' worth at once, whatever the size
# of a space.
RUN qlot exec sbcl --dynamic-space-size 2048 --non-interactive \
      --eval '(ql:quickload "koya-server")' \
      --eval '(koya-server:save-executable "/app/koya")'

# after the sources: Tailwind finds the classes it generates by scanning them
RUN tailwindcss -i ./assets/style/global.css -o ./assets/style/dist.css --minify

# --- runtime: the executable, the assets it serves, and the C libraries it opens ---
FROM debian:bookworm-slim@sha256:8fc23199a66929a35c183c2592c022cd5a99f07fd512fc0e1b9cee4b7329fe2c

# the source label is what links the package on GHCR to this repository
LABEL org.opencontainers.image.source="https://github.com/skyizwhite/koya" \
      org.opencontainers.image.description="koya, a small self-hosted headless CMS in Common Lisp" \
      org.opencontainers.image.licenses="AGPL-3.0-or-later"

# libzstd for SBCL's runtime, libev for Woo, libsqlite3 for the database, libssl
# and the CA bundle for webhooks over https, tzdata for the display time zone,
# curl for the health check
RUN apt-get update \
  && apt-get install -y --no-install-recommends \
       ca-certificates curl libev4 libsqlite3-0 libssl3 libzstd1 tzdata \
  && rm -rf /var/lib/apt/lists/*

# the server runs as koya, a user of its own with a fixed uid, so that what it
# writes under /data keeps one owner across releases
RUN groupadd --system --gid 10001 koya \
  && useradd --system --uid 10001 --gid koya --no-create-home --home-dir /data koya \
  && mkdir /data \
  && chown koya:koya /data

ENV KOYA_ENV=production \
    KOYA_PORT=3100 \
    KOYA_DB_PATH=/data/koya.db \
    KOYA_MEDIA_DIR=/data/media

WORKDIR /app
COPY --from=build /app/koya /usr/local/bin/koya
COPY --from=build /app/assets ./assets

USER koya
VOLUME ["/data"]
EXPOSE 3100

HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
  CMD curl -fsS "http://localhost:${KOYA_PORT}/health" || exit 1

# Woo stops its workers cleanly on SIGQUIT; on SIGTERM it kills them, and a
# worker killed in the middle of a request can leave the process hung.
STOPSIGNAL SIGQUIT

# Woo on all interfaces (koya-server:main), blocking.
ENTRYPOINT ["koya"]

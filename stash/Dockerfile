ARG BUILD_FROM=nerethos/stash:latest
FROM ${BUILD_FROM}

ARG DEBIAN_FRONTEND="noninteractive"
ARG TARGETARCH
ARG STASH_RELEASE="latest_develop"
ARG STASH_BUILD_STAMP=""

LABEL org.opencontainers.image.source="https://github.com/skin57/ha-addon-stash-qsv" \
      org.opencontainers.image.description="Home Assistant Add-on for Stash (nerethos/stash) with Intel QSV hardware acceleration, configurable /mnt/storage bind mounts, and headless Chrome CDP support."

# Install jq for Home Assistant options parsing, vainfo for VA-API diagnostics,
# curl for fetching the configured Stash release, and Google Chrome (amd64) for CDP scrapers
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
      ca-certificates \
      curl \
      jq \
      vainfo && \
    if [ "${TARGETARCH:-amd64}" = "amd64" ]; then \
      curl -fsSL -o /tmp/chrome.deb \
        "https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb" && \
      apt-get install -y --no-install-recommends /tmp/chrome.deb && \
      rm -f /tmp/chrome.deb /etc/apt/sources.list.d/google-chrome.list; \
    fi && \
    apt-get clean -qq && \
    rm -rf \
      /tmp/* \
      /var/lib/apt/lists/* \
      /var/tmp/*

# Download configured Stash release binary in its own layer (cache-busted via STASH_BUILD_STAMP)
RUN echo "STASH_RELEASE=${STASH_RELEASE} STASH_BUILD_STAMP=${STASH_BUILD_STAMP}" && \
    mkdir -p /usr/share/stash && \
    if [ -n "${STASH_RELEASE}" ] && [ "${STASH_RELEASE}" != "image_default" ]; then \
      case "${TARGETARCH:-amd64}" in \
        "amd64") STASH_ARCH="stash-linux" ;; \
        "arm64") STASH_ARCH="stash-linux-arm64v8" ;; \
        *) echo "Unsupported architecture: ${TARGETARCH}"; exit 1 ;; \
      esac && \
      if [ "${STASH_RELEASE}" = "latest" ]; then \
        URL="https://github.com/stashapp/stash/releases/latest/download/${STASH_ARCH}"; \
      else \
        URL="https://github.com/stashapp/stash/releases/download/${STASH_RELEASE}/${STASH_ARCH}"; \
      fi && \
      HEADERS="$(curl -fsSLI --connect-timeout 15 --max-time 30 "$URL" || true)" && \
      STAMP="$(printf '%s\n' "$HEADERS" | tr -d '\r' | awk 'BEGIN{IGNORECASE=1} /^etag:/ {e=$2} /^last-modified:/ {l=$0} /^content-length:/ {c=$2} END{print e "|" l "|" c}')" && \
      echo "${STASH_RELEASE}|${STAMP}" > /usr/share/stash/.baked.stamp && \
      curl -fsSL -o /usr/bin/stash "$URL" && \
      chmod +x /usr/bin/stash; \
    fi

# Ensure jellyfin-ffmpeg takes precedence in PATH
ENV PATH="/usr/lib/jellyfin-ffmpeg:${PATH}" \
    LIBVA_DRIVER_NAME="iHD"

COPY rootfs/ /
RUN chmod +x /usr/local/bin/ha-entrypoint.sh /usr/local/bin/stash-chrome

ENTRYPOINT ["/usr/local/bin/ha-entrypoint.sh"]

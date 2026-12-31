ARG BUILD_FROM=nerethos/stash:latest
FROM ${BUILD_FROM}

ARG DEBIAN_FRONTEND="noninteractive"
ARG TARGETARCH
ARG STASH_RELEASE="latest_develop"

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
    if [ -n "${STASH_RELEASE}" ] && [ "${STASH_RELEASE}" != "image_default" ]; then \
      case "${TARGETARCH:-amd64}" in \
        "amd64") STASH_ARCH="stash-linux" ;; \
        "arm64") STASH_ARCH="stash-linux-arm64v8" ;; \
        *) echo "Unsupported architecture: ${TARGETARCH}"; exit 1 ;; \
      esac && \
      curl -fsSL -o /usr/bin/stash \
        "https://github.com/stashapp/stash/releases/download/${STASH_RELEASE}/${STASH_ARCH}" && \
      chmod +x /usr/bin/stash; \
    fi && \
    apt-get clean -qq && \
    rm -rf \
      /tmp/* \
      /var/lib/apt/lists/* \
      /var/tmp/*

# Ensure jellyfin-ffmpeg takes precedence in PATH
ENV PATH="/usr/lib/jellyfin-ffmpeg:${PATH}" \
    LIBVA_DRIVER_NAME="iHD"

COPY rootfs/ /
RUN chmod +x /usr/local/bin/ha-entrypoint.sh /usr/local/bin/stash-chrome

ENTRYPOINT ["/usr/local/bin/ha-entrypoint.sh"]

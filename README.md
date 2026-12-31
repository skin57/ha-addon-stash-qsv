# Stash (QSV) – Home Assistant Add-on Repository

Home Assistant Add-on (App) for [Stash](https://github.com/stashapp/stash), based on [`nerethos/stash`](https://hub.docker.com/r/nerethos/stash) (`jellyfin-ffmpeg7` + automatic Python plugin venv management), with **Intel Quick Sync Video (QSV)** hardware acceleration, configurable directory bind-mounts (`/mnt/storage`, `/mnt/storage2`, plus custom `extra_mounts`), and headless **Google Chrome (CDP)** support for browser-based scrapers.

## Features

- **Intel QSV & VA-API Hardware Acceleration**: Passes `/dev/dri` (`card0`, `renderD128`) into the container, configures `jellyfin-ffmpeg7` with Intel `iHD` (`LIBVA_DRIVER_NAME=iHD`), and runs an optional startup QSV H.264 / HEVC / VPP self-test.
- **Flexible Directory Mappings via HA UI**: Map local server paths under `/media`, `/share`, `/config`, or `/backup` directly to `/mnt/storage`, `/mnt/storage2`, and any number of custom paths (`extra_mounts`) using real bind mounts (`mount --rbind`, with automatic symlink fallback) — even with **Protection Mode enabled** via the bundled `apparmor.txt`.
- **Headless Google Chrome (CDP)**: Ships `google-chrome-stable` (`amd64`) with a Docker-safe wrapper (`/usr/local/bin/stash-chrome`) for scrapers requiring `useCDP: true`.
- **Persistent Config & Python Venv**: Persists Stash configuration, database, blobs, plugins, and scrapers under `/config` (`/addon_configs/<slug>`) and caches plugin Python dependencies in `/data/venv` (with optional `/config/extra-requirements.txt`).
- **Automatic Updates (2 modes)**:
  - **Pre-built GHCR images + Daily GitHub Actions**: Automatically detects new `stashapp/stash` `latest_develop` builds daily, bumps the add-on version, and publishes multi-arch (`amd64`/`aarch64`) images to GHCR — so Home Assistant shows native update notifications.
  - **Optional Runtime Auto-Update on Startup**: Set `stash_auto_update: true` (and `stash_release_channel: latest_develop | latest | image_default`) to check GitHub via HTTP ETag on container startup, caching the binary persistently in `/data/bin/stash` with automatic offline fallback.
- **German & English Configuration UI**: Full `de.yaml` and `en.yaml` translations for all options.

## Installation

[![Open your Home Assistant instance and show the add add-on repository dialog with a specific repository URL pre-filled.](https://my.home-assistant.io/badges/supervisor_add_addon_repository.svg)](https://my.home-assistant.io/redirect/supervisor_add_addon_repository/?repository_url=https%3A%2F%2Fgithub.com%2Fskin57%2Fha-addon-stash-qsv)

1. In Home Assistant, navigate to **Settings → Apps (Add-ons) → App Store → ⋮ (top right) → Repositories**.
2. Add `https://github.com/skin57/ha-addon-stash-qsv`.
3. Reload the store, install **Stash (QSV)**, adjust your directory mappings under **Configuration**, and start the add-on.
4. Open Stash via **Open Web UI** (port `9999`) and enable **Hardware Acceleration** under **Settings → System → Transcoding**.

## License

Add-on packaging and scripts are MIT-licensed. Upstream Stash is AGPLv3.

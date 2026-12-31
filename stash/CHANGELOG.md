# Changelog

## 1.3.0
- Added optional runtime Stash binary auto-update on container startup (`stash_auto_update`, `stash_release_channel`: `latest_develop` | `latest` | `image_default`) with HTTP ETag check, persistent caching in `/data/bin/stash`, `--version` verification, and offline fallback.
- Added automated GitHub Actions multi-arch (`amd64`/`aarch64`) GHCR builds (`ghcr.io/skin57/ha-addon-stash-qsv-{arch}`) and daily `latest_develop` update workflow.

## 1.2.0
- Added `google-chrome-stable` (`amd64`) and `/usr/local/bin/stash-chrome` wrapper (`--no-sandbox --disable-dev-shm-usage --disable-gpu`) for CDP-based scrapers (`useCDP: true`).

## 1.1.0
- Switched default Stash binary build argument (`STASH_RELEASE`) to `latest_develop` for schema 89+ compatibility.
- Added persistent Python virtual environment bootstrap in `/data/venv` with optional `/config/extra-requirements.txt` hash-cached installation.

## 1.0.0
- Initial release based on `nerethos/stash:latest` (`jellyfin-ffmpeg7`).
- Intel QSV / VA-API hardware acceleration (`iHD`) with startup H.264, HEVC, and full-pipeline (`scale_qsv`) self-test.
- Configurable `/mnt/storage`, `/mnt/storage2`, and `extra_mounts` directory mappings via bind mounts (with symlink fallback) and custom `apparmor.txt`.
- German and English Home Assistant configuration UI translations.

# Stash (QSV) Home Assistant Add-on

Lokales Home-Assistant-Add-on für [Stash](https://github.com/stashapp/stash) auf Basis von [`nerethos/stash:latest`](https://hub.docker.com/r/nerethos/stash) (mit `jellyfin-ffmpeg7` und automatischer Python-Plugin-Abhängigkeitsverwaltung), optimiert für **Intel Quick Sync Video (QSV)** auf Intel-iGPUs (z. B. Celeron J4105 / Gemini Lake).

## Funktionen

- **Intel QSV & VA-API Hardware-Beschleunigung**: Reicht `/dev/dri` (`/dev/dri/card0`, `/dev/dri/renderD128`) durch, konfiguriert `jellyfin-ffmpeg7` mit Intel `iHD`-Treiber und führt beim Start optional einen echten H.264/HEVC QSV-Selbsttest durch.
- **Flexible Verzeichnis-Mappings**: Über die Add-on-Konfiguration lassen sich beliebige lokale Server-Verzeichnisse (aus `/media`, `/share`, `/config`, `/backup`) direkt auf `/mnt/storage`, `/mnt/storage2` sowie beliebig viele weitere Pfade (`extra_mounts`) im Container mappen (als echte Bind-Mounts mit automatischem Symlink-Fallback).
- **Persistente Daten**: Konfiguration, Datenbank, Plugins, Scraper und Python-Venv werden persistent gespeichert und überstehen Add-on-Updates/Rebuilds.

## Einrichtung von Hardware-Beschleunigung in Stash

Nach dem Start des Add-ons die Stash Web-UI auf Port `9999` öffnen:

1. **Einstellungen → System → Transkodierung (Transcoding)**
2. Sicherstellen, dass als FFmpeg-Pfad `/usr/lib/jellyfin-ffmpeg/ffmpeg` (wird automatisch über `PATH` erkannt) verwendet wird.
3. **Hardware-Beschleunigung (Hardware Acceleration)** aktivieren.
4. Optional im Add-on-Log den QSV-Selbsttest kontrollieren.

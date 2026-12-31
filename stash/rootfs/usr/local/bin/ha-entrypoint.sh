#!/bin/bash
set -euo pipefail

OPTIONS_FILE="/data/options.json"

log_info() { echo "[HA-Stash] [INFO] $*"; }
log_warn() { echo "[HA-Stash] [WARN] $*" >&2; }
log_ok()   { echo "[HA-Stash] [OK]   $*"; }

opt_str() {
    local key="$1"
    local default="${2:-}"
    if [ -f "$OPTIONS_FILE" ]; then
        jq -r --arg k "$key" --arg d "$default" 'if (.[$k] == null or .[$k] == "") then $d else (.[$k] | tostring) end' "$OPTIONS_FILE"
    else
        echo "$default"
    fi
}

opt_bool() {
    local key="$1"
    local default="${2:-false}"
    if [ -f "$OPTIONS_FILE" ]; then
        jq -r --arg k "$key" --arg d "$default" 'if (.[$k] == null) then $d else (.[$k] | tostring) end' "$OPTIONS_FILE"
    else
        echo "$default"
    fi
}

is_protected_target() {
    case "$1" in
        /|/bin|/bin/*|/sbin|/sbin/*|/usr|/usr/*|/lib|/lib/*|/lib64|/lib64/*|/etc|/etc/*|/proc|/proc/*|/sys|/sys/*|/dev|/dev/*|/run|/run/*)
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

setup_mount() {
    local source="$1"
    local target="$2"
    local mode="$3"

    if [ -z "$source" ] || [ -z "$target" ]; then
        return 0
    fi

    if [[ "$target" != /* ]]; then
        log_warn "Zielpfad '${target}' muss absolut sein (mit '/' beginnen) – übersprungen."
        return 0
    fi

    if is_protected_target "$target"; then
        log_warn "Zielpfad '${target}' ist ein geschütztes Systemverzeichnis – übersprungen."
        return 0
    fi

    if [ ! -e "$source" ]; then
        log_warn "Quellverzeichnis '${source}' existiert nicht (Ziel: '${target}') – übersprungen."
        log_info "Verfügbare Verzeichnisse unter /media: $(ls -1 /media 2>/dev/null | tr '\n' ' ')"
        log_info "Verfügbare Verzeichnisse unter /share: $(ls -1 /share 2>/dev/null | tr '\n' ' ')"
        return 0
    fi

    local resolved_source
    resolved_source="$(readlink -f "$source" || echo "$source")"

    if [ ! -d "$resolved_source" ]; then
        log_warn "Quelle '${source}' (aufgelöst: '${resolved_source}') ist kein Verzeichnis – übersprungen."
        return 0
    fi

    mkdir -p "$(dirname "$target")"

    if [ "$mode" = "bind" ]; then
        if [ -L "$target" ]; then
            rm -f "$target"
        fi
        mkdir -p "$target"
        if mountpoint -q "$target" 2>/dev/null; then
            umount -l "$target" 2>/dev/null || true
        fi
        if mount --rbind "$resolved_source" "$target" 2>/dev/null; then
            log_ok "Bind-Mount aktiv: ${source} (${resolved_source}) -> ${target}"
            return 0
        else
            log_warn "Bind-Mount für ${source} -> ${target} fehlgeschlagen (SYS_ADMIN/AppArmor?) – Fallback auf Symlink."
            rmdir "$target" 2>/dev/null || true
        fi
    fi

    # Symlink mode or fallback
    if [ -d "$target" ] && [ ! -L "$target" ]; then
        if mountpoint -q "$target" 2>/dev/null; then
            umount -l "$target" 2>/dev/null || true
        fi
        rmdir "$target" 2>/dev/null || true
    fi
    ln -sfn "$resolved_source" "$target"
    log_ok "Symlink aktiv: ${source} (${resolved_source}) -> ${target}"
}

run_qsv_self_test() {
    local device="$1"
    local ffmpeg_bin="/usr/lib/jellyfin-ffmpeg/ffmpeg"
    local vainfo_bin="/usr/lib/jellyfin-ffmpeg/vainfo"
    if [ ! -x "$vainfo_bin" ]; then
        vainfo_bin="$(command -v vainfo || true)"
    fi

    log_info "=== Intel QSV Hardware-Beschleunigung Diagnose ==="
    if [ -d /dev/dri ]; then
        log_info "/dev/dri Geräte: $(stat -c '%n(%U:%G %A)' /dev/dri/* 2>/dev/null | tr '\n' ' ')"
    else
        log_warn "/dev/dri nicht vorhanden!"
        return 0
    fi

    if [ ! -e "$device" ]; then
        log_warn "Render-Device '${device}' existiert nicht!"
        return 0
    fi

    log_info "FFmpeg: $(command -v ffmpeg || echo 'nicht gefunden') (LIBVA_DRIVER_NAME=${LIBVA_DRIVER_NAME:-auto}, LIBVA_DRIVERS_PATH=${LIBVA_DRIVERS_PATH:-default})"
    if [ -x "$ffmpeg_bin" ]; then
        log_info "FFmpeg hwaccels: $("$ffmpeg_bin" -hide_banner -hwaccels 2>/dev/null | tail -n +2 | tr '\n' ' ')"
    fi

    if [ -n "$vainfo_bin" ] && [ -x "$vainfo_bin" ]; then
        local vainfo_out
        if vainfo_out="$("$vainfo_bin" --display drm --device "$device" 2>&1)"; then
            local driver_line
            driver_line="$(echo "$vainfo_out" | grep -i "Driver version" | head -n 1 || true)"
            local enc_count dec_count
            dec_count="$(echo "$vainfo_out" | grep -c "VAEntrypointVLD" || true)"
            enc_count="$(echo "$vainfo_out" | grep -cE "VAEntrypointEncSlice|VAEntrypointEncSliceLP" || true)"
            log_ok "VA-API bereit: ${driver_line} (Decode-Profile: ${dec_count}, Encode-Profile: ${enc_count})"
        else
            log_warn "vainfo fehlgeschlagen: $(echo "$vainfo_out" | head -n 5 | tr '\n' ' ')"
        fi
    fi

    if [ -x "$ffmpeg_bin" ]; then
        # Test QSV H.264 hardware encoding
        local qsv_h264_out
        if qsv_h264_out="$("$ffmpeg_bin" -hide_banner -loglevel error \
            -init_hw_device "qsv=hw:${device}" -filter_hw_device hw \
            -f lavfi -i testsrc2=duration=0.2:size=320x240:rate=25 \
            -vf "format=nv12,hwupload=extra_hw_frames=64" \
            -c:v h264_qsv -f null - 2>&1)"; then
            log_ok "QSV H.264 Hardware-Encoding (h264_qsv) auf ${device}: ERFOLGREICH"
        else
            # Retry with explicit vaapi->qsv derivation (needed on some Gen9/Gen9.5 kernels)
            if qsv_h264_out="$("$ffmpeg_bin" -hide_banner -loglevel error \
                -init_hw_device "vaapi=va:${device}" -init_hw_device "qsv=qs@va" -filter_hw_device qs \
                -f lavfi -i testsrc2=duration=0.2:size=320x240:rate=25 \
                -vf "format=nv12,hwupload=extra_hw_frames=64" \
                -c:v h264_qsv -f null - 2>&1)"; then
                log_ok "QSV H.264 Hardware-Encoding (h264_qsv via vaapi->qsv) auf ${device}: ERFOLGREICH"
            else
                log_warn "QSV H.264 Test fehlgeschlagen: ${qsv_h264_out}"
            fi
        fi

        # Test QSV HEVC hardware encoding
        local qsv_hevc_out
        if qsv_hevc_out="$("$ffmpeg_bin" -hide_banner -loglevel error \
            -init_hw_device "qsv=hw:${device}" -filter_hw_device hw \
            -f lavfi -i testsrc2=duration=0.2:size=320x240:rate=25 \
            -vf "format=nv12,hwupload=extra_hw_frames=64" \
            -c:v hevc_qsv -f null - 2>&1)"; then
            log_ok "QSV HEVC Hardware-Encoding (hevc_qsv) auf ${device}: ERFOLGREICH"
        else
            if qsv_hevc_out="$("$ffmpeg_bin" -hide_banner -loglevel error \
                -init_hw_device "vaapi=va:${device}" -init_hw_device "qsv=qs@va" -filter_hw_device qs \
                -f lavfi -i testsrc2=duration=0.2:size=320x240:rate=25 \
                -vf "format=nv12,hwupload=extra_hw_frames=64" \
                -c:v hevc_qsv -f null - 2>&1)"; then
                log_ok "QSV HEVC Hardware-Encoding (hevc_qsv via vaapi->qsv) auf ${device}: ERFOLGREICH"
            else
                log_warn "QSV HEVC Test fehlgeschlagen: ${qsv_hevc_out}"
            fi
        fi

        # Test QSV full transcode pipeline (h264_qsv decode + scale_qsv VPP + h264_qsv encode)
        local tmp_h264="/tmp/.qsv_test.mp4"
        local qsv_pipe_out
        if "$ffmpeg_bin" -hide_banner -loglevel error -y \
            -init_hw_device "qsv=hw:${device}" -filter_hw_device hw \
            -f lavfi -i testsrc2=duration=0.2:size=640x360:rate=25 \
            -vf "format=nv12,hwupload=extra_hw_frames=64" \
            -c:v h264_qsv "$tmp_h264" >/dev/null 2>&1; then
            if qsv_pipe_out="$("$ffmpeg_bin" -hide_banner -loglevel error \
                -hwaccel qsv -hwaccel_device "$device" -hwaccel_output_format qsv -c:v h264_qsv \
                -i "$tmp_h264" -vf "scale_qsv=w=320:h=180" -c:v h264_qsv -f null - 2>&1)"; then
                log_ok "QSV Full-Pipeline (Decode + scale_qsv VPP + Encode) auf ${device}: ERFOLGREICH"
            else
                log_warn "QSV Full-Pipeline Test fehlgeschlagen: ${qsv_pipe_out}"
            fi
            rm -f "$tmp_h264"
        fi
    fi
    log_info "=================================================="
}

update_stash_binary() {
    local auto_update="$1"
    local channel="$2"
    local bin_dir="/data/bin"
    local cached_bin="${bin_dir}/stash"
    local stamp_file="${bin_dir}/.stash.stamp"
    local baked_bin="/usr/bin/stash.baked"
    local baked_stamp_file="/usr/share/stash/.baked.stamp"

    # Preserve baked-in binary once so switching off auto-update restores it cleanly
    if [ ! -f "$baked_bin" ] && [ -f /usr/bin/stash ] && [ ! -L /usr/bin/stash ]; then
        cp -a /usr/bin/stash "$baked_bin"
    fi

    if [ "$auto_update" != "true" ] || [ "$channel" = "image_default" ]; then
        if [ -f "$baked_bin" ]; then
            ln -sfn "$baked_bin" /usr/bin/stash
        fi
        log_info "Stash Auto-Update beim Start deaktiviert (Kanal: ${channel}) – verwende Image-Binary ($("/usr/bin/stash" --version 2>/dev/null || echo 'ok'))."
        return 0
    fi

    local arch stash_arch url
    arch="$(uname -m)"
    case "$arch" in
        x86_64|amd64) stash_arch="stash-linux" ;;
        aarch64|arm64) stash_arch="stash-linux-arm64v8" ;;
        armv7l) stash_arch="stash-linux-arm32v7" ;;
        *)
            log_warn "Unbekannte Architektur '${arch}' – überspringe Stash Auto-Update."
            return 0
            ;;
    esac

    if [ "$channel" = "latest_develop" ]; then
        url="https://github.com/stashapp/stash/releases/download/latest_develop/${stash_arch}"
    else
        url="https://github.com/stashapp/stash/releases/latest/download/${stash_arch}"
    fi

    mkdir -p "$bin_dir"
    log_info "Prüfe Stash Auto-Update (Kanal: ${channel}, Asset: ${stash_arch})..."

    local headers remote_id local_id baked_id
    if headers="$(curl -fsSLI --connect-timeout 10 --max-time 20 "$url" 2>/dev/null)"; then
        remote_id="$(printf '%s\n' "$headers" | tr -d '\r' | awk '
            BEGIN{IGNORECASE=1}
            /^etag:/ {e=$2}
            /^last-modified:/ {l=$0}
            /^content-length:/ {c=$2}
            END{print e "|" l "|" c}
        ')"
        remote_id="${channel}|${remote_id}"
        local_id="$(cat "$stamp_file" 2>/dev/null || true)"
        baked_id="$(cat "$baked_stamp_file" 2>/dev/null || true)"

        if [ -x "$cached_bin" ] && [ "$remote_id" = "$local_id" ]; then
            ln -sfn "$cached_bin" /usr/bin/stash
            export PATH="${bin_dir}:${PATH}"
            log_ok "Stash (${channel}) ist aktuell (cached): $("$cached_bin" --version 2>/dev/null || echo 'ok')"
            return 0
        elif [ -f "$baked_bin" ] && [ "$remote_id" = "$baked_id" ]; then
            ln -sfn "$baked_bin" /usr/bin/stash
            log_ok "Stash (${channel}) ist bereits aktuell (Image-Binary): $("$baked_bin" --version 2>/dev/null || echo 'ok')"
            return 0
        else
            log_info "Neue Stash-Version (${channel}) verfügbar – lade herunter..."
            local tmp_bin="${bin_dir}/stash.tmp"
            rm -f "$tmp_bin"
            if curl -fsSL --connect-timeout 15 --max-time 300 -o "$tmp_bin" "$url"; then
                chmod +x "$tmp_bin"
                local new_ver
                if new_ver="$("$tmp_bin" --version 2>&1)"; then
                    mv -f "$tmp_bin" "$cached_bin"
                    echo "$remote_id" > "$stamp_file"
                    ln -sfn "$cached_bin" /usr/bin/stash
                    export PATH="${bin_dir}:${PATH}"
                    log_ok "Stash erfolgreich aktualisiert: ${new_ver}"
                    return 0
                else
                    log_warn "Heruntergeladenes Stash-Binary ungültig – verworfen."
                    rm -f "$tmp_bin"
                fi
            else
                log_warn "Download von ${url} fehlgeschlagen – verwende vorhandenes Binary."
                rm -f "$tmp_bin"
            fi
        fi
    else
        log_warn "GitHub-Update-Prüfung nicht erreichbar – verwende vorhandenes Binary."
    fi

    # Fallback when offline or download failed
    if [ -x "$cached_bin" ]; then
        ln -sfn "$cached_bin" /usr/bin/stash
        export PATH="${bin_dir}:${PATH}"
        log_info "Fallback auf zwischengespeichertes Stash-Binary: $("$cached_bin" --version 2>/dev/null || echo 'ok')"
    elif [ -f "$baked_bin" ]; then
        ln -sfn "$baked_bin" /usr/bin/stash
        log_info "Fallback auf Image-Binary: $("$baked_bin" --version 2>/dev/null || echo 'ok')"
    fi
}

log_info "Starte Home Assistant Stash (QSV) Add-on..."

# 1. Timezone
TZ_VAL="$(opt_str tz "Europe/Berlin")"
export TZ="$TZ_VAL"
if [ -f "/usr/share/zoneinfo/${TZ_VAL}" ]; then
    ln -snf "/usr/share/zoneinfo/${TZ_VAL}" /etc/localtime
    echo "$TZ_VAL" > /etc/timezone
fi

# 2. Directory mappings (/mnt/storage, /mnt/storage2, extra_mounts)
MOUNT_MODE="$(opt_str mount_mode "bind")"
STORAGE_PATH="$(opt_str storage_path "")"
STORAGE2_PATH="$(opt_str storage2_path "")"

setup_mount "$STORAGE_PATH" "/mnt/storage" "$MOUNT_MODE"
setup_mount "$STORAGE2_PATH" "/mnt/storage2" "$MOUNT_MODE"

if [ -f "$OPTIONS_FILE" ]; then
    while IFS=$'\t' read -r src tgt; do
        [ -n "$src" ] && [ -n "$tgt" ] && setup_mount "$src" "$tgt" "$MOUNT_MODE"
    done < <(jq -r '(.extra_mounts // [])[] | [(.source // ""), (.target // "")] | @tsv' "$OPTIONS_FILE")
fi

# 3. Stash persistent config & storage paths
STASH_CONFIG_DIR="$(opt_str stash_config_dir "/config")"
STASH_GENERATED_DIR="$(opt_str stash_generated_dir "/config/generated")"
STASH_METADATA_DIR="$(opt_str stash_metadata_dir "/config/metadata")"
STASH_CACHE_DIR="$(opt_str stash_cache_dir "/config/cache")"
STASH_BLOBS_DIR="$(opt_str stash_blobs_dir "/config/blobs")"
STASH_DEFAULT_LIBRARY="$(opt_str stash_default_library "/mnt/storage")"

mkdir -p "$STASH_CONFIG_DIR" "$STASH_GENERATED_DIR" "$STASH_METADATA_DIR" "$STASH_CACHE_DIR" "$STASH_BLOBS_DIR"

# Link /root/.stash -> persistent config dir so nerethos entrypoint & Stash share it
if [ "$STASH_CONFIG_DIR" != "/root/.stash" ]; then
    if [ -d /root/.stash ] && [ ! -L /root/.stash ]; then
        cp -rn /root/.stash/. "$STASH_CONFIG_DIR/" 2>/dev/null || true
        rm -rf /root/.stash
    fi
    ln -sfn "$STASH_CONFIG_DIR" /root/.stash
fi

export STASH_CONFIG_FILE="${STASH_CONFIG_DIR}/config.yml"
export STASH_GENERATED="${STASH_GENERATED_DIR}"
export STASH_METADATA="${STASH_METADATA_DIR}"
export STASH_CACHE="${STASH_CACHE_DIR}"
export STASH_BLOBS="${STASH_BLOBS_DIR}"
if [ -n "$STASH_DEFAULT_LIBRARY" ]; then
    export STASH_STASH="${STASH_DEFAULT_LIBRARY}"
fi

# Persist Python plugin venv in /data so restarts don't re-download packages
export PY_VENV="/data/venv"
export PATH="${PY_VENV}/bin:/usr/lib/jellyfin-ffmpeg:${PATH}"

# Ensure persistent Python venv exists (needed when config.yml references /data/venv/bin/python3)
if [ ! -x "${PY_VENV}/bin/python3" ]; then
    log_info "Erstelle persistente Python-Umgebung unter ${PY_VENV}..."
    python3 -m venv "${PY_VENV}"
fi

# Install optional extra Python packages (e.g. migrated plugin deps) once per file hash
EXTRA_REQ="${STASH_CONFIG_DIR}/extra-requirements.txt"
EXTRA_REQ_STAMP="${PY_VENV}/.extra-requirements.sha256"
if [ -f "$EXTRA_REQ" ]; then
    cur_hash="$(sha256sum "$EXTRA_REQ" | awk '{print $1}')"
    old_hash="$(cat "$EXTRA_REQ_STAMP" 2>/dev/null || true)"
    if [ "$cur_hash" != "$old_hash" ]; then
        log_info "Installiere zusätzliche Python-Abhängigkeiten aus ${EXTRA_REQ}..."
        if "${PY_VENV}/bin/pip" install --no-cache-dir -r "$EXTRA_REQ"; then
            echo "$cur_hash" > "$EXTRA_REQ_STAMP"
            log_ok "Zusätzliche Python-Abhängigkeiten installiert."
        else
            log_warn "Einige Pakete aus ${EXTRA_REQ} konnten nicht installiert werden – Stash startet dennoch."
        fi
    fi
fi

export PUID="$(opt_str puid "1000")"
export PGID="$(opt_str pgid "1000")"

log_info "Stash-Konfiguration: ${STASH_CONFIG_FILE}"
log_info "Stash-Pfade: generated=${STASH_GENERATED}, metadata=${STASH_METADATA}, cache=${STASH_CACHE}, blobs=${STASH_BLOBS}"

# 4. Optional runtime Stash binary auto-update
STASH_AUTO_UPDATE="$(opt_bool stash_auto_update "true")"
STASH_RELEASE_CHANNEL="$(opt_str stash_release_channel "latest_develop")"
update_stash_binary "$STASH_AUTO_UPDATE" "$STASH_RELEASE_CHANNEL"

# 5. Intel QSV Hardware Acceleration setup
QSV_ENABLED="$(opt_bool qsv_enabled "true")"
LIBVA_DRV="$(opt_str libva_driver_name "iHD")"
QSV_DEVICE="$(opt_str qsv_device "/dev/dri/renderD128")"
QSV_SELF_TEST="$(opt_bool qsv_self_test "true")"

if [ "$QSV_ENABLED" = "true" ]; then
    if [ -d /usr/lib/jellyfin-ffmpeg/lib/dri ]; then
        export LIBVA_DRIVERS_PATH="/usr/lib/jellyfin-ffmpeg/lib/dri"
    fi
    if [ "$LIBVA_DRV" != "auto" ]; then
        export LIBVA_DRIVER_NAME="$LIBVA_DRV"
    else
        unset LIBVA_DRIVER_NAME || true
    fi
    if [ "$QSV_SELF_TEST" = "true" ]; then
        run_qsv_self_test "$QSV_DEVICE"
    fi
else
    log_info "QSV Hardware-Beschleunigung in Add-on-Optionen deaktiviert."
fi

# 5. Extra custom environment variables
if [ -f "$OPTIONS_FILE" ]; then
    while IFS=$'\t' read -r env_name env_val; do
        if [[ "$env_name" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
            export "${env_name}=${env_val}"
            log_info "Extra-Env gesetzt: ${env_name}"
        elif [ -n "$env_name" ]; then
            log_warn "Ungültiger Variablenname '${env_name}' übersprungen."
        fi
    done < <(jq -r '(.extra_env // [])[] | [(.name // ""), (.value // "")] | @tsv' "$OPTIONS_FILE")
fi

# Hand over to upstream nerethos/stash entrypoint.sh
exec /usr/local/bin/entrypoint.sh "$@"

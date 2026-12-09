#!/usr/bin/env bash

# Video wallpapers with mpvpaper. themes/wallpaper.sh calls this for video
# files; awww keeps handling still images underneath.
#
#   video-wallpaper.sh is-video <file>   exit 0 if <file> is a video
#   video-wallpaper.sh poster <file>     print a cached still frame (for Matugen,
#                                        awww and picker thumbnails)
#   video-wallpaper.sh start <file>      play <file> on every output
#   video-wallpaper.sh stop              stop the video wallpaper
#   video-wallpaper.sh toggle            pause / resume playback
#
# video-wallpaper-watch.sh runs alongside mpvpaper and pauses it on battery
# and behind fullscreen windows.

set -uo pipefail

runtime_dir="${XDG_RUNTIME_DIR:-/tmp}"
socket="$runtime_dir/mpvpaper.sock"
current_file="$runtime_dir/mpvpaper.current"
watch_pid="$runtime_dir/mpvpaper-watch.pid"
user_paused="$runtime_dir/mpvpaper.user-paused"
watcher="$(dirname -- "$(realpath -- "$0")")/video-wallpaper-watch.sh"
poster_dir="${XDG_CACHE_HOME:-$HOME/.cache}/video-wallpaper"

is_video() {
    [[ "${1,,}" =~ \.(mp4|webm|mkv|mov|m4v|avi)$ ]]
}

poster() {
    local video="$1" key out
    key="$(realpath -- "$video" | sha1sum | cut -c1-16)"
    out="$poster_dir/$key.png"
    if [[ ! -s "$out" || "$video" -nt "$out" ]]; then
        mkdir -p "$poster_dir"
        # Take a frame one second in (the first frame is often black); fall
        # back to the first frame for clips shorter than that.
        ffmpeg -nostdin -loglevel error -y -ss 1 -i "$video" -frames:v 1 "$out" ||
            ffmpeg -nostdin -loglevel error -y -i "$video" -frames:v 1 "$out" ||
            return 1
    fi
    printf '%s\n' "$out"
}

running() {
    pgrep -x mpvpaper >/dev/null 2>&1
}

stop_watcher() {
    local pid
    [[ -r "$watch_pid" ]] && pid="$(<"$watch_pid")" || return 0
    # The watcher leads its own process group (socat, udevadm children).
    [[ "$pid" =~ ^[0-9]+$ ]] && kill -- "-$pid" 2>/dev/null
    rm -f -- "$watch_pid"
}

start_watcher() {
    stop_watcher
    setsid bash "$watcher" >/dev/null 2>&1 </dev/null &
    printf '%s\n' "$!" >"$watch_pid"
}

stop() {
    stop_watcher
    pkill -x mpvpaper 2>/dev/null
    pkill -x mpvpaper-holder 2>/dev/null
    rm -f -- "$current_file" "$socket"
}

start() {
    local video
    video="$(realpath -- "$1")"
    command -v mpvpaper >/dev/null 2>&1 || {
        printf 'mpvpaper is not installed\n' >&2
        return 1
    }

    # Theme changes re-run wallpaper.sh with the same file; keep playing.
    if running && [[ -r "$current_file" && "$(<"$current_file")" == "$video" ]]; then
        if ! { [[ -r "$watch_pid" ]] && kill -0 "$(<"$watch_pid")" 2>/dev/null; }; then
            start_watcher
        fi
        return 0
    fi

    stop
    # hwdec decodes on the GPU's video engine instead of the CPU. Pausing on
    # battery and behind fullscreen windows is video-wallpaper-watch.sh's job
    # (mpvpaper's own --auto-pause never fires on Hyprland).
    setsid -f mpvpaper \
        -o "no-audio loop hwdec=auto-safe panscan=1.0 input-ipc-server=$socket" \
        ALL "$video" >/dev/null 2>&1 </dev/null
    printf '%s\n' "$video" >"$current_file"
    start_watcher
}

# Manual pause that survives charger and fullscreen changes. The watcher
# applies it (it also keeps the video paused on battery / fullscreen).
toggle() {
    if [[ -e "$user_paused" ]]; then
        rm -f -- "$user_paused"
    else
        : >"$user_paused"
    fi
    if [[ -r "$watch_pid" ]]; then
        kill -USR1 "$(<"$watch_pid")" 2>/dev/null
    fi
}

case "${1:-}" in
    is-video) is_video "${2:?file}" ;;
    poster) poster "${2:?file}" ;;
    start) start "${2:?file}" ;;
    stop) stop ;;
    toggle) toggle ;;
    *)
        printf 'usage: %s {is-video|poster|start} <file> | {stop|toggle}\n' "$0" >&2
        exit 2
        ;;
esac

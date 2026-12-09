#!/usr/bin/env bash

# Pauses the mpvpaper video wallpaper while
#   - the laptop runs on battery,
#   - a fullscreen window covers the wallpaper on any monitor, or
#   - the user paused it (video-wallpaper.sh toggle),
# and resumes it otherwise. mpvpaper's own --auto-pause relies on frame
# callbacks that Hyprland keeps sending, so it never triggers here.
#
# video-wallpaper.sh starts this next to mpvpaper and kills it on stop.

set -uo pipefail

runtime_dir="${XDG_RUNTIME_DIR:-/tmp}"
socket="$runtime_dir/mpvpaper.sock"
user_paused="$runtime_dir/mpvpaper.user-paused"
hypr_events="$runtime_dir/hypr/${HYPRLAND_INSTANCE_SIGNATURE:-}/.socket2.sock"

exec 9>"$runtime_dir/mpvpaper-watch.lock"
flock -n 9 || exit 0

# Same test as power-watch.sh: any online mains supply means AC. A machine
# with no mains supply at all is a desktop and counts as AC.
on_battery() {
    local supply type has_mains=0
    for supply in /sys/class/power_supply/*; do
        [[ -r "$supply/type" && -r "$supply/online" ]] || continue
        type="$(<"$supply/type")"
        [[ "$type" != "Battery" && "$type" != "Unknown" ]] || continue
        has_mains=1
        [[ "$(<"$supply/online")" == "1" ]] && return 1
    done
    ((has_mains))
}

# True if any monitor's visible workspace holds a fullscreen window.
fullscreen_visible() {
    local visible
    visible="$(hyprctl -j monitors 2>/dev/null | jq -c '[.[].activeWorkspace.id]')" || return 1
    hyprctl -j workspaces 2>/dev/null |
        jq -e --argjson visible "$visible" \
            'any(.[]; .hasfullscreen and (.id as $id | $visible | index($id)))' >/dev/null
}

mpv_set_pause() {
    printf '{ "command": ["set_property", "pause", %s] }\n' "$1" |
        socat - "$socket" >/dev/null 2>&1
}

last=""
update() {
    local want=false
    if [[ -e "$user_paused" ]] || on_battery || fullscreen_visible; then
        want=true
    fi
    # Re-send after mpvpaper restarts (new socket) even if the state is equal.
    if [[ "$want" != "$last" ]] || [[ "${1:-}" == force ]]; then
        mpv_set_pause "$want" && last="$want"
    fi
}

# mpvpaper creates its IPC socket a moment after it starts.
for _ in {1..50}; do
    [[ -S "$socket" ]] && break
    sleep 0.1
done
update force

# One stream of wake-ups: Hyprland window/workspace events and charger
# events. video-wallpaper.sh toggle sends SIGUSR1, handled by the trap.
trap 'update' USR1
while true; do
    line=""
    read -r line
    status=$?
    if ((status > 128)); then
        update
        continue
    fi
    ((status == 0)) || break
    case "$line" in
        fullscreen\>\>* | workspace\>\>* | workspacev2\>\>* | focusedmon\>\>* | \
            closewindow\>\>* | movewindow\>\>* | movewindowv2\>\>* | \
            monitoradded\>\>* | monitorremoved\>\>* | *power_supply*)
            update
            ;;
    esac
done < <(
    if [[ -S "$hypr_events" ]]; then
        socat -U - "UNIX-CONNECT:$hypr_events" 2>/dev/null &
    fi
    udevadm monitor --udev --subsystem-match=power_supply 2>/dev/null &
    wait
)

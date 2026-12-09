#!/usr/bin/env bash
# ~/.config/hypr/scripts/lock-media.sh
# Media widget data for hyprlock.
#   lock-media.sh title|artist|art|prev|toggle|next
# Prints nothing (or a transparent image for `art`) when no player exists,
# so the whole widget vanishes. Paused players stay visible.

CACHE="${XDG_RUNTIME_DIR:-/tmp}/hyprlock-media"
BLANK="$CACHE/blank.png"
MAX=42

mkdir -p "$CACHE"
[ -f "$BLANK" ] || magick -size 1x1 xc:none "$BLANK" 2>/dev/null

# Playing player first, else the last one we knew about (still paused).
PLAYER="$("$HOME/.config/waybar/scripts/playerctl-active.sh" 2>/dev/null)"
[ -z "$PLAYER" ] && PLAYER="$(playerctl -l 2>/dev/null | head -n1)"

if [ -z "$PLAYER" ]; then
    [ "$1" = art ] && echo "$BLANK"
    exit 0
fi

pc() { playerctl --player="$PLAYER" "$@" 2>/dev/null; }

trunc() {
    local s="$1"
    [ "${#s}" -gt "$MAX" ] && s="${s:0:$((MAX - 1))}…"
    printf '%s\n' "$s"
}

case "$1" in
    ctl)    pc "$2" ;;   # ctl previous|play-pause|next
    title)  trunc "$(pc metadata --format '{{ title }}')" ;;
    artist) trunc "$(pc metadata --format '{{ artist }}')" ;;
    prev)   echo "󰒮" ;;
    next)   echo "󰒭" ;;
    toggle)
        if [ "$(pc status)" = Playing ]; then echo "󰏤"; else echo "󰐊"; fi
        ;;
    art)
        url="$(pc metadata mpris:artUrl)"
        case "$url" in
            file://*)
                path="${url#file://}"
                [ -f "$path" ] && echo "$path" || echo "$BLANK"
                ;;
            http*)
                file="$CACHE/$(printf '%s' "$url" | md5sum | cut -d' ' -f1).jpg"
                if [ ! -s "$file" ]; then
                    curl -fsL -m 4 -o "$file.tmp" "$url" && mv "$file.tmp" "$file"
                fi
                [ -s "$file" ] && echo "$file" || echo "$BLANK"
                ;;
            *) echo "$BLANK" ;;
        esac
        ;;
esac

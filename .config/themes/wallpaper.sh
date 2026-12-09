#!/usr/bin/env bash

set -u

wallpaper="${1:-}"
requested_mode="${2:-}"
config_root="${XDG_CONFIG_HOME:-$HOME/.config}"
themes_root="$config_root/themes"

if [[ -z "$wallpaper" || ! -f "$wallpaper" ]]; then
    printf 'Wallpaper does not exist: %s\n' "${wallpaper:-<missing>}" >&2
    exit 2
fi

mode="$requested_mode"
if [[ -z "$mode" && -r "$themes_root/current/mode" ]]; then
    mode="$(<"$themes_root/current/mode")"
fi

case "$mode" in
    light | dark) ;;
    *) mode="dark" ;;
esac

state_file="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles-wallpaper"
mkdir -p "$(dirname "$state_file")"
printf '%s\n' "$(realpath -- "$wallpaper")" >"$state_file"

# Named themes ship their own Quickshell palette. Matugen rewrites theme.json
# below, so put the theme's copy back whenever this script finishes.
restore_theme_palette() {
    if [[ -f "$themes_root/current/quickshell.json" ]]; then
        cp -f -- "$themes_root/current/quickshell.json" "$config_root/quickshell/theme.json"
    fi
}
trap restore_theme_palette EXIT

# Video wallpapers play through mpvpaper. awww and Matugen get a still frame
# from the video, so colours and the layer underneath still match it.
video_wallpaper="$config_root/hypr/scripts/video-wallpaper.sh"
still="$wallpaper"
if "$video_wallpaper" is-video "$wallpaper"; then
    if ! still="$("$video_wallpaper" poster "$wallpaper")"; then
        printf 'Error: could not read a frame from %s\n' "$wallpaper" >&2
        exit 1
    fi
    "$video_wallpaper" start "$wallpaper" || \
        printf 'Warning: mpvpaper could not play %s\n' "$wallpaper" >&2
else
    "$video_wallpaper" stop
fi

if command -v awww >/dev/null 2>&1; then
    if awww query >/dev/null 2>&1; then
        awww img "$still" -t random --transition-duration 1 || \
            printf 'Warning: awww could not set %s\n' "$wallpaper" >&2
    else
        printf 'Warning: awww-daemon is not running; colors will still be generated.\n' >&2
    fi
fi

if ! command -v matugen >/dev/null 2>&1; then
    printf 'Warning: matugen is unavailable; keeping the fallback application colors.\n' >&2
    exit 0
fi

if ! matugen image "$still" -m "$mode"; then
    printf 'Warning: Matugen could not derive colors from %s\n' "$wallpaper" >&2
    exit 0
fi

# Wallpaper themes have no hand-made palette: Matugen's palette.toml becomes
# their colors.toml, and generate.py --extras turns it into the GTK, Qt, fish,
# fzf, zathura, and cava colours. apply.sh reloads those apps itself.
current_theme="$(basename "$(readlink "$themes_root/current" 2>/dev/null)")"
palette="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles-wallpaper-palette.toml"
if [[ "$current_theme" == wallpaper-* && -r "$palette" ]]; then
    { printf 'mode = "%s"\n\n' "$mode"; cat -- "$palette"; } >"$themes_root/current/colors.toml"
    if python3 "$themes_root/generate.py" "$current_theme" --extras >/dev/null; then
        [[ -n "${DOTFILES_THEME_APPLY:-}" ]] || "$themes_root/reload-apps.sh"
    else
        printf 'Warning: could not generate the extra app colours for %s\n' "$current_theme" >&2
    fi
fi

# Quickshell watches theme.json itself. These applications need an explicit
# reload after Matugen rewrites their generated color fragments. Hyprlock and
# Wlogout read their configuration at launch, so they need no signal here.
pkill -SIGUSR2 waybar 2>/dev/null || true
pkill -SIGUSR1 kitty 2>/dev/null || true
"$themes_root/ghostty-colors.sh"
if command -v dunstctl >/dev/null 2>&1; then
    dunstctl reload >/dev/null 2>&1 || true
fi

printf 'Applied %s wallpaper colors from: %s\n' "$mode" "$wallpaper"

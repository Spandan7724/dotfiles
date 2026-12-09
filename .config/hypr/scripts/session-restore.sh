#!/usr/bin/env bash
# Save the open desktop before a reboot and bring it back on the next login.
#
#   session-restore.sh save        snapshot windows, terminals and Claude sessions
#                                  and arm a restore for the next Hyprland start
#   session-restore.sh restore     reopen everything from the last snapshot
#   session-restore.sh auto        restore only if a snapshot is armed (autostart)
#   session-restore.sh show        print the saved snapshot
#   session-restore.sh cancel      keep the snapshot but make the next login fresh
#
# What comes back:
#   - Chrome, Zen, Zed and Obsidian reopen their own windows and tabs; each
#     window is then moved to the workspace it was on (matched by title).
#   - Every terminal shell reopens as a Ghostty window in the same directory.
#     A shell that was running Claude Code resumes that exact conversation.
#   - Any other app is relaunched with its original command line.
# Ghostty has no way to report which tab belongs to which window, so tabs come
# back as separate windows, spread over the workspaces terminals were on.

set -uo pipefail

state="${XDG_STATE_HOME:-$HOME/.local/state}/hypr-session"
snapshot="$state/session.json"
armed="$state/armed"
self="$(readlink -f "$0")"

notify() { notify-send -a Session "$@" 2>/dev/null || true; }

# Firefox-based browsers only reopen tabs when startup.page is 3.
ensure_zen_restores_tabs() {
    local profile
    for profile in "$HOME"/.config/zen/*/; do
        [[ -f "$profile/prefs.js" ]] || continue
        grep -qs 'browser.startup.page", 3' "$profile/user.js" && continue
        printf 'user_pref("browser.startup.page", 3);\n' >>"$profile/user.js"
    done
}

terminals_json() {
    local term shell cwd child sid
    for term in $(pgrep -x ghostty); do
        for shell in $(pgrep -P "$term"); do
            cwd="$(readlink "/proc/$shell/cwd")" || continue
            sid=""
            for child in $(pgrep -P "$shell" -x claude); do
                sid="$(jq -r '.sessionId // empty' "$HOME/.claude/sessions/$child.json" 2>/dev/null)"
                [[ -n "$sid" ]] && break
            done
            jq -nc --arg cwd "$cwd" --arg sid "$sid" '{cwd: $cwd, claude: $sid}'
        done
    done | jq -sc .
}

windows_json() {
    local c pid
    hyprctl clients -j | jq -c '.[] | select(.mapped) | {class, title, pid, workspace: .workspace.name}' |
        while read -r c; do
            pid="$(jq -r .pid <<<"$c")"
            jq -c --arg cmd "$(tr '\0' '\n' <"/proc/$pid/cmdline" 2>/dev/null)" \
                '. + {cmd: ($cmd | split("\n") | map(select(length > 0)))}' <<<"$c"
        done | jq -sc .
}

save() {
    mkdir -p "$state"
    ensure_zen_restores_tabs
    jq -n --argjson windows "$(windows_json)" --argjson terminals "$(terminals_json)" \
        --arg saved "$(date -Is)" '{saved: $saved, windows: $windows, terminals: $terminals}' >"$snapshot.tmp" &&
        mv "$snapshot.tmp" "$snapshot" && touch "$armed"
    local n t
    n="$(jq '[.windows[] | select(.class != "com.mitchellh.ghostty")] | length' "$snapshot")"
    t="$(jq '.terminals | length' "$snapshot")"
    notify 'Session saved' "$n windows and $t terminals will reopen next login."
}

# How to relaunch an app by window class; anything else reuses its cmdline.
launch_command() {
    case "$1" in
        google-chrome) echo 'google-chrome-stable --restore-last-session' ;;
        zen) echo 'zen-browser' ;;
        dev.zed.Zed) echo 'zeditor' ;;
        md.obsidian.Obsidian) echo 'obsidian' ;;
        spotify) echo 'spotify-launcher --skip-update' ;;
        *) return 1 ;;
    esac
}

lua_string() { printf "'%s'" "$(sed "s/[\\\\']/\\\\&/g" <<<"$1")"; }

spawn() { # spawn <workspace> <command...>
    local ws="$1"; shift
    local cmd="uwsm-app --" arg
    for arg in "$@"; do cmd+=" $(printf '%q' "$arg")"; done
    hyprctl eval "hl.exec_cmd($(lua_string "$cmd"), { workspace = $(lua_string "$ws silent") })" >/dev/null
}

# Started by spawn for each terminal: a shell in the old directory, resuming
# the Claude conversation if there was one.
term() {
    local cwd="$1" sid="${2:-}"
    [[ -d "$cwd" ]] || cwd="$HOME"
    if [[ "$sid" =~ ^[0-9a-f-]{36}$ ]]; then
        exec ghostty --gtk-single-instance=false --working-directory="$cwd" -e fish -C "claude --resume $sid"
    fi
    exec ghostty --gtk-single-instance=false --working-directory="$cwd"
}

restore() {
    [[ -f "$snapshot" ]] || { notify 'Nothing to restore' 'No saved session found.'; exit 1; }
    rm -f "$armed"
    local running seen=" " c class ws pid cmd i=0
    running="$(hyprctl clients -j | jq -r '.[].class' | sort -u)"

    # One launch per process: Chrome's windows all come from one process.
    while read -r c; do
        class="$(jq -r .class <<<"$c")" ws="$(jq -r .workspace <<<"$c")" pid="$(jq -r .pid <<<"$c")"
        [[ "$class" == com.mitchellh.ghostty || "$seen" == *" $pid "* ]] && continue
        seen+="$pid "
        grep -qxF "$class" <<<"$running" && continue
        if cmd="$(launch_command "$class")"; then
            spawn "$ws" $cmd
        else
            mapfile -t cmd < <(jq -r '.cmd[]' <<<"$c")
            # Electron apps rewrite argv into one space-joined string.
            ((${#cmd[@]} == 1)) && read -ra cmd <<<"${cmd[0]}"
            ((${#cmd[@]})) && spawn "$ws" "${cmd[@]}"
        fi
    done < <(jq -c '.windows[]' "$snapshot")

    local spots
    mapfile -t spots < <(jq -r '.windows[] | select(.class == "com.mitchellh.ghostty") | .workspace' "$snapshot")
    ((${#spots[@]})) || spots=(1)
    while read -r c; do
        spawn "${spots[i++ % ${#spots[@]}]}" "$self" term "$(jq -r .cwd <<<"$c")" "$(jq -r .claude <<<"$c")"
        sleep 0.3
    done < <(jq -c '.terminals[]' "$snapshot")

    place
    notify 'Session restored' "From $(jq -r .saved "$snapshot" | cut -c1-16 | tr T ' ')"
}

# Browsers open all their windows on the current workspace; move each one to
# where a window with the same class and title used to be.
place() {
    local tries want addr target
    for tries in {1..20}; do
        sleep 1.5
        want="$(jq -c '[.windows[] | select(.class != "com.mitchellh.ghostty")]' "$snapshot")"
        hyprctl clients -j | jq -r --argjson want "$want" '
            ($want | group_by(.class) | map({key: .[0].class, value: .}) | from_entries) as $by
            | group_by(.class)[]
            | . as $live | ($by[$live[0].class] // []) as $old
            | reduce $live[] as $w ({old: $old, out: []};
                (.old | map(.title) | index($w.title)) as $i
                | if $i != null then .out += [[$w.address, .old[$i].workspace]] | .old |= del(.[$i])
                  else . end)
            | .out[] | select(.[1] != null) | @tsv' |
            while IFS=$'\t' read -r addr target; do
                hyprctl eval "hl.dispatch(hl.dsp.window.move({ window = 'address:$addr', workspace = $(lua_string "$target"), follow = false }))" >/dev/null
            done
        # Stop once every saved app window has a live counterpart.
        (($(hyprctl clients -j | jq '[.[] | select(.class != "com.mitchellh.ghostty")] | length') >= $(jq length <<<"$want"))) && ((tries >= 4)) && break
    done
}

case "${1:-}" in
    save) save ;;
    restore) restore ;;
    auto) [[ -f "$armed" ]] && restore ;;
    show) jq . "$snapshot" ;;
    cancel) rm -f "$armed"; notify 'Session restore cancelled' 'The next login will start fresh.' ;;
    term) shift; term "$@" ;;
    *) sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2 ;;
esac

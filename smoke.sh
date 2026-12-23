#!/usr/bin/env bash
# Test actual Blood UI pointer and keyboard input against an isolated server.
set -euo pipefail
cd "$(dirname "$0")"
for cmd in Xvfb xdotool timeout pipewire pw-cli pw-link; do
    command -v "$cmd" >/dev/null || { echo "Missing test dependency: $cmd" >&2; exit 1; }
done

tmp=$(mktemp -d /tmp/rubrum.XXXXXXXX)
cleanup() {
    for p in "${app:-}" "${server:-}" "${xserver:-}"; do
        if [[ -n $p ]]; then
            kill "$p" 2>/dev/null || :
            wait "$p" 2>/dev/null || :
        fi
    done
    rm -r -- "$tmp"
}
trap cleanup EXIT

export XDG_RUNTIME_DIR="$tmp" PIPEWIRE_RUNTIME_DIR="$tmp" PIPEWIRE_REMOTE="$tmp/pipewire-0"
# Prefer a software Vulkan driver on the isolated X server when available.
for driver in /run/opengl-driver/share/vulkan/icd.d/lvp_icd*.json /usr/share/vulkan/icd.d/lvp_icd*.json; do
    if [[ -f $driver ]]; then export VK_DRIVER_FILES="$driver"; break; fi
done
unset WAYLAND_DISPLAY DISPLAY
Xvfb -displayfd 3 -screen 0 1360x900x24 -nolisten tcp 3>"$tmp/display" >"$tmp/xlog" 2>&1 &
xserver=$!
for i in {1..60}; do [[ -s "$tmp/display" ]] && break; sleep .05; done
[[ -s "$tmp/display" ]]
export DISPLAY=":$(cat "$tmp/display")"
start_server() {
    pipewire >"$tmp/pwlog" 2>&1 &
    server=$!
    for i in {1..60}; do [[ -S "$PIPEWIRE_REMOTE" ]] && break; sleep .05; done
    [[ -S "$PIPEWIRE_REMOTE" ]]
    for name in Synth Speakers; do
        pw-cli create-node adapter "{ factory.name=support.null-audio-sink node.name=$name media.class=Audio/Sink object.linger=true audio.position=[ FL FR ] adapter.auto-port-config={ mode=dsp monitor=true position=preserve } }"
    done
    pw-link -o | grep -q 'Synth:monitor_FL'
}
check_links() {
    local count
    for i in {1..40}; do
        count=$(pw-link -l | awk '/\|->/{n++} END{print n+0}')
        if [[ $count == "$1" ]]; then return; fi
        sleep .05
    done
    echo "Expected $1 link(s), saw $count" >&2
    pw-link -l >&2
    exit 1
}
start_server
./rubrum &
app=$!
win=$(timeout 8 xdotool search --sync --onlyvisible --name 'Rubrum' | head -1)
xdotool windowfocus "$win"
sleep .5
# The two 328-point duplex cards are initially stacked at 115% zoom.
xdotool mousemove 797 334 mousedown 1 sleep .1 mousemove 902 400 sleep .1 mousemove 422 513 sleep .1 mouseup 1
check_links 1
xdotool mousemove 423 549 click 1 mousemove 797 370 click 1
check_links 2
xdotool key a sleep .25
# After arrange, Synth and Speakers are in facing columns.
xdotool mousemove 610 424 click 1 key Delete
check_links 1
pw-link -l | grep -q 'Synth:monitor_FR'
xdotool mousemove 610 458 click 3
check_links 0
# Registry changes initiated by a different client.
pw-link Synth:monitor_FL Speakers:playback_FL
sleep .2
xdotool mousemove 610 424 click 3
check_links 0
# Lost server, same numeric ids, new object handles.
kill "$server"
wait "$server" || :
server=""
sleep .25
start_server
sleep 3.4
xdotool mousemove 797 334 click 1 mousemove 422 513 click 1
check_links 1
xdotool key ctrl+q
wait "$app"
app=""
check_links 1
echo "Rubrum smoke test passed"

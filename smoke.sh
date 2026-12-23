#!/usr/bin/env bash
# Test actual Blood UI pointer and keyboard input against an isolated server.
set -euo pipefail
cd "$(dirname "$0")"
for cmd in Xvfb xdotool timeout pipewire pw-cli pw-link pw-cat pw-metadata import; do
    command -v "$cmd" >/dev/null || { echo "Missing test dependency: $cmd" >&2; exit 1; }
done

tmp=$(mktemp -d /tmp/rubrum.XXXXXXXX)
cleanup() {
    for p in "${tone:-}" "${app:-}" "${server:-}" "${xserver:-}"; do
        if [[ -n $p ]]; then
            kill "$p" 2>/dev/null || :
            wait "$p" 2>/dev/null || :
        fi
    done
    rm -r -- "$tmp"
}
trap cleanup EXIT

export XDG_RUNTIME_DIR="$tmp" PIPEWIRE_RUNTIME_DIR="$tmp" PIPEWIRE_REMOTE="$tmp/pipewire-0"
# The test server has no session manager. Provide a writable metadata store.
export XDG_CONFIG_HOME="$tmp"
mkdir -p "$tmp/pipewire/pipewire.conf.d"
echo 'context.objects = [ { factory = metadata args = { metadata.name = default } } ]' >"$tmp/pipewire/pipewire.conf.d/default.conf"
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
        count=$(pw-link -l | awk '/\|->/ && !/rubrum\.levels:/{n++} END{print n+0}')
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
# Passive meters must leave both idle devices suspended.
[[ $(pw-link -l | grep -c '|-> rubrum.levels:') == 4 ]]
for node in Synth Speakers; do
    pw-cli info "$node" | grep -E 'state: "(suspended|idle)"' >/dev/null
done
check_volume() {
    pw-cli enum-params "$1" Props | awk -v expected="$2" '
        /Props:channelVolumes/ { channels = 1; next }
        channels && /Float / {
            if ($2 < expected-.005 || $2 > expected+.005) exit 1
            if (++n == 2) channels = 0
        }
        END { if (n != 2) exit 1 }'
}
# No idle graph counts. Zoom remains visible even without a default output.
xdotool mousemove 55 180 sleep .15
[[ $(import -window "$win" -crop 200x32+18+760 -format '%[fx:round(255*maxima)]' info:) -lt 50 ]]
[[ $(import -window "$win" -crop 52x32+1118+760 -format '%[fx:round(255*maxima)]' info:) -gt 100 ]]
# With no default output the footer still reports the hovered port.
xdotool mousemove 670 282 sleep .25
[[ $(import -window "$win" -crop 80x30+114+761 -format '%[fx:round(255*maxima)]' info:) -gt 100 ]]
# Drag the Synth fader to 50%. Verify both linear gains on the server.
xdotool mousemove 728 364 mousedown 1 sleep .1 mousemove 604 364 sleep .1 mouseup 1
sleep .25
check_volume Synth .125
# Open Synth by clicking its title. The inspector controls just this node.
xdotool mousemove 550 230 click 1 sleep .25
[[ $(import -window "$win" -crop 128x140+422+570 -format '%[fx:round(255*maxima)]' info:) -gt 100 ]]
xdotool mousemove 345 718 click 1 sleep .2
pw-cli enum-params Synth Props | grep -A1 'Props:mute ' | grep 'Bool true' >/dev/null
pw-cli enum-params Speakers Props | grep -A1 'Props:mute ' | grep 'Bool false' >/dev/null
xdotool mousemove 172 672 click 1 sleep .2
pw-cli enum-params Synth Props | awk '/Props:channelVolumes/{f=1} f && /Float /{v[++n]=$2; if(n==2)f=0}
    END {if (n != 2 || v[1]<.12 || v[1]>.13 || v[2]<.06 || v[2]>.065) exit 1}'
xdotool mousemove 233 672 click 1 sleep .15 mousemove 345 718 click 1 sleep .2
pw-cli enum-params Synth Props | grep -A1 'Props:mute ' | grep 'Bool false' >/dev/null
xdotool mousemove 197 718 click 1 sleep .25
check_volume Synth .422
check_volume Speakers 1
xdotool mousemove 139 718 click 1 sleep .25
check_volume Synth .125
xdotool mousemove 597 536 click 1 mousemove 735 625 click 5 sleep .2
# After scrolling another tab, clicking the same header closes the inspector.
# The title stays in exactly the same place while the inspector is open.
xdotool mousemove 550 230 click 1 sleep .2
[[ $(import -window "$win" -crop 18x18+1181+527 -format '%[fx:round(255*maxima)]' info:) -lt 100 ]]
xdotool mousemove 550 230 click 1 sleep .2
[[ $(import -window "$win" -crop 18x18+1181+527 -format '%[fx:round(255*maxima)]' info:) -gt 100 ]]
xdotool mousemove 1190 536 click 1 sleep .2
# Send a constant test signal to just FL on the private server. Read the
# red component from the middle of each Synth monitor bar, then stop.
meter_red() {
    import -window "$win" -crop "1x1+655+$1" -format '%[fx:round(255*r)]' info:
}
head -c 960000 /dev/zero | LC_ALL=C tr '\000' '\040' >"$tmp/signal"
pw-cat --playback --raw --format s16 --channels 2 --rate 48000 --target 0 \
    --properties '{ node.name=Signal adapter.auto-port-config={ mode=dsp position=preserve } }' - <"$tmp/signal" &
tone=$!
for i in {1..40}; do pw-link -o | grep -q 'Signal:output_FL' && break; sleep .05; done
pw-link Signal:output_FL Synth:playback_FL
sleep .5
[[ $(meter_red 293) -gt 200 && $(meter_red 327) -lt 80 ]]
kill "$tone"
wait "$tone" || :
tone=""
sleep .8
[[ $(meter_red 293) -lt 80 ]]
# Stereo starts on. Toggle device grouping with both cables live, then
# disable stereo to test individual patches on the same pair of cards.
xdotool mousemove 797 283 click 1 mousemove 422 515 click 1
check_links 2
xdotool mousemove 917 32 click 1 sleep .15 click 1 sleep .15
check_links 2
# The view switch arranges the linked cards in facing columns.
xdotool mousemove 610 416 click 3
check_links 0
xdotool key a sleep .2 mousemove 1007 32 click 1
# The two 328-point duplex cards are initially stacked at 115% zoom.
xdotool mousemove 797 283 mousedown 1 sleep .1 mousemove 902 400 sleep .1 mousemove 422 515 sleep .1 mouseup 1
check_links 1
xdotool mousemove 423 549 click 1 mousemove 797 317 click 1
check_links 2
xdotool key a sleep .25
# At 60% the old per-dot grid exhausted the renderer before either card.
# Check both solid headers and the dots at the far right of the canvas.
xdotool mousemove 1101 776 click 1 mousemove 1187 776 click 1
xdotool mousemove 1144 776 click 1 mousemove 610 408 click --repeat 4 --delay 90 5 sleep .25
for x in 464 814; do
    [[ $(import -window "$win" -crop "12x12+${x}+368" -format '%[fx:round(255*minima)]' info:) -gt 30 ]]
done
[[ $(import -window "$win" -crop 64x64+1100+200 -format '%[fx:round(255*maxima)]' info:) -gt 30 ]]
xdotool key f sleep .25
# After arrange, Synth and Speakers are in facing columns.
xdotool mousemove 610 399 click 1 key Delete
check_links 1
pw-link -l | grep -q '|-> Speakers:playback_FR'
xdotool mousemove 610 433 click 3
check_links 0
# Registry changes initiated by a different client.
pw-link Synth:monitor_FL Speakers:playback_FL
sleep .2
xdotool mousemove 610 399 click 3
check_links 0
# The center of the chain is red only while a complete pair is locked.
chain_red() {
    import -window "$win" -crop 6x4+607+414 -format '%[fx:round(255*maxima)]' info:
}
# Enable stereo lock. Patch R first, then select the chain and delete.
xdotool mousemove 1007 32 click 1 mousemove 458 433 click 1 mousemove 762 433 click 1
check_links 2
xdotool mousemove 610 610 sleep .2
[[ $(chain_red) -gt 200 ]]
# A horizontal pair has a vertical chain. Sample the upper loop and
# the empty area to the right of the center.
[[ $(import -window "$win" -crop 6x5+607+400 -format '%[fx:round(255*maxima)]' info:) -gt 180 ]]
[[ $(import -window "$win" -crop 5x5+619+413 -format '%[fx:round(255*maxima)]' info:) -lt 80 ]]
xdotool mousemove 1007 32 click 1 sleep .2
[[ $(chain_red) -lt 80 ]]
xdotool mousemove 1007 32 click 1 sleep .2 mousemove 610 416 click 1 key Delete
check_links 0
# Patch L, remove R via secondary click, then turn the lock off.
xdotool mousemove 458 399 click 1 mousemove 762 399 click 1
check_links 2
xdotool mousemove 610 433 click 3
check_links 0
xdotool mousemove 1007 32 click 1
# The footer controls just the current default. Change the default during
# a drag to ensure a move cannot accidentally adjust the next device.
pw-metadata -n default 0 default.audio.sink '{"name":"Speakers"}' Spa:String:JSON >/dev/null
xdotool sleep .25 mousemove 947 776 mousedown 1 sleep .2
check_volume Speakers .422
check_volume Synth .125
pw-metadata -n default 0 default.audio.sink '{"name":"Synth"}' Spa:String:JSON >/dev/null
xdotool sleep .25 mousemove 1008 776 mouseup 1 sleep .2
check_volume Synth .125
xdotool mousemove 825 776 click 1 sleep .2
check_volume Synth .016
check_volume Speakers .422
pw-metadata -n default -d 0 default.audio.sink >/dev/null
xdotool sleep .25 mousemove 886 776 click 1 sleep .2
check_volume Synth .016
# Lost server, same numeric ids, new object handles.
kill "$server"
wait "$server" || :
server=""
sleep .25
start_server
sleep 3.4
xdotool mousemove 797 283 click 1 mousemove 422 515 click 1
check_links 1
xdotool key ctrl+q
wait "$app"
app=""
check_links 1
[[ $(pw-link -l | awk '/rubrum.levels:/{n++} END{print n+0}') == 0 ]]
echo "Rubrum smoke test passed"

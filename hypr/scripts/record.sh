#!/bin/sh
# record.sh full|region: start a Discord-sized recording; run again (either mode) to stop.
# 4.5 Mbit/s keeps 30 s under Discord's 20 MB free upload limit.
if pkill -INT -f '^gpu-screen-recorder '; then exit 0; fi
command -v gpu-screen-recorder >/dev/null || { notify-send "Recording failed" "gpu-screen-recorder is not installed"; exit 1; }

if [ "$1" = region ]; then
    area=$(slurp -f '%wx%h+%x+%y') || exit 0
    set -- -w "$area"
else
    set -- -w "$(hyprctl monitors -j | jq -r '.[] | select(.focused).name')"
fi

dir="$HOME/Videos/Recordings"
mkdir -p "$dir"
file="$dir/$(date +%Y-%m-%d-%H%M%S).mp4"
notify-send -t 2000 "Recording started" "Press the hotkey again to stop"
gpu-screen-recorder "$@" -s 1920x1080 -f 30 -k h264 -bm cbr -q 4500 -ac aac -a default_output -o "$file" 2>"${XDG_RUNTIME_DIR:-/tmp}/record.log"

[ -s "$file" ] || { notify-send "Recording failed" "See ${XDG_RUNTIME_DIR:-/tmp}/record.log"; exit 1; }
printf 'file://%s\r\n' "$file" | wl-copy --type text/uri-list
notify-send "Recording saved ($(du -h "$file" | cut -f1))" "$file (copied to the clipboard)"

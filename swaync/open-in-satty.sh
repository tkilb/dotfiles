#!/bin/sh
# Run by swaync when a notification is clicked: open the image named in its body in satty.
img=$(printf '%s\n' "$SWAYNC_BODY" | sed 's/<[^>]*>/\n/g' | grep -m1 -oE '/.*\.(png|jpe?g|webp)')
[ -f "$img" ] || exit 0
setsid -f satty --filename "$img" --output-filename "${img%.*}-edited.png" >/dev/null 2>&1

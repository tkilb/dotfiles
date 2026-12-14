#!/usr/bin/env bash
set -euo pipefail

CARD="alsa_card.usb-EDIFIER_EDIFIER_G2000_EDI00000X07-01"
PROFILE="output:analog-stereo"
SINK="alsa_output.usb-EDIFIER_EDIFIER_G2000_EDI00000X07-01.analog-stereo"
VOLUME="80%"

# Wait up to 15 seconds for PipeWire and the USB DAC to initialize at startup.
# Exits cleanly without changing audio if the device is not connected.
for _ in $(seq 1 30); do
    if pactl list cards short 2>/dev/null | grep -Fq "$CARD"; then
        pactl set-card-profile "$CARD" "$PROFILE"
        for _ in $(seq 1 10); do
            if pactl list sinks short 2>/dev/null | grep -Fq "$SINK"; then
                sleep 0.5
                pactl set-default-sink "$SINK"
                pactl set-sink-mute "$SINK" 0
                pactl set-sink-volume "$SINK" "$VOLUME"
                exit 0
            fi
            sleep 0.2
        done
        exit 0
    fi
    sleep 0.5
done

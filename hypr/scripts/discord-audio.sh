#!/usr/bin/env bash
# Route V Discord Speaker / V Discord Mic to the right hardware.
# Usage: discord-audio.sh d|s
#   d = desktop: Fifine mic + Edifier speakers
#   s = simrig:  Razer mic + Razer headphones
set -euo pipefail

mode="${1:?usage: discord-audio.sh d|s}"

FIFINE_SRC="alsa_input.usb-FIFINE_Microphones_fifine_Microphone_REV1.0-00.analog-stereo"
RAZER_SRC="alsa_input.usb-Razer_Razer_BlackShark_V2_Pro-00.mono-fallback"
EDIFIER_SINK="alsa_output.usb-EDIFIER_EDIFIER_G2000_EDI00000X07-01.analog-stereo"
RAZER_SINK="alsa_output.usb-Razer_Razer_BlackShark_V2_Pro-00.analog-stereo"

FEEDER_IN="capture.v_discord_mic_feeder"
SPK_OUT="playback.v_discord_speaker"

case "$mode" in
  d) mic="$FIFINE_SRC"; sink="$EDIFIER_SINK" ;;
  s) mic="$RAZER_SRC"; sink="$RAZER_SINK" ;;
  *) echo "usage: discord-audio.sh d|s" >&2; exit 2 ;;
esac

wait_for() {
  for _ in $(seq 1 20); do
    ports="$({ pw-link -o; pw-link -i; } 2>/dev/null || true)"
    grep -Fq "$1:" <<<"$ports" && return 0
    sleep 0.25
  done
  echo "discord-audio: $1 not available, skipping" >&2
  return 1
}

# --- Mic: physical mic -> feeder -> rnnoise -> V Discord Mic ---
if wait_for "$mic" && wait_for "$FEEDER_IN"; then
  # Remove old feeds into the feeder.
  pw-link -l | awk -v n="$FEEDER_IN:" '
    /^[^ ]/ { cur=$0; next }
    index(cur, n)==1 && /\|<-/ { sub(/^ *\|<- */, ""); print $0, cur }
  ' | while read -r src dst; do pw-link -d "$src" "$dst" 2>/dev/null || true; done

  case "$mic" in
    *Razer*) # mono source -> both feeder channels
      pw-link "$mic:capture_MONO" "$FEEDER_IN:input_FL"
      pw-link "$mic:capture_MONO" "$FEEDER_IN:input_FR" ;;
    *)
      pw-link "$mic:capture_FL" "$FEEDER_IN:input_FL"
      pw-link "$mic:capture_FR" "$FEEDER_IN:input_FR" ;;
  esac
fi

# --- Speaker: V Discord Speaker -> hardware sink ---
if wait_for "$sink" && wait_for "$SPK_OUT"; then
  pw-link -l | awk -v n="$SPK_OUT:" '
    /^[^ ]/ { cur=$0; next }
    index(cur, n)==1 && /\|->/ { sub(/^ *\|-> */, ""); print cur, $0 }
  ' | while read -r src dst; do pw-link -d "$src" "$dst" 2>/dev/null || true; done

  pw-link "$SPK_OUT:output_FL" "$sink:playback_FL"
  pw-link "$SPK_OUT:output_FR" "$sink:playback_FR"
fi

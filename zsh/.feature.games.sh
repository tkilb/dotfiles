if [ "$MACHINE" = "linux-box" ]; then
  export XDG_DATA_DIRS="/var/lib/flatpak/exports/share:$HOME/.local/share/flatpak/exports/share:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"

  alias bs="$HOME/Programs/barony-saver/barony-saver.sh"
  alias cpitc='nvim $HOME/.config/cpit/profiles'
  alias cpith='$HOME/.gamefiles/cpit-hud/restart-hud.sh'
  alias doom="pkill -f moltengamepad ; cd $HOME/Programs/doom && npm start"
  alias molten='pkill -f moltengamepad ; moltengamepad -n 1 --rumble'
  alias moltenc='nvim $HOME/.config/moltengamepad/profiles'
  alias proton-tricks='PROTON_VERSION="Proton Experimental" /usr/bin/flatpak run --branch=stable --arch=x86_64 --command=protontricks com.github.Matoking.protontricks --no-term --gui'

  mw5() {
    export STEAM_COMPAT_DATA_PATH="/mnt/gaming/SteamLibrary/steamapps/compatdata/784080"
    export STEAM_COMPAT_CLIENT_INSTALL_PATH="$HOME/.local/share/Steam"
    "/mnt/gaming/SteamLibrary/steamapps/common/Proton - Experimental/proton" run "/mnt/gaming/SteamLibrary/steamapps/common/MechWarrior 5 Mercenaries/MW5Mercs/Binaries/Win64/MechWarrior-Win64-Shipping.exe" "$@"
  }

  mode-d() {
    hyprctl eval 'hl.monitor({ output = "DP-1", mode = "preferred", position = "auto", scale = 1, disabled = false })'
    sleep 4
    hyprctl eval 'hl.monitor({ output = "DP-2", disabled = true })'
    "$HOME/.dotfiles/hypr/scripts/audio-desktop.sh"
    "$HOME/.dotfiles/hypr/scripts/discord-audio.sh" d
    echo "Display mode D (Desktop): Normal monitor (DP-1) enabled, Ultrawide (DP-2) disabled"
    echo "EDIFIER G2000 set as default output (80%)"
    echo "Discord: Fifine mic + Edifier speakers"
  }

  mode-s() {
    hyprctl eval 'hl.monitor({ output = "DP-2", mode = "3840x1600@174.97Hz", position = "0x0", scale = 1, disabled = false })'
    sleep 4
    hyprctl eval 'hl.monitor({ output = "DP-1", disabled = true })'
    sleep 2
    hyprctl dispatch workspace 1
    pactl set-card-profile alsa_card.pci-0000_00_1f.3 output:analog-surround-51+input:analog-stereo
    pactl set-default-sink alsa_output.pci-0000_00_1f.3.analog-surround-51
    echo "Display mode S (Sim Rig): Ultrawide (DP-2) enabled, Normal monitor (DP-1) disabled"
    echo "Built-in analog surround 5.1 set as default output"
    "$HOME/.dotfiles/hypr/scripts/discord-audio.sh" s
    echo "Discord: Razer mic + Razer headphones"
    sleep 2
    powerprofilesctl set performance
  }
fi

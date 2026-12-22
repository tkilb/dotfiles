##################################################
# Shared
##################################################
rsa-keygen() {
  if [[ $1 = '' ]]; then
    echo "Missing argument"
    exit(1)
  else
    ssh-keygen -t rsa -b 4096 -f ~/.ssh/$1 -N "" && cat ~/.ssh/$1.pub
    echo ""
    echo "Created keys:"
    # echo "~/.ssh/$1"
    echo "~/.ssh/$1.pub"
    echo ""
  fi
}

alias dotfiles="cd ~/.dotfiles"

##################################################
# Arch Specific
##################################################
if [[ "$MACHINE" =~ ^(linux-book|linux-box)$ ]]; then
  alias system-update="yay -Syyuu --noconfirm --sudoloop --cleanmenu=false --diffmenu=false --editmenu=false --noremovemake"

  # NAS Backups
  alias mount-onsite-backup="sudo mkdir -p /mnt/onsite-backup && sudo mount /dev/disk/by-label/onsite-backup /mnt/onsite-backup"
  alias unmount-onsite-backup="sudo umount /mnt/onsite-backup ; sudo rmdir /mnt/onsite-backup"
  alias bak-d2="rsync --progress --partial --archive --delete /mnt/nas/d2 /mnt/onsite-backup/d2"
  alias bak-d3="rsync --progress --partial --archive --delete /mnt/nas/d3 /mnt/onsite-backup/d3"
fi

##################################################
# Debian Specific
##################################################
if [[ "$MACHINE" = "pi-server" ]]; then
  alias system-update="sudo apt update && sudo DEBIAN_FRONTEND=noninteractive apt upgrade -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold && (command -v brew &>/dev/null && brew update && HOMEBREW_NO_ASK=1 brew upgrade || true)"
fi

##################################################
# Mac Specific
##################################################
if [[ "$MACHINE" = "work-book" ]]; then
  alias system-update="brew update && brew outdated && HOMEBREW_NO_ASK=1 brew upgrade"
fi


ANSIBLE_CONFIG="$HOME/.ansible/ansible.cfg"

playbook() {
  local _playbook_dir="$HOME/.dotfiles/ansible/playbooks/arch"
  local _opt

  while getopts "dms" _opt; do
    case $_opt in
    d) _playbook_dir="$HOME/.dotfiles/ansible/playbooks/debian" ;;
    f) _playbook_dir="$HOME/.dotfiles/ansible/playbooks/fedora" ;;
    m) _playbook_dir="$HOME/.dotfiles/ansible/playbooks/mac" ;;
    s) _playbook_dir="$HOME/.dotfiles/ansible/playbooks/shared" ;;
    esac
  done
  shift $((OPTIND - 1))

  if [ "$#" -eq 0 ]; then
    ls -1 $_playbook_dir
  else
    ansible-playbook -K $_playbook_dir/$1.yaml
  fi
}

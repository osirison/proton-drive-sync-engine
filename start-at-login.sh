#!/usr/bin/env bash
#
# start-at-login.sh — choose whether the engine starts by itself when you log in, and check what
# else has to be true for it to sync straight away.
#
#   ./start-at-login.sh status    # report; change nothing (the default with no argument)
#   ./start-at-login.sh on        # systemctl --user enable proton-syncd.service
#   ./start-at-login.sh off       # systemctl --user disable proton-syncd.service
#
# User level only: it never uses sudo and never touches linger, PAM or the desktop app's autostart
# entry. `on` is already what ./setup.sh does, so this is for undoing it (`off`) and for checking.
#
# Reuses setup.sh's output helpers and config_home by sourcing it (its main is guarded, so sourcing
# only defines functions).
#
# Overridable for tests: PROTON_SYNC_LINGER_DIR (default /var/lib/systemd/linger) and
# PROTON_SYNC_PAM_DIRS (colon-separated directories searched for pam_gnome_keyring.so).

set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=setup.sh
source "${script_dir}/setup.sh" # err/warn/step/note/require_command/config_home

unit_name="proton-syncd.service"
autostart_file_name="app.protondrivesync.engine.desktop"

# ---- usage ------------------------------------------------------------------------------------

usage() {
  cat <<'USAGE'
Usage:
  start-at-login.sh [status]   # report what starts at login and what the keyring needs (default)
  start-at-login.sh on         # the engine starts by itself at every login
  start-at-login.sh off        # it does not (a running engine keeps running)

`on` and `off` only enable or disable the engine's systemd user service, at user level. They never
touch linger, the keyring's PAM module or the desktop app's autostart entry; `status` only reports
those.

Options:
  -h, --help             Show this help.
USAGE
}

# ---- checks -----------------------------------------------------------------------------------

login_user() {
  printf '%s\n' "${USER:-$(id -un)}"
}

engine_enabled() {
  local state
  state="$(systemctl --user is-enabled "${unit_name}" 2>/dev/null || true)"
  [[ "${state}" == enabled* ]]
}

# Linger keeps the user's services running with nobody logged in: a file named after the user.
linger_enabled() {
  [[ -e "${PROTON_SYNC_LINGER_DIR:-/var/lib/systemd/linger}/$(login_user)" ]]
}

# The PAM module that unlocks the GNOME keyring with the login password.
keyring_pam_module_present() {
  local dirs="${PROTON_SYNC_PAM_DIRS:-/usr/lib64/security:/usr/lib/security:/lib/security:/lib64/security:/usr/lib/*-linux-gnu/security}"
  local IFS=:
  local dir
  shopt -s nullglob
  # shellcheck disable=SC2086 # split on ':' and expanded as globs, on purpose
  for dir in ${dirs}; do
    if [[ -e "${dir}/pam_gnome_keyring.so" ]]; then
      shopt -u nullglob
      return 0
    fi
  done
  shopt -u nullglob
  return 1
}

app_autostart_path() {
  printf '%s/autostart/%s\n' "$(config_home)" "${autostart_file_name}"
}

app_autostarts() {
  [[ -e "$(app_autostart_path)" ]]
}

yes_no() {
  if "$@"; then printf 'yes'; else printf 'no'; fi
}

# ---- commands ---------------------------------------------------------------------------------

cmd_status() {
  step "What starts at login"
  note "engine starts at login:          $(yes_no engine_enabled)"
  note "engine starts before login:      $(yes_no linger_enabled)   (linger)"
  note "keyring PAM unlock module found: $(yes_no keyring_pam_module_present)   (pam_gnome_keyring.so)"
  note "desktop app autostart entry:     $(yes_no app_autostarts)   ($(app_autostart_path))"
  if ! app_autostarts; then
    note "  none of this project's installers create a desktop app autostart entry"
  fi
  if ! keyring_pam_module_present; then
    note ""
    note "pam_gnome_keyring.so was not found. On a GNOME-keyring desktop the distro package (Fedora:"
    note "gnome-keyring-pam) unlocks the keyring at login, as long as the keyring password matches"
    note "the login password. Without it you may be asked to unlock the keyring after every login."
  fi
}

cmd_on() {
  step "Starting the engine at every login"
  systemctl --user enable "${unit_name}"
  note "Done. It starts at your next login. To start it now:  systemctl --user start proton-syncd"
}

cmd_off() {
  step "Not starting the engine at login"
  systemctl --user disable "${unit_name}"
  note "Done. This does not stop an engine that is running now. To stop it:"
  note "  systemctl --user stop proton-syncd"
}

# ---- main -------------------------------------------------------------------------------------

main() {
  local action="status"
  case "${1-}" in
    "") ;;
    -h | --help) usage; exit 0 ;;
    status | on | off) action="$1" ;;
    *) usage >&2; err "unknown argument: $1 (try --help)" ;;
  esac
  if (($# > 1)); then
    usage >&2
    err "too many arguments (try --help)"
  fi

  require_command systemctl "this manages a systemd *user* service; systemd is required"
  case "${action}" in
    status) cmd_status ;;
    on) cmd_on ;;
    off) cmd_off ;;
  esac
}

main "$@"

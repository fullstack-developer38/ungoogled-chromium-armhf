#!/bin/sh
# Launcher for ungoogled-chromium (armhf build, X11, software rendering).
#
# Extra command line flags are read from (one flag per line, '#' starts a comment):
#   /etc/ungoogled-chromium/flags                          (system-wide defaults)
#   ${XDG_CONFIG_HOME:-~/.config}/ungoogled-chromium-flags.conf   (per user)
# Flags given on the command line come last and win.

APP_DIR=/usr/lib/ungoogled-chromium
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"

read_flags() {
    [ -r "$1" ] || return 0
    sed -e 's/[[:space:]]#.*$//' -e 's/^#.*$//' -e '/^[[:space:]]*$/d' "$1" | tr '\n' ' '
}

SYSTEM_FLAGS="$(read_flags /etc/ungoogled-chromium/flags)"
USER_FLAGS="$(read_flags "$CONFIG_HOME/ungoogled-chromium-flags.conf")"

CHROME_WRAPPER="$(readlink -f "$0")"
CHROME_DESKTOP="ungoogled-chromium.desktop"
export CHROME_WRAPPER CHROME_DESKTOP

# Own profile directory, so it never touches a profile of Debian's chromium (~/.config/chromium).
# shellcheck disable=SC2086
exec "$APP_DIR/chrome" \
    --user-data-dir="$CONFIG_HOME/ungoogled-chromium" \
    $SYSTEM_FLAGS $USER_FLAGS "$@"

#!/bin/sh
# ungoogled-chromium launcher
# flags are read from /etc/ungoogled-chromium/flags and
# ~/.config/ungoogled-chromium-flags.conf (one per line, # = comment).
# command line args go last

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

# separate profile dir so it doesn't mess with debian's chromium
# shellcheck disable=SC2086
exec "$APP_DIR/chrome" \
    --user-data-dir="$CONFIG_HOME/ungoogled-chromium" \
    $SYSTEM_FLAGS $USER_FLAGS "$@"

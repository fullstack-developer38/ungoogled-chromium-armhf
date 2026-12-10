#!/bin/bash
# Write DEBIAN/control and build the .deb (runs on the CI host after resolve-deps.sh).
set -euo pipefail

_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
_deb="${_root}/build/deb"
_pkg="${_deb}/pkgroot"
_version="$(cat "${_deb}/version")"

_deps="$(sed -n 's/^shlibs:Depends=//p' "${_deb}/shlibs.txt")"
[ -n "${_deps}" ] || { echo "ERROR: no dependencies in shlibs.txt"; exit 1; }

# GTK 3 is loaded at runtime with dlopen (file pickers, dialogs), so it is not in the ELF NEEDED list
_deps="${_deps}, libgtk-3-0"

_size="$(du -sk --exclude=DEBIAN "${_pkg}" | cut -f1)"

cat > "${_deb}/control" <<EOF
Package: ungoogled-chromium
Version: ${_version}
Architecture: armhf
Maintainer: ungoogled-chromium armhf build <noreply@localhost>
Installed-Size: ${_size}
Depends: ${_deps}
Recommends: fonts-liberation, libpulse0, xdg-utils
Section: web
Priority: optional
Homepage: https://github.com/ungoogled-software/ungoogled-chromium
Description: ungoogled-chromium web browser (armhf, X11, software rendering)
 Chromium ${_version%-*} without Google integration (ungoogled-chromium ${_version}),
 built for Debian 12 "bookworm" on 32-bit ARMv7 hard-float CPUs with NEON.
 .
 This build is tuned for low-memory devices without a working GPU driver:
 X11 only (no Wayland), CPU rendering with SwiftShader WebGL, and the setuid
 sandbox helper for kernels without user namespaces. Default command line
 flags live in /etc/ungoogled-chromium/flags.
EOF

cp "${_deb}/control" "${_pkg}/DEBIAN/control"

_file="${_deb}/ungoogled-chromium_${_version}_armhf.deb"
dpkg-deb --root-owner-group -Zxz --build "${_pkg}" "${_file}"

dpkg-deb --info "${_file}"
dpkg-deb --contents "${_file}" | grep -E "chrome-sandbox|usr/bin/|etc/" || true
ls -la "${_file}"
sha256sum "${_file}" | tee "${_file}.sha256"

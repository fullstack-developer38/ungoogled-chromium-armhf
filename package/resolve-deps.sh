#!/bin/bash
# Work out the Debian 12 (bookworm) armhf runtime dependencies of the staged package.
# Runs inside an emulated `debian:bookworm` linux/arm/v7 container with the repo mounted at /repo.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

_deb=/repo/build/deb
_pkg="${_deb}/pkgroot"
_lib="${_pkg}/usr/lib/ungoogled-chromium"

apt-get update -qq
apt-get install -y -qq --no-install-recommends binutils dpkg-dev apt-file file > /dev/null
apt-file update > /dev/null

# every ELF file shipped in the package
mapfile -t _elfs < <(find "${_lib}" -type f -exec sh -c 'file -b "$1" | grep -q "^ELF" && echo "$1"' _ {} \;)
[ "${#_elfs[@]}" -gt 0 ] || { echo "ERROR: no ELF files staged"; exit 1; }

# sanity: everything must be 32-bit ARM, and chrome must use the hard-float ABI (armhf)
for f in "${_elfs[@]}"; do
    if ! file -b "$f" | grep -q "ELF 32-bit LSB.*ARM, EABI5"; then
        echo "ERROR: $f is not a 32-bit ARM EABI5 binary: $(file -b "$f")"
        exit 1
    fi
done
readelf -h -l "${_lib}/chrome" | grep -E "Flags:|interpreter" || true
if ! readelf -A "${_lib}/chrome" | grep -q "Tag_ABI_VFP_args: VFP registers"; then
    echo "ERROR: chrome is not built for the hard-float ABI"
    readelf -A "${_lib}/chrome"
    exit 1
fi

# NEEDED sonames, minus the shared libraries bundled in the package
mapfile -t _bundled < <(cd "${_lib}" && ls -1 ./*.so ./*.so.* 2>/dev/null | sed 's|^\./||' || true)
_system_needed=()
while read -r so; do
    [ -n "$so" ] || continue
    _is_bundled=0
    for b in "${_bundled[@]}"; do [ "$so" = "$b" ] && _is_bundled=1; done
    [ "${_is_bundled}" -eq 1 ] || _system_needed+=("$so")
done < <(for f in "${_elfs[@]}"; do readelf -d "$f" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p'; done | sort -u)
printf '%s\n' "${_system_needed[@]}" > "${_deb}/needed-libs.txt"
echo "System libraries needed:"; cat "${_deb}/needed-libs.txt"

# map each soname to its bookworm package and install those packages, so that
# dpkg-shlibdeps can read their shlibs/symbols information
_pkgs=()
_missing=0
for so in "${_system_needed[@]}"; do
    _re="$(printf '%s' "$so" | sed 's/[.+]/\\&/g')"
    _p="$(apt-file search -x "/${_re}\$" | grep -E ": /?(usr/)?lib/(arm-linux-gnueabihf/)?${_re}\$" | cut -d: -f1 | sort -u | head -n1 || true)"
    if [ -z "${_p}" ]; then
        echo "ERROR: no Debian 12 armhf package provides ${so}"
        _missing=1
    else
        echo "  ${so} -> ${_p}"
        _pkgs+=("${_p}")
    fi
done
[ "${_missing}" -eq 0 ] || exit 1
apt-get install -y -qq --no-install-recommends "${_pkgs[@]}" > /dev/null

# dpkg-shlibdeps needs a debian/control in its working directory
_work="$(mktemp -d)"
mkdir -p "${_work}/debian"
printf 'Source: ungoogled-chromium\n\nPackage: ungoogled-chromium\nArchitecture: armhf\n' > "${_work}/debian/control"
# (--ignore-missing-info only skips libraries bundled in the package itself; every system
#  library was mapped and installed above, and test-deb.sh verifies with ldd in a clean system)
(cd "${_work}" && dpkg-shlibdeps -O --ignore-missing-info -l"${_lib}" "${_elfs[@]}") > "${_deb}/shlibs.txt"
echo "dpkg-shlibdeps result:"; cat "${_deb}/shlibs.txt"
grep -q '^shlibs:Depends=.' "${_deb}/shlibs.txt" || { echo "ERROR: dpkg-shlibdeps produced no dependencies"; exit 1; }

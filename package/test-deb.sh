#!/bin/bash
# install the .deb in a clean bookworm armhf container and check it works
# runs in a debian:bookworm arm/v7 container (qemu), repo at /repo
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

_dir=/repo/build/deb
_test="${_dir}/test"
mkdir -p "${_test}"

_deb="$(ls "${_dir}"/ungoogled-chromium_*_armhf.deb)"
cp "${_deb}" /tmp/
_local="/tmp/$(basename "${_deb}")"

apt-get update -qq

# the docker image is usually behind on security updates, upgrade first so the
# no-upgrade check below only catches upgrades caused by our package
echo "== 0. apt upgrade the test container"
apt-get -y -qq upgrade > /dev/null
apt-get install -y -qq --no-install-recommends ca-certificates curl xz-utils > /dev/null

echo "== 1a. Depends vs debian 12.0 versions"
# -> installing never forces a lib upgrade on any bookworm
_snap="https://snapshot.debian.org/archive/debian/20230611T000000Z/dists/bookworm/main/binary-armhf/Packages.xz"
if curl -fsSL --retry 5 --max-time 600 "${_snap}" | xz -d > /tmp/bookworm-12.0-Packages; then
    awk '/^Package: /{p=$2} /^Version: /{print p, $2}' /tmp/bookworm-12.0-Packages > /tmp/v120
    dpkg-deb -f "${_local}" Depends | tr ',' '\n' | sed 's/^ *//; s/ *$//' > /tmp/depends
    _bad=0
    while read -r _dep; do
        [ -n "${_dep}" ] || continue
        _ok=no
        _alts="$(printf '%s\n' "${_dep}" | tr '|' '\n')"
        while read -r _alt; do
            _name="$(printf '%s\n' "${_alt}" | awk '{print $1}')"
            _rel="$(printf '%s\n' "${_alt}" | sed -n 's/.*(\([<>=]*\) *\([^)]*\)).*/\1 \2/p')"
            _have="$(awk -v p="${_name}" '$1==p{print $2; exit}' /tmp/v120)"
            [ -n "${_have}" ] || continue
            if [ -z "${_rel}" ] || dpkg --compare-versions "${_have}" ${_rel}; then _ok=yes; fi
        done <<< "${_alts}"
        printf '%-45s %s\n' "${_dep}" "${_ok}" | tee -a "${_test}/depends-vs-12.0.txt"
        [ "${_ok}" = yes ] || _bad=1
    done < /tmp/depends
    if [ "${_bad}" -ne 0 ]; then
        echo "ERROR: some deps need newer versions than debian 12.0"
        exit 1
    fi
else
    echo "WARNING: couldn't get the 12.0 package list, skipping 1a" | tee "${_test}/depends-vs-12.0.txt"
fi

echo "== 1b. dry run, nothing may get upgraded"
apt-get install -s "${_local}" | tee "${_test}/apt-simulate.txt"
if grep -E '^Inst [^ ]+ \[' "${_test}/apt-simulate.txt"; then
    echo "ERROR: install would upgrade system packages"
    exit 1
fi

echo "== 2. install"
if ! apt-get install -y --no-install-recommends "${_local}" > "${_test}/apt-install.log" 2>&1; then
    cat "${_test}/apt-install.log"
    exit 1
fi
tail -n 5 "${_test}/apt-install.log"

echo "== 3. ldd"
ldd /usr/lib/ungoogled-chromium/chrome | tee "${_test}/ldd-chrome.txt"
if grep -q "not found" "${_test}/ldd-chrome.txt"; then
    echo "ERROR: missing libs"
    exit 1
fi

echo "== 4. chrome-sandbox perms"
stat -c '%A %U:%G %n' /usr/lib/ungoogled-chromium/chrome-sandbox | tee "${_test}/sandbox-perms.txt"
if [ "$(stat -c '%a %U' /usr/lib/ungoogled-chromium/chrome-sandbox)" != "4755 root" ]; then
    echo "ERROR: chrome-sandbox should be 4755 root"
    exit 1
fi

echo "== 5. --version as normal user"
useradd -m tester
su tester -s /bin/sh -c 'ungoogled-chromium --version' | tee "${_test}/version.txt"
grep -q "Chromium" "${_test}/version.txt" || { echo "ERROR: --version failed"; exit 1; }

echo "== 6. render test (best effort)"
RENDER_MODE=single bash /repo/package/render-test.sh

echo "all good"

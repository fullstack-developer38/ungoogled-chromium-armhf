#!/bin/bash
# Install the .deb in a clean Debian 12 armhf container the same way the user will, then smoke-test it.
# Runs inside an emulated `debian:bookworm` linux/arm/v7 container with the repo mounted at /repo.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

_dir=/repo/build/deb
_test="${_dir}/test"
mkdir -p "${_test}"

_deb="$(ls "${_dir}"/ungoogled-chromium_*_armhf.deb)"
cp "${_deb}" /tmp/
_local="/tmp/$(basename "${_deb}")"

apt-get update -qq

# The debian:bookworm image can be older than the newest bookworm security updates. Bring it
# up to date first, so the check below only reacts to upgrades our package itself would cause
# and not to apt mixing new dependencies with stale base libraries.
echo "== 0. bring the test system up to date (like a normal Debian 12 install)"
apt-get -y -qq upgrade > /dev/null
apt-get install -y -qq --no-install-recommends ca-certificates curl xz-utils > /dev/null

echo "== 1a. every Depends must already be met by the original Debian 12.0 release (June 2023)"
# This proves the package never forces an upgrade of a library on any bookworm system.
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
        echo "ERROR: some Depends need newer versions than Debian 12.0 has"
        exit 1
    fi
else
    echo "WARNING: could not download the Debian 12.0 package list; check 1a skipped" | tee "${_test}/depends-vs-12.0.txt"
fi

echo "== 1b. dry run: installing must not upgrade any package that is already installed"
apt-get install -s "${_local}" | tee "${_test}/apt-simulate.txt"
if grep -E '^Inst [^ ]+ \[' "${_test}/apt-simulate.txt"; then
    echo "ERROR: installing the package would upgrade existing system packages"
    exit 1
fi

echo "== 2. install"
if ! apt-get install -y --no-install-recommends "${_local}" > "${_test}/apt-install.log" 2>&1; then
    cat "${_test}/apt-install.log"
    exit 1
fi
tail -n 5 "${_test}/apt-install.log"

echo "== 3. every shared library of chrome resolves"
ldd /usr/lib/ungoogled-chromium/chrome | tee "${_test}/ldd-chrome.txt"
if grep -q "not found" "${_test}/ldd-chrome.txt"; then
    echo "ERROR: chrome has unresolved libraries"
    exit 1
fi

echo "== 4. sandbox helper is setuid root"
stat -c '%A %U:%G %n' /usr/lib/ungoogled-chromium/chrome-sandbox | tee "${_test}/sandbox-perms.txt"
if [ "$(stat -c '%a %U' /usr/lib/ungoogled-chromium/chrome-sandbox)" != "4755 root" ]; then
    echo "ERROR: chrome-sandbox must be mode 4755 owned by root"
    exit 1
fi

echo "== 5. the browser starts (via the launcher, as a normal user)"
useradd -m tester
su tester -s /bin/sh -c 'ungoogled-chromium --version' | tee "${_test}/version.txt"
grep -q "Chromium" "${_test}/version.txt" || { echo "ERROR: --version failed"; exit 1; }

echo "== 6. best-effort render tests under QEMU (slow; failures here do not fail the job)"
cat > /tmp/webgl.html <<'EOF'
<html><body><script>
var g = document.createElement("canvas").getContext("webgl");
var r = "none";
if (g) {
  var d = g.getExtension("WEBGL_debug_renderer_info");
  r = g.getParameter(g.VERSION) + " | " + (d ? g.getParameter(d.UNMASKED_RENDERER_WEBGL) : "?");
}
document.body.textContent = "WEBGL=" + r + " UA=" + navigator.userAgent;
</script></body></html>
EOF
chmod 644 /tmp/webgl.html
_chrome="/usr/lib/ungoogled-chromium/chrome --headless=new --no-sandbox --use-angle=swiftshader --enable-unsafe-swiftshader --user-data-dir=/tmp/hl"
set +e
su tester -s /bin/sh -c "timeout 900 ${_chrome} --dump-dom file:///tmp/webgl.html" > "${_test}/webgl-dom.html" 2> "${_test}/webgl.log"
echo "webgl test exit code: $?" | tee -a "${_test}/webgl.log"
grep -o 'WEBGL=[^<]*' "${_test}/webgl-dom.html"
su tester -s /bin/sh -c "cd /tmp && timeout 900 ${_chrome} --window-size=1280,800 --screenshot=/tmp/example.png https://example.com" > "${_test}/screenshot.log" 2>&1
echo "screenshot test exit code: $?" | tee -a "${_test}/screenshot.log"
cp /tmp/example.png "${_test}/" 2>/dev/null
set -e

echo "All required checks passed."

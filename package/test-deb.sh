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

echo "== 1. dry run: installing must not upgrade any package that is already installed"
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

#!/bin/bash
# Best-effort headless render checks for the installed package: WebGL through SwiftShader and a
# page screenshot. Results go to build/deb/test/. Always exits 0; read the results.
#
# Under QEMU user-mode emulation Chrome cannot launch its GPU/renderer child processes
# ("GPU process launch failed"), so these checks run everything in one process with
# --single-process. On real hardware the browser runs in its normal multi-process mode.
set -uo pipefail

_test=/repo/build/deb/test
mkdir -p "${_test}"
id tester > /dev/null 2>&1 || useradd -m tester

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

_chrome="/usr/lib/ungoogled-chromium/chrome --headless=new --no-sandbox --single-process --no-zygote"
_chrome+=" --use-angle=swiftshader --enable-unsafe-swiftshader --user-data-dir=/tmp/hl"

su tester -s /bin/sh -c "timeout 900 ${_chrome} --dump-dom file:///tmp/webgl.html" \
    > "${_test}/webgl-dom.html" 2> "${_test}/webgl.log"
echo "webgl test exit code: $?" | tee -a "${_test}/webgl.log"
grep -o 'WEBGL=[^<]*' "${_test}/webgl-dom.html" || echo "WEBGL result: none"

su tester -s /bin/sh -c "cd /tmp && timeout 900 ${_chrome} --window-size=1280,800 --screenshot=/tmp/example.png https://example.com" \
    > "${_test}/screenshot.log" 2>&1
echo "screenshot test exit code: $?" | tee -a "${_test}/screenshot.log"
if cp /tmp/example.png "${_test}/" 2> /dev/null; then
    echo "screenshot saved: $(stat -c %s "${_test}/example.png") bytes"
else
    echo "screenshot: none"
fi
exit 0

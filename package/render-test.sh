#!/bin/bash
# Best-effort headless render checks for the installed package: WebGL through SwiftShader and a
# page screenshot. Results go to build/deb/test/. Always exits 0; read the results.
#
# RENDER_MODE=single: run everything in one process (--single-process). Needed under QEMU
#   user-mode emulation, where Chrome cannot launch its GPU/renderer child processes
#   ("GPU process launch failed").
# RENDER_MODE=multi (default): the normal multi-process browser, as on real hardware. Also
#   tries one run with the sandbox enabled (the setuid chrome-sandbox when user namespaces
#   are unavailable, as on the PlayStation Classic kernel).
set -uo pipefail

_mode="${RENDER_MODE:-multi}"
_test=/repo/build/deb/test
mkdir -p "${_test}"
id tester > /dev/null 2>&1 || useradd -m tester
echo "render mode: ${_mode}, kernel: $(uname -m), cpu: $(grep -m1 -E '^(model name|Processor|CPU part)' /proc/cpuinfo)" \
    | tee "${_test}/render-env.txt"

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

_base="/usr/lib/ungoogled-chromium/chrome --headless=new --use-angle=swiftshader --enable-unsafe-swiftshader"
_nosb="${_base} --no-sandbox --user-data-dir=/tmp/hl"
if [ "${_mode}" = single ]; then
    _nosb+=" --single-process --no-zygote"
fi

# $1 = name, $2 = chrome command line (run as the unprivileged tester user)
run_webgl() {
    su tester -s /bin/sh -c "timeout 900 $2 --dump-dom file:///tmp/webgl.html" \
        > "${_test}/$1-dom.html" 2> "${_test}/$1.log"
    echo "$1 exit code: $?" | tee -a "${_test}/$1.log"
    grep -o 'WEBGL=[^<]*' "${_test}/$1-dom.html" || echo "$1 result: none"
}

run_webgl webgl "${_nosb}"

su tester -s /bin/sh -c "cd /tmp && timeout 900 ${_nosb} --window-size=1280,800 --screenshot=/tmp/example.png https://example.com" \
    > "${_test}/screenshot.log" 2>&1
echo "screenshot exit code: $?" | tee -a "${_test}/screenshot.log"
if cp /tmp/example.png "${_test}/" 2> /dev/null; then
    echo "screenshot saved: $(stat -c %s "${_test}/example.png") bytes"
else
    echo "screenshot: none"
fi

if [ "${_mode}" = multi ]; then
    # Sandboxed run: no --no-sandbox. Chrome uses user namespaces when it can, otherwise the
    # setuid helper /usr/lib/ungoogled-chromium/chrome-sandbox.
    run_webgl webgl-sandboxed "${_base} --user-data-dir=/tmp/hl-sb"
    su tester -s /bin/sh -c "timeout 600 ${_base} --user-data-dir=/tmp/hl-sb --dump-dom chrome://sandbox" \
        > "${_test}/sandbox-status.html" 2> "${_test}/sandbox-status.log"
    echo "sandbox status exit code: $?" | tee -a "${_test}/sandbox-status.log"
    sed -e 's/<[^>]*>/ /g' "${_test}/sandbox-status.html" | tr -s ' \n' | head -c 2000; echo
fi
chmod -R a+rwX "${_test}"
exit 0

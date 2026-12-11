#!/bin/bash
# Diagnostics after a render-test crash: run the browser under gdb (single process, so gdb sees
# every thread) and print the faulting instruction, registers, backtrace and where the chrome
# binary and its bundled libraries are loaded. Needs a container started with
# --cap-add SYS_PTRACE. Full output: build/deb/test/crash-diag-full.txt
set -uo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
cp build/deb/ungoogled-chromium_*_armhf.deb /tmp/
apt-get install -y -qq --no-install-recommends gdb /tmp/ungoogled-chromium_*_armhf.deb > /dev/null 2>&1
_out=/repo/build/deb/test
mkdir -p "${_out}"
_url="${1:-file:///tmp/webgl.html}"
cat > /tmp/webgl.html <<'HTML'
<html><body><script>
var g = document.createElement("canvas").getContext("webgl");
document.body.textContent = "WEBGL=" + (g ? g.getParameter(g.VERSION) : "none");
</script></body></html>
HTML
gdb -batch -nx \
    -ex 'set pagination off' \
    -ex 'handle SIGPIPE nostop noprint pass' \
    -ex 'handle SIGUSR1 nostop noprint pass' \
    -ex 'handle SIGUSR2 nostop noprint pass' \
    -ex run \
    -ex 'echo \n===== SIGNAL INFO =====\n' \
    -ex 'p $_siginfo' \
    -ex 'echo \n===== REGISTERS =====\n' \
    -ex 'info registers' \
    -ex 'echo \n===== CODE AT PC =====\n' \
    -ex 'x/16i $pc-32' \
    -ex 'echo \n===== BACKTRACE =====\n' \
    -ex 'bt 30' \
    -ex 'echo \n===== MAPPINGS =====\n' \
    -ex 'info proc mappings' \
    --args /usr/lib/ungoogled-chromium/chrome --headless=new --no-sandbox --single-process --no-zygote \
        --use-angle=swiftshader --enable-unsafe-swiftshader --user-data-dir=/tmp/hl-gdb \
        --dump-dom "${_url}" > "${_out}/crash-diag-full.txt" 2>&1
# Summary: everything but the long mapping list and D-Bus noise, then the executable
# mappings (so the faulting PC can be matched to a file and offset).
grep -vE '^\s+0x[0-9a-f]+\s+0x[0-9a-f]+\s+0x[0-9a-f]+\s+0x|dbus/' "${_out}/crash-diag-full.txt" | tail -n 150
echo "===== EXECUTABLE MAPPINGS ====="
grep -E '^\s+0x[0-9a-f]+\s+0x[0-9a-f]+\s+0x[0-9a-f]+\s+0x[0-9a-f]+\s+r-xp' "${_out}/crash-diag-full.txt"
chmod -R a+rwX "${_out}"
exit 0

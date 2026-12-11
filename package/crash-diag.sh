#!/bin/bash
# Diagnostics after a render-test crash: run the browser under gdb (single process, so gdb sees
# every thread) and print the faulting instruction, registers, backtrace and the load address
# of the chrome binary. Needs a container started with --cap-add SYS_PTRACE.
set -uo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
cp build/deb/ungoogled-chromium_*_armhf.deb /tmp/
apt-get install -y -qq --no-install-recommends gdb /tmp/ungoogled-chromium_*_armhf.deb > /dev/null
cat /proc/cpu/alignment 2> /dev/null || echo "no /proc/cpu/alignment"
gdb -batch -nx \
    -ex 'set pagination off' \
    -ex 'handle SIGPIPE nostop noprint pass' \
    -ex 'handle SIGUSR1 nostop noprint pass' \
    -ex 'handle SIGUSR2 nostop noprint pass' \
    -ex run \
    -ex 'info registers' \
    -ex 'x/12i $pc-24' \
    -ex 'bt 20' \
    -ex 'info sharedlibrary' \
    -ex 'info proc mappings' \
    --args /usr/lib/ungoogled-chromium/chrome --headless=new --no-sandbox --single-process --no-zygote \
        --use-angle=swiftshader --enable-unsafe-swiftshader --user-data-dir=/tmp/hl-gdb \
        --dump-dom https://example.com 2>&1 | tail -n 400
exit 0

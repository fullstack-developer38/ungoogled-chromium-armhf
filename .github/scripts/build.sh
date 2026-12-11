#!/bin/bash
set -euxo pipefail

clone=false
use_gentoo_source_tar=false
if [[ "${1:-}" == "-c" ]]; then
    clone=true && shift
elif [[ "${1:-}" == "-g" ]]; then
    use_gentoo_source_tar=true && shift
fi
crubit_rev="${1:-""}"

. "/repo/scripts/shared.sh"

setup_paths

if [ "$_prepare_only" = true ]; then
    fetch_sources "$clone" "$use_gentoo_source_tar" "$crubit_rev"
    apply_patches
    apply_domsub
	install_rustup
    write_gn_args
    fix_tool_downloading
    setup_toolchain
    gn_gen
else
    _task_timeout=18000
    export RUSTC_BOOTSTRAP=1
    export RUSTFLAGS+=' -Clink-args=-Wl,-z,origin -Clink-args=-Wl,-rpath,$ORIGIN/../lib'
    
	cd "$_src_dir"

    # A tree restored from an earlier run's cache was patched with that run's patch set;
    # bring it up to date with patches added since (see patches/incremental.series).
    while read -r _p; do
        case "$_p" in ''|'#'*) continue ;; esac
        if patch -p1 -R -s -f --dry-run < "/repo/patches/$_p" > /dev/null 2>&1; then
            echo "patch already applied: $_p"
        else
            patch -p1 -s -f --no-backup-if-mismatch < "/repo/patches/$_p"
            echo "patch applied: $_p"
        fi
    done < /repo/patches/incremental.series

    set +e
	timeout -k 5m -s INT "${_task_timeout}"s ninja -C out/Default chrome chrome_sandbox
    rc=$?
    set -e

    if [ "${_gha_final}" != "true" ] && [ "$rc" -eq 124 ]; then
        echo "Task timed out after ${_task_timeout}s; continuing in next run."
        echo "status=running" >> "$GITHUB_OUTPUT"
        exit 0
    elif [ "$rc" -eq 0 ] && [ -x "${_out_dir}/chrome" ] && [ -x "${_out_dir}/chrome_sandbox" ]; then
        echo "status=completed" >> "$GITHUB_OUTPUT"
    fi

    exit "$rc"
fi

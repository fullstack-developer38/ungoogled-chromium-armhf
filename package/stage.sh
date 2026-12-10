#!/bin/bash
# Stage the file tree of the armhf .deb from the build output (runs on the x86_64 CI host).
set -euo pipefail

_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
_src="${_root}/build/src"
_out="${_src}/out/Default"
_deb="${_root}/build/deb"
_pkg="${_deb}/pkgroot"
_lib="${_pkg}/usr/lib/ungoogled-chromium"
_strip="${_src}/third_party/llvm-build/Release+Asserts/bin/llvm-strip"

_version="$(cat "${_root}/ungoogled-chromium/chromium_version.txt")-$(cat "${_root}/ungoogled-chromium/revision.txt")"

rm -rf "${_deb}"
mkdir -p "${_lib}/locales" "${_pkg}/DEBIAN" "${_pkg}/usr/bin" "${_pkg}/etc/ungoogled-chromium" \
         "${_pkg}/usr/share/applications" "${_pkg}/usr/share/doc/ungoogled-chromium"

# required runtime files
for f in chrome chrome_100_percent.pak chrome_200_percent.pak resources.pak icudtl.dat \
         v8_context_snapshot.bin libEGL.so libGLESv2.so libvk_swiftshader.so vk_swiftshader_icd.json; do
    cp -a "${_out}/${f}" "${_lib}/"
done
cp -a "${_out}"/locales/*.pak "${_lib}/locales/"

# optional runtime files (present depending on the build configuration)
for f in chrome_crashpad_handler snapshot_blob.bin libvulkan.so.1 MEIPreload PrivacySandboxAttestationsPreloaded; do
    if [ -e "${_out}/${f}" ]; then cp -a "${_out}/${f}" "${_lib}/"; fi
done

# setuid sandbox helper: the target kernel (4.4) has no user namespaces, so Chromium needs it
install -m 4755 "${_out}/chrome_sandbox" "${_lib}/chrome-sandbox"

# drop symbol tables to save space on the device
if [ -x "${_strip}" ]; then
    for f in "${_lib}"/chrome "${_lib}"/chrome_crashpad_handler "${_lib}"/*.so "${_lib}"/*.so.*; do
        if [ -f "$f" ]; then "${_strip}" --strip-unneeded "$f"; fi
    done
    # stripping rewrites the file; make sure the sandbox helper keeps its mode
    "${_strip}" --strip-unneeded "${_lib}/chrome-sandbox" && chmod 4755 "${_lib}/chrome-sandbox"
fi

# icons
_icons=0
for s in 16 24 32 48 64 128 256; do
    _icon="${_src}/chrome/app/theme/chromium/product_logo_${s}.png"
    if [ -f "${_icon}" ]; then
        install -Dm644 "${_icon}" "${_pkg}/usr/share/icons/hicolor/${s}x${s}/apps/ungoogled-chromium.png"
        _icons=$((_icons + 1))
    fi
done
if [ "${_icons}" -eq 0 ] && [ -f "${_out}/product_logo_48.png" ]; then
    install -Dm644 "${_out}/product_logo_48.png" "${_pkg}/usr/share/icons/hicolor/48x48/apps/ungoogled-chromium.png"
fi

# launcher, default flags, desktop entry, maintainer scripts, docs
install -m755 "${_root}/package/ungoogled-chromium.sh" "${_pkg}/usr/bin/ungoogled-chromium"
install -m644 "${_root}/package/default-flags" "${_pkg}/etc/ungoogled-chromium/flags"
install -m644 "${_root}/package/ungoogled-chromium.desktop" "${_pkg}/usr/share/applications/ungoogled-chromium.desktop"
install -m755 "${_root}/package/postinst" "${_pkg}/DEBIAN/postinst"
echo "/etc/ungoogled-chromium/flags" > "${_pkg}/DEBIAN/conffiles"
install -m644 "${_src}/LICENSE" "${_pkg}/usr/share/doc/ungoogled-chromium/copyright"
install -m644 "${_root}/README.md" "${_pkg}/usr/share/doc/ungoogled-chromium/README.md"

echo "${_version}" > "${_deb}/version"

echo "Staged ungoogled-chromium ${_version}:"
du -sh "${_pkg}"
ls -la "${_lib}"

# ungoogled-chromium for Debian 12 armhf

[ungoogled-chromium](https://github.com/ungoogled-software/ungoogled-chromium) packaged as a `.deb` for **Debian 12 (bookworm) on 32-bit ARM** (`armhf`: ARMv7 hard-float with NEON). It's tuned for small devices with about 1 GB of RAM and no working GPU driver.

| | |
|---|---|
| Version | ungoogled-chromium 159.0.8154.58-1 |
| Architecture | `armhf` (`arm-linux-gnueabihf`), ARMv7-A + NEON |
| System | Debian 12 bookworm; built against a Debian 11 sysroot (glibc 2.31), so it works with bookworm's libraries as they are |
| Display | X11 only (no Wayland) |
| Graphics | CPU rendering; WebGL through SwiftShader (CPU) |
| Sandbox | setuid `chrome-sandbox` helper, for kernels without user namespaces (for example 4.4 kernels) |

## Install

Copy the `.deb` to the device and run:

```sh
sudo apt install --no-upgrade ./ungoogled-chromium_159.0.8154.58-1_armhf.deb
```

`apt` only adds libraries that are missing. The package's dependency versions are old enough that nothing already installed has to be upgraded. CI checks this in a clean Debian 12 armhf system.

Start it from the menu (**Internet → Ungoogled Chromium**) or with `ungoogled-chromium`.

Pages in Chinese, Japanese, Korean, Arabic, Hebrew and other non-Latin scripts need fonts that a small Debian install may not have. If you see empty boxes instead of letters, install them (optional, about 150 MB of disk): `sudo apt install --no-upgrade fonts-noto-core fonts-noto-cjk`.

It uses its own profile in `~/.config/ungoogled-chromium`, separate from Debian's `chromium` package (`~/.config/chromium`). Both can be installed side by side.

## Check that it works

Open these pages in the browser:

- `chrome://version`: shows the version and the command line flags in use.
- `chrome://sandbox`: should show **SUID Sandbox**, **PID namespaces**, **Network namespaces** and **Seccomp-BPF sandbox** all as *Yes*.
- `chrome://gpu`: WebGL should show as available (software, SwiftShader).

## Tuning

Default flags are in `/etc/ungoogled-chromium/flags`, one per line. Edit the file as root and restart the browser. Per-user extra flags go in `~/.config/ungoogled-chromium-flags.conf`. The defaults are:

| Flag | Why |
|---|---|
| `--ozone-platform=x11` | This build supports only X11 |
| `--use-angle=swiftshader --enable-unsafe-swiftshader` | WebGL on the CPU, so sites and captcha checks that require WebGL still work without a GPU driver |
| `--disable-gpu-compositing` | Pages are drawn by the CPU compositor, which is lighter than emulating a GPU |
| `--renderer-process-limit=3`, `--enable-low-end-device-mode`, `--disk-cache-size=104857600` | Lower memory and disk use on about 1 GB of RAM |

If pages are too slow, closing tabs helps most. Compressed swap (zram) also helps, but a very large zram costs CPU time.

To remove the browser: `sudo apt remove ungoogled-chromium`. Your profile stays in `~/.config/ungoogled-chromium`.

## How it is built

Chromium is cross-compiled on x86_64 for `target_cpu="arm"` using:
- Chromium's own clang;
- rustup stable with the `thumbv7neon-unknown-linux-gnueabihf` and `i686-unknown-linux-gnu` std libraries (the i686 one is for V8's 32-bit snapshot generator);
- Chromium's Debian `bullseye_armhf` and `i386` sysroots.

The GN args are `ungoogled-chromium/flags.gn` with [`flags.armhf.gn`](flags.armhf.gn) on top. The build scripts are adapted from [ungoogled-chromium-portablelinux](https://github.com/ungoogled-software/ungoogled-chromium-portablelinux) (BSD 3-clause, see `LICENSE`).

- **GitHub Actions:** the *Build ungoogled-chromium armhf .deb* workflow builds in chained jobs of up to 5 hours on free runners. Each job saves the build tree, even when it fails, and the `resume-run-id` input continues from an earlier run's saved tree. Patches added later are listed in `patches/incremental.series`, so a resumed tree only rebuilds what they change.

  It then packages and tests the `.deb` in an emulated Debian 12 armhf container, with these checks:
  - every dependency is already satisfied by the original Debian 12.0 package versions
  - `apt` dry run: no upgrades of existing packages
  - install
  - `ldd`: no missing libraries
  - setuid sandbox permissions
  - `--version`

  The `.deb` is uploaded as a workflow artifact. *Repackage .deb from an earlier build* re-runs only the packaging, using an earlier run's build cache.
- **Render test:** *Render-test a built .deb* installs a built `.deb` on a real ARM machine (GitHub's arm64 runner running the armhf container natively). It renders WebGL and a web page in the normal multi-process mode, and once more with the sandbox on. If the browser crashes, it records the faulting instruction with gdb.
- **ARM-specific patches** (in `patches/ungoogled-chromium/armhf/`):
  - Rust's prebuilt ARMv7 standard library doesn't ship `profiler_builtins`, so the patch stops Chromium from expecting it.
  - SwiftShader's ARMv7 JIT loaded 64-bit vector halves with `VLDR`/`VSTR`, which need 4-byte alignment and crash with SIGBUS on unaligned vertex data. The patch uses `VLD1`/`VST1` instead, which accept any address.
- **Locally with Docker:** run `ARCH=arm ./scripts/docker-build.sh`, then the scripts in `package/`. This needs about 150 GB of disk and many hours.

# ungoogled-chromium for Debian 12 armhf

[ungoogled-chromium](https://github.com/ungoogled-software/ungoogled-chromium) built as a `.deb` for Debian 12 (bookworm) on 32-bit ARM (armv7 hard float, NEON). Made for small boards with ~1 GB RAM and no working GPU driver.

- version: 159.0.8154.58-1
- X11 only, no Wayland
- CPU rendering, WebGL via SwiftShader
- ships the suid `chrome-sandbox`, so it works on old kernels without user namespaces (4.4 etc)
- built against a bullseye sysroot (glibc 2.31), so it uses bookworm's libs as they are

## Install

```sh
sudo apt install --no-upgrade ./ungoogled-chromium_159.0.8154.58-1_armhf.deb
```

It only pulls in missing libs. Nothing already installed gets upgraded (CI checks that).

Run it from the menu (Internet > Ungoogled Chromium) or with `ungoogled-chromium`.

First start: ungoogled-chromium has no default search engine (no Google), so typing words in the address bar does nothing until you pick one in Settings > Search engine. Only needed once.

The profile lives in `~/.config/ungoogled-chromium`, so it can sit next to Debian's `chromium` without problems.

If some sites show empty boxes instead of letters (Chinese, Arabic etc), you're missing fonts:

```sh
sudo apt install --no-upgrade fonts-noto-core fonts-noto-cjk
```

## Checking it

- `chrome://version` shows the version and flags
- `chrome://sandbox` should say Yes for SUID Sandbox, PID namespaces, Network namespaces and Seccomp-BPF
- `chrome://gpu` should list WebGL as available (software)

## Flags

Defaults are in `/etc/ungoogled-chromium/flags`, one per line. Your own extra flags go in `~/.config/ungoogled-chromium-flags.conf`.

| flag | why |
|---|---|
| `--ozone-platform=x11` | X11 only build |
| `--use-angle=swiftshader --enable-unsafe-swiftshader` | WebGL on the CPU. Lots of captcha / bot checks want WebGL |
| `--disable-gpu-compositing` | CPU compositor, lighter than emulating a GPU |
| `--renderer-process-limit=3 --enable-low-end-device-mode --disk-cache-size=104857600` | less RAM and disk |

If it gets slow, close tabs. zram helps too.

Remove with `sudo apt remove ungoogled-chromium`. The profile stays in `~/.config/ungoogled-chromium`.

## Building

Cross compiled on x86_64 (`target_cpu="arm"`) with Chromium's clang, rustup stable (`thumbv7neon-unknown-linux-gnueabihf` + `i686-unknown-linux-gnu` std) and the `bullseye_armhf` + `i386` sysroots. GN args are `ungoogled-chromium/flags.gn` plus [`flags.armhf.gn`](flags.armhf.gn). The scripts are based on [ungoogled-chromium-portablelinux](https://github.com/ungoogled-software/ungoogled-chromium-portablelinux) (BSD 3-clause, see `LICENSE`).

GitHub Actions workflows:

- **Build ungoogled-chromium armhf .deb**: the full build, split into 5 hour jobs. Each job saves the tree, even if it fails, and `resume-run-id` continues from an older run. Patches in `patches/incremental.series` get applied to resumed trees, so a fix only rebuilds what it touches. At the end the `.deb` is packaged and tested in a bookworm armhf container:
  - deps vs Debian 12.0 versions
  - no upgrades on install
  - ldd
  - sandbox perms
  - `--version`
- **Repackage .deb from an earlier build**: only the packaging step, using a run's build cache.
- **Render-test a built .deb**: installs the `.deb` on GitHub's arm64 runner, which runs armhf natively. It renders WebGL and a page, with and without the sandbox, and dumps a gdb backtrace if it crashes.

armhf patches (`patches/ungoogled-chromium/armhf/`):

- `rust-std-no-profiler-builtins.patch`: rustup's thumbv7neon std has no `profiler_builtins`, so Chromium shouldn't expect it.
- `swiftshader-subzero-arm32-unaligned-vld1.patch`: SwiftShader's armv7 JIT used `VLDR`/`VSTR` for 64-bit vector halves. Those need 4-byte alignment, so unaligned vertex data killed the GPU process with SIGBUS and WebGL stopped working. Now it uses `VLD1`/`VST1`, which are fine with any alignment.

Local build: `ARCH=arm ./scripts/docker-build.sh`, then the scripts in `package/`. Needs ~150 GB of disk and a lot of hours.

FROM debian:trixie-slim

ARG NODE_VERSION="24"

# set GO related paths under /tmp to avoid ownerhip/permission issues in Github CI build
ENV GOPATH=/tmp/go
ENV GOCACHE=/tmp/go-build-cache

# set deb to non-interactive mode and upgrade packages
RUN echo 'debconf debconf/frontend select Noninteractive' | debconf-set-selections && export DEBIAN_FRONTEND=noninteractive
RUN apt-get -y update && apt-get -y upgrade

# install latest nodejs lts version
RUN apt-get -y update && apt-get install -y apt-transport-https ca-certificates curl gnupg &&\
  curl -fsSL https://deb.nodesource.com/setup_${NODE_VERSION}.x | bash -
RUN apt-get -y update && apt-get -y install nodejs && npm update -g npm && npm -g install typescript esbuild

# install all needed (or wanted) distro packages
RUN apt-get -y install bison clang clang-format cmake debhelper desktop-file-utils flex git golang gperf gsettings-desktop-schemas-dev\
  imagemagick libasound2-dev libavcodec-dev libavformat-dev libavutil-dev libcap-dev libcups2-dev libcurl4-openssl-dev\ 
  libdrm-dev libegl1-mesa-dev libelf-dev libevent-dev libexif-dev libflac-dev libgbm-dev libgcrypt20-dev libgl1-mesa-dev\
  libgles2-mesa-dev libglew-dev libglib2.0-dev libglu1-mesa-dev libgtk-3-dev libhunspell-dev libjpeg-dev libjs-jquery-flot\
  libjsoncpp-dev libkrb5-dev liblcms2-dev libminizip-dev libmodpbase64-dev libnspr4-dev libnss3-dev libopenjp2-7-dev\
  libopus-dev libpam0g-dev libpci-dev libpipewire-0.3-dev libpng-dev libpulse-dev libre2-dev libsnappy-dev libspeechd-dev\
  libudev-dev libusb-1.0-0-dev libva-dev libvpx-dev libwebp-dev libx11-xcb-dev libxcb-dri3-dev libxshmfence-dev libxslt1-dev\
  libxss-dev libxt-dev libxtst-dev mesa-common-dev ninja-build pkg-config python3-httplib2 python3-jinja2 python3-pyparsing\
  python3-setuptools python3-six python3-xcbgen python-is-python3 qtbase5-dev rsync sudo uuid-dev valgrind vim wdiff x11-apps\
  xcb-proto xfonts-base xvfb xz-utils yasm

# armhf target: V8's mksnapshot/torque and the v8_context_snapshot_generator are built for i386
# (clang_x86_v8_arm toolchain) and executed during the build, so their 32-bit x86 runtime
# libraries must be present in the container. The list follows lib32_list() in Chromium's
# build/install-build-deps.py, using the Debian trixie (t64) package names.
RUN dpkg --add-architecture i386 && apt-get -y update && apt-get -y install \
  libc6:i386 libgcc-s1:i386 libstdc++6:i386 zlib1g:i386 libexpat1:i386 libpci3:i386 \
  libasound2t64:i386 libatk-bridge2.0-0t64:i386 libatk1.0-0t64:i386 libatspi2.0-0t64:i386 \
  libcairo2:i386 libdbus-1-3:i386 libdrm2:i386 libegl1:i386 libfontconfig1:i386 \
  libfreetype6:i386 libgbm1:i386 libgl1:i386 libglib2.0-0t64:i386 libnspr4:i386 \
  libnss3:i386 libpango-1.0-0:i386 libpangocairo-1.0-0:i386 libudev1:i386 libwayland-egl1:i386 \
  libx11-6:i386 libx11-xcb1:i386 libxcb1:i386 libxcomposite1:i386 libxdamage1:i386 libxext6:i386 \
  libxfixes3:i386 libxi6:i386 libxkbcommon0:i386 libxrandr2:i386 libxshmfence1:i386 libxtst6:i386

# create builder user
RUN groupadd -g 1000 builder && useradd -d /home/builder -g 1000 -u 1000 -m builder
# switch to builder user
USER builder

# copy config file for gsclient depot tools (also to root dir in case of github action build)
COPY --chmod=777 --chown=builder:builder metrics.cfg /home/builder/.config/depot_tools/
COPY --chmod=777 metrics.cfg /.config/depot_tools/

WORKDIR /repo


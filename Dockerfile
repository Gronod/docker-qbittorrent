# syntax=docker/dockerfile:1

FROM ghcr.io/linuxserver/unrar:latest AS unrar

FROM ghcr.io/linuxserver/baseimage-alpine:3.24 AS build-stage

ARG LIBTORRENT_VERSION=2.1.3
ARG QBITTORRENT_REPOSITORY=https://github.com/Gronod/qBittorrent.git
ARG QBITTORRENT_REF=master

# install build dependencies and compile libtorrent and qbittorrent
RUN \
  echo "**** install build dependencies ****" && \
  apk add --no-cache --virtual=build-dependencies \
    boost-dev \
    build-base \
    cmake \
    git \
    linux-headers \
    openssl-dev \
    pkgconf \
    qt6-qtbase-dev \
    qt6-qtbase-private-dev \
    qt6-qttools-dev \
    samurai \
    zlib-dev && \
  echo "**** build libtorrent ****" && \
  git clone --depth 1 --recurse-submodules --shallow-submodules \
    --branch "v${LIBTORRENT_VERSION}" \
    https://github.com/arvidn/libtorrent.git \
    /tmp/libtorrent && \
  cmake -S /tmp/libtorrent -B /tmp/libtorrent-build -G Ninja \
    -DBUILD_SHARED_LIBS=ON \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_LIBDIR=lib \
    -DCMAKE_INSTALL_PREFIX=/usr \
    -Ddeprecated-functions=OFF && \
  cmake --build /tmp/libtorrent-build && \
  cmake --install /tmp/libtorrent-build && \
  mkdir -p /build-artifacts/usr/lib && \
  cp -a /usr/lib/libtorrent-rasterbar.so* /build-artifacts/usr/lib/ && \
  echo "**** build qbittorrent ****" && \
  git clone --no-checkout --filter=blob:none \
    "${QBITTORRENT_REPOSITORY}" \
    /tmp/qbittorrent && \
  git -C /tmp/qbittorrent fetch --depth 1 origin "${QBITTORRENT_REF}" && \
  git -C /tmp/qbittorrent checkout --detach FETCH_HEAD && \
  cmake -S /tmp/qbittorrent -B /tmp/qbittorrent-build -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_PREFIX_PATH=/usr \
    -DGUI=OFF \
    -DSTACKTRACE=OFF \
    -DTESTING=OFF && \
  cmake --build /tmp/qbittorrent-build && \
  cp /tmp/qbittorrent-build/qbittorrent-nox /build-artifacts/qbittorrent-nox && \
  echo "**** cleanup build stage ****" && \
  apk del build-dependencies && \
  rm -rf \
    /root/.cache \
    /tmp/*

FROM ghcr.io/linuxserver/baseimage-alpine:3.24

# set version label
ARG BUILD_DATE
ARG VERSION
ARG QBT_CLI_VERSION
ARG TARGETARCH
LABEL build_version="Linuxserver.io version:- ${VERSION} Build-date:- ${BUILD_DATE}"
LABEL maintainer="thespad"

# environment settings
ENV HOME="/config" \
XDG_CONFIG_HOME="/config" \
XDG_DATA_HOME="/config"

# install runtime packages and qbitorrent-cli
RUN \
  echo "**** install packages ****" && \
  apk add --no-cache \
    grep \
    icu-libs \
    libgcc \
    libstdc++ \
    openssl \
    p7zip \
    python3 \
    qt6-qtbase \
    qt6-qtbase-sqlite \
    zlib && \
  echo "***** install qbitorrent-cli ****" && \
  mkdir /qbt && \
  if [ -z ${QBT_CLI_VERSION+x} ]; then \
    QBT_CLI_VERSION=$(curl -sL "https://api.github.com/repos/fedarovich/qbittorrent-cli/releases/latest" \
    | jq -r '. | .tag_name'); \
  fi && \
  case "${TARGETARCH}" in \
    amd64) QBT_CLI_ARCH="x64" ;; \
    arm64) QBT_CLI_ARCH="arm64" ;; \
    *) echo "unsupported architecture: ${TARGETARCH}"; exit 1 ;; \
  esac && \
  curl -o \
    /tmp/qbt.tar.gz -L \
    "https://github.com/fedarovich/qbittorrent-cli/releases/download/${QBT_CLI_VERSION}/qbt-linux-alpine-${QBT_CLI_ARCH}-net6-${QBT_CLI_VERSION#v}.tar.gz" && \
  tar xf \
    /tmp/qbt.tar.gz -C \
    /qbt && \
  printf "Linuxserver.io version: ${VERSION}\nBuild-date: ${BUILD_DATE}" > /build_version && \
  echo "**** cleanup ****" && \
  rm -rf \
    /root/.cache \
    /tmp/*

COPY --from=build-stage /build-artifacts/qbittorrent-nox /app/qbittorrent-nox
COPY --from=build-stage /build-artifacts/usr/lib/ /usr/lib/

# add local files
COPY root/ /

# add unrar
COPY --from=unrar /usr/bin/unrar-alpine /usr/bin/unrar

# ports and volumes
EXPOSE 8080 6881 6881/udp

VOLUME /config

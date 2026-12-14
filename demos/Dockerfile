FROM golang:1.27.5 AS toolchain

FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

# gowt draws through GTK on Linux, so the app needs the GTK runtime and the cairo/font stack.
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates \
        gcc \
        libgtk-3-0 \
        libgtk-3-dev \
        libx11-6 \
        libcairo2 \
        libfontconfig1 \
        fonts-dejavu-core \
        fonts-inter \
        xvfb \
        openbox \
        xauth \
        xdotool \
        ffmpeg \
        x11-utils \
        dbus-x11 \
        procps \
    && rm -rf /var/lib/apt/lists/*

COPY --from=toolchain /usr/local/go /usr/local/go
ENV PATH=/usr/local/go/bin:$PATH
ENV GOFLAGS=-mod=mod
ENV CGO_ENABLED=0
ENV GOPATH=/cache/go
ENV GOCACHE=/cache/go-build

WORKDIR /src

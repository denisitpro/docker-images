# syntax=docker/dockerfile:1.6
ARG AGENT_POD_VERSION
ARG RUST_VERSION
ARG CARGO_NEXTEST_VERSION

FROM rust:${RUST_VERSION}-trixie AS rust-toolchain
ARG CARGO_NEXTEST_VERSION
RUN rustup component add rustfmt clippy && \
    cargo install --locked --root /usr/local/cargo --version "${CARGO_NEXTEST_VERSION}" cargo-nextest

FROM denisitpro/agent-pod:${AGENT_POD_VERSION}
USER root

# Keep the native build dependencies in step with Hex's Linux check workflow.
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
    clang \
    cmake \
    dbus-x11 \
    build-essential \
    glslc \
    jq \
    libasound2-dev \
    libasound2-plugins \
    libfontconfig1-dev \
    libfreetype-dev \
    libgtk-3-dev \
    libopenblas-dev \
    libshaderc-dev \
    libssl-dev \
    libvulkan-dev \
    libxcursor-dev \
    libxi-dev \
    libxkbcommon-x11-dev \
    libx11-xcb-dev \
    libxrandr-dev \
    mesa-vulkan-drivers \
    pulseaudio \
    pulseaudio-utils \
    pkg-config \
    python3 \
    sway \
    wtype \
    wl-clipboard \
    x11-xserver-utils \
    xauth \
    xdotool \
    xvfb && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

COPY --from=rust-toolchain /usr/local/cargo/bin /usr/local/cargo/bin
COPY --from=rust-toolchain /usr/local/rustup /opt/rustup

RUN install -d -o 10001 -g 10001 /work/home/.cargo

ENV CARGO_HOME=/work/home/.cargo \
    RUSTUP_HOME=/opt/rustup \
    PATH=/usr/local/cargo/bin:/work/home/.cargo/bin:/home/runner/.bun/bin:/home/runner/.local/bin:$PATH

USER 10001:10001

RUN set -eu; \
    rustc --version; \
    cargo --version; \
    cargo nextest --version; \
    cargo clippy --version; \
    cargo fmt --version; \
    cc --version; \
    test -w "${CARGO_HOME}"; \
    touch "${CARGO_HOME}/.write-check"; \
    rm "${CARGO_HOME}/.write-check"

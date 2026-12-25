FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    bc \
    build-essential \
    bzr \
    ca-certificates \
    cpio \
    curl \
    file \
    g++ \
    gcc \
    git \
    gzip \
    libncurses5-dev \
    locales \
    make \
    patch \
    perl \
    python3 \
    python3-pip \
    qemu-system-arm \
    rsync \
    sed \
    tar \
    unzip \
    wget \
    which \
    xz-utils \
    && rm -rf /var/lib/apt/lists/* \
    && locale-gen en_US.UTF-8

ENV LANG=en_US.UTF-8 \
    LC_ALL=en_US.UTF-8 \
    FORCE_UNSAFE_CONFIGURE=1

# Ensure a non-root user exists with matching UID/GID if overridden at runtime
ARG USER_UID=1000
ARG USER_GID=1000
RUN if ! getent group "${USER_GID}" >/dev/null; then groupadd -g "${USER_GID}" builder; fi && \
    if ! getent passwd "${USER_UID}" >/dev/null; then useradd -m -u "${USER_UID}" -g "${USER_GID}" -s /bin/bash builder; fi

WORKDIR /workspace

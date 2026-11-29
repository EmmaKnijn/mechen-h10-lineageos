FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive \
    TZ=UTC \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8

RUN apt-get update && apt-get install -y --no-install-recommends \
    bc \
    bison \
    build-essential \
    ca-certificates \
    ccache \
    curl \
    e2fsprogs \
    file \
    flex \
    g++-multilib \
    gcc-multilib \
    git \
    git-lfs \
    gnupg \
    gperf \
    imagemagick \
    lib32ncurses5-dev \
    lib32readline-dev \
    lib32z1-dev \
    libelf-dev \
    liblz4-tool \
    libncurses5 \
    libncurses5-dev \
    libsdl1.2-dev \
    libssl-dev \
    libxml2 \
    libxml2-utils \
    lzop \
    openjdk-11-jdk \
    pngcrush \
    python-is-python3 \
    python3 \
    python3-pip \
    rsync \
    schedtool \
    secilc \
    squashfs-tools \
    sudo \
    unzip \
    wget \
    xsltproc \
    xz-utils \
    zip \
    zlib1g-dev \
    && rm -rf /var/lib/apt/lists/*

# Copy Google repo tool fetched by setup_remote_docker.sh
COPY repo /usr/local/bin/repo
RUN chmod a+x /usr/local/bin/repo

# Create non-root builder user (Soong/AOSP prefers non-root builds)
RUN useradd -m -s /bin/bash -u 1000 builder \
    && echo "builder ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers

USER builder
WORKDIR /build

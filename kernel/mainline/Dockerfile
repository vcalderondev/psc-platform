FROM debian:bookworm-slim
RUN apt-get update -qq && apt-get install -y --no-install-recommends \
    bc bison build-essential busybox-static cpio flex libelf-dev libssl-dev \
    python3 xz-utils && rm -rf /var/lib/apt/lists/*

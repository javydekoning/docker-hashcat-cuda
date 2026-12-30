# hashcat in four flavours, built from this one file. Pick one with --target:
#
#   cuda-ubuntu     CUDA backend,   nvidia/cuda base (Ubuntu)   default target
#   opencl-ubuntu   OpenCL backend, Ubuntu
#   cuda-debian     CUDA backend,   Debian slim
#   opencl-debian   OpenCL backend, Debian slim
#
# Every version and digest below is kept current by Renovate (see renovate.json).

# renovate: datasource=github-releases depName=hashcat/hashcat extractVersion=^v(?<version>.+)$
ARG HASHCAT_VERSION=8.1.0
# hashcat-utils publishes no signed artifacts, so it is built from the commit its release tag points
# at: a tag that is moved later cannot change what gets built. The tag is for readers and Renovate,
# which updates both lines together.
# renovate: datasource=github-tags depName=hashcat/hashcat-utils
ARG HASHCAT_UTILS_TAG=v1.10
ARG HASHCAT_UTILS_COMMIT=b55e433d187e6b04c526f67ea508a0e98c3f814a

# CUDA 13 compiles for Turing and newer; it dropped Maxwell, Pascal and Volta, which need the OpenCL
# images. hashcat hands most kernels to the driver as PTX, so the host driver should support this CUDA
# version. The nvidia/cuda base also brings NVIDIA's forward-compatibility libraries, which let
# cuda-ubuntu run on older long-term drivers on data center GPUs; cuda-debian does not have them.
FROM nvidia/cuda:13.5.1-base-ubuntu26.04@sha256:60d3d6ccdb4693d4d03ddbbfad23aa49a230f4fe9811010e5d60f889966a85c8 AS cuda-base
FROM nvidia/cuda:13.5.1-runtime-ubuntu26.04@sha256:316d98c443089e9391ad851143bb27e870624848b0db723454b7f3cda08261d7 AS cuda-runtime
FROM ubuntu:26.04@sha256:a8417def3fc37c2d8cf513fe69ef871d415a45a27847779fae461c5047710edd AS ubuntu
FROM debian:13-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979 AS debian

# ------------------------------------------------------------------------------------------------
# The official hashcat release, verified against the hashcat signing key.
#
# The release binaries are what upstream ships: built for a generic x86-64 CPU and needing nothing
# beyond glibc 2.17, so the same files work on every base image here.
# ------------------------------------------------------------------------------------------------
FROM debian AS hashcat
ARG HASHCAT_VERSION
RUN apt-get update \
 && apt-get install -y --no-install-recommends 7zip sqv \
 && rm -rf /var/lib/apt/lists/*
ADD https://github.com/hashcat/hashcat/releases/download/v${HASHCAT_VERSION}/hashcat-${HASHCAT_VERSION}.7z \
    https://github.com/hashcat/hashcat/releases/download/v${HASHCAT_VERSION}/hashcat-${HASHCAT_VERSION}.7z.asc \
    /tmp/
# Fingerprint A708 3322 9D04 0B41 99CC 0052 3C17 DA8B 8A16 544F, as published on https://hashcat.net/hashcat/
COPY keys/hashcat-signing-key.asc /tmp/
# sqv fails unless the archive carries a valid signature made by that key. The archive also holds the
# Windows build, which is dropped. Everything the images need is laid out under /rootfs.
RUN sqv --keyring /tmp/hashcat-signing-key.asc \
        "/tmp/hashcat-${HASHCAT_VERSION}.7z.asc" "/tmp/hashcat-${HASHCAT_VERSION}.7z" \
 && 7z x -bd -o/tmp "/tmp/hashcat-${HASHCAT_VERSION}.7z" >/dev/null \
 && mkdir -p /rootfs/usr/local/bin \
 && mv "/tmp/hashcat-${HASHCAT_VERSION}" /rootfs/hashcat \
 && find /rootfs/hashcat \( -name '*.exe' -o -name '*.dll' \) -delete \
 && ln -s /hashcat/hashcat.bin /rootfs/usr/local/bin/hashcat

# ------------------------------------------------------------------------------------------------
# hashcat-utils, linked statically so the same binaries run on every base image.
# ------------------------------------------------------------------------------------------------
FROM debian AS hashcat-utils
ARG HASHCAT_UTILS_COMMIT
RUN apt-get update \
 && apt-get install -y --no-install-recommends gcc libc6-dev make \
 && rm -rf /var/lib/apt/lists/*
ADD https://github.com/hashcat/hashcat-utils/archive/${HASHCAT_UTILS_COMMIT}.tar.gz /tmp/hashcat-utils.tar.gz
RUN mkdir /src \
 && tar -xzf /tmp/hashcat-utils.tar.gz -C /src --strip-components=1 \
 && make -C /src/src native LDFLAGS="-static -s" \
 && install -D -m 0755 -t /rootfs/usr/local/bin /src/src/*.bin

# ------------------------------------------------------------------------------------------------
# Images
#
# hashcat compiles its GPU kernels at runtime. On the CUDA backend it does that with NVRTC, the only
# part of the CUDA toolkit it needs, so the CUDA images take just those libraries from the runtime
# image instead of shipping all of it. Only the fully versioned files are copied, because COPY would
# turn each soname symlink into a second copy of a 100 MB library; ldconfig recreates the links.
# The GPU driver itself comes from the host, injected by the NVIDIA Container Toolkit.
# ------------------------------------------------------------------------------------------------

FROM debian AS opencl-debian
ENV NVIDIA_VISIBLE_DEVICES=all \
    NVIDIA_DRIVER_CAPABILITIES=compute,utility
RUN apt-get update \
 && apt-get install -y --no-install-recommends ocl-icd-libopencl1 \
 && rm -rf /var/lib/apt/lists/* \
 && mkdir -p /etc/OpenCL/vendors \
 && echo "libnvidia-opencl.so.1" > /etc/OpenCL/vendors/nvidia.icd
COPY --from=hashcat /rootfs/ /
COPY --from=hashcat-utils /rootfs/ /
WORKDIR /hashcat

FROM ubuntu AS opencl-ubuntu
ENV NVIDIA_VISIBLE_DEVICES=all \
    NVIDIA_DRIVER_CAPABILITIES=compute,utility
RUN apt-get update \
 && apt-get install -y --no-install-recommends ocl-icd-libopencl1 \
 && rm -rf /var/lib/apt/lists/* \
 && mkdir -p /etc/OpenCL/vendors \
 && echo "libnvidia-opencl.so.1" > /etc/OpenCL/vendors/nvidia.icd
COPY --from=hashcat /rootfs/ /
COPY --from=hashcat-utils /rootfs/ /
WORKDIR /hashcat

FROM debian AS cuda-debian
ENV NVIDIA_VISIBLE_DEVICES=all \
    NVIDIA_DRIVER_CAPABILITIES=compute,utility
COPY --from=cuda-runtime /usr/local/cuda/lib64/libnvrtc.so.*.*.* /usr/local/cuda/lib64/libnvrtc-builtins.so.*.*.* /usr/local/lib/
COPY --from=hashcat /rootfs/ /
COPY --from=hashcat-utils /rootfs/ /
RUN ldconfig
WORKDIR /hashcat

# Last, so that a plain `docker build .` produces this one.
FROM cuda-base AS cuda-ubuntu
COPY --from=cuda-runtime /usr/local/cuda/lib64/libnvrtc.so.*.*.* /usr/local/cuda/lib64/libnvrtc-builtins.so.*.*.* /usr/local/lib/
COPY --from=hashcat /rootfs/ /
COPY --from=hashcat-utils /rootfs/ /
RUN ldconfig
WORKDIR /hashcat

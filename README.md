# hashcat container images

[![Build](https://github.com/javydekoning/docker-hashcat-cuda/actions/workflows/build.yml/badge.svg?branch=master)](https://github.com/javydekoning/docker-hashcat-cuda/actions/workflows/build.yml)
[![Lint](https://github.com/javydekoning/docker-hashcat-cuda/actions/workflows/lint.yml/badge.svg?branch=master)](https://github.com/javydekoning/docker-hashcat-cuda/actions/workflows/lint.yml)
[![hashcat](https://img.shields.io/github/v/release/javydekoning/docker-hashcat-cuda?label=hashcat)](https://github.com/javydekoning/docker-hashcat-cuda/releases/latest)
[![Docker Pulls](https://img.shields.io/docker/pulls/javydekoning/hashcat?logo=docker)](https://hub.docker.com/r/javydekoning/hashcat)
[![Image size](https://img.shields.io/docker/image-size/javydekoning/hashcat/cuda?logo=docker&label=cuda%20image)](https://hub.docker.com/r/javydekoning/hashcat/tags)
[![Renovate](https://img.shields.io/badge/renovate-enabled-brightgreen?logo=renovatebot)](https://docs.renovatebot.com/)

[hashcat](https://hashcat.net/hashcat/) with [hashcat-utils](https://github.com/hashcat/hashcat-utils), for NVIDIA GPUs. [Used for benchmarking](https://github.com/javydekoning/aws-hashcat).

## Images

Published to `ghcr.io/javydekoning/hashcat` and `javydekoning/hashcat` on Docker Hub.

| Tag | Backend | Base |
| --- | --- | --- |
| `cuda`, `latest` | CUDA | Ubuntu 26.04 (`nvidia/cuda` base) |
| `opencl` | OpenCL | Ubuntu 26.04 |
| `cuda-debian` | CUDA | Debian 13 slim |
| `opencl-debian` | OpenCL | Debian 13 slim |

Each image is also tagged with the hashcat version it contains, for example `8.1.0-cuda` and `8.1-cuda`. The default image (`cuda`) is also tagged `8.1.0` and `8.1`. Every hashcat version gets a [GitHub release](https://github.com/javydekoning/docker-hashcat-cuda/releases).

## Usage

Install the [NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html) on the host, then:

```sh
docker run --rm --gpus all ghcr.io/javydekoning/hashcat:cuda hashcat -I
docker run --rm --gpus all ghcr.io/javydekoning/hashcat:cuda hashcat -b
```

To work on your own files, mount them and keep the potfile with them:

```sh
docker run --rm --gpus all -v "$PWD:/data" ghcr.io/javydekoning/hashcat:cuda \
  hashcat -m 0 -a 0 --potfile-path /data/hashcat.potfile /data/hashes.txt /data/wordlist.txt
```

hashcat runs from `/hashcat`, the working directory, which also holds the rules, masks and example hashes that come with it. The compiled hashcat-utils tools are on the `PATH` under their usual names (`combinator.bin`, `cap2hccapx.bin`, and so on). Its Perl and Python helper scripts are not included.

## GPU support

- **CUDA images** include NVRTC from CUDA 13.5. CUDA 13 supports Turing and newer: GTX 16xx and RTX 20xx, T4, and everything up to Blackwell. It dropped Maxwell, Pascal and Volta (GTX 9xx and 10xx, Tesla V100), so on those GPUs use the OpenCL images.
- **The host driver should support CUDA 13.5**, so `nvidia-smi` shows `CUDA Version: 13.5` or higher. hashcat hands most kernels to the driver as PTX, and a driver cannot compile PTX from a CUDA newer than its own.
  - On data center GPUs, the `cuda` image also works with older long-term driver branches, R580 and R595 among them. It carries NVIDIA's CUDA forward-compatibility libraries, which a recent NVIDIA Container Toolkit picks up when the driver needs them.
  - `cuda-debian` does not carry them, so it needs the CUDA 13.5 driver.
- **OpenCL images** use the OpenCL runtime that ships with the NVIDIA driver, so they work with any driver that supports your GPU. For Maxwell, Pascal and Volta that means R580, the last driver branch to support them.

## How updates work

[Renovate](https://docs.renovatebot.com/) keeps every version in this repository current: hashcat and hashcat-utils (the `ARG`s at the top of the [`Dockerfile`](Dockerfile)), the base images (pinned by digest), and the GitHub Actions.

1. Renovate opens a pull request. The [Build](.github/workflows/build.yml) workflow builds and smoke tests all four images, and the [Lint](.github/workflows/lint.yml) workflow runs hadolint, actionlint, shellcheck, markdownlint and the Renovate config validator. The smoke test also checks that the image's CUDA (NVRTC) is new enough for the hashcat release.
2. Once every check passes, Renovate merges the pull request by itself:
   - hashcat and hashcat-utils releases, majors included, once they are a day old, so their release assets have time to settle.
   - Base image patch, minor and digest updates, straight away.
   - New GitHub Actions and linter releases, minor and patch, once they are three days old.
3. The merge to `master` builds the images and pushes them to GHCR, then to Docker Hub. A new hashcat version also gets a GitHub release.

Some updates are left for you:

- Major base image updates wait for your approval on the Dependency Dashboard issue. That covers a new Ubuntu or Debian release, and a new CUDA major, which can drop older GPUs and needs a newer driver.
- GitHub Actions majors open a pull request for you to review and merge. So does a pinned action, linter image or hashcat-utils tag that points somewhere new without a new version: a moved tag is a warning sign.
- A hashcat release that needs a newer CUDA than the images ship fails its checks, so it waits for you too.

## Building locally

```sh
docker build --platform linux/amd64 -t hashcat:cuda .                                   # cuda-ubuntu, the default target
docker build --platform linux/amd64 --target opencl-debian -t hashcat:opencl-debian .   # or opencl-ubuntu, cuda-debian
tests/smoke-test.sh hashcat:cuda cuda                                                   # checks that need no GPU
```

The images are `linux/amd64` only, because that is the only Linux build hashcat publishes.

## What is inside

- The official hashcat release from GitHub. Its signature is checked against the [hashcat signing key](keys/hashcat-signing-key.asc) (fingerprint `A708 3322 9D04 0B41 99CC 0052 3C17 DA8B 8A16 544F`, as published on [hashcat.net](https://hashcat.net/hashcat/)) and the Windows build is removed. These are the same portable binaries upstream ships, so they run on any x86-64 CPU.
- hashcat-utils, built from the commit its release tag points to and linked statically.
- CUDA images: the NVRTC libraries from the `nvidia/cuda` runtime image. hashcat compiles its kernels with NVRTC at runtime and needs nothing else from the CUDA toolkit. The driver comes from the host.
- OpenCL images: the OpenCL ICD loader, registered for the NVIDIA driver's OpenCL library.

## License

The files in this repository are [MIT licensed](LICENSE). hashcat and hashcat-utils are MIT licensed too. The CUDA components in the `cuda` images belong to NVIDIA and come under the [NVIDIA Deep Learning Container License](https://developer.nvidia.com/ngc/nvidia-deep-learning-container-license) and the [CUDA EULA](https://docs.nvidia.com/cuda/eula/index.html).

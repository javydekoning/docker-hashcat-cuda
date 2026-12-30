#!/usr/bin/env bash
# Checks a built image without needing a GPU.
#
#   tests/smoke-test.sh <image> <cuda|opencl> [hashcat-version]
#
# The version defaults to HASHCAT_VERSION from the Dockerfile.
#
# A GPU run cannot happen on a CI runner, so this checks everything up to that point: the hashcat
# release runs and loads its modules, hashcat-utils are present, and the libraries the backend loads
# at runtime are where the dynamic linker (and hashcat) will look for them.

set -euo pipefail

usage="usage: $0 <image> <cuda|opencl> [hashcat-version]"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

image=${1:?$usage}
backend=${2:?$usage}
version=${3:-$(sed -n 's/^ARG HASHCAT_VERSION=//p' "$(dirname "$0")/../Dockerfile")}
[[ -n "$version" ]] || fail "no hashcat version given and none found in the Dockerfile"

in_image() {
  docker run --rm --entrypoint /bin/sh "$image" -euc "$1"
}

echo "--- hashcat --version, the way the benchmark scripts call it"
# Through the image's own entrypoint, exactly as the benchmark scripts run it.
actual=$(docker run --rm "$image" hashcat --version | tail -n 1)
[[ "$actual" == "v${version}" ]] || fail "expected v${version}, got '${actual}'"
echo "$actual"

echo "--- hashcat loads its modules"
docker run --rm --entrypoint hashcat "$image" --hash-info -m 0 | grep -E 'Name\.+: MD5$' \
  || fail "hashcat --hash-info -m 0 did not describe MD5"

echo "--- hashcat-utils"
# shellcheck disable=SC2016 # expanded by the shell inside the image
in_image 'for tool in cap2hccapx combinator expander len; do command -v "$tool.bin"; done' \
  || fail "hashcat-utils are missing"

case "$backend" in
  cuda)
    echo "--- NVRTC is registered with the dynamic linker and its dependencies resolve"
    # shellcheck disable=SC2016 # expanded by the shell inside the image
    in_image '
      ldconfig -p | grep -E "libnvrtc\.so\.[0-9]+ "
      ldconfig -p | grep -E "libnvrtc-builtins\.so\.[0-9.]+ "
      for lib in /usr/local/lib/libnvrtc*.so.*; do
        if ldd "$lib" | grep "not found"; then exit 1; fi
      done
    ' || fail "NVRTC is not usable"

    echo "--- the bundled NVRTC is new enough for this hashcat release"
    # Below HC_MIN_CUDA_VERSION hashcat skips CUDA and falls back to OpenCL, which the CUDA images do
    # not have, so it would find no devices at all. Nothing short of a GPU run would show that, so
    # compare the numbers the way hashcat does: major * 1000 + minor * 10, 13.5 being 13050.
    nvrtc_file=$(in_image 'cd /usr/local/lib && ls libnvrtc.so.*.*.*')
    nvrtc_version=${nvrtc_file#libnvrtc.so.}
    IFS=. read -r nvrtc_major nvrtc_minor _ <<< "$nvrtc_version"
    nvrtc_number=$(( nvrtc_major * 1000 + nvrtc_minor * 10 ))
    header_url="https://raw.githubusercontent.com/hashcat/hashcat/v${version}/include/requirements.h"
    header=$(curl -fsSL "$header_url") || fail "could not download ${header_url}"
    # Today one define covers both the driver and NVRTC. Take the highest of every minimum that
    # names CUDA or NVRTC, so the check still holds if hashcat ever splits them up.
    required=0
    while read -r name value; do
      echo "hashcat ${version}: ${name} ${value}"
      if (( value > required )); then required=$value; fi
    done < <(sed -nE 's/^#define (HC_MIN_[A-Z_]*(CUDA|NVRTC)[A-Z_]*VERSION)[[:space:]]+([0-9]+).*/\1 \3/p' <<< "$header")
    (( required > 0 )) || fail "found no CUDA or NVRTC minimum in ${header_url}"
    echo "NVRTC ${nvrtc_version} is ${nvrtc_number}; hashcat ${version} requires ${required}"
    (( nvrtc_number >= required )) \
      || fail "hashcat ${version} needs CUDA ${required}, but the image ships NVRTC ${nvrtc_version}"
    ;;
  opencl)
    echo "--- the OpenCL loader is installed and points at the NVIDIA driver"
    # shellcheck disable=SC2016 # expanded by the shell inside the image
    in_image '
      ldconfig -p | grep -E "libOpenCL\.so\.1 "
      grep -x "libnvidia-opencl.so.1" /etc/OpenCL/vendors/nvidia.icd
    ' || fail "OpenCL setup is incomplete"
    ;;
  *)
    fail "unknown backend '$backend'"
    ;;
esac

echo "OK: $image"

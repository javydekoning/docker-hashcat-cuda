#!/usr/bin/env bash
# Checks a built image without needing a GPU.
#
#   tests/smoke-test.sh <image> <cuda|opencl> <hashcat-version>
#
# A GPU run cannot happen on a CI runner, so this checks everything up to that point: the hashcat
# release runs and loads its modules, hashcat-utils are present, and the libraries the backend loads
# at runtime are where the dynamic linker (and hashcat) will look for them.

set -euo pipefail

image=${1:?usage: $0 <image> <cuda|opencl> <hashcat-version>}
backend=${2:?usage: $0 <image> <cuda|opencl> <hashcat-version>}
version=${3:?usage: $0 <image> <cuda|opencl> <hashcat-version>}

in_image() {
  docker run --rm --entrypoint /bin/sh "$image" -euc "$1"
}

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

echo "--- hashcat --version, the way the benchmark scripts call it"
# Through the image's own entrypoint, which on the nvidia/cuda base prints a banner first.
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

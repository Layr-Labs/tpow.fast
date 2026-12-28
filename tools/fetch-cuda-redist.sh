#!/usr/bin/env bash
# Fetch a minimal CUDA toolchain (nvcc + cudart + cuBLAS headers/libs) from
# NVIDIA's public redistributables into $1 (default: .cuda), verifying exact
# SHA-256 checksums against NVIDIA's official redistrib_13.4.3.json manifest.
# Used by CI to compile-check solvers and run tools/cuda-host-test without a GPU.
set -euo pipefail

DEST="${1:-.cuda}"
BASE="https://developer.download.nvidia.com/compute/cuda/redist"

# Pinned from https://developer.download.nvidia.com/compute/cuda/redist/redistrib_13.4.3.json
# In CUDA 13.4.3, cuda_crt and libnvvm (cicc + libdevice.10.bc) are separate from cuda_nvcc,
# and cuda_cccl is named cccl.
PKGS=(
  "cuda_nvcc/linux-x86_64/cuda_nvcc-linux-x86_64-13.4.92-archive.tar.xz:60998f40cc9df5826b2a846e2dcc328133fbc5ef539398ce0a21cf5dcac7193d"
  "cuda_crt/linux-x86_64/cuda_crt-linux-x86_64-13.4.92-archive.tar.xz:c969e61ded12dbf0cf20ace72867f1622ec0e8ea1e1d305e27761012025f7aaa"
  "libnvvm/linux-x86_64/libnvvm-linux-x86_64-13.4.92-archive.tar.xz:0e619cf3d5b27f7c812665599ca9761fc296e56129b24a85d822a5d8a1a3bd75"
  "cuda_cudart/linux-x86_64/cuda_cudart-linux-x86_64-13.4.92-archive.tar.xz:0ac5dbc538d04e9983bc493b410cce4b459e1ee9f5f6654b6464ef7b3e14a8b5"
  "cccl/linux-x86_64/cccl-linux-x86_64-13.3.4.3.1-archive.tar.xz:6b7516074f42f80dd3feb9c11318c8e1c5ab56cdd9f18fff4c5ace2e7e0a8209"
  "libcublas/linux-x86_64/libcublas-linux-x86_64-13.8.0.4-archive.tar.xz:bd6ffcce561672da6abb928214a6694f392741e7d1e2d7dfde0da4bd651706b6"
)

# Pinned SHA-256 of extracted compiler executables from cuda_nvcc + libnvvm 13.4.92 above,
# verified on every cache hit so a tampered cache keeping only the stamp file is rejected.
PINNED_BINS=(
  "bin/nvcc:b6c72825585cb3d64d8cead9b43c165afed0f0f672319416261a0df76e6d600c"
  "bin/ptxas:6f6a701573ac9f5c2409708b3b700cb9b2a0f11b13c20468153c13b597b2d6d3"
  "bin/cudafe++:073ddcc393ccf3f161687dce87f1d72d8e562f1758f67543ca37420ae43d9fe7"
  "nvvm/bin/cicc:09e8985466f43a5b9bb4db2fe41076da8a1a3dda380eec937eb65e7ef2e44863"
)

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    echo "fetch-cuda-redist.sh: neither sha256sum nor shasum found" >&2; exit 1
  fi
}

sha256_stdin() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 | awk '{print $1}'
  else
    echo "fetch-cuda-redist.sh: neither sha256sum nor shasum found" >&2; exit 1
  fi
}

verify_extracted_bins() {
  local dir="$1"
  local item rel want got full
  for item in "${PINNED_BINS[@]}"; do
    rel="${item%%:*}"
    want="${item##*:}"
    full="$dir/$rel"
    if [[ -L "$full" || ! -f "$full" || ! -x "$full" ]]; then
      echo "fetch-cuda-redist.sh: missing or invalid executable $full" >&2
      return 1
    fi
    got="$(sha256_file "$full")"
    if [[ "$got" != "$want" ]]; then
      echo "fetch-cuda-redist.sh: SHA-256 mismatch for extracted $rel" >&2
      echo "  expected: $want" >&2
      echo "  got:      $got" >&2
      return 1
    fi
  done
}

if [[ "$DEST" == "/" || -L "$DEST" ]]; then
  echo "fetch-cuda-redist.sh: refusing destination '$DEST'" >&2
  exit 1
fi

STAMP="$(printf '%s\n' "${PKGS[@]}" "${PINNED_BINS[@]}" | sha256_stdin)"
STAMP_FILE="$DEST/.tpow-cuda-redist-stamp"
if [[ -d "$DEST" && ! -L "$DEST" && -f "$STAMP_FILE" && "$(cat "$STAMP_FILE")" == "$STAMP" ]]; then
  if verify_extracted_bins "$DEST"; then
    echo "cuda redist already verified in $DEST"
    exit 0
  fi
  echo "fetch-cuda-redist.sh: cached $DEST failed binary SHA-256 verification; refusing tampered cache" >&2
  exit 1
fi

if [[ "${TPOW_OFFLINE_SETUP:-0}" == "1" ]]; then
  echo "fetch-cuda-redist.sh: verified CUDA redist not found in $DEST and TPOW_OFFLINE_SETUP=1 forbids download" >&2
  exit 1
fi

DEST_PARENT="$(dirname "$DEST")"
mkdir -p "$DEST_PARENT"
STAGE="$(mktemp -d "$DEST_PARENT/.cuda-stage.XXXXXX")"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$STAGE" "$TMP"' EXIT

TAR_SAFE_ARGS=()
if tar --version 2>/dev/null | grep -qi 'GNU tar'; then
  TAR_SAFE_ARGS=(--no-same-owner --no-same-permissions)
fi

for entry in "${PKGS[@]}"; do
  rel="${entry%%:*}"
  want_sha="${entry##*:}"
  echo "fetching $(basename "$rel")"
  curl --proto '=https' --tlsv1.2 -fsSL \
    --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 300 \
    "$BASE/$rel" -o "$TMP/pkg.tar.xz"
  got_sha="$(sha256_file "$TMP/pkg.tar.xz")"
  if [[ "$got_sha" != "$want_sha" ]]; then
    echo "fetch-cuda-redist.sh: SHA-256 mismatch for $rel" >&2
    echo "  expected: $want_sha" >&2
    echo "  got:      $got_sha" >&2
    exit 1
  fi
  tar ${TAR_SAFE_ARGS[@]+"${TAR_SAFE_ARGS[@]}"} -xJf "$TMP/pkg.tar.xz" -C "$STAGE" --strip-components=1
  rm -f -- "$TMP/pkg.tar.xz"
done

[[ -d "$STAGE/lib64" ]] || ln -s lib "$STAGE/lib64"
verify_extracted_bins "$STAGE"
printf '%s\n' "$STAMP" > "$STAGE/.tpow-cuda-redist-stamp"

rm -rf -- "$DEST"
mv "$STAGE" "$DEST"
"$DEST/bin/nvcc" --version | tail -1

#!/usr/bin/env bash
# Usage: install.sh [version]
# Keep compatible with bash 3.2, the version on macOS.
set -euo pipefail

readonly BUCKET_URL="https://storage.googleapis.com/public-bucket-us-central1/ffmpeg"
readonly DEFAULT_VERSION="9.1"

fail() {
  echo "::error::$1" >&2
  exit 1
}

# macOS may have only shasum, and some Linux images have only sha256sum.
sha256_of() {
  if command -v sha256sum > /dev/null; then
    sha256sum < "$1"
  else
    shasum -a 256 < "$1"
  fi
}

download_verified() {
  local object_path="$1" expected_sha256="$2" destination="$3"
  local actual_sha256

  curl --fail --location --silent --show-error \
    --proto '=https' --proto-redir '=https' \
    --connect-timeout 30 --max-time 180 \
    --speed-limit 10240 --speed-time 30 \
    --retry 4 --retry-all-errors --retry-max-time 120 \
    --output "$destination" "$BUCKET_URL/$object_path"

  actual_sha256="$(sha256_of "$destination")"
  actual_sha256="${actual_sha256%% *}"
  if [ "$actual_sha256" != "$expected_sha256" ]; then
    fail "SHA256 mismatch for $object_path: expected $expected_sha256, got $actual_sha256"
  fi
}

version="${1:-$DEFAULT_VERSION}"
platform="$RUNNER_OS-$RUNNER_ARCH"
install_dir="$(mktemp -d "$RUNNER_TEMP/setup-ffmpeg.XXXXXX")"
download_dir="$install_dir/download"
bin_dir="$install_dir/bin"
mkdir "$download_dir" "$bin_dir"

# Each case must put ffmpeg and ffprobe in bin_dir.
case "$version/$platform" in
  8.1/Linux-X64)
    archive="$download_dir/ffmpeg.tar.xz"
    download_verified \
      "8.1/linux-x64-shared/ffmpeg-n8.1.3-1018-g945159fc5b-linux64-gpl-shared-8.1.tar.xz" \
      "e74164b65c9ea1487ace76af2c1ff7b3b1476bd4d62bd584b0fd986e0a8f3222" \
      "$archive"
    tar -xJf "$archive" -C "$install_dir" --strip-components 1 \
      --wildcards '*/bin/ffmpeg' '*/bin/ffprobe' '*/lib/*.so*'
    # The binaries in this shared build need its libraries.
    export LD_LIBRARY_PATH="$install_dir/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    echo "LD_LIBRARY_PATH=$LD_LIBRARY_PATH" >> "$GITHUB_ENV"
    ;;
  9.1/Linux-X64)
    archive="$download_dir/ffmpeg.tar.xz"
    download_verified \
      "9.1/linux-x64/ffmpeg-n9.1-7-gb19b76de55-linux64-gpl-9.1.tar.xz" \
      "1baa4ab43583a6c9882e7c7e61ed3bf16f8f09254c9a4265d616c30fe1fdf173" \
      "$archive"
    tar -xJf "$archive" -C "$bin_dir" --strip-components 2 \
      --wildcards '*/bin/ffmpeg' '*/bin/ffprobe'
    ;;
  9.1/macOS-ARM64)
    build_path="9.1/macos-arm64/1795207104_9.1"
    download_verified "$build_path/ffmpeg.zip" \
      "1f66e9a690a7f1c9e60b012379f8869c11818d1797f45b21dbb2f2564ba61ae1" \
      "$download_dir/ffmpeg.zip"
    download_verified "$build_path/ffprobe.zip" \
      "6ef2df5f575042923a28537ab37adf936f28bf3e7b85de23a1447ed447ec1dbd" \
      "$download_dir/ffprobe.zip"
    unzip -q "$download_dir/ffmpeg.zip" ffmpeg -d "$bin_dir"
    unzip -q "$download_dir/ffprobe.zip" ffprobe -d "$bin_dir"
    chmod +x "$bin_dir/ffmpeg" "$bin_dir/ffprobe"
    ;;
  *)
    fail "No ffmpeg build is available for version $version on $platform"
    ;;
esac
rm -rf "$download_dir"

# Make sure that the binaries and their libraries load.
ffmpeg_info="$("$bin_dir/ffmpeg" -version)"
"$bin_dir/ffprobe" -version > /dev/null

echo "$bin_dir" >> "$GITHUB_PATH"
echo "Installed ${ffmpeg_info%%$'\n'*}"

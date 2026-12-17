#!/usr/bin/env bash
# Build the shared library libghostty-vt for several systems from the source tarball of one
# release, and pack each into the tarball of an artifact:
#
#     build/build.sh FOLDER
#
#     libghostty-vt-1.0.1.tar.gz ──zig build -Dtarget=…──▶ FOLDER/libghostty-vt-x86_64-linux-gnu.tar.gz
#     (source and its dependencies)                        FOLDER/libghostty-vt-aarch64-apple-darwin.tar.gz
#                                                          …one per system in TARGETS
#
# Zig compiles for every system from one Linux machine. It must be the version that the source
# names in build.zig.zon, 0.17 for libghostty-vt 1.0.1.
set -euo pipefail

VERSION=1.0.1
folder=$(realpath -m "$1")
mkdir -p "$folder"
work=$(mktemp -d)

# Zig target → the name of the platform in Julia's Artifacts.toml.
declare -A TARGETS=(
  [x86_64-linux-gnu.2.28]=x86_64-linux-gnu
  [aarch64-linux-gnu.2.28]=aarch64-linux-gnu
  [x86_64-macos]=x86_64-apple-darwin
  [aarch64-macos]=aarch64-apple-darwin
  [x86_64-windows-gnu]=x86_64-w64-mingw32
  [aarch64-windows-gnu]=aarch64-w64-mingw32
)

base=https://release.files.ghostty.org/libghostty-vt/$VERSION
for file in "libghostty-vt-$VERSION.tar.gz" "libghostty-vt-$VERSION-deps.tar.gz"; do
  curl -sSfL -o "$work/$file" "$base/$file"
  tar -xzf "$work/$file" -C "$work"
done

for target in "${!TARGETS[@]}"; do
  platform=${TARGETS[$target]}
  install=$work/install-$platform
  (cd "$work/libghostty-vt-$VERSION" &&
    ZIG_GLOBAL_CACHE_DIR=$work/cache zig build \
      --prefix "$install" --system "$work/libghostty-vt-$VERSION-deps" \
      -Doptimize=ReleaseFast -Dstrip=true -Dcpu=baseline -Dtarget="$target")
  # The artifact holds only the shared library, under the name LibGhostty opens, and the license.
  artifact=$work/artifact-$platform
  case $platform in
    *mingw32) mkdir -p "$artifact/bin" && cp "$install/bin/ghostty-vt.dll" "$artifact/bin/" ;;
    *darwin) mkdir -p "$artifact/lib" && cp -L "$install/lib/libghostty-vt.dylib" "$artifact/lib/" ;;
    *) mkdir -p "$artifact/lib" && cp -L "$install/lib/libghostty-vt.so" "$artifact/lib/" ;;
  esac
  cp "$work/libghostty-vt-$VERSION/LICENSE" "$artifact/"
  tar -czf "$folder/libghostty-vt-$platform.tar.gz" -C "$artifact" .
done
ls -l "$folder"

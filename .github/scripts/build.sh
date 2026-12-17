#!/bin/sh
# Build Neovim as a static musl binary and stage it for owfeed.
# Runs inside the Alpine container; the workspace is mounted at /work.
set -eu

apk add --no-cache \
  build-base \
  cmake \
  coreutils \
  curl \
  gettext-tiny-dev \
  git \
  linux-headers \
  xz

export CMAKE_BUILD_PARALLEL_LEVEL="$(nproc)"
SRC=/work/.cache/nvim-src
FORCE="${FORCE:-false}"

# The cache may have been restored by the runner user while the container runs as root.
git config --global --add safe.directory "$SRC"

# 1. Sync upstream source. Only files that changed upstream get a new mtime,
#    so make only rebuilds what actually changed.
if [ -d "$SRC/.git" ] && git -C "$SRC" rev-parse --verify -q HEAD >/dev/null 2>&1; then
  OLD="$(git -C "$SRC" rev-parse HEAD)"
  git -C "$SRC" fetch --depth 1 origin master
  NEW="$(git -C "$SRC" rev-parse FETCH_HEAD)"
  if [ "$NEW" != "$OLD" ]; then
    echo "Upstream: $OLD -> $NEW"
    git -C "$SRC" reset --hard --quiet FETCH_HEAD
  fi
else
  rm -rf "$SRC"
  git clone --depth 1 --branch master https://github.com/neovim/neovim.git "$SRC"
  OLD=""
  NEW="$(git -C "$SRC" rev-parse HEAD)"
  echo "Cloned upstream at $NEW"
fi

# 2. Skip the whole build when upstream did not move and a cached build exists.
if [ "$FORCE" != "true" ] && [ "$NEW" = "$OLD" ] \
   && [ -x "$SRC/build/bin/nvim" ] && [ -d "$SRC/.deps/usr" ]; then
  echo "Upstream unchanged ($NEW); skipping build."
  echo "skip=true" >> "$GITHUB_OUTPUT"
  echo "sha=$NEW" >> "$GITHUB_OUTPUT"
  exit 0
fi

echo "skip=false" >> "$GITHUB_OUTPUT"
echo "sha=$NEW" >> "$GITHUB_OUTPUT"

# 2b. Zig is required by the bundled ghostty dependency. Alpine's zig is too old,
#     so fetch the version upstream asks for and keep it (plus zig's package cache)
#     in the Actions cache.
ZIG_VERSION=""
if [ -f "$SRC/build.zig.zon" ]; then
  ZIG_VERSION="$(sed -n 's/.*minimum_zig_version = "\(.*\)".*/\1/p' "$SRC/build.zig.zon" | head -n 1)"
fi
[ -n "$ZIG_VERSION" ] || ZIG_VERSION="0.17.0"
ZIG_DIR="/work/.cache/zig/$ZIG_VERSION"
if [ ! -x "$ZIG_DIR/zig" ]; then
  echo "Installing Zig $ZIG_VERSION"
  rm -rf "$ZIG_DIR" /tmp/zig-extract
  mkdir -p "$ZIG_DIR" /tmp/zig-extract
  curl -fsSL -o /tmp/zig.tar.xz "https://ziglang.org/download/$ZIG_VERSION/zig-x86_64-linux-$ZIG_VERSION.tar.xz"
  tar -xJf /tmp/zig.tar.xz -C /tmp/zig-extract
  ZIGBIN="$(find /tmp/zig-extract -maxdepth 2 -type f -name zig | head -n 1)"
  cp -a "$(dirname "$ZIGBIN")/." "$ZIG_DIR/"
  rm -rf /tmp/zig-extract /tmp/zig.tar.xz
fi
export PATH="$ZIG_DIR:$PATH"
export ZIG_GLOBAL_CACHE_DIR=/work/.cache/zig-global
zig version

# 3. Incremental build: bundled deps live in .deps, objects in build/, both cached.
cd "$SRC"
# Stop tools in .deps (ghostty's zig build) from discovering the enclosing neovim
# git repo: a tag on neovim's HEAD makes ghostty's version check panic.
export GIT_CEILING_DIRECTORIES="$SRC/.deps"
make CMAKE_BUILD_TYPE=Release \
  CMAKE_EXTRA_FLAGS="-DSTATIC_BUILD=1 -DCMAKE_INSTALL_PREFIX=/usr"

# 4. Stage into dist/root for owfeed.
cd /work
rm -rf dist
mkdir -p dist/root
DESTDIR=/work/dist/root cmake --install "$SRC/build"

# Shrink the package: drop docs/GUI integration, strip symbols.
rm -rf dist/root/usr/share/man \
       dist/root/usr/share/applications \
       dist/root/usr/share/icons \
       dist/root/usr/share/locale
strip --strip-all dist/root/usr/bin/nvim

# 5. Sanity check: it runs, and it has no dynamic loader (static ELF).
dist/root/usr/bin/nvim --version | head -n 3
if readelf -l dist/root/usr/bin/nvim | grep -q INTERP; then
  echo "ERROR: nvim is dynamically linked; a static build is required" >&2
  exit 1
fi
echo "Static binary OK"

# 6. Version: apk allows a dot only between numeric parts and OpenWrt has
#    trouble with "~" in package filenames, so encode the commit hash as a
#    decimal "_p" suffix after the date.
DATE="$(date -u +%Y%m%d)"
SHA12="$(printf '%s' "$NEW" | cut -c1-12)"
SHA_DEC="$((0x$SHA12))"
printf '0_git%s_p%s-r%s\n' "$DATE" "$SHA_DEC" "${REVISION:-1}" > dist/VERSION
echo "Built neovim $(cat dist/VERSION) from $NEW"

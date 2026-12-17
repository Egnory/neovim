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
  zig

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

# 3. Incremental build: bundled deps live in .deps, objects in build/, both cached.
cd "$SRC"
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

# 5. Sanity check: it runs, and it is statically linked.
dist/root/usr/bin/nvim --version | head -n 3
if ldd dist/root/usr/bin/nvim 2>&1 | grep -qi "not a dynamic"; then
  echo "Static binary OK"
else
  echo "WARNING: nvim does not look statically linked:" >&2
  ldd dist/root/usr/bin/nvim 2>&1 || true
fi

# 6. Version: date makes it increase daily; apk needs a leading digit.
DATE="$(date -u +%Y%m%d)"
SHA12="$(printf '%s' "$NEW" | cut -c1-12)"
printf '0_git%s.%s-r1\n' "$DATE" "$SHA12" > dist/VERSION
echo "Built neovim $(cat dist/VERSION) from $NEW"

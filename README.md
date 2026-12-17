# neovim

Daily GitHub Actions build of Neovim upstream `master` as a static musl binary for OpenWrt 25.12 x86_64, published as a signed `apk` feed on GitHub Pages.

## How it works

- `build` job (Alpine 3.23 container): pulls `neovim/neovim` master into a rolling Actions cache that holds the git repo, bundled deps (`.deps/`) and the CMake build tree (`build/`). Only files changed upstream get a new mtime, so `make` does an incremental rebuild. If master has not moved since the last run, the build and publish are skipped.
- `publish` job: packages `dist/root` with [owfeed](https://github.com/owfeed/owfeed), signs it with `OWFEED_SIGN_KEY`, and deploys `out/` to GitHub Pages.

## One-time setup

1. Create the signing key (SEC1 EC PEM) somewhere outside the repo:

   ```sh
   owfeed keygen -o ~/keys/egnory.pem
   ```

2. Add the contents of `~/keys/egnory.pem` (the private key) as a repository secret named `OWFEED_SIGN_KEY`
   (Settings → Secrets and variables → Actions; repository scope or the `github-pages` environment both work).

3. Make sure Pages is enabled (Settings → Pages → Source: GitHub Actions). The workflow also tries to enable it.

Then run the workflow once manually (Actions → Build Neovim for OpenWrt → Run workflow).

## Install on the router (OpenWrt 25.12, x86_64)

```sh
wget -O /etc/apk/keys/egnory.pem https://egnory.github.io/neovim/egnory.pem
echo "https://egnory.github.io/neovim/releases/25.12/x86_64/packages.adb" > /etc/apk/repositories.d/egnory.list
apk update
apk add neovim
```

To keep the key and feed across sysupgrades, append both paths to `/etc/sysupgrade.conf`.

After the router has the feed, `apk upgrade` will pick up a newer daily build automatically.

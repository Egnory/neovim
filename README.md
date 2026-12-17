# neovim

OpenWrt 25.12 x86_64 的 Neovim 每日构建 apk feed：

```sh
wget -O /etc/apk/keys/egnory.pem https://egnory.github.io/neovim/egnory.pem
echo "https://egnory.github.io/neovim/releases/25.12/x86_64/packages.adb" > /etc/apk/repositories.d/egnory.list
apk update && apk add neovim
```

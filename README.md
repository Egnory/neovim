# neovim

OpenWrt 25.12 x86_64 的 Neovim 每日构建 feed。在路由器上执行：

```sh
apk add ca-bundle libustream-mbedtls

wget https://egnory.github.io/neovim/egnory.pem -O /etc/apk/keys/egnory.pem
echo "https://egnory.github.io/neovim/releases/25.12/$(cat /etc/apk/arch)/packages.adb" > /etc/apk/repositories.d/egnory.list

mkdir -p /lib/upgrade/keep.d
printf '%s\n' /etc/apk/keys/egnory.pem /etc/apk/repositories.d/egnory.list > /lib/upgrade/keep.d/egnory

apk update && apk add neovim
```

# 只修上游 target 改名（rtl9617c → taurus）

## 病因

上游 `crysister/rtl9617c-immortalwrt` 于 **2026-12-22 13:48** 推了

```
d9d93162b  taurus: rename target/linux/rtl9617c to target/linux/taurus
```

| 原来 | 现在 |
|---|---|
| `target/linux/rtl9617c/` | `target/linux/taurus/` |
| `BOARD:=rtl9617c` | `BOARD:=taurus` |
| `CONFIG_TARGET_rtl9617c` | `CONFIG_TARGET_taurus` |
| `bin/targets/rtl9617c/generic/` | `bin/targets/taurus/generic/` |

机型名（DEVICE）**没变**，仍是 `tianyi_tyfza1_4ge` 等。

旧配置写 `CONFIG_TARGET_rtl9617c=y`，这个符号在新树里不存在，
`make defconfig` 静默丢弃 → `.config` 里没有目标平台 →
`scripts/defconfig.sh` 报「目标平台未选中 CONFIG_TARGET_rtl9617c」。

日志里那几条 `recursive dependency detected!`（qt5base-gui / openwrt-fttr /
luci-app-rtl9617c-qos）是新树的 Kconfig 噪音，后面紧跟
`# configuration written to .config`，不是致命错误。

## 只改了这 8 个文件，其它一律未动

| 文件 | 改动 |
|---|---|
| `configs/common.config` | 2 行：`CONFIG_TARGET_rtl9617c[_generic]` → `CONFIG_TARGET_taurus[_generic]` |
| `configs/tianyi_tyfza1_4ge.config` | 1 行：DEVICE 前缀改 `taurus_generic` |
| `configs/tianyi_tyfza1_2p5g.config` | 同上 |
| `configs/tianyi_tyfza1_4ge_asic.config` | 同上 |
| `configs/tianyi_tyfza1_2p5g_asic.config` | 同上 |
| `scripts/prepare-config.sh` | 2 处：`sed` 删除模式 + `echo` 写入行 |
| `scripts/defconfig.sh` | 7 处：目标/subtarget/DEVICE 的 grep 与报错文案 |
| `.github/workflows/build.yml` | 2 处：`bin/targets/taurus/generic` |

**没有改动**：QModem 相关（config 7 行、diy-part1 的 clone 段、build.yml 的
`src-link qmodem-local` 步骤）、`push` 自动触发、`openvpn-server` 的注释状态、
`VANTAGE_PKGS`、`UPSTREAM_REF`（仍是 `master`）。

## 验证点

```
配置校验通过: CONFIG_TARGET_taurus_generic_DEVICE_tianyi_tyfza1_4ge=y
```

产物目录变 `bin/targets/taurus/generic/`，固件文件名不变。

## 需要临时钉版本时

`UPSTREAM_REF` 现在只支持分支/标签（clone 用的是 `git clone -b`），
要钉 commit SHA 得把那行换成：

```sh
git clone "$SOURCE_REPO" -b master --single-branch --depth=1 openwrt
cd openwrt && git fetch --depth=1 origin <SHA> && git checkout --detach FETCH_HEAD
```

改名前的最后一个提交：`1cae4eec157f72a6d241bbf319b963927a53108d`（12/22 05:30）；
12/21 那次成功构建用的是 `f74818cf058c734e16863ff4024e94664c271cf1`（12/20）。

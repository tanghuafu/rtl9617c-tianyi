#!/bin/bash
# ================================================
# diy-part1.sh —— 拉取可选 LuCI 插件到 package/custom
# 运行目录：上游源码根目录；时机：feeds install 之后、加载 .config 之前
#
# 本仓库固定拉取：
#   lucky           —— 动态域名/端口转发/WOL，来自 gdy666/luci-app-lucky
#   luci-theme-vantage / luci-app-vantage —— Vantage 主题与实时看板
#   qmodem-feed     —— 蜂窝模组管理
#
# 说明（本次改动）：
#   原有的 luci-app-passwall / luci-app-openclash 两条 clone 已删除，
#   configs/common.config 里对应包名和 INCLUDE_* 开关也一并移除。
#
# ⚠ 拉进 package/custom 只是让包可被索引；还需要
#   CONFIG_PACKAGE_<包名>=y 写进 configs/common.config 才会真正编译。
# ================================================

set -u

PKG_DIR="package/custom"
mkdir -p "$PKG_DIR"

# ---- Lucky：整仓拉取（内含 luci-app-lucky 与 lucky 两个子包）----
# 不在 ImmortalWrt 官方 feeds 内，必须单独拉。
# 目录结构：lucky-feed/luci-app-lucky/Makefile、lucky-feed/lucky/Makefile
LUCKY_DIR="$PKG_DIR/lucky-feed"
if [ ! -d "$LUCKY_DIR/luci-app-lucky" ]; then
  rm -rf "$LUCKY_DIR"
  if git clone --depth 1 -b main https://github.com/gdy666/luci-app-lucky.git "$LUCKY_DIR" >/dev/null 2>&1; then
    echo "✅ lucky feed -> $LUCKY_DIR"
  else
    echo "::warning::lucky 拉取失败，跳过（common.config 里的 lucky 会被 defconfig 静默丢弃）"
  fi
else
  echo "跳过 lucky：已存在"
fi

# ---- Vantage 主题：只拷两个包子目录 ----
# 仓库 anothaDev/luci-theme-vantage 是全仓多包结构：
#   luci-theme-vantage / luci-app-vantage / -traffic / -aps / -tailscale / -updater
# 另外还有 dev、tests、prototypes、keys 等目录，整仓塞进 package/ 会被
# OpenWrt 递归扫到乱七八糟的 Makefile，所以只挑需要的两个子目录。
VANTAGE_REPO="https://github.com/anothaDev/luci-theme-vantage.git"
VANTAGE_PKGS="luci-theme-vantage luci-app-vantage"
if [ ! -d "$PKG_DIR/luci-theme-vantage" ]; then
  VTMP="$(mktemp -d)/vantage"
  if git clone --depth 1 -b main "$VANTAGE_REPO" "$VTMP" >/dev/null 2>&1; then
    for p in $VANTAGE_PKGS; do
      if [ -f "$VTMP/$p/Makefile" ]; then
        rm -rf "$PKG_DIR/$p"
        cp -r "$VTMP/$p" "$PKG_DIR/$p"
        echo "✅ $p -> $PKG_DIR/$p"
      else
        echo "::warning::$p 在 vantage 仓库里没有 Makefile，跳过"
      fi
    done
    rm -rf "$VTMP"
  else
    echo "::warning::vantage 拉取失败，跳过（common.config 里的主题会被 defconfig 丢弃）"
  fi
else
  echo "跳过 vantage：已存在"
fi

# ---- ddnsto：已改用官方 feeds（linkease/nas-packages + nas-packages-luci）----
# 见 .github/workflows/build.yml 的 Update & install feeds 步骤。
# 旧 linkease/ddnsto-openwrt 已停止维护（0.3.x 二进制不可用、界面英文且缺少
# 新功能），不再从该仓库拉取，也不再改写二进制版本/下载源。

# ---- QModem：整个仓库作为 feed 拉取（多包子目录结构）----
QMODEM_DIR="$PKG_DIR/qmodem-feed"
if [ ! -d "$QMODEM_DIR/application/qmodem" ]; then
  rm -rf "$QMODEM_DIR"
  if git clone --depth 1 -b main https://github.com/FUjr/QModem.git "$QMODEM_DIR" >/dev/null 2>&1; then
    echo "✅ qmodem feed -> $QMODEM_DIR"
  else
    echo "::warning::QModem 拉取失败，跳过"
  fi
else
  echo "跳过 qmodem：已存在"
fi

# ---- rust host 构建修复 ----
# ImmortalWrt packages feed (7a34fbb) 的 rust 1.96.1 Makefile 使用
# --set=llvm.download-ci-llvm=true，会从 ci-artifacts.rust-lang.org 下载
# 预编译 LLVM；该 commit 的 CI 产物已被清理，返回 404 导致编译失败。
# OpenWrt 官方已改为 false（本地从源码构建 LLVM），这里同步该修复。
RUST_MK="feeds/packages/lang/rust/Makefile"
if [ -f "$RUST_MK" ]; then
  if grep -q 'llvm.download-ci-llvm=true' "$RUST_MK"; then
    sed -i 's/llvm\.download-ci-llvm=true/llvm.download-ci-llvm=false/' "$RUST_MK"
    echo "✅ rust Makefile 已修正：download-ci-llvm=true -> false（避免 CI 产物 404）"
  else
    echo "rust Makefile 无需修正（已是 false 或字段不存在）"
  fi
else
  echo "::warning::未找到 $RUST_MK，跳过 rust 修复"
fi

echo "diy-part1.sh 完成（lucky + vantage + QModem + rust 修复；passwall/openclash 已移除）"

#!/bin/bash
# ================================================
# diy-part1.sh —— 拉取第三方插件到 package/custom（v2 方式）
# 运行目录：上游源码根目录；时机：feeds install 之后、加载 .config 之前
#
# 本仓库固定拉取：
#   lucky                                —— gdy666/luci-app-lucky
#   luci-theme-vantage / luci-app-vantage —— anothaDev/luci-theme-vantage
#   qmodem-feed                          —— FUjr/QModem（由 build.yml 的 src-link 索引）
#
# 为什么不改 feeds.conf.default：
#   OpenWrt 的 scripts/feeds 用 ^src-([\w\-]+)\s+(\w+)\s+... 解析，
#   feed 名只认 \w（字母数字下划线），带连字符会直接报
#   "Syntax error in feeds.conf.default, line N" 并退出。
#   v2 用 package/custom/<包名>/Makefile（两层）能正常被扫描到，
#   已由 2026-12-21 那次构建的 manifest（luci-theme-vantage 1.4.1 在列）证实，
#   所以这里回到 v2 的做法，完全不碰 feeds。
#
# ⚠ 拉进来只是让包可被索引；还需要 CONFIG_PACKAGE_<包名>=y
#   写进 configs/common.config 才会真正编译。
# ================================================

set -u

PKG_DIR="package/custom"
mkdir -p "$PKG_DIR"

# ---- Lucky：整仓拉取，再把两个子包拷成 package/custom/<包名> ----
# 仓库结构：lucky/Makefile + luci-app-lucky/Makefile
LUCKY_DIR="$PKG_DIR/lucky-feed"
if [ ! -f "$PKG_DIR/luci-app-lucky/Makefile" ] || [ ! -f "$PKG_DIR/lucky/Makefile" ]; then
  rm -rf "$LUCKY_DIR"
  if git clone --depth 1 -b main https://github.com/gdy666/luci-app-lucky.git "$LUCKY_DIR" >/dev/null 2>&1; then
    for p in lucky luci-app-lucky; do
      if [ -f "$LUCKY_DIR/$p/Makefile" ]; then
        rm -rf "$PKG_DIR/$p"
        cp -r "$LUCKY_DIR/$p" "$PKG_DIR/$p"
        echo "✅ $p -> $PKG_DIR/$p"
      else
        echo "::error::$p 在 lucky 仓库里没有 Makefile"
        exit 1
      fi
    done
  else
    echo "::error::lucky 源码拉取失败（gdy666/luci-app-lucky）"
    exit 1
  fi
else
  echo "跳过 lucky：已存在"
fi

# ---- Lucky：只装脚本，不装核心二进制 ----
# 上游 lucky 的 Makefile 固定下载 3.5.0 的预编译二进制（arm64 约 13.7MB），
# 而我们用自己上传的 3.8.1，所以删掉那一行安装语句。
# 注意 luci-app-lucky 是 +lucky 硬依赖，lucky 包不能整个去掉 ——
# /etc/init.d/lucky、/usr/libexec/lucky-call、lucky-watchdog、
# /etc/config/lucky、/usr/share/lucky/arch 全在 lucky 包里，
# 少了它们上传的二进制无法自启、LuCI 页面也会报错。
LUCKY_MK="$PKG_DIR/lucky/Makefile"
if [ -f "$LUCKY_MK" ]; then
  sed -i '/INSTALL_BIN) \$(PKG_BUILD_DIR)\/lucky \$(1)\/usr\/bin\/lucky/d' "$LUCKY_MK"
  if grep -q 'usr/bin/lucky' "$LUCKY_MK"; then
    echo "::warning::lucky 二进制安装行没删掉（上游 Makefile 结构变了），固件里仍会带 3.5.0"
  else
    echo "✅ 已剔除 lucky 核心二进制，只保留 init/config/helper 脚本"
  fi
else
  echo "::error::未找到 $LUCKY_MK"
  exit 1
fi

# ---- Vantage 主题：只拷需要的两个子包 ----
# 仓库 anothaDev/luci-theme-vantage 是全仓多包结构：
#   luci-theme-vantage / luci-app-vantage / -traffic / -aps / -tailscale / -updater
# 另外还有 dev、tests、prototypes 等目录，整仓塞进 package/ 会被扫到杂七杂八的
# Makefile，所以只挑这两个子目录。每次构建都重新 clone main，永远是最新版，
# 不固定 commit、不改 PKG_VERSION。
VANTAGE_REPO="https://github.com/anothaDev/luci-theme-vantage.git"
VANTAGE_PKGS="luci-theme-vantage luci-app-vantage"
VTMP="$(mktemp -d)/vantage"
if git clone --depth 1 -b main "$VANTAGE_REPO" "$VTMP" >/dev/null 2>&1; then
  for p in $VANTAGE_PKGS; do
    if [ -f "$VTMP/$p/Makefile" ]; then
      rm -rf "$PKG_DIR/$p"
      cp -r "$VTMP/$p" "$PKG_DIR/$p"
      echo "✅ $p -> $PKG_DIR/$p"
    else
      echo "::error::$p 在 vantage 仓库里没有 Makefile"
      exit 1
    fi
  done
  rm -rf "$VTMP"
else
  echo "::error::vantage 拉取失败（anothaDev/luci-theme-vantage）"
  exit 1
fi

# ---- QModem：整个仓库拉取（多包子目录结构，由 build.yml 的 src-link 索引）----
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

# ---- ddnsto：已改用官方 feeds（linkease/nas-packages + nas-packages-luci）----
# 见 .github/workflows/build.yml 的 Update & install feeds 步骤。
# ddns-go / ddnsto 已从 configs/common.config 移除，功能交给 Lucky。

# ---- rust host 构建修复 ----
# ImmortalWrt packages feed (7a34fbb) 的 rust 1.96.1 Makefile 使用
# --set=llvm.download-ci-llvm=true，会从 ci-artifacts.rust-lang.org 下载
# 预编译 LLVM；该 commit 的 CI 产物已被清理，返回 404 导致编译失败。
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

echo "diy-part1.sh 完成（lucky + vantage 走 package/custom，未改动 feeds.conf）"

# ---- 修正 files/ 覆盖层里脚本的可执行位 ----
# GitHub 网页上传的文件一律 0644，git 里没有 exec 位，
# 到固件里 /etc/init.d/openvpn-8894 就没法执行。
# prepare-config.sh 用 cp -r 拷 files/（保留权限），所以在这里先改好。
REPO_FILES="${GITHUB_WORKSPACE:-.}/files"
if [ -d "$REPO_FILES" ]; then
  if [ -d "$REPO_FILES/etc/init.d" ]; then
    chmod 0755 "$REPO_FILES/etc/init.d/"* 2>/dev/null || true
    echo "✅ files/etc/init.d/* 已置为 0755"
  fi
  if [ -d "$REPO_FILES/etc/uci-defaults" ]; then
    chmod 0755 "$REPO_FILES/etc/uci-defaults/"* 2>/dev/null || true
    echo "✅ files/etc/uci-defaults/* 已置为 0755"
  fi
else
  echo "未发现 files/ 覆盖层，跳过 chmod"
fi

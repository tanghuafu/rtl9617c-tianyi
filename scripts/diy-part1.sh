#!/bin/bash
# ================================================
# diy-part1.sh —— 拉取第三方插件并注册为本地 feed
# 运行目录：上游源码根目录；时机：feeds install 之后、加载 .config 之前
#
# 本仓库固定拉取：
#   lucky                                —— gdy666/luci-app-lucky
#   luci-theme-vantage / luci-app-vantage —— anothaDev/luci-theme-vantage
#   qmodem-feed                          —— 由 build.yml 的 src-link 注册
#
# ⚠ 关键教训（2026-12-20 那一版翻车原因）：
#   OpenWrt 源码树的 package/ 只扫一层，即 package/<子目录>/Makefile。
#   之前把包 clone 到 package/custom/luci-theme-vantage/（两层），
#   make 根本看不见，defconfig 就当没有这个包，静默丢弃 —— 固件里自然没有。
#   现在统一用 src-link feed + feeds update + feeds install，
#   包会落到 package/feeds/<feed>/<pkg>/（feeds.mk 负责扫描），一定可见。
#   而且任何一步失败都 exit 1，不会再"看起来成功"。
# ================================================

set -u

PKG_DIR="package/custom"
mkdir -p "$PKG_DIR"

# 通用函数：$1=feed名 $2=仓库地址 $3=源码目录名 $4...=要安装的包
add_local_feed() {
  feed="$1"; repo="$2"; srcdir="$PKG_DIR/$3"; shift 3
  pkgs="$*"

  # feeds 脚本（scripts/feeds 第 58 行）用 ^src-([\w\-]+)\s+(\w+)\s+... 解析，
  # feed 名部分只认 \w（字母数字下划线），带连字符会被判成
  # "Syntax error in feeds.conf.default, line N" 并直接退出。
  case "$feed" in
    *[!A-Za-z0-9_]*)
      echo "::error::feed 名 '$feed' 含非法字符（不能有 - . 等），feeds 会报 syntax error"
      exit 1 ;;
  esac

  if [ ! -d "$srcdir" ]; then
    rm -rf "$srcdir"
    if ! git clone --depth 1 -b main "$repo" "$srcdir" >/dev/null 2>&1; then
      echo "::error::$feed 源码拉取失败：$repo"
      exit 1
    fi
    echo "✅ $feed 源码 -> $srcdir"
  else
    echo "$feed 源码已存在，跳过 clone"
  fi

  if ! grep -q "^src-link $feed " feeds.conf.default; then
    echo "src-link $feed $(pwd)/$srcdir" >> feeds.conf.default
  fi

  ./scripts/feeds update "$feed"
  # shellcheck disable=SC2086
  ./scripts/feeds install -p "$feed" $pkgs || {
    echo "::error::$feed 的 feeds install 失败（看上一条报错）"
    exit 1
  }

  for p in $pkgs; do
    if [ -f "package/feeds/$feed/$p/Makefile" ]; then
      echo "✅ $p 已索引 -> package/feeds/$feed/$p"
    else
      echo "::error::$p 未出现在 package/feeds/$feed/，defconfig 会丢弃它"
      exit 1
    fi
  done
}

# ---- Lucky（动态域名 / 反向代理 / 端口转发 / 内网穿透）----
rm -rf "$PKG_DIR/lucky-feed"   # 旧的裸目录方式残留，删掉避免重复定义
add_local_feed luckysrc https://github.com/gdy666/luci-app-lucky.git lucky-src \
  lucky luci-app-lucky

# ---- Lucky：只装脚本，不装核心二进制 ----
# 原因：上游 lucky 包固定下载 3.5.0 的预编译二进制（13.7MB），
#      而我们要用自己上传的新版 /usr/bin/lucky。
# 注意 luci-app-lucky 是 +lucky 硬依赖，所以 lucky 包不能整个去掉 ——
#      /etc/init.d/lucky、/usr/libexec/lucky-call、lucky-watchdog、
#      /etc/config/lucky、/usr/share/lucky/arch 全在 lucky 包里，
#      少了它们上传的二进制无法自启、LuCI 页面也会报错。
#      所以只删掉 Makefile 里那一行"安装二进制"的语句。
LUCKY_MK="$PKG_DIR/lucky-src/lucky/Makefile"
if [ -f "$LUCKY_MK" ]; then
  sed -i '/INSTALL_BIN) \$(PKG_BUILD_DIR)\/lucky \$(1)\/usr\/bin\/lucky/d' "$LUCKY_MK"
  if grep -q 'usr/bin/lucky' "$LUCKY_MK"; then
    echo "::warning::lucky 二进制安装行没删掉（上游 Makefile 结构变了），固件里仍会带 3.5.0"
  else
    echo "✅ 已剔除 lucky 核心二进制，只保留 init/config/helper 脚本"
  fi
else
  echo "::warning::未找到 $LUCKY_MK，无法剔除 lucky 二进制"
fi

# ---- Vantage 主题 + 实时看板 ----
rm -rf "$PKG_DIR/luci-theme-vantage" "$PKG_DIR/luci-app-vantage"  # 旧方式残留
add_local_feed vantagesrc https://github.com/anothaDev/luci-theme-vantage.git vantage-src \
  luci-theme-vantage luci-app-vantage

# ---- ddnsto：已改用官方 feeds（linkease/nas-packages + nas-packages-luci）----
# 见 .github/workflows/build.yml 的 Update & install feeds 步骤。
# 注意：ddnsto / ddns-go 已从 configs/common.config 移除，功能交给 Lucky，
#      这里不再做任何 ddnsto 相关处理。

# ---- QModem：由 build.yml 的 src-link qmodemlocal 注册，这里不动 ----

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

echo "diy-part1.sh 完成（lucky + vantage 均已注册为 src-link feed（feed 名不能带连字符））"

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

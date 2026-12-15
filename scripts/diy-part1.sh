#!/bin/bash
# ================================================
# diy-part1.sh —— 拉取可选 LuCI 插件到 package/custom
# 运行目录：上游源码根目录；时机：feeds install 之后、加载 .config 之前
#
# 本仓库固定拉取：
#   luci-app-passwall  —— 只装 LuCI 界面，代理核心由用户自行下载
#   luci-app-openclash —— 只装 LuCI 界面，clash 核心由用户自行下载
#
# ⚠ 拉进 package/custom 只是让包可被索引；还需要
#   CONFIG_PACKAGE_<包名>=y 写进 configs/common.config 才会真正编译。
#   PassWall 的核心开关在 common.config 里显式设为 n（见该文件说明）。
# ================================================

set -u

PKG_DIR="package/custom"
mkdir -p "$PKG_DIR"

# name|repo|branch|subdir(可空)
PLUGINS="
luci-app-passwall|https://github.com/Openwrt-Passwall/openwrt-passwall|main|luci-app-passwall
luci-app-openclash|https://github.com/vernesong/OpenClash|master|luci-app-openclash
"

clone() {
  local url="$1" dir="$2" br="$3"
  if [ -n "$br" ]; then
    git clone --depth 1 -b "$br" "$url" "$dir" >/dev/null 2>&1
  else
    git clone --depth 1 "$url" "$dir" >/dev/null 2>&1
  fi
}

add_plugin() {
  local name="$1" url="$2" br="$3" sub="$4"

  if find package -maxdepth 5 -type d -name "$name" 2>/dev/null | grep -q .; then
    echo "跳过 $name：源码树已存在同名包"
    return 0
  fi

  local tmp src=""
  tmp="$(mktemp -d)/src"
  if ! clone "$url" "$tmp" "$br"; then
    echo "::warning::$name 拉取失败，跳过"
    return 0
  fi

  if [ -n "$sub" ] && [ -f "$tmp/$sub/Makefile" ]; then
    src="$tmp/$sub"
  elif [ -f "$tmp/$name/Makefile" ]; then
    src="$tmp/$name"
  elif [ -f "$tmp/Makefile" ]; then
    src="$tmp"
  fi

  if [ -z "$src" ]; then
    echo "::warning::$name 未找到 Makefile，跳过"
    return 0
  fi

  rm -rf "$PKG_DIR/$name"
  cp -r "$src" "$PKG_DIR/$name"
  echo "✅ $name -> $PKG_DIR/$name"
}

while IFS='|' read -r name url br sub; do
  [ -z "$name" ] && continue
  add_plugin "$name" "$url" "$br" "$sub"
done <<EOF
$PLUGINS
EOF

# ---- ddnsto：主程序 + LuCI 界面，整个仓库作为 feed 拉取 ----
DDNSTO_DIR="$PKG_DIR/ddnsto-feed"
if [ ! -f "$DDNSTO_DIR/ddnsto/Makefile" ]; then
  rm -rf "$DDNSTO_DIR"
  if git clone --depth 1 -b main https://github.com/linkease/ddnsto-openwrt.git "$DDNSTO_DIR" >/dev/null 2>&1; then
    echo "✅ ddnsto feed -> $DDNSTO_DIR"
  else
    echo "::warning::ddnsto 拉取失败，跳过"
  fi
else
  echo "跳过 ddnsto：已存在"
fi

# ---- 修正 ddnsto 二进制下载源 ----
# 上游 Makefile 用 firmware.koolshare.cn 的 0.3.0 包，该源已 403/下架，
# 官方镜像又没有这个第三方包，导致 make download 全部 404 后中断编译。
# 改用 koolcenter 新域名的 0.3.1 包（含 ddnsto.aarch64，sha256 已核对）。
DDNSTO_MK="$DDNSTO_DIR/ddnsto/Makefile"
if [ -f "$DDNSTO_MK" ]; then
  sed -i 's/^PKG_VERSION:=.*/PKG_VERSION:=0.3.1/' "$DDNSTO_MK"
  sed -i 's|^PKG_SOURCE_URL:=.*|PKG_SOURCE_URL:=https://fw.koolcenter.com/binary/ddnsto/|' "$DDNSTO_MK"
  sed -i 's/^PKG_HASH:=.*/PKG_HASH:=2f066540cad16e1ccdaad626937578bfb5c1a13479bd54f36373c479eb4b02d6/' "$DDNSTO_MK"
  echo "✅ ddnsto 源已修正 -> 0.3.1 @ fw.koolcenter.com"
else
  echo "::warning::未找到 ddnsto Makefile，无法修正下载源"
fi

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

echo "diy-part1.sh 完成（passwall / openclash 界面 + QModem + ddnsto feed + rust 修复）"

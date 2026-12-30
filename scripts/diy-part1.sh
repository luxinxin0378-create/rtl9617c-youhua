#!/bin/bash
# ================================================
# diy-part1.sh —— 拉取可选 LuCI 插件与 SSR Plus 核心包源码
# 运行目录：上游源码根目录；时机：feeds install 之后、加载 .config 之前
#
# 本仓库固定拉取：
#   luci-app-openclash  —— 只装 LuCI 界面，clash 核心由用户自行下载
#   helloworld (fw876)  —— SSR Plus 最新版（luci-app-ssr-plus）及其
#                           代理核心包（xray-core / mihomo /
#                           shadowsocks-rust / shadowsocksr-libev /
#                           chinadns-ng / mosdns / shadow-tls /
#                           naiveproxy / simple-obfs / v2ray-plugin /
#                           lua-neturl 等），全部编译进固件
#
# ⚠ 拉进 package/custom 只是让包可被索引；还需要
#   CONFIG_PACKAGE_<包名>=y 写进 configs/common.config 才会真正编译。
# ================================================

set -u

PKG_DIR="package/custom"
mkdir -p "$PKG_DIR"

# name|repo|branch|subdir(可空)
PLUGINS="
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

# ---- ddnsto：已改用官方 feeds（linkease/nas-packages + nas-packages-luci）----
# 见 .github/workflows/build.yml 的 Update & install feeds 步骤。
# 旧 linkease/ddnsto-openwrt 已停止维护（0.3.x 二进制不可用、界面英文且缺少
# 新功能），不再从该仓库拉取，也不再改写二进制版本/下载源。

# ---- SSR Plus（fw876/helloworld dev 分支）----
# 上游固定 feeds 已有部分核心（xray-core / shadowsocks-rust / mosdns /
# chinadns-ng / shadow-tls / naiveproxy / simple-obfs / v2ray-plugin /
# 3proxy / ipt2socks / microsocks / dns2tcp / v2ray-geodata），但
# mihomo / shadowsocksr-libev / lua-neturl / luci-app-ssr-plus 只在
# helloworld 里，且 helloworld 的 xray-core、shadowsocks-rust、mosdns、
# v2ray-plugin 版本更新，所以统一用 helloworld 的版本。
#
# 做法：把 helloworld 所需包目录直接拷到 package/custom/<包名>。
# 若上游 feeds 已有同名包（xray-core 等），则先删掉 feeds 里的同名目录，
# 避免 Kconfig 重名；不整仓库索引，避免 30 多个包引入冲突 Kconfig。
HELLOWORLD_DIR="$PKG_DIR/helloworld-feed"
if [ ! -d "$HELLOWORLD_DIR/luci-app-ssr-plus" ]; then
  rm -rf "$HELLOWORLD_DIR"
  if git clone --depth 1 -b dev https://github.com/fw876/helloworld.git "$HELLOWORLD_DIR" >/dev/null 2>&1; then
    echo "✅ helloworld feed -> $HELLOWORLD_DIR ($(git -C "$HELLOWORLD_DIR" rev-parse --short HEAD 2>/dev/null))"
  else
    echo "::warning::helloworld 拉取失败，跳过"
  fi
else
  echo "跳过 helloworld：已存在"
fi

# mihomo / xray-core 的 Makefile 硬编码 $(STAGING_DIR_HOST)/bin/upx，
# 需使用 helloworld 自带 upx（Host/Install 装到该路径），而不是
# ImmortalWrt packages 的 upx（装到 staging_dir/hostpkg/bin）。
# 所需包目录（其余 helloworld 包不安装，避免 Kconfig 冲突）
HELLOWORLD_PKGS="
luci-app-ssr-plus
xray-core
mihomo
shadowsocks-rust
shadowsocksr-libev
chinadns-ng
mosdns
shadow-tls
naiveproxy
simple-obfs
v2ray-plugin
lua-neturl
dns2tcp
ipt2socks
microsocks
upx
"

# simple-obfs 源码包（GitHub 动态生成的 git archive）问题：
#   1) helloworld dev / 上游 feeds 的 PKG_MIRROR_HASH 都与 GitHub 当前 tarball 不符；
#   2) dl_github_archive.py 不支持子模块（simple-obfs 依赖 libcork 子模块）。
# 处理：PKG_MIRROR_HASH:=skip 跳过哈希校验；PKG_SOURCE_MIRROR:=0 跳过镜像下载；
# 不设 PKG_SOURCE_SUBMODULES:=skip，让 dl_github_archive.py 检测到子模块后
# 自动 fallback 到 rawgit 分支（git clone + git submodule update --init --recursive），
# 把 libcork 带进来，再由 skip 跳过哈希校验。
SO_HASH="skip"

# 逐包拷贝到 package/custom（保留 Makefile 之外的 patches/、src/、files/）
for pkg in $HELLOWORLD_PKGS; do
  if [ -d "$HELLOWORLD_DIR/$pkg" ] && [ -f "$HELLOWORLD_DIR/$pkg/Makefile" ]; then
    # 上游 feeds 已有同名包时，去掉 package/feeds/*/<pkg> 链接。
    # OpenWrt 扫描阶段 package/custom/<pkg> 会覆盖 feeds 同名包（scan.awk 的
    # override 机制：非 feeds 前缀的同名包优先），因此保留 feeds 实体目录不动，
    # 以免 feeds 里其它包的依赖找不到源码。
    rm -rf "package/feeds"/*/"$pkg" 2>/dev/null || true
    rm -rf "$PKG_DIR/$pkg"
    cp -r "$HELLOWORLD_DIR/$pkg" "$PKG_DIR/$pkg"
    if [ "$pkg" = "simple-obfs" ] && [ -f "$PKG_DIR/simple-obfs/Makefile" ]; then
      sed -i "s|^PKG_MIRROR_HASH:=.*|PKG_MIRROR_HASH:=$SO_HASH|" "$PKG_DIR/simple-obfs/Makefile"
      sed -i "/^PKG_SOURCE_MIRROR:=/d; /^PKG_SOURCE_SUBMODULES:=/d" "$PKG_DIR/simple-obfs/Makefile"
      sed -i "/^PKG_SOURCE_PROTO:=/a PKG_SOURCE_MIRROR:=0" "$PKG_DIR/simple-obfs/Makefile"
      grep -q '^PKG_MIRROR_HASH:=skip' "$PKG_DIR/simple-obfs/Makefile" || echo "::warning::simple-obfs 哈希 skip 未写入"
      grep -q '^PKG_SOURCE_MIRROR:=0' "$PKG_DIR/simple-obfs/Makefile" || echo "::warning::simple-obfs 镜像开关未写入"
      echo "✅ simple-obfs 已设为: 跳过哈希校验 + rawgit 拉子模块"
    fi
  else
    echo "::warning::helloworld 缺少包目录 $pkg"
  fi
done

echo "✅ helloworld 核心包已拷贝到 $PKG_DIR"

# 所有需要的包已拷到 package/custom/<pkg>，删掉克隆目录，
# 避免 package/custom/helloworld-feed/<pkg> 被 OpenWrt 扫描出第二套同名包
# （尤其是仍带旧哈希的 helloworld-feed/simple-obfs）
rm -rf "$HELLOWORLD_DIR" 2>/dev/null || true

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

# ---- Rust 离线 crates 修复 ----
# 上游 include/rust-package.mk 强制 cargo --offline，要求每个 Rust 包源码
# 带 vendor tarball；但 helloworld 的 shadowsocks-rust / shadow-tls 用的是
# GitHub 上游 release tarball（无 vendor/ 与 .cargo/config.toml），导致
# 'no matching package named aes / anyhow found (crates.io index)'。
# 去掉全局 --offline，让 cargo 在线拉取 Cargo.lock 锁定的 crates。
RUST_PKG_MK="include/rust-package.mk"
if [ -f "$RUST_PKG_MK" ] && grep -q 'CARGO_PKG_ARGS = $(if $(PKG_SKIP_DOWNLOAD),,--offline)' "$RUST_PKG_MK"; then
  sed -i 's|CARGO_PKG_ARGS = $(if $(PKG_SKIP_DOWNLOAD),,--offline)|CARGO_PKG_ARGS =|' "$RUST_PKG_MK"
  echo "✅ rust-package.mk 已去掉全局 --offline（允许在线拉取 crates.io 依赖）"
else
  echo "::warning::未找到 rust-package.mk 的 --offline 定义，跳过 Rust 修复"
fi

# ---- MaoFan（猫点饭）主题与家庭网络仪表盘 v1.3.6 ----
# 三件套均为架构无关纯文件包（PKGARCH:=all），依赖 luci-base / ucode /
# rpcd 已在固件中；maofan-stun 为预编译 aarch64 二进制，静态固化进
# maofan-data，NAT 类型检测开箱即用，无需开机在线下载。
MAOFAN_VER="v1.3.6"
MAOFAN_TMP="$(mktemp -d)/maofan"
if git clone --depth 1 -b "$MAOFAN_VER" https://github.com/huladabang/luci-theme-maofan.git "$MAOFAN_TMP" >/dev/null 2>&1; then
  for pkg in luci-theme-maofan luci-app-maofan maofan-data; do
    if [ -f "$MAOFAN_TMP/packages/$pkg/Makefile" ]; then
      rm -rf "package/feeds"/*/"$pkg" 2>/dev/null || true
      rm -rf "$PKG_DIR/$pkg"
      cp -r "$MAOFAN_TMP/packages/$pkg" "$PKG_DIR/$pkg"
      echo "✅ $pkg -> $PKG_DIR/$pkg ($MAOFAN_VER)"
    else
      echo "::warning::MaoFan 缺少包目录 $pkg"
    fi
  done
  STUN="$PKG_DIR/maofan-data/root/usr/libexec/maofan-stun"
  if curl -fsSL --retry 3 "https://github.com/huladabang/luci-theme-maofan/releases/download/$MAOFAN_VER/maofan-stun-linux-arm64" -o "$STUN" 2>/dev/null; then
    chmod 0755 "$STUN"
    echo "✅ maofan-stun (aarch64) 已静态固化"
  else
    echo "::warning::maofan-stun 下载失败，将回退 ucode-mod-socket 实现"
  fi
  rm -rf "$MAOFAN_TMP"
else
  echo "::warning::MaoFan $MAOFAN_VER 拉取失败，跳过"
fi

echo "diy-part1.sh 完成（openclash 界面 + helloworld/SSR Plus 全核心 + QModem + MaoFan 主题 + rust 修复）"

#!/usr/bin/env bash
# Run make defconfig once, then verify target/subtarget/profile selection
# and that SSR Plus + all proxy cores are selected (built into firmware).
set -euo pipefail

SRC="${1:-$(pwd)}"
cd "$SRC"

make defconfig

grep -q '^CONFIG_TARGET_taurus=y' .config || {
  echo "::error::目标平台未选中 CONFIG_TARGET_taurus"; exit 1; }
grep -q '^CONFIG_TARGET_taurus_generic=y' .config || {
  echo "::error::Subtarget 未选中 CONFIG_TARGET_taurus_generic"; exit 1; }

N=$(grep -c '^CONFIG_TARGET_taurus_generic_DEVICE_.*=y' .config || true)
if [ "$N" -ne 1 ]; then
  echo "::error::应只选中 1 个机型，实际 $N 个"
  grep '^CONFIG_TARGET_taurus_generic_DEVICE_' .config || true
  exit 1
fi

echo "配置校验通过: $(grep '^CONFIG_TARGET_taurus_generic_DEVICE_.*=y' .config)"

# ---- SSR Plus 代理核心检查：全部核心必须编进固件 ----
# 这里检查的是 make defconfig 之后真实生效的 .config，任何因依赖不满足
# 被 defconfig 踢掉的包都会在这里暴露（只告警不中断，便于看日志定位）。
SSR_SYMS=(
  "luci-app-ssr-plus=y"
  "luci-app-ssr-plus_INCLUDE_Xray=y"
  "luci-app-ssr-plus_INCLUDE_Mihomo=y"
  "luci-app-ssr-plus_INCLUDE_GeoData=y"
  "luci-app-ssr-plus_INCLUDE_Shadow_TLS=y"
  "luci-app-ssr-plus_INCLUDE_ChinaDNS_NG=y"
  "luci-app-ssr-plus_INCLUDE_MosDNS=y"
  "luci-app-ssr-plus_INCLUDE_Http_Proxy=y"
  "luci-app-ssr-plus_INCLUDE_NaiveProxy=y"
  "luci-app-ssr-plus_INCLUDE_Shadowsocks_Rust_Client=y"
  "luci-app-ssr-plus_INCLUDE_Shadowsocks_Rust_Server=y"
  "luci-app-ssr-plus_INCLUDE_ShadowsocksR_Libev_Client=y"
  "luci-app-ssr-plus_INCLUDE_ShadowsocksR_Libev_Server=y"
  "luci-app-ssr-plus_INCLUDE_Shadowsocks_Simple_Obfs=y"
  "luci-app-ssr-plus_INCLUDE_Shadowsocks_V2ray_Plugin=y"
  "luci-app-ssr-plus_Nftables_Transparent_Proxy=y"
)
MISSING=""
for s in "${SSR_SYMS[@]}"; do
  grep -q "^CONFIG_PACKAGE_${s}" .config || MISSING="${MISSING} ${s}"
done
if [ -n "$MISSING" ]; then
  echo "::warning::以下 SSR Plus 选项未在最终 .config 中生效:${MISSING}"
else
  echo "SSR Plus 全部核心开关校验通过"
fi

# 核心包本体必须都在
for p in xray-core mihomo shadowsocks-rust-sslocal shadowsocks-rust-ssserver \
         shadowsocksr-libev-ssr-local shadowsocksr-libev-ssr-redir shadowsocksr-libev-ssr-server \
         chinadns-ng mosdns shadow-tls naiveproxy simple-obfs-client v2ray-plugin \
         3proxy ipt2socks microsocks dns2tcp lua-neturl luci-compat \
         v2ray-geoip v2ray-geosite; do
  grep -q "^CONFIG_PACKAGE_${p}=y" .config || \
    echo "::warning::${p} 未启用（SSR Plus 核心缺失，检查 feed 索引与依赖）"
done
grep -q '^CONFIG_PACKAGE_luci-app-ssr-plus=y' .config && \
  echo "SSR Plus 界面校验通过" || \
  echo "::warning::luci-app-ssr-plus 界面未启用"

# 确认 RTL9617C 专用界面插件 + FXS 底层依赖已在 defconfig 展开后的 .config 中
# 注意：这里检查的是 make defconfig 之后真实生效的 .config，不是我们写入的那几行，
# 因此任何因依赖不满足被 defconfig 踢掉的包都会在这里暴露。
for p in luci-app-rtl9617c-pe luci-app-rtl9617c-pon luci-app-rtl9617c-fxs \
         kmod-rtl9617c-fxs rtl9617c-fxs-tools kmod-sound-core; do
  grep -q "^CONFIG_PACKAGE_${p}=y" .config || \
    echo "::warning::${p} 未在最终 .config 中启用（依赖不满足或 feed 未索引）"
done

# 简体中文：luci i18n 包是 HIDDEN，必须靠 LUCI_LANG_zh_Hans 拉入
grep -q "^CONFIG_LUCI_LANG_zh_Hans=y" .config || \
  echo "::warning::简体中文语言未启用（缺少 CONFIG_LUCI_LANG_zh_Hans=y）"
grep -q 'luci-i18n-base-zh-cn' .config && \
  echo "简体中文语言包校验通过：base-zh-cn 已在 .config" || \
  echo "::warning::luci-i18n-base-zh-cn 未进入 .config"

# 确认 QoS v2 面板与 DPI 引擎已启用
for p in luci-app-rtl9617c-qos-v2; do
  grep -q "^CONFIG_PACKAGE_${p}=y" .config || \
    echo "::warning::${p} 未启用（检查 rtl9617c feed 是否索引）"
done
grep -q "^CONFIG_PACKAGE_luci-app-rtl9617c-qos-v2_WITH_DPI=y" .config || \
  echo "::warning::QoS DPI 引擎未启用"

# 确认 ddns-go / ddnsto 已启用
for p in luci-app-ddns-go luci-app-ddnsto ddnsto; do
  grep -q "^CONFIG_PACKAGE_${p}=y" .config || \
    echo "::warning::${p} 未启用（检查源码源/包名是否正确）"
done

# 确认两个界面包本身已启用
grep -q '^CONFIG_PACKAGE_luci-app-ssr-plus=y' .config || \
  echo "::warning::luci-app-ssr-plus 界面未启用"
grep -q '^CONFIG_PACKAGE_luci-app-openclash=y' .config || \
  echo "::warning::luci-app-openclash 界面未启用"

# 确认 autocore（概览页 CPU 频率/温度）已启用
grep -q '^CONFIG_PACKAGE_autocore=y' .config || \
  echo "::warning::autocore 未启用（概览页将不显示 CPU 频率/温度）"

# 确认 MaoFan 主题与仪表盘组件已启用
for p in luci-theme-maofan luci-app-maofan maofan-data nlbwmon; do
  grep -q "^CONFIG_PACKAGE_${p}=y" .config || \
    echo "::warning::MaoFan 组件 ${p} 未启用"
done

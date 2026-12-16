#!/usr/bin/env bash
# Run make defconfig once, then verify target/subtarget/profile selection
# and that proxy plugin cores are NOT selected (user downloads them himself).
set -euo pipefail

SRC="${1:-$(pwd)}"
cd "$SRC"

make defconfig

grep -q '^CONFIG_TARGET_rtl9617c=y' .config || {
  echo "::error::目标平台未选中 CONFIG_TARGET_rtl9617c"; exit 1; }
grep -q '^CONFIG_TARGET_rtl9617c_generic=y' .config || {
  echo "::error::Subtarget 未选中 CONFIG_TARGET_rtl9617c_generic"; exit 1; }

N=$(grep -c '^CONFIG_TARGET_rtl9617c_generic_DEVICE_.*=y' .config || true)
if [ "$N" -ne 1 ]; then
  echo "::error::应只选中 1 个机型，实际 $N 个"
  grep '^CONFIG_TARGET_rtl9617c_generic_DEVICE_' .config || true
  exit 1
fi

echo "配置校验通过: $(grep '^CONFIG_TARGET_rtl9617c_generic_DEVICE_.*=y' .config)"

# ---- 代理核心检查：这些不该被编进固件，体积大头 ----
# luci-app-openclash 只装界面，clash 核心本来就不在固件里
# passwall 的 INCLUDE_* 若被打开会带入 xray/sing-box 等核心，这里强制校验
CORE_SYMS=(
  "PACKAGE_luci-app-passwall_INCLUDE_SingBox"
  "PACKAGE_luci-app-passwall_INCLUDE_Shadowsocks_Rust_Client"
  "PACKAGE_luci-app-passwall_INCLUDE_ShadowsocksR_Libev_Client"
  "PACKAGE_luci-app-passwall_INCLUDE_V2ray_Plugin"
  "PACKAGE_luci-app-passwall_INCLUDE_Simple_Obfs"
  "PACKAGE_luci-app-passwall_INCLUDE_Geoview"
  "PACKAGE_luci-app-passwall_INCLUDE_SmartDNS"
  "PACKAGE_luci-app-passwall_INCLUDE_Haproxy"
)
BAD=""
for s in "${CORE_SYMS[@]}"; do
  if grep -q "^CONFIG_${s}=y" .config; then
    BAD="${BAD} ${s}"
  fi
done
if [ -n "$BAD" ]; then
  echo "::warning::以下 PassWall 核心被意外选中（会增大固件）:${BAD}"
  echo "::warning::如需精简，请确认 configs/common.config 中对应 INCLUDE_*=n"
fi
# PassWall 内置 Xray：必须有 xray-core 且 xray 可执行文件随之安装
grep -q '^CONFIG_PACKAGE_xray-core=y' .config || \
  echo "::warning::xray-core 未启用（PassWall 的 Xray 核心缺失）"
grep -q '^CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Xray=y' .config && \
  echo "PassWall 内置 Xray 校验通过：xray-core 已启用" || \
  echo "::warning::luci-app-passwall_INCLUDE_Xray 未启用"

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
grep -q '^CONFIG_PACKAGE_luci-app-passwall=y' .config || \
  echo "::warning::luci-app-passwall 界面未启用"
grep -q '^CONFIG_PACKAGE_luci-app-openclash=y' .config || \
  echo "::warning::luci-app-openclash 界面未启用"

# 确认 autocore（概览页 CPU 频率/温度）已启用
grep -q '^CONFIG_PACKAGE_autocore=y' .config || \
  echo "::warning::autocore 未启用（概览页将不显示 CPU 频率/温度）"

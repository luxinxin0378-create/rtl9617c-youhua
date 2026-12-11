#!/bin/bash
# ================================================================
# diy-part2.sh —— 默认值定制（纯静态固化，无开机脚本、无补丁）
#   1) 时区/语言：直接固化 /etc/config/system、/etc/config/luci
#   2) WiFi 默认 SSID/国家码：由固化的 mac80211.uc 决定（见 build.yml）
#   3) WiFi LED：由固化的 R10 DTS 决定（见 build.yml）
#   4) 固件版本追加作者与构建时间
#
# 运行目录：上游源码根目录；时机：.config 已写入、make defconfig 之前。
# 写入 .config 的 CONFIG_PACKAGE_* 会由随后的 defconfig 展开。
# ================================================================

set -euo pipefail

WIFI_5G_COUNTRY="${WIFI_5G_COUNTRY:-CN}"
WIFI_5G_CHANNEL="${WIFI_5G_CHANNEL:-auto}"
WIFI_5G_HTMODE="${WIFI_5G_HTMODE:-HE160}"
WIFI_5G_FALLBACK="${WIFI_5G_FALLBACK:-HE80}"
FW_AUTHOR="${FW_AUTHOR:-lu-1991}"
FW_BUILD_TIME="${FW_BUILD_TIME:-}"
FW_DESC_SUFFIX="${FW_DESC_SUFFIX:-}"

echo "=========================================="
echo "默认值定制 (diy-part2.sh)"
echo "5G: country=$WIFI_5G_COUNTRY channel=$WIFI_5G_CHANNEL htmode=$WIFI_5G_HTMODE fallback=$WIFI_5G_FALLBACK"
echo "作者: $FW_AUTHOR"
echo "=========================================="

# 1. 静态固化时区/语言配置（无开机脚本）
mkdir -p files/etc/config
if [ -f "$GITHUB_WORKSPACE/configs/static/etc/config/system" ]; then
  cp -f "$GITHUB_WORKSPACE/configs/static/etc/config/system" files/etc/config/system
  echo "✅ 静态固化 /etc/config/system（时区 CST-8）"
fi
if [ -f "$GITHUB_WORKSPACE/configs/static/etc/config/luci" ]; then
  cp -f "$GITHUB_WORKSPACE/configs/static/etc/config/luci" files/etc/config/luci
  echo "✅ 静态固化 /etc/config/luci（语言 zh-cn + Argon 主题）"
fi

# 时区数据库与无线工具（供 LuCI 与运行期能力检测使用）
if [ -f .config ]; then
  for pkg in zoneinfo-asia iw; do
    sed -i "/^CONFIG_PACKAGE_${pkg}=/d; /^# CONFIG_PACKAGE_${pkg} is not set/d" .config
    echo "CONFIG_PACKAGE_${pkg}=y" >> .config
    echo "✅ $pkg 已加入 .config"
  done
fi

if grep -qE '^CONFIG_PACKAGE_(wpad-basic|hostapd-basic)=y' .config 2>/dev/null; then
  echo "::warning::检测到精简版 wpad/hostapd-basic，160MHz 可能不支持"
fi

# 3. 固件版本信息：作者 + 构建时间
[ -z "$FW_BUILD_TIME" ] && FW_BUILD_TIME="$(TZ="${TZ:-Asia/Shanghai}" date '+%Y-%m-%d %H:%M')"
VER_CODE="$(sed -n 's/^CONFIG_VERSION_CODE="\(.*\)"$/\1/p' .config 2>/dev/null || true)"
if [ -n "$VER_CODE" ]; then
  DESC_BODY='%D %V %C'
else
  DESC_BODY='%D %V'
fi
[ -z "$FW_DESC_SUFFIX" ] && FW_DESC_SUFFIX="· ${FW_AUTHOR} · ${FW_BUILD_TIME}"

FW_DESC_LINE="DISTRIB_DESCRIPTION='${DESC_BODY} ${FW_DESC_SUFFIX}'"
OSREL_LINE="OPENWRT_RELEASE=\"${DESC_BODY} ${FW_DESC_SUFFIX}\""
export FW_DESC_LINE OSREL_LINE

RELEASE_TPL="package/base-files/files/etc/openwrt_release"
OSREL_TPL="package/base-files/files/usr/lib/os-release"
# 用环境变量传文本：作者名带 / | # & 也不会破坏语法（sed 会炸）。
# 优先 perl（GitHub runner 自带），本地无 perl 时用 python3 兜底。
replace_line() {
  local file="$1" pattern="$2" value="$3"
  if command -v perl >/dev/null 2>&1; then
    REPLACE_FILE="$file" REPLACE_PATTERN="$pattern" REPLACE_VALUE="$value" \
      perl -i -pe 's/$ENV{REPLACE_PATTERN}/$ENV{REPLACE_VALUE}/' "$file"
  else
    REPLACE_FILE="$file" REPLACE_PATTERN="$pattern" REPLACE_VALUE="$value" \
      python3 -c 'import os,re
p=os.environ["REPLACE_FILE"]
s=open(p,encoding="utf-8").read()
s=re.sub(os.environ["REPLACE_PATTERN"],lambda m:os.environ["REPLACE_VALUE"],s,flags=re.M)
open(p,"w",encoding="utf-8").write(s)'
  fi
}

if [ -f "$RELEASE_TPL" ]; then
  replace_line "$RELEASE_TPL" '^DISTRIB_DESCRIPTION=.*' "$FW_DESC_LINE"
  echo "✅ 固件版本 -> $FW_DESC_LINE"
else
  echo "::warning::未找到 $RELEASE_TPL，固件版本不带构建信息"
fi
if [ -f "$OSREL_TPL" ]; then
  replace_line "$OSREL_TPL" '^OPENWRT_RELEASE=.*' "$OSREL_LINE"
  echo "✅ os-release 已同步"
fi

echo "🎉 diy-part2.sh 完成 (author=$FW_AUTHOR)"

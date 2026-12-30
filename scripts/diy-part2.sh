#!/bin/bash
# ================================================================
# diy-part2.sh —— 默认值定制（编译期固化，无开机脚本、无补丁）
#   1) 时区/NTP：固化到 config_generate（编译期 sed，一次性）
#      —— 不再固化 /etc/config/system，以免其非空导致 config_generate
#         提前 exit 0、阻断 board.d/01_leds 生成网口灯 trigger
#   2) 语言：固化 /etc/config/luci（不影响 config_generate）
#   3) WiFi 默认 SSID/国家码：由固化的 mac80211.uc 决定（见 build.yml）
#   4) WiFi LED：由固化的 R10 DTS 决定（见 build.yml）
#   5) 固件版本追加作者与构建时间
#
# 网口灯遵循 OpenWrt 标准机制：首次开机 config_generate 调用
# board.d/01_leds，按 board_name 自动生成 netdev trigger（作者方案）。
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

# 1a. 时区/NTP：编译期固化到 config_generate（首次开机生成 /etc/config/system 时用）
#     关键：不固化 /etc/config/system 本身，否则 config_generate 第14行
#     [ -s network -a -s system ] && exit 0 会提前退出，01_leds 无法生成网口灯。
CFG_GEN="package/base-files/files/bin/config_generate"
if [ -f "$CFG_GEN" ]; then
  sed -i "s/set system\.@system\[-1\]\.timezone='GMT0'/set system.@system[-1].timezone='CST-8'/" "$CFG_GEN"
  sed -i "s/set system\.@system\[-1\]\.zonename='UTC'/set system.@system[-1].zonename='Asia\/Shanghai'/" "$CFG_GEN"
  sed -i "s/set system\.@system\[-1\]\.log_size='128'/set system.@system[-1].log_size='64'/" "$CFG_GEN"
  # NTP：阿里 + 谷歌，去掉 apple/cloudflare/pool
  sed -i "s/add_list system\.ntp\.server='time\.apple\.com'/add_list system.ntp.server='ntp.aliyun.com'/" "$CFG_GEN"
  sed -i "s/add_list system\.ntp\.server='time1\.google\.com'/add_list system.ntp.server='time.google.com'/" "$CFG_GEN"
  sed -i "/add_list system\.ntp\.server='time\.cloudflare\.com'/d; /add_list system\.ntp\.server='pool\.ntp\.org'/d" "$CFG_GEN"
  grep -q "timezone='CST-8'" "$CFG_GEN" || { echo "::error::config_generate 时区固化失败"; exit 1; }
  echo "✅ config_generate 时区 CST-8 / NTP 阿里+谷歌 已固化（编译期，无开机脚本）"
else
  echo "::warning::未找到 $CFG_GEN，跳过时区固化"
fi

# 1b. 语言/主题：固化 /etc/config/luci（不涉及 config_generate 的 exit 条件，安全）
mkdir -p files/etc/config
if [ -f "$GITHUB_WORKSPACE/configs/static/etc/config/luci" ]; then
  cp -f "$GITHUB_WORKSPACE/configs/static/etc/config/luci" files/etc/config/luci
  echo "✅ 静态固化 /etc/config/luci（语言 zh-cn + 默认 MaoFan，多主题可切换）"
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

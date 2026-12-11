#!/bin/bash
# 修复 R10 设备树缺失的 WiFi LED 定义
# 上游 R10 DTS 漏写 LED_WLAN_5G / LED_WLAN_2G（同平台 H10 有），
# 导致面板 WiFi 灯不亮。本脚本在编译前给 R10 的 wifi 芯片节点补上 LED 定义。
# 运行目录：上游源码根目录（在 build_dir 缓存 restore 之后执行）
set -euo pipefail

DTS="target/linux/rtl9617c/dts/rtl9617c-pt1570-r10-4ge.dts"
if [ ! -f "$DTS" ]; then
  echo "::warning::未找到 $DTS，跳过 R10 WiFi LED 补丁"
  exit 0
fi
if grep -q 'LED_WLAN_5G' "$DTS"; then
  echo "R10 WiFi LED 定义已存在，无需补丁"
  exit 0
fi

python3 - "$DTS" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()

led5 = '''\t\tleds {
\t\t\t#address-cells = <1>;
\t\t\t#size-cells = <0>;

\t\t\tled@8 {
\t\t\t\treg = <8>;
\t\t\t\tlabel = "LED_WLAN_5G";
\t\t\t\tactive-low;
\t\t\t};
\t\t};
'''
led2 = '''\t\tleds {
\t\t\t#address-cells = <1>;
\t\t\t#size-cells = <0>;

\t\t\tled@8 {
\t\t\t\treg = <8>;
\t\t\t\tlabel = "LED_WLAN_2G";
\t\t\t\tactive-low;
\t\t\t};
\t\t};
'''

# 在 5G 节点的 nvmem-cell-names 行之后插入 LED（wifi_cal_radio0 是 5G）
a5 = '\t\tnvmem-cell-names = "wifi-calibration";\n'
idx5 = s.find('wifi_cal_radio0')
if idx5 < 0:
    raise SystemExit('未找到 wifi_cal_radio0，补丁中止')
pos5 = s.find(a5, idx5)
if pos5 < 0:
    raise SystemExit('未找到 5G nvmem-cell-names，补丁中止')
pos5 += len(a5)
s = s[:pos5] + led5 + s[pos5:]

# 在 2G 节点的 nvmem-cell-names 行之后插入 LED（wifi_cal_radio1 是 2.4G）
a2 = '\t\tnvmem-cell-names = "wifi-calibration";\n'
idx2 = s.find('wifi_cal_radio1')
if idx2 < 0:
    raise SystemExit('未找到 wifi_cal_radio1，补丁中止')
pos2 = s.find(a2, idx2)
if pos2 < 0:
    raise SystemExit('未找到 2G nvmem-cell-names，补丁中止')
pos2 += len(a2)
s = s[:pos2] + led2 + s[pos2:]

open(p, 'w', encoding='utf-8').write(s)
print('已给 R10 WiFi 芯片节点补充 LED_WLAN_5G / LED_WLAN_2G 定义')
PY

grep -q 'LED_WLAN_5G' "$DTS" && echo "✅ R10 WiFi LED 补丁验证通过"

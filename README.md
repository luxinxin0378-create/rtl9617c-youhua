# RTL9617C 友华光猫固件云编译

基于 [crysister/rtl9617c-immortalwrt](https://github.com/crysister/rtl9617c-immortalwrt)（`master` 分支）源码，用 GitHub Actions 云端编译 **ImmortalWrt（Linux 6.18）** 固件。**不存放源码**，每次从上游拉取；靠缓存工具链和 `dl` 加速。

## 支持的机型

| 机型 | Profile | 网口 | 特性 |
|------|---------|------|------|
| 友华 PT1500-H10 | `youhua_pt1500_h10_2p5g` | 2.5G | 带 FXS 电话口 |
| 友华 PT1500-H01 | `youhua_pt1500_h01_2p5g` | 2.5G | 无电话口精简版 |
| 友华 PT1570-H10-CU | `youhua_pt1570_h10_cu_2p5g` | 2.5G | Wi-Fi 6 硬件加速 |
| 友华 PT1570-H10-CT | `youhua_pt1570_h10_ct_2p5g` | 2.5G | 电信版，单一 Wi-Fi 指示灯 |
| 友华 PT1570-R10 | `youhua_pt1570_r10_4ge` | 4GE | Wi-Fi 6 硬件加速 |

> PT1500 两款固件通用（H10 版多编进电话口驱动）；PT1570 几款网口/指示灯不同，**固件不通用**，请勿刷错。

## 已固化修复（无开机脚本）

- **全部机型**：默认 Wi-Fi SSID 按机型命名（`PT1500-H10_2.4G`/`_5G`、`PT1570-R10_2.4G`、`PT1570-H10-CU_5G` 等），国家码 CN；通过编译期固化 `mac80211.uc` 实现，无开机脚本。
- **面板灯（全部机型）**：遵循 OpenWrt 标准机制——**不固化** `/etc/config/system`，由首次开机的 `config_generate` → `board.d/01_leds` 按 `board_name` 自动生成网口/WAN 灯 netdev trigger。好处是自动跟随上游 LED 映射、加机型零维护。时区/NTP 改为编译期固化进 `config_generate`（CST-8、阿里+谷歌 NTP），既保留中文时区又不妨碍 LED 生成。
- **R10**：另补全 Wi-Fi 5G/2.4G 面板灯设备树定义。
- **H10-CU**：`lan3`/`lan4`（GPHY PHYAD 3/4）掉线/灯不亮问题，采用上游官方驱动修复（commit `53eec620`，对齐 OEM GPHY 初始化：ocp_timeout 0x1f→0xff、补齐 32 条 SRAM patch + 61 条 MCU 电压 patch、OTP 校准顺序调整）。本仓库已移除早期的实验性自定义修复，完全跟随上游官方驱动。

## 内置插件

- **RTL9617C 专属**：PON/ONU 管理、PE 协处理器看板、智能硬件流控 v2（含 VPN 硬件加速、流量镜像、防火墙）
- **代理插件**：`luci-app-ssr-plus`（SSR Plus 最新版 v198.8，来自 [fw876/helloworld](https://github.com/fw876/helloworld) dev 分支）+ `luci-app-openclash` 的 **LuCI 界面已内置**

> **SSR Plus 的代理核心已全部编译进固件**：Xray-core、Mihomo（Clash）、Shadowsocks-Rust（sslocal/ssserver）、ShadowsocksR-libev（ssr-local/ssr-redir/ssr-server）、ChinaDNS-NG、MosDNS、Shadow-TLS、NaiveProxy、Simple-Obfs、v2ray-plugin、3proxy（HTTP 代理）、ipt2socks、microsocks、dns2tcp、v2ray-geoip/geosite。刷机后开箱即用，无需再下载核心（仅 `kcptun-client` 无可用源码包未编入）。OpenClash 仍只装界面，clash 核心需自行下载。
## 主题与自由切换

- 内置 **MaoFan（猫点饭）v1.3.6** 主题与家庭网络仪表盘（`luci-theme-maofan` + `luci-app-maofan` + `maofan-data` + 静态固化 `maofan-stun` + `nlbwmon`），默认主题即为 MaoFan。
- 同时保留 **Argon** 与 **Bootstrap**（含深色/浅色变体）。进入 LuCI **系统 → 系统 → 语言和界面 → Design** 下拉，即可在 MaoFan / Argon / Bootstrap 之间自由切换，无需额外插件或开机脚本；选择结果保存在 `/etc/config/luci`，保留配置升级时不会被重置。


## 怎么编译

1. 打开本仓库 **Actions** → 左侧选 **Build RTL9617C 友华固件**。
2. 点 **Run workflow**：
   - `device`：选 `all` 一次编全部 4 款，或单独选一个机型；
   - `ignore_cache`：默认 `false`（用缓存加速），想强制全量重编选 `true`；
   - `upload_release`：默认 `true`，产物发到 Release。
3. 跑完后到 **Releases** 下载对应机型的固件，或在本次 Actions 页面底部下载 Artifacts。

**Release 版本规则**：每次编译生成一条**独立 Release**（tag 带时间戳，如 `rtl9617c-youhua-pt1500-h10-20261207-1745`）。最新那条标记为**正式版**（醒目、带 Latest 标记），之前的历史版本自动转为**预发布**保留（灰色标记，仍可下载用于回退）。认准没有 "Pre-release" 标签的那条就是最新固件。

另外：每周日 18:00（UTC+8）自动全量编一次；修改 `configs/`、`scripts/` 或 workflow 也会触发。

## 缓存机制（为什么这样更快）

- **工具链缓存**：`staging_dir/host*` 和 `staging_dir/tool*`，按「源码+分支+commit」做 key，首次编译后存缓存，后续命中直接跳过工具链（省 20–40 分钟）。
- **ccache**：缓存 C/C++ 编译中间产物。
- **dl 缓存**：缓存下载的源码包，避免重复下载。
- **matrix 并行**：4 个机型同时编，总时长接近单个机型。

命中缓存后单次编译约 10–20 分钟，首次全量约 1 小时。

## 目录结构

```
.github/workflows/build.yml   # 主编译流程（matrix 4 机型 + 缓存 + Release）
scripts/prepare-config.sh      # 拼接 .config，只保留一个机型 profile
scripts/defconfig.sh           # defconfig 并校验机型唯一
scripts/diy-part2.sh           # 时区/5G WiFi/版本标记定制
configs/common.config          # 通用配置
configs/<profile>.config       # 各机型配置
```

## 刷机提醒

- 第三方固件有变砖风险，刷机前**务必备份原厂 mtd 分区**。
- 可配合 [rtl9617c-uboot](https://github.com/lyq1996/rtl9617c-uboot)（带 Web 恢复页）和 [rtl9617c-factory](https://github.com/lyq1996/rtl9617c-factory)（生成 Factory 镜像）救砖。
- 确认好自己的硬件版本再刷，H10-CU（2.5G）与 R10（4GE）固件不通用。

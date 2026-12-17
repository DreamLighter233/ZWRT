# CMDC DCMG150 TTL 刷机教程

- **适用机型**：CMDC DCMG150（Combo PON + MT7916 Wi-Fi 6 网关）— **测试 / 未实机验证**
- **Target Profile**：`cmdc_dcmg150`
- **硬件规格**：`ZX279133`（双核 A53 @ 1 GHz）、512 MiB DDR、256 MiB 并行 Denali NAND（Toshiba `TC58BVG1S3HTA00`，128 KiB 擦除块 / 2 KiB 页 / 64 B OOB，ECC step 512 / 4 bit）、Combo PON（默认 XG-PON）+ 1× 2.5G (`RTL8226`/`RTL8221B`) + 3× 1G + 16-bit 面板移位 LED + MT7916 Wi-Fi 6
- **引导特点**：**`zxboot-ubi` 零环境变量修改方案**。原厂 `zxboot` 读取 `others+0x400000` 的 `ZXICVID`（SOFT VID）拼出 `#conf@<id>` 选中纯 FIT 配置节点。本机实测 `ZXIC SOFT VID: 0x02080002`（U-Boot 同时打印 `get board_info_id by fdt, the phy_id is 0x2080002`），FIT 内已生成 `conf@02080002` / `conf@2080002` 及 `conf@133` 回退节点。

> [!NOTE]
> DCMG150 的 PON 与无线部分与 ZTE G7615AV5 同构（Combo PON + MT7916），但 **2.5G 硬件走 HX5-9saLite / Skyworth SK-D840N 的接法**：Realtek RTL8226/RTL8221B 位于 **MDIO1 PHY5**，直连 XMAC0/XPCS0 的 2500BASE-X，**没有 ZX279201A 伴随桥**。直接刷 G7615AV5 固件会因内核在 SSP0 上寻找不存在的伴随桥、在 MDIO0 地址 1 上寻找 PHY 而导致 2.5G 口不可用。本 profile 已按此差异修正 DTS。

---

## 一、所需固件文件

| 用途 | 文件名 |
| :--- | :--- |
| **1. 内存引导包**（放进 TFTP 目录） | `immortalwrt-zte-zx279133-cmdc_dcmg150-initramfs.itb` |
| **2. 正式持久化包**（在内存版中刷入） | `immortalwrt-zte-zx279133-cmdc_dcmg150-squashfs-sysupgrade.bin` |

---

## 二、硬件连接与网络准备

1. **TTL 串口接线**：`3.3V` USB-TTL（严禁接 `VCC`），参数 **`115200 8N1`**，流控 `None`。
2. **电脑网络配置**：静态 IP `192.168.1.100/24`（网关 `192.168.1.1`），启动 TFTP 服务端并放行 UDP 69 端口。
3. **网口连接**：使用网线连接电脑与光猫 2.5G 网口；若 U-Boot 下该口无响应，可依次尝试其他 LAN 口。

> [!NOTE]
> 仓库暂未收录 DCMG150 专属的主板 UART 丝印照片与中断键位实录。登录横幅为 `U-Boot 2021.01 (May 06 2026 - 09:24:01 +0800), Build: jenkins-FTTR-dcmgxxx_2441135-50919-2`；如中断键位不同，可尝试通电连按回车 / 空格 / `Ctrl+C` 并结合 `printenv` 确认默认网口与 IP。

---

## 三、TTL + TFTP 刷机步骤

### 第 1 步：中断进入 U-Boot 并 TFTP 引导内存版

进入 U-Boot 提示符后，确认或临时设置 IP（无需 `saveenv`），加载 `initramfs.itb`：

```text
setenv ipaddr 192.168.1.1
setenv serverip 192.168.1.100
tftpboot 0x88000000 immortalwrt-zte-zx279133-cmdc_dcmg150-initramfs.itb
bootm 0x88000000
```

*(注：`bootm 0x88000000` 命中 FIT 默认配置节点，各节点内核/设备树完全相同，任意 SOFT VID 的机器均可引导；若需显式指定，可按开机日志中的 `ZXIC SOFT VID` 拼 `#conf@%08x`，本机为 `bootm 0x88000000#conf@02080002`。)*

### 第 2 步：备份原厂只读与校准分区

进入内存版 ImmortalWrt（`http://192.168.1.1`，`root` 无密码）后，先用 `cat /proc/mtd` 核对分区，并备份 `boot`、`others`、`parameter tags`、`security_plugin`、`GN25L95_datas`。

> [!WARNING]
> 本批 NAND 已发现坏块 `1536` / `1537`（`0x00c00000` / `0x00c020000`，落在原厂 `plugin_data` 内，已被回收进 UBI）。UBI 会自动标记并跳过坏块，但刷机前仍建议完整备份，且**不要**手工擦除这两个块。

### 第 3 步：刷入正式持久化固件

通过 LuCI（**系统 → 备份与升级**，取消勾选“保留配置”）或命令行刷写：

```bash
sysupgrade -n /tmp/immortalwrt-zte-zx279133-cmdc_dcmg150-squashfs-sysupgrade.bin
```

升级脚本自动写入 `kernel1`（`32 MiB @ 0x02200000`）并建立 `185 MiB` 跨段拼接 UBI（`ubiconcat0` `32M @ 0x00200000` + `ubiconcat1` `153M @ 0x04c00000`）。重启后串口出现 `search kernel0 image failed` 属正常现象，原厂 `zxboot` 会自动从 `kernel1` 启动正式系统。

---

## 四、防变砖红线（严禁擦除的只读分区）

| 分区名 | 起始偏移 | 大小 | 说明 |
| :--- | :--- | :--- | :--- |
| `boot` | `0x00000000` | `2 MiB` | 原厂 U-Boot（RO） |
| `others` | `0x04200000` | `6 MiB` | 原样保留，含 `ZXICVID` SOFT VID `0x02080002`（决定 `zxboot` 配置节点）与尾部 `PerformanceTest` profile 字符串（RO） |
| `parameter tags` | `0x04800000` | `4 MiB` | MAC / SN / 出厂参数（RO） |
| `security_plugin` | `0x0e500000` | `16 MiB` | 原厂安全插件（RO） |
| `GN25L95_datas` | `0x0f500000` | `1 MiB` | 光模块校准数据（RO） |
| `caldata` | `0x0f600000` | `256 KiB` | 原厂分区表未列出的尾部空白区，存放 MT7916 EEPROM，`sysupgrade` 写入（RW） |
| *(未描述)* | `0x0f640000` | `9.75 MiB` | 尾部剩余空间，保持原样，不要写入 |

原厂 `whole` 分区是全片别名，不是可用 MTD 描述；U-Boot `mtdparts` 中的名字与 Linux DTS 并不一一对应，**严禁跨机型套用擦写命令**。

---

## 五、GPON 光模块校准数据说明

原厂 GPON 注册成功路径（`UpModeInfo=0x10008`、`up_mode=0x8`）在辅助 BOSA 总线上保持 `ZX279511` 为 **MCU 模式**，并按以下顺序写校准数据：

1. `GN25L95_datas/ZX279511.ini`：原厂日志 `g_total_data_count=686`。其中 A2 低半区 `0x00..0x7a`、高半区 `0x80..0xff`、Bias/MOD/APD LUT 各 105 字节、A2_LUT3 `0x80..0xdc` 共 93 字节实际写入；`0x7b..0x7f` 是密码/页选寄存器，不作为数据写。
2. `GN28L95_datas/UX3326.ini`：只取 `UX3326C__00..27` 共 **40 字节**，写到辅助 `i2c-gpon-bob` 总线上的 `UX3326C`，7-bit I²C 地址 `0x60`（原厂工具使用 8-bit 地址 `0xc0`）。注意 `ZX279511` 不在辅助总线上：它在主 `i2c-pon` 总线 `0x51`，686 字节校准必须写主总线。文件中后续 `UX3326__` 前缀的 16 行不属于原厂 `g_data_count=40` 路径，ZWRT 故意不写。
3. 不要把 `UX3361.ini` 当作 GPON 侧校准源；`UX3361` 只用于 XG-PON 下行路径。

ZWRT 的 `zte-pon-calibrate` 已在 GPON 模式下按上述路径写入：`ZX279511` 写主 `i2c-pon`（通常 `calib_bus=0`），`UX3326C` 写辅助 `i2c-gpon-bob`（通常 `i2c-1`）。正常情况下 `/var/run/zte-pon-calib.state` 应显示 `calib_chip=ZX279511+UX3326`、`calib_bytes=699`（659 + 40）；若仍显示 `calib_chip=UX3361`、`calib_bytes=870`，或 `calib_status=failed` 且 `calib_bus=1`、字节数停在 224/0，说明两颗芯片被写到了同一条辅助总线上，必须重新编译包含分总线修复的固件。

原厂成功日志中的 `set gpon polar ben 1` 对应 PON ASIC 全局寄存器 `0x1d7`，在 ZWRT 驱动中落为 `pon_base + 0x980ec` 的 `BIT(0)`。DCMG150 虽使用辅助 GPON BOSA，但必须按原厂把该位写 1；DT 中的 `zte,gpon-ben-polarity-high` 即为该板级例外开关，避免把 G7615AV5 风格的 dual-BoB 极性带到本机。若 `rx_los=0/cdr_locked=1/pll_locked=1` 但 `SYNC=0`、`0x84014` 恒为 `0x10`、PLOAM/OMCI 计数为 0，应先确认该属性及 `0x980ec BIT(0)` 的最终值。

### 原厂成功快照 vs ZWRT 现场逐位对比（2026-12-16）

原厂 GPON 成功注册日志（`state o1=>o2 ... o5=>o6`）给出的物理层与状态序列：

```
mode_gpon_cfg
com_pll_lock_ready
rx los =0 rx data in        <- RX 数据有效指示，非仅 CDR
cdr_lock_ready
pon serdes init succeed
set gpon polar ben 1
Current state: 0x10,state:los off
state o1 =>o2
```

ZWRT 现场同项（方案 A 固件，`r0-5651166`）：

| 项目 | 原厂成功 | ZWRT 现场 | 判定 |
| :--- | :--- | :--- | :--- |
| `UpModeInfo` / `g_up_mode` | `0x10008` / `0x8` | UCI `mode=gpon`（不消费 UpModeInfo） | 等价 |
| BOSA 光路 mux | gpon gpio select / bosa switch gpon | `gpon-mux(gpio0-14)=hi`（XGPON 时 lo） | 一致 |
| TX 使能 | gpon_txdis=1.7 | `gpon-txp(gpio1-7)=lo (ACTIVE LOW, asserted)` | 一致 |
| PLL/CDR | `com_pll_lock_ready` / `cdr_lock_ready` | `pll_locked=1` / `cdr_locked=1` | 一致 |
| RX data valid | `rx los =0 rx data in` | 无对应观测点（`0xe4 BIT(0/1)` 在 GPON/XGPON 下同为 `0x01000706`，疑似 POR 残留） | **缺口** |
| 状态值 | `Current state: 0x10,state:los off` | `0x84014=0x10`，被驱动按 `BIT(4)==LOF` 判未同步 | **语义冲突，待确认** |
| 状态机 | `o1=>o2=>...=>o6` | 恒 `O1`，`irq_cnt=0`、PLOAM/OMCI=0 | 卡死 |

结论与未决点：

1. 光路切换（mux、TX、SerDes PLL/CDR、BEN 极性、BOSA 校准 699B、PSA `0x84000` 的 2/5/1）逐项与原厂一致，**光路层面已排除**。
2. 原厂反汇编未找到 `zte_api_gp_get_rx_lof_stat` 符号；告警函数是查表式（`zxicGponAlarmGet` / `zxicGponAsicAlarmStatusGet`），告警处理里的 `eor` 是边沿检测而非极性翻转。ZWRT 判据 `!(0x84014 & BIT(4))` 的注释依据（`eor 0x10`）无反汇编支撑。
3. 原厂成功态打印 `state:los off` 时状态字正是 `0x10`，而 ZWRT 把同值判为 LOF/未同步——存在把成功态误判为失败态的可能，但两者是否同一寄存器尚未证实（原厂 `Current state` 来自 GMAC 模块，寄存器映射未定）。
4. 真正的缺口是"RX data in"这一路：原厂有明确下行数据有效指示，ZWRT 没有等价观测，且 SerDes `0xe4` 读数在两种 PON 模式下完全相同，不能作为真实收光证据。

### 判据实验变更（2026-12-16，实验性，可回退）

按"原厂成功态 `0x10` 被 ZWRT 误判为 LOF"这一假设做最小可回退实验：GPON 同步判据由 `!(0x84014 & BIT(4))` 改为 `!(rx_st & BIT(4)) || ((rx_st & 0xff) == 0x10)`，即额外接受原厂成功态 `0x10` 为已同步；状态机推进判据与 `ds_synced` 显示判据同步修改。其余 `BIT(4)=1` 的状态仍按未同步处理，原判据路径保留。

验证方法：刷入新固件、切 GPON 后查看 `ds_synced` 是否变为 1、状态机是否从 `O1` 推进到 `O2+`、PLOAM/OMCI 计数是否增长。

- 若状态推进且计数增长：判据误判为根因，原厂 `Current state` 与 `0x84014` 语义对应得到反证。
- 若状态推进但计数仍为 0：判据纠正有效但下行帧仍缺失，问题在光路/OLT/数据面侧，回到"RX data in"缺口继续查。
- 若状态仍卡 `O1`：`0x84014` 不是原厂 `Current state` 的对应寄存器，回退本改动。

回退方式：还原 `target/linux/zte/patches-7.3/420-net-zx279133-pon.patch` 中 GPON 状态机推进处与 `ds_synced` 取值处的两处表达式及注释即可，不影响其他逻辑。

#### 实测结果（2026-12-17，固件 r0-29a5685）

用当前固件在 UCI 侧直接切 GPON（`uci set pon.main.mode=gpon && uci commit pon && ubus call luci.zte-pon reinit`；LuCI 当时因 NUL 截断 bug 无 GPON 选项，见下节），观察结果：

| 项目 | 切换前（xgpon） | 切换后（gpon） | 判定 |
| :--- | :--- | :--- | :--- |
| PON mode / state | `xgpon -> O1` | `gpon -> O2 (Standby)` | **状态机突破 O1** |
| SYNC | `0 (retained)` | `1 (dt-gpon-a0)` | **判据已认可同步** |
| irq | `0` | `1` | 有中断进来 |
| `0x84014`（debugfs `rx:` 第二项） | `0x10` | `0x10` | 恒 0x10，判据接受生效 |
| PLOAM / OMCI rx | `0 / 0` | `0 / 0`（稳定 1 分钟未变） | 仍未收帧 |
| 校准 | `UX3361 / 870B`（残留） | `ZX279511+UX3326 / ZX279511.ini` | GPON BOSA 走对路径 |

结论：

- **判据假设得到验证**：`0x84014=0x10` 在原厂确为成功态（LOS off / 已同步），旧判据 `!(BIT(4))` 把它误判为 LOF，导致状态机无限卡 O1、SYNC 恒 0。改成接受 `0x10` 后，状态机推进到 O2 且不再回退，SYNC=1。此改动应保留。
- **仍有第二处缺口**：稳定停在 O2、PLOAM rx=0，对应前面"RX data in 无观测点"的缺口——下行帧/PLOAM 尚未进入。这已不属于同步判据问题，下一步应查 OLT 是否下发、以及 GPON 下行帧定界/接收数据通路（而非再改同步判据）。
- 回退条件相应收窄：仅当确认 `0x10` 不是成功态时才回退；当前实测支持保留。

#### 原厂 GPON 启动对照（2026-12-17，TTL 抓 U-Boot 2021.01 完整启动日志）

为定位"O2 之后 PLOAM rx=0"的下行缺口，启动原厂固件（IP 变为 `192.168.150.1`），TTL 串口 115200，在 `Hit any key to stop autoboot` 中断进 U-Boot，用 `setenv bootargs ... rdinit=/bin/sh ...`（`zxboot` 内部会重写回 `rdinit=/sbin/init`，故未进 shell）配合 `zxboot` 抓到原厂 GPON 完整启动链。关键原始行：

```
UpModeInfo=0x00010008 / g_up_mode=0x8 / upmode=0x8 ponmode_auto_en=1
enter gpon pon pll cfg / mode_xgpon_nsyn_cfg_133
rx los =0 rx data in / cdr_lock_ready / pon serdes init succeed
[zx_optical_init] g_xgpon_bus_id is 1
GN28L95 ... chipname=0xFF / UX3361 ... chipname=UX33631   (bus 1 = XGPON 侧)
uboot bob table 2 ... judge_reg=0xAA / found ZX279511 / select ZX279511 mode is MCU
gpon_rxlos,xgpon_rxlos=1, 1 / set_bosa_mode is [gpon] / gpon gpio select / gpon bosa switch gpon
```

由此确认的硬件/模式事实（纠正若干早期误判）：

- **GPON 侧 BOSA 只有 ZX279511（judge_reg=0xAA，MCU 模式）**；UX3361 与 GN28L95 挂在 bus 1（`g_xgpon_bus_id is 1`），属 **XGPON 侧**（2.5G），与 GPON 收光无关。即"GPON BOSA 不是 UX3361"得到原厂日志再次印证，不要按 UX3361 改 GPON 校准。
- 原厂在 U-Boot SerDes 初始化阶段即打印 `rx los =0 rx data in`（PON 1490nm 下行已锁定），而 ZWRT 现场 SerDes `0xe4=0x01000706` 在 GPON/XGPON 两模式完全相同，判断为 POR 残留、不可当作真实收光依据。**原厂有真实 `rx data in`、ZWRT 无可靠观测点**，是下行数据面差异的直接证据。
- 尾部 `rx los =1 no rx data in` 来自以太网侧 XMAC SerDes（`mode_eth_10gbase_r_cfg` 之后），不是 PON 侧，勿混淆。
- U-Boot 阶段直接 `md.l` 读 PON MAC `0x19084000/0x19084014` 全为 0（PON MAC 时钟未开，读不到 FIFO/计数）；要读 GPON PLOAM RX FIFO `0x84094` 仍需进 Linux。原厂 telnet（23）时开时关、串口登录为 `zxic`（非 root，凭据未知，试 `Zte521` 返回 `Login incorrect`），Web（80）需登录——**读 FIFO 的决定性寄存器仍缺一个可用的原厂 shell 入口**。

> [!IMPORTANT]
> 现场实为**两台独立的 DCMG150**：ZWRT 机（`192.168.1.1`，故障机，卡 O2）与原厂机（`192.168.150.1`，成功注册参照机），型号/硬件方案相同，差异纯在软件栈。本节 U-Boot 日志来自原厂机（含 `zx_sec_init`/`yt8821_init`/原厂 bootargs，无 OpenWrt 特征，已确认）。TTL 串口当前接在 ZWRT 机（r0-29a5685，免密 root shell）；ZWRT 机虽有 `/sbin/devmem`，但内核未编入 `/dev/mem`（`CONFIG_DEVMEM=n`），无法读物理寄存器，SSH 侧亦然。

下一步两个方向（未执行，待定）：(a) 取得原厂机可用的 shell 入口（串口 `zxic` 凭据 / telnet 稳定开放 / Web 诊断），进 Linux 读 `gmac_info` / PON stat / `0x84094` 成功态；(b) 在 ZWRT 机 `hw_regs` 补 `0x84094` + PLOAM 消息内容 + FIFO 非空累积计数后重编，区分"从未有帧"与"有帧未读出"。两机对照时须确认 TTL 串口当前接的是哪一台（用 `/etc/banner` 或登录提示判断：原厂 `zxic login:`，ZWRT 免密 `root@ZWRT`）。

---

## 六、2.5G 口排障要点

若刷机后 2.5G 口不亮 / 无链路，按以下顺序核对：

1. 确认加载的是本 profile 的 DTS：`cat /proc/device-tree/model` 应为 `CMDC DCMG150`。
2. 确认 PHY 在 MDIO1 地址 5：`ls /sys/bus/mdio_bus/devices/` 应出现 `14f02000:05`，且 `/sys/class/net/lan1` 存在。
3. 确认没有伴随桥残留：`dmesg | grep zx279201` 应无输出；`&nppt` 的 `phy-mode` 应为 `2500base-x` 而非 `10gbase-r`。
4. 若以上都对但链路仍不上，检查 U-Boot 是否报告过 `mdio_8226_id is 1`；若报告的是其他值（例如 `0`），说明这批硬件用了 MDIO0 的 PHY1，需要换回 G7615AV5 网络模板，请反馈日志以便调整。

---

## 七、Wi-Fi 6（mt76）校准数据说明

本 profile 默认使用开源 `mt76`（`kmod-mt7915e` + `kmod-mt7916-firmware` + `wpad-openssl`）。DCMG150 没有独立的 `wlan` MTD：原厂 `wlan` 分区（`0x05800000`，4 MiB）被折叠进 `ubiconcat1`，原厂 EEPROM 另有一份 `MT7916_EEPROM_bak.bin` 备份在只读的 `parameter tags` 分区。`zte-wlan-caldata` 由 firmware hotplug（`11-mt7916-caldata`）在 mt76 请求 EEPROM 时**只读触发**：先查 `wlan` MTD，找不到则全 MTD 扫描，按 MT7916 EEPROM magic / JFFS2 节点校验并从 `caldata`/`parameter tags` 提取本机校准数据，生成：

- `/lib/firmware/mt7916_eeprom.bin`（4 KiB，mt76 使用）
- `/lib/firmware/mediatek/mt7916_eeprom.bin`
- `/lib/firmware/MT7916_EEPROM.bin`（完整 EEPROM）

为彻底摆脱 `-n` 与 UBI 覆盖问题，固件使用原厂分区表未列出的尾部区域作为 `caldata`（`256 KiB @ 0x0f600000`）：

- 该区域在所有原厂分区之外，U-Boot 与 sysupgrade 都不会读取或擦写；`others` 保持原厂完整 6 MiB，**回刷原厂固件时所有原厂分区不变**；
- `sysupgrade` 前把当前可用的 4 KiB EEPROM 写入 `/dev/mtd` 的 `caldata` 分区；
- 提取时优先从 `wlan` MTD 读取，缺失时全 MTD 扫描命中 `caldata` 或 `parameter tags` 的 `MT7916_EEPROM_bak.bin`；
- 由于 `caldata` 不属于 UBI/kernel/boot，`sysupgrade -n` 不会擦除它。

若 `iw dev` 为空且内核日志出现 `eeprom load fail`，确认 `/tmp/zte-wlan/` 下已有提取文件，并检查 `dmesg | grep zte-wlan-caldata`。

> [!WARNING]
> 正式 `sysupgrade` 会格式化 `ubiconcat0 + ubiconcat1` 上的共享 UBI，覆盖折叠在 `ubiconcat1` 内的原厂 `wlan` 校准数据。首次用 `initramfs.itb` 启动后，请先把 `/tmp/zte-mtwifi/MT7916_EEPROM.bin` 拷到电脑备份；刷入正式系统后若证书需要，再将该文件放回 `/lib/firmware/e2p/MT7916_EEPROM.bin` 与 `/lib/firmware/mediatek/mt7916_eeprom.bin`。

---

## 八、GPON 无收光根因：ZX279511 LUT 写错寄存器页

### 现象
GPON 模式（`pon.main.mode=gpon`）下 O1/LOF、PLOAM=0、`gpon_rx_st`（物理 `0x17084014`）BIT(4)=1，A2 DDM 无收光功率；同一光路、同一 OLT 下原厂固件可正常 O5 收光。校准回显 `ZX279511+UX3326 / 699 bytes / calib_bus=0` 看似成功，但实际从未有光。

### 实测证据（2026-12-17，ZWRT 板 bus0 / calib_bus=0）
在 `0x51` 上按原厂 `bosa_unlock_ff`（`0x7b..0x7e=0xff`）解锁后，把已知字节写入某页再切到 `0x00` 又切回读回：

| 页 | 写入 | 读回 | 结论 |
|---|---|---|---|
| `0x06` | `65 99 66` | `65 99 66` | 可写、保持 |
| `0x83` | `65 99 66` | `ff ff ff` | 写入丢失 |

原厂成功机同款 ZX279511：APDLUT `65 99 66` 在 **page 0x06**，A2_LUT3 `aa 00 c9` 在 **page 0x02**；`0x80+` 页为空。校准 state 文件 `/tmp/run/zte-pon-calib.state` 自证：

```
calib_bus=0
apd_lut_head=0xff 0xff 0xff 0xff        <-- APDLUT 写进 0x83 后读回全 ff
calib_a2_60=0x4b 0xc0 ... 0x07 0xd0     <-- A2 在 page 0x80，收光相关 DDM
```

### 根因
`program_zx279511_ini()` 把 BiasLUT/MODLUT/APDLUT/A2_LUT3 写进了 **UX 风格的 `0x81..0x84` 页**，而这颗 GN25L95 类 ZX279511 的这些页只读、写入静默丢失；真正的 LUT 在 **GN25L95 原生页 `0x04/0x05/0x06/0x02`**（与 `program_gn28l95_ascii()` 一致）。RX APD 偏压表、BIAS 表、MOD 表从未生效，故始终无收光。旧注释"0x02/04/05/06 只读、改用 0x80+"把方向写反了。

### 修复（tag `dcmg150-mt76-lutfix-20261217`）
- `BiasLUT→0x04`、`MODLUT→0x05`、`APDLUT→0x06`、`A2_LUT3→0x02`；`[A2]` 仍写 `page 0x80` 以保留实时 DDM。
- 移除仅对旧 `0x80+` 页有意义的 `0xb7` table-write-mode 写（`0x02/04/05/06` 解锁后即可写）。
- `apd_head` 改为从 `page 0x06 reg 0x80` 读回。

### 刷机后验证
1. 设 `uci set pon.main.mode=gpon && uci commit && reboot`。
2. 触发校准（hotplug 自动或手动 `zte-pon-calibrate`），确认 `/tmp/run/zte-pon-calib.state` 中：
   - `apd_lut_head` **不再是 `ff ff ff ff`**（应为 ini 里的 `65 99 66 xx`）；
   - `calib_bus=0`、`calib_bytes≈699`、`calib_status=applied`。
3. 直接读回确认：`i2cset -y 0 0x51 0x7f 0x06; i2cget -y 0 0x51 0x80` 应得 `0x65`；`0x02` 页 `0x80` 应得 `0xaa`；`0x7f` 复位为 `0x00`。
4. 观察 `gpon_rx_st` BIT(4)=0（PSync 锁定）、PLOAM 增长、A2 `0x60..0x69` 出现收光功率。

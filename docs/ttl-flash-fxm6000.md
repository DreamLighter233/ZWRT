# 中国移动 FXM6000（繁星 FTTR Wi-Fi 6 主网关）TFTP 纯内存启动测试说明【首阶段 / 仅测试】

- **适用机型**：中国移动 FXM6000（繁星智算 FTTR Wi-Fi 6 主网关，`ZX279133`，`256 MiB` 并行 Denali NAND）
- **Target Profile**：`cmcc_fxm6000`
- **当前阶段**：**仅内存启动（RAM-only）** — 只产出 `initramfs.itb`，**不产出 `sysupgrade.bin`，不会也不能写入闪存**
- **已确认硬件事实**（来自原厂 U-Boot `V6F4.AA1.02` 的 `printenv` / `mtd list`）：
  - SoC：`ZTE ZXIC ZX279133`（双核 Cortex-A53），串口 `ttyAMA0 @ 115200 8N1`
  - 内存：`512 MiB` DDR（平台默认内存节点 `0x80000000..0xa0000000`）
  - 闪存：`256 MiB` **并行 NAND**（`nand@01000000`，`denali-nand-dt`，擦除块 `128 KiB`、页 `2 KiB`、OOB `64 B`、ECC `4 bit / 512 B`、可用 OOB `30 B`）
  - 引导：原厂 `bootcmd=zxboot`；`bootargs` 携带 `0x200000 0x0 0x83 0x83` 与 `UpModeInfo=0x00000040`
- **已确认硬件**（原厂备份 DTB/内核/`kmodule`、OEM 脚本与运行中 RAM 镜像实测）：
  - 1× 2.5G **Motorcomm YT8821C**（C45 PHY ID `0x4f51ea10`，`bdinfo` `outerphy_desc_name="phy_YT8821"`、`user_outerphy_desc=<5 5>`，实机经 MDIO1 地址 5 读回 `0x4f51/0xea10`）：挂在 **`MDIO1`**（`0x14f02000`，引脚 `p2-0`/`p2-1`）地址 `5`，复位脚 **`gpio1.6`**（`p1-7`，低有效），经 `ZX279201` 伴随桥（`SSP0 CS0` + XMAC0 10GBASE-R 回传 + XMAC3 2500BASE-X）接到 `lan1`
  - 3× 1G 内置 GE PHY（`MDIO0` `0xb..0xd` → `lan2..lan4`）
  - 双 USB xHCI（`&usb2` / `&usb3`）
  - `MT7916` DBDC Wi-Fi 6（`PCIe0/1` + `32 MiB` WOE `@ 0x93000000`，`kmod-mt7915e` + `zte-wlan-caldata`）
  - 上行 `XG-PON` BOSA 位于 `I2C0` 默认引脚（`gpio0.7` SCL / `gpio0.8` SDA）
  - **FTTR 下行 mini-OLT**：`ZX279201` 伴随桥 + `UX3326` BoB（I2C `p0-8`/`p0-9`，以 `i2c-gpio` 实现；`UX3326` 复位为 `ZX279201` GPIO6 低有效；`&nppt` 声明 `zte,companion-miniolt` / `zte,companion-fttr` 暴露 `fttr0`，板级包含 `zte-fttrd` / `zte-meshd`）
  - 已启用内核 `CONFIG_MOTORCOMM_PHY=y`（驱动 YT8821C）
  - **前面板 LED**：13 路独立低有效 GPIO LED（非 G7615AV5 的 16 位移位寄存器）：`power=gpio1.4`、`pon=gpio3.15`、`los=gpio2.2`、`net=gpio1.12`、`wlan=gpio4.1`、`wps=gpio1.0`（`p1-1`，已从 `SSP0` 释放）、`usb=gpio2.6`（`usbport` 触发）、`phone=gpio1.5`、`fttr=gpio1.11`、`lan1..lan4=gpio4.2..gpio4.5`（OEM `led_lan0..3`，`led-id 0..3` → 逻辑 LAN1..LAN4）
  - **前面板按键**：3 路低有效 GPIO 按键（原厂 `zxic,gpio-keys`，ZWRT 改用标准 `gpio-keys`）：`reset=gpio0.0`（`KEY_RESTART`）、`wps=gpio1.7`（`KEY_WPS_BUTTON`）、`ledctl=gpio2.3`（原厂 code `0x80`/`KEY_STOP`）
- **明确未描述（未采集，不做猜测）**：`BOSA txp-gpios` 与 `pad-cfg`、VoIP SLIC

---

## 一、原厂分区表（DTS 已 1:1 映射，全部只读）

原厂 U-Boot `mtdparts` / `mtd list` 实测（`nand0`，`128 KiB` 擦除块）：

| # | 分区名 | 起始偏移 | 大小 | 结束偏移 | 说明 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 0 | `boot` | `0x00000000` | `2 MiB` | `0x00200000` | 原厂引导相关保留，**RO** |
| 1 | `kernel0` | `0x00200000` | `32 MiB` | `0x02200000` | 当前 `zxboot` 活动槽（`0x200000 0x0`），**RO** |
| 2 | `kernel1` | `0x02200000` | `32 MiB` | `0x04200000` | 备用槽，**RO** |
| 3 | `others` | `0x04200000` | `6 MiB` | `0x04800000` | 原厂元数据（`UpModeInfo` / `BootImageNum` 等），**RO** |
| 4 | `parameter tags` | `0x04800000` | `4 MiB` | `0x04c00000` | `TAGH0201` 出厂 MAC/SN + BOSA 校准，**RO** |
| 5 | `usercfg` | `0x04c00000` | `8 MiB` | `0x05400000` | 原厂用户配置 / 备份校准，**RO** |
| 6 | `middleware` | `0x05400000` | `4 MiB` | `0x05800000` | 原厂中间件，**RO** |
| 7 | `wlan` | `0x05800000` | `4 MiB` | `0x05c00000` | 无线校准数据，**RO** |
| 8 | `phoneapp0` | `0x05c00000` | `2 MiB` | `0x05e00000` | 原厂语音应用，**RO** |
| 9 | `phoneapp1` | `0x05e00000` | `2 MiB` | `0x06000000` | 原厂语音应用，**RO** |
| 10 | `osgi0` | `0x06000000` | `45 MiB` | `0x08d00000` | 原厂插件区，**RO** |
| 11 | `osgi1` | `0x08d00000` | `45 MiB` | `0x0ba00000` | 原厂插件区，**RO** |
| 12 | `plugin_data` | `0x0ba00000` | `59.375 MiB` (`0x3b60000`) | `0x0f560000` | 原厂插件数据，**RO** |
| 13 | `GN25L95_datas` | `0x0f560000` | `640 KiB` (`0xa0000`) | `0x0f600000` | BOSA 光校准（JFFS2 批次数据），**RO** |
| — | *(未分配)* | `0x0f600000` | `10 MiB` | `0x10000000` | 不在原厂 `mtdparts` 中，DTS 不声明、不触碰 |

> [!CAUTION]
> **禁止写入闪存**：本阶段镜像**没有**任何持久化写入路径，并且做了三层保护：
> 1. `cmcc_fxm6000.mk` 中 `IMAGES :=` / `ARTIFACTS :=`，只生成 `initramfs.itb`，**不存在 `sysupgrade.bin`**；
> 2. DTS 中全部 14 个分区均标注 `read-only;`；
> 3. `&nand` 控制器节点本身标注 `read-only;`（配合 `zx279133.dtsi` 继承的 `bbt-use-ram;`），Denali 驱动进入只读模式：直接拒绝一切编程/擦除 op（`-EROFS`），不写 flash BBT。
>
> **仍然请勿手动执行 `mtd erase` / `nand write` / `ubiformat` / `sysupgrade` 等任何写命令。**

---

## 二、编译（在 Linux 环境或 GitHub Actions 中执行）

```bash
cat > .config <<'EOF'
CONFIG_TARGET_zte=y
CONFIG_TARGET_zte_zx279133=y
CONFIG_TARGET_zte_zx279133_DEVICE_cmcc_fxm6000=y
EOF
make defconfig
make -j$(nproc)
```

产物位于 `bin/targets/zte/zx279133/`，本 Profile 只应出现：

- `immortalwrt-zte-zx279133-cmcc_fxm6000-initramfs.itb`（前缀以覆盖层 `VERSION_DIST` 为准）

**不应出现** `*-squashfs-sysupgrade.bin`（若出现说明 `IMAGES :=` 被改坏，请勿使用该包）。

---

## 三、TFTP 纯内存启动步骤（不写闪存、不保存环境变量）

1. **接线**：`3.3V` USB-TTL 仅接 `TX` / `RX` / `GND`（**严禁接 VCC**），串口 `115200 8N1`，流控 `None`。
2. **TFTP 服务端**：电脑网口直连光猫 LAN 口，电脑静态 IP `192.168.1.100/24`（与原厂 `serverip` 一致），放行 UDP 69，将 `initramfs.itb` 放入 TFTP 根目录。
3. **上电打断**：串口终端上电瞬间连敲回车 / 空格 / `Ctrl+C`（原厂 `bootdelay=1`），进入 U-Boot 命令行。
4. **零写入引导**（**严禁执行 `saveenv`**）：

```text
setenv ipaddr 192.168.1.1
setenv serverip 192.168.1.100
setenv initrd_high 0x8f800000
ping 192.168.1.100
tftpboot 0x88000000 immortalwrt-zte-zx279133-cmcc_fxm6000-initramfs.itb
bootm 0x88000000#config-1
```

- `initrd_high=0x8f800000` + `tftpboot 0x88000000` 与 G7615V2 同类 `512 MiB` 机型一致，把 FIT/ramdisk 限制在 `0x84000000..0x8f800000` 无保留区内，避开 `ipsec` (`0x8f800000`)、`woe-ddr` (`0x93000000`)、EL3 `secmon` (`0x9ff70000`) 以及内核早启动态 `no-map` DMA 池。
- 若 `bootm` 报签名校验失败或无法中断 U-Boot：**闪存与 `env` 均未改动**，直接断电重启即 100% 回到原厂系统。

---

## 四、启动后核验清单（首次实机必采）

```bash
# 1) 分区表必须与上表 14 个分区名称/大小完全一致，且全部只读
cat /proc/mtd
mtdinfo -a 2>/dev/null | grep -E 'Name|Device is writable'
# 每个分区都应显示 Device is writable: false（flags 中无 MTD_WRITEABLE 位）

# 2) 确认 Denali 只读模式下的 NAND 探测结果（容量/页/擦除块/ECC 与 mtd list 一致）
dmesg | grep -iE 'denali|nand|mtd'

# 3) 候选硬件核实
dmesg | grep -iE 'mdio|phy|nppt|ssp|zx279201|pcie|mt79|woe|pon|i2c|usb'
ip link show
lspci -nn
zte-ponctl status
```

判读要点（候选硬件与实机不符时按实际 `dmesg` 调整 `zx279133-cmcc-fxm6000.dts`）：

- **2.5G 口**：应看到 `ZX279201 management interface, chip ID 201d0000`、`lan1: companion 2.5G port registered (UNI57, 2500BASE-X)`，且 `lan1` 绑定 `Motorcomm YT8821` 驱动（C45 地址 5）；若 PHY 仍为 `Generic Clause 45 PHY`，检查 `gpio1.6` 复位与 `MDIO1`（`p2-0`/`p2-1`）引脚复用。
- **FTTR 下行**：`ip link` 应出现 `fttr0`；`/sys/bus/spi/devices/*/miniolt_power` 由 `zte-fttrd` 控制；上行 BOSA 与下行 `UX3326`（`p0-8`/`p0-9`）各自独立。
- **Wi-Fi**：`lspci` 应出现 `14c3:7906` / `14c3:790a`（MT7916）；若为其它芯片则替换 `DEVICE_PACKAGES` 与 `&pcie*`/`&woe`。
- **PON**：`pon_i2c` 若不在 `gpio0.7/0.8`，按实测 I2C 总线改 `&pon_i2c`；`txp-gpios` / `pad-cfg` 待实测后再补，当前未声明。
- **LED / 按键**：LED 已按原厂 `zxic,zx-leds` 节点转为 `gpio-leds`（13 路，见上）；`/sys/class/leds/` 应出现 `green:power`、`green:pon`、`red:los`、`green:net`、`green:wlan`、`green:wps`、`green:usb`、`green:phone`、`green:fttr`、`green:lan1..lan4`。按键已按原厂 `keys` 节点转为标准 `gpio-keys`：`reset=gpio0.0`、`wps=gpio1.7`、`ledctl=gpio2.3`，可在 `/proc/bus/input/devices` 看到 `gpio-keys` 设备。

---

## 五、为什么没有持久化固件

本机型已从原厂备份确认 `board_info_id`（`0x01080440`）、2.5G PHY（`YT8821C` @ MDIO1/5，复位 `gpio1.6`）、FTTR 下行 `ZX279201`+`UX3326` 配置、前面板 13 路 GPIO LED 与 3 路 GPIO 按键，但仍不清楚原厂 `zxboot` 的签名/校验链行为，且上行光口 `txp-gpios`/`pad-cfg` 尚未采集。按 ZWRT 新机型规范，当前仍只提供**全只读、纯内存**的 `initramfs.itb` 用于验证启动、分区识别与硬件探测；待实机完整核验后再评估是否开放可写分区与 `sysupgrade`。

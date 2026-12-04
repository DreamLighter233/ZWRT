# SPDX-License-Identifier: GPL-2.0-only
#
# ZTE ZXHN G1615 (China Mobile GPON Wi-Fi 6 ONU, vid=57):
#  - ZX279133 (133s, dual Cortex-A53), 512 MiB DDR (uniform 32 MiB PON NPU
#    SE-DDR @ 0x91000000 + dedicated 32 MiB Wi-Fi WOE offload @ 0x93000000),
#    256 MiB SPI-NAND: 16 MiB raw FIT kernel @ 0x01700000 + 217 MiB shared
#    dynamic UBI @ 0x02700000, preserving u-boot / others / parameter tags /
#    wlan / usercfg / middle read-only (first 23 MiB).
#  - 1x 2.5G RTL8221B (C45 @ MDIO0 PHY1 -> XMAC0/XPCS0) + 1x 1G internal GE
#    PHY 0xb (SMAC1). MDIO1 is unused.
#  - GPON-only GN25L95 BOSA on SoC I2C1 pads (gpio0.9/0.10), TX power-down on
#    gpio2.2. Calibration is loaded read-only from "parameter tags" / "usercfg"
#    / "middle" by zte-pon-calibrate. pon.config defaults to xgpon / 4 GE UNI
#    ports for the XG-PON family, so zte-pon-g1615-defaults forces the G1615
#    values (mode=gpon, ge_ports=1) from /etc/uci-defaults before zte-pond
#    starts; a runtime xgpon->gpon switch disturbs the Uni SerDes.
#  - MediaTek MT7916 + MT7976 Wi-Fi 6: 0x30000 B 0x7916 caldata in the JFFS2
#    "wlan" partition, extracted read-only by zte-mtwifi-support. The driver
#    stays a build-time choice like the other ZWRT Wi-Fi boards; add ONE of:
#      A) CONFIG_PACKAGE_kmod-mt7915e=y CONFIG_PACKAGE_kmod-mt7916-firmware=y
#         CONFIG_PACKAGE_wpad-openssl=y CONFIG_PACKAGE_zte-mtwifi-support=y
#      B) CONFIG_PACKAGE_kmod-zte-mt7916-mtwifi=y
#         CONFIG_PACKAGE_zte-mtwifi-support=y
#  - No USB and no front-panel LED map in the DTS (the OEM vid=57 GPIO table
#    lives in the encrypted vendor kernel and must be probed on hardware).

define Device/zte_g1615
  $(Device/zte-xgpon-onu-nand-ubi)
  DEVICE_VENDOR := ZTE
  DEVICE_MODEL := ZXHN G1615
  DEVICE_DTS := zx279133-zte-g1615
  KERNEL_SIZE := 16384k
  DEVICE_PACKAGES += zte-pon-g1615-defaults
  SUPPORTED_DEVICES += zte,g1615 zte,zxhn-g1615
endef
TARGET_DEVICES += zte_g1615

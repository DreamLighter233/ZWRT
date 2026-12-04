# SPDX-License-Identifier: GPL-2.0-only
#
# CMDC DCMG150 (China Mobile ZX279133 gateway, 1x 2.5G + 3x GE):
#  - ZX279133 (dual Cortex-A53), 512 MiB DDR, ttyAMA0 @ 115200.
#  - 2.5G: ZTE ZX279051 PHY at MDIO0 address 0xa (C22, ID 84b9:5032),
#    driven through XMAC0/XPCS0/uni-serdes as 2500BASE-X.
#  - 1G:   3x internal GE PHY 0xb/0xc/0xd @ MDIO0 -> SMAC1..3.
#  - MDIO0 address 1 is empty on this board (no RTL8226B/8221B).
#  - Same MT7916 / PON BOSA / PCIe / USB wiring as ZTE G7615AV5.
#
# Flash: the SPI-NAND controller does not probe with the inherited G7615AV5
# settings on this unit ("spi-nand: unknown raw ID"), so the partition map is
# unverified. Keep sysupgrade disabled and RAM-boot the initramfs .itb until
# the layout has been dumped on hardware.

define Device/cmdc_dcmg150
  $(Device/zte-xgpon-onu-nand-ubi)
  DEVICE_VENDOR := CMDC
  DEVICE_MODEL := DCMG150
  DEVICE_DTS := zx279133-cmdc-dcmg150
  KERNEL_SIZE := 16384k
  # Flash layout unverified: kernel/initramfs only, no sysupgrade image.
  IMAGES :=
  SUPPORTED_DEVICES += cmdc,dcmg150
endef
TARGET_DEVICES += cmdc_dcmg150

# SPDX-License-Identifier: GPL-2.0-only
#
# CMDC DCMG150 (China Mobile ZX279133 gateway, 1x 2.5G + 3x GE):
#  - ZX279133 (dual Cortex-A53), 512 MiB DDR, ttyAMA0 @ 115200.
#  - 2.5G: ZTE ZX279051 at MDIO0 address 0xa (C22, ID 84b9:5032), driven
#    through XMAC0/XPCS0/uni-serdes as 2500BASE-X. MDIO0 address 1 is empty
#    on this board (no RTL8226B/8221B).
#  - 1G:   3x internal ZX279051 PHYs 0xb/0xc/0xd @ MDIO0 -> SMAC1..3.
#  - Same MT7916 / PON BOSA / PCIe / USB wiring as ZTE G7615AV5.
#
# Flash: 256 MiB SLC parallel NAND on the Denali controller (nand@01000000),
# Toshiba TC58BVG1S3HTA00, 2 KiB page / 128 KiB erase / ECC 4-bit per 512 B.
# The stock U-Boot exposes no "sf" command, so this board has no SPI flash and
# &spifc stays disabled. The OEM 15-partition layout (dumped with "mtd list")
# is described read-only in the DTS; the "wlan" partition @0x05800000 holds the
# MT7916 calibration data consumed by zte-mtwifi-support. sysupgrade is still
# disabled: this profile ships an initramfs .itb for RAM boot only.

define Device/cmdc_dcmg150
  $(Device/zte-xgpon-onu-nand-ubi)
  DEVICE_VENDOR := CMDC
  DEVICE_MODEL := DCMG150
  DEVICE_DTS := zx279133-cmdc-dcmg150
  # Flash layout unverified: initramfs only, no sysupgrade image.
  IMAGES :=
  SUPPORTED_DEVICES += cmdc,dcmg150
endef
TARGET_DEVICES += cmdc_dcmg150

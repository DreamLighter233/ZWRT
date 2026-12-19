# SPDX-License-Identifier: GPL-2.0-only
#
# China Mobile FXM6000 (Fanxing FTTR Wi-Fi 6 master gateway, ZX279133):
#  - ZX279133 (dual Cortex-A53), 512 MiB DDR (32 MiB Wi-Fi WOE @ 0x93000000,
#    576 KiB EL3 secmon @ 0x9ff70000), 256 MiB PARALLEL Denali NAND
#    (&nand, 128 KiB eraseblock / 2 KiB page / 64 B OOB).
#  - OEM mtdparts mirrored 1:1 as read-only MTD partitions (boot, kernel0,
#    kernel1, others, parameter tags, usercfg, middleware, wlan, phoneapp0/1,
#    osgi0/1, plugin_data, GN25L95_datas); the trailing 10 MiB after
#    0x0f600000 is outside the OEM table and stays unallocated.
#  - CANDIDATE hardware (from the capability-similar G7615V2 reference, to be
#    confirmed on hardware): 1x 2.5G RTL8226B/RTL8221B @ MDIO0 PHY1 behind a
#    ZX279201 companion switch + 3x 1G + dual USB + MT7916 Wi-Fi 6 (dual PCIe
#    HIF, kmod-mt7915e + zte-wlan-caldata) + XG-PON BOSA on I2C0.
#
# STAGE-1 RAM-BOOT ONLY: IMAGES := / ARTIFACTS := keep the build to
# initramfs.itb (TFTP RAM boot). No sysupgrade image is produced and the DTS
# puts the Denali controller and every flash partition read-only, so nothing
# in this profile can write to NAND.

define Device/cmcc_fxm6000
  $(Device/zte-xgpon-onu-nand-ubi)
  DEVICE_VENDOR := CMCC
  DEVICE_MODEL := FXM6000
  DEVICE_DTS := zx279133-cmcc-fxm6000
  DEVICE_DTS_CONFIG := config-1
  KERNEL_SIZE := 16384k
  DEVICE_PACKAGES += \
	kmod-zte-zx279201 \
	kmod-mt7915e \
	kmod-mt7916-firmware \
	wpad-openssl \
	zte-wlan-caldata
  SUPPORTED_DEVICES := cmcc,fxm6000
  IMAGES :=
  ARTIFACTS :=
endef
TARGET_DEVICES += cmcc_fxm6000

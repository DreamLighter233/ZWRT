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
#  - Verified from the OEM backup DTB/bdinfo and live MDIO probing:
#    1x 2.5G Motorcomm YT8821C (C45 @ MDIO1 address 5, reset gpio1.6 active
#    low) behind the ZX279201 companion switch (SSP0 spi-cpha, XMAC0
#    10GBASE-R conduit + XMAC3 2500BASE-X) + 3x 1G internal GE PHYs
#    (MDIO0 0xb..0xd) + dual USB + MT7916 Wi-Fi 6 (dual PCIe HIF,
#    kmod-mt7915e + zte-wlan-caldata) + XG-PON BOSA on I2C0.
#  - FTTR downstream mini-OLT: ZX279201 companion + UX3326 BoB on p0-8/p0-9
#    (i2c-gpio), UX3326 reset via ZX279201 GPIO6; zte-fttrd/zte-meshd expose
#    fttr0 and the FTTR mesh control plane.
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
	zte-wlan-caldata \
	zte-fttrd \
	zte-meshd \
	luci-app-zte-fttr \
	luci-app-zte-mesh
  SUPPORTED_DEVICES := cmcc,fxm6000
  IMAGES :=
  ARTIFACTS :=
endef
TARGET_DEVICES += cmcc_fxm6000

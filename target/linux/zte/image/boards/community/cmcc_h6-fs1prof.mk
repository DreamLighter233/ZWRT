# SPDX-License-Identifier: GPL-2.0-only
#
# China Mobile H6-FS1ProF (ZX279133, 256 MiB parallel Denali NAND):
#  - ZX279133 (dual Cortex-A53), 512 MiB DDR (32 MiB Wi-Fi WOE @ 0x93000000,
#    576 KiB EL3 secmon @ 0x9ff70000), 256 MiB PARALLEL Denali NAND
#    (&nand, 128 KiB eraseblock / 2 KiB page / 64 B OOB, 4-bit ECC).
#    Same vendor family as CMCC FXM6000.
#  - OEM mtdparts layout preserved 1:1 (U-Boot printenv):
#      boot 2M@0x0, kernel0 40M@0x200000, kernel1 40M@0x2a00000,
#      others 6M@0x5200000, parameter tags 4M@0x5800000, usercfg 8M@0x5c00000,
#      middleware 4M@0x6400000, wlan 4M@0x6800000, versionbackup 64M@0x6c00000,
#      plugin_data 85376k@0xac00000, GN25L95_datas 640k@0xff60000.
#    Persistent zxboot-ubi scheme (same as FXM6000): boot / others / parameter
#    tags / usercfg / middleware / wlan / GN25L95_datas stay read-only; kernel0
#    is reclaimed as ubiconcat0 (stock zxboot skips UBI and boots kernel1),
#    versionbackup + plugin_data merge into ubiconcat1; mtd-concat exposes a
#    shared dynamic UBI ("ubi": rootfs + rootfs_data).
#  - board_info_id / SOFT VID = 0x01080211 (U-Boot "SOFT VID(0x01080211)").
#  - Board config (Ethernet PHY / LEDs / buttons / BOSA / Wi-Fi) inherited
#    from the near-identical G1615 CMCC (initramfs verified on this hardware).
#  - U-Boot 2021.01 validates the extra header CRC at 0x118, so the
#    extra-header-crc flag is passed to zte-onu-kernel-slot (same as SG659HZ).
#
# FLASHING NOTE: stock zxboot reads ZXICVID at others+0x400000 and boots the
# pure-FIT kernel1 slot once kernel0 is a UBI partition. No U-Boot env change
# is needed. kernel1 is 40 MiB @ 0x2a00000.

define Device/cmcc_h6-fs1prof
  $(Device/zte-xgpon-onu-zxboot-ubi)
  DEVICE_VENDOR := CMCC
  DEVICE_MODEL := H6-FS1ProF
  DEVICE_DTS := zx279133-cmcc-h6-fs1prof
  # zxboot boots the FIT as #conf@<SOFT VID>; emit the 8-digit vid plus the
  # ZX279133-family conf@133 fallback.
  DEVICE_DTS_CONFIG := conf@01080211 conf@1080211 conf@133
  KERNEL = kernel-bin | gzip | fit gzip $$(KDIR)/image-$$(firstword $$(DEVICE_DTS)).dtb | zte-onu-kernel-slot 0x2800000 extra-header-crc
  KERNEL_SIZE := 39936k
  DEVICE_PACKAGES += \
    kmod-mt7915e \
    kmod-mt7916-firmware \
    wpad-openssl \
    zte-wlan-caldata \
    zmesh-agent \
    zmesh-backhaul
  SUPPORTED_DEVICES := cmcc,h6-fs1prof
  # Hold back persistent flash images until on-device sysupgrade + rollback
  # and zwrt-ppu-selftest verification are reported (initramfs still builds).
  IMAGES :=
endef
TARGET_DEVICES += cmcc_h6-fs1prof

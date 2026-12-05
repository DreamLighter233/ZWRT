# SPDX-License-Identifier: GPL-2.0-only
#
# CMDC HX5-FM1Pro (vid=155/0x9b, UNI V2.0.6P1N7):
#  - ZX279132 (132s, 4x Cortex-A53 @ 1.1 GHz, PSCIv1.0, GICv3, EL3 SecBoot),
#    512 MiB DDR @ 0x80000000 (usable ~320 MiB after reserved regions).
#  - 256 MiB SPI-NAND (S35ML02G300WHI000), 128 KiB erase, page 2048 + OOB 64.
#    OEM layout preserved read-only for the first 23 MiB (u-boot 3m +
#    others 2m + parameter tags 2m + wlan 2m + usercfg 8m + middle 6m).
#    ZWRT uses a 16 MiB raw FIT kernel @ 0x1700000 + 216 MiB UBI @ 0x2700000.
#  - RTL8226B 2.5GbE (C45 @ MDIO0 PHY1) + 3x internal 1GbE (SG351).
#  - MediaTek MT7916 on PCIe (WOE offload @ 19200000, 32 MiB WOE-DDR
#    reserved @ 0x93000000).
#  - XG-PON BOSA on i2c0 (0x50).
#  - OEM U-Boot 2016.01-rc3 with SecBoot boots <kernel>#conf@132SG, so
#    the kernel must be a 64-bit FIT (fit-64bit, not fit).
#  - cpuidle idle-states were speculatively added and confirmed to Oops
#    at cpuidle_enter_state+0x1a0 with CONFIG_ARM_PSCI_CPUIDLE=y —
#    all sibling boards rely on CONFIG_ARM_ARCH_TIMER_EVTSTREAM + WFI idle.

define Device/cmdc_hx5_fm1pro
  $(Device/zte-xgpon-onu-nand-ubi)
  DEVICE_VENDOR := CMDC
  DEVICE_MODEL := HX5-FM1Pro
  DEVICE_DTS := zx279132-cmdc-hx5-fm1pro
  DEVICE_DTS_CONFIG := conf@132SG
  KERNEL_INITRAMFS = kernel-bin | gzip | fit-64bit gzip $$(KDIR)/image-$$(firstword $$(DEVICE_DTS)).dtb with-initrd
  KERNEL = kernel-bin | gzip | fit-64bit gzip $$(KDIR)/image-$$(firstword $$(DEVICE_DTS)).dtb
  KERNEL_SIZE := 16384k
  # sysupgrade disabled until the partition layout is verified on hardware.
  IMAGES :=
  SUPPORTED_DEVICES += cmdc,hx5-fm1pro
endef
TARGET_DEVICES += cmdc_hx5_fm1pro

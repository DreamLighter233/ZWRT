# SPDX-License-Identifier: GPL-2.0-only
#
# CMDC DCMG150 (ZXIC ZX279133, 512 MiB DDR)
#  - 256 MiB parallel Denali NAND (boot-mode 1), stock zxboot-compatible
#    32 MiB pure-FIT kernel1 slot @ 0x02200000 + 185 MiB concatenated shared
#    dynamic UBI (reclaimed kernel0 + usercfg..plugin_data);
#    boot/others/parameter tags/security_plugin/GN25L95_datas stay read-only.
#  - 2.5G follows CMDC HX5-9saLite / Skyworth SK-D840N: RTL8226/RTL8221B
#    clause-45 PHY at MDIO1 PHY5 on XMAC0/XPCS0 2500BASE-X, no ZX279201A
#    companion switch (U-Boot: "mdio_8226_id is 1"). Combo PON, 3x 1G,
#    16-bit shift-register LEDs and MT7916 Wi-Fi 6 follow ZTE G7615AV5.
#  - Wi-Fi 6 uses the open-source mt76 stack (kmod-mt7915e + mt7916 firmware
#    + wpad-openssl), mutually exclusive with the closed-source mtwifi stack;
#    zte-mtwifi-support recovers the folded stock caldata read-only.
#  - SOFT VID 0x02080002 measured from others+0x400000 ("ZXIC SOFT VID");
#    the FIT carries that node plus its trimmed form and conf@133 fallback.
#    Older CMDC ids are kept for cross-flash compatibility.

define Device/cmdc_dcmg150
  $(Device/zte-xgpon-onu-zxboot-ubi)
  DEVICE_VENDOR := CMDC
  DEVICE_MODEL := DCMG150
  DEVICE_DTS := zx279133-cmdc-dcmg150
  ZTE_ONU_HEADER_LAYOUT := dcmg150
  DEVICE_DTS_CONFIG := conf@02080002 conf@2080002 conf@00080002 conf@00180491 conf@180491 conf@00180191 conf@180191 conf@133
  DEVICE_PACKAGES += \
	kmod-leds-zx279133-sr \
	kmod-mt7915e \
	kmod-mt7916-firmware \
	wpad-openssl \
	zte-mtwifi-support
  SUPPORTED_DEVICES := cmdc,dcmg150
endef
TARGET_DEVICES += cmdc_dcmg150

# SPDX-License-Identifier: GPL-2.0-only

include $(TOPDIR)/rules.mk

PKG_NAME:=zte-pon-g1615-defaults
PKG_RELEASE:=1

PKG_MAINTAINER:=OpenWrt ZTE Port <dev@openwrt.org>
PKG_LICENSE:=GPL-2.0-only

include $(INCLUDE_DIR)/package.mk

define Package/zte-pon-g1615-defaults
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=ZXHN G1615 GPON-only PON defaults
  DEPENDS:=@TARGET_zte_zx279133 +zte-pon-tools
endef

define Package/zte-pon-g1615-defaults/description
  Forces pon.main.mode=gpon and pon.main.ge_ports=1 on the GPON-only
  GN25L95 based ZXHN G1615, whose shared pon.config ships the XG-PON
  family defaults (xgpon / 4 GE UNI ports).
endef

define Build/Compile
endef

define Package/zte-pon-g1615-defaults/install
	$(INSTALL_DIR) $(1)/etc/uci-defaults
	$(INSTALL_BIN) ./files/90-zte-pon-g1615 $(1)/etc/uci-defaults/90-zte-pon-g1615
endef

$(eval $(call BuildPackage,zte-pon-g1615-defaults))

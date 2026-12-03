# SPDX-License-Identifier: GPL-2.0-only

define KernelPackage/mt7915e-intree
  SUBMENU:=Wireless Drivers
  TITLE:=MediaTek MT7915/MT7916 PCIe wireless driver (Linux 7.3 in-tree)
  DEPENDS:=@TARGET_zte_zx279133 +wireless-regdb +@DRIVER_11AC_SUPPORT +@DRIVER_11AX_SUPPORT
  KCONFIG:= \
	CONFIG_WLAN=y \
	CONFIG_WLAN_VENDOR_MEDIATEK=y \
	CONFIG_CFG80211=y \
	CONFIG_CFG80211_CERTIFICATION_ONUS=y \
	CONFIG_CFG80211_REQUIRE_SIGNED_REGDB=n \
	CONFIG_MAC80211=y \
	CONFIG_MAC80211_LEDS=y \
	CONFIG_MT76_CORE=m \
	CONFIG_MT76_LEDS=y \
	CONFIG_MT76_CONNAC_LIB=m \
	CONFIG_MT7915E=m
  FILES:= \
	$(LINUX_DIR)/drivers/net/wireless/mediatek/mt76/mt76.ko \
	$(LINUX_DIR)/drivers/net/wireless/mediatek/mt76/mt76-connac-lib.ko \
	$(LINUX_DIR)/drivers/net/wireless/mediatek/mt76/mt7915/mt7915e.ko
  AUTOLOAD:=$(call AutoLoad,90,mt76 mt76-connac-lib mt7915e)
endef

$(eval $(call KernelPackage,mt7915e-intree))

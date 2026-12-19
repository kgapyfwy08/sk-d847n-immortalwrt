# SPDX-License-Identifier: GPL-2.0-only
#
# Skyworth SK-D847N (China Mobile XG-PON/GPON Wi-Fi 6 ONU, vid=2, non-secure boot):
#  - ZX279133 (dual Cortex-A53 @ 1.0 GHz), 512 MiB DDR3 (32 MiB se-ddr +
#    32 MiB Wi-Fi WOE @ 0x93000000), 256 MiB SPI-NAND (non-destructive dual-boot:
#    32 MiB kernel @ 0x2200000 + 96 MiB dynamic UBI @ 0x9c00000).
#  - 1x 2.5G RTL8221B-VB-CG (@ MDIO1 PHY5) + 3x 1G + dual USB + GN28L95 BOSA.
#  - MediaTek MT7916AN dual-band Wi-Fi 6 via native mac80211/mt76 (kmod-mt7915e)
#    with ZTE 0-CPU WOE + D-21 L2 bridge offload and read-only zte-wlan-caldata.
#  - Drops luci-theme-design in favor of standard luci-theme-bootstrap.

define Device/skyworth_sk-d847n
  $(Device/zte-xgpon-onu-nand-ubi)
  DEVICE_VENDOR := Skyworth
  DEVICE_MODEL := SK-D847N
  DEVICE_DTS := zx279133-skyworth-d847n
  KERNEL_SIZE := 32768k
  DEVICE_PACKAGES += \
	-luci-theme-design \
	kmod-mt7915e \
	kmod-mt7916-firmware \
	wpad-openssl \
	zte-wlan-caldata \
	kmod-nft-tproxy \
	kmod-nft-socket \
	kmod-inet-diag \
	kmod-nf-conntrack-netlink \
	kmod-tcp-bbr \
	kmod-fs-ext4 \
	kmod-fs-vfat \
	kmod-fs-exfat \
	kmod-fs-ntfs3 \
	kmod-nls-utf8 \
	kmod-nls-cp437 \
	kmod-nls-iso8859-1 \
	kmod-usb-net-rndis \
	kmod-usb-net-cdc-ncm \
	kmod-usb-net-cdc-ether
  SUPPORTED_DEVICES += skyworth,sk-d847n
endef
TARGET_DEVICES += skyworth_sk-d847n

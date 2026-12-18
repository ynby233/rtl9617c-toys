include $(TOPDIR)/rules.mk

LUCI_TITLE:=RTL9617C SoC temperature row for LuCI Status Overview
LUCI_DESCRIPTION:=Optional LuCI Status Overview enhancement that inserts a \
  Temperature row (aligned with ImmortalWrt mainline) via the \
  luci.rtl9617c-system ubus object when no temperature is already shown by \
  autocore/tempinfo. Zero feeds/luci patching; works on OpenWrt and ImmortalWrt.
LUCI_DEPENDS:=@TARGET_rtl9617c +luci-mod-status +luci-app-rtl9617c-pon
LUCI_PKGARCH:=all
PKG_VERSION:=1.0.0
PKG_RELEASE:=1
PKG_LICENSE:=GPL-2.0-or-later

define Package/luci-app-rtl9617c-status-temp/postrm
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || {
	rm -f /tmp/luci-indexcache.*
	rm -rf /tmp/luci-modulecache/
	/etc/init.d/rpcd reload 2>/dev/null
}
exit 0
endef

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature

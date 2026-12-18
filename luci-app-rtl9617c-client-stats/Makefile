include $(TOPDIR)/rules.mk

LUCI_TITLE:=RTL9617C per-client IPv6 / rate / traffic columns for DHCP leases
LUCI_DESCRIPTION:=Optional LuCI Status Overview enhancement that appends \
  IPv6 address, upload rate, download rate and total traffic columns to the \
  DHCP lease table. Data comes from the hardware host-police counters \
  (/sys/kernel/debug/rtl9617c_te/hostpol) through an in-process ucode RPC, \
  so it stays accurate while L3 hardware offload is active. \
  Zero feeds/luci patching; wraps view.status.include.40_dhcp at runtime.
LUCI_DEPENDS:=@TARGET_rtl9617c +luci-mod-status +rpcd-mod-ucode +ucode-mod-fs
LUCI_PKGARCH:=all
PKG_VERSION:=1.0.0
PKG_RELEASE:=2
PKG_LICENSE:=GPL-2.0-or-later

define Package/luci-app-rtl9617c-client-stats/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || {
	rm -f /tmp/luci-indexcache.*
	rm -rf /tmp/luci-modulecache/
	/etc/init.d/rpcd reload 2>/dev/null
}
exit 0
endef

define Package/luci-app-rtl9617c-client-stats/postrm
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

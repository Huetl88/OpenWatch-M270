include $(TOPDIR)/rules.mk
include $(INCLUDE_DIR)/kernel.mk

PKG_NAME:=wg-m270
PKG_VERSION:=0.14
PKG_RELEASE:=1
PKG_LICENSE:=GPL-2.0-only
PKG_BUILD_DIR:=$(KERNEL_BUILD_DIR)/$(PKG_NAME)

include $(INCLUDE_DIR)/package.mk

define KernelPackage/wg-m270
  SUBMENU:=Network Devices
  TITLE:=WatchGuard M270 DSA platform driver
  DEPENDS:=@TARGET_x86_64 +kmod-ixgbe +kmod-dsa-mv88e6xxx
  FILES:=$(PKG_BUILD_DIR)/wg_m270.ko
endef

define Build/Prepare
	$(INSTALL_DIR) $(PKG_BUILD_DIR)
	$(CP) ./src/* $(PKG_BUILD_DIR)/
endef

define Build/Compile
	$(KERNEL_MAKE) M="$(PKG_BUILD_DIR)" modules
endef

$(eval $(call KernelPackage,wg-m270))

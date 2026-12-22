
# SPDX-License-Identifier: LGPL-3.0
#
# Copyright (C) 2026 Anya Lin <hukk1996@gmail.com>

include $(TOPDIR)/rules.mk

PKG_UPSTREAM_NAME:=NatTypeTester
PKG_UPSTREAM_VERSION:=11.0.0
PKG_UPSTREAM_GITHASH:=

PKG_NAME:=nattypetester-console
PKG_VERSION:=$(PKG_UPSTREAM_VERSION)$(if $(PKG_UPSTREAM_GITHASH),~$(call version_abbrev,$(PKG_UPSTREAM_GITHASH)))
PKG_RELEASE:=1

PKG_SOURCE_SUBDIR:=$(PKG_UPSTREAM_NAME)-$(PKG_UPSTREAM_VERSION)
PKG_BUILD_DIR:=$(BUILD_DIR)/$(PKG_SOURCE_SUBDIR)

ifeq ($(PKG_UPSTREAM_GITHASH),)
  PKG_SOURCE_URL:=https://codeload.github.com/HMBSbige/NatTypeTester/tar.gz/refs/tags
  PKG_SOURCE_URL_FILE:=$(PKG_VERSION)
  PKG_SOURCE:=$(PKG_SOURCE_SUBDIR).tar.gz
  PKG_HASH:=b8097b5f9cae8312838ddc0f1e8d9cf26082081020a3478025b6260eed28fe75
else
  PKG_SOURCE_PROTO:=git
  PKG_SOURCE_URL:=https://github.com/HMBSbige/NatTypeTester.git
  PKG_SOURCE_VERSION:=$(PKG_UPSTREAM_GITHASH)
  PKG_SOURCE:=$(PKG_SOURCE_SUBDIR)-$(PKG_SOURCE_VERSION).tar.gz
  PKG_MIRROR_HASH:=
endif

PKG_MAINTAINER:=Anya Lin <hukk1996@gmail.com>
PKG_LICENSE:=MIT
PKG_LICENSE_FILES:=LICENSE
PKG_MINVER_VERSION:=$(PKG_UPSTREAM_VERSION)$(if $(PKG_UPSTREAM_GITHASH),+$(PKG_UPSTREAM_GITHASH))

# NativeAOT build configuration.
# Match the container to the OpenWrt SDK host tools, not the physical host.
ifeq ($(DUMP),)
  DOTNET_HOST_ELF_MACHINE:=$(shell \
    find -L "$(STAGING_DIR_HOST)/bin" -maxdepth 1 -type f -executable \
      -exec readelf -h {} + 2>/dev/null \
    | sed -n 's/^[[:space:]]*Machine:[[:space:]]*//p' \
    | head -n 1 \
  )
  ifeq ($(DOTNET_HOST_ELF_MACHINE),)
    $(error Unable to detect OpenWrt SDK host ELF architecture under $(STAGING_DIR_HOST)/bin)
  else ifeq ($(DOTNET_HOST_ELF_MACHINE),Advanced Micro Devices X86-64)
    DOTNET_CONTAINER_PLATFORM:=linux/amd64
  else ifeq ($(DOTNET_HOST_ELF_MACHINE),AArch64)
    DOTNET_CONTAINER_PLATFORM:=linux/arm64
  else
    $(error Unsupported OpenWrt SDK host ELF machine: $(DOTNET_HOST_ELF_MACHINE))
  endif
endif
DOTNET_IMAGE:=mcr.microsoft.com/dotnet/sdk:11.0
ifeq ($(DUMP),)
  ifeq ($(ARCH),x86_64)
    DOTNET_RID:=linux-musl-x64
  else ifeq ($(ARCH),aarch64)
    DOTNET_RID:=linux-musl-arm64
  else
    $(error Unsupported target architecture: $(ARCH))
  endif
endif
DOTNET_PROJECT:=src/NatTypeTester.Console/NatTypeTester.Console.csproj
DOTNET_OUTPUT_NAME:=NatTypeTester.Console
DOTNET_MINVER_VERSION:=$(PKG_MINVER_VERSION)
DOTNET_EXPECTED_ELF_MACHINE:=$(if $(filter x86_64,$(ARCH)),Advanced Micro Devices X86-64,$(if $(filter aarch64,$(ARCH)),AArch64,))

include $(INCLUDE_DIR)/package.mk
include $(CURDIR)/dotnet-nativeaot.mk

define Package/nattypetester-console
  SECTION:=net
  CATEGORY:=Network
  TITLE:=NatTypeTester STUN console client
  URL:=https://github.com/HMBSbige/NatTypeTester
  DEPENDS:=@(aarch64||x86_64) +ca-bundle +libopenssl +zlib
endef

define Package/nattypetester-console/description
  Console application for testing NAT behavior through STUN (RFC 3489 / RFC 5780).
endef

define Package/nattypetester-console/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/publish/$(DOTNET_OUTPUT_NAME) $(1)/usr/bin/nattypetester
endef

$(eval $(call BuildPackage,nattypetester-console))


# SPDX-License-Identifier: LGPL-3.0
#
# Copyright (C) 2026 Anya Lin <hukk1996@gmail.com>

include $(TOPDIR)/rules.mk

PKG_UPSTREAM_NAME:=NatTypeTester
PKG_UPSTREAM_VERSION:=10.0.10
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
  PKG_HASH:=428479cdc7500753282f73fd2be182cf48d71882dedcf0b090f41b2084842822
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

HOST_ARCH:=$(shell uname -m)
# NativeAOT build configuration.
ifeq ($(HOST_ARCH),x86_64)
  DOTNET_CONTAINER_PLATFORM:=linux/amd64
else ifeq ($(HOST_ARCH),aarch64)
  DOTNET_CONTAINER_PLATFORM:=linux/arm64
else
  $(error Unsupported build host architecture: $(HOST_ARCH))
endif
DOTNET_IMAGE:=mcr.microsoft.com/dotnet/sdk:10.0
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

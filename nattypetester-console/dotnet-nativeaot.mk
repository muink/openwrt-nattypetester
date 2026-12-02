
# Generic .NET NativeAOT cross-build support for OpenWrt packages.

DOTNET_CONTAINER_ENGINE?=docker
DOTNET_CONTAINER_PLATFORM?=linux/amd64
DOTNET_IMAGE?=mcr.microsoft.com/dotnet/sdk:10.0.404

DOTNET_HOST_INTERPRETER:=$(shell \
	readelf -l "$$(command -v sh)" 2>/dev/null \
	| sed -n 's/.*Requesting program interpreter: \(.*\)]/\1/p' \
)

DOTNET_HOST_INTERPRETER_MOUNT:=$(if $(DOTNET_HOST_INTERPRETER),\
	"$(DOTNET_HOST_INTERPRETER):$(DOTNET_HOST_INTERPRETER):ro")

DOTNET_NUGET_CACHE_DIR?=$(DL_DIR)/dotnet-nuget
DOTNET_OUTPUT_DIR?=$(PKG_BUILD_DIR)/publish

define Build/Compile
	@test -n "$(DOTNET_RID)" || { \
		echo "Error: unsupported target architecture: $(ARCH)" >&2; \
		exit 1; \
	}
	@test -n "$(TARGET_CROSS)" || { \
		echo "Error: TARGET_CROSS is not set." >&2; \
		exit 1; \
	}
	@test -n "$(DOTNET_PROJECT)" || { \
		echo "Error: DOTNET_PROJECT is not set." >&2; \
		exit 1; \
	}
	@command -v $(DOTNET_CONTAINER_ENGINE) >/dev/null 2>&1 || { \
		echo "Error: $(DOTNET_CONTAINER_ENGINE) is required." >&2; \
		exit 1; \
	}
	@test -n "$(DOTNET_EXPECTED_ELF_MACHINE)" || { \
		echo "Error: DOTNET_EXPECTED_ELF_MACHINE is not set." >&2; \
		exit 1; \
	}
	@test -d "$(TOOLCHAIN_DIR)" || { \
		echo "Error: TOOLCHAIN_DIR not found: $(TOOLCHAIN_DIR)" >&2; \
		exit 1; \
	}
	@test -d "$(STAGING_DIR)" || { \
		echo "Error: STAGING_DIR not found: $(STAGING_DIR)" >&2; \
		exit 1; \
	}
	@mkdir -p "$(DOTNET_NUGET_CACHE_DIR)"
	$(DOTNET_CONTAINER_ENGINE) run --rm \
		--platform $(DOTNET_CONTAINER_PLATFORM) \
		--network host \
		-e DOTNET_CLI_TELEMETRY_OPTOUT=1 \
		-e DOTNET_NOLOGO=1 \
		-e NUGET_PACKAGES=/nuget \
		-e DOTNET_CLI_HOME=/tmp/dotnet-cli \
		-e HOME=/tmp \
		-e XDG_RUNTIME_DIR=/tmp/dotnet-runtime \
		-e TARGET_CROSS="$(TARGET_CROSS)" \
		-e TARGET_RID="$(DOTNET_RID)" \
		-e BUILD_UID=$(shell id -u) \
		-e BUILD_GID=$(shell id -g) \
		-v "$(PKG_BUILD_DIR):/src" \
		-v "$(CURDIR):/build:ro" \
		-v "$(TOOLCHAIN_DIR):/toolchain:ro" \
		-v "$(STAGING_DIR):/staging:ro" \
		-v "$(STAGING_DIR_HOST):/host:ro" \
		-v $(DOTNET_HOST_INTERPRETER_MOUNT) \
		-v "$(DOTNET_NUGET_CACHE_DIR):/nuget" \
		-w /src \
		$(DOTNET_IMAGE) \
		sh -euxc ' \
			apt-get update; \
			apt-get install -y --no-install-recommends binutils util-linux; \
			rm -rf /var/lib/apt/lists/*; \
			mkdir -p "$$$$DOTNET_CLI_HOME" "$$$$XDG_RUNTIME_DIR"; \
			chown "$$$$BUILD_UID:$$$$BUILD_GID" \
				"$$$$DOTNET_CLI_HOME" "$$$$XDG_RUNTIME_DIR"; \
			chmod 700 "$$$$XDG_RUNTIME_DIR"; \
			echo "=== Build environment ==="; \
			uname -m; \
			dotnet --info; \
			echo "=== OpenWrt toolchain check ==="; \
			bash /build/check-toolchain.sh; \
			echo "=== NativeAOT publish ==="; \
			TARGET_CC="/toolchain/bin/$${TARGET_CROSS}gcc"; \
			TARGET_AR="/toolchain/bin/$${TARGET_CROSS}gcc-ar"; \
			TARGET_SYSROOT=/toolchain; \
			LIBRARY_PATH=/staging/usr/lib:/staging/lib; \
			export TARGET_CC TARGET_AR TARGET_SYSROOT LIBRARY_PATH; \
			setpriv \
				--reuid="$$$$BUILD_UID" \
				--regid="$$$$BUILD_GID" \
				--clear-groups \
				env \
					HOME=/tmp \
					DOTNET_CLI_HOME="$$$$DOTNET_CLI_HOME" \
					XDG_RUNTIME_DIR="$$$$XDG_RUNTIME_DIR" \
					NUGET_PACKAGES=/nuget \
					STAGING_DIR=/staging \
					LIBRARY_PATH="$$$$LIBRARY_PATH" \
					TARGET_CC="$$$$TARGET_CC" \
					TARGET_AR="$$$$TARGET_AR" \
					TARGET_SYSROOT="$$$$TARGET_SYSROOT" \
				dotnet publish \
					$(DOTNET_PROJECT) \
					-c Release \
					-r $(DOTNET_RID) \
					--self-contained true \
					-p:PublishAot=true \
					-p:InvariantGlobalization=true \
					-p:MinVerVersionOverride=$(DOTNET_MINVER_VERSION) \
					-p:CppCompilerAndLinker=/build/cross-linker.sh \
					-p:CppLibCreator="$$$$TARGET_AR" \
					-p:SysRoot=/toolchain \
					-p:UseSystemZlib=true \
					-p:StripSymbols=false \
					-o /src/publish; \
			echo "=== Checking NativeAOT output ==="; \
			app="/src/publish/$(DOTNET_OUTPUT_NAME)"; \
			test -s "$$$$app"; \
			readelf -h "$$$$app" | grep 'Machine:' | grep -F '$(DOTNET_EXPECTED_ELF_MACHINE)'; \
			echo "=== ELF dependencies ==="; \
			readelf -d "$$$$app" | grep NEEDED || true; \
			echo "=== Stripping symbols ==="; \
			"/toolchain/bin/$${TARGET_CROSS}strip" --strip-unneeded "$$$$app"; \
			chmod 755 "$$$$app"; \
			ls -lh "$$$$app"; \
		'
endef

# NatTypeTester Console for OpenWrt

This feed packages the upstream [NatTypeTester](https://github.com/HMBSbige/NatTypeTester) console application as a self-contained .NET Native AOT executable.

The package installs the executable as:

```text
/usr/bin/nattypetester
```

The default upstream source is tag `10.0.10`. The router does not need the .NET runtime.

## Supported architectures

| OpenWrt architecture | .NET RID | Native build toolchain |
|---|---|---|
| `x86_64` | `linux-musl-x64` | OpenWrt x86_64 GCC |
| `aarch64` | `linux-musl-arm64` | OpenWrt AArch64 GCC |

Only x86_64 and AArch64 are supported. ARMv7, ARMv5 and ARMv6 are not supported.

The .NET SDK container platform is selected from the first ELF executable found under `$(STAGING_DIR_HOST)/bin`, not from the target `ARCH` or the physical build host's `uname -m`. The container must match the OpenWrt SDK host tools because its compiler wrappers and host-side utilities execute inside that container.

- An x86_64 OpenWrt SDK selects `linux/amd64`.
- A native AArch64 OpenWrt SDK selects `linux/arm64`.
- An x86_64 SDK used on an AArch64 machine still selects `linux/amd64`; QEMU/binfmt must be configured to run that SDK and its container. The `fantastic-packages/gh-action-sdk` workflow already sets up QEMU before building.

The target RID remains independent and is derived from OpenWrt's `ARCH`.

## Build requirements

Build from an OpenWrt SDK matching the intended release and target/subtarget. The SDK must provide:

- The target GCC toolchain and sysroot.
- The target staging libraries, including OpenSSL and zlib.
- The host staging directory used by OpenWrt compiler wrappers.
- Docker or Podman to run the .NET SDK container.

The default container image is:

```text
mcr.microsoft.com/dotnet/sdk:10.0
```

The container installs `binutils` and `util-linux` at build time. The latter provides `setpriv`, which runs `dotnet publish` with the invoking host user's UID/GID so files written to mounted build and NuGet-cache directories are not owned by root.

## Build locally

Assuming this repository is added to the OpenWrt SDK as a feed named `nattypetester`:

```sh
# In the OpenWrt SDK directory
echo "src-git nattypetester https://github.com/muink/openwrt-nattypetester.git;master" >> feeds.conf
# OR
echo "src-link nattypetester /path/to/openwrt-nattypetester" >> feeds.conf

./scripts/feeds update nattypetester
./scripts/feeds install -p nattypetester nattypetester-console
make defconfig

make package/feeds/nattypetester/nattypetester-console/compile V=s
```

Use the SDK configured for the target you want to build. The package derives the .NET RID and expected ELF machine from OpenWrt's `ARCH`; changing the architecture variable manually in an already-configured SDK is not a substitute for using the matching SDK.

Docker is used by default. To use Podman:

```sh
make package/feeds/nattypetester/nattypetester-console/compile \
    DOTNET_CONTAINER_ENGINE=podman V=s
```

The .NET SDK image can be overridden with `DOTNET_IMAGE`, and the container platform with `DOTNET_CONTAINER_PLATFORM`. The NuGet global-packages cache defaults to `$(DL_DIR)/dotnet-nuget` and can be changed with `DOTNET_NUGET_CACHE_DIR`.

## Build implementation

The NativeAOT build logic is separated from the package definition:

```text
nattypetester-console/
├── Makefile
├── dotnet-nativeaot.mk
├── check-toolchain.sh
└── cross-linker.sh
```

- **`Makefile`** defines the upstream source/version, supported target RID, package metadata, runtime dependencies and installation path.
- **`dotnet-nativeaot.mk`** provides the reusable OpenWrt `Build/Compile` implementation. It launches the SDK container, passes the OpenWrt build environment into it, publishes the NativeAOT executable, verifies the ELF architecture and strips the output.
- **`check-toolchain.sh`** verifies that the container architecture matches the OpenWrt SDK host tools and that their ELF interpreter is available. It then validates the target compiler/binutils, target sysroot runtime files and staged OpenSSL/zlib libraries, and performs a small compile-and-link test before the longer NativeAOT build starts.
- **`cross-linker.sh`** adapts the NativeAOT linker invocation to OpenWrt GCC. It removes Clang-style `--target=...` arguments and forwards the remaining arguments unchanged to `TARGET_CC`.

For a step-by-step explanation of the build pipeline—including each stage's inputs, processing and output artifacts—see [NativeAOT cross-build flow](docs/nativeaot-build-flow.md).

The container mounts the relevant OpenWrt paths as follows:

| Container path | Host source | Purpose |
|---|---|---|
| `/src` | `$(PKG_BUILD_DIR)` | Upstream source and publish output |
| `/build` | Package directory (read-only) | Build scripts |
| `/toolchain` | `$(TOOLCHAIN_DIR)` (read-only) | Target compiler and sysroot |
| `/staging` | `$(STAGING_DIR)` (read-only) | Target libraries and headers |
| `/host` | `$(STAGING_DIR_HOST)` (read-only) | OpenWrt host-side runtime dependencies |
| `/nuget` | NuGet cache directory | Persistent NuGet packages |

Important environment details:

- `STAGING_DIR=/staging` is exported for OpenWrt compiler wrappers.
- `TARGET_CC` is the target GCC driver under `/toolchain/bin`.
- `TARGET_AR` uses OpenWrt's `gcc-ar` wrapper, preserving GCC LTO plugin integration.
- `TARGET_SYSROOT=/toolchain` and `SysRoot=/toolchain` direct native compilation to the SDK sysroot.
- `LIBRARY_PATH=/staging/usr/lib:/staging/lib` makes staged target libraries available to the linker.
- The host staging mount is required because OpenWrt compiler wrappers may depend on host-side shared libraries.

The build enables `PublishAot`, `InvariantGlobalization` and `UseSystemZlib`. It produces a self-contained musl executable without requiring the .NET runtime or ICU data on the router. Invariant globalization means locale-sensitive .NET behavior is limited; it is appropriate for this command-line utility.

## Source version

By default, the package downloads the upstream `10.0.10` tag archive and verifies it using `PKG_HASH`.

To build a specific upstream commit, set `PKG_UPSTREAM_GITHASH` in the package Makefile to the full commit hash. The source method switches to Git, and `PKG_MIRROR_HASH` must be populated with the hash reported by OpenWrt before distributing the package.

The package version uses a shortened commit suffix when building from a commit. `MinVerVersionOverride` passes the upstream version and full commit hash to the application version metadata.

## Runtime dependencies

The package declares:

- `ca-bundle` — CA certificates for TLS certificate validation.
- `libopenssl` — OpenSSL-backed TLS/DTLS functionality.
- `zlib` — compression support.

These dependencies should remain consistent with the actual ELF dependencies and application behavior. The build prints the executable's dynamic dependencies after publishing; inspect them when changing the upstream version or build properties.

## Install and test

Install the generated package that matches the router's OpenWrt release and architecture.

For OpenWrt releases using opkg:

```sh
opkg install ./nattypetester-console_*.ipk
```

For OpenWrt releases using APK:

```sh
apk add --allow-untrusted ./nattypetester-console-*.apk
```

Then verify the executable:

```sh
nattypetester --help
```

Run a STUN test against a server that supports the requested test method:

```sh
nattypetester rfc5780
```

## Inspect the output

The build checks that the published file exists and that its ELF machine matches the selected OpenWrt architecture. It also prints the dynamic dependencies and strips the executable with the target toolchain.

For additional manual inspection:

```sh
file NatTypeTester.Console
readelf -h NatTypeTester.Console
readelf -d NatTypeTester.Console | grep NEEDED
```

A successful cross-build does not by itself prove runtime compatibility. Test the installed package on the corresponding OpenWrt release and target, and verify that all required shared libraries are present.

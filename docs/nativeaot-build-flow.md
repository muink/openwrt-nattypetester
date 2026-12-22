# .NET NativeAOT cross-build flow

This document explains how `nattypetester-console` is built for OpenWrt, from the package Makefile to the final IPK/APK. It focuses on the inputs, processing steps and outputs at each stage.

## 1. Select the target architecture

The package Makefile derives the .NET Runtime Identifier (RID) and expected ELF machine from OpenWrt's `ARCH`.

| OpenWrt `ARCH` | .NET RID | OpenWrt target compiler | Expected ELF machine |
|---|---|---|---|
| `x86_64` | `linux-musl-x64` | x86_64 GCC | `Advanced Micro Devices X86-64` |
| `aarch64` | `linux-musl-arm64` | AArch64 GCC | `AArch64` |

The .NET container platform is selected separately from the target RID. The Makefile scans executable files under `$(STAGING_DIR_HOST)/bin`, reads the first ELF machine it finds, and selects the matching container platform:

| OpenWrt SDK host-tool ELF machine | .NET container platform |
|---|---|
| `Advanced Micro Devices X86-64` | `linux/amd64` |
| `AArch64` | `linux/arm64` |

This deliberately uses the SDK host-tool architecture rather than `uname -m`: a prebuilt x86_64 SDK may be used on an AArch64 machine under QEMU, and its host tools still require an x86_64 container. The SDK and NativeAOT compiler execute in the container; the OpenWrt target toolchain compiles and links the target-native code.

**Inputs**
- OpenWrt SDK configuration and its `ARCH`.
- Package variables such as `DOTNET_RID`, `TARGET_CROSS` and `DOTNET_EXPECTED_ELF_MACHINE`.

**Output**
- A consistent target configuration: RID, cross-compiler prefix and expected ELF architecture.

The RID and the OpenWrt toolchain must describe the same target. A mismatch can produce an invalid binary even if compilation itself succeeds.

## 2. Start the SDK container and mount the build environment

`dotnet-nativeaot.mk` starts the .NET SDK container (Docker by default, or Podman when selected). The container platform is selected from the OpenWrt SDK host-tool ELF machine described in step 1. It must match the host-side tools under `$(STAGING_DIR_HOST)`, not the target RID or necessarily the physical machine running the build. When the SDK host tools are x86_64 on an AArch64 machine, Docker needs QEMU/binfmt support for `linux/amd64`.

The following directories are mounted:

| Container path | Host source | Role |
|---|---|---|
| `/src` | `$(PKG_BUILD_DIR)` | Upstream source tree and publish output |
| `/build` | Package directory, read-only | Build scripts and configuration |
| `/toolchain` | `$(TOOLCHAIN_DIR)`, read-only | Target compiler, binutils and sysroot |
| `/staging` | `$(STAGING_DIR)`, read-only | Target headers and staged libraries |
| `/host` | `$(STAGING_DIR_HOST)`, read-only | Host-side libraries needed by OpenWrt toolchain wrappers |
| `/nuget` | NuGet cache directory | Persistent NuGet global-packages cache |

The container receives the target cross-compiler prefix and the invoking host user's UID/GID. It prepares writable CLI/runtime directories and uses `setpriv` to run `dotnet publish` as that user. This avoids leaving root-owned files in mounted source and cache directories.

**Inputs**
- OpenWrt package build directory.
- OpenWrt toolchain, target staging directory and host staging directory.
- NuGet cache directory.
- Container image and target build variables.

**Output**
- A running build environment with source, scripts, target toolchain, sysroot and libraries available at stable container paths.

## 3. Validate the target toolchain

Before invoking NativeAOT, `check-toolchain.sh` checks that the mounted SDK is usable.

It performs checks in roughly this order:

1. Confirms that `TARGET_CROSS` is set.
2. Checks that the first detected OpenWrt host executable has the same architecture as the running container, then checks that its ELF interpreter is available.
3. Checks the target GCC, `gcc-ar` and `strip` tools.
4. Prints compiler information such as GCC version, target triple and reported sysroot.
5. Checks essential target sysroot files, including startup objects and C runtime / libgcc files.
6. Checks staged target libraries such as OpenSSL (`libssl`, `libcrypto`) and zlib (`libz`).
7. Compiles and links a small C test program with the target compiler against OpenSSL and zlib.
8. Inspects the test executable's ELF header, then removes the temporary test directory.

The script sets `STAGING_DIR`, `TARGET_CC` and `LIBRARY_PATH` for the checks. The C test is only a preflight artifact; it is not included in the package.

**Inputs**
- `TARGET_CROSS`.
- `/toolchain` target compiler and sysroot.
- `/staging` target libraries.
- `/host` host-side runtime dependencies.

**Outputs**
- On success: confirmation that the compiler, sysroot and required staged libraries can be used together.
- On failure: an early, focused diagnostic before the longer NativeAOT compilation starts.
- Temporary test executable: deleted by the script; not a package artifact.

This check validates a small native link, not the complete NativeAOT link or runtime behavior on the router.

## 4. Configure NativeAOT to use the OpenWrt toolchain

The container build sets the target tools and linker search paths:

```sh
TARGET_CC="/toolchain/bin/${TARGET_CROSS}gcc"
TARGET_AR="/toolchain/bin/${TARGET_CROSS}gcc-ar"
TARGET_SYSROOT=/toolchain
LIBRARY_PATH=/staging/usr/lib:/staging/lib
export TARGET_CC TARGET_AR TARGET_SYSROOT LIBRARY_PATH
```

The important distinction is that the .NET SDK/NativeAOT compiler runs in the container, while `TARGET_CC` is the OpenWrt cross-GCC driver.

The `dotnet publish` invocation uses these relevant properties:

| Property / argument | Purpose |
|---|---|
| `-r $(DOTNET_RID)` | Selects the target runtime ABI and architecture |
| `--self-contained true` | Includes the .NET runtime in the native application; it does not imply every native dependency is statically linked |
| `-p:PublishAot=true` | Enables NativeAOT compilation |
| `-p:InvariantGlobalization=true` | Avoids depending on ICU globalization data |
| `-p:MinVerVersionOverride=...` | Supplies the intended application version metadata |
| `-p:CppCompilerAndLinker=/build/cross-linker.sh` | Routes NativeAOT native compiler/linker invocations through the OpenWrt GCC adapter |
| `-p:CppLibCreator="$TARGET_AR"` | Uses OpenWrt's GCC-aware archive tool |
| `-p:SysRoot=/toolchain` | Sets the target sysroot for native compilation |
| `-p:UseSystemZlib=true` | Uses the target system zlib rather than bundling a separate zlib implementation |
| `-p:StripSymbols=false` | Defers stripping to the explicit target-toolchain post-processing step |

## 5. Compile and link the NativeAOT executable

The high-level build path is:

1. The .NET SDK restores NuGet dependencies into `/nuget`.
2. The C# compiler compiles the managed project into .NET assemblies (IL).
3. The NativeAOT compiler analyzes the application and required runtime code, then generates native compilation inputs for the selected RID.
4. Native compiler and linker invocations are delegated through `cross-linker.sh`.
5. `cross-linker.sh` removes Clang-style `--target=...` arguments. The target is already selected by the OpenWrt GCC executable in `TARGET_CC`. All other arguments are forwarded to that compiler driver.
6. NativeAOT static-library creation uses OpenWrt's `gcc-ar` via `CppLibCreator`.
7. The OpenWrt GCC driver compiles and performs the final link against the target sysroot and staged libraries.

The exact intermediate files and their paths are implementation details of the .NET SDK / ILCompiler version; they may change between SDK releases. Conceptually, this stage consumes managed assemblies, NativeAOT-generated native inputs, runtime components and target libraries, and produces the target ELF executable.

**Inputs**
- C# project and restored NuGet packages.
- NativeAOT compiler/runtime components from the .NET SDK.
- Target RID and OpenWrt GCC toolchain.
- Target sysroot and staged OpenSSL/zlib libraries.

**Output**
- `/src/publish/NatTypeTester.Console`: the target-native ELF executable, before explicit stripping.

A self-contained NativeAOT executable does not necessarily have zero dynamic dependencies. For example, musl, OpenSSL and zlib may remain dynamically linked.

## 6. Verify and strip the published ELF

After `dotnet publish`, the build recipe:

1. Checks that the expected executable exists.
2. Reads its ELF header and compares the machine field with `DOTNET_EXPECTED_ELF_MACHINE`.
3. Prints its dynamic dependencies using `readelf -d`.
4. Strips unneeded symbols using the target toolchain's `strip --strip-unneeded`.
5. Sets executable permissions.

**Input**
- `/src/publish/NatTypeTester.Console`, produced by NativeAOT.

**Output**
- A verified, stripped target ELF executable at the same publish path.

The dynamic-dependency output is diagnostic information. Printing `NEEDED` entries does not by itself prove that every dependency will be available on the router.

## 7. Assemble the OpenWrt package

The package install recipe copies the executable into the package root:

```text
/usr/bin/nattypetester
```

OpenWrt's `BuildPackage` machinery then assembles the package metadata and filesystem payload into the SDK's package format (IPK or APK, depending on the OpenWrt release).

The package declares runtime dependencies including:
- `ca-bundle`
- `libopenssl`
- `zlib`

**Input**
- Stripped executable from the publish directory.
- Package metadata and declared runtime dependencies.

**Output**
- An installable `nattypetester-console` IPK/APK package for the selected OpenWrt target.

## 8. Validate on the target router

A successful cross-build proves that the toolchain produced an ELF file with the expected machine type. It does not prove that the binary runs correctly on every router image.

After installing the package on a matching OpenWrt release and architecture, verify the command:

```sh
nattypetester --help
nattypetester rfc5780
```

For additional inspection in the build environment:

```sh
file NatTypeTester.Console
readelf -h NatTypeTester.Console
readelf -d NatTypeTester.Console | grep NEEDED
```

Check that the target firmware provides all required shared libraries and test the application against the intended STUN server / test method.

## Troubleshooting by stage

| Symptom | Likely stage / inputs to inspect |
|---|---|
| Container cannot start or image platform is unavailable | Container engine, image tag and `DOTNET_CONTAINER_PLATFORM` |
| `check-toolchain.sh` fails to find GCC or sysroot files | `TARGET_CROSS`, `TOOLCHAIN_DIR` mount and SDK target |
| Compiler wrapper fails to start | Host staging mount and host-side shared-library dependencies |
| Preflight C link fails | Target sysroot, `STAGING_DIR`, OpenSSL/zlib development files and linker search paths |
| NativeAOT invokes an unexpected compiler | `CppCompilerAndLinker`, `cross-linker.sh` and `TARGET_CC` |
| Final ELF machine does not match | RID / `ARCH` / `TARGET_CROSS` consistency |
| Router reports a missing shared library | ELF `NEEDED` entries and package runtime dependencies |

## Important distinctions

- **Container platform vs target RID:** `linux/amd64` selects the architecture that runs the SDK container. `linux-musl-arm64`, for example, selects the target ABI for the produced executable.
- **Self-contained vs statically linked:** `--self-contained true` bundles the .NET runtime, but native system libraries can still be dynamic dependencies.
- **Host vs target libraries:** `/host` supports host-side tools and wrappers during the build. It is not a directory of runtime libraries for the router executable.
- **Linker search path vs runtime search path:** `LIBRARY_PATH` helps the linker find libraries during the build. It does not configure the router's runtime library lookup.
- **Preflight vs full build:** the C test checks basic target compilation/linking. The NativeAOT build still has its own compiler, archive and final-link requirements.

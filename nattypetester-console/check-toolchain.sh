#!/usr/bin/env bash

set -euo pipefail

: "${TARGET_CROSS:?TARGET_CROSS is not set}"

TOOLCHAIN_DIR=/toolchain
STAGING_DIR=/staging
STAGING_DIR_HOST=/host

TARGET_CC="${TOOLCHAIN_DIR}/bin/${TARGET_CROSS}gcc"
TARGET_AR="${TOOLCHAIN_DIR}/bin/${TARGET_CROSS}gcc-ar"
TARGET_STRIP="${TOOLCHAIN_DIR}/bin/${TARGET_CROSS}strip"

export STAGING_DIR
export TARGET_CC
export LIBRARY_PATH="${STAGING_DIR}/usr/lib:${STAGING_DIR}/lib"

echo "=== OpenWrt host runtime ==="

HOST_TOOL=""

for tool in "$STAGING_DIR_HOST"/bin/*; do
	[ -f "$tool" ] && [ -x "$tool" ] || continue
	if readelf -h "$tool" >/dev/null 2>&1; then
		HOST_TOOL="$tool"
		break
	fi
done

test -n "$HOST_TOOL" || {
	echo "Error: no ELF executable found in ${STAGING_DIR_HOST}/bin" >&2
	exit 1
}

HOST_ELF_MACHINE="$(
	readelf -h "$HOST_TOOL" \
	| sed -n 's/^[[:space:]]*Machine:[[:space:]]*//p'
)"

case "$HOST_ELF_MACHINE" in
	"Advanced Micro Devices X86-64") HOST_TOOL_ARCH=x86_64 ;;
	AArch64) HOST_TOOL_ARCH=aarch64 ;;
	*)
		echo "Error: unsupported OpenWrt host tool ELF machine: ${HOST_ELF_MACHINE:-unknown}" >&2
		exit 1
		;;
esac

CONTAINER_ARCH="$(uname -m)"

test "$CONTAINER_ARCH" = "$HOST_TOOL_ARCH" || {
	echo "Error: container architecture ${CONTAINER_ARCH} does not match OpenWrt host tools ($HOST_ELF_MACHINE)." >&2
	exit 1
}

echo "Host tool: $HOST_TOOL"
echo "Host tool machine: $HOST_ELF_MACHINE"
echo "Container architecture: $CONTAINER_ARCH"

HOST_INTERPRETER="$(
	readelf -l "$HOST_TOOL" \
	| sed -n 's/.*Requesting program interpreter: \(.*\)]/\1/p'
)"

if [ -n "$HOST_INTERPRETER" ]; then
	test -x "$HOST_INTERPRETER" || {
		echo "Error: host interpreter unavailable: $HOST_INTERPRETER" >&2
		exit 1
	}
fi

echo "Host interpreter: ${HOST_INTERPRETER:-static executable}"

echo
echo "=== Target tools ==="

for tool in "$TARGET_CC" "$TARGET_AR" "$TARGET_STRIP"; do
	test -x "$tool" || {
		echo "Error: target tool not found or not executable: $tool" >&2
		exit 1
	}
	echo "OK: $tool"
done

echo
echo "=== Target compiler ==="

"$TARGET_CC" --version | sed -n '1p'
echo "Target triple: $("$TARGET_CC" -dumpmachine)"
echo "Sysroot: $("$TARGET_CC" --sysroot="$TOOLCHAIN_DIR" -print-sysroot)"

echo
echo "=== Target runtime files ==="

for lib in crt1.o crti.o libc.so libgcc_s.so; do
	path="$("$TARGET_CC" \
		--sysroot="$TOOLCHAIN_DIR" \
		-print-file-name="$lib")"

	test -e "$path" || {
		echo "Error: target file not found: $lib ($path)" >&2
		exit 1
	}

	printf '%-12s %s\n' "$lib" "$path"
done

echo
echo "=== OpenWrt staging libraries ==="

for lib in libssl.so libcrypto.so libz.so; do
	path="${STAGING_DIR}/usr/lib/${lib}"

	test -e "$path" || {
		echo "Error: target library not found: $path" >&2
		exit 1
	}

	printf '%-12s %s\n' "$lib" "$path"
done

echo
echo "=== Cross-compile and link test ==="

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

cat > "$tmpdir/test.c" <<'EOF'
#include <stdio.h>

int main(void)
{
	puts("OpenWrt cross-compile test");
	return 0;
}
EOF

"$TARGET_CC" \
	--sysroot="$TOOLCHAIN_DIR" \
	"$tmpdir/test.c" \
	-o "$tmpdir/test" \
	-lssl \
	-lcrypto \
	-lz

readelf -h "$tmpdir/test" | grep -E 'Class:|Machine:'

echo
echo "OpenWrt target toolchain check passed."

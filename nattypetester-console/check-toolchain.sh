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

# 假設 host loader 是 x86_64 ?
echo "=== OpenWrt host runtime ==="

test -e /${STAGING_DIR_HOST}/lib/ld-linux-x86-64.so.2 || {
	echo "Error: OpenWrt host dynamic loader not found: /${STAGING_DIR_HOST}/lib/ld-linux-x86-64.so.2" >&2
	exit 1
}

echo "OK: /${STAGING_DIR_HOST}/lib/ld-linux-x86-64.so.2"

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

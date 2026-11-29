#!/usr/bin/env bash

set -euo pipefail

: "${TARGET_CC:?TARGET_CC is not set}"

args=()

for arg in "$@"; do
	case "$arg" in
		--target=*)
			# GCC uses the target selected by TARGET_CC, not Clang's --target.
			;;
		*)
			args+=("$arg")
			;;
	esac
done

exec "$TARGET_CC" "${args[@]}"

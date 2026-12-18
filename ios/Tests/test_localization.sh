#!/bin/sh
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
LC_ALL=C swiftc -module-cache-path "$tmp/cache" \
    "$here/../Shared/GuardL10n.swift" "$here/LocalizationTests.swift" -o "$tmp/tests"
LC_ALL=C "$tmp/tests" "$here/../Shared"

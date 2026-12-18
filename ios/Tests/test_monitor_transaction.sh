#!/bin/sh
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swiftc -module-cache-path "$tmp/cache" \
    "$here/../Shared/MonitorTransaction.swift" "$here/MonitorTransactionTests.swift" -o "$tmp/tests"
"$tmp/tests" "$tmp"

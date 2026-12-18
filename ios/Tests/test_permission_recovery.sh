#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
out="$(mktemp -d)"
trap 'rm -f "$out/test"; rmdir "$out"' EXIT
swiftc App/PermissionRecovery.swift Tests/PermissionRecoveryTests.swift -o "$out/test"
"$out/test"

#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for src in test.c efi-test.c; do
    "${CC:-gcc}" -std=c11 -Wall -Werror -fshort-wchar "$src" -o "$tmp/check"
    "$tmp/check"
done

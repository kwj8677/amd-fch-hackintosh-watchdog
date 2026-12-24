#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ -n ${SDK:-} ]]; then
    export PATH="$SDK/bin:$PATH"
    export LD_LIBRARY_PATH="$SDK/lib64:$SDK/lib64/llvm22/lib:${LD_LIBRARY_PATH:-}"
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
clang --target=x86_64-pc-windows-msvc -ffreestanding -fshort-wchar \
    -fno-stack-protector -mno-red-zone -Oz -Wall -Werror -c efi.c -o "$tmp/efi.obj"
lld-link /nodefaultlib /machine:x64 /subsystem:efi_boot_service_driver \
    /entry:efi_main /include:efi_anchor /timestamp:0 /out:"$tmp/HanWdt1200.efi" "$tmp/efi.obj"
mkdir -p build
install -m644 "$tmp/HanWdt1200.efi" build/
sha256sum build/HanWdt1200.efi
cmp build/HanWdt1200.efi ../release/HanWdt1200.efi

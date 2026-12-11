#!/bin/bash
# Gera Tests/Fixture.swift: um "ventoy-9.9.9-linux.tar.gz" sintético com a mesma estrutura do oficial
# (boot.img, core.img.xz, ventoy.disk.img.xz). Precisa do `xz` (brew install xz) só para gerar; os testes não.
set -euo pipefail
cd "$(dirname "$0")/.."
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
V=9.9.9
mkdir -p "$W/ventoy-$V/boot" "$W/ventoy-$V/ventoy"
python3 -I - "$W/ventoy-$V" <<'PY'
import sys
root = sys.argv[1]
boot = bytearray(512)
boot[0:4] = bytes([0xEB, 0x63, 0x90, 0x00])
for i in range(4, 440): boot[i] = (i * 7) % 251
boot[510:512] = bytes([0x55, 0xAA])
open(root + "/boot/boot.img", "wb").write(boot)
open("/dev/stdout", "wb") if False else None
core = bytes((i * 13) % 253 for i in range(5000))
open(root + "/boot/core.img", "wb").write(core)
efi = bytearray(32 * 1024 * 1024)
efi[0x2B:0x2B + 11] = b"VTOYEFI    "
efi[510:512] = bytes([0x55, 0xAA])
efi[20 * 1024 * 1024:20 * 1024 * 1024 + 11] = b"EFI-FIXTURE"
efi[-512:] = bytes((i * 3) % 251 for i in range(512))
open(root + "/ventoy/ventoy.disk.img", "wb").write(efi)
PY
xz -9 "$W/ventoy-$V/boot/core.img"
xz -9 "$W/ventoy-$V/ventoy/ventoy.disk.img"
COPYFILE_DISABLE=1 tar -czf "$W/ventoy-$V-linux.tar.gz" -C "$W" "ventoy-$V"
SHA=$(shasum -a 256 "$W/ventoy-$V-linux.tar.gz" | awk '{print $1}')
B64=$(base64 < "$W/ventoy-$V-linux.tar.gz" | tr -d '\n')
cat > Tests/Fixture.swift <<SWIFT
import Foundation

// GERADO por scripts/make-test-fixture.sh — não edite.
// Pacote Ventoy sintético ($V): boot.img de 512 B, core.img de 5000 B, EFI de 32 MiB com rótulo VTOYEFI.
enum Fixture {
    static let version = "$V"
    static let tarballName = "ventoy-$V-linux.tar.gz"
    static let sha256 = "$SHA"
    static let tarballBase64 = "$B64"

    static func writeTarball(into dir: URL) throws -> URL {
        let url = dir.appendingPathComponent(tarballName)
        try Data(base64Encoded: tarballBase64)!.write(to: url)
        return url
    }
}
SWIFT
echo "ok: $(wc -c < Tests/Fixture.swift) bytes, sha256=$SHA"

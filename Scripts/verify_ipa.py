#!/usr/bin/env python3
"""Verify a downloaded device IPA without Xcode or an Apple signing identity."""

import argparse
import hashlib
from pathlib import Path
import plistlib
import struct
from zipfile import ZipFile


def verify_ipa(path: Path, version: str, expected_hash: str | None = None) -> str:
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    if expected_hash is not None and digest != expected_hash.lower():
        raise ValueError("SHA-256 diverso da quello della build.")

    root = "Payload/VectorAR.app/"
    with ZipFile(path) as archive:
        names = archive.namelist()
        if archive.testzip() is not None or not all(name.startswith(root) for name in names):
            raise ValueError("Struttura o integrità IPA non valida.")
        if any("_CodeSignature" in name or "embedded.mobileprovision" in name for name in names):
            raise ValueError("Il bundle contiene firma o provisioning.")
        info = plistlib.loads(archive.read(root + "Info.plist"))
        if (info.get("CFBundleSupportedPlatforms") != ["iPhoneOS"]
                or info.get("MinimumOSVersion") != "18.0"
                or info.get("CFBundleIdentifier") != "it.spettriar.game"
                or info.get("CFBundleShortVersionString") != version):
            raise ValueError("Metadati della build iOS inattesi.")
        executable = root + "VectorAR"
        if not (archive.getinfo(executable).external_attr >> 16) & 0o111:
            raise ValueError("Eseguibile privo di permesso di esecuzione.")
        binary = archive.read(executable)
        magic, cpu, _, filetype, count, commands_size, _, _ = struct.unpack_from("<8I", binary)
        if (magic, cpu, filetype) != (0xFEEDFACF, 0x0100000C, 2):
            raise ValueError("L'eseguibile non è un Mach-O arm64 per dispositivo.")
        offset = 32
        end = offset + commands_size
        if end > len(binary):
            raise ValueError("Load command Mach-O troncati.")
        platform = None
        for _ in range(count):
            command, size = struct.unpack_from("<2I", binary, offset)
            if size < 8 or offset + size > end:
                raise ValueError("Load command Mach-O non valido.")
            if command == 0x1D:  # LC_CODE_SIGNATURE
                raise ValueError("Firma Mach-O presente.")
            if command == 0x32:  # LC_BUILD_VERSION
                if size < 24:
                    raise ValueError("Informazioni di piattaforma Mach-O troncate.")
                platform = struct.unpack_from("<I", binary, offset + 8)[0]
            offset += size
        if platform != 2 or offset != end:
            raise ValueError("La piattaforma Mach-O non è iOS dispositivo.")
    return digest


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("path", type=Path)
    parser.add_argument("--version", required=True)
    parser.add_argument("--sha256")
    args = parser.parse_args()
    try:
        digest = verify_ipa(args.path, args.version, args.sha256)
    except (OSError, ValueError, KeyError, struct.error) as error:
        parser.exit(1, f"Verifica IPA fallita: {error}\n")
    print(f"IPA {args.version} verificato, {args.path.stat().st_size} byte, iOS arm64 unsigned.")
    print(f"SHA-256 {digest}")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Crea un archivio IPA unsigned da una build iPhoneOS già compilata."""

import argparse
import os
from pathlib import Path
import plistlib
import tempfile
from zipfile import ZIP_DEFLATED, ZipFile


def package_ipa(app: Path, output: Path) -> Path:
    app = app.resolve()
    output = output.resolve()
    if not app.is_dir() or app.name != "VectorAR.app":
        raise ValueError("È richiesta la cartella VectorAR.app.")
    if output.name != "VectorAR-unsigned.ipa" or app in output.parents:
        raise ValueError("Il file di destinazione deve essere VectorAR-unsigned.ipa, fuori dall'app.")

    with (app / "Info.plist").open("rb") as source:
        info = plistlib.load(source)

    if (info.get("CFBundlePackageType") != "APPL"
            or info.get("CFBundleExecutable") != "VectorAR"
            or info.get("CFBundleSupportedPlatforms") != ["iPhoneOS"]):
        raise ValueError("Il bundle non è un'app VectorAR per dispositivo iOS.")
    executable = app / "VectorAR"
    if not executable.is_file() or executable.stat().st_size == 0:
        raise ValueError("Eseguibile VectorAR mancante o vuoto.")
    if os.name != "nt" and not os.access(executable, os.X_OK):
        raise ValueError("Il file VectorAR non è eseguibile.")

    entries = sorted(app.rglob("*"))
    for entry in entries:
        if entry.is_symlink():
            raise ValueError(f"Link simbolico non supportato: {entry}")
        if entry.name in {"_CodeSignature", "embedded.mobileprovision"}:
            raise ValueError(f"Trovata firma o profilo di provisioning: {entry}")

    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        archive_path = Path(temp) / output.name
        with ZipFile(archive_path, "w", compression=ZIP_DEFLATED) as archive:
            archive.write(app, "Payload/VectorAR.app")
            for entry in entries:
                archive.write(entry, f"Payload/VectorAR.app/{entry.relative_to(app).as_posix()}")

        with ZipFile(archive_path) as archive:
            names = archive.namelist()
            required = {"Payload/VectorAR.app/Info.plist", "Payload/VectorAR.app/VectorAR"}
            if not required.issubset(names) or not all(
                name.startswith("Payload/VectorAR.app/") for name in names
            ):
                raise ValueError("Struttura dell'IPA non valida.")
            if archive.testzip() is not None:
                raise ValueError("Archivio IPA danneggiato.")

        archive_path.replace(output)
    return output


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    try:
        print(package_ipa(args.app, args.output))
    except (OSError, ValueError, plistlib.InvalidFileException) as error:
        parser.exit(1, f"Packaging fallito: {error}\n")


if __name__ == "__main__":
    main()

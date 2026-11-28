#!/usr/bin/env python3
"""Re-import externally generated APKG files with the official Anki backend."""

from __future__ import annotations

import argparse
import importlib.metadata
from pathlib import Path
import tempfile
import zipfile

from anki.collection import Collection
from anki.import_export_pb2 import ImportAnkiPackageOptions, ImportAnkiPackageRequest

EXPECTED_ANKI_VERSION = "26.09.4"


def validate_apkg(package: Path, work_dir: Path, index: int) -> None:
    if not package.is_file():
        raise ValueError(f"not a file: {package}")
    if not zipfile.is_zipfile(package):
        raise ValueError(f"not an APKG ZIP archive: {package}")
    with zipfile.ZipFile(package) as archive:
        bad_member = archive.testzip()
        if bad_member is not None:
            raise ValueError(f"corrupt ZIP member {bad_member!r} in {package}")
        names = archive.namelist()
    if not {"collection.anki21b", "collection.anki21", "collection.anki2"} & set(names):
        raise ValueError(f"no Anki collection database in {package}: {names}")

    target = Collection(str(work_dir / f"external-{index}.anki2"))
    try:
        target.import_anki_package(
            ImportAnkiPackageRequest(
                package_path=str(package),
                options=ImportAnkiPackageOptions(
                    with_scheduling=True,
                    with_deck_configs=True,
                ),
            )
        )
        print(f"OK: {package}")
        print(f"  archive entries: {names}")
        print(f"  imported notes: {target.note_count()}; cards: {target.card_count()}")
    finally:
        target.close()


def main() -> None:
    parser = argparse.ArgumentParser(
        description=(
            "Validate APKG files produced by Nim (or another external implementation) "
            "by importing them into fresh temporary Anki collections. COLPKG replacement "
            "imports are intentionally not handled by this script."
        )
    )
    parser.add_argument("packages", type=Path, nargs="+", help="APKG files to import")
    args = parser.parse_args()

    installed_version = importlib.metadata.version("anki")
    if installed_version != EXPECTED_ANKI_VERSION:
        parser.error(
            f"expected anki==26.9.4 (metadata {EXPECTED_ANKI_VERSION}), "
            f"found {installed_version}"
        )

    with tempfile.TemporaryDirectory(
        prefix=".validate-external-", dir=Path(__file__).resolve().parent
    ) as temp:
        for index, package in enumerate(args.packages):
            validate_apkg(package.resolve(), Path(temp), index)


if __name__ == "__main__":
    main()

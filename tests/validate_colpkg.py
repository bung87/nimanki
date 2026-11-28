#!/usr/bin/env python3
"""Validate externally written COLPKG files with Anki's replacement importer."""

from pathlib import Path
import sys
import tempfile
import zipfile

from anki.collection import Collection
from anki.import_export_pb2 import ImportCollectionPackageRequest


def validate(package: Path, work: Path, index: int) -> None:
    with zipfile.ZipFile(package) as archive:
        assert archive.testzip() is None
    col_path = work / f"replacement-{index}.anki2"
    media_dir = work / f"replacement-{index}.media"
    media_db = work / f"replacement-{index}.media.db"
    target = Collection(str(col_path))
    target.close()
    try:
        target._backend.import_collection_package_raw(
            ImportCollectionPackageRequest(
                col_path=str(col_path),
                backup_path=str(package.resolve()),
                media_folder=str(media_dir),
                media_db=str(media_db),
            ).SerializeToString()
        )
        target.reopen()
        assert target.note_count() == 2, target.note_count()
        assert target.card_count() == 4, target.card_count()
        assert target.models.by_name("NimAnki Unicode 模型") is not None
        assert target.decks.by_name("NimAnki Fixture") is not None
        assert target.decks.by_name("NimAnki Filtered") is not None
        assert (media_dir / "fixture-pixel.png").is_file()
        assert (media_dir / "fixture-tone.wav").is_file()
        print(f"OK: {package}; notes=2 cards=4")
    finally:
        target.close()


def main() -> None:
    with tempfile.TemporaryDirectory(prefix=".validate-colpkg-") as temp:
        for index, name in enumerate(sys.argv[1:]):
            validate(Path(name), Path(temp), index)


if __name__ == "__main__":
    main()

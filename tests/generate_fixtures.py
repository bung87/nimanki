#!/usr/bin/env python3
"""Generate APKG/COLPKG fixtures with the official Anki Python package."""

from __future__ import annotations

import base64
import importlib.metadata
import io
import math
from pathlib import Path
import tempfile
import wave
import zipfile

from anki.collection import Collection, ExportAnkiPackageOptions
from anki.import_export_pb2 import ImportAnkiPackageOptions, ImportAnkiPackageRequest

ANKI_REQUIREMENT = "anki==26.9.4"
EXPECTED_ANKI_VERSION = "26.09.4"  # PEP 440-normalized form of 26.9.4
FIXTURE_DIR = Path(__file__).resolve().parent / "fixtures"
MODEL_NAME = "NimAnki Unicode 模型"
NORMAL_DECK_NAME = "NimAnki Fixture"
FILTERED_DECK_NAME = "NimAnki Filtered"
CONFIG_NAME = "NimAnki Fixture Config"
PNG_NAME = "fixture-pixel.png"
WAV_NAME = "fixture-tone.wav"


def tone_wav() -> bytes:
    """Return a 40 ms, 8-bit mono PCM tone (684 bytes including the header)."""
    output = io.BytesIO()
    with wave.open(output, "wb") as wav:
        wav.setnchannels(1)
        wav.setsampwidth(1)
        wav.setframerate(8000)
        samples = bytes(
            128 + round(80 * math.sin(2 * math.pi * 440 * index / 8000))
            for index in range(320)
        )
        wav.writeframes(samples)
    return output.getvalue()


def add_decks(col: Collection) -> None:
    config = col.decks.add_config(CONFIG_NAME)
    config["new"]["perDay"] = 13
    config["new"]["delays"] = [2, 15]
    config["rev"]["perDay"] = 77
    config["rev"]["ivlFct"] = 1.25
    col.decks.update_config(config)

    normal_id = col.decks.add_normal_deck_with_name(NORMAL_DECK_NAME).id
    normal = col.decks.get(normal_id)
    assert normal is not None
    col.decks.set_config_id_for_deck_dict(normal, config["id"])
    col.decks.update(normal)

    filtered_id = col.decks.new_filtered(FILTERED_DECK_NAME)
    filtered = col.decks.get(filtered_id)
    assert filtered is not None
    filtered["terms"] = [["tag:fixture-review", 10, 0]]
    filtered["resched"] = False
    col.decks.update(filtered)


def add_model(col: Collection) -> None:
    model = col.models.new(MODEL_NAME)
    for name in ("Front", "Back", "Extra 資料"):
        col.models.add_field(model, col.models.new_field(name))

    forward = col.models.new_template("Forward カード")
    forward["qfmt"] = "<div class=\"prompt\">{{Front}}</div>{{Extra 資料}}"
    forward["afmt"] = "{{FrontSide}}<hr id=answer><div class=\"answer\">{{Back}}</div>"
    col.models.add_template(model, forward)

    reverse = col.models.new_template("Reverse")
    reverse["qfmt"] = "{{Back}}"
    reverse["afmt"] = "{{FrontSide}}<hr id=answer>{{Front}}<footer>{{Extra 資料}}</footer>"
    col.models.add_template(model, reverse)

    model["css"] = (
        ".card { font-family: sans-serif; font-size: 22px; color: #203040; "
        "background: #f8fafc; }\n"
        ".prompt { color: #075985; }\n"
        ".answer { color: #166534; }\n"
    )
    col.models.add(model)


def add_note(col: Collection, deck_id: int, fields: list[str], tags: list[str]):
    model = col.models.by_name(MODEL_NAME)
    assert model is not None
    note = col.new_note(model)
    for name, value in zip(("Front", "Back", "Extra 資料"), fields, strict=True):
        note[name] = value
    note.tags = tags
    col.add_note(note, deck_id)
    return note


def add_notes_and_scheduling(col: Collection) -> None:
    normal = col.decks.by_name(NORMAL_DECK_NAME)
    assert normal is not None
    deck_id = normal["id"]

    first = add_note(
        col,
        deck_id,
        [
            f"Hello — こんにちは — 世界 <img src=\"{PNG_NAME}\">",
            f"Answer — ответ — 回答 [sound:{WAV_NAME}]",
            "Extra: naïve café · Ελληνικά · 中文",
        ],
        ["fixture-review", "unicode-日本語", "nimanki"],
    )
    second = add_note(
        col,
        deck_id,
        ["Second front 🚀", "Second back — مرحبا", "Second extra"],
        ["fixture-review", "non-default-scheduling"],
    )

    first_cards = first.card_ids()
    assert len(first_cards) == 2

    # The official scheduler writes a real revlog row and advances this card.
    answered = col.get_card(first_cards[0])
    answered.start_timer()
    col.sched.answerCard(answered, 3)

    # Exercise direct card persistence with review values unlike a new card.
    reviewed = col.get_card(first_cards[1])
    reviewed.type = 2
    reviewed.queue = 2
    reviewed.due = 42
    reviewed.ivl = 23
    reviewed.factor = 2750
    reviewed.reps = 7
    reviewed.lapses = 2
    reviewed.flags = 3
    col.update_card(reviewed)

    second_cards = second.card_ids()
    col.sched.suspend_cards([second_cards[0]])

    # Anki's note-removal operation creates graves for the note and its cards.
    removed = add_note(
        col,
        deck_id,
        ["Removed note", "Removed back", "Creates graves"],
        ["removed-fixture-note"],
    )
    col.remove_notes([removed.id])

    assert col.note_count() == 2
    assert col.card_count() == 4
    assert col.db.scalar("select count(*) from revlog") >= 1
    assert col.db.scalar("select count(*) from graves") >= 3


def export_fixtures(col: Collection) -> None:
    for legacy in (True, False):
        stem = "legacy" if legacy else "latest"
        apkg_path = FIXTURE_DIR / f"{stem}.apkg"
        exported = col.export_anki_package(
            out_path=str(apkg_path),
            options=ExportAnkiPackageOptions(
                with_scheduling=True,
                with_deck_configs=True,
                with_media=True,
                legacy=legacy,
            ),
            limit=None,  # Whole collection, including the filtered deck.
        )
        assert exported == 2, f"unexpected APKG note count: {exported}"
        col.export_collection_package(
            str(FIXTURE_DIR / f"{stem}.colpkg"),
            include_media=True,
            legacy=legacy,
        )
        # COLPKG export closes the collection at the backend boundary.
        col.reopen()


def inspect_archive(path: Path) -> list[str]:
    assert path.is_file(), f"missing fixture: {path}"
    assert path.stat().st_size > 0, f"empty fixture: {path}"
    assert zipfile.is_zipfile(path), f"not a ZIP archive: {path}"
    with zipfile.ZipFile(path) as archive:
        assert archive.testzip() is None, f"corrupt member in {path}"
        names = archive.namelist()
    expected_db = "collection.anki21" if path.stem == "legacy" else "collection.anki21b"
    assert expected_db in names, f"{expected_db} absent from {path}: {names}"
    assert "collection.anki2" in names, f"compatibility database absent from {path}"
    assert "media" in names, f"media map absent from {path}"
    numbered_media = [name for name in names if name.isdigit()]
    assert len(numbered_media) >= 2, f"binary media absent from {path}: {names}"
    return names


def verify_apkg_import(path: Path, work_dir: Path) -> None:
    """Use Anki's importer as an independent check of both APKG formats."""
    target = Collection(str(work_dir / f"{path.stem}-import.anki2"))
    try:
        target.import_anki_package(
            ImportAnkiPackageRequest(
                package_path=str(path),
                options=ImportAnkiPackageOptions(
                    with_scheduling=True,
                    with_deck_configs=True,
                ),
            )
        )
        assert target.note_count() == 2
        assert target.card_count() == 4
        assert target.models.by_name(MODEL_NAME) is not None
        assert target.decks.by_name(NORMAL_DECK_NAME) is not None
        # Anki's APKG importer omits filtered decks; COLPKG retains this one.
        assert target.media.have(PNG_NAME)
        assert target.media.have(WAV_NAME)
        assert target.db.scalar("select count(*) from revlog") >= 1
    finally:
        target.close()


def main() -> None:
    installed_version = importlib.metadata.version("anki")
    if installed_version != EXPECTED_ANKI_VERSION:
        raise RuntimeError(
            f"Expected {ANKI_REQUIREMENT} (metadata {EXPECTED_ANKI_VERSION}), "
            f"found {installed_version}. Install the pinned requirement first."
        )

    FIXTURE_DIR.mkdir(parents=True, exist_ok=True)
    png = base64.b64decode(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk"
        "+A8AAQUBAScY42YAAAAASUVORK5CYII="
    )
    with tempfile.TemporaryDirectory(prefix=".fixture-work-", dir=FIXTURE_DIR) as temp:
        work_dir = Path(temp)
        col = Collection(str(work_dir / "source.anki2"))
        try:
            add_decks(col)
            add_model(col)
            add_notes_and_scheduling(col)
            col.media.write_data(PNG_NAME, png)
            col.media.write_data(WAV_NAME, tone_wav())
            export_fixtures(col)
        finally:
            col.close()

        for suffix in ("apkg", "colpkg"):
            for stem in ("legacy", "latest"):
                path = FIXTURE_DIR / f"{stem}.{suffix}"
                names = inspect_archive(path)
                print(f"{path.name}: {path.stat().st_size} bytes; entries: {names}")

        verify_apkg_import(FIXTURE_DIR / "legacy.apkg", work_dir)
        verify_apkg_import(FIXTURE_DIR / "latest.apkg", work_dir)

    print(f"Generated four fixtures with {ANKI_REQUIREMENT}; both APKG files re-imported successfully.")


if __name__ == "__main__":
    main()

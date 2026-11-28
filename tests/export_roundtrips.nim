## Export official fixtures through nimanki for independent Anki validation.
import std/os
import nimanki/package/[apkg, colpkg]

createDir("tests/outputs")
for name in ["legacy", "latest"]:
  writeApkg(readApkg("tests/fixtures/" & name & ".apkg"),
    "tests/outputs/" & name & ".apkg")
  writeColpkg(readColpkg("tests/fixtures/" & name & ".colpkg"),
    "tests/outputs/" & name & ".colpkg")

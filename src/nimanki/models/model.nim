## Note-model constructors.

import std/json
import ../types
import ./card_template

proc newModel*(name: string, id = ModelId(0)): NoteModel =
  ## Construct a normal model with Anki's standard LaTeX delimiters.
  NoteModel(
    id: id, name: name, sortField: 0,
    latexPre: "\\documentclass[12pt]{article}\n\\special{papersize=3in,5in}\n\\usepackage[utf8]{inputenc}\n\\usepackage{amssymb,amsmath}\n\\pagestyle{empty}\n\\setlength{\\parindent}{0in}\n\\begin{document}",
    latexPost: "\\end{document}",
    originalStockKind: 0,
    extra: newJObject()
  )

proc newBasicModel*(name = "Basic", id = ModelId(0)): NoteModel =
  ## Construct Anki's two-field, one-template Basic model.
  result = newModel(name, id)
  result.css = ".card {\n font-family: arial;\n font-size: 20px;\n text-align: center;\n color: black;\n background-color: white;\n}\n"
  result.fields = @[
    newModelField("Front", 0),
    newModelField("Back", 1)
  ]
  result.templates = @[newCardTemplate(
    "Card 1", "{{Front}}",
    "{{FrontSide}}\n\n<hr id=answer>\n\n{{Back}}", 0
  )]
  result.requirements = @[CardRequirement(cardOrd: 0, kind: 1, fieldOrds: @[0'u32])]

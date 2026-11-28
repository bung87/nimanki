## Field and card-template constructors.

import std/json
import ../types

proc newModelField*(name: string, ord = 0): ModelField =
  ## Construct a regular editable model field.
  ModelField(name: name, ord: ord, extra: newJObject())

proc newCardTemplate*(name, questionFormat, answerFormat: string, ord = 0): CardTemplate =
  ## Construct a card template with Anki's standard question/answer formats.
  CardTemplate(name: name, ord: ord, questionFormat: questionFormat,
    answerFormat: answerFormat, extra: newJObject())

## Deck and deck-configuration constructors.

import std/json
import ../types

proc newDeck*(name: string, id = DeckId(0), configId = DeckConfigId(1),
              filtered = false): Deck =
  ## Construct a normal or filtered deck with zeroed study counters.
  Deck(id: id, name: name, configId: configId, filtered: filtered,
    reschedule: filtered, extra: newJObject())

proc newDeckConfig*(name = "Default", id = DeckConfigId(0)): DeckConfig =
  ## Construct a deck configuration using common Anki scheduler defaults.
  DeckConfig(
    id: id, name: name,
    learnSteps: @[1.0'f32, 10.0],
    relearnSteps: @[10.0'f32],
    newPerDay: 20,
    reviewsPerDay: 200,
    initialEase: 2.5,
    easyMultiplier: 1.3,
    hardMultiplier: 1.2,
    lapseMultiplier: 0.0,
    intervalMultiplier: 1.0,
    maximumReviewInterval: 36500,
    minimumLapseInterval: 1,
    graduatingIntervalGood: 1,
    graduatingIntervalEasy: 4,
    leechThreshold: 8,
    capAnswerTimeToSecs: 60,
    desiredRetention: 0.9,
    waitForAudio: true,
    extra: newJObject()
  )

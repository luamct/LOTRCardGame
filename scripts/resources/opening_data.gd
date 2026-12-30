class_name OpeningData
extends Resource

# A game that starts with chosen cards on top of the decks, so that a guided game
# (the tutorial) always goes the same way. The rest of each deck stays shuffled by the
# game's seed. A game with an opening offers no mulligan: the hand is part of it.

# The first player's deck, from the top: the starting hand, then what each round draws
@export var draws: Array[String]
# The encounter deck, from the top, once the first quest stage is set up: what is
# revealed and dealt as shadow cards, in order
@export var encounters: Array[String]

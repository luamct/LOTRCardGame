class_name Lesson
extends RefCounted

# One thing the coach explains: when it comes up, the pages it says, and what the player
# is asked to do afterwards. Lessons are data; Coach decides when to show them.

var id: StringName
# What brings it up: {"event": type} for an event the table has just shown, or
# {"decision": kind} for a decision that opens. Also "round", "phase" and "card" (the
# name of the event's card); any other key has to match the event or the decision's context
var on: Dictionary
# One more condition, when `on` isn't enough: func(engine, moment) -> bool, where moment is
# the event or the Decision
var when: Callable
# Each {"text", "title", "targets", "picture", "spot", "outcomes"}: only the text is required.
#   text     *words* between asterisks are written in gold
#   targets  what is lit up while the rest darkens (Coach.outlines_of)
#   picture  the name of a card shown large, with `spot`, a Rect2 of its art in fractions
#            of its width and height, framed
#   outcomes under the text, what each comparison brings: {"more", "less", "then", "good"},
#            the first two in CoachBubble.STAT_ICONS
var pages: Array = []
# {"text", "targets"}: a note that stays while the player decides. With "allow", only that
# answer is taken, and "why" says so to a player who tries another:
#   {"play": name}, {"activate": name}, {"pass": true},
#   {"cards": [names]} or {"respond": name}
# With "skip", the table gives that answer by itself: something left for later
var task: Dictionary = {}
# First-time tips this lesson makes unnecessary
var teaches: Array = []

func _init(lesson_id: StringName, trigger: Dictionary, said: Array, asked: Dictionary = {}, condition: Callable = Callable(), covers: Array = []) -> void:
	id = lesson_id
	on = trigger
	pages = said
	task = asked
	when = condition
	teaches = covers

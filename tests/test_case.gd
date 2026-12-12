class_name TestCase
extends RefCounted

var failures: Array[String] = []

func before_each() -> void:
	pass

func fail(message: String) -> void:
	failures.append(message)

func assert_true(value: bool, message: String = "") -> void:
	if not value:
		fail("expected true. %s" % message)

func assert_false(value: bool, message: String = "") -> void:
	if value:
		fail("expected false. %s" % message)

func assert_eq(actual: Variant, expected: Variant, message: String = "") -> void:
	if typeof(actual) != typeof(expected) or actual != expected:
		fail("expected %s, got %s. %s" % [var_to_str(expected), var_to_str(actual), message])

func assert_ne(actual: Variant, unexpected: Variant, message: String = "") -> void:
	if typeof(actual) == typeof(unexpected) and actual == unexpected:
		fail("did not expect %s. %s" % [var_to_str(actual), message])

func assert_null(value: Variant, message: String = "") -> void:
	if value != null:
		fail("expected null, got %s. %s" % [var_to_str(value), message])

func assert_not_null(value: Variant, message: String = "") -> void:
	if value == null:
		fail("expected a value, got null. %s" % message)

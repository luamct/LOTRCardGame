extends TestCase

func test_assertions_pass() -> void:
	assert_eq(1 + 1, 2)
	assert_true(true)
	assert_null(null)

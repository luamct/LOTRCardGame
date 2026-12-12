class_name TestRunner
extends Node

## Runner de testes headless. Rode com:
##   godot --headless --path . tests/run.tscn
## Sai com codigo 0 se tudo passa, 1 se algo falha.

var _total: int = 0
var _failed: int = 0
var _current_suite: String = ""

func suite(suite_name: String) -> void:
	_current_suite = suite_name
	print("\n── %s" % suite_name)

func check(label: String, got: Variant, expected: Variant) -> void:
	_total += 1
	if _equals(got, expected):
		print("  ok   %s" % label)
	else:
		_failed += 1
		print("  FALHA %s" % label)
		print("         esperado: %s" % _show(expected))
		print("         obtido:   %s" % _show(got))

func check_true(label: String, got: bool) -> void:
	check(label, got, true)

## Para bugs ainda nao corrigidos: registra a divergencia sem quebrar a suite.
func known_bug(label: String, got: Variant, expected: Variant, note: String) -> void:
	_total += 1
	if _equals(got, expected):
		print("  ok   %s  (bug corrigido — troque known_bug por check)" % label)
	else:
		print("  BUG  %s — %s" % [label, note])
		print("         deveria ser: %s | hoje: %s" % [_show(expected), _show(got)])

func _equals(a: Variant, b: Variant) -> bool:
	if a is float or b is float:
		return absf(float(a) - float(b)) < 0.0001
	return a == b

func _show(v: Variant) -> String:
	return "<null>" if v == null else str(v)

func finish() -> void:
	var passed := _total - _failed
	print("\n%s" % "".lpad(46, "─"))
	if _failed == 0:
		print("%d/%d asserções passaram" % [passed, _total])
	else:
		print("%d/%d passaram, %d FALHARAM" % [passed, _total, _failed])
	get_tree().quit(1 if _failed > 0 else 0)

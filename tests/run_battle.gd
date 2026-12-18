extends SceneTree


func _initialize() -> void:
	var runner := McpTestRunner.new()
	var result := runner.run_suites([preload("res://tests/test_p1_foundation.gd").new(),
		preload("res://tests/test_p2_battle.gd").new()])
	print(JSON.stringify(result))
	quit(0 if result.failed == 0 and result.suite_count == 2 else 1)

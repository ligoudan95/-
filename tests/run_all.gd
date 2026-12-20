extends SceneTree


func _initialize() -> void:
	var suites := [preload("res://tests/test_p1_foundation.gd").new(),
		preload("res://tests/test_p2_battle.gd").new(),preload("res://tests/test_p3_combat.gd").new(),
		preload("res://tests/test_p4_rescue.gd").new(),preload("res://tests/test_p5_guild.gd").new(),
		preload("res://tests/test_p6_campaign.gd").new(),preload("res://tests/test_p8_release.gd").new()]
	var result := McpTestRunner.new().run_suites(suites)
	print(JSON.stringify(result))
	quit(0 if result.failed==0 and result.skipped==0 and result.suite_count==suites.size() and result.passed>=117 else 1)

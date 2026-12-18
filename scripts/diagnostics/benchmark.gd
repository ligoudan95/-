extends RefCounted

# 仅由显式命令行参数启动，使用独立的测试文件和固定队伍。
const Session = preload("res://scripts/application/rescue_session.gd")
const TEAM := ["char.guard","char.mage","char.ranger","char.priest"]
const SEED_ID := "test.p8.final.0"


static func _commit(r: Session, action: String, args := {}) -> bool:
	return r.commit_guild(Session.Guild.plan(r.state,action,args)).ok


static func _prepare(r: Session) -> bool:
	r.state.campaign_id = SEED_ID
	if not r.abandon(): return false
	for action in ["rest","recruit","witch","depart","withdraw","rest","depart"]:
		var args := {"team":TEAM,"leader":TEAM[2],"meal":"","supplies":{}} if action=="depart" else {}
		if not _commit(r,action,args): return false
	r.state.quest_states[Session.Trip.RUINS].node = "final"
	if not r.deploy("final") or not r.battle.start(): return false
	# 让所有单位等待至第三阶段及第一次召唤，保留全部敌人。
	var b := r.battle
	for step in 200:
		if b.summons >= 2 and not b.actor().enemy: return true
		if not b.execute(b.preview("end"),b.actor().enemy).ok: return false
	return false


static func run(ui, seconds: int) -> void:
	var tree: SceneTree = ui.get_tree()
	await RenderingServer.frame_post_draw
	var boot_ms := Time.get_ticks_msec()
	if not ui.buttons.has("quest") or DisplayServer.get_name()=="headless":
		tree.quit(2)
		return
	print("P8_TITLE_READY ",boot_ms)
	var session := Session.new(ui.save_root)
	if not _prepare(session):
		push_error("P8 最终战准备失败")
		tree.quit(3)
		return
	var start := Time.get_ticks_usec()
	var saved := session.save_slot(1)
	var save_ms := (Time.get_ticks_usec()-start)/1000.0
	start = Time.get_ticks_usec()
	if not saved.ok or not session.load_slot(1).ok:
		push_error("P8 最终战快照不能恢复")
		tree.quit(4)
		return
	var load_ms := (Time.get_ticks_usec()-start)/1000.0
	ui.rescue = session
	ui._resume()
	ui._reset_cursor()
	ui._music()
	await RenderingServer.frame_post_draw
	var transition_ms := (Time.get_ticks_usec()-start)/1000.0
	var b := session.battle
	var frames := PackedInt32Array()
	var memory := []
	var peak_draws := 0
	var next_sample := 0
	var begin := Time.get_ticks_usec()
	var last := begin
	while last-begin < seconds*1000000:
		var n := frames.size()
		ui.cursor = Vector2i(n%12,(n/12)%10)
		ui.mode = "skill" if n%120 < 60 else ""
		ui.skill_key = b.actor().equipped[0] if ui.mode else ""
		ui.queue_redraw()
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		frames.append(now-last)
		last = now
		if now-begin >= next_sample:
			memory.append(OS.get_static_memory_usage())
			peak_draws = maxi(peak_draws,int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
			if memory.size()%30 == 1: print("P8_SAMPLE ",memory.size()-1," ",frames.size())
			next_sample += 1000000
	var raw := FileAccess.open("user://p8_frames_us.csv",FileAccess.WRITE)
	raw.store_line("frame_us")
	for usec in frames: raw.store_line(str(usec))
	raw.close()
	frames.sort()
	var elapsed := (last-begin)/1000000.0
	var fps := frames.size()/elapsed
	var p95 := frames[ceili(frames.size()*0.95)-1]/1000.0
	var ok := fps>=60 and p95<=16.7 and boot_ms<=10000 and transition_ms<=5000
	var report := {"engine":Engine.get_version_info().string,"version":ProjectSettings.get_setting("application/config/version"),
		"seed":SEED_ID,"units":b.units.size(),"wave":b.wave,"round":b.round_number,"size":str(ui.get_window().size),
		"release":not OS.is_debug_build(),"os":OS.get_distribution_name(),"cpu":OS.get_processor_name(),
		"gpu":RenderingServer.get_video_adapter_name(),"driver":RenderingServer.get_current_rendering_driver_name(),
		"frames":frames.size(),"duration_s":elapsed,"fps":fps,"p95_ms":p95,"p99_ms":frames[ceili(frames.size()*0.99)-1]/1000.0,
		"max_ms":frames[-1]/1000.0,"title_ms":boot_ms,"save_ms":save_ms,"load_ms":load_ms,"load_to_draw_ms":transition_ms,
		"draw_calls_max_sample":peak_draws,"engine_bytes_first":memory[0],"engine_bytes_last":memory.back(),
		"engine_bytes_peak_sample":memory.max(),"targets_met":ok}
	var file := FileAccess.open("user://p8_benchmark.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(report,"\t"))
	file.close()
	print("P8_RESULT ",JSON.stringify(report))
	ui.sound.music.stop()
	await tree.create_timer(0.2).timeout
	tree.quit(0 if ok else 5)

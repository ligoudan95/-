extends Node

var music := AudioStreamPlayer.new()
var effects := AudioStreamPlayer.new()
var buttons := AudioStreamPlayer.new()
var theme_id := ""
var sounds := {}
var cue_count := 0
const Settings = preload("res://scripts/infrastructure/player_settings.gd")
const BUTTONS := ["nav","accept","cancel","page","error"]
const SKILL_SOUNDS := {
	"char.guard":["guard","shield","guard","guard","guard"],
	"char.mage":["mage","ice","fire","ice","fire"],
	"char.ranger":["ranger","mark","ranger","ranger","ranger"],
	"char.rogue":["rogue","step","mark","rogue","rogue"],
	"char.priest":["priest","shield","mark","priest","priest"],
}


func _ready() -> void:
	add_child(music)
	add_child(effects)
	add_child(buttons)


func stop_all() -> void:
	music.stop()
	effects.stop()
	buttons.stop()


func preview(values: Dictionary, display: bool) -> void:
	music.volume_linear = values.volume * values.music / 100.0
	effects.volume_linear = values.volume * values.effects / 100.0
	buttons.volume_linear = effects.volume_linear
	if display and DisplayServer.get_name() != "headless":
		var window := get_window()
		window.mode = Window.MODE_FULLSCREEN if values.mode else Window.MODE_WINDOWED
		if not values.mode:
			var screen := DisplayServer.window_get_current_screen()
			window.size = Settings.resolution(values.size,DisplayServer.screen_get_size(screen))
			window.move_to_center()


func score(id: String) -> void:
	if id == theme_id: return
	theme_id = id
	var path := "res://data/audio/%s.ogg" % id
	music.stop()
	if not ResourceLoader.exists(path): return
	var stream := load(path) as AudioStreamOggVorbis
	if stream:
		stream.loop = true
		music.stream = stream
		if DisplayServer.get_name() != "headless": music.play()


static func battle_cue(result: Dictionary) -> String:
	if not result.get("ok",false): return ""
	var hits: Array = result.get("hits",[])
	if hits and not hits.any(func(hit): return hit.hit): return "miss"
	match result.action:
		"skill":
			var key: String = result.get("skill","")
			var variants: Array = SKILL_SOUNDS.get(key.get_basename(),[])
			var slot := key.get_extension().to_int()-1
			return variants[slot] if slot >= 0 and slot < variants.size() else "skill"
		"special","pin": return "alert"
		"cage","device": return "device"
		"exit": return "step"
		"aid","move","attack","potion","end": return result.action
	return "accept"


func cue(id: String) -> void:
	if id.is_empty(): return
	cue_count += 1
	if effects.volume_linear <= 0: return
	if not sounds.has(id):
		var path := "res://data/audio/%s.wav" % id
		if not ResourceLoader.exists(path): return
		sounds[id] = load(path)
	var player := buttons if id in BUTTONS else effects
	player.stream = sounds[id]
	if player.stream and DisplayServer.get_name() != "headless": player.play()

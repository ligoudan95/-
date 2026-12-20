extends Node

var music := AudioStreamPlayer.new()
var effects := AudioStreamPlayer.new()
var theme_id := ""
var sounds := {}
const Settings = preload("res://scripts/infrastructure/player_settings.gd")


func _ready() -> void:
	add_child(music)
	add_child(effects)


func preview(values: Dictionary, display: bool) -> void:
	music.volume_linear = values.volume * values.music / 100.0
	effects.volume_linear = values.volume * values.effects / 100.0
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


func cue(id: String) -> void:
	if effects.volume_linear <= 0: return
	if not sounds.has(id):
		var path := "res://data/audio/%s.wav" % id
		if not ResourceLoader.exists(path): return
		sounds[id] = load(path)
	effects.stream = sounds[id]
	if effects.stream and DisplayServer.get_name() != "headless": effects.play()

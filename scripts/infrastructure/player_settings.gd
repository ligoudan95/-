extends RefCounted

const OPTIONS := {
	"volume":["主音量", 8, 11], "music":["音乐音量", 5, 11], "effects":["音效音量", 8, 11],
	"mode":["窗口模式", 0, ["窗口", "全屏"]],
	"size":["窗口分辨率", 3, ["960 × 540", "1280 × 720", "1600 × 900", "1920 × 1080", "自适应屏幕"]],
	"text":["文字速度", 1, ["慢速", "标准", "立即显示"]],
	"animation":["战斗动画", 0, ["1 ×", "2 ×", "跳过"]],
	"reduce":["减少闪烁", 0, ["关闭", "开启"]]}
const SIZES := [Vector2i(960,540),Vector2i(1280,720),Vector2i(1600,900),Vector2i(1920,1080)]
const ADAPTIVE_SIZE_INDEX := 4


static func resolution(index: int, screen_size := Vector2i.ZERO) -> Vector2i:
	if index == ADAPTIVE_SIZE_INDEX and screen_size.x > 0 and screen_size.y > 0:
		return screen_size
	return SIZES[clampi(index,0,SIZES.size()-1)]
var path: String
var saved := {}
var edit := {}
var damaged := false


func _init(location: String) -> void:
	path = location
	if FileAccess.file_exists(path):
		saved = _read(path)
		damaged = saved.is_empty()
	if saved.is_empty():
		for key in OPTIONS: saved[key] = OPTIONS[key][1]
	revert()


func revert() -> void:
	edit = saved.duplicate()


func _limit(key: String) -> int:
	var options: Variant = OPTIONS[key][2]
	return options if options is int else options.size()


func adjust(key: String, step: int) -> void:
	var n: int = edit[key] + step
	edit[key] = clampi(n,0,10) if OPTIONS[key][2] is int else posmod(n,_limit(key))


func label(key: String) -> String:
	var values: Variant = OPTIONS[key][2]
	return str(edit[key]*10)+"%" if values is int else values[edit[key]]


func _read(source: String) -> Dictionary:
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(source)) != OK: return {}
	var data: Variant = parser.data
	if not data is Dictionary: return {}
	for key in OPTIONS:
		var v: Variant = data.get(key)
		if not v is float or v < 0 or v >= _limit(key) or v != floor(v): return {}
		data[key] = int(v)
	return data


func apply() -> bool:
	var folder := ProjectSettings.globalize_path(path.get_base_dir())
	if DirAccess.make_dir_recursive_absolute(folder) == OK and _commit():
		saved = edit.duplicate()
		damaged = false
		return true
	revert()
	return false


func _commit() -> bool:
	var tmp := path + ".tmp"
	var file := FileAccess.open(tmp,FileAccess.WRITE)
	if not file: return false
	file.store_string(JSON.stringify(edit))
	file.close()
	if _read(tmp) != edit: return false
	if damaged:
		var backup := path + ".damaged." + str(Time.get_unix_time_from_system())
		if DirAccess.copy_absolute(path,backup) != OK: return false
	return DirAccess.rename_absolute(tmp,path) == OK

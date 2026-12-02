class_name MitaModels
extends RefCounted

## Every Mita the game can use. All of them are rigged onto the original skeleton (tools/build_mita_models.py), so the
## walk/sit/lie animations, face blendshapes and cloth physics work for each. Edit "name" here to rename one.
## "intro" is the clip (assets/mita_clips.glb, or "Tired" from her own model) she plays when picked in the menu.
## The Sketchfab models are CC-BY 4.0: keep the "credit" lines (also shown in the picker) and assets/credits/.

const SAVE := "user://mita_model.txt"
const LIST := [
	{"id": "ponytail", "intro": "Hello", "name": "Ponytail Mita", "file": "res://assets/mita.glb", "credit": "Model from the MiSide demo"},
	{"id": "sleepy", "intro": "Tired", "name": "Sleepy Mita", "file": "res://assets/mitas/sleepy.glb", "credit": "by ilyakardailskiy · Sketchfab · CC-BY 4.0"},
	{"id": "long_hair", "intro": "Cheerful", "name": "Long-Haired Mita", "file": "res://assets/mitas/long_hair.glb", "credit": "by JokeTea · Sketchfab · CC-BY 4.0"},
	{"id": "short", "intro": "Ask", "name": "Short-Hair Mita", "file": "res://assets/mitas/short.glb", "credit": "by Ayanokoji031 · Sketchfab · CC-BY 4.0"},
	{"id": "cap", "intro": "Selfie", "name": "Cap Mita", "file": "res://assets/mitas/cap.glb", "credit": "by Ayanokoji031 · Sketchfab · CC-BY 4.0"},
	{"id": "glasses", "intro": "Monitor", "name": "Glasses Mita", "file": "res://assets/mitas/glasses.glb", "credit": "by JokeTea · Sketchfab · CC-BY 4.0"},
	{"id": "bob", "intro": "Oi", "name": "Bob-Cut Mita", "file": "res://assets/mitas/bob.glb", "credit": "by JokeTea · Sketchfab · CC-BY 4.0"},
	{"id": "twin_tails", "intro": "Gift", "name": "Twin-Tails Mita", "file": "res://assets/mitas/twin_tails.glb", "credit": "by JokeTea · Sketchfab · CC-BY 4.0"},
	{"id": "hairclip", "intro": "Wait", "name": "Hairclip Mita", "file": "res://assets/mitas/hairclip.glb", "credit": "by JokeTea · Sketchfab · CC-BY 4.0"},
]


static func index_of(id: String) -> int:
	for i in LIST.size():
		if LIST[i]["id"] == id:
			return i
	return 0


static func has_saved() -> bool:
	return FileAccess.file_exists(SAVE)


static func selected() -> Dictionary:
	var id := ""
	if has_saved():
		id = FileAccess.get_file_as_string(SAVE).strip_edges()
	return LIST[index_of(id)]


static func save(id: String) -> void:
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	if f:
		f.store_string(id)

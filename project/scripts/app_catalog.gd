class_name AppCatalog
extends RefCounted

const PRIORITY_IDS := [
	"alacritty", "kitty", "powershell", "chromium", "chrome", "firefox", "msedge", "code", "antigravity-ide",
	"blender", "notepad", "btop", "thunar", "dolphin", "nautilus", "pcmanfm",
	"gimp", "audacity", "easyeffects", "com.github.wwmm.easyeffects", "obs", "mspaint",
]

const PALETTE := [
	Color(0.92, 0.42, 0.56),
	Color(0.36, 0.68, 0.90),
	Color(0.45, 0.78, 0.62),
	Color(0.86, 0.62, 0.36),
	Color(0.64, 0.52, 0.88),
	Color(0.84, 0.48, 0.72),
]

static var _cached_apps: Array[Dictionary] = []
static var _icon_cache := {}
static var _term_bin := ""


static func get_apps() -> Array[Dictionary]:
	if not _cached_apps.is_empty():
		return _cached_apps

	var by_id := {}
	if OS.get_name() == "Windows":
		_discover_windows_apps(by_id)
	else:
		_term_bin = _detect_terminal()
		var dirs := ["/usr/share/applications", OS.get_environment("HOME") + "/.local/share/applications"]

		for dpath in dirs:
			var dir := DirAccess.open(dpath)
			if not dir:
				continue
			dir.list_dir_begin()
			var fn := dir.get_next()
			while fn != "":
				if not dir.current_is_dir() and fn.ends_with(".desktop"):
					var entry := _parse_desktop(dpath + "/" + fn, fn.get_basename())
					if not entry.is_empty():
						by_id[entry["id"]] = entry
				fn = dir.get_next()
			dir.list_dir_end()

	var ranked: Array[Dictionary] = []
	var used := {}
	for pid in PRIORITY_IDS:
		if by_id.has(pid) and not used.has(pid):
			ranked.append(by_id[pid])
			used[pid] = true

	var rest: Array[Dictionary] = []
	for k in by_id:
		if not used.has(k):
			rest.append(by_id[k])
	rest.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["name"]).nocasecmp_to(str(b["name"])) < 0)
	ranked.append_array(rest)

	for i in range(ranked.size()):
		ranked[i]["color"] = PALETTE[i % PALETTE.size()]

	_cached_apps = ranked
	return _cached_apps


static func get_icon_texture(icon_name: String) -> Texture2D:
	if icon_name.is_empty():
		return null
	if _icon_cache.has(icon_name):
		return _icon_cache[icon_name]
	var path := _resolve_icon_path(icon_name)
	var tex: Texture2D = null
	if not path.is_empty():
		var img := Image.load_from_file(path)
		if img and not img.is_empty():
			tex = ImageTexture.create_from_image(img)
	_icon_cache[icon_name] = tex
	return tex


static func _detect_terminal() -> String:
	for t in ["alacritty", "kitty", "foot", "wezterm", "xterm"]:
		var out := []
		if OS.execute("which", [t], out) == 0:
			return t
	return "xterm"


static func _parse_desktop(path: String, app_id: String) -> Dictionary:
	var txt := FileAccess.get_file_as_string(path)
	if txt.is_empty():
		return {}
	var in_main := false
	var app_type := ""
	var name := ""
	var exec_line := ""
	var icon := ""
	var terminal := false
	var no_disp := false

	for raw_line in txt.split("\n"):
		var line := raw_line.strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		if line.begins_with("["):
			in_main = (line == "[Desktop Entry]")
			continue
		if not in_main:
			continue
		var eq := line.find("=")
		if eq <= 0:
			continue
		var k := line.substr(0, eq).strip_edges()
		var v := line.substr(eq + 1).strip_edges()
		if k == "Type": app_type = v
		elif k == "Name": name = v
		elif k == "Exec": exec_line = v
		elif k == "Icon": icon = v
		elif k == "Terminal": terminal = (v.to_lower() == "true")
		elif k == "NoDisplay" or k == "Hidden":
			if v.to_lower() == "true":
				no_disp = true

	if no_disp or app_type != "Application" or name.is_empty() or exec_line.is_empty():
		return {}

	var cmd := _split_exec(exec_line)
	if cmd.is_empty():
		return {}
	if terminal:
		var wrapped := PackedStringArray([_term_bin, "-e"])
		wrapped.append_array(cmd)
		cmd = wrapped

	return {
		"id": app_id.to_lower(),
		"name": name,
		"cmd": cmd,
		"icon": icon,
		"terminal": terminal,
	}


static func _split_exec(line: String) -> PackedStringArray:
	var args := PackedStringArray()
	var cur := ""
	var in_quote := ""
	var i := 0
	while i < line.length():
		var c := line[i]
		if in_quote.is_empty():
			if c == "\"" or c == "'":
				in_quote = c
			elif c == " " or c == "\t":
				if not cur.is_empty():
					if not cur.begins_with("%") and not cur.begins_with("@@"):
						args.append(cur)
					cur = ""
			else:
				cur += c
		else:
			if c == in_quote:
				in_quote = ""
			elif c == "\\" and in_quote == "\"" and i + 1 < line.length():
				i += 1
				cur += line[i]
			else:
				cur += c
		i += 1
	if not cur.is_empty() and not cur.begins_with("%") and not cur.begins_with("@@"):
		args.append(cur)
	return args


static func _resolve_icon_path(icon_name: String) -> String:
	if OS.get_name() == "Windows":
		var norm := icon_name.replace("\\", "/")
		var ext := norm.get_extension().to_lower()
		if ext in ["png", "jpg", "jpeg", "webp", "svg"] and FileAccess.file_exists(norm):
			return norm
		if FileAccess.file_exists(norm):
			var icon_dir := OS.get_user_data_dir().path_join("app_icons")
			DirAccess.make_dir_recursive_absolute(icon_dir)
			var out_png := icon_dir.path_join("%s_%x.png" % [norm.get_file().get_basename().to_lower(), norm.hash()])
			if FileAccess.file_exists(out_png):
				return out_png
			var bridge_exe := ProjectSettings.globalize_path("res://bin/miside_app_bridge.exe")
			if FileAccess.file_exists(bridge_exe):
				var dummy := []
				OS.execute(bridge_exe, ["--extract-icon", norm, out_png], dummy, true)
				if FileAccess.file_exists(out_png):
					return out_png
		return ""
	if icon_name.begins_with("/") and FileAccess.file_exists(icon_name):
		return icon_name
	var bases := [
		OS.get_environment("HOME") + "/.local/share/icons/hicolor",
		"/usr/share/icons/hicolor",
	]
	for b in bases:
		for sz in ["64x64", "48x48", "128x128", "256x256", "32x32", "scalable"]:
			for ext in ["png", "svg"]:
				var p := "%s/%s/apps/%s.%s" % [b, sz, icon_name, ext]
				if FileAccess.file_exists(p):
					return p
	for ext in ["png", "svg"]:
		var px := "/usr/share/pixmaps/%s.%s" % [icon_name, ext]
		if FileAccess.file_exists(px):
			return px
	return ""


static func _win_find_in_path(exe_name: String) -> String:
	for p in OS.get_environment("PATH").split(";"):
		if p.is_empty():
			continue
		var cand := p.path_join(exe_name)
		if FileAccess.file_exists(cand):
			return cand
	return ""


static func _win_find_first(cands: Array[String], path_fallback := "") -> String:
	for c in cands:
		if not c.is_empty() and FileAccess.file_exists(c):
			return c
	if not path_fallback.is_empty():
		return _win_find_in_path(path_fallback)
	return ""


static func _win_find_glob_subdir(parent_dir: String, prefix: String, rel_exe: String) -> String:
	if parent_dir.is_empty() or not DirAccess.dir_exists_absolute(parent_dir):
		return ""
	var d := DirAccess.open(parent_dir)
	if not d:
		return ""
	d.list_dir_begin()
	var best := ""
	var fn := d.get_next()
	while fn != "":
		if d.current_is_dir() and not fn.begins_with(".") and fn.to_lower().begins_with(prefix.to_lower()):
			var cand := parent_dir.path_join(fn).path_join(rel_exe)
			if FileAccess.file_exists(cand):
				best = cand
		fn = d.get_next()
	d.list_dir_end()
	return best


static func _discover_windows_apps(by_id: Dictionary) -> void:
	var pf := OS.get_environment("ProgramFiles")
	var pf86 := OS.get_environment("ProgramFiles(x86)")
	var local_app := OS.get_environment("LOCALAPPDATA")
	var sys_root := OS.get_environment("SystemRoot")
	if sys_root.is_empty():
		sys_root = "C:/Windows"
	var sys32 := sys_root.path_join("System32")

	var add_app := func(id: String, name: String, exe: String, extra_args: Array = [], terminal := false) -> void:
		if exe.is_empty() or not FileAccess.file_exists(exe) or by_id.has(id):
			return
		var cmd := PackedStringArray([exe])
		for a in extra_args:
			cmd.append(str(a))
		by_id[id] = {
			"id": id,
			"name": name,
			"cmd": cmd,
			"icon": exe,
			"terminal": terminal,
		}

	var ps_exe := _win_find_first([sys32.path_join("WindowsPowerShell/v1.0/powershell.exe")], "powershell.exe")
	add_app.call("powershell", "PowerShell", ps_exe, ["-NoExit"], true)

	var chrome_exe := _win_find_first([
		pf.path_join("Google/Chrome/Application/chrome.exe"),
		pf86.path_join("Google/Chrome/Application/chrome.exe"),
		local_app.path_join("Google/Chrome/Application/chrome.exe"),
	], "chrome.exe")
	add_app.call("chrome", "Google Chrome", chrome_exe, ["--new-window"])

	var ff_exe := _win_find_first([
		pf.path_join("Mozilla Firefox/firefox.exe"),
		pf86.path_join("Mozilla Firefox/firefox.exe"),
	], "firefox.exe")
	add_app.call("firefox", "Firefox", ff_exe, ["--new-instance", "--no-remote"])

	var edge_exe := _win_find_first([
		pf86.path_join("Microsoft/Edge/Application/msedge.exe"),
		pf.path_join("Microsoft/Edge/Application/msedge.exe"),
		local_app.path_join("Microsoft/Edge/Application/msedge.exe"),
	], "msedge.exe")
	add_app.call("msedge", "Microsoft Edge", edge_exe, ["--new-window"])

	var code_exe := _win_find_first([
		local_app.path_join("Programs/Microsoft VS Code/Code.exe"),
		pf.path_join("Microsoft VS Code/Code.exe"),
	], "Code.exe")
	add_app.call("code", "VS Code", code_exe, ["--new-window"])

	var blender_exe := _win_find_glob_subdir(pf.path_join("Blender Foundation"), "Blender", "blender.exe")
	if blender_exe.is_empty():
		blender_exe = _win_find_in_path("blender.exe")
	add_app.call("blender", "Blender", blender_exe)

	var notepad_exe := _win_find_first([sys32.path_join("notepad.exe"), sys_root.path_join("notepad.exe")], "notepad.exe")
	add_app.call("notepad", "Notepad", notepad_exe)

	var obs_exe := _win_find_first([pf.path_join("obs-studio/bin/64bit/obs64.exe")], "obs64.exe")
	add_app.call("obs", "OBS Studio", obs_exe)

	var paint_exe := _win_find_first([sys32.path_join("mspaint.exe")], "mspaint.exe")
	add_app.call("mspaint", "Paint", paint_exe)

	var cmd_exe := _win_find_first([sys32.path_join("cmd.exe")], "cmd.exe")
	add_app.call("cmd", "Command Prompt", cmd_exe, ["/K"], true)

	var gimp_exe := _win_find_glob_subdir(pf, "GIMP", "bin/gimp-2.10.exe")
	if gimp_exe.is_empty():
		gimp_exe = _win_find_glob_subdir(pf, "GIMP", "bin/gimp-3.0.exe")
	add_app.call("gimp", "GIMP", gimp_exe)

	var aud_exe := _win_find_first([pf.path_join("Audacity/Audacity.exe"), pf86.path_join("Audacity/Audacity.exe")])
	add_app.call("audacity", "Audacity", aud_exe)

	var vlc_exe := _win_find_first([pf.path_join("VideoLAN/VLC/vlc.exe"), pf86.path_join("VideoLAN/VLC/vlc.exe")])
	add_app.call("vlc", "VLC Media Player", vlc_exe)

	var word_exe := _win_find_first([pf.path_join("Microsoft Office/root/Office16/WINWORD.EXE"), pf86.path_join("Microsoft Office/root/Office16/WINWORD.EXE")])
	add_app.call("winword", "Word", word_exe)

	var excel_exe := _win_find_first([pf.path_join("Microsoft Office/root/Office16/EXCEL.EXE"), pf86.path_join("Microsoft Office/root/Office16/EXCEL.EXE")])
	add_app.call("excel", "Excel", excel_exe)

	var ppt_exe := _win_find_first([pf.path_join("Microsoft Office/root/Office16/POWERPNT.EXE"), pf86.path_join("Microsoft Office/root/Office16/POWERPNT.EXE")])
	add_app.call("powerpnt", "PowerPoint", ppt_exe)

	# Also discover user Start Menu desktop shortcuts (.lnk -> .exe)
	if not ps_exe.is_empty():
		var ps_script := (
			"$sh = New-Object -ComObject WScript.Shell; " +
			"$roots = @($env:APPDATA + '\\Microsoft\\Windows\\Start Menu\\Programs', $env:ProgramData + '\\Microsoft\\Windows\\Start Menu\\Programs'); " +
			"$seen = @{}; " +
			"foreach ($r in $roots) { if (-not (Test-Path $r)) { continue }; " +
			"Get-ChildItem -Path $r -Filter '*.lnk' -Recurse -ErrorAction SilentlyContinue | ForEach-Object { " +
			"try { $sc = $sh.CreateShortcut($_.FullName); $t = $sc.TargetPath; " +
			"if ($t -and $t.ToLower().EndsWith('.exe') -and (Test-Path $t)) { " +
			"$bn = $_.BaseName; $low = $bn.ToLower(); " +
			"if ($low -notmatch 'uninst|setup|update|repair|readme|help|manual|remove|cmd|bash' -and -not $seen.ContainsKey($low)) { " +
			"$seen[$low] = $true; Write-Output ($bn + '|' + $t) } } } catch {} } } | Select-Object -First 24"
		)
		var out := []
		if OS.execute(ps_exe, ["-NoProfile", "-NonInteractive", "-Command", ps_script], out, true) == 0 and not out.is_empty():
			for line in str(out[0]).split("\n"):
				var trimmed := line.strip_edges()
				var sep := trimmed.find("|")
				if sep <= 0:
					continue
				var label := trimmed.substr(0, sep).strip_edges()
				var target := trimmed.substr(sep + 1).strip_edges().replace("\\", "/")
				var cid := label.to_lower().replace(" ", "-")
				var base_id := target.get_file().get_basename().to_lower()
				if by_id.has(base_id) or by_id.has(cid):
					continue
				if base_id in ["msiexec", "control", "mstsc", "charmap"]:
					continue
				add_app.call(cid, label, target)

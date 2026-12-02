class_name MisideTheme
extends RefCounted

# Shared MiSide UI tokens (derived from FastMenu.prefab & MiSide UI palette + 4/8pt scale)
const BG_PLUM := Color(0.145, 0.024, 0.157, 0.93)
const BG_HEADER := Color(0.205, 0.055, 0.225, 0.96)
const SURFACE_CARD := Color(0.245, 0.095, 0.275, 0.90)
const SURFACE_HOVER := Color(0.355, 0.155, 0.395, 0.95)
const SURFACE_PRESSED := Color(0.460, 0.180, 0.495, 0.98)

const BORDER_SUBTLE := Color(0.660, 0.159, 0.579, 0.72)
const BORDER_BRIGHT := Color(1.000, 0.353, 0.880, 0.95)
const HAIRLINE_LIGHT := Color(1.000, 0.860, 0.960, 0.14)

const ACCENT_PINK := Color(1.000, 0.353, 0.880, 1.0)
const ACCENT_SOFT := Color(0.966, 0.627, 1.000, 0.32)
const TEXT_PRIMARY := Color(0.985, 0.945, 0.980, 1.0)
const TEXT_ROSE := Color(0.992, 0.722, 0.973, 1.0)
const TEXT_MUTED := Color(0.780, 0.560, 0.780, 1.0)
const STATUS_ONLINE := Color(0.420, 0.920, 0.680, 1.0)

const SPACE_SM := 4
const SPACE_MD := 8
const PAD_OUTER := 16
const RADIUS_OUTER := 16
const RADIUS_INNER := 8

const FONT_MAIN_PATH := "res://assets/fonts/font.ttf"
const FONT_BOLD_PATH := "res://assets/fonts/oswald_bold.ttf"
const TEX_MITA_ICON := "res://assets/ui/mitaicon.png"
const TEX_BACK_ARROW := "res://assets/ui/back_arrow.png"
const TEX_NEXT := "res://assets/ui/icon_next.png"
const TEX_SPINNER := "res://assets/ui/circleloading_256.png"
const SFX_CLICK := "res://assets/audio/ui_click.ogg"
const SFX_TOGGLE := "res://assets/audio/ui_toggle.ogg"

static var _font_main: Font
static var _font_tabular: FontVariation
static var _click_stream: AudioStream
static var _toggle_stream: AudioStream


static func get_font() -> Font:
	if not _font_main and ResourceLoader.exists(FONT_MAIN_PATH):
		_font_main = load(FONT_MAIN_PATH) as Font
	return _font_main


static func get_tabular_font() -> Font:
	if not _font_tabular:
		var base := get_font()
		if base:
			var fv := FontVariation.new()
			fv.base_font = base
			fv.opentype_features = {"tnum": 1}
			_font_tabular = fv
	return _font_tabular if _font_tabular else get_font()


static func make_box(bg: Color, border: Color = BORDER_SUBTLE, radius: int = RADIUS_OUTER, border_w: int = 2, pad_h: int = PAD_OUTER, pad_v: int = PAD_OUTER) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	sb.anti_aliasing = true
	return sb


static func style_label(lbl: Label, size: int = 14, col: Color = TEXT_PRIMARY, tabular: bool = false) -> Label:
	var f := get_tabular_font() if tabular else get_font()
	if f:
		lbl.add_theme_font_override("font", f)
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_color_override("font_color", col)
	return lbl


static func style_line_edit(le: LineEdit, size: int = 13) -> LineEdit:
	var f := get_font()
	if f:
		le.add_theme_font_override("font", f)
	le.add_theme_font_size_override("font_size", size)
	le.add_theme_color_override("font_color", TEXT_PRIMARY)
	le.add_theme_color_override("font_placeholder_color", TEXT_MUTED)
	le.add_theme_stylebox_override("normal", make_box(SURFACE_CARD, BORDER_SUBTLE, RADIUS_INNER, 1, 8, 6))
	le.add_theme_stylebox_override("focus", make_box(SURFACE_HOVER, BORDER_BRIGHT, RADIUS_INNER, 1, 8, 6))
	return le


static func play_click(audio: AudioStreamPlayer, is_toggle: bool = false) -> void:
	if not audio:
		return
	if is_toggle:
		if not _toggle_stream and ResourceLoader.exists(SFX_TOGGLE):
			_toggle_stream = load(SFX_TOGGLE) as AudioStream
		if _toggle_stream:
			audio.stream = _toggle_stream
			audio.play()
			return
	if not _click_stream and ResourceLoader.exists(SFX_CLICK):
		_click_stream = load(SFX_CLICK) as AudioStream
	if _click_stream:
		audio.stream = _click_stream
		audio.play()

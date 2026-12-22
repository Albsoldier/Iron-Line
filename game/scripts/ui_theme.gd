## Iron Line's interface style (Phase 12, docs/PHASE_12_UI_POLISH.md): one palette,
## one Theme for every Control in the game window, and small factories for the parts
## the screens share (panels, headings, buttons, tags, section titles).
##   const UI := preload("res://scripts/ui_theme.gd")
##   get_window().theme = UI.theme()      (main.gd, once)
## Dark charcoal surfaces, olive accents, off-white text, thin metal-grey edges.
extends RefCounted

# --- Palette ------------------------------------------------------------------------

const BG := Color(0.075, 0.08, 0.075, 0.94)        # panels
const BG_SOFT := Color(0.11, 0.12, 0.105, 0.96)    # buttons, rows
const BG_HOVER := Color(0.16, 0.175, 0.145, 1.0)
const BG_DEEP := Color(0.035, 0.04, 0.035, 0.86)   # full-screen dimming
const EDGE := Color(0.34, 0.36, 0.33, 0.9)          # metal edge
const EDGE_SOFT := Color(0.24, 0.255, 0.235, 0.9)
const OLIVE := Color(0.47, 0.54, 0.29)               # accent
const OLIVE_BRIGHT := Color(0.64, 0.72, 0.4)
const OLIVE_DARK := Color(0.27, 0.31, 0.17, 1.0)
const INK := Color(0.93, 0.92, 0.86)                 # text
const DIM := Color(0.66, 0.66, 0.6)
const FAINT := Color(0.45, 0.46, 0.42)
const WARN := Color(0.95, 0.68, 0.25)                # low ammunition, notices
const DANGER := Color(0.92, 0.33, 0.26)              # low health, empty
const GOLD := Color(0.98, 0.82, 0.42)                # you, ranks, XP
const ALLY := Color(0.58, 0.8, 0.5)
const ENEMY := Color(0.93, 0.5, 0.4)

## Text sizes at the 1280x720 base (the window scales everything: canvas_items).
const SIZE_SMALL := 13
const SIZE_BODY := 16
const SIZE_BUTTON := 17
const SIZE_HEADING := 24
const SIZE_TITLE := 40

static var _theme: Theme


static func box(bg: Color, edge := Color(0, 0, 0, 0), border := 0, radius := 2, pad := Vector2(10, 6)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = edge
	s.set_border_width_all(border)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad.x
	s.content_margin_right = pad.x
	s.content_margin_top = pad.y
	s.content_margin_bottom = pad.y
	s.anti_aliasing = false
	return s


## The game-wide Theme (built once).
static func theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font_size = SIZE_BODY
	t.set_color("font_color", "Label", INK)

	# Buttons: charcoal with a metal edge; olive when pressed or chosen.
	var normal := box(BG_SOFT, EDGE_SOFT, 1, 2, Vector2(14, 7))
	var hover := box(BG_HOVER, OLIVE, 1, 2, Vector2(14, 7))
	var pressed := box(OLIVE_DARK, OLIVE_BRIGHT, 1, 2, Vector2(14, 7))
	var disabled := box(Color(0.07, 0.075, 0.07, 0.85), Color(0.18, 0.19, 0.17, 0.9), 1, 2, Vector2(14, 7))
	var focus := box(Color(0, 0, 0, 0), OLIVE_BRIGHT, 2, 2)
	for type in ["Button", "OptionButton", "CheckButton"]:
		t.set_stylebox("normal", type, normal)
		t.set_stylebox("hover", type, hover)
		t.set_stylebox("pressed", type, pressed)
		t.set_stylebox("hover_pressed", type, pressed)
		t.set_stylebox("disabled", type, disabled)
		t.set_stylebox("focus", type, focus)
		t.set_color("font_color", type, INK)
		t.set_color("font_hover_color", type, Color.WHITE)
		t.set_color("font_pressed_color", type, Color.WHITE)
		t.set_color("font_hover_pressed_color", type, Color.WHITE)
		t.set_color("font_focus_color", type, INK)
		t.set_color("font_disabled_color", type, FAINT)
		t.set_font_size("font_size", type, SIZE_BUTTON)
	# Check boxes: plain text, no plate.
	var clear := box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 0, Vector2(4, 4))
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		t.set_stylebox(state, "CheckBox", clear)
	t.set_stylebox("focus", "CheckBox", focus)
	t.set_color("font_color", "CheckBox", INK)
	t.set_color("font_hover_color", "CheckBox", Color.WHITE)
	t.set_color("font_pressed_color", "CheckBox", INK)
	t.set_icon("unchecked", "CheckBox", _check_icon(false))
	t.set_icon("checked", "CheckBox", _check_icon(true))
	t.set_icon("unchecked_disabled", "CheckBox", _check_icon(false))
	t.set_icon("checked_disabled", "CheckBox", _check_icon(true))

	# Panels.
	var panel := box(BG, EDGE, 1, 3, Vector2(22, 18))
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_stylebox("panel", "Panel", panel)

	# Sliders and bars: a dark track, an olive fill.
	var track := box(Color(0.02, 0.025, 0.02, 0.9), EDGE_SOFT, 1, 2, Vector2(0, 3))
	var fill := box(OLIVE, Color(0, 0, 0, 0), 0, 2, Vector2(0, 3))
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", box(OLIVE_BRIGHT, Color(0, 0, 0, 0), 0, 2, Vector2(0, 3)))
	t.set_stylebox("background", "ProgressBar", box(Color(0.02, 0.025, 0.02, 0.85), EDGE_SOFT, 1, 2, Vector2(0, 0)))
	t.set_stylebox("fill", "ProgressBar", box(OLIVE, Color(0, 0, 0, 0), 0, 2, Vector2(0, 0)))
	t.set_color("font_color", "ProgressBar", INK)

	# Text fields.
	t.set_stylebox("normal", "LineEdit", box(Color(0.04, 0.045, 0.04, 0.95), EDGE, 1, 2, Vector2(10, 6)))
	t.set_stylebox("focus", "LineEdit", box(Color(0, 0, 0, 0), OLIVE_BRIGHT, 1, 2))
	t.set_color("font_color", "LineEdit", INK)
	t.set_color("caret_color", "LineEdit", OLIVE_BRIGHT)
	t.set_color("selection_color", "LineEdit", Color(OLIVE, 0.5))
	t.set_color("font_placeholder_color", "LineEdit", FAINT)

	# Tabs (settings categories).
	t.set_stylebox("tab_selected", "TabBar", box(OLIVE_DARK, OLIVE_BRIGHT, 1, 2, Vector2(18, 8)))
	t.set_stylebox("tab_unselected", "TabBar", box(BG_SOFT, EDGE_SOFT, 1, 2, Vector2(18, 8)))
	t.set_stylebox("tab_hovered", "TabBar", box(BG_HOVER, OLIVE, 1, 2, Vector2(18, 8)))
	t.set_color("font_selected_color", "TabBar", Color.WHITE)
	t.set_color("font_unselected_color", "TabBar", DIM)
	t.set_color("font_hovered_color", "TabBar", INK)
	t.set_constant("h_separation", "TabBar", 6)

	# Scroll bars: thin, quiet.
	t.set_stylebox("scroll", "VScrollBar", box(Color(0, 0, 0, 0.3), Color(0, 0, 0, 0), 0, 2, Vector2(3, 3)))
	t.set_stylebox("grabber", "VScrollBar", box(EDGE, Color(0, 0, 0, 0), 0, 2, Vector2(3, 3)))
	t.set_stylebox("grabber_highlight", "VScrollBar", box(OLIVE, Color(0, 0, 0, 0), 0, 2, Vector2(3, 3)))

	# Hover hints.
	t.set_stylebox("panel", "TooltipPanel", box(BG, EDGE, 1, 2, Vector2(8, 5)))
	t.set_color("font_color", "TooltipLabel", INK)
	_theme = t
	return t


## A check box icon: a metal-edged square, olive with a light centre when checked.
static func _check_icon(on: bool) -> ImageTexture:
	var n := 18
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	img.fill_rect(Rect2i(1, 1, n - 2, n - 2), EDGE)
	img.fill_rect(Rect2i(2, 2, n - 4, n - 4), OLIVE if on else Color(0.03, 0.035, 0.03, 1))
	if on:
		img.fill_rect(Rect2i(6, 6, n - 12, n - 12), INK)
	return ImageTexture.create_from_image(img)


# --- Factories ----------------------------------------------------------------------

## A label in the house style. Outlined text for the HUD (over the 3D view).
static func label(text: String, size := SIZE_BODY, color := INK, align := HORIZONTAL_ALIGNMENT_LEFT, outline := false) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if outline:
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		l.add_theme_constant_override("outline_size", 5)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## A small, spaced-out capital heading with an olive rule under it.
static func section(text: String) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	v.add_child(label(text.to_upper(), SIZE_SMALL, OLIVE_BRIGHT))
	var rule := ColorRect.new()
	rule.color = Color(OLIVE, 0.6)
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(rule)
	return v


## A panel (charcoal, metal edge). `pad` overrides the inner margins.
static func panel(pad := Vector2(-1, -1), bg := BG) -> PanelContainer:
	var p := PanelContainer.new()
	if pad.x >= 0.0 or bg != BG:
		var b := box(bg, EDGE, 1, 3, pad if pad.x >= 0.0 else Vector2(22, 18))
		p.add_theme_stylebox_override("panel", b)
	return p


## A button; `primary` is the main action (olive).
static func button(text: String, action: Callable, primary := false, size := SIZE_BUTTON) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", size)
	if primary:
		b.add_theme_stylebox_override("normal", box(OLIVE_DARK, OLIVE, 1, 2, Vector2(14, 7)))
		b.add_theme_stylebox_override("hover", box(Color(0.33, 0.38, 0.2), OLIVE_BRIGHT, 1, 2, Vector2(14, 7)))
	if action.is_valid():
		b.pressed.connect(action)
	return b


## A small coloured tag: HOST, BOT, YOU, HS...
static func tag(text: String, color: Color, size := 11) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(Color(color, 0.16), Color(color, 0.7), 1, 2, Vector2(5, 1)))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(label(text, size, color))
	return p


## A full-screen dimmed backdrop (menus over the 3D view).
static func backdrop(alpha := 0.86) -> ColorRect:
	var r := ColorRect.new()
	r.color = Color(BG_DEEP, alpha)
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	return r


## Team colour for a row, seen by `my_team` (TDM) or plain (FFA).
static func team_color(team: int, my_team: int, team_mode: bool) -> Color:
	if not team_mode:
		return INK
	return ALLY if team == my_team else ENEMY

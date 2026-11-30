extends CanvasLayer

## Affichage : chrono + temps restant + temps de passage (+ alerte d'ordre / disqualification) en haut à droite,
## gros message centré (attente, compte à rebours, GO, fin).

const COLOR_IDLE := Color(1, 1, 1, 0.6)
const COLOR_RUNNING := Color(1, 1, 1)
const COLOR_FINISHED := Color(1.0, 0.84, 0.2)
const COLOR_WARNING := Color(1.0, 0.35, 0.3)
const COLOR_SPLIT := Color(0.85, 0.9, 1.0)
const MAX_SPLITS_SHOWN := 5
const LOW_TIME_MS := 5 * 60 * 1000

# Tailles de police (px). Le reste de l'affichage est un peu plus petit que le chrono.
const TIME_FONT_SIZE := 60
const REMAINING_FONT_SIZE := 48
const SPLIT_FONT_SIZE := 44
const STATUS_FONT_SIZE := 36
const WARNING_FONT_SIZE := 34
const CENTER_FONT_SIZE := 96

var _panel: VBoxContainer
var _time_label: Label
var _remaining_label: Label
var _splits_box: VBoxContainer
var _status_label: Label
var _warning_label: Label
var _center_label: Label


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS

	_panel = VBoxContainer.new()
	_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_panel.offset_left = -1000
	_panel.offset_right = -32
	_panel.offset_top = 20
	_panel.alignment = BoxContainer.ALIGNMENT_BEGIN
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panel)

	_time_label = _make_label(TIME_FONT_SIZE)
	_remaining_label = _make_label(REMAINING_FONT_SIZE)
	_splits_box = VBoxContainer.new()
	_splits_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_splits_box.add_theme_constant_override("separation", 0)
	_warning_label = _make_label(WARNING_FONT_SIZE)
	_warning_label.visible = false
	_status_label = _make_label(STATUS_FONT_SIZE)
	_panel.add_child(_time_label)
	_panel.add_child(_remaining_label)
	_panel.add_child(_splits_box)
	_panel.add_child(_warning_label)
	_panel.add_child(_status_label)

	_center_label = Label.new()
	_center_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_center_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_center_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_center_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_center_label.add_theme_font_size_override("font_size", CENTER_FONT_SIZE)
	_center_label.add_theme_constant_override("outline_size", 24)
	_center_label.add_theme_color_override("font_outline_color", Color.BLACK)
	add_child(_center_label)


func _make_label(font_size: int) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	# Contour proportionnel à la taille pour rester lisible sur tous les décors.
	label.add_theme_constant_override("outline_size", maxi(4, font_size / 4))
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	return label


func toggle_panel() -> void:
	_panel.visible = not _panel.visible


## state : "idle" | "running" | "finished" | "timeout" | "dsq"
func set_time(ms: float, state: String) -> void:
	_time_label.text = format_time(ms)
	match state:
		"running":
			_time_label.modulate = COLOR_RUNNING
		"finished":
			_time_label.modulate = COLOR_FINISHED
		"timeout", "dsq":
			_time_label.modulate = COLOR_WARNING
		_:
			_time_label.modulate = COLOR_IDLE


## remaining_ms < 0 : masqué
func set_remaining(remaining_ms: float) -> void:
	_remaining_label.visible = remaining_ms >= 0.0
	if remaining_ms < 0.0:
		return
	_remaining_label.text = "Reste " + format_time(remaining_ms, false)
	_remaining_label.modulate = COLOR_WARNING if remaining_ms <= LOW_TIME_MS else COLOR_RUNNING


## splits : Array de { "name": String, "ms": float, "idx": int } dans l'ordre de passage.
## idx = rang dans l'ordre officiel du parcours (0 si inconnu), total = nombre de CP du parcours.
func set_splits(splits: Array, total := 0) -> void:
	for child in _splits_box.get_children():
		child.queue_free()
	var first := maxi(0, splits.size() - MAX_SPLITS_SHOWN)
	for i in range(first, splits.size()):
		var label := _make_label(SPLIT_FONT_SIZE)
		label.modulate = COLOR_SPLIT
		var idx: int = splits[i].get("idx", 0)
		var number := ("%d/%d" % [idx, total]) if idx > 0 and total > 0 else str(i + 1)
		label.text = "CP %s  %s   %s" % [number, splits[i].name, format_time(splits[i].ms)]
		_splits_box.add_child(label)


## Message sous les temps de passage (CP franchi dans le désordre, disqualification). Vide = masqué.
func set_warning(text: String, color := COLOR_WARNING) -> void:
	_warning_label.visible = not text.is_empty()
	_warning_label.text = text
	_warning_label.modulate = color


func set_status(text: String) -> void:
	_status_label.visible = not text.is_empty()
	_status_label.text = text


func set_center(text: String, color := Color.WHITE) -> void:
	_center_label.text = text
	_center_label.modulate = color


static func format_time(ms: float, with_ms := true) -> String:
	var total_ms := int(maxf(ms, 0.0))
	var millis := total_ms % 1000
	var s := (total_ms / 1000) % 60
	var m := (total_ms / 60000) % 60
	var h := total_ms / 3600000
	var text := "%d:%02d:%02d" % [h, m, s] if h > 0 else "%02d:%02d" % [m, s]
	if with_ms:
		text += ".%03d" % millis
	return text

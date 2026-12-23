extends Control
## Nile Safe Studio intro: black screen lighting up on the studio logo. Tap to skip.

signal done

var _finished := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	size = get_viewport_rect().size
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var logo := TextureRect.new()
	logo.texture = load("res://ui/nss_intro.jpg")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.set_anchors_preset(Control.PRESET_FULL_RECT)
	logo.modulate = Color(0, 0, 0)
	add_child(logo)
	logo.pivot_offset = get_viewport_rect().size * 0.5
	logo.scale = Vector2.ONE * 1.12
	var tw := create_tween()
	tw.tween_interval(0.3)
	tw.tween_property(logo, "modulate", Color(1.35, 1.35, 1.35), 1.3).set_trans(Tween.TRANS_SINE)
	tw.parallel().tween_property(logo, "scale", Vector2.ONE, 2.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(logo, "modulate", Color.WHITE, 0.5)
	tw.tween_interval(1.0)
	tw.tween_property(logo, "modulate", Color(0, 0, 0), 0.6)
	tw.tween_callback(_finish)


func _gui_input(event: InputEvent) -> void:
	if (event is InputEventScreenTouch and event.pressed) or (event is InputEventMouseButton and event.pressed):
		_finish()


func _finish() -> void:
	if _finished:
		return
	_finished = true
	done.emit()

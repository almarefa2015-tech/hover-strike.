extends Node
## Full-screen ads (no banners). Kid-safe settings are applied when the real
## AdMob plugin is connected: child-directed treatment, max content rating G,
## and the dating / sexual categories blocked in the AdMob console.
## Until the AdMob plugin and the real ad unit IDs are added, a clearly marked
## TEST AD screen stands in so the reward flow can be tested.

signal finished(rewarded: bool)

const TEST_MODE := true
const INTERSTITIAL_EVERY := 4   # care actions between full-screen ads

var _layer: CanvasLayer
var _count := 0


func _ready() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 50
	add_child(_layer)


## Rewarded ad: calls cb(true) if the child watched it to the end.
func show_rewarded(cb: Callable) -> void:
	_show(5.0, cb)


## Count a care action; every few actions a full-screen ad shows.
func maybe_interstitial() -> void:
	_count += 1
	if _count >= INTERSTITIAL_EVERY:
		_count = 0
		_show(3.0, Callable())


func _show(secs: float, cb: Callable) -> void:
	var root := ColorRect.new()
	root.color = Color(0.05, 0.04, 0.1, 0.97)
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	_layer.add_child(root)
	var lbl := Label.new()
	lbl.text = "TEST AD\n(real ads appear after AdMob is connected)"
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	lbl.add_theme_font_size_override("font_size", 34)
	root.add_child(lbl)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.position = Vector2(110, 900); bar.size = Vector2(500, 26)
	bar.max_value = secs
	root.add_child(bar)
	var tw := root.create_tween()
	tw.tween_property(bar, "value", secs, secs)
	tw.tween_callback(func():
		root.queue_free()
		if cb.is_valid():
			cb.call(true)
		finished.emit(true))

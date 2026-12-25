extends Node
## Google AdMob for Talking Pets (Android). Full-screen ads only, no banners.
## The app is for children, so every request is child-directed, under the age
## of consent and rated G (Google Play Families policy). Dating and sexual ad
## categories are also blocked in the AdMob console.
## Off Android (editor, tests) a short stand-in screen keeps the reward flow working.

# Google sample test IDs until the Talking Pets ad units are created
const APP_ID := "ca-app-pub-3940256099942544~3347511713"
const INTERSTITIAL_ID := "ca-app-pub-3940256099942544/1033173712"
const REWARDED_ID := "ca-app-pub-3940256099942544/5224354917"
const INTERSTITIAL_EVERY := 4   # care actions between full-screen ads
const MIN_GAP := 90.0           # seconds between full-screen ads

signal finished(rewarded: bool)

var _android := false
var _ready_ok := false
var _count := 0
var _last_shown := -1000.0
var _inter: InterstitialAd = null
var _reward: RewardedAd = null
var _reward_cb: Callable = Callable()
var _earned := false
var _layer: CanvasLayer


func _ready() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 50
	add_child(_layer)
	_android = OS.get_name() == "Android" and Engine.has_singleton("PoingGodotAdMob")
	if not _android:
		return
	var cfg := RequestConfiguration.new()
	cfg.tag_for_child_directed_treatment = RequestConfiguration.TagForChildDirectedTreatment.TRUE
	cfg.tag_for_under_age_of_consent = RequestConfiguration.TagForUnderAgeOfConsent.TRUE
	cfg.max_ad_content_rating = RequestConfiguration.MAX_AD_CONTENT_RATING_G
	MobileAds.set_request_configuration(cfg)
	var init := OnInitializationCompleteListener.new()
	init.on_initialization_complete = func(_s: InitializationStatus) -> void:
		_ready_ok = true
		_load_inter()
		_load_reward()
	MobileAds.initialize(init)


func _load_inter() -> void:
	if not _ready_ok or _inter != null:
		return
	var cb := InterstitialAdLoadCallback.new()
	cb.on_ad_loaded = func(ad: InterstitialAd) -> void:
		var fs := FullScreenContentCallback.new()
		fs.on_ad_dismissed_full_screen_content = func() -> void: _drop_inter()
		fs.on_ad_failed_to_show_full_screen_content = func(_e: AdError) -> void: _drop_inter()
		ad.full_screen_content_callback = fs
		_inter = ad
	cb.on_ad_failed_to_load = func(_e: LoadAdError) -> void:
		_inter = null
	InterstitialAdLoader.new().load(INTERSTITIAL_ID, AdRequest.new(), cb)


func _drop_inter() -> void:
	if _inter:
		_inter.destroy()
	_inter = null
	_load_inter()


func _load_reward() -> void:
	if not _ready_ok or _reward != null:
		return
	var cb := RewardedAdLoadCallback.new()
	cb.on_ad_loaded = func(ad: RewardedAd) -> void:
		var fs := FullScreenContentCallback.new()
		fs.on_ad_dismissed_full_screen_content = func() -> void: _reward_done()
		fs.on_ad_failed_to_show_full_screen_content = func(_e: AdError) -> void: _reward_done()
		ad.full_screen_content_callback = fs
		_reward = ad
	cb.on_ad_failed_to_load = func(_e: LoadAdError) -> void:
		_reward = null
	RewardedAdLoader.new().load(REWARDED_ID, AdRequest.new(), cb)


func _reward_done() -> void:
	if _reward:
		_reward.destroy()
	_reward = null
	var cb := _reward_cb
	_reward_cb = Callable()
	var ok := _earned
	_earned = false
	_load_reward()
	if cb.is_valid():
		cb.call(ok)
	finished.emit(ok)


## Rewarded ad: calls cb(true) if the child watched it to the end.
func show_rewarded(cb: Callable) -> void:
	if not _android:
		_stand_in(3.0, cb)
		return
	if _reward == null:
		# no ad available right now: don't leave the child stuck
		_load_reward()
		if cb.is_valid():
			cb.call(true)
		return
	_reward_cb = cb
	_earned = false
	_last_shown = Time.get_ticks_msec() / 1000.0
	var l := OnUserEarnedRewardListener.new()
	l.on_user_earned_reward = func(_item: RewardedItem) -> void: _earned = true
	_reward.show(l)


## Count a care action; every few actions a full-screen ad shows (if one is ready).
func maybe_interstitial() -> void:
	_count += 1
	if _count < INTERSTITIAL_EVERY:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - _last_shown < MIN_GAP:
		return
	if not _android:
		_count = 0
		return
	if _inter == null:
		_load_inter()
		return
	_count = 0
	_last_shown = now
	_inter.show()


func _stand_in(secs: float, cb: Callable) -> void:
	var root := ColorRect.new()
	root.color = Color(0.05, 0.04, 0.1, 0.97)
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	_layer.add_child(root)
	var lbl := Label.new()
	lbl.text = "AD"
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	lbl.add_theme_font_size_override("font_size", 40)
	root.add_child(lbl)
	var tw := root.create_tween()
	tw.tween_interval(secs)
	tw.tween_callback(func():
		root.queue_free()
		if cb.is_valid():
			cb.call(true)
		finished.emit(true))

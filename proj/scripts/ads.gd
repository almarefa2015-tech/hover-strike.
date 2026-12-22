extends Node
## AdMob for Naughty Tank (Android only). The game is for kids too, so every
## request is child-directed, under age of consent and rated G (Families policy).
## Interstitials show between stages, at most once every MIN_GAP seconds.

const APP_ID := "ca-app-pub-3940256099942544~3347511713"        # TODO real id
const INTERSTITIAL_ID := "ca-app-pub-3940256099942544/1033173712"  # TODO real id
const MIN_GAP := 120.0

var _ready_ok := false
var _ad: InterstitialAd = null
var _last_shown := -1000.0
var _after: Callable = Callable()
var _load_cb := InterstitialAdLoadCallback.new()
var _content_cb := FullScreenContentCallback.new()


func _ready() -> void:
	if OS.get_name() != "Android":
		return
	_load_cb.on_ad_loaded = func(ad: InterstitialAd) -> void:
		ad.full_screen_content_callback = _content_cb
		_ad = ad
	_load_cb.on_ad_failed_to_load = func(_e: LoadAdError) -> void:
		_ad = null
	_content_cb.on_ad_dismissed_full_screen_content = func() -> void:
		_drop_and_continue()
	_content_cb.on_ad_failed_to_show_full_screen_content = func(_e: AdError) -> void:
		_drop_and_continue()

	var cfg := RequestConfiguration.new()
	cfg.tag_for_child_directed_treatment = RequestConfiguration.TagForChildDirectedTreatment.TRUE
	cfg.tag_for_under_age_of_consent = RequestConfiguration.TagForUnderAgeOfConsent.TRUE
	cfg.max_ad_content_rating = RequestConfiguration.MAX_AD_CONTENT_RATING_G
	MobileAds.set_request_configuration(cfg)
	var init := OnInitializationCompleteListener.new()
	init.on_initialization_complete = func(_s: InitializationStatus) -> void:
		_ready_ok = true
		_load()
	MobileAds.initialize(init)


func _load() -> void:
	if _ready_ok and _ad == null:
		InterstitialAdLoader.new().load(INTERSTITIAL_ID, AdRequest.new(), _load_cb)


func _drop_and_continue() -> void:
	if _ad:
		_ad.destroy()
	_ad = null
	_load()
	var cb := _after
	_after = Callable()
	if cb.is_valid():
		cb.call()


## Shows an interstitial if one is ready and enough time has passed, then runs `then`.
func between_stages(then: Callable) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if _ad == null or now - _last_shown < MIN_GAP:
		then.call()
		_load()
		return
	_last_shown = now
	_after = then
	_ad.show()

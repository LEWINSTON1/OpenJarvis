extends TestCase
## AnalyticsManager privacy rules.

var _orig_consent: bool
var _orig_path: String


func before_each() -> void:
	_orig_path = Settings.path
	Settings.path = "user://test_settings_analytics.cfg"
	_orig_consent = bool(Settings.get_value("analytics_consent"))
	AnalyticsManager.recent.clear()


func after_each() -> void:
	Settings.set_value("analytics_consent", _orig_consent)
	DirAccess.remove_absolute(Settings.path)
	Settings.path = _orig_path
	AnalyticsManager.recent.clear()
	AnalyticsManager.set_backend(Callable())


func test_nothing_recorded_without_consent() -> void:
	Settings.set_value("analytics_consent", false)
	assert_false(AnalyticsManager.track("first_upgrade"))
	assert_eq(AnalyticsManager.recent.size(), 0)


func test_allowed_event_with_consent() -> void:
	Settings.set_value("analytics_consent", true)
	var got := []
	AnalyticsManager.set_backend(func(e: String, p: Dictionary) -> void: got.append([e, p]))
	assert_true(AnalyticsManager.track("upgrade_purchased", {"upgrade": "tank_capacity", "level": 2}))
	assert_eq(got.size(), 1)
	assert_eq(got[0][1]["level"], 2)


func test_unknown_events_and_free_text_rejected() -> void:
	Settings.set_value("analytics_consent", true)
	assert_false(AnalyticsManager.track("custom_event"))
	assert_false(AnalyticsManager.track("first_upgrade", {"email": "someone@example.com"}), "free text")
	assert_false(AnalyticsManager.track("first_upgrade", {"Name": "x"}), "non-identifier key")
	assert_false(AnalyticsManager.track("first_upgrade", {"v": [1, 2]}), "non-scalar")
	assert_eq(AnalyticsManager.recent.size(), 0)

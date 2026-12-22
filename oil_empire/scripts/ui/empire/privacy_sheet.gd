class_name PrivacySheet
extends Sheet
## The privacy policy in plain words, readable without a connection.

func _init() -> void:
	super("SETTINGS_PRIVACY_POLICY", "lock")
	for i in range(1, 5):
		var col := UIKit.card(body)
		UIKit.text(col, "PRIVACY_%d_TITLE" % i, "SectionLabel")
		UIKit.text(col, "PRIVACY_%d_BODY" % i, "")

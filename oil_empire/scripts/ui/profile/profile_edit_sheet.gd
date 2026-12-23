class_name ProfileEditSheet
extends Sheet
## Change the nickname (once a day after the first change) or the avatar.

var editor: ProfileEditor
var save_button: Button


func _init() -> void:
	super("PROFILE_EDIT", "edit", UITheme.TURQUOISE)
	editor = ProfileEditor.new()
	body.add_child(editor)
	UIKit.text(body, "PROFILE_RULES", "CaptionLabel")
	save_button = UIKit.button(footer, "PROFILE_SAVE", func() -> void:
		if editor.apply():
			AudioManager.play_sfx("upgrade")
			close(), "BuyButton", 92)
	editor.changed.connect(func() -> void: save_button.disabled = not editor.is_good())

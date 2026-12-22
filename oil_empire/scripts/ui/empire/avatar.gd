class_name Avatar
extends Portrait
## Portrait of an employee or a business partner: the same person always
## looks the same. `look` 0 is Mark. A small badge shows the job.

const FEMALE: Array[int] = [1, 3, 5, 7, 9, 11, 13, 15, 17, 19, 21, 23]
const LOOKS := 25
const ROLE_ICON := {"engineer": "service", "accountant": "report", "logistician": "truck", "region_manager": "map", "director": "factory",
	"barista": "cafe", "cashier": "cash", "cook": "food", "admin": "company"}
const FRAMES: Array[Color] = [Color("#FF9F1C"), Color("#4A92EE"), Color("#28A960"), Color("#EE5440"), Color("#8B5CF6")]

var look := 0
var role := "manager"


func _init(p_look: int = 0, p_role: String = "manager", px: float = 84.0) -> void:
	look = p_look
	role = p_role
	super(picture(look), px, true, FRAMES[look % FRAMES.size()])
	if look > 0 and ROLE_ICON.has(role):
		badge = UIFx.icon(ROLE_ICON[role])


static func picture(p_look: int) -> Texture2D:
	return load("res://assets/portraits/%02d.png" % (0 if p_look == 0 else 1 + posmod(p_look - 1, LOOKS - 1)))

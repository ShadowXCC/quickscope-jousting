extends RefCounted
class_name Heraldry
## A knight's device (M19): one packed integer, drawn by one shader include for both the banner
## cloth and the menu icons ([code]shaders/device.gdshaderinc[/code]).
##
## [b]Packed, because a device is a handful of small choices[/b] - a division of the field, a
## charge, which muted tones go where, and where the charge sits - and an integer is the one form
## that is a shader parameter, a JSON number and a dictionary key without a conversion anywhere.
##
##   bits 0-2   field      [constant FIELDS]
##   bits 3-6   charge     [constant CHARGES]
##   bits 7-8   tone       which muted tone the division and the charge take
##   bits 9-10  placement  [constant PLACEMENTS]
##
## [b]Always a muted tone of the lane colour[/b] (decided at planning): a darker or greyer red on
## red. Lane colour is the only saturated thing on screen (the palette rule, M12-M13), and the
## banner is what makes a team readable at 500 m (M8), so a device can only ever take saturation
## away. People's banners stay plain.

const FIELDS := ["plain", "per pale", "per fess", "per bend", "per bend sinister", "quarterly",
	"per chevron", "per saltire"]

## Classic and gamer charges both (decided at Start M19). Index 0 is none, which the roster never
## rolls; it is there so a device of 0 is a plain banner.
const CHARGES := ["none", "cross", "saltire", "star", "crescent", "roundel", "lozenge", "chevron",
	"annulet", "crosshair", "hitmarker", "skull", "crown"]

const PLACEMENTS := ["centre", "large", "in chief", "in base"]
const TONES := 4

## No device at all: the shader draws the lane colour alone.
const NONE := -1


static func pack(field: int, charge: int, tone: int, placement: int) -> int:
	return (field & 7) | ((charge & 15) << 3) | ((tone & 3) << 7) | ((placement & 3) << 9)


static func field_of(device: int) -> int:
	return device & 7


static func charge_of(device: int) -> int:
	return (device >> 3) & 15


static func tone_of(device: int) -> int:
	return (device >> 7) & 3


static func placement_of(device: int) -> int:
	return (device >> 9) & 3


## Whether [param device] names a field and a charge this build can draw.
static func is_valid(device: int) -> bool:
	return device >= 0 and device < (1 << 11) and charge_of(device) < CHARGES.size()


## "Per pale, a crosshair in chief", for THE ROLL and the logs.
static func describe(device: int) -> String:
	if not is_valid(device):
		return "Plain"
	var field := String(FIELDS[field_of(device)])
	var charge := String(CHARGES[charge_of(device)])
	var where := String(PLACEMENTS[placement_of(device)])
	var text := field.capitalize() if field != "plain" else "Plain"
	if charge == "none":
		return text
	text += ", a%s %s" % ["n" if charge[0] in "aeiou" else "", charge]
	if where.begins_with("in "):
		text += " " + where
	return text

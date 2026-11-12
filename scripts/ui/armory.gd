extends Control
class_name Armory
## The screen where paint is chosen and the record is read.
##
## docs/DESIGN.md's project structure has named [code]scenes/ui/armory.tscn[/code]
## since the plan; this is it. Two tabs, because both read the same
## [ProgressionStore] and splitting them over two screens would be two routes to
## one file: [b]Camo[/b] picks what the horse and the rifle wear, [b]Record[/b]
## shows what this profile has done.
##
## [b]It writes the save and nothing else.[/b] Like the [Lobby] it never touches
## the network and never starts anything. The paint reaches a match through the
## file: this screen and [Boot] share one [LocalProgressionStore], so a camo
## chosen here is already in the store that [method Boot._session_loadouts] reads
## when somebody presses Host - there is no second copy to keep in step.
## Opening this screen mid-session is therefore impossible by construction, which
## is the honest state of things: a camo is chosen between matches.
##
## [b]Flushed on every change, not on the way out.[/b] A player who picks a camo
## and then kills the process should not lose it, and the file is a few hundred
## bytes written through a temporary (see [LocalProgressionStore]). There is no
## cost worth deferring.
##
## [b]A profile per local slot, because M6 put two people on one sofa.[/b] The
## selector at the top is how the second player reaches their own paint and their
## own record. On a machine with one player it still shows, costs a row, and
## means nothing has to be hidden conditionally.

## Shut the armory. [Boot] shows the lobby again.
signal closed()

## The greybox subjects, for a build that is drawing the greybox.
##
## [b]These are the fallback now, not the preview (M13).[/b] Until M13 the armory
## rebuilt four primitives from [code]mount.tscn[/code]'s and
## [code]seat.tscn[/code]'s own numbers, because standing up those scenes
## themselves would put a [Mount] - rails, a [Rifle], netfox synchronizers - in a
## menu with no session. The preview now builds the real horse and the real
## rifle instead, through the same [MountArt] and [KitArt] the arena uses, which
## need no simulation at all: they are art, and the whole point of M12 and M13 is
## that the art is built from numbers rather than carried by a scene.
##
## The primitives stay for [code]--greybox[/code], which is a configuration the
## build can be put into deliberately ([ArtLibrary]) and in which there is no
## horse to preview. A camo screen that showed nothing in that mode would be
## the one place the A/B switch broke something.
const HORSE_RADIUS := 0.55
const HORSE_LENGTH := 2.7
const NECK_RADIUS := 0.26
const NECK_LENGTH := 1.5
const BARREL_SIZE := Vector3(0.05, 0.05, 1.5)
const SCOPE_SIZE := Vector3(0.05, 0.11, 0.34)

## Degrees a second the previews turn. Slow enough to read a pattern, fast
## enough that a camo is never judged from one angle.
const SPIN_DEG_PER_SEC := 22.0

## Where each camera stands and what it looks at.
##
## [b]Both stand well to the side, because both subjects are long.[/b] The horse
## is three metres nose to tail and the rifle is 1.5 m down its own Z; a camera
## at 45 degrees foreshortens each into a blob, which is what the first framing
## did. Standing mostly along X shows the length, and the neck then reads as a
## neck rather than as a knob.
const HORSE_EYE := Vector3(4.10, 1.90, 0.55)
const HORSE_LOOK := Vector3(0.0, 1.00, 0.0)
## How far back the figure hangs inside its pivot, so it turns about its own
## middle rather than orbiting a point beside it. The generated horse runs from
## its muzzle at z = -1.71 to its tail at z = 1.28, and the rifle from a muzzle
## at [constant KitArt.MUZZLE_Z] to its butt.
const HORSE_CENTRE := 0.215
const RIFLE_EYE := Vector3(1.78, 0.42, 0.36)
const RIFLE_LOOK := Vector3(0.0, 0.02, 0.0)
const RIFLE_CENTRE := 0.55

@onready var _profile: OptionButton = $Backdrop/Panel/Profile/Choice
@onready var _name_field: LineEdit = $Backdrop/Panel/Profile/Name
@onready var _tabs: TabContainer = $Backdrop/Panel/Tabs
@onready var _horse_choice: OptionButton = $Backdrop/Panel/Tabs/Camo/Horse/Choice
@onready var _rifle_choice: OptionButton = $Backdrop/Panel/Tabs/Camo/Rifle/Choice
@onready var _horse_view: SubViewport = $Backdrop/Panel/Tabs/Camo/Previews/Horse/View
@onready var _rifle_view: SubViewport = $Backdrop/Panel/Tabs/Camo/Previews/Rifle/View
@onready var _camo_note: Label = $Backdrop/Panel/Tabs/Camo/Note
@onready var _split_choice: OptionButton = $Backdrop/Panel/Tabs/Record/Split/Choice
@onready var _grid: GridContainer = $Backdrop/Panel/Tabs/Record/Grid
@onready var _back: Button = $Backdrop/Panel/Back

var _store: LocalProgressionStore
var _slot := 0
## The ids behind each picker, in the order they are listed.
var _horse_ids: Array[StringName] = []
var _rifle_ids: Array[StringName] = []
## What the previews paint, rebuilt once and repainted on every change.
var _horse_pivot: Node3D
var _rifle_pivot: Node3D
## The real horse and the real rifle, or null in a greybox build.
var _horse_art: MountArt
var _rifle_art: Node3D
## What gets painted: [MountArt] paints its own surface 0, so this holds the
## greybox fallback's meshes and the rifle's painted parts.
var _horse_meshes: Array[MeshInstance3D] = []
var _rifle_meshes: Array[MeshInstance3D] = []
## The value cells of the record table, as "bucket/key" -> Label.
var _cells := {}

## This screen's voice (v0.13.3). Silent until [Boot] hands over a mixer,
## which it does not do on a headless run.
var _sound := UiSound.through(null)


func _ready() -> void:
	_build_profiles()
	_build_pickers()
	_build_previews()
	_build_record()
	_back.pressed.connect(_on_back)
	_sound.press([_back])
	# The tab bar reads as a bar rather than as two buttons floating over the
	# panel, which is the one thing a TabContainer does not do by default.
	_tabs.tabs_visible = true


## Hand over the save this screen edits. Called by [Boot] before it is shown.
func setup(store: LocalProgressionStore) -> void:
	_store = store
	_refresh()


## The mixer this screen clicks through (v0.13.3), from [Boot].
func sound(mixer: AudioMixer) -> void:
	_sound.use(mixer)


func _build_profiles() -> void:
	_profile.clear()
	for slot in range(ProgressionStore.SLOTS):
		_profile.add_item("Player %d" % (slot + 1), slot)
	_profile.item_selected.connect(_on_profile_selected)
	_profile.item_selected.connect(_sound.chose)
	_name_field.text_submitted.connect(_on_name_submitted)
	_name_field.text_submitted.connect(_sound.chose)
	_name_field.focus_exited.connect(func() -> void: _on_name_submitted(_name_field.text))


## Fill both pickers. The order is the library's, so the starter is first.
##
## [b]The bare greybox is an entry, at the end.[/b] It is what the game looked
## like before M8 and somebody will prefer it; making it reachable costs one line
## and means [constant Loadout.BARE] is a choice rather than an internal state
## only a broken save can reach.
func _build_pickers() -> void:
	_horse_ids = _fill(_horse_choice, CamoDefinition.Slot.HORSE)
	_rifle_ids = _fill(_rifle_choice, CamoDefinition.Slot.RIFLE)
	_horse_choice.item_selected.connect(_on_horse_selected)
	_rifle_choice.item_selected.connect(_on_rifle_selected)
	# The one moment on this screen that writes to the save, so the one most
	# worth a sound.
	_horse_choice.item_selected.connect(_sound.chose)
	_rifle_choice.item_selected.connect(_sound.chose)


func _fill(picker: OptionButton, slot: CamoDefinition.Slot) -> Array[StringName]:
	picker.clear()
	var ids: Array[StringName] = []
	for camo in CamoLibrary.for_slot(slot):
		picker.add_item(camo.display_name, ids.size())
		ids.append(camo.id)
	picker.add_item("Bare — no paint", ids.size())
	ids.append(Loadout.BARE)
	return ids


## Stand up the two previews: one framed on the horse, one on the rifle.
##
## [b]Two viewports rather than one, because the subjects are an order of
## magnitude apart.[/b] The horse is three metres and the rifle barrel is 4 cm
## across; in one frame either the rifle is a line or the horse is off the edge.
## Two cameras, each framed on its own subject, also means each pattern is seen
## at the scale it was authored for - which is the whole question a camo preview
## answers, and which M12 changed the answer to: the camo scales are tiles per
## unit of object space, and the preview now shows the same object space the
## arena does rather than a capsule's.
func _build_previews() -> void:
	_horse_pivot = _stage(_horse_view, HORSE_EYE, HORSE_LOOK, 42.0)
	_rifle_pivot = _stage(_rifle_view, RIFLE_EYE, RIFLE_LOOK, 42.0)
	_build_horse()
	_build_rifle()


## The real horse, or the greybox pair when there is no generated art.
func _build_horse() -> void:
	_horse_art = MountArt.dress(_centre(_horse_pivot, HORSE_CENTRE))
	if _horse_art != null:
		return
	var body := _mesh(CapsuleMesh.new())
	(body.mesh as CapsuleMesh).radius = HORSE_RADIUS
	(body.mesh as CapsuleMesh).height = HORSE_LENGTH
	body.transform = Transform3D(Basis.from_euler(Vector3(PI * 0.5, 0.0, 0.0)),
		Vector3(0.0, 0.0, 0.0))
	var neck := _mesh(CapsuleMesh.new())
	(neck.mesh as CapsuleMesh).radius = NECK_RADIUS
	(neck.mesh as CapsuleMesh).height = NECK_LENGTH
	neck.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(40.0), 0.0, 0.0)),
		Vector3(0.0, 0.45, -1.15))
	for part: MeshInstance3D in [body, neck]:
		_horse_pivot.add_child(part)
		_horse_meshes.append(part)
	# The greybox horse lies about where it is: mount.tscn's capsule is centred
	# on the body volume rather than standing on the ground, so the camera has to
	# drop to it.
	_look_from(_horse_view, Vector3(4.2, 1.05, 0.78), Vector3(0.0, 0.15, -0.35))


## The rifle. [KitArt] builds it from numbers in this repository and always has,
## so there is nothing to fall back to and no greybox branch: [code]--greybox[/code]
## has never changed what a rifle is.
func _build_rifle() -> void:
	_rifle_art = KitArt.rifle(_centre(_rifle_pivot, RIFLE_CENTRE))
	_rifle_meshes = KitArt.painted_parts(_rifle_art)


## A holder inside [param pivot], pushed back by [param back] so that whatever
## hangs off it turns about its own middle.
func _centre(pivot: Node3D, back: float) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Centre"
	holder.position = Vector3(0.0, 0.0, back)
	pivot.add_child(holder)
	return holder


## Re-aim [param view]'s camera, for the greybox fallback's different subject.
func _look_from(view: SubViewport, from: Vector3, look: Vector3) -> void:
	for child in view.get_children():
		var camera := child as Camera3D
		if camera == null:
			continue
		camera.position = from
		camera.look_at(look)
		return


## A viewport with its own world, a camera on [param from] aimed at [param look],
## and enough light to judge a colour by. Returns the node the subject hangs off.
##
## [b]Its own world, which is not optional.[/b] A [SubViewport] left sharing the
## main one would pick up whatever 3D is in the scene around it - [Boot] is a
## [Node3D] - and would light the preview with the arena's sun or with nothing at
## all, depending on which screen it was opened from.
func _stage(view: SubViewport, from: Vector3, look: Vector3, fov: float) -> Node3D:
	view.own_world_3d = true
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS

	var env := Environment.new()
	# Clear colour rather than canvas or sky: the viewport is transparent so the
	# panel shows through behind the subject, and a sky would both light the
	# preview differently from the arena and draw a horizon across the panel.
	env.background_mode = Environment.BG_CLEAR_COLOR
	# And an explicit ambient colour, because there is no sky to take one from -
	# without this the side of the horse away from the light is black, which is
	# the one thing a colour preview must not do.
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.46, 0.48, 0.54)
	env.ambient_light_energy = 1.0
	var world := WorldEnvironment.new()
	world.environment = env
	view.add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-42.0), deg_to_rad(38.0), 0.0)
	sun.light_energy = 1.1
	view.add_child(sun)

	var camera := Camera3D.new()
	camera.fov = fov
	camera.position = from
	# [b]Added to the tree before it is aimed.[/b] Node3D.look_at works off the
	# global transform and fails outright on a node that is not inside the tree -
	# it is an ERR_FAIL_COND, so it does nothing and the camera silently keeps
	# pointing down its own -Z. Nothing would have caught that: the armory check
	# is headless and never opens this screen, so the only symptom is a preview
	# framed on empty space.
	view.add_child(camera)
	camera.look_at(look)

	var pivot := Node3D.new()
	# Named, because the suite reaches for what hangs off it by path.
	pivot.name = "Pivot"
	view.add_child(pivot)
	return pivot


func _mesh(shape: Mesh) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = shape
	return instance


## The record table: a row per counter, a column per bucket.
func _build_record() -> void:
	for split: StringName in [StatSheet.COMBINED, StatSheet.DUEL, StatSheet.TEAM]:
		_split_choice.add_item(_split_label(split))
	_split_choice.item_selected.connect(func(_index: int) -> void: _refresh_record())
	_split_choice.item_selected.connect(_sound.chose)

	_grid.columns = 1 + StatSheet.BUCKETS.size()
	_grid.add_child(_header(""))
	for bucket: StringName in StatSheet.BUCKETS:
		_grid.add_child(_header(StatSheet.bucket_label(bucket)))
	for key: StringName in StatSheet.KEYS:
		var label := Label.new()
		label.text = StatSheet.label_of(key)
		_grid.add_child(label)
		for bucket: StringName in StatSheet.BUCKETS:
			var value := Label.new()
			value.text = "0"
			value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_grid.add_child(value)
			_cells["%s/%s" % [bucket, key]] = value


func _header(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override(&"font_color", Color(0.95, 0.89, 0.72))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if text != "" \
		else HORIZONTAL_ALIGNMENT_LEFT
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


func _split_label(split: StringName) -> String:
	match split:
		StatSheet.DUEL:
			return "1v1 only"
		StatSheet.TEAM:
			return "2v2 only"
	return "Combined"


func _selected_split() -> StringName:
	match _split_choice.selected:
		1:
			return StatSheet.DUEL
		2:
			return StatSheet.TEAM
	return StatSheet.COMBINED


func _process(delta: float) -> void:
	# Only while the camo tab is the one being looked at. A viewport set to
	# update always is drawing whether or not anybody can see it, and two of them
	# spinning behind the record table is frames spent on nothing.
	var showing := visible and _tabs.current_tab == 0
	_horse_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if showing \
		else SubViewport.UPDATE_DISABLED
	_rifle_view.render_target_update_mode = _horse_view.render_target_update_mode
	if not showing:
		return
	var turn := deg_to_rad(SPIN_DEG_PER_SEC) * delta
	_horse_pivot.rotate_y(turn)
	_rifle_pivot.rotate_y(turn)


# --- What the store says ---

func _refresh() -> void:
	if _store == null:
		return
	_name_field.text = _store.profile_name(_slot)
	var worn := _store.loadout(_slot)
	_select(_horse_choice, _horse_ids, worn.horse)
	_select(_rifle_choice, _rifle_ids, worn.rifle)
	_repaint(worn)
	_refresh_record()
	_refresh_note(worn)


func _select(picker: OptionButton, ids: Array[StringName], id: StringName) -> void:
	var index := ids.find(id)
	picker.selected = index if index >= 0 else 0


func _repaint(worn: Loadout) -> void:
	var horse := CamoPaint.for_id(worn.horse, CamoDefinition.Slot.HORSE,
		MountView.HIDE_COLOUR)
	if _horse_art != null:
		# Surface 0 and nothing above it, through the same call the arena makes:
		# a material_override here would paint the mane, the hooves and the eyes,
		# which are the dark edges the whole silhouette is read by. See
		# [constant FigureSpec.PAINTED_SURFACE]. Null is passed straight through
		# rather than resolved here, because "no paint" on a real horse is the
		# animal's own hide and [method MountArt.paint] is where that is decided.
		_horse_art.paint(horse)
	for part: MeshInstance3D in _horse_meshes:
		# The greybox fallback, which has no hide of its own: bare is the grey
		# the game had before M8.
		part.material_override = horse if horse != null \
			else MountView.flat(MountView.HIDE_COLOUR)
	var rifle := CamoPaint.for_id(worn.rifle, CamoDefinition.Slot.RIFLE,
		RiderView.GUNMETAL)
	for part: MeshInstance3D in _rifle_meshes:
		part.material_override = rifle if rifle != null \
			else MountView.flat(RiderView.GUNMETAL)


func _refresh_note(worn: Loadout) -> void:
	# What is locked, if anything ever is. With every camo unlocked (see
	# [UnlockRules]) this is the reassurance that the choice took, which is the
	# only feedback a cosmetic screen owes anybody.
	var locked := 0
	for camo in CamoLibrary.all():
		if not _store.is_unlocked(_slot, camo.id):
			locked += 1
	if locked > 0:
		_camo_note.text = "%d camo(s) still to earn." % locked
		return
	_camo_note.text = "Wearing %s on the horse, %s on the rifle." % [
		_display_of(worn.horse), _display_of(worn.rifle)]


func _display_of(id: StringName) -> String:
	if id == Loadout.BARE:
		return "no paint"
	var camo := CamoLibrary.by_id(id)
	return camo.display_name if camo != null else String(id)


func _refresh_record() -> void:
	if _store == null:
		return
	var sheet := _store.stats(_slot)
	var split := _selected_split()
	for bucket: StringName in StatSheet.BUCKETS:
		for key: StringName in StatSheet.KEYS:
			var cell: Label = _cells.get("%s/%s" % [bucket, key], null)
			if cell != null:
				cell.text = str(sheet.value(bucket, split, key))


# --- What the player does ---

func _on_profile_selected(index: int) -> void:
	_slot = clampi(index, 0, ProgressionStore.SLOTS - 1)
	_refresh()


func _on_name_submitted(text: String) -> void:
	if _store == null or text.strip_edges() == _store.profile_name(_slot):
		return
	_store.set_profile_name(_slot, text)
	_name_field.text = _store.profile_name(_slot)
	_save()


func _on_horse_selected(index: int) -> void:
	_choose(CamoDefinition.Slot.HORSE, _horse_ids, index)


func _on_rifle_selected(index: int) -> void:
	_choose(CamoDefinition.Slot.RIFLE, _rifle_ids, index)


func _choose(slot: CamoDefinition.Slot, ids: Array[StringName], index: int) -> void:
	if _store == null or index < 0 or index >= ids.size():
		return
	var id := ids[index]
	if not _store.is_unlocked(_slot, id):
		# Cannot happen while everything is unlocked, and is the one line that
		# has to already be here for turning unlocks on to be a flag rather than
		# a change to this screen.
		_camo_note.text = "Not earned yet."
		_refresh()
		return
	_store.set_loadout(_slot, _store.loadout(_slot).with(slot, id))
	var worn := _store.loadout(_slot)
	_repaint(worn)
	_refresh_note(worn)
	_save()


func _save() -> void:
	var err := _store.flush()
	if err != OK:
		_camo_note.text = "Could not save: error %d" % err


## Which tab is showing. Public for tools/screenshot.gd, which photographs both.
func select_tab(index: int) -> void:
	if _tabs != null:
		_tabs.current_tab = clampi(index, 0, _tabs.get_tab_count() - 1)


func _on_back() -> void:
	closed.emit()


func _unhandled_key_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed(&"ui_cancel"):
		# Swallowed, so Esc closes the armory rather than quitting the game -
		# Boot's own handler is next in line and does quit. See Boot.
		get_viewport().set_input_as_handled()
		_on_back()

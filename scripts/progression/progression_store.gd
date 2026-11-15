extends RefCounted
class_name ProgressionStore
## Where a player's record and their paint live. The seam docs/DESIGN.md names:
##
##     ProgressionStore (interface)
##     |- LocalProgressionStore   [now]    user:// save file
##     |- ServerProgressionStore  [later]  validated, matchmade-only stats
##
## [b]A session addresses a store by local slot, not by player name.[/b] Slot 0 is
## whoever was at the machine first and slot 1 is the person who pressed a pad
## button to join (see [SeatTable]). From M16 a machine holds up to
## [constant MAX_PROFILES] profiles and each slot rides as one of them
## ([LocalProgressionStore]), so the slot is still all a session needs to know; a
## server store would answer the same calls for an account.
##
## [b]Commit and flush are separate on purpose.[/b] [method commit] adds a
## ledger to a profile in memory; [method flush] is what touches the disk. The
## tracker commits every round and flushes with it, so an abandoned match keeps
## the rounds it finished - but a future server store can batch a whole match
## into one request without any caller knowing the difference.

## How many local seats a store answers for: the session's players, by slot.
const SLOTS := 2
## How many profiles one machine can hold (settled at Start M16).
const MAX_PROFILES := 8


## Read whatever is already saved. Returns OK, or an error the caller may show.
func open() -> Error:
	push_error("[progression] open() not implemented")
	return ERR_UNCONFIGURED


## The record for [param slot]. Never null: a slot nobody has played is an empty
## sheet, which is what the armory shows on a first run.
func stats(_slot: int) -> StatSheet:
	push_error("[progression] stats() not implemented")
	return StatSheet.new()


## Add a match or round ledger to [param slot]'s record, in memory.
func commit(_slot: int, _ledger: StatSheet) -> void:
	push_error("[progression] commit() not implemented")


## What [param slot] is painted with. Never null, and always resolved against
## [CamoLibrary], so a caller can hand it straight to a material.
func loadout(_slot: int) -> Loadout:
	push_error("[progression] loadout() not implemented")
	return Loadout.starter()


func set_loadout(_slot: int, _choice: Loadout) -> void:
	push_error("[progression] set_loadout() not implemented")


## What to call [param slot] in the armory.
func profile_name(slot: int) -> String:
	return "Player %d" % (slot + 1)


## [param slot]'s name with its honorific: "Sir Aldric" (M16).
func display_name(slot: int) -> String:
	return profile_name(slot)


## The title [param slot] wears (M16). See [TitleBook].
func title_of(_slot: int) -> StringName:
	return TitleBook.STARTER


## What [param slot] has earned since its record read [param before] (M16): the camos and
## titles the results page announces.
func earned_since(_slot: int, _before: StatSheet) -> Array[StringName]:
	return []


## Persist. Returns OK, or an error - and a store that cannot write says so
## rather than pretending, because "stats persisting" is M8's done-when and a
## silent failure to save is the one way to fail it invisibly.
func flush() -> Error:
	push_error("[progression] flush() not implemented")
	return ERR_UNCONFIGURED


## Whether [param id] is owned. See [UnlockRules].
## Add one to [param field] ("met", "beaten", "lost", "with") of local slot [param slot]'s record
## against knight [param id] (M19). Saved with the next [method flush].
func note_knight(_slot: int, _id: String, _field: String) -> void:
	pass


func is_unlocked(_slot: int, _id: StringName) -> bool:
	return true

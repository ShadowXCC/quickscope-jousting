extends GdUnitTestSuite
## The seams Steam slots into (M23), without Steam: what the LAN beacon says of a Steam room, the
## Host page's remembered carrier, the stand-in transport's ports, and a token held to the account
## that first claimed it.


class AccountsStub extends NetTransport:
	var by_peer := {}

	func address_of(peer_id: int) -> String:
		return String(by_peer.get(peer_id, ""))

	func verifies_accounts() -> bool:
		return true


var _saved_transport: NetTransport


func before_test() -> void:
	_saved_transport = NetClock.transport


func after_test() -> void:
	NetClock.transport = _saved_transport


func test_a_steam_room_tells_the_lan_its_code() -> void:
	var code := LobbyCode.encode((LobbyCode.LOBBY_HIGH << 32) | 99)
	var heard := LanBeacon.decode(LanBeacon.encode({"id": "hal", "name": "Hal", "code": code}))
	assert_str(String(heard.code)).is_equal(code)
	# An ENet room says none, and a code that is not one is dropped rather than trusted.
	assert_str(String(LanBeacon.decode(LanBeacon.encode({"id": "hal"})).code)).is_empty()
	assert_str(String(LanBeacon.decode(LanBeacon.encode({"id": "hal", "code": "NOPE-NOPE"})).code)).is_empty()


func test_the_host_carrier_is_remembered_and_junk_is_not() -> void:
	var prefs := MenuPrefs.new()
	assert_str(prefs.host_carrier).is_equal("steam")
	prefs.host_carrier = "enet"
	assert_str(MenuPrefs.from_dict(prefs.to_dict()).host_carrier).is_equal("enet")
	assert_str(MenuPrefs.from_dict({"host_carrier": "carrier pigeon"}).host_carrier).is_equal("steam")
	assert_str(MenuPrefs.from_dict({"host_carrier": 3}).host_carrier).is_equal("steam")


## A stand-in hears a peer's SteamID off the port it dials from, so the two ranges must not meet.
func test_stand_in_ports_are_an_account_each() -> void:
	var seen := {}
	for account in SteamTransport.STAND_IN_SPAN:
		var id := LobbyCode.steam_id_of(account)
		for base: int in [SteamTransport.STAND_IN_HOST, SteamTransport.STAND_IN_CLIENT]:
			var port := SteamTransport.stand_in_port(base, id)
			assert_bool(seen.has(port)).is_false()
			seen[port] = true
	assert_int(SteamTransport.STAND_IN_HOST + SteamTransport.STAND_IN_SPAN).is_less_equal(SteamTransport.STAND_IN_CLIENT)


func test_steam_carries_accounts_and_enet_does_not() -> void:
	assert_bool(SteamTransport.new().verifies_accounts()).is_true()
	assert_bool(ENetTransport.new().verifies_accounts()).is_false()
	assert_bool(DebugLatencyTransport.wrapping(SteamTransport.new(), 40, 0, 0).verifies_accounts()).is_true()
	assert_bool(DebugLatencyTransport.wrapping(ENetTransport.new(), 40, 0, 0).verifies_accounts()).is_false()


## A token is the account's that first claimed it; another account presenting it is a newcomer.
func test_a_token_is_held_to_its_first_account() -> void:
	var stub := AccountsStub.new()
	stub.by_peer = {101: "76561197960265760", 202: "76561197960265761"}
	NetClock.transport = stub
	var m := HostMigration.new()
	assert_str(m.claim("ann", 101)).is_equal("ann")
	assert_str(m.claim("ann", 101)).is_equal("ann")
	assert_str(m.claim("ann", 202)).is_equal("ann@76561197960265761")
	assert_int(m.forged).is_equal(1)
	# The forger's own name is his from then on.
	assert_str(m.claim("ann@76561197960265761", 202)).is_equal("ann@76561197960265761")
	m.free()


## Over ENet a token is taken at its word, as M9 left it.
func test_enet_takes_a_token_at_its_word() -> void:
	NetClock.transport = ENetTransport.new()
	var m := HostMigration.new()
	assert_str(m.claim("ann", 101)).is_equal("ann")
	assert_str(m.claim("ann", 202)).is_equal("ann")
	assert_int(m.forged).is_equal(0)
	m.free()


## Every peer learns the accounts from the published order, so a successor can check a returning
## token as well as the host could.
func test_the_order_teaches_every_peer_the_accounts() -> void:
	var stub := AccountsStub.new()
	stub.by_peer = {303: "76561197960265799"}
	NetClock.transport = stub
	var m := HostMigration.new()
	m._apply_order([{"token": "ann", "address": "76561197960265760", "port": 47910}])
	assert_str(String(m.accounts.get("ann", ""))).is_equal("76561197960265760")
	assert_str(m.claim("ann", 303)).is_equal("ann@76561197960265799")
	m.free()
	NetClock.migration_armed = false

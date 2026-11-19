extends RefCounted
class_name JoinTicket
## A join ticket (M24, docs/DESIGN.md "Online play"): what lets a player sit down on a dedicated
## server. A JWT, HS256, signed with a key made for that one match.
##
## [b]Who holds what.[/b] The service (M25) makes a random key per server and hands it to the
## container in its secret environment, beside the report secret. It signs each matched player's
## ticket with that key. The server checks tickets with the same key and nothing else, so nothing
## is baked into the image, and a leaked key opens one match (decided at Start M24).
##
## [b]The claims:[/b]
## [br]- [code]mid[/code]: the match. A ticket for another match is refused.
## [br]- [code]sub[/code]: the Steam account, as a decimal string. It must be in the server's orders.
## [br]- [code]name[/code]: the Steam persona name the service read. The server uses it, not the
##   client's word.
## [br]- [code]iat[/code] / [code]exp[/code]: Unix seconds. The service gives a ticket two minutes.
## [br]- [code]jti[/code]: a nonce, so the server can tell one ticket from another.
## [br]- [code]bld[/code]: the build the player was matched on. The server refuses another build.
##
## [b]Fresh to sit, good to return (decided at Start M24).[/b] A ticket must be unexpired to take a
## chair the first time. Once it has seated its account, the same ticket brings that account back
## while the server lives. That is the server's rule, kept in [DedicatedHost]; this class only reads
## and writes tickets.
##
## [b]The seat token is derived, never the ticket.[/b] Seat tokens are broadcast to every peer, so a
## token that was the ticket would hand the opponent a way in. [method seat_token] is a hash of the
## match and the account: anybody can compute it, and nobody can present it, because a matchmade
## server only takes tickets.

const ALG := "HS256"
## The longest life a ticket may claim, iat to exp. A ticket asking for more is refused whatever its
## signature: the service gives two minutes, and a long-lived ticket travelling in clear UDP is the
## thing the short life is there to prevent.
const MAX_TTL_SEC := 300
## How far a ticket's iat may be in this server's future, for clocks that disagree a little.
const SKEW_SEC := 30
## The service's own life for a ticket (what tools/mint_ticket.py and the checks issue).
const TTL_SEC := 120
## The issuer the service writes.
const ISSUER := "qsj"


## A signed ticket for [param claims], with [param key].
static func mint(key: PackedByteArray, claims: Dictionary) -> String:
	var head := _b64url(JSON.stringify({"alg": ALG, "typ": "JWT"}).to_utf8_buffer())
	var body := _b64url(JSON.stringify(claims).to_utf8_buffer())
	var signing := "%s.%s" % [head, body]
	return "%s.%s" % [signing, _b64url(_hmac(key, signing.to_utf8_buffer()))]


## The claims a service would write for [param account] in [param match_id], issued at
## [param now].
static func claims_for(match_id: String, account: String, persona: String, now: int,
		build: String, ttl := TTL_SEC) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return {"iss": ISSUER, "mid": match_id, "sub": account, "name": persona, "iat": now,
		"exp": now + ttl, "jti": "%08x%08x" % [rng.randi(), rng.randi()], "bld": build}


## Read and check [param ticket] against [param key] at [param now] (Unix seconds).
##
## Returns {ok, claims, why, expired}. [code]ok[/code] means the signature, the shape and the times
## all hold. A ticket that is right in every way but past its [code]exp[/code] comes back with
## [code]ok[/code] false, [code]expired[/code] true and its claims, so the server can apply the
## return rule to it. Nothing else past a bad signature is believed.
static func read(ticket: String, key: PackedByteArray, now: int) -> Dictionary:
	var out := {"ok": false, "claims": {}, "why": "", "expired": false}
	if key.is_empty():
		out.why = "no key"
		return out
	var parts := ticket.split(".")
	if parts.size() != 3:
		out.why = "not a ticket"
		return out
	var head: Variant = _json(parts[0])
	if head is not Dictionary or String((head as Dictionary).get("alg", "")) != ALG:
		# "none", RS256 with an HMAC key, and the rest of the alg-confusion family: one algorithm only.
		out.why = "wrong algorithm"
		return out
	var expected := _hmac(key, ("%s.%s" % [parts[0], parts[1]]).to_utf8_buffer())
	var given := _unb64url(parts[2])
	if given.size() != expected.size() or not Crypto.new().constant_time_compare(given, expected):
		out.why = "bad signature"
		return out
	var claims: Variant = _json(parts[1])
	if claims is not Dictionary:
		out.why = "unreadable claims"
		return out
	var c: Dictionary = claims
	for field: String in ["mid", "sub", "jti", "bld"]:
		if c.get(field, null) is not String or String(c[field]).is_empty():
			out.why = "missing %s" % field
			return out
	if not (c.get("iat", null) is float or c.get("iat", null) is int) \
			or not (c.get("exp", null) is float or c.get("exp", null) is int):
		out.why = "missing times"
		return out
	var iat := int(c.iat)
	var exp := int(c.exp)
	if exp - iat > MAX_TTL_SEC or exp <= iat:
		out.why = "lifetime too long"
		return out
	if iat > now + SKEW_SEC:
		out.why = "issued in the future"
		return out
	out.claims = c
	if now > exp:
		out.why = "expired"
		out.expired = true
		return out
	out.ok = true
	return out


## The claims of [param ticket] without checking anything: a client reads its own ticket this way,
## to know its seat token. Never used to decide anything on a server.
static func peek(ticket: String) -> Dictionary:
	var parts := ticket.split(".")
	if parts.size() != 3:
		return {}
	var claims: Variant = _json(parts[1])
	return claims if claims is Dictionary else {}


## The token a seat is held under for [param account] in [param match_id]. Public by design: see
## the class comment.
static func seat_token(match_id: String, account: String) -> String:
	return "m%s" % ("%s:%s" % [match_id, account]).sha256_text().left(15)


## The server's report signature (M24): HMAC-SHA256 of the body, in hex.
static func sign_hex(key: PackedByteArray, body: PackedByteArray) -> String:
	return _hmac(key, body).hex_encode()


## A key from its base64url form (the environment's), or empty if it does not read as one.
static func key_from(text: String) -> PackedByteArray:
	var trimmed := text.strip_edges()
	if trimmed.is_empty():
		return PackedByteArray()
	return _unb64url(trimmed)


static func key_text(key: PackedByteArray) -> String:
	return _b64url(key)


## A fresh random key, 32 bytes - what the service makes for each server.
static func new_key() -> PackedByteArray:
	return Crypto.new().generate_random_bytes(32)


static func _hmac(key: PackedByteArray, msg: PackedByteArray) -> PackedByteArray:
	return Crypto.new().hmac_digest(HashingContext.HASH_SHA256, key, msg)


static func _json(part: String) -> Variant:
	var raw := _unb64url(part)
	if raw.is_empty():
		return null
	# Quietly: JSON.parse_string prints an engine error for every garbled ticket a stranger sends.
	var json := JSON.new()
	if json.parse(raw.get_string_from_utf8()) != OK:
		return null
	return json.data


static func _b64url(raw: PackedByteArray) -> String:
	return Marshalls.raw_to_base64(raw).replace("+", "-").replace("/", "_").rstrip("=")


static func _unb64url(text: String) -> PackedByteArray:
	for i in text.length():
		var c := text.unicode_at(i)
		var ok := (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or (c >= 48 and c <= 57) \
			or c == 45 or c == 95
		if not ok:
			return PackedByteArray()
	var std := text.replace("-", "+").replace("_", "/")
	while std.length() % 4 != 0:
		std += "="
	return Marshalls.base64_to_raw(std)

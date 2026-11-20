extends Node
class_name MatchReport
## A dedicated server's result, POSTed to the service (M24, docs/DESIGN.md "Online play").
##
## [b]Signed, not sent with a password.[/b] The body goes with
## [code]X-QSJ-Signature: sha256=<hex>[/code], an HMAC-SHA256 of the exact bytes under the
## per-match report key from the server's environment. The service holds the same key (it made
## it), so it can tell the report is this server's and unaltered, and the key itself never travels.
## [code]tools/report_sink.py[/code] checks it the same way, standing in for the service.
##
## [b]Tried until it lands or the server's life runs out.[/b] A report that never arrives is a match
## the service has to void, so a failed POST is retried with backoff before the server gives up and
## says so in its log. Eight tries, the waits doubling from 1 s to at most 15 s: about two minutes,
## enough for an Azure SQL free database to resume from its pause (about a minute, M25).
##
## [b]The same signed POST says the server is ready[/b] (M25): a second one, tagged [code]ready[/code],
## goes to the orders' [code]ready_url[/code] once the session listens.

signal finished(ok: bool)

const TRIES := 8
const TIMEOUT_SEC := 10.0
## The longest wait between two tries.
const MAX_WAIT_SEC := 15.0

var url := ""
## What the log lines start with: "report", or "ready" for the ready note.
var tag := "report"
var tries := TRIES
var key := PackedByteArray()
var match_id := ""
## Whether a report is being sent now.
var busy := false
## Whether the service took one: a 2xx.
var delivered := false
## What the service answered, when it answered JSON (M26: the rematch note's next match).
var answer := {}
var attempts := 0
var _body := PackedByteArray()


## Send [param report]. Once per server: a second call is ignored.
func send(report: Dictionary) -> void:
	if busy or delivered or not _body.is_empty():
		return
	_body = JSON.stringify(report).to_utf8_buffer()
	# Its own line, whole, for the checks (memory: new log fields go on new lines).
	print("[%s] %s" % [tag, _body.get_string_from_utf8()])
	if url == "":
		print("[%s] no %s URL; not sent" % [tag, tag])
		finished.emit(false)
		return
	busy = true
	_send()


static func signature(body: PackedByteArray, with_key: PackedByteArray) -> String:
	return "sha256=%s" % JoinTicket.sign_hex(with_key, body)


func _send() -> void:
	var wait := 1.0
	while attempts < tries:
		attempts += 1
		var http := HTTPRequest.new()
		http.timeout = TIMEOUT_SEC
		add_child(http)
		var headers := PackedStringArray([
			"Content-Type: application/json",
			"X-QSJ-Match: %s" % match_id,
			"X-QSJ-Signature: %s" % signature(_body, key),
		])
		var err := http.request_raw(url, headers, HTTPClient.METHOD_POST, _body)
		var code := 0
		var result := err
		if err == OK:
			var got: Array = await http.request_completed
			result = int(got[0])
			code = int(got[1])
			var parsed: Variant = JSON.parse_string((got[3] as PackedByteArray).get_string_from_utf8())
			answer = parsed if parsed is Dictionary else {}
		http.queue_free()
		if result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300:
			delivered = true
			busy = false
			print("[%s] delivered: HTTP %d after %d tr%s" % [tag, code, attempts, "y" if attempts == 1 else "ies"])
			finished.emit(true)
			return
		print("[%s] try %d failed: result %d, HTTP %d" % [tag, attempts, result, code])
		# A refusal is an answer: asking again changes nothing (M26: a rematch the service turned down).
		if result == HTTPRequest.RESULT_SUCCESS and code >= 400 and code < 500 and code != 408 and code != 429 and tag == "rematch":
			break
		if attempts < tries:
			await get_tree().create_timer(wait).timeout
			wait = minf(wait * 2.0, MAX_WAIT_SEC)
	busy = false
	print("[%s] not delivered after %d tries" % [tag, attempts])
	finished.emit(false)

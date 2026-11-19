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
## the service has to void, so a failed POST is retried with backoff - five tries over about half a
## minute - before the server gives up and says so in its log.

signal finished(ok: bool)

const TRIES := 5
const TIMEOUT_SEC := 10.0

var url := ""
var key := PackedByteArray()
var match_id := ""
## Whether a report is being sent now.
var busy := false
## Whether the service took one: a 2xx.
var delivered := false
var attempts := 0
var _body := PackedByteArray()


## Send [param report]. Once per server: a second call is ignored.
func send(report: Dictionary) -> void:
	if busy or delivered or not _body.is_empty():
		return
	_body = JSON.stringify(report).to_utf8_buffer()
	# Its own line, whole, for the checks (memory: new log fields go on new lines).
	print("[report] %s" % _body.get_string_from_utf8())
	if url == "":
		print("[report] no report URL; not sent")
		finished.emit(false)
		return
	busy = true
	_send()


static func signature(body: PackedByteArray, with_key: PackedByteArray) -> String:
	return "sha256=%s" % JoinTicket.sign_hex(with_key, body)


func _send() -> void:
	var wait := 1.0
	while attempts < TRIES:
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
			var answer: Array = await http.request_completed
			result = int(answer[0])
			code = int(answer[1])
		http.queue_free()
		if result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300:
			delivered = true
			busy = false
			print("[report] delivered: HTTP %d after %d tr%s" % [code, attempts, "y" if attempts == 1 else "ies"])
			finished.emit(true)
			return
		print("[report] try %d failed: result %d, HTTP %d" % [attempts, result, code])
		if attempts < TRIES:
			await get_tree().create_timer(wait).timeout
			wait *= 2.0
	busy = false
	print("[report] not delivered after %d tries" % attempts)
	finished.emit(false)

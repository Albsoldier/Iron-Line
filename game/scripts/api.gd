## Talks to Iron Line's API Worker over HTTPS. Each call returns, when awaited,
## {ok: bool, status: int, data: Dictionary, error: String}; error is "offline" when
## no server is configured or it can't be reached.
##
## The server address is the project setting iron_line/api_base_url (empty in the
## repository; set at build time), or the IRON_LINE_API_URL environment variable.
extends Node

const TIMEOUT := 12.0

var base_url := ""
var token := ""


func _ready() -> void:
	base_url = OS.get_environment("IRON_LINE_API_URL")
	if base_url == "":
		base_url = String(ProjectSettings.get_setting("iron_line/api_base_url", ""))
	base_url = base_url.strip_edges().trim_suffix("/")


func is_configured() -> bool:
	return base_url != ""


func call_api(method: int, path: String, body = null, authed := true) -> Dictionary:
	if not is_configured():
		return {"ok": false, "status": 0, "data": {}, "error": "offline"}
	var http := HTTPRequest.new()
	http.timeout = TIMEOUT
	add_child(http)
	var headers := PackedStringArray(["Content-Type: application/json"])
	if authed and token != "":
		headers.append("Authorization: Bearer " + token)
	var payload := "" if body == null else JSON.stringify(body)
	var err := http.request(base_url + path, headers, method, payload)
	if err != OK:
		http.queue_free()
		return {"ok": false, "status": 0, "data": {}, "error": "offline"}
	var res: Array = await http.request_completed
	http.queue_free()
	var result: int = res[0]
	var status: int = res[1]
	if result != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "status": 0, "data": {}, "error": "offline"}
	var text := (res[3] as PackedByteArray).get_string_from_utf8()
	var data = JSON.parse_string(text) if text != "" else {}
	if not (data is Dictionary):
		data = {}
	var ok := status >= 200 and status < 300
	return {"ok": ok, "status": status, "data": data, "error": "" if ok else String(data.get("error", "http_%d" % status))}

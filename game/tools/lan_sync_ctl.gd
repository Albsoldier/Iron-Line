## Test-only remote control for lan_sync_test.gd: lives at Main/TestCtl in the host and
## every client process. The host tells clients what to do (`act`); clients answer
## with reports (`report`). Nothing in the game uses it.
extends Node

## Client: runs an action and returns a report (Dictionary) or {}.
var handler := Callable()
## Host: reports received, by sender peer id (the newest of each kind).
var reports := {}


func _init() -> void:
	name = "TestCtl"
	process_mode = Node.PROCESS_MODE_ALWAYS


@rpc("authority", "reliable")
func act(action: String, args: Array) -> void:
	if handler.is_valid():
		handler.call(action, args)


@rpc("any_peer", "reliable")
func report(kind: String, data: Dictionary) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not reports.has(id):
		reports[id] = {}
	reports[id][kind] = data

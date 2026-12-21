class_name OutboxQueue
extends RefCounted
## Offline operation queue with unique ids, batching and exponential backoff.
## Operations are never discarded because an upload failed; only a confirmed sync removes them.

const MAX_BACKOFF := 3600.0
const BASE_BACKOFF := 15.0

var items: Array  ## persisted array of Dictionaries (shared with SaveManager.data["outbox"])

func _init(backing: Array) -> void:
	items = backing

static func backoff_seconds(attempts: int) -> float:
	return minf(MAX_BACKOFF, BASE_BACKOFF * pow(2.0, float(maxi(0, attempts - 1))))

static func new_id() -> String:
	return "op_" + Crypto.new().generate_random_bytes(10).hex_encode()

func enqueue(type: String, payload: Dictionary) -> String:
	var id := new_id()
	items.append({"id": id, "type": type, "payload": payload, "created": Time.get_unix_time_from_system(),
		"attempts": 0, "next_try": 0.0})
	return id

func due_batch(max_count: int, now: float) -> Array:
	var out: Array = []
	for it in items:
		if float(it["next_try"]) <= now:
			out.append(it)
			if out.size() >= max_count:
				break
	return out

func mark_synced(ids: Array) -> void:
	for i in range(items.size() - 1, -1, -1):  # in place: `items` is shared with the save data
		if ids.has(items[i]["id"]):
			items.remove_at(i)

func mark_failed(ids: Array, now: float) -> void:
	for it in items:
		if ids.has(it["id"]):
			it["attempts"] = int(it["attempts"]) + 1
			it["next_try"] = now + backoff_seconds(int(it["attempts"]))

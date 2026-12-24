extends RefCounted

var epoch: int
var offset := 18000.0
var rate := 600.0

func advance(delta: float):
	offset = clampf(offset + delta * rate, 0, 86400)
	if (offset == 0 and rate < 0) or (offset == 86400 and rate > 0):
		rate = 0

func stamp() -> String:
	return Time.get_datetime_string_from_unix_time(epoch + int(offset), true)

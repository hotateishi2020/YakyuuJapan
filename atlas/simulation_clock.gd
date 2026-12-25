extends RefCounted

var epoch: int
var offset := 4200.0
var rate := 200.0
var earliest := 0.0
var duration := 0.0
var looping := false

func advance(delta: float):
	var next := offset + delta * rate
	if looping and duration > 0:
		offset = earliest + fposmod(next-earliest, duration-earliest)
	else:
		offset = clampf(next, earliest, duration)
		if (offset == earliest and rate < 0) or (offset == duration and rate > 0):
			rate = 0

func stamp() -> String:
	return Time.get_datetime_string_from_unix_time(epoch + 9*3600 + floori(offset), true)

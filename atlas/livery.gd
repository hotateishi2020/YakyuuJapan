extends RefCounted

# 配色の切り替えを地図と挿絵で共有する。編成全体の情報は変更しない。
static func car(v: Dictionary, index: int) -> Dictionary:
	if index==0 and v.has("engine"):
		return v.engine
	var pattern: String = v.get("pattern","")
	if pattern=="birds" and index==1:
		return v.merged({"body":v.second},true)
	if v.has("orange_first") and (index<4)==v.orange_first:
		return v.merged({"body":"ed7226","stripe":"612e21","accent":"ee7027","pattern":"orange"},true)
	return v

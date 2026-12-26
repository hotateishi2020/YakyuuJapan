extends RefCounted
# 時刻表のない区間を走行する説明用の編成。特定の形式・実在便としては扱わない。
var runs := []

# 収支区間の境界で折り返さないよう、分岐のない接続点を結合する。
func continuous(parts: Array) -> Array:
	var ends := {}
	for i in parts.size():
		var path: PackedVector2Array = parts[i].pts
		for endpoint in [path[0],path[-1]]:
			ends.get_or_add(endpoint,[]).append(i)
	var taken := {}
	var paths := []
	for i in parts.size():
		if taken.has(i):
			continue
		var pts: PackedVector2Array = parts[i].pts.duplicate()
		taken[i] = true
		for direction in 2:
			pts.reverse()
			while ends[pts[-1]].size()==2:
				var pair: Array = ends[pts[-1]]
				var next: int = pair[1] if taken.has(pair[0]) else pair[0]
				if taken.has(next):
					break
				taken[next] = true
				var tail: PackedVector2Array = parts[next].pts.duplicate()
				if tail[0]!=pts[-1]:
					tail.reverse()
				pts.append_array(tail.slice(1))
		var box := Rect2(pts[0],Vector2.ZERO)
		for point in pts:
			box = box.expand(point)
		paths.append({"pts":pts,"box":box})
	return paths

func register(id: int, line: Dictionary):
	var bullet: bool = "新幹線" in line.name
	var mono: bool = "モノレール" in line.title
	var cable: bool = "ケーブル" in line.title or "鋼索" in line.title
	var stripe: String = {"JR北海道":"46a568","JR東日本":"7db855","JR東海":"f29036","JR西日本":"2679c5","JR四国":"38a7c8"}.get(line.op,"ba5153")
	var color := "16469b" if bullet else stripe
	var body := "f5faff" if bullet else "cbd4dd"
	if bullet and line.op in ["JR北海道","JR東日本"] and line.name!="北陸新幹線":
		body = "31a59d"
		color = "d6498f"
	var style := "bullet" if bullet else ("mono" if mono else ("cable" if cable else "local"))
	var model := "高速列車" if bullet else ("モノレール" if mono else ("ケーブルカー" if cable else "一般列車"))
	var v := {"body":body,"stripe":color,"accent":color,"pattern":"belt","nose":0.55 if bullet else 0.12,
		"cars":(16 if line.name in ["東海道新幹線","山陽新幹線"] else 8) if bullet else (1 if cable else (2 if mono else 3)),
		"name":model,"style":style,"spec":"説明用の配色・両数。形式と運行実績は未確認","extra":"2025年末の線路形状に沿う模擬運行"}
	var examples := {
		"東海道新幹線":["N700S",16,"fafcff","194996"],
		"山陽新幹線":["N700S",16,"fafcff","194996"],
		"東北新幹線":["E5系",10,"239d93","d6488b"],
		"北海道新幹線":["E5系",10,"239d93","d6488b"],
		"上越新幹線":["E7系",12,"2d61a0","c4855c"],
		"北陸新幹線":["E7系・W7系",12,"2d61a0","c4855c"],
		"大阪環状線":["323系",8,"c9ced2","f27735"],
		"12号線大江戸線":["12-600形",8,"cdd1d4","b92762"],
		"沖縄都市モノレール線":["ゆいレール",3,"e5e4dc","a63747"]}
	if line.op=="JR東日本" and line.name=="山手線":
		examples[line.name]=["E235系",11,"c7ced0","86c64b"]
	if examples.has(line.name):
		var ref: Array = examples[line.name]
		model = ref[0]+" 例"
		v.merge({"name":model,"cars":ref[1],"body":ref[2],"stripe":ref[3],"accent":ref[3],
			"spec":"代表的な編成の模式図・実際の配車は未確認"},true)
	var paths := continuous(line.pieces)
	var longest := 0.0
	for piece in paths:
		longest = maxf(longest,piece.pts.size())
	for part in paths:
		if part.pts.size()<longest and part.pts.size()<24:
			continue
		var points: PackedVector2Array = part.pts
		var distances := PackedFloat64Array([0.0])
		for j in range(1,points.size()):
			var delta := (points[j]-points[j-1])*Vector2(90,111)
			distances.append(distances[-1]+delta.length())
		var km := distances[-1]
		if km<0.01 or (km<2 and points.size()<longest):
			continue
		var count := clampi(ceili(km/(130 if bullet else 80)),1,6)
		for j in count:
			var e := {"national":true,"kind":4,"line_id":id,"name":"模擬・%04d"%(runs.size()+1),
				"info":line.title,"model":model,"vehicle":v,"shape":points,"certainty":"模擬運行","source":"国土数値情報 2025年末"}
			runs.append({"entity":e,"lengths":distances,"period":maxf(100,km*3600/(220 if bullet else 48)),
				"phase":fposmod(id*0.618+float(j)/count,1.0),"box":part.box})

func active(seconds: float, area: Rect2) -> Array:
	var states := []
	for run in runs:
		if not area.intersects(run.box,true):
			continue
		var distances: PackedFloat64Array = run.lengths
		var phase := fposmod(seconds/run.period+run.phase,2.0)
		var distance := pingpong(phase,1.0)*distances[-1]
		var i := clampi(distances.bsearch(distance),1,distances.size()-1)
		var pts: PackedVector2Array = run.entity.shape
		var span := distances[i]-distances[i-1]
		var p := pts[i-1].lerp(pts[i],(distance-distances[i-1])/span if span>0 else 0.0)
		if area.has_point(p):
			states.append({"entity":run.entity,"segment":i-1,"point":p,"reverse":phase>1,"status":"線路上を往復・時刻表なし"})
	return states

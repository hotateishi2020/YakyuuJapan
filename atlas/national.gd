extends Control
# 全国の静的な収支地図。九州の再生時計や列車データとは独立する。
signal closed
const DATA = preload("res://data_manager.gd")
const REGIONS = {
	"全国":[134.6,35.8,20,21.5],"北海道":[141.8,43,7,4.4],"東北":[140.5,39,4.7,6.2],
	"関東":[139.6,36,3.4,3.2],"中部":[137.9,36.1,5.5,5.1],"近畿":[135.6,34.8,3.7,3.7],
	"中国":[132.8,35,5.4,2.6],"四国":[133.5,33.7,4,2.4],"九州":[130.7,32.6,3.6,3.6],
	"沖縄":[127.72,26.23,0.19,0.15]}
const JR_OPERATORS = ["JR北海道","JR東日本","JR東海","JR西日本","JR四国","JR九州"]
const JR = Color("45db93")
const BULLET = Color("ff626e")
const LOCAL = Color("b6c7d7")
const LOSS = Color("ff723c")
const INK = Color("091522")
const MUTED = Color("aac2d6")
var lines := []
var accounts := []
var land := []
var canvas := Control.new()
var pulse := Node2D.new()
var list := ItemList.new()
var search := LineEdit.new()
var only := CheckBox.new()
var blink := CheckBox.new()
var count := Label.new()
var info := PanelContainer.new()
var heading := Label.new()
var report := RichTextLabel.new()
var center := Vector2.ZERO
var scale_px := 1.0
var selected := -1
var selected_code := -1
var start := Vector2.ZERO
var dragging := false
var visible_paths := []
var losses := []
var previous_click := Vector2(-100,-100)
var cycle := 0
var banner := Label.new()
var route_choices := OptionButton.new()

func geo(lon,lat) -> Vector2:
	return Vector2((lon-136.0)*0.81,36.0-lat)

func path(raw) -> PackedVector2Array:
	var result := PackedVector2Array()
	for xy in raw:
		result.append(geo(xy[0],xy[1]))
	return result

func bounds(points: PackedVector2Array) -> Rect2:
	var rect := Rect2(points[0],Vector2.ZERO)
	for p in points:
		rect = rect.expand(p)
	return rect

func loss(code: int) -> bool:
	if code<0:
		return false
	var value = accounts[code][5]
	return float(value.trim_suffix("%"))<100 if value is String else value<0

func load_network():
	var data := DATA.read("res://data/national.json")
	accounts = data.accounts
	for ring in data.land:
		var pts := path(ring)
		land.append([Transform2D.IDENTITY.scaled(Vector2.ONE*1000)*pts,bounds(pts)])
	for row in data.lines:
		var title: String = row[0]+"　"+row[1]
		var pieces := []
		var box := Rect2()
		var terms := title
		if row[0]=="沖縄都市モノレール":
			terms += " ゆいレール"
		if row[0]=="東京都":
			terms += " 都営"+row[1].get_slice("号線",1)
		if row[0] in JR_OPERATORS:
			terms += " "+row[1].trim_suffix("線")+"本線"
		if row[0]=="大阪市高速電気軌道":
			terms += " 大阪メトロ osaka metro"
		if row[0]=="東京地下鉄":
			terms += " 東京メトロ"
		for st in row[2]:
			terms += " "+st[0]
		for entry in row[3]:
			var pts := path(entry[1])
			var rect := bounds(pts)
			box = rect if pieces.is_empty() else box.merge(rect)
			pieces.append({"pts":pts,"box":rect,"code":int(entry[0])})
		var color := BULLET if "新幹線" in row[1] else (JR if row[0] in JR_OPERATORS else LOCAL)
		lines.append({"title":title,"terms":terms.to_lower(),"pieces":pieces,"box":box,"color":color,
			"stations":row[2],"codes":row[4].map(func(c):return int(c)),"op":row[0],"name":row[1]})

func button(parent,title,callback):
	var b := Button.new()
	b.text = title
	b.pressed.connect(callback)
	parent.add_child(b)
	return b

func label(parent,title,font_size):
	var l := Label.new()
	l.text = title
	l.add_theme_font_size_override("font_size",font_size)
	parent.add_child(l)
	return l

func _ready():
	load_network()
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = INK
	add_child(bg)
	bg.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var column := VBoxContainer.new()
	add_child(column)
	column.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	column.offset_left = 12
	column.offset_right = -12
	column.offset_top = 8
	column.offset_bottom = -8
	var nav := HBoxContainer.new()
	column.add_child(nav)
	button(nav,"‹ 九州の再生画面",func():closed.emit())
	label(nav,"  全国鉄道収支  ",21)
	for region in REGIONS:
		button(nav,region,func():region_view(region))
	blink.text = "赤字区間を点滅"
	blink.toggled.connect(func(on):pulse.visible = on)
	nav.add_child(blink)
	var body := HBoxContainer.new()
	body.size_flags_vertical = SIZE_EXPAND_FILL
	column.add_child(body)
	var side := VBoxContainer.new()
	side.custom_minimum_size.x = 264
	body.add_child(side)
	search.placeholder_text = "路線・駅・事業者を検索"
	search.clear_button_enabled = true
	search.text_changed.connect(func(_v):filter_lines())
	side.add_child(search)
	only.text = "収支のある路線だけを一覧表示"
	only.toggled.connect(func(_v):filter_lines())
	side.add_child(only)
	side.add_child(count)
	list.size_flags_vertical = SIZE_EXPAND_FILL
	list.item_selected.connect(func(i):choose(list.get_item_metadata(i),-1,true))
	side.add_child(list)
	label(side,"● 新幹線",14).modulate = BULLET
	label(side,"● JR在来線",14).modulate = JR
	label(side,"● 私鉄・公営など",14).modulate = LOCAL
	label(side,"● 赤字区間（点滅時）",14).modulate = LOSS
	canvas.size_flags_horizontal = SIZE_EXPAND_FILL
	canvas.clip_contents = true
	body.add_child(canvas)
	canvas.draw.connect(draw_map)
	canvas.gui_input.connect(input_map)
	canvas.resized.connect(redraw)
	canvas.add_child(pulse)
	pulse.draw.connect(draw_loss)
	pulse.hide()
	var tween := create_tween().set_loops().set_trans(Tween.TRANS_SINE)
	tween.tween_property(pulse,"modulate:a",0.06,0.7)
	tween.tween_property(pulse,"modulate:a",1.0,0.7)
	column.add_child(banner)
	banner.add_theme_font_size_override("font_size",14)
	banner.modulate = MUTED
	var style := StyleBoxFlat.new()
	style.bg_color = Color("091625fa")
	style.set_content_margin_all(14)
	style.set_corner_radius_all(8)
	style.border_color = Color("466786")
	style.set_border_width_all(1)
	info.add_theme_stylebox_override("panel",style)
	canvas.add_child(info)
	info.set_anchors_preset(PRESET_TOP_RIGHT)
	info.offset_left = -448
	info.offset_right = -12
	info.offset_top = 12
	info.offset_bottom = 350
	var panel := VBoxContainer.new()
	info.add_child(panel)
	var row := HBoxContainer.new()
	panel.add_child(row)
	heading.size_flags_horizontal = SIZE_EXPAND_FILL
	heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	heading.add_theme_font_size_override("font_size",18)
	row.add_child(heading)
	heading.mouse_filter = MOUSE_FILTER_STOP
	heading.mouse_default_cursor_shape = CURSOR_MOVE
	heading.gui_input.connect(func(event):
		if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			info.position = (info.position+event.relative).clamp(Vector2.ZERO,(canvas.size-info.size).max(Vector2.ZERO)))
	button(row,"拡大",func():choose(selected,selected_code,true))
	button(row,"×",clear_selection)
	report.bbcode_enabled = true
	report.size_flags_vertical = SIZE_EXPAND_FILL
	report.add_theme_font_size_override("normal_font_size",15)
	route_choices.fit_to_longest_item = false
	route_choices.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	route_choices.item_selected.connect(func(i):choose(selected,route_choices.get_item_metadata(i),true))
	panel.add_child(route_choices)
	panel.add_child(report)
	info.hide()
	filter_lines()
	region_view.call_deferred("全国")

func filter_lines():
	list.clear()
	var query := search.text.strip_edges().to_lower()
	for id in lines.size():
		var line = lines[id]
		if (only.button_pressed and not line.codes) or (not query.is_empty() and query not in line.terms):
			continue
		var idx := list.add_item(line.title)
		list.set_item_tooltip(idx,line.title+"　"+("公表収支あり" if line.codes else "収支未収録"))
		list.set_item_metadata(idx,id)
		list.set_item_custom_fg_color(idx,line.color)
	count.text = "%d / %d 路線" % [list.item_count,lines.size()]

func clear_selection():
	selected = -1
	selected_code = -1
	info.hide()
	list.deselect_all()
	banner.text = "線路をクリックで収支表示　／　同じ地点を再クリックで切替　／　未収録は黒字・赤字不明　　国土数値情報 2025年末（加工）・Natural Earth"
	redraw()

func region_view(region):
	clear_selection()
	var r = REGIONS[region]
	center = geo(r[0],r[1])
	scale_px = minf(canvas.size.x/(r[2]*0.81),canvas.size.y/r[3])
	redraw()

func redraw():
	canvas.queue_redraw()
	pulse.queue_redraw()

func screen(p: Vector2) -> Vector2:
	return (p-center)*scale_px+canvas.size/2

func draw_map():
	canvas.draw_rect(Rect2(Vector2.ZERO,canvas.size),Color("0c2032"))
	var area := Rect2(center-canvas.size/(2*scale_px),canvas.size/scale_px).grow(4/scale_px)
	var tr := Transform2D(Vector2.RIGHT*scale_px,Vector2.DOWN*scale_px,screen(Vector2.ZERO))
	canvas.draw_set_transform(screen(Vector2.ZERO),0,Vector2.ONE*scale_px/1000)
	for ring in land:
		if area.intersects(ring[1]):
			canvas.draw_colored_polygon(ring[0],Color("23465a"))
	canvas.draw_set_transform(Vector2.ZERO)
	visible_paths.clear()
	losses.clear()
	var width := clampf(scale_px/220,1.05,2.6)
	for phase in 3:
		for id in lines.size():
			var line = lines[id]
			if phase!=(2 if id==selected else int(line.color==BULLET)) or not area.intersects(line.box,true):
				continue
			for part in line.pieces:
				if not area.intersects(part.box,true):
					continue
				var points: PackedVector2Array = tr*part.pts
				visible_paths.append([id,part.code,points,tr*part.box])
				if loss(part.code):
					losses.append(points)
				var color: Color = line.color
				if selected>=0 and id!=selected:
					color = color.darkened(0.44)
				var matched: bool = part.code==selected_code and selected_code>=0
				if id==selected or matched:
					canvas.draw_polyline(points,INK,6,true)
					if matched:
						color = Color("fff4a1")
				canvas.draw_polyline(points,color,4.0 if id==selected or matched else width,true)
	if selected>=0:
		var used := []
		for st in lines[selected].stations:
			var p := screen(geo(st[1],st[2]))
			if not Rect2(Vector2.ZERO,canvas.size).has_point(p):
				continue
			canvas.draw_circle(p,3,Color.WHITE)
			var box := Rect2(p+Vector2(5,-12),Vector2(st[0].length()*15+5,21))
			if used.any(func(b):return b.intersects(box)):
				continue
			used.append(box)
			canvas.draw_string_outline(ThemeDB.fallback_font,p+Vector2(6,4),st[0],HORIZONTAL_ALIGNMENT_LEFT,-1,14,4,INK)
			canvas.draw_string(ThemeDB.fallback_font,p+Vector2(6,4),st[0],HORIZONTAL_ALIGNMENT_LEFT,-1,14)
	else:
		for city in [["札幌",141.35,43.07],["青森",140.74,40.83],["仙台",140.88,38.26],["新潟",139.06,37.91],["東京",139.77,35.68],["名古屋",136.88,35.17],["大阪",135.5,34.7],["広島",132.48,34.4],["高松",134.05,34.35],["博多",130.42,33.59],["鹿児島",130.56,31.58],["那覇",127.68,26.21]]:
			var pos := screen(geo(city[1],city[2]))
			canvas.draw_string_outline(ThemeDB.fallback_font,pos,city[0],HORIZONTAL_ALIGNMENT_LEFT,-1,14,4,INK)
			canvas.draw_string(ThemeDB.fallback_font,pos,city[0],HORIZONTAL_ALIGNMENT_LEFT,-1,14)
	pulse.queue_redraw()

func draw_loss():
	for pts in losses:
		pulse.draw_polyline(pts,LOSS,clampf(scale_px/90,2.3,4.5),true)

func zoom_at(pos: Vector2,factor: float):
	var pivot := pos-canvas.size/2
	var before := scale_px
	scale_px = clampf(before*factor,12,24000)
	center += pivot*(1/before-1/scale_px)
	redraw()

func input_map(event):
	if event is InputEventMouseButton:
		if event.button_index==MOUSE_BUTTON_LEFT:
			if event.pressed:
				start = event.position
				dragging = true
			else:
				if dragging and start.distance_to(event.position)<5:
					pick(event.position)
				dragging = false
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			zoom_at(event.position,1.25 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 0.8)
	elif event is InputEventMouseMotion and dragging:
		center -= event.relative/scale_px
		redraw()
	elif event is InputEventMagnifyGesture:
		zoom_at(event.position,event.factor)
	elif event is InputEventPanGesture:
		center += event.delta*15/scale_px
		redraw()

func pick(p: Vector2):
	var hits := {}
	for entry in visible_paths:
		if not entry[3].grow(7).has_point(p):
			continue
		var pts: PackedVector2Array = entry[2]
		for j in range(1,pts.size()):
			var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p,pts[j-1],pts[j]))
			if d<7 and (not hits.has(entry[0]) or d<hits[entry[0]][0]):
				hits[entry[0]] = [d,entry[1]]
	if hits.is_empty():
		clear_selection()
		return
	var ids := hits.keys()
	ids.sort_custom(func(a,b):return hits[a][0]<hits[b][0] or (hits[a][0]==hits[b][0] and a<b))
	cycle = (cycle+1)%ids.size() if previous_click.distance_to(p)<2 else 0
	previous_click = p
	var id = ids[cycle]
	choose(id,hits[id][1],false)

func number(value: float) -> String:
	var parts := ("%.3f" % absf(value)).split(".")
	var whole := parts[0]
	var i := whole.length()-3
	while i>0:
		whole = whole.insert(i,",")
		i -= 3
	return ("−" if value<0 else "")+whole+("" if parts[1]=="000" else "."+parts[1])

func choose(id: int,code: int,fit: bool):
	selected = id
	selected_code = code
	var line = lines[id]
	if fit:
		info.position = Vector2(canvas.size.x-448,12)
		var area: Rect2 = line.box
		if code>=0:
			var first := true
			for other in lines:
				if code not in other.codes:
					continue
				for piece in other.pieces:
					if piece.code==code:
						area = piece.box if first else area.merge(piece.box)
						first = false
		var span: Vector2 = area.size.max(Vector2(0.012,0.012))
		scale_px = clampf(minf((canvas.size.x-470)/span.x,canvas.size.y/span.y)*0.86,12,24000)
		center = area.get_center()+Vector2(225/scale_px,0)
	for i in list.item_count:
		if list.get_item_metadata(i)==id:
			list.select(i)
			list.ensure_current_is_visible()
			break
	route_choices.clear()
	route_choices.visible = not line.codes.is_empty()
	route_choices.add_item("路線全体を表示")
	route_choices.set_item_metadata(0,-1)
	for entry in line.codes:
		var account = accounts[entry]
		var choice := route_choices.item_count
		route_choices.add_item(("赤字　" if loss(entry) else "黒字　")+(account[1] if account[2]=="全線" else account[2]))
		route_choices.set_item_metadata(choice,entry)
		if code==entry:
			route_choices.select(choice)
	heading.text = line.name
	heading.tooltip_text = line.title
	heading.modulate = line.color
	info.show()
	banner.text = line.title+"　／　%d 駅・停留場　／　2025年末の線形　／　駅間の境界は概略　／　運休区間を含む" % line.stations.size()
	var text: String = "[color=#b2cfe2]"+line.op+"　・　%d 駅・停留場[/color]\n" % line.stations.size()
	if not line.codes:
		text += "\n路線別収支は未収録です。\n黒字・赤字の判定は行っていません。"
		if line.op=="JR九州" and line.name=="肥薩線":
			text += "\n2025年度は災害運休を含むため未算出。"
		if line.op=="JR九州" and line.name=="長崎線":
			text += "\n江北～諫早の2025年度収支は非公表。"
	else:
		var period: String = {"JR西日本":"2023～2025年度平均","JR東日本":"2024年度","東京都":"2025年度 決算に基づく推計"}.get(line.op,"2025年度")
		text += period+"　（金額は百万円）\n"
		var metric: String = {"JR西日本":"運輸収入と営業費用の比率","東京都":"決算配分後の損益","JR東日本":"運輸収入と営業費用の収支","名古屋市":"営業収支"}.get(line.op,"営業損益")
		text += "[color=#9bb7cc]判定基準　"+metric+"[/color]\n"
		if code<0 and not fit:
			text += "[color=#ffcd83]クリック地点の収支は未収録[/color]\n"
		var order: Array = line.codes.duplicate()
		if code>=0:
			order.erase(code)
			order.push_front(code)
		for index in order:
			var a = accounts[int(index)]
			var negative := loss(int(index))
			var col := "#ff997c" if negative else "#70e2bb"
			var value: String = ("収支率 "+a[5]) if a[5] is String else ("▲" if negative else "+")+number(absf(a[5]))
			var name: String = a[1] if a[2]=="全線" else a[2]
			if a[1]=="名城・名港線":
				name += " 合算"
			if a[2]=="南千歳～帯広":
				name += "（石勝・根室線）"
			text += "\n"+("▶ " if int(index)==code else "")+name+"   [color="+col+"]"+("赤字 " if negative else "黒字 ")+value+"[/color]\n"
			var items := "営業収益 %s　営業費 %s"
			match line.op:
				"JR西日本","JR東日本":items = "運輸収入 %s　営業費用 %s"
				"東京都":items = "収入 %s　支出 %s"
				"名古屋市":items = "営業係数 %s　経常収支 %s"
			text += "[color=#b2cfe2]"+items%[("%.1f" % a[3] if line.op=="名古屋市" else number(a[3])),number(a[4])]+"[/color]\n"
		var note: String = {"JR西日本":"収支率は収入÷費用。100％未満が赤字。","名古屋市":"判定は営業収支。名城・名港線は合算。","JR四国":"営業費は直接費。松山～宇和島は内子線経由。","JR北海道":"札幌圏は桑園～北海道医療大学、小樽～札幌、札幌～岩見沢、白石～苫小牧の合計。","東京都":"収入と支出を営業キロ等で各路線に配分。"}.get(line.op,"端数処理により差額と公表損益が異なる場合があります。")
		if line.op=="JR北海道" and not order.any(func(c):return accounts[c][2]=="札幌圏4区間合計"):
			note = "線区別の営業収益・営業費用・営業損益。"
		if line.op=="JR九州" and line.name=="日豊線":
			note = "都城～国分は災害による運休を含み未算出。"
		text += "\n[color=#9bb7cc]"+note+"\n公表単位で表示。未収録区間は判定対象外。[/color]"
	report.text = text
	report.scroll_to_line(0)
	redraw()

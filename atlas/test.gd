extends SceneTree

func _initialize():
	run.call_deferred()

func check_tracks():
	var layout = preload("res://track_layout.gd").new()
	var routes := []
	var a := Vector2(10,50)
	var b := Vector2(190,50)
	for pair in [[a,b],[b,a],[a,b],[Vector2(100,5),Vector2(100,95)]]:
		routes.append({"pieces":[{"poly":PackedVector2Array(pair),"bounds":Rect2(pair[0],pair[1]-pair[0]).abs()}]})
	for pan in [Vector2.ZERO,Vector2(16,7)]:
		layout.build(routes,Transform2D(0,pan),Vector2(200,100),5.6)
		var p: Vector2 = Vector2(100,50)+pan
		for i in 3:
			for j in i:
				assert(layout.displacement(p,i).distance_to(layout.displacement(p,j))>5)
		assert(layout.displacement(p,3).is_zero_approx())

	routes[0].category = "新幹線"
	layout.build(routes,Transform2D.IDENTITY,Vector2(210,100),5.6)
	assert(layout.displacement(Vector2(100,50),0).is_zero_approx())

# 描画した折れ線を直接参照し、車両の中心が外れていないか検証する。
func check_centers(map, hit: Dictionary):
	var layout = map.layout_tracks
	var allowed: Dictionary = layout.train_group(hit.state.entity)
	assert(not allowed.is_empty())
	for car in hit.cars:
		var p: Vector2 = car-layout.offset
		var best := INF
		for piece in layout.pieces:
			if not allowed.has(piece.id) or not piece.bounds.has_point(p):
				continue
			var points: PackedVector2Array = piece.points
			for j in range(1,points.size()):
				best = minf(best,p.distance_to(Geometry2D.get_closest_point_to_segment(p,points[j-1],points[j])))
		assert(best<0.1,"%s 線路との距離 %.2f px" % [hit.name,best])

func run():
	check_tracks()
	# 実マウスの移動とテスト用ホバーイベントが競合しないようにする。
	root.gui_disable_input = true
	var app = load("res://main.tscn").instantiate()
	root.add_child(app)
	assert(app.clock.rate == 200 and app.speed.item_count == 26)
	assert(app.rates[app.speed.selected] == 200)
	for rate in range(0,101,20) + [50] + range(200,2001,100):
		var index = app.rates.find(rate)
		assert(index >= 0)
		app.speed.select(index)
		app.speed.item_selected.emit(index)
		assert(app.clock.rate == rate)
	app.fast_forward()
	assert(app.clock.rate == 2000)
	app.play(-1)
	app.speed.select(0)
	app.speed.item_selected.emit(0)
	assert(app.clock.rate == 0)
	app.play(-1)
	assert(app.clock.rate == -2000)
	app.speed.select(app.rates.find(60))
	app.speed.item_selected.emit(app.speed.selected)
	assert(app.clock.rate == -60)
	app.play(0)
	await process_frame
	await process_frame
	var map = app.world
	var m = app.manager
	assert(map.stations.size()==33)
	var before = map.states
	print("07:10 ",map.states.size()," 本 / 描画 ",map.hits.size())
	assert(before.size()>=32)
	assert(map.hits.size()>=6)
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/saga-preview.png")
	app.play(1)
	app.clock.advance(4)
	app.play(-1)
	app.clock.advance(4)
	app.play(0)
	for i in before.size():
		assert(before[i].point == map.states[i].point)
	assert(m.active(2280,"")[0].status.contains("佐賀 停車中"))
	assert(m.active(2339,"")[0].point == m.active(2280,"")[0].point)
	assert(m.active(2341,"")[0].point != m.active(2280,"")[0].point)
	var names := {}
	for minute in range(-51,1115):
		for state in m.active(minute*60,""):
			names[state.entity.name] = state.entity.model
	assert(names.size()==872)
	var unknown = names.keys().filter(func(key): return names[key]=="編成不明")
	print("編成不明 ",unknown.size()," 例示 ",names.values().filter(func(model): return model.begins_with("例 ")).size())
	if unknown:
		print(unknown.slice(0,6))
	assert(names["のぞみ75号"].contains("16両"))
	assert(unknown==["かささぎ252号"])
	assert(names["甘鉄 52"].contains("AR301"))
	assert(names["あそぼーい！別府行"].contains("4両"))
	assert(names["あそ1号"].contains("キハ185"))
	assert(m.active(14400,"").any(func(s): return s.entity.name=="みどり11号" and s.entity.vehicle.cars==8))
	assert(m.active(15420,"").any(func(s): return s.entity.name=="みどり11号" and s.entity.vehicle.cars==4))
	assert(m.active(15420,"").any(func(s): return s.entity.name=="ハウステンボス11号" and s.entity.vehicle.cars==4))
	assert(names.has("甘鉄 52") and not names.has("甘鉄 50"))
	assert(names.has("かささぎ252号") and not names.has("つばめ375号"))
	assert(m.active(-3060,"")[0].entity.name=="伊田線 金田509")
	var data = preload("res://data_manager.gd")
	assert(data.formation("みどり23号").title=="885系 6両")
	assert(data.formation("みどり7号").title=="783系 8両")
	assert(data.formation("リレーかもめ1号").title=="787系 8両")
	assert(data.formation("リレーかもめ5号").title.begins_with("例"))
	assert(data.formation("かささぎ101号").title=="787系 6両")
	for name in data.assignments:
		assert(names.has(name.get_slice("@",0)),name)
	for n in [2,3,4,5,8,9]:
		var trolley = data.formation("ゆうすげ%d号" % n,"南阿蘇鉄道").vehicle
		assert(trolley.cars==5 and trolley.style=="yusuge")
	assert(data.formation("普通").title=="編成不明")
	var midday = m.active(16800,"")
	assert(midday.any(func(s): return s.entity.name=="ふたつ星4047午前" and s.entity.vehicle.cars==3))
	assert(midday.any(func(s): return s.entity.name=="海幸山幸1号" and s.entity.vehicle.cars==2))
	assert(m.active(23160,"").any(func(s): return s.entity.name=="かもめ81号" and s.entity.kind==1))
	for k in [0,1,2,3,5]:
		m.enabled[k] = false
		var filtered = m.active(4200,"")
		assert(filtered == before.filter(func(row): return row.entity.kind != k))
		m.enabled[k] = true
	var click := InputEventMouseButton.new()
	click.position = map.hits.filter(func(h):return h.name==before[0].entity.name)[0].cars[0]
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	map._gui_input(click)
	click.pressed = false
	map._gui_input(click)
	assert(app.details.text.contains(before[0].entity.name))
	click.button_index = MOUSE_BUTTON_WHEEL_UP
	click.pressed = true
	map._gui_input(click)
	assert(map.zoom > map.MIN_ZOOM)
	map.reset_view()
	assert(map.zoom == 1)
	for pair in [["つばめ307号",24],["つばめ300号",74]]:
		var found := false
		for state in m.active(pair[1]*60,""):
			if state.entity.name == pair[0]:
				var xy = map.stations[3].xy
				assert(state.point.is_equal_approx(Vector2(xy[0],xy[1])))
				found = true
		assert(found)
	map.overview()
	await process_frame
	await process_frame
	assert(map.hits.filter(func(h):return h.state.entity.kind<4 or h.state.entity.kind==5).size() == before.size())
	assert(Rect2(Vector2.ZERO,map.size).has_point(map.project(map.track[-1])))
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/kyushu-all.png")
	for hit in map.hits:
		if hit.state.entity.kind>=7:
			continue
		assert(hit.cars.size() == (1 if map.zoom<map.TRAIN_DETAIL_ZOOM else hit.state.entity.vehicle.cars))
		if hit.name == "つばめ300号":
			assert(hit.cars.size()==(1 if map.zoom<map.TRAIN_DETAIL_ZOOM else 6))
			map.focus = ""
			app.update_view()
			var motion := InputEventMouseMotion.new()
			motion.position = hit.cars[0]
			map._gui_input(motion)
			assert(map.pick(motion.position).name == hit.name)
			await process_frame
			await process_frame
			assert(not map.panel_rect.has_area())
			click.button_index = MOUSE_BUTTON_LEFT
			click.position = motion.position
			click.pressed = true
			map._gui_input(click)
			click.pressed = false
			map._gui_input(click)
			click.pressed = true
			break
	assert(map.focus == "つばめ300号")
	await process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/atlas-fleet.png")
	await process_frame
	assert(not app.stamp.text.contains(":"))
	assert(map.panel_rect.position.y == 14 and map.panel_rect.end.x == map.size.x-14)
	var center_before = map.center
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = map.panel_rect.position + Vector2(10,10)
	map._gui_input(click)
	var drag := InputEventMouseMotion.new()
	drag.position = Vector2(110,110)
	map._gui_input(drag)
	click.position = drag.position
	click.pressed = false
	map._gui_input(click)
	await process_frame
	await process_frame
	assert(map.panel_rect.position == Vector2(100,100))
	assert(map.center == center_before and not map.panel_drag)
	assert(map.focus == "つばめ300号")
	var space := InputEventKey.new()
	space.keycode = KEY_SPACE
	space.pressed = true
	app.play(-1)
	app._input(space)
	assert(app.clock.rate == 0)
	app._input(space)
	assert(app.clock.rate == -60)
	assert(app.clock.earliest == -3060)
	assert(m.active(-3060,"")[0].entity.kind == 3)
	assert(m.active(65819,"").any(func(s): return s.entity.kind==3))
	app.clock.offset = 64800
	assert(app.clock.stamp() == "2022-09-24 00:00:00")
	app.clock.offset = 4200
	map.focus = ""
	app.play(0)
	map.local_view()
	app.update_view()
	await process_frame
	await process_frame
	var locals := 0
	for hit in map.hits:
		if hit.state.entity.kind == 3:
			locals += 1
			assert(hit.cars.size()==2 and hit.state.entity.model=="例 817系 2両")
	print("普通 ",locals," 時刻 ",app.clock.offset," 地図 ",map.size)
	assert(locals >= 3)
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/atlas-local.png")
	assert(app.clock.duration == 66900)
	assert(m.active(0,"")[0].entity.name == "リレーかもめ1号")
	assert(m.active(64739,"").any(func(s): return s.entity.name == "つばめ343号"))
	assert(m.active(66900,"").is_empty())
	app.loop_box.button_pressed = true
	app.clock.offset = 66899
	app.clock.rate = 60
	app.clock.advance(0.1)
	assert(app.clock.offset == -3055 and app.clock.rate == 60)
	app.clock.rate = -60
	app.clock.advance(0.1)
	assert(app.clock.offset == 66899)
	app.loop_box.button_pressed = false
	app.clock.rate = 60
	app.clock.advance(0.1)
	assert(app.clock.offset == 66900 and app.clock.rate == 0)
	app.update_view()
	assert(map.extra_states.any(func(state):return state.entity.kind==4))
	map.overview()
	await process_frame
	await process_frame
	assert(app.network.lines.size()==62)
	assert(app.network.station_count==1099)
	var models := {}
	assert(not app.dot_box.button_pressed and not map.show_sim_dots)
	app.dot_box.button_pressed = true
	assert(map.show_sim_dots)
	var visible_count: int = map.hits.size()
	app.dot_box.button_pressed = false
	await process_frame
	await process_frame
	assert(not map.show_sim_dots and map.hits.size()==visible_count and visible_count>0)
	app.dot_box.button_pressed = true
	assert(map.show_sim_dots)
	var covered := {}
	for run in app.network.runs:
		covered[run.line] = true
		var sample = run.entity.vehicle
		assert(sample.cars >= 1 and sample.cars <= 8)
		assert(sample.body.is_valid_html_color() and sample.stripe.is_valid_html_color())
		models[sample.name+sample.body] = true
		if run.entity.info=="甘木鉄道 甘木線":
			assert(sample.name=="AR301")
		if run.entity.info=="西日本鉄道 甘木線":
			assert(sample.name=="7050形")
	assert(models.size()==35)
	assert(covered.size()==62)
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/atlas-simulation.png")
	for i in app.network.lines.size():
		map.show_line(i)
		var previews := {"西日本旅客鉄道 山陽新幹線":"500","鹿児島市 谷山線":"tram","肥薩おれんじ鉄道 肥薩おれんじ鉄道線":"coast","JR九州 豊肥線":"local"}
		if previews.has(app.network.lines[i].name):
			for run in app.network.runs:
				if run.line==i:
					map.focus = run.entity.name
					break
			app.update_view()
			await process_frame
			await process_frame
			assert(map.panel_name==map.focus)
			if previews[app.network.lines[i].name] in ["tram","500"]:
				check_centers(map,map.hits.filter(func(hit): return hit.name==map.focus)[0])
			if DisplayServer.get_name() != "headless":
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png("/tmp/atlas-mock%s.png" % previews[app.network.lines[i].name])
			map.focus = ""
		assert(map.center.is_finite() and is_finite(map.zoom))
		var line = app.network.lines[i]
		for st in line.stations:
			assert(Rect2(Vector2.ZERO,map.size).has_point(map.project(Vector2(st[1],st[2]))),line.name)
		if i%6==0:
			await process_frame
	map.focus = ""
	map.panel_pos = Vector2(-1,-1)
	for i in app.network.lines.size():
		var route = app.network.lines[i]
		var expected := Color("bcc3cd")
		if "新幹線" in route.title:
			expected = Color("ff525b")
		elif route.operator in ["九州旅客鉄道","西日本旅客鉄道"]:
			expected = Color("42de80")
		assert(route.color==expected)
		if route.name not in ["JR九州 九州新幹線","JR九州 長崎線","甘木鉄道 甘木線"]:
			continue
		map.show_line(i)
		await process_frame
		await process_frame
		var longest = route.pieces[0]
		for part in route.pieces:
			if part.length>longest.length:
				longest = part
		click.position = map.project(longest.poly[longest.poly.size()/2])
		click.pressed = true
		map._gui_input(click)
		click.pressed = false
		map._gui_input(click)
		await process_frame
		await process_frame
		assert(map.route_id==i and map.nearby!="",route.name)
		assert(map.panel_rect.has_area())
		if DisplayServer.get_name()!="headless":
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("/tmp/atlas-route-%d.png" % i)
		click.position = map.panel_rect.position+Vector2(352,24)
		click.pressed = true
		map._gui_input(click)
		click.pressed = false
		map._gui_input(click)
		assert(map.route_id==-1)
	assert(not map.loss_layer.visible)
	app.loss_box.button_pressed = true
	assert(map.loss_layer.visible)
	var sections := 0
	for i in app.network.lines.size():
		var line = app.network.lines[i]
		sections += line.accounts.size()
		assert(line.accounts.is_empty()==not line.pieces.any(func(part):return part.has("loss")))
		if line.title!="豊肥線":
			continue
		map.show_line(i)
		await process_frame
		await process_frame
		var marked = map.layout_tracks.pieces.filter(func(piece):return piece.id==i and piece.loss)
		assert(marked.size()>0)
		assert(map.layout_tracks.pieces.any(func(piece):return piece.id==i and not piece.loss))
		var pts = marked[0].points
		map.select_route(pts[pts.size()/2]+map.layout_tracks.offset)
		map.queue_redraw()
		await process_frame
		await process_frame
		assert(map.route_id==i and map.panel_rect.size.y>350)
		if DisplayServer.get_name()!="headless":
			while map.loss_layer.modulate.a<0.85:
				await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("/tmp/atlas-finance.png")
	assert(sections==18)
	app.loss_box.button_pressed = false
	assert(not map.loss_layer.visible)
	map.route_id = -1
	# 博多南線と九州新幹線の共用区間を両方選べること。
	map.show_line(47)
	await process_frame
	await process_frame
	var checked := false
	for piece in map.layout_tracks.pieces:
		if piece.id!=47:
			continue
		for raw in piece.base:
			var p = raw+map.layout_tracks.offset
			if not Rect2(Vector2.ZERO,map.size).grow(-30).has_point(p):
				continue
			var left = p+map.layout_tracks.displacement(p,4)
			var right = p+map.layout_tracks.displacement(p,47)
			if left.distance_to(right)>5:
				map.select_route(left)
				assert(map.route_id==4)
				map.select_route(right)
				assert(map.route_id==47)
				checked = true
				break
		if checked:
			break
	assert(checked)
	map.route_id = -1
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/atlas-parallel.png")
	for key in map.AREAS:
		map.show_prefecture(key)
		assert(map.center.is_finite())
	# 観光・寝台列車は日付別に隔離。翌日の停車、逆再生、列車名によるジャンプ。
	app.clock.offset = 4200
	app.program.select(1)
	app.program.item_selected.emit(1)
	app.play(0)
	assert(app.clock.stamp()=="2023-03-25 09:50:00")
	assert(map.states.size()==1 and map.states[0].entity.vehicle.cars==8)
	assert(map.states[0].entity.name=="ななつ星 in 九州")
	assert(app.manager.active(18000,"").size()==2)
	var cruise = app.manager
	app.clock.offset = 72000
	app.update_view()
	assert(app.clock.stamp()=="2023-03-26 02:00:00")
	assert(map.states[0].status=="宮崎 停車中" and map.portrait.night)
	var night = cruise.active(66000,"")[0]
	app.play(-1)
	app.clock.advance(6000/app.clock.rate * -1)
	app.play(0)
	assert(map.states[0].point==night.point)
	await process_frame
	await process_frame
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/atlas-seven.png")
	app.journey_buttons.get_child(2).pressed.emit()
	app.play(0)
	assert(map.focus=="おれんじ食堂 2便" and app.clock.offset==16800)
	app.program.select(2)
	app.program.item_selected.emit(2)
	app.play(0)
	assert(app.clock.stamp()=="2009-03-12 08:59:00")
	assert(app.manager.active(12600,"").size()==2)
	assert(app.manager.active(41400,"").size()==2)
	app.journey_buttons.get_child(4).pressed.emit()
	app.play(0)
	assert(map.focus=="寝台特急 富士 上り" and map.states[0].entity.vehicle.cars==7)
	await process_frame
	await process_frame
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/atlas-blue.png")
	app.program.select(0)
	app.program.item_selected.emit(0)
	app.play(0)
	assert(not map.portrait.night and app.manager==m and app.clock.offset==4200 and app.clock.duration==66900)
	assert(app.clock.stamp()=="2022-09-23 07:10:00")
	app.clock.offset = 16500
	app.update_view()
	var train = map.states.filter(func(s): return s.entity.name=="ゆうすげ2号")[0]
	map.frame_area(train.point,Vector2(0.045,0.025))
	map.focus = train.entity.name
	map.panel_pos = Vector2(-1,-1)
	await process_frame
	await process_frame
	assert(map.panel_name==train.entity.name)
	var trolley_hit = map.hits.filter(func(hit): return hit.name==map.focus)[0]
	assert(trolley_hit.cars.size()==5)
	check_centers(map,trolley_hit)
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/atlas-yusuge.png")
	print("全路線 ",covered.size()," 模擬 ",app.network.runs.size())
	print("PASS")
	quit()

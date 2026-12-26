extends SceneTree
func _initialize():
	run.call_deferred()

func run():
	var app = load("res://main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.play(0)
	app.clock.offset = 11700
	app.update_view()
	var old_offset = app.clock.offset
	app.open_national()
	var n = app.national
	await process_frame
	await process_frame
	await process_frame
	assert(n.lines.size()==596 and n.accounts.size()==168)
	assert(n.list.item_count==596)
	n.only.button_pressed = true
	assert(n.list.item_count==100)
	n.only.button_pressed = false
	assert(n.visible_paths.size()>1500)
	assert(app.clock.offset==old_offset and app.clock.rate==0)
	var seen := {}
	for hit in app.world.hits:
		seen[hit.state.entity.kind] = true
		if hit.state.entity.kind<7:
			assert(hit.cars.size()==1)
		if hit.state.entity.has("national"):
			seen["模擬"] = true
	for k in ["模擬",7,8,9]:
		assert(seen.has(k),str(k))
	for region in ["全国","九州","関東"]:
		n.region_view(region)
		await process_frame
		await process_frame
		if region=="九州":
			assert(app.world.hits.any(func(h):return h.cars.size()>1))
			if DisplayServer.get_name()!="headless":
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png("/tmp/atlas-kyushu-detail.png")
		var boxes = app.world.label_boxes
		assert(not boxes.is_empty())
		for i in boxes.size():
			for j in i:
				assert(not boxes[i].intersects(boxes[j]))
	app.open_national()
	var area := Rect2(122,24,27,23)
	var a = n.runs.active(old_offset,area)
	assert(a.size()>500)
	var b = n.runs.active(old_offset+120,area)
	assert(a[0].point!=b[0].point and a[0].point==n.runs.active(old_offset,area)[0].point)
	print("全国 ",n.visible_paths.size()," 線形・模擬 ",a.size()," 本")
	assert(n.number(-3998.83)=="−3,998.830")
	for id in n.lines.size():
		n.choose(id,-1,false)
		for piece in n.lines[id].pieces:
			assert(piece.code<0 or piece.code in n.lines[id].codes)
	n.clear_selection()
	await process_frame
	app.loss_box.button_pressed = true
	var red := 0
	for i in n.accounts.size():
		red += int(n.loss(i))
	assert(red==159)
	for query in ["全国","芸備線","大江戸線","札沼線","ゆいレール","唐津線","飯山線","名港線"]:
		if query!="全国":
			n.search.text = query
			n.filter_lines()
			assert(n.list.item_count>0,query)
			n.choose(n.list.get_item_metadata(0),-1,true)
		await process_frame
		await process_frame
		if DisplayServer.get_name()!="headless":
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("/tmp/atlas-jp-"+query+".png")
		if query=="芸備線":
			var segment=n.visible_paths.filter(func(p):return p[0]==n.selected and p[1]>=0)[0]
			n.pick(segment[2][segment[2].size()/2])
			assert(n.selected_code>=0 and n.report.text.contains("収支率"))
			var initial = n.scale_px
			n.route_choices.item_selected.emit(2)
			assert(n.scale_px>initial and n.selected_code==n.lines[n.selected].codes[1])
			assert(n.report.text.count("東城～備後落合")==1)
	n.clear_selection()
	n.region_view("関東")
	await process_frame
	await process_frame
	var hit = app.world.hits.filter(func(h):return h.state.entity.has("national"))[0]
	app.world.focus = hit.name
	app.update_view()
	await process_frame
	await process_frame
	assert(app.world.panel_name==hit.name)
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/atlas-jp-train.png")
	app.simulated_japan.button_pressed = false
	await process_frame
	await process_frame
	assert(not app.world.hits.any(func(h):return h.state.entity.has("national")))
	app.simulated_japan.button_pressed = true
	await process_frame
	await process_frame
	assert(app.world.hits.any(func(h):return h.name==hit.name and h.pixel==hit.pixel))
	n.region_view("九州")
	assert(app.clock.offset==old_offset and app.world.national==n)
	app.play(1)
	app.open_national()
	assert(app.clock.rate==200)
	app.play(0)
	print("全国鉄道 PASS")
	quit()

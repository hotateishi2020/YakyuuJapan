extends SceneTree
func _initialize():
	run.call_deferred()

func run():
	var app = load("res://main.tscn").instantiate()
	root.add_child(app)
	await process_frame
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
	assert(n.visible_paths.size()>1800)
	assert(n.number(-3998.83)=="−3,998.830")
	for id in n.lines.size():
		n.choose(id,-1,false)
		for piece in n.lines[id].pieces:
			assert(piece.code<0 or piece.code in n.lines[id].codes)
	n.clear_selection()
	await process_frame
	n.blink.button_pressed = true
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
	n.closed.emit()
	assert(not app.national)
	print("全国鉄道 PASS")
	quit()

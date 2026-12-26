extends RefCounted
# 地図は右を進行方向とする。写真・ロゴを使わず形状と塗色を模式化。
var c: CanvasItem
const GLASS = Color("183550")
const WHITE = Color("f6fbff")

func shape(xy: Array,color: Color):
	var points := PackedVector2Array()
	for i in range(0,xy.size(),2):
		points.append(Vector2(xy[i],xy[i+1]))
	c.draw_colored_polygon(points,color)

func box(x,y,w,h,color):
	c.draw_rect(Rect2(x,y,w,h),color)

func line(x,y,a,b,color,w := 1.0):
	c.draw_line(Vector2(x,y),Vector2(a,b),color,w,true)

func marker(target: CanvasItem,p: Vector2,angle: float,v: Dictionary,chosen: bool,color: Color,small := false):
	c = target
	var body := Color(v.body)
	var trim := Color(v.trim)
	var ratio := 0.5 if int(v.kind) in [7,8] else 1.0
	var factor := (0.45 if small and not chosen else 0.75)*ratio
	c.draw_circle(p,14*ratio if chosen else factor*15,Color("031722a1"))
	if chosen:
		c.draw_arc(p,14*ratio,0,TAU,40,color,1.5*ratio,true)
	c.draw_set_transform(p,angle,Vector2.ONE*factor)
	match int(v.kind):
		7:
			var length := 14 if v.id=="orc" else 11
			for s in [-1,1]:
				shape([1,0,-4,s*14,-1,s*14,5,0],WHITE)
				shape([-length+1,0,-length-2,s*6,-length+1,s*6,-length+5,0],trim.lightened(0.28))
				line(1,s*6,5,s*6,body,3)
				line(6,s*6-2,6,s*6+2,GLASS,1.3)
			line(-length,0,length-1,0,body,5)
			line(-length,0,-length+5,0,trim,2)
			if v.id=="sky":
				box(-length,-1,2,2,Color("ffd339"))
			line(length-2,-1.6,length-2,1.6,GLASS,1.4)
		8:
			if v.id=="sakura":
				box(-13,-6,26,12,body)
				box(-9,-6,18,12,Color("e480a4"))
			elif v.id=="arrow" or v.get("fast",false):
				for s in [-1,1]:
					shape([-14,0,-14,s*5,10,s*5,16,s*3,7,0],WHITE)
			else:
				shape([-13,-6,7,-6,14,0,7,6,-13,6],body)
			box(-10,-4,18,8,trim)
			box(-7,-3,13,6,WHITE)
			box(5,-4,2,8,GLASS)
			box(-6,-2,4,4,trim)
			if v.get("night",false):
				box(-11,-5,4,10,trim)
				box(-9,-2,3,4,GLASS)
		9:
			box(-11,-5,22,10,trim)
			box(-10,-4,18,8,body)
			box(7,-4,3,8,GLASS)
			box(-6,-2,7,4,Color("a2bccc"))
			for s in [-1,1]:
				line(10,s*3,11,s*3,WHITE,1.5)
	c.draw_set_transform(Vector2.ZERO)
	c = null

func portrait(target: CanvasItem,v: Dictionary):
	c = target
	var body := Color(v.body)
	var trim := Color(v.trim)
	c.draw_polygon(PackedVector2Array([Vector2.ZERO,Vector2(400,0),Vector2(400,168),Vector2(0,168)]),PackedColorArray([Color("448bc5"),Color("60bacc"),Color("fff4cd"),WHITE]))
	c.draw_circle(Vector2(315,34),18,Color("fff4cf"))
	for j in 3:
		var pts := [0,168]
		for i in 41:
			pts.append_array([i*10,75+13*j+sin(i*0.5+j*4)*9+cos(i*0.24)*9])
		pts.append_array([400,168])
		shape(pts,Color("839ea5").lerp(Color("275b62"),j*0.42))
	box(0,107,400,61,Color("2289a9"))
	for i in 60:
		box(i*157%378,109+i*17%58,3+i%19,1,Color("ace5f080"))
	match int(v.kind):
		7: plane(body,trim,v.id=="amx",v.id=="sky")
		8: vessel(trim,v.id=="arrow" or v.get("fast",false),v.id=="sakura")
		9: bus(body,trim,v.id)
	c = null

func plane(body: Color,trim: Color,blue: bool,jet: bool):
	if jet:
		# 後退翼と翼下エンジン。機体記号やロゴは描かない。
		shape([120,84,220,24,239,23,172,85],WHITE)
		line(140,53,177,51,trim,13)
		shape([298,60,340,9,357,9,352,65],trim)
		shape([301,57,376,78,356,84,284,68],WHITE)
		shape([20,107,31,93,63,77,94,71,339,48,365,55,340,71,113,119,40,120,21,115],body)
		shape([24,112,102,106,348,63,337,73,113,119,40,120],Color("bccfde"))
		shape([39,92,64,79,82,77,75,85],GLASS)
		for j in 27:
			box(91+j*8,86-j,4,5,GLASS)
		shape([128,100,190,91,329,142,308,148],WHITE)
		shape([308,148,329,142,335,118,324,119],Color("f6c95a"))
		line(143,124,200,114,trim,22)
		line(143,117,199,107,WHITE,6)
		c.draw_circle(Vector2(143,124),12,WHITE)
		c.draw_circle(Vector2(143,124),9,GLASS)
		return
	# 高翼、左右のナセル、T字尾翼。胴体は機種により長さを変える。
	var tail := 305 if blue else 350
	shape([tail-50,65,tail-21,12,tail-8,11,tail-5,63],trim)
	shape([tail-30,12,tail+9,6,tail+20,10,tail-14,19,tail-53,21],body)
	shape([128,78,71,27,92,26,191,74],WHITE)
	line(94,49,130,49,trim,13)
	line(85,28,101,70,GLASS,2)
	line(78,64,108,34,GLASS,2)
	shape([36,110,43,96,58,89,73,75,98,70,tail-19,47,tail,57,tail-27,78,113,119,60,122,40,117],body)
	shape([37,111,99,109,tail-18,69,tail-27,78,113,119,60,122,40,117],Color("c2dce4"))
	shape([57,91,73,77,92,75,83,87],GLASS)
	line(71,79,68,90,body,2)
	if blue:
		c.draw_circle(Vector2(52,102),3,GLASS)
		line(39,111,64,108,WHITE,2)
	else:
		line(91,106,tail-16,65,trim,4)
		line(110,106,tail-22,68,Color("37b5dd"),2)
	for i in range(101,tail-40,9):
		box(i,89-(i-101)*0.151,4,6,GLASS)
	shape([137,75,180,68,282,127,248,136],Color("a1b9cb"))
	shape([137,74,180,67,282,124,248,132],WHITE)
	line(247,132,282,124,trim,4)
	line(160,110,218,101,trim,20)
	line(160,106,211,98,body,10)
	c.draw_circle(Vector2(155,110),27,Color("2948643a"))
	for i in 6:
		c.draw_line(Vector2(155,110),Vector2(155,110)+Vector2(26,0).rotated(i*PI/3+0.4),GLASS,2,true)
	c.draw_circle(Vector2(155,110),5,WHITE)

func vessel(trim: Color,fast: bool,sakura: bool):
	shape([6,142,99,132,355,114,400,119,364,133,86,153],Color("ddfafc"))
	if sakura:
		shape([19,108,357,88,338,119,59,140],WHITE)
		shape([23,116,350,96,347,103,32,123],trim)
		line(39,127,344,107,Color("eb84aa"),4)
		shape([63,107,64,60,306,49,315,91],WHITE)
		shape([119,59,128,35,239,30,254,53],WHITE)
		line(130,43,238,38,GLASS,9)
		line(176,35,176,9,WHITE,2)
		for j in 15:
			box(72+j*16,68-j*0.76,12,10,GLASS)
			box(72+j*16,87-j,12,9,GLASS)
		return
	for i in range(2 if fast else 1):
		var x := 24+i*43
		shape([x,104,350,91,342,121,x+40,143,x+16,138],Color("183d59"))
		shape([x,102,352,86,346,114,x+31,136,x+13,130],Color("dae8ec"))
		line(x+15,128,339,110,trim,4)
	if fast:
		shape([32,106,106,65,287,60,350,91,103,120],WHITE)
		shape([54,99,110,69,287,64,325,83,109,107],trim)
		line(95,80,110,106,WHITE,3)
		for i in 14:
			line(121+i*14,69-i*0.3,123+i*14,104-i*1.45,Color("5b7486"))
		line(112,66,275,60,WHITE,5)
	else:
		shape([65,109,75,57,121,47,302,48,337,97,111,120],WHITE)
		shape([69,106,75,57,116,63,111,120],Color("b1c7d2"))
		shape([71,63,76,52,122,56,305,48,308,61,121,72],GLASS)
		for i in 13:
			box(124+15*i,77-i*0.86,10,9,GLASS)
		line(113,102,331,84,trim,4)
		box(240,25,26,23,trim)
		box(240,24,26,5,GLASS)
		line(116,52,116,15,WHITE,2)
		line(102,25,130,25,WHITE,2)
	for i in 7:
		line(22+i*12,144+i%3,40+i*13,140+i%3,WHITE,2)

func bus(body: Color,trim: Color,id: String):
	box(0,125,400,43,Color("455465"))
	line(12,162,391,137,WHITE,2)
	shape([41,134,48,57,114,41,343,47,358,111,117,144],body)
	shape([42,131,48,57,117,65,117,144],body.darkened(0.22))
	shape([48,57,114,41,343,47,117,65],WHITE)
	shape([52,64,111,70,111,107,49,101],GLASS)
	shape([121,69,341,54,349,82,121,104],GLASS)
	for i in 9:
		line(130+i*25,68-i*1.65,130+i*25,103-i*2.5,Color("718697"),2)
	shape([116,118,353,93,355,106,117,139],trim)
	if id=="oita":
		line(121,109,342,86,Color("37aa79"),4)
		line(121,115,350,91,Color("8364b0"),3)
	elif id=="saga":
		line(121,112,350,87,Color("74bd49"),6)
	elif id=="port":
		shape([166,118,188,116,194,105,244,100,250,108,286,104,268,117,188,128],WHITE)
	for x in [75,98]:
		box(x-17,115,12,6,WHITE)
	for p in [Vector2(153,136),Vector2(311,116)]:
		c.draw_circle(p,14,Color("132339"))
		c.draw_circle(p,8,Color("92a8b5"))
		c.draw_circle(p,4,GLASS)

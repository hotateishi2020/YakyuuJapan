extends RefCounted
const Livery = preload("res://livery.gd")

# 400×168 の挿絵。沿線を想起させる風景で、実際の眺望や車両寸法とは異なる。
var canvas: CanvasItem
var night := false
var cars: int
var depth: float
var span: float
const GLASS = Color("183448")
const INK = Color("142837")

func poly(points: Array, color: Color):
	canvas.draw_colored_polygon(PackedVector2Array(points),color)

func line(a: Vector2,b: Vector2,color: Color,width := 1.0):
	canvas.draw_line(a,b,color,width,true)

func rect(x: float,y: float,w: float,h: float,color: Color):
	canvas.draw_rect(Rect2(x,y,w,h),color)

func scenery(state: Dictionary) -> String:
	var p: Vector2 = state.point
	var text: String = state.entity.info+state.entity.name+state.status
	if state.entity.vehicle.get("style","")=="tram" or "地下鉄" in text or "福岡市 " in text or "小倉線" in text or "市電" in text:
		return "city"
	for city in [Vector2(130.42,33.59),Vector2(130.88,33.88),Vector2(130.71,32.79),Vector2(129.87,32.75),Vector2(131.61,33.24),Vector2(131.43,31.91)]:
		if p.distance_to(city)<0.105:
			return "city"
	if "おれんじ食堂" in text and p.y<32.45:
		return "sea"
	if p.y<31.7 and p.x>130.43 and p.x<130.78:
		return "bay"
	for key in ["大村線","島原鉄道","おれんじ","指宿","海幸山幸","日南線","三角線","門司港","千綿","肥前浜","小長井","別府","大分→","大分（"]:
		if key in text:
			return "sea"
	if (p.x>130.9 and p.x<131.5 and p.y>32.7) or "ケーブル" in text or "肥薩線" in text or "高森線" in text:
		return "hills"
	return "fields"

func landscape(scene: String, high_speed: bool):
	var coast := scene in ["sea","bay"]
	var sky := Color("60bade") if scene!="city" else Color("839fd1")
	var rng := RandomNumberGenerator.new()
	rng.seed = 803
	canvas.draw_polygon(PackedVector2Array([Vector2.ZERO,Vector2(400,0),Vector2(400,92),Vector2(0,92)]),PackedColorArray([sky,sky,Color("fff1d8"),Color("ffe2b5")]))
	for i in range(30,0,-1):
		canvas.draw_circle(Vector2(302,32),10+i*0.7,Color("ffe6b40b"))
	canvas.draw_circle(Vector2(302,32),10,Color("fffbea"))
	for c in [Vector2(55,22),Vector2(210,36),Vector2(364,16)]:
		for layer in 4:
			var cloud := [c+Vector2(-31,1)]
			for i in range(-30,31):
				var y := exp(-pow((i+7.0)/9.0,2))*9+exp(-pow((i-6.0)/12.0,2))*6
				cloud.append(c+Vector2(i,-y*(1-layer*0.15)-rng.randf_range(0.0,1.4)))
			cloud.append(c+Vector2(31,1))
			poly(cloud,Color("fffdf541"))
	for layer in 3:
		var ridge := [Vector2(0,100)]
		for i in 201:
			var x := i*2
			var y := 55+layer*12+sin(x*0.042+layer*3)*7+cos(x*0.131)*3+rng.randf_range(-1.4,1.4)
			if scene=="hills":
				y -= 18+sin(x*0.031)*11
			ridge.append(Vector2(x,y))
		ridge.append(Vector2(400,100))
		poly(ridge,[Color("a6bec4"),Color("7396a1"),Color("416874")][layer])
	if scene=="bay":
		poly([Vector2(60,91),Vector2(147,52),Vector2(177,27),Vector2(195,32),Vector2(210,26),Vector2(245,57),Vector2(310,91)],Color("526887"))
		poly([Vector2(177,27),Vector2(195,32),Vector2(210,26),Vector2(170,69),Vector2(181,43),Vector2(126,69)],Color("8196ab"))
	rect(0,83,400,85,Color("4bafbc") if coast else Color("94ad58"))
	if coast:
		for i in 28:
			rect((i*79)%376,86+i%9*5,8+i%17,1,Color("d0faf397"))
		poly([Vector2(120,95),Vector2(130,80),Vector2(130,95)],Color("fffae2"))
		line(Vector2(118,97),Vector2(135,97),INK,2)
	elif scene=="city":
		for i in 21:
			var h := 21+(i*37)%49
			var x := i*19
			rect(x,99-h,20,h,Color("62859d") if i%2 else Color("45627c"))
			rect(x,99-h,5,h,Color("9db3bc"))
			for j in range(5,h,7):
				rect(x+8,99-h+j,8,2,Color("c1dfed"))
		rect(0,99,400,69,Color("7f969f"))
	else:
		for i in 23:
			var y := 83.0+i*3.7
			var x := rng.randf_range(0.0,400.0)
			rect(0,y,400,4,Color("64844b").lerp(Color("d0bf73"),rng.randf()))
			rect(x,y,400-x,4,Color("6e963e").lerp(Color("d4cc7a"),rng.randf()))
			line(Vector2(0,y),Vector2(400,y-1),Color("fff4bd58"),0.8)
		for i in range(1,8):
			line(Vector2(i*47,84),Vector2(i*62-46,167),Color("40593299"),1.5)
		for i in 150:
			var x := rng.randf_range(6,394)
			var y := rng.randf_range(76,84)
			var r := rng.randf_range(1.5,4.5)
			canvas.draw_circle(Vector2(x,y),r,Color("244941"))
			canvas.draw_circle(Vector2(x+0.6,y-2),r*0.83,Color("305949").lerp(Color("88a85c"),rng.randf()))
		for x in [19,36,67,204,218,326]:
			rect(x,82,13,6,Color("e9d9b7"))
			rect(x+8,82,5,6,Color("927d68"))
			rect(x+2,84,4,3,GLASS)
			poly([Vector2(x-2,83),Vector2(x+2,78),Vector2(x+11,78),Vector2(x+15,83)],Color("404953"))
	# 道床とレール
	poly([Vector2(0,134),Vector2(400,67 if high_speed else 73),Vector2(400,96 if high_speed else 103),Vector2(123,168),Vector2(0,168)],Color("384959"))
	for i in 29:
		var t := i/29.0
		var x := 372*(1.0-pow(1.0-t,1.7))
		line(Vector2(x,138-x*(0.178 if high_speed else 0.16)),Vector2(x+26,167-x*(0.205 if high_speed else 0.19)),Color("74635a"),3)
	if high_speed:
		for y in [141,155]:
			line(Vector2(1,y),Vector2(399,y-70),INK,4)
			line(Vector2(1,y-1),Vector2(399,y-71),Color("c7d5d7"),1.2)
		return
	for y in [144,167]:
		line(Vector2(0,y),Vector2(400,80+(y-144)*0.71),INK,5)
		line(Vector2(0,y-2),Vector2(400,78+(y-144)*0.71),Color("c7d5d7"),1.6)

# 奥へ向かうほど車間と高さを縮める。最後尾の位置は車両数によらず画面内に収める。
func point(t: float, h: float, across := 0.0) -> Vector2:
	var scale := 1.0/(1.0+depth*t)
	var u := t*(1.0+depth)*scale
	return Vector2(89+span*u-58*across*scale,149-0.185*span*u-(h*61+across*14)*scale)

func band(a: float,b: float,h: float,k: float,color: Color):
	poly([point(a,h),point(b,h),point(b,k),point(a,k)],color)

func carriage(index: int, v: Dictionary):
	v = Livery.car(v,index)
	var pattern: String = v.get("pattern","")
	var body := Color(v.body)
	var stripe := Color(v.stripe)
	var accent := Color(v.get("accent",v.stripe))
	var a := float(index)/cars
	var b := (index+0.974)/cars
	var style: String = v.get("style","local")
	var cab := index==0
	var start := a+(0.07/cars if cab else 0.0)
	var rear := index==cars-1 and not v.has("engine")
	var end := b-(0.24 if pattern in SLOPED else 0.056)/cars if rear else b
	var width := end-start
	var scale := 1.0/(1.0+a*depth)
	band(start,end,0.05,0.26,INK)
	line(point(start,0.06),point(end,0.06),Color("0b1426ad"),4.0*scale)
	for f in [0.15,0.8]:
		canvas.draw_circle(point(start+width*f,0.05),4.8*scale,Color("0b1822"))
		canvas.draw_circle(point(start+width*f,0.05),2.3*scale,Color("8b9395"))
	var roof := body.lerp(Color("8797a4"),0.35)
	canvas.draw_polygon(PackedVector2Array([point(start,1),point(end,1),point(end,1,0.94),point(start,1,0.94)]),PackedColorArray([roof.lightened(0.25),roof.lightened(0.25),roof,roof]))
	canvas.draw_polygon(PackedVector2Array([point(start,0.16),point(end,0.16),point(end,1),point(start,1)]),PackedColorArray([body.darkened(0.32),body.darkened(0.32),body,body]))
	band(start,end,0.15,0.23,body.darkened(0.38))
	for j in 5:
		var a1 := 0.94+j*0.012
		band(start,end,a1,a1+0.012,body.lightened(j*0.085))
	side_paint(start,end,v,pattern)
	if v.has("engine"):
		band(start,end,0.88,0.91,stripe)
	var u := start+width*0.32
	var w := start+width*0.7
	poly([point(u,1,0.24),point(w,1,0.24),point(w,1,0.68),point(u,1,0.68)],Color("82939d"))
	if style=="tram" or (style=="metro" and index==1) or (style=="engine" and pattern=="sleeper"):
		var foot := point(start+width*0.46,1,0.54)
		var r := 14.0*scale
		for side in [-1,1]:
			var joint := foot+Vector2(side*r*0.62,-r*0.52)
			line(foot,joint,INK,1.5*scale)
			line(joint,foot+Vector2(0,-r),INK,1.5*scale)
		line(foot+Vector2(-r,-r),foot+Vector2(r,-r),INK,1.6*scale)
	var n := clampi(int(point(end,0).x-point(start,0).x)/12,2,11)
	if style=="engine":
		for j in 12:
			var vent := start+width*(0.20+j*0.056)
			band(vent,vent+width*0.03,0.56,0.83,GLASS)
		front(start,body,stripe,accent,style,pattern)
		return
	if style=="tram":
		n = 9
	elif pattern in ["doors","dark","river","bluebelt","double"]:
		n = 9
	elif pattern in ["gold","birds","stars","sleeper","lacquer"]:
		n = maxi(4,n-2)
	for j in n:
		var x := start+width*(j+0.16)/n
		var y := start+width*(j+0.87)/n
		var door := n>=4 and (j==0 or j==(4 if style=="tram" else n-1))
		if pattern in ["doors","dark","river","bluebelt","double"]:
			door = j in [0,4,8]
		if pattern in ["lacquer","sleeper","metal","dome","white","sonic","harbour"]:
			door = false
		if door:
			band(x,y,0.24,0.94,stripe if pattern=="doors" else body.darkened(0.16))
			band(lerpf(x,y,0.47),lerpf(x,y,0.53),0.24,0.94,INK)
		band(x,y,0.52 if style=="tram" else 0.61,0.85,GLASS)
		band(x,y,0.8,0.86,Color("55788d"))
		if night:
			band(x,y,0.59,0.84,Color("ffd697") if j%4 else Color("a8794c"))
		elif n>=5:
			band(x,lerpf(x,y,0.25),0.61,0.8,Color("30536c"))
	if rear:
		tail(end,b,body,stripe,pattern)
	else:
		line(point(end,0.16),point(end,1),INK,maxf(0.7,1.6*scale))
	if pattern in ["lacquer","gold","stars","birds"]:
		band(start,end,0.88,0.9,stripe)
	if cab:
		front(start,body,stripe,accent,style,pattern)

# 側面と同じ投影で断面をつなぎ、窓・帯・灯具もその曲面上に置く。
const SLOPED := ["white","metal","sonic","green","orange","river","lowfloor","dome"]
var face_t: float
var face_pattern: String
var reach: float
var cab_meshes := {}
var vertices := PackedVector2Array()
var shades := PackedColorArray()

func section(h: float) -> float:
	var k := clampf((h-0.34)/0.66,0,1)
	match face_pattern:
		"white": return sqrt(maxf(0,1-k*k))
		"metal","sonic": return 1.0-k*0.88
		"dome": return 1.0-smoothstep(0.63,1,h)*0.85
		_: return 1.0-k*k*0.77

func skin(u: float,h: float) -> Vector2:
	var inset := 0.085*pow(maxf(0,(h-0.82)/0.18),2)+0.045*maxf(0,(0.22-h)/0.1)
	var across := lerpf(inset,1-inset,u)
	var curve := pow(maxf(0,4*u*(1-u)),0.42)
	var extension := reach*section(h)*curve
	return point(face_t,h,across)+Vector2(-extension,extension*0.185)

func finish(a: float,b: float,lo: float,hi: float,base: Color,top: Color,inset := 0.0):
	var n := maxi(2,ceili((b-a)*22))
	for j in n:
		var x := lerpf(a,b,float(j)/n)
		var y := lerpf(a,b,float(j+1)/n)
		var edge := 0.72+0.26*sin(PI*(x+y)/2)
		var lower := base.darkened(1-edge)
		var upper := top.darkened(1-edge)
		var a1 := skin(x,lo)
		var a2 := skin(y,lo)
		var b1 := skin(lerpf(a+inset,b-inset,float(j)/n),hi)
		var b2 := skin(lerpf(a+inset,b-inset,float(j+1)/n),hi)
		# 曲面の奥へ回り込む部分は裏面を除く。
		if (a2-a1).cross(b2-a1)>0.0001:
			vertices.append_array(PackedVector2Array([a1,a2,b2]))
			shades.append_array(PackedColorArray([lower,lower,upper]))
		if (b2-a1).cross(b1-a1)>0.0001:
			vertices.append_array(PackedVector2Array([a1,b2,b1]))
			shades.append_array(PackedColorArray([lower,upper,upper]))

func front(t: float,body: Color,stripe: Color,accent: Color,style: String,pattern: String):
	face_t = t
	face_pattern = pattern
	var face_scale := 1.0/(1+depth*t)
	var sloped := pattern in SLOPED
	reach = face_scale*(36 if pattern=="white" else (25 if sloped else 4))
	# 車種と投影条件が同じなら再描画時は作成済みの断面を使う。
	var key := str([pattern,style,body,stripe,accent,cars,t])
	if not cab_meshes.has(key):
		cab_meshes[key] = build_cab(body,stripe,accent,style,pattern,sloped)
	canvas.draw_mesh(cab_meshes[key],null)
	var bottom := 0.48 if sloped else 0.55
	for side in [0.24,0.76]:
		var pivot := skin(side,bottom+0.018)
		line(pivot,skin(side-0.12,bottom+0.19),INK,1.1)
		line(skin(side-0.17,bottom+0.14),skin(side+0.045,bottom+0.25),INK,0.85)
	if pattern=="dog":
		for x in [0.12,0.88]:
			canvas.draw_circle(skin(x,0.94),6,accent)
		canvas.draw_circle(skin(0.5,0.37),9,stripe)
		canvas.draw_circle(skin(0.5,0.4),4,INK)
	for u in ([0.14,0.69] if sloped else [0.16,0.84]):
		var lamp := skin(u,0.35 if sloped else 0.31)
		var w := (skin(u-0.05,0.35)-skin(u+0.05,0.35))*0.5 if sloped else Vector2(0.85,0.18)
		line(lamp-w,lamp+w,INK,5.4)
		line(lamp-w*0.8,lamp+w*0.8,Color("fff4ca"),2.7)
		if pattern in ["sleeper","lacquer","stars","birds"]:
			canvas.draw_circle(skin(u,0.93),2.0,Color("fff1cd"))
	var hook := skin(0.5,0.115)
	line(hook-Vector2(4,1),hook+Vector2(4,1),INK,5)
	line(hook-Vector2(3,1),hook+Vector2(3,0),Color("74818a"),1)

func build_cab(body: Color,stripe: Color,accent: Color,style: String,pattern: String,sloped: bool) -> ArrayMesh:
	vertices.clear()
	shades.clear()
	var color := accent if style in ["metro","mono"] else body
	if pattern in ["double","bluebelt","orangebelt","river","lowfloor"]:
		color = body
	if pattern=="green":
		color = stripe
	var levels := [0.1,0.16,0.23,0.34,0.46,0.58,0.7,0.82,0.90,0.95,0.98,1.0]
	for i in levels.size()-1:
		var h: float = levels[i]
		var k: float = levels[i+1]
		var c := color.darkened(0.21) if h<0.23 else color
		if h<0.16:
			c = Color("394452")
		var gloss := c.lightened(0.33) if h>=0.9 else c
		if pattern=="split":
			finish(0,0.5,h,k,c,gloss)
			finish(0.5,1,h,k,stripe,stripe)
		else:
			finish(0,1,h,k,c,gloss)
	if pattern=="tram":
		finish(0,1,0.21,0.53,stripe.darkened(0.25),stripe)
	elif pattern not in ["split","dark","doors"]:
		var h := 0.23 if sloped else 0.42
		finish(0,1,h,h+(0.033 if pattern in ["gold","birds","stars","lacquer"] else 0.075),stripe.darkened(0.16),stripe)
	if pattern in ["flowers","chevron","sunset","citrus","double"]:
		finish(0,1,0.5,0.536,accent,accent)
	var bottom := 0.48 if sloped else 0.55
	var upper := 0.91 if sloped else 0.87
	for j in 7:
		var a := j/7.0
		var b := (j+1)/7.0
		var x := 0.055+0.075*pow(2*a-1,4)
		var y := 0.055+0.075*pow(2*b-1,4)
		var h := lerpf(bottom,upper,a)
		var k := lerpf(bottom,upper,b)
		var tint := Color("102332").lerp(Color("638499"),a*a)
		finish(x,1-x,h,k,tint,tint.lightened(0.045),y-x)
	if pattern not in ["white","river","lowfloor"]:
		finish(0.484,0.516,bottom,upper,INK,INK)
	if style=="tram":
		for x in [0.27,0.73]:
			finish(x-0.013,x+0.013,bottom,upper,body,body)
	if pattern in ["stars","gold","birds","wood","split","chevron","flowers","island","citrus","silver","red","bluebelt","belt","sunset","dark","doors"]:
		finish(0.366,0.634,0.165,0.93,INK,INK)
		finish(0.386,0.614,0.18,0.918,color.darkened(0.24),color)
		if pattern=="split":
			finish(0.5,0.614,0.18,0.918,stripe,stripe)
		finish(0.405,0.595,0.53,0.835,INK,Color("476575"))
		finish(0.39,0.61,0.19,0.21,Color("8d98a0"),Color("dadfe4"))
	if pattern=="dome":
		finish(0.06,0.94,0.71,0.76,body,body)
	if not sloped:
		finish(0.355,0.645,0.87,0.951,INK,Color("344451"))
	var buffers := []
	buffers.resize(Mesh.ARRAY_MAX)
	buffers[Mesh.ARRAY_VERTEX] = vertices
	buffers[Mesh.ARRAY_COLOR] = shades
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,buffers)
	return mesh

# 反対側の運転台は見えている側面のみ。屋根から鼻先まで同じ断面を使う。
func tail(t: float,end: float,body: Color,stripe: Color,pattern: String):
	face_pattern = pattern
	var length := end-t
	for j in 20:
		var h := 0.16+0.84*j/20.0
		var k := 0.16+0.84*(j+1)/20.0
		var x := t+length*section(h)
		var y := t+length*section(k)
		var c := body.darkened(0.16*(1-h))
		if h<0.23:
			c = INK
		elif h<0.31:
			c = stripe
		elif h>=0.50 and h<0.9:
			c = GLASS.lerp(Color("627f8e"),h-0.5)
		poly([point(t,h),point(x,h),point(y,k),point(t,k)],c)
	canvas.draw_circle(point(end,0.37),1.3,Color("f66551"))

const Express = preload("res://express_model.gd")
var models := {}

func streamlined(v: Dictionary):
	var key := str([v.body,v.stripe,v.nose,v.cars,v.get("pattern","")])
	if not models.has(key):
		models[key] = Express.new(v)
	models[key].draw(canvas)

func paint(target: CanvasItem,origin: Vector2,state: Dictionary):
	canvas = target
	var v: Dictionary = state.entity.vehicle
	cars = int(v.cars)
	depth = minf(2.9,0.37*cars)
	span = 239 if cars==1 else 292
	canvas.draw_set_transform(origin)
	landscape(scenery(state),v.nose>=0.39)
	if night:
		rect(0,0,400,168,Color("041334c7"))
		canvas.draw_circle(Vector2(302,32),9,Color("e1ecff"))
		for i in 39:
			canvas.draw_circle(Vector2(5+i*71%388,4+i*i*17%38),0.65,Color("d6eaff"))
		for i in 24:
			rect(8+i*83%386,80+i*11%9,2,1.2,Color("ffce8d"))
	if v.get("style","") in ["yusuge","trolley"]:
		trolley(v)
	elif v.nose>=0.39:
		streamlined(v)
	else:
		for i in range(cars-1,-1,-1):
			carriage(i,v)
	canvas.draw_set_transform(Vector2.ZERO)
	canvas = null

# 南阿蘇鉄道と門司港。機関車のボンネットと運転室、開放客車を別々に投影する。
func trolley_box(a: float,b: float,lo: float,hi: float,c: Color):
	band(a,b,lo,hi,c)
	poly([point(a,hi),point(b,hi),point(b,hi,1),point(a,hi,1)],c.lightened(0.22))
	poly([point(a,lo),point(a,hi),point(a,hi,1),point(a,lo,1)],c.darkened(0.27))

func trolley(v: Dictionary):
	var harbour: bool = v.style=="trolley"
	var wine := Color("19426b" if harbour else "812333")
	var brass := Color("f4ce88")
	var blue := Color(v.body)
	depth = 1.22
	var edges := [0.0,0.145,0.38,0.615,0.85,1.0]
	if harbour:
		edges = [0.0,0.17,0.50,0.83,1.0]
	for i in range(cars-1,-1,-1):
		var a: float = edges[i]
		var b: float = edges[i+1]-0.008
		for t in [a+0.03,b-0.03]:
			canvas.draw_circle(point(t,0.09),6/(1+depth*t),INK)
			canvas.draw_circle(point(t,0.09),2/(1+depth*t),Color("879098"))
		trolley_box(a,b,0.09,0.24,INK)
		if i in [0,cars-1]:
			var u := b-0.062 if i==0 else a
			trolley_box(u,u+0.062,0.24,1.12,wine)
			band(u+0.006,u+0.054,0.72,1.04,GLASS)
			band(u+0.028,u+0.031,0.72,1.04,brass)
			for j in 3:
				var k := 0.06+j*0.31
				poly([point(u,0.73,k),point(u,1.03,k),point(u,1.03,k+0.25),point(u,0.73,k+0.25)],GLASS)
			canvas.draw_circle(point(u,1.09,0.5),3.4,Color("fff1c6"))
			var h := a if i==0 else u+0.062
			var end := u if i==0 else b
			trolley_box(h,end,0.24,0.68,wine)
			for j in 7:
				band(h+0.01+j*0.008,h+0.013+j*0.008,0.33,0.54,Color("501520"))
			line(point(a,0.25),point(b,0.25),brass,2)
			line(point(h,0.6),point(end,0.6),brass)
			for t in [h,end]:
				line(point(t,0.25),point(t,0.6),brass)
			if i==0:
				poly([point(a,0.26,0.09),point(a,0.65,0.09),point(a,0.65,0.91),point(a,0.26,0.91)],INK)
				for j in 6:
					var y := 0.26+0.078*j
					line(point(a,y,0.09),point(a,y,0.91),brass,2)
				for k in [0.09,0.91]:
					line(point(a,0.26,k),point(a,0.65,k),brass,2)
				rect(53,131,14,8,Color("0e1922"))
		else:
			trolley_box(a,b,0.24,0.57,blue)
			band(a,b,0.38,0.445,brass)
			band(a,b,0.57,1.1,GLASS)
			for j in 7:
				var t := lerpf(a,b,j/7.0)
				band(t,t+0.005,0.55,1.12,Color("b6c9d4"))
				band(t+0.006,t+0.029,0.59,0.72,Color("ab673f"))
			band(a,b,0.77,0.79,brass)
			trolley_box(a,b,1.07,1.16,blue.darkened(0.35))
			band(a,b,1.09,1.13,brass if harbour else Color("be4541"))

# 腰板・窓周り・裾を形式に合わせて塗り分ける。
func side_paint(a: float,b: float,v: Dictionary,pattern: String):
	var stripe := Color(v.stripe)
	var accent := Color(v.get("accent",v.stripe))
	match pattern:
		"split":
			poly([point(a,1,0.47),point(b,1,0.47),point(b,1,0.94),point(a,1,0.94)],stripe)
		"wood":
			band(a,b,0.26,0.9,stripe)
			for j in 32:
				var x := lerpf(a,b,j/32.0)
				band(x,x+(b-a)*0.007,0.26,0.9,stripe.darkened(0.29))
		"gold","stars","birds","lacquer":
			for h in [0.29,0.46,0.51,0.93]:
				band(a,b,h,h+0.021,stripe)
			if pattern=="birds":
				for j in 14:
					var x := lerpf(a,b,j/14.0)
					band(x,x+(b-a)*0.031,0.31,0.44,Color(v.body).lightened(0.13))
		"tram","silver":
			band(a,b,0.22,0.55,stripe)
		"flowers","sunset","double","citrus","river":
			if pattern=="sunset":
				band(a,b,0.56,0.91,INK)
			band(a,b,0.44,0.53,stripe)
			band(a,b,0.37,0.42,accent)
			if pattern in ["flowers","citrus"]:
				band(a,b,0.30,0.35,Color("6ad4ec" if pattern=="flowers" else "ef8f21"))
		"chevron":
			for k in 2:
				var h := 0.37+0.08*k
				var c := stripe if k==0 else accent
				var x := lerpf(a,b,0.2)
				var y := lerpf(a,b,0.8)
				band(x,y,h,h+0.055,c)
				for pair in [[a,x],[b,y]]:
					poly([point(pair[0],h+0.31),point(pair[1],h),point(pair[1],h+0.055),point(pair[0],h+0.365)],c)
		"doors","dark","red","dome","white","metal","sonic","green","orange","lowfloor":
			band(a,b,0.54,0.91,Color("202935"))
			if pattern!="doors" or v.get("name","")=="BEC819系":
				band(a,b,0.23,0.33,stripe)
			if pattern=="dome":
				band(a,b,0.91,1,stripe)
			if pattern=="metal" and v.get("gold_trim",false):
				band(a,b,0.44,0.46,stripe)
		"sleeper":
			band(a,b,0.36,0.4,stripe)
			band(a,b,0.89,0.93,stripe)
		_:
			band(a,b,0.36,0.47,stripe)
			band(a,b,0.49,0.52,accent)

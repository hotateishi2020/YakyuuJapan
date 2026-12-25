extends RefCounted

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
	if index==0 and v.has("engine"):
		v = v.engine
	var body := Color(v.body)
	var stripe := Color(v.stripe)
	var accent := Color(v.get("accent",v.stripe))
	var a := float(index)/cars
	var b := (index+0.974)/cars
	var style: String = v.get("style","local")
	var cab := index==0
	var start := a+(0.07/cars if cab else 0.0)
	var end := b
	var width := end-start
	var scale := 1.0/(1.0+a*depth)
	band(a,b,0.0,0.28,INK)
	for f in [0.15,0.8]:
		canvas.draw_circle(point(start+width*f,0.05),4.8*scale,Color("0b1822"))
		canvas.draw_circle(point(start+width*f,0.05),2.3*scale,Color("8b9395"))
	poly([point(start,1),point(end,1),point(end,1,0.94),point(start,1,0.94)],body.lightened(0.24))
	canvas.draw_polygon(PackedVector2Array([point(start,0.16),point(end,0.16),point(end,1),point(start,1)]),PackedColorArray([body.darkened(0.32),body.darkened(0.32),body,body]))
	band(start,end,0.15,0.23,body.darkened(0.38))
	band(start,end,0.34,0.45,stripe)
	band(start,end,0.47,0.51,accent)
	if v.has("engine"):
		band(start,end,0.88,0.91,stripe)
	var u := start+width*0.32
	var w := start+width*0.7
	poly([point(u,1,0.24),point(w,1,0.24),point(w,1,0.68),point(u,1,0.68)],Color("82939d"))
	if style=="tram" or (style=="metro" and index==1):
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
		front(start,body,stripe,accent,style)
		return
	if style=="tram":
		n = 9
	for j in n:
		var x := start+width*(j+0.16)/n
		var y := start+width*(j+0.87)/n
		var door := n>=4 and (j==0 or j==(4 if style=="tram" else n-1))
		if door:
			band(x,y,0.24,0.94,body.darkened(0.26))
		band(x,y,0.52 if style=="tram" else 0.61,0.85,GLASS)
		band(x,y,0.8,0.86,Color("55788d"))
		if night:
			band(x,y,0.59,0.84,Color("ffd697") if j%4 else Color("a8794c"))
		elif n>=5:
			band(x,lerpf(x,y,0.25),0.61,0.8,Color("30536c"))
	line(point(end,0.16),point(end,1),INK,maxf(0.7,1.6*scale))
	if cab:
		front(start,body,stripe,accent,style)

func front(t: float,body: Color,stripe: Color,accent: Color,style: String):
	var p := point(t,0)
	var color := accent if style in ["metro","mono"] else body
	poly([p+Vector2(-58,-23),p+Vector2(-58,-68),p+Vector2(-53,-75),p+Vector2(-7,-70),p+Vector2(0,-61),p+Vector2(0,-10),p+Vector2(-8,-6),p+Vector2(-51,-15)],color)
	poly([p+Vector2(-57,-70),p+Vector2(-9,-64),p+Vector2(-4,-59),p+Vector2(-4,-33),p+Vector2(-57,-41)],GLASS)
	poly([p+Vector2(-54,-64),p+Vector2(-24,-60),p+Vector2(-45,-42),p+Vector2(-54,-44)],Color("44647b"))
	line(p+Vector2(-30,-65),p+Vector2(-30,-37),INK,2)
	if style=="tram":
		line(p+Vector2(-16,-63),p+Vector2(-16,-35),body,1.5)
		line(p+Vector2(-44,-67),p+Vector2(-44,-39),body,1.5)
	line(p+Vector2(-57,-36),p+Vector2(-1,-28),stripe,6)
	line(p+Vector2(-52,-15),p+Vector2(-7,-7),INK,5)
	for x in [-49,-12]:
		canvas.draw_circle(p+Vector2(x,-16+x*0.15),3.4,INK)
		canvas.draw_circle(p+Vector2(x,-16+x*0.15),2.2,Color("fff8c1"))
	rect(p.x-35,p.y-15,12,9,INK)

const Express = preload("res://express_model.gd")
var models := {}

func streamlined(v: Dictionary):
	var key := str([v.body,v.stripe,v.nose,v.cars])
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
	if v.nose>=0.39:
		streamlined(v)
	else:
		for i in range(cars-1,-1,-1):
			carriage(i,v)
	canvas.draw_set_transform(Vector2.ZERO)
	canvas = null

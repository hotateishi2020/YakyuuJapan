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
	line(point(end,0.16),point(end,1),INK,maxf(0.7,1.6*scale))
	if pattern in ["lacquer","gold","stars","birds"]:
		band(start,end,0.88,0.9,stripe)
	if cab:
		front(start,body,stripe,accent,style,pattern)

func front(t: float,body: Color,stripe: Color,accent: Color,style: String,pattern: String):
	var p := point(t,0)
	if pattern in ["white","metal","sonic","dome","green","orange","lowfloor","river"]:
		stream_cab(p,body,stripe,pattern)
		return
	var color := accent if style in ["metro","mono"] else body
	if pattern in ["double","bluebelt","orangebelt"]:
		color = body
	poly([p+Vector2(-58,-23),p+Vector2(-58,-68),p+Vector2(-53,-75),p+Vector2(-7,-70),p+Vector2(0,-61),p+Vector2(0,-10),p+Vector2(-8,-6),p+Vector2(-51,-15)],color)
	poly([p+Vector2(-57,-70),p+Vector2(-9,-64),p+Vector2(-4,-59),p+Vector2(-4,-33),p+Vector2(-57,-41)],GLASS)
	poly([p+Vector2(-54,-64),p+Vector2(-24,-60),p+Vector2(-45,-42),p+Vector2(-54,-44)],Color("44647b"))
	line(p+Vector2(-30,-65),p+Vector2(-30,-37),INK,2)
	if style=="tram":
		line(p+Vector2(-16,-63),p+Vector2(-16,-35),body,1.5)
		line(p+Vector2(-44,-67),p+Vector2(-44,-39),body,1.5)
	if pattern=="split":
		poly([p+Vector2(-58,-23),p+Vector2(-58,-68),p+Vector2(-53,-75),p+Vector2(-30,-72),p+Vector2(-30,-11)],stripe)
		poly([p+Vector2(-54,-66),p+Vector2(-37,-64),p+Vector2(-37,-41),p+Vector2(-54,-44)],Color("416074"))
	elif pattern not in ["doors","dark"]:
		line(p+Vector2(-57,-36),p+Vector2(-1,-28),stripe,2 if pattern in ["gold","stars","birds","lacquer"] else 6)
	if pattern in ["chevron","flowers","sunset","citrus","double"]:
		line(p+Vector2(-57,-41),p+Vector2(-1,-33),accent,2.5)
	if pattern=="tram":
		poly([p+Vector2(-57,-33),p+Vector2(-1,-25),p+Vector2(-6,-9),p+Vector2(-52,-16)],stripe)
	if pattern in ["stars","gold","birds","wood","split","chevron","flowers","island","citrus","silver","red","bluebelt","belt","sunset","dark","doors"]:
		for x in [-37,-23]:
			line(p+Vector2(x,-61+x*0.15),p+Vector2(x,-10+x*0.15),INK,1.4)
		if pattern!="split":
			poly([p+Vector2(-36,-64),p+Vector2(-24,-62),p+Vector2(-24,-14),p+Vector2(-36,-16)],color)
		rect(p.x-35,p.y-60,10,21,GLASS)
	if pattern=="dog":
		for x in [-52,-8]:
			canvas.draw_circle(p+Vector2(x,-68),7,accent)
		canvas.draw_circle(p+Vector2(-30,-24),10,stripe)
		canvas.draw_circle(p+Vector2(-30,-28),5,INK)
	if pattern in ["sleeper","lacquer"]:
		line(p+Vector2(-55,-67),p+Vector2(-7,-60),stripe,2)
		for x in [-46,-14]:
			canvas.draw_circle(p+Vector2(x,-69+x*0.12),2.4,Color("fff0c2"))
	line(p+Vector2(-52,-15),p+Vector2(-7,-7),INK,5)
	line(p+Vector2(-52,-15),p+Vector2(-7,-7),INK,5)
	for x in [-49,-12]:
		canvas.draw_circle(p+Vector2(x,-16+x*0.15),3.4,INK)
		canvas.draw_circle(p+Vector2(x,-16+x*0.15),2.2,Color("fff8c1"))
	rect(p.x-35,p.y-15,12,9,INK)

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

# 曲面ガラス、高運転台、角張った特急前頭部を描き分ける。
func stream_cab(p: Vector2,body: Color,stripe: Color,pattern: String):
	var round_face := pattern in ["white","river","lowfloor"]
	var tip := 21.0 if pattern in ["metal","white","sonic"] else 8.0
	var up := 13.0 if pattern=="dome" else 0.0
	var left := p+Vector2(-57,-13)
	var right := p+Vector2(0,-6)
	var a := left+Vector2(-tip,0)
	var b := right+Vector2(-tip,0)
	var top := p+Vector2(-49,-74-up)
	var roof := p+Vector2(-6,-66-up)
	var face := stripe if pattern=="green" else body
	poly([top,roof,right,b,a,left+Vector2(-3,-31)],face.darkened(0.21))
	poly([top,roof,p+Vector2(-1,-60),p+Vector2(-53,-66)],body.lightened(0.22))
	var l := a+Vector2(3,-19)
	var r := b+Vector2(1,-18)
	if round_face:
		poly([top,roof,roof+Vector2(4,9),r,r+Vector2(-6,4),l+Vector2(6,4),l,top+Vector2(-7,8)],INK)
	else:
		poly([top,roof,r,l],INK)
	poly([top+Vector2(3,6),roof+Vector2(-4,6),r+Vector2(-4,-6),l+Vector2(5,-7)],Color("2a485c"))
	poly([top+Vector2(4,7),top+Vector2(22,10),l+Vector2(11,-7),l+Vector2(5,-8)],Color("648499"))
	if not round_face:
		line(top.lerp(roof,0.5),l.lerp(r,0.5),INK,2.4)
	if pattern=="dome":
		line(l,r,body,5)
		line(l+Vector2(0,-24),r+Vector2(0,-24),body,4)
	poly([l+Vector2(0,4),r+Vector2(0,4),b,a],face)
	line(a+Vector2(1,-4),b+Vector2(-1,-4),stripe,3)
	line(a,b,INK,4)
	for f in [0.16,0.83]:
		var lamp := a.lerp(b,f)+Vector2(0,-10)
		line(lamp-Vector2(4,0),lamp+Vector2(4,1),INK,5)
		line(lamp-Vector2(3,0),lamp+Vector2(3,1),Color("fff6cc"),2)

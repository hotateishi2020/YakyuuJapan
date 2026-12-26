extends RefCounted

# 車体断面を長手方向に並べ、法線による照明を付けてポップアップの平面へ投影。
# モデルの単位は車高。幅・高さ・前後位置は同じ座標系で扱う。
var cars: int
var nose: float
var needle: bool
var pattern: String
var paint: Color
var stripe: Color
var scale: float
var perspective: float
var sections := []
const LENGTH := 6.8
const DARK := Color("112338")

func project(p: Vector3) -> Vector2:
	var f := p.x/(LENGTH*cars)
	var k := 1.0/(1.0+perspective*f)
	var dx := 345.0*f*(1.0+perspective)*k
	return Vector2(31+dx,147-0.177*dx)+Vector2(0.72*p.z,0.32*p.z-p.y)*scale*k

func surface(x: float, angle: float) -> Vector3:
	var t := clampf(minf(x,cars*LENGTH-x)/nose,0,1)
	var width := sqrt(1.0-pow(1.0-t,3.0))
	var rise := smoothstep(0.17 if needle else 0.08,0.98,t)
	var bottom := 0.12+0.2*(1.0-width)
	var roof := 0.32+0.23*width+0.45*rise
	var exponent := lerpf(0.95,0.76 if needle else 0.53,width)
	var c := cos(angle)
	var s := sin(angle)
	var y := lerpf(bottom,roof,0.5+0.5*signf(c)*pow(absf(c),exponent))
	return Vector3(x,y,0.46*width*signf(s)*pow(absf(s),exponent))

func shade(x: float, angle: float) -> Color:
	var dx := surface(x+0.003,angle)-surface(x-0.003,angle)
	var da := surface(x,angle+0.003)-surface(x,angle-0.003)
	var normal := da.cross(dx).normalized()
	var sun := maxf(0,normal.dot(Vector3(-0.48,0.86,0.13)))
	var gloss := pow(maxf(0,normal.dot(Vector3(-0.4,0.74,0.54).normalized())),26)
	var side := smoothstep(-0.2,0.88,normal.y)
	var enamel := paint
	if needle and normal.y>0.62:
		enamel = Color("7fa2c6")
	if pattern=="kamome" and surface(x,angle).y<0.35:
		enamel = stripe
	var base := enamel*Color("839ab4").lerp(Color("f5faff"),side)
	base = base.lerp(enamel,0.38*sun)
	var highlight := exp(-pow((normal.y-0.66)*8,2))
	base = base.lerp(Color.WHITE,0.45*highlight+0.48*gloss)
	if normal.y<0:
		base = base.lerp(Color("27384b"),minf(0.95,-normal.y*1.8))
	return base

# 奥から手前の順で三角形を作り、裏を向く面を除外。
func shell(a: float,b: float) -> ArrayMesh:
	var vertices := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var slices := 54 if a<nose or b>cars*LENGTH-nose else 2
	const STEPS := 64
	for i in slices+1:
		var x := lerpf(b,a,float(i)/slices)
		for j in STEPS+1:
			var angle := lerpf(-PI,PI,float(j)/STEPS)
			vertices.append(project(surface(x,angle)))
			colors.append(shade(x,angle))
			if i==0 or j==0:
				continue
			var n := vertices.size()-1
			var m := n-STEPS-1
			if (vertices[m]-vertices[n]).cross(vertices[n-1]-vertices[n])<0:
				indices.append_array(PackedInt32Array([n,m,m-1,n,m-1,n-1]))
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = vertices
	data[Mesh.ARRAY_COLOR] = colors
	data[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data)
	return mesh

func _init(v: Dictionary):
	cars = int(v.cars)
	pattern = v.get("pattern","")
	needle = v.nose>0.6
	nose = LENGTH*(0.55 if needle else (0.45 if v.nose>0.46 else 0.36))
	paint = Color(v.body)
	stripe = Color(v.stripe)
	scale = 39 if cars>=8 else 43
	perspective = 1.64 if cars>=8 else 1.38
	for i in cars:
		sections.append(shell(i*LENGTH+0.001,(i+1)*LENGTH-0.001))

func strip(c: CanvasItem,a: float,b: float,lo: float,hi: float,color: Color,top: Color):
	var pts := PackedVector2Array()
	for p in [Vector2(a,lo),Vector2(b,lo),Vector2(b,hi),Vector2(a,hi)]:
		pts.append(project(Vector3(p.x,p.y,0.46)))
	c.draw_polygon(pts,PackedColorArray([color,color,top,top]))

func cab(c: CanvasItem,rear: bool):
	var sign_x := -1 if rear else 1
	var start := LENGTH*cars if rear else 0.0
	# 前面ガラスを車体の曲面に沿って回り込ませる。
	for i in 28:
		var pts := PackedVector2Array()
		for j in [i,i+1]:
			var u: float = j/14.0-1
			var angle := u*1.15
			var lo := 0.4+u*u*0.32
			var hi := 0.81+u*u*0.04
			pts.append(project(surface(start+sign_x*nose*lo,angle)))
			pts.append(project(surface(start+sign_x*nose*hi,angle)))
		var glint := exp(-pow((i-16)*0.38,2))
		var glass := DARK.lerp(Color("9fc9df"),glint*0.88+0.14)
		c.draw_polygon(PackedVector2Array([pts[0],pts[1],pts[3]]),PackedColorArray([DARK,glass,glass]))
		c.draw_polygon(PackedVector2Array([pts[0],pts[3],pts[2]]),PackedColorArray([DARK,glass,DARK]))
	if rear:
		return
	if not needle:
		c.draw_line(project(surface(nose*0.4,0)),project(surface(nose*0.81,0)),paint,0.9,true)
	for side in [-1,1]:
		var lamp := project(surface(nose*0.20,side*0.78))
		var tip := project(surface(nose*0.32,side*0.87))
		c.draw_line(lamp,tip,DARK,3.0,true)
		c.draw_line(lamp,tip,Color("fff5ce"),1.35,true)

func draw(c: CanvasItem):
	var total := cars*LENGTH
	strip(c,0.28,total-0.32,-0.17,0.11,Color("0a132000"),Color("060d19b0"))
	strip(c,nose+0.22,total-nose-0.22,0.085,0.4,Color("101b27"),DARK)
	for i in range(cars-1,-1,-1):
		var a := maxf(nose,i*LENGTH+0.022)
		var b := minf(total-nose,(i+1)*LENGTH-0.022)
		for x in [a+0.58,b-0.58]:
			for offset in [-0.21,0.21]:
				var p := project(Vector3(x+offset,0.088,0.33))
				var r: float = scale*0.087/(1+perspective*x/total)
				c.draw_circle(p,r,Color("0e1923"))
				c.draw_circle(p,r*0.51,Color("6b8094"))
		c.draw_mesh(sections[i],null)
		# 屋根の継ぎ目とカバー。側面の窓列とは別の面に配置する。
		if i>0:
			var joint := PackedVector2Array()
			for j in 19:
				joint.append(project(surface(a,j*0.12-0.75)))
			c.draw_polyline(joint,Color("374b5bd6"),0.85,true)
		if i==1 or i==cars-2:
			var panel := PackedVector2Array()
			for uv in [Vector2(1,-0.18),Vector2(2.7,-0.18),Vector2(3.2,0.18),Vector2(0.6,0.18)]:
				panel.append(project(Vector3(a+uv.x,1.026,uv.y)))
			c.draw_polygon(panel,PackedColorArray([Color("738597"),Color("b1c6d6"),Color("8399a9"),Color("d2e0e7")]))
			c.draw_line(panel[2],panel[3],Color("51697b"),0.85,true)
		var trim := 0.56 if needle else 0.37
		var width := 0.21 if needle else 0.074
		if pattern=="railstar":
			strip(c,a,b,0.44,0.81,Color("292d35"),Color("454956"))
			trim = 0.43
		elif pattern=="sanyo":
			strip(c,a,b,0.29,0.32,stripe,stripe)
		elif pattern=="kamome":
			trim = 0.22
			width = 0.16
		elif pattern=="porcelain":
			strip(c,a,b,0.46,0.49,Color("aa8643"),Color("dcbb78"))
		elif pattern=="swallow":
			width = 0.048
		strip(c,a,b,trim,trim+width,stripe.darkened(0.24),stripe)
		strip(c,a,b,0.15,0.23,Color("293644"),Color("657786"))
		var door := b-0.52
		strip(c,door,door+0.34,0.24,0.82,Color("233a5055"),Color("5e789a38"))
		strip(c,door+0.08,door+0.26,0.56,0.75,DARK,Color("5a7287"))
		var n := maxi(3,roundi((b-a-0.8)*1.86))
		for j in n:
			var x := lerpf(a+0.28,door-0.28,float(j)/(n-1))
			strip(c,x-0.14,x+0.14,0.56,0.74,DARK,Color("40617a"))
			strip(c,x-0.13,x+0.13,0.68,0.71,Color("597c99"),Color("37536d"))
		if i==0 or i==cars-1:
			var edge := nose if i==0 else total-nose
			var tip := 0.07 if i==0 else total-0.07
			var last := project(surface(tip,PI/2))
			c.draw_colored_polygon(PackedVector2Array([project(Vector3(edge,trim,0.46)),project(Vector3(edge,trim+width,0.46)),last]),stripe)
			cab(c,i!=0)

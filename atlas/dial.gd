extends Control

var seconds := 0.0

func _init():
	custom_minimum_size = Vector2(64,64)
	mouse_filter = MOUSE_FILTER_IGNORE

func hand(value: float, length: float, width: float, color: Color):
	draw_line(size/2,size/2+Vector2.UP.rotated(value*TAU)*length,color,width,true)

func _draw():
	draw_circle(size/2,30,Color("102b40"),true,-1,true)
	draw_circle(size/2,30,Color("548098"),false,1,true)
	for i in 12:
		var v := Vector2.UP.rotated(i*TAU/12)
		draw_line(size/2+v*24,size/2+v*28,Color.WHITE,1.5,true)
	hand(seconds/43200,14,3.5,Color.WHITE)
	hand(seconds/3600,22,2.5,Color("50e5c1"))
	draw_circle(size/2,2.5,Color("ffc56c"))

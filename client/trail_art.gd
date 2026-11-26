extends Sprite2D

const SCENES := {
	"trail": preload("res://art/zhongnan-trail.png"),
	"tomb": preload("res://art/zhongnan-tomb.png"),
	"market": preload("res://art/zhongnan-market.png")
}
const WORLD_SIZE := Vector2(1000, 667)


func _ready() -> void:
	centered = false


func show_scene(destination: String) -> void:
	texture = SCENES[destination]
	scale = WORLD_SIZE / texture.get_size()

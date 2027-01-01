extends Node2D
## Pixel-level verification of the rule the analyzer reports (godotengine/godot#67936).
## tests/art/hero_sheet.png is a 96x32 atlas with 3 frames: red=frame0, green=frame1, blue=frame2.
## Run:  godot --path . res://tests/render_probe/verify.tscn   (needs a display; use xvfb-run)
##
## Expected (measured on Godot 4.8, gl_compatibility, llvmpipe):
##   unmasked_frame2 -> draws frame0 (red)   => atlas region ignored by CanvasTexture
##   masked_frame2   -> draws frame2 (blue)  => Sprite2D.region_rect = atlas region works around it

const ArtPath := "res://tests/art/hero_sheet.png"
const FrameSize := 32


func _ready() -> void:
	var img := Image.new()
	if img.load(ProjectSettings.globalize_path(ArtPath)) != OK:
		print("FAIL could not load art")
		get_tree().quit(1)
		return
	var atlas_tex := ImageTexture.create_from_image(img)

	await _render_case("unmasked_frame2", atlas_tex, Rect2i(64, 0, 32, 32), false)
	await _render_case("masked_frame2", atlas_tex, Rect2i(64, 0, 32, 32), true)
	get_tree().quit(0)


func _render_case(label: String, atlas_tex: Texture2D, region: Rect2i, masked: bool) -> void:
	var at := AtlasTexture.new()
	at.atlas = atlas_tex
	at.region = Rect2(region)
	var ct := CanvasTexture.new()
	ct.diffuse_texture = at
	var s := Sprite2D.new()
	s.texture = ct
	s.centered = false
	s.position = Vector2.ZERO
	if masked:
		s.region_enabled = true
		s.region_rect = Rect2(region)
	add_child(s)
	for i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var out := get_viewport().get_texture().get_image()
	var px := out.get_pixel(5, 5) * 255.0
	print("%s  pixel(5,5)=%s" % [label, px])
	s.queue_free()
	await get_tree().process_frame

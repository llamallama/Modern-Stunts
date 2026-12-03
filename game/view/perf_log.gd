class_name PerfLog
extends Node
## Debug: once a second, the frame rate and where a frame's time goes, as
## averages per frame, printed to the log (--perf-log, docs/flags.md).
## Render times are the main window's; draw counts cover every viewport.

const PERIOD_USEC := 1000000
# Godot times the GPU on desktop OpenGL, not on OpenGL ES (no timestamp query)
const UNTIMED_GPU_DRIVERS := ["opengl3_es", "opengl3_angle"]

var _start := 0
var _frames := 0
var _sums := {}


func _ready() -> void:
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	_start = Time.get_ticks_usec()
	print("perf: %s, %s, window %s, view %s" % [RenderingServer.get_video_adapter_name(),
			RenderingServer.get_video_adapter_api_version(), DisplayServer.window_get_size(),
			get_viewport().get_visible_rect().size])


func _process(_delta: float) -> void:
	var viewport := get_viewport().get_viewport_rid()
	_add("render cpu ms", RenderingServer.viewport_get_measured_render_time_cpu(viewport))
	if not RenderingServer.get_current_rendering_driver_name() in UNTIMED_GPU_DRIVERS:
		_add("render gpu ms", RenderingServer.viewport_get_measured_render_time_gpu(viewport))
	_add("draw calls", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	_add("objects", Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
	_add("primitives", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	_frames += 1
	var now := Time.get_ticks_usec()
	var elapsed := now - _start
	if elapsed < PERIOD_USEC:
		return
	var parts := ["%.1f fps" % (_frames * 1e6 / elapsed), "frame %.1f ms" % (elapsed / 1000.0 / _frames)]
	# Godot keeps the slowest frame's process time over its own last second
	parts.append("slowest process %.1f ms" % (Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0))
	for name in _sums:
		parts.append("%s %.1f" % [name, _sums[name] / _frames])
	if RenderingServer.get_current_rendering_driver_name() in UNTIMED_GPU_DRIVERS:
		parts.append("render gpu not measured")
	print("perf: ", ", ".join(parts))
	_start = now
	_frames = 0
	_sums.clear()


func _add(name: String, value: float) -> void:
	_sums[name] = _sums.get(name, 0.0) + value

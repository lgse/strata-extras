--!nonstrict
-- Runs wmfeht.kicad-pcb-preview against stand-ins for Strata's API.
-- Executed by scripts/plugin_tests.py (which renames init.luau to entry.luau).

local plugin = require("../entry")
local renderer = require("../render")
local entry_env = getfenv(plugin.open)
local render_env = getfenv(renderer.render)

-- Self-contained invented KiCad PCB fixture exercising:
-- - KiCad 6-9 numeric net declarations + KiCad 10 string net references
-- - Edge.Cuts outline, F.Cu/B.Cu tracks, track arc, via
-- - Front & Back footprints, rotated SMD & THT pads, silkscreen & fab graphics
-- - Keepout zone, filled copper zone, board gr_text
local SAMPLE_PCB = [[
(kicad_pcb
	(version 20240108)
	(generator "pcbnew")
	(generator_version "8.0")
	(general (thickness 1.6))
	(paper "A4")
	(title_block
		(title "Synthetic Sensor Demo")
		(rev "A")
		(date "2026-01-01")
		(company "Example Lab")
	)
	(layers
		(0 "F.Cu" signal)
		(2 "B.Cu" signal)
		(5 "F.SilkS" user "F.Silkscreen")
		(7 "B.SilkS" user "B.Silkscreen")
		(25 "Edge.Cuts" user)
		(35 "F.Fab" user)
		(33 "B.Fab" user)
	)
	(net 0 "")
	(net 1 "GND")
	(net 2 "+3V3")
	(net 3 "SDA")
	(footprint "Package_SO:SOIC-8"
		(layer "F.Cu")
		(at 110 110 90)
		(property "Reference" "U1" (at 0 -4 0) (layer "F.SilkS"))
		(property "Value" "TMP117" (at 0 4 0) (layer "F.Fab"))
		(fp_rect (start -2.5 -2.5) (end 2.5 2.5) (stroke (width 0.12) (type solid)) (layer "F.SilkS"))
		(fp_circle (center -1.5 -1.5) (end -1.2 -1.5) (stroke (width 0.12) (type solid)) (layer "F.SilkS"))
		(pad "1" smd roundrect (at -1.9 -1.9 90) (size 1.5 0.6) (layers "F.Cu" "F.Mask" "F.Paste") (roundrect_rratio 0.25) (net 2 "+3V3"))
		(pad "2" smd rect (at -1.9 1.9 90) (size 1.5 0.6) (layers "F.Cu" "F.Mask" "F.Paste") (net 1 "GND"))
		(pad "3" smd oval (at 1.9 0 45) (size 1.2 0.6) (layers "F.Cu" "F.Mask" "F.Paste") (net 3 "SDA"))
	)
	(footprint "Resistor_SMD:R_0603"
		(layer "B.Cu")
		(at 125 112 0)
		(property "Reference" "R1" (at 0 -1.5 0) (layer "B.SilkS"))
		(property "Value" "10k" (at 0 1.5 0) (layer "B.Fab"))
		(fp_line (start -1 -0.6) (end 1 -0.6) (stroke (width 0.12) (type solid)) (layer "B.SilkS"))
		(pad "1" smd rect (at -0.8 0) (size 0.8 0.9) (layers "B.Cu" "B.Mask" "B.Paste") (net "SDA"))
		(pad "2" smd rect (at 0.8 0) (size 0.8 0.9) (layers "B.Cu" "B.Mask" "B.Paste") (net "+3V3"))
	)
	(footprint "Connector_PinHeader:PinHeader_1x02"
		(layer "F.Cu")
		(at 135 120 0)
		(property "Reference" "J1" (at 0 -3 0) (layer "F.SilkS"))
		(property "Value" "PWR" (at 0 5 0) (layer "F.Fab"))
		(fp_arc (start -1.5 -1.5) (mid 0 -2.5) (end 1.5 -1.5) (stroke (width 0.15) (type solid)) (layer "F.SilkS"))
		(pad "1" thru_hole rect (at 0 0) (size 1.7 1.7) (drill 1.0) (layers "*.Cu" "*.Mask") (net 1 "GND"))
		(pad "2" thru_hole circle (at 0 2.54) (size 1.7 1.7) (drill oval 0.9 1.3) (layers "*.Cu" "*.Mask") (net 2 "+3V3"))
	)
	(gr_line (start 100 100) (end 150 100) (stroke (width 0.15) (type solid)) (layer "Edge.Cuts"))
	(gr_line (start 150 100) (end 150 140) (stroke (width 0.15) (type solid)) (layer "Edge.Cuts"))
	(gr_line (start 150 140) (end 100 140) (stroke (width 0.15) (type solid)) (layer "Edge.Cuts"))
	(gr_line (start 100 140) (end 100 100) (stroke (width 0.15) (type solid)) (layer "Edge.Cuts"))
	(gr_text "DEMO REV A" (at 125 135 0) (layer "F.SilkS") (effects (font (size 1.2 1.2) (thickness 0.2))))
	(segment (start 108.1 111.9) (end 120 111.9) (width 0.4) (layer "F.Cu") (net "+3V3"))
	(segment (start 120 111.9) (end 125.8 112) (width 0.4) (layer "B.Cu") (net 2))
	(arc (start 110 108) (mid 115 106) (end 124.2 112) (width 0.3) (layer "F.Cu") (net "SDA"))
	(via (at 120 111.9) (size 0.8) (drill 0.4) (layers "F.Cu" "B.Cu") (net 2))
	(zone (net 1) (net_name "GND") (layer "B.Cu")
		(polygon (pts (xy 101 101) (xy 149 101) (xy 149 139) (xy 101 139)))
		(filled_polygon (layer "B.Cu")
			(pts (xy 101 101) (xy 149 101) (xy 149 139) (xy 101 139))
		)
	)
	(zone (layer "B.Cu")
		(keepout (tracks allowed) (vias allowed) (pads allowed) (copperpour not_allowed) (footprints allowed))
		(polygon (pts (xy 105 125) (xy 115 125) (xy 115 135) (xy 105 135)))
	)
)
]]

local function make_node(kind: string, a: any, b: any?)
	if b ~= nil then
		return { node = kind, props = a, children = b }
	end
	return { node = kind, props = a }
end

local function make_draw(op_name: string)
	return function(opts: any)
		local out = { op = op_name }
		for k, v in opts do
			out[k] = v
		end
		return out
	end
end

local ui_stub = {
	row = function(a, b) return make_node("row", a, b) end,
	col = function(a, b) return make_node("col", a, b) end,
	stack = function(a, b) return make_node("stack", a, b) end,
	box = function(a, b) return make_node("box", a, b) end,
	scroll = function(a, b) return make_node("scroll", a, b) end,
	grid = function(a, b) return make_node("grid", a, b) end,
	spacer = function(f) return { node = "spacer", flex = f or 1 } end,
	text = function(t, o) return { node = "text", text = t, opts = o } end,
	badge = function(l, o) return { node = "badge", label = l, opts = o } end,
	button = function(o) return { node = "button", opts = o } end,
	toggle = function(o) return { node = "toggle", opts = o } end,
	dropdown = function(o) return { node = "dropdown", opts = o } end,
	segmented = function(o) return { node = "segmented", opts = o } end,
	section_header = function(t, o) return { node = "section_header", title = t, opts = o } end,
	info_row = function(l, v, o) return { node = "info_row", label = l, value = v, opts = o } end,
	separator = function(o) return { node = "separator", opts = o } end,
	code_block = function(c, o) return { node = "code_block", code = c, opts = o } end,
	canvas = function(o) return { node = "canvas", opts = o } end,
	image = function(o) return { node = "image", opts = o } end,
	image_viewport = function(o) return { node = "image_viewport", opts = o } end,
	draw = {
		rect = make_draw("rect"),
		circle = make_draw("circle"),
		arc = make_draw("arc"),
		line = make_draw("line"),
		polyline = make_draw("polyline"),
		polygon = make_draw("polygon"),
		text = make_draw("text"),
		pixels = make_draw("pixels"),
	},
}

entry_env.ui = ui_stub
render_env.ui = ui_stub

local function install_strata(cfg: { text: string?, fail_magick: boolean?, fail_rsvg: boolean? })
	local state_box = {
		text = cfg.text or SAMPLE_PCB,
		clipboard = nil,
		process_calls = 0,
		last_svg = nil,
	}
	local fake_png = buffer.create(16)
	buffer.writestring(fake_png, 0, "\137PNG\13\10\26\10FAKEPNG!")

	local strata_stub = {
		api_version = 3,
		log = { debug = function() end, info = function() end, warn = function() end, error = function() end },
		config = { get = function() return {} end },
		theme = { is_light = function() return false end, name = function() return "dark" end, tokens = function() return {} end },
		i18n = { tr = function(k) return k end },
		file = {
			info = function()
				return {
					path = "/tmp/demo.kicad_pcb",
					name = "demo.kicad_pcb",
					stem = "demo",
					extension = "kicad_pcb",
					mime = "application/x-kicad-pcb",
					size = #state_box.text,
					is_symlink = false,
				}
			end,
			read_text = function(max_bytes)
				return string.sub(state_box.text, 1, max_bytes or (1024 * 1024))
			end,
			read_bytes = function(offset, len)
				local slice = string.sub(state_box.text, (offset or 0) + 1, (offset or 0) + (len or 65536))
				local buf = buffer.create(#slice)
				buffer.writestring(buf, 0, slice)
				return buf
			end,
		},
		clipboard = {
			copy = function(val)
				state_box.clipboard = val
			end,
		},
		process = {
			run = function(req)
				state_box.process_calls += 1
				assert(req.binary == true, "expected binary = true")
				assert(type(req.stdin) == "string" and string.sub(req.stdin, 1, 4) == "<svg", "stdin must be SVG")
				state_box.last_svg = req.stdin
				if req.program == "magick" then
					if cfg.fail_magick then
						return { exit_code = 1, stdout = "", stderr = "mock fail", timed_out = false }
					end
					local ws, hs = string.match(req.stdin, 'width="(%d+)" height="(%d+)"')
					local w, h = tonumber(ws), tonumber(hs)
					assert(w and h, "missing svg dimensions")
					return { exit_code = 0, stdout = "", stdout_bytes = buffer.create(w * h * 4), stderr = "", timed_out = false }
				elseif req.program == "rsvg-convert" then
					if cfg.fail_rsvg then
						return { exit_code = 1, stdout = "", stderr = "mock fail", timed_out = false }
					end
					return { exit_code = 0, stdout = "", stdout_bytes = fake_png, stderr = "", timed_out = false }
				end
				error("unexpected program: " .. tostring(req.program))
			end,
		},
	}

	entry_env.strata = strata_stub
	render_env.strata = strata_stub
	return state_box
end

local function find_node(node: any, kind: string): any
	if type(node) ~= "table" then return nil end
	if node.node == kind then return node.opts end
	if node.children then
		for _, ch in node.children do
			local hit = find_node(ch, kind)
			if hit then return hit end
		end
	end
	return nil
end

local function find_node_by_key(node: any, key: string): any
	if type(node) ~= "table" then return nil end
	if node.props and node.props.key == key then return node.props end
	if node.opts and node.opts.key == key then return node.opts end
	if node.children then
		for _, ch in node.children do
			local hit = find_node_by_key(ch, key)
			if hit then return hit end
		end
	end
	return nil
end

local function find_text_containing(node: any, needle: string): any
	if type(node) ~= "table" then return nil end
	if node.node == "text" and type(node.text) == "string" and string.find(node.text, needle, 1, true) then
		return node
	end
	if node.children then
		for _, ch in node.children do
			local hit = find_text_containing(ch, needle)
			if hit then return hit end
		end
	end
	return nil
end

local function find_button(node: any, label: string): any
	if type(node) ~= "table" then return nil end
	if node.node == "button" and node.opts and node.opts.label == label then return node.opts end
	if node.children then
		for _, ch in node.children do
			local hit = find_button(ch, label)
			if hit then return hit end
		end
	end
	return nil
end

local panel_ctx = {
	viewport = { width = 900, height = 700, scale = 1, reduce_motion = false, is_light = false, unit_system = "metric" },
	config = {},
	wrap = false,
}

local function open_ctx()
	return {
		file = entry_env.strata.file.info(),
		config = {
			board_theme = "kicad_dark",
			default_side = "both",
			show_zones = true,
			show_silkscreen = true,
			show_labels = true,
			show_fab = false,
		},
		viewport = panel_ctx.viewport,
	}
end

local tests = {}

function tests.can_preview_checks_header()
	local box = install_strata({})
	local info = entry_env.strata.file.info()
	assert(plugin.can_preview(info) == true)
	box.text = "\xEF\xBB\xBF  \n\t(kicad_pcb (version 20240108))"
	assert(plugin.can_preview(info) == true)
	box.text = "hello world"
	assert(plugin.can_preview(info) == false)
end

function tests.parses_board_geometry_and_mixed_kicad_versions()
	install_strata({})
	local state = plugin.open(open_ctx())
	assert(state ~= nil)
	local b = state.board
	local st = b.stats
	assert(math.abs(b.width_mm - 50) < 0.01 and math.abs(b.height_mm - 40) < 0.01)
	assert(math.abs(b.thickness_mm - 1.6) < 0.01)
	assert(b.title == "Synthetic Sensor Demo" and b.rev == "A")
	assert(st.copper_layer_count == 2)
	assert(st.footprint_count == 3 and st.smd_count == 2 and st.tht_count == 1)
	assert(st.front_fp_count == 2 and st.back_fp_count == 1)
	assert(st.pad_count == 7 and st.track_count == 2 and st.arc_track_count == 1)
	assert(st.via_count == 1 and st.zone_count == 2 and st.edge_cut_count == 4 and st.net_count == 3)
	assert(b.nets_by_name["GND"] ~= nil and b.nets_by_name["+3V3"] ~= nil and b.nets_by_name["SDA"] ~= nil)
end

function tests.rgba_viewport_caches_and_invalidates_cleanly()
	local box = install_strata({})
	local state = plugin.open(open_ctx())
	assert(state.raster_mode == "magick" and state.cached_rgba ~= nil)
	assert(buffer.len(state.cached_rgba.bytes) == state.cached_rgba.width * state.cached_rgba.height * 4)
	assert(box.process_calls == 1)
	assert(string.find(box.last_svg, 'fill-rule="evenodd"', 1, true) ~= nil)
	assert(string.find(box.last_svg, "DEMO REV A", 1, true) ~= nil)

	local res = plugin.render(state, panel_ctx)
	assert(find_button(res.node, "Flip") == nil, "Flip button must be removed")
	local vp = find_node(res.node, "image_viewport")
	assert(vp ~= nil and vp.key == "pcb-viewport" and vp.rgba ~= nil)
	local hint = find_text_containing(res.node, "Ctrl+Scroll zoom")
	assert(hint ~= nil and hint.opts ~= nil and hint.opts.wrap == true and hint.opts.min_width == 0)
	local lower_hint = string.lower(hint.text)
	assert(string.find(lower_hint, "pan", 1, true) == nil and string.find(lower_hint, "flip", 1, true) == nil)
	assert(box.process_calls == 1, "unchanged render must reuse cached RGBA")

	-- flip_side action is removed and must not change side
	plugin.on_action(state, "flip_side", nil)
	assert(state.side == "both")

	plugin.on_action(state, "set_side", "back")
	assert(state.side == "back")
	plugin.render(state, panel_ctx)
	assert(box.process_calls == 2)

	plugin.on_action(state, "set_side", "front")
	assert(state.side == "front")
	plugin.render(state, panel_ctx)
	assert(box.process_calls == 3)

	plugin.on_action(state, "toggle_layer", "zones")
	plugin.render(state, panel_ctx)
	assert(box.process_calls == 4)

	plugin.on_action(state, "select_net", "GND")
	local net_res = plugin.render(state, panel_ctx)
	assert(box.process_calls == 5)
	assert(string.find(box.last_svg, "Net: GND", 1, true) ~= nil)
	local net_detail = find_text_containing(net_res.node, "GND ·")
	assert(net_detail ~= nil and net_detail.opts ~= nil and net_detail.opts.wrap == true and net_detail.opts.min_width == 0)

	plugin.on_config_change(state, { board_theme = "green_pcb", default_side = "both", show_zones = true, show_silkscreen = true, show_labels = true, show_fab = true })
	plugin.render(state, panel_ctx)
	assert(box.process_calls == 6)

	-- Viewport mode must not intercept single-letter or zoom keys
	assert(plugin.on_key(state, { key = "f", ctrl = false, alt = false, shift = false, super_key = false }) == false)
	assert(plugin.on_key(state, { key = "z", ctrl = false, alt = false, shift = false, super_key = false }) == false)
	assert(plugin.on_key(state, { key = "+", ctrl = false, alt = false, shift = false, super_key = false }) == false)
end

function tests.rsvg_png_and_canvas_fallbacks_work()
	install_strata({ fail_magick = true, fail_rsvg = false })
	local rsvg_state = plugin.open(open_ctx())
	assert(rsvg_state.raster_mode == "rsvg" and rsvg_state.cached_png ~= nil)
	local rsvg_vp = find_node(plugin.render(rsvg_state, panel_ctx).node, "image_viewport")
	assert(rsvg_vp ~= nil and rsvg_vp.png_bytes ~= nil)

	install_strata({ fail_magick = true, fail_rsvg = true })
	local fb = plugin.open(open_ctx())
	assert(fb.raster_mode == "canvas" and fb.cached_rgba == nil and fb.cached_png == nil)
	local fb_res = plugin.render(fb, panel_ctx)
	local cv = find_node(fb_res.node, "canvas")
	assert(cv ~= nil and #cv.ops > 10)
	local fb_hint = find_text_containing(fb_res.node, "Scroll zoom")
	assert(fb_hint ~= nil and fb_hint.opts ~= nil and fb_hint.opts.wrap == true and fb_hint.opts.min_width == 0)
	local lower_fb_hint = string.lower(fb_hint.text)
	assert(string.find(lower_fb_hint, "pan", 1, true) == nil and string.find(lower_fb_hint, "flip", 1, true) == nil)
	local seen_text = false
	for _, op in cv.ops do
		if op.op == "text" then
			seen_text = true
		else
			assert(not seen_text, "vector op appeared after text op")
		end
	end

	-- Cumulative drag pan + cancel + wheel direction + clamping
	plugin.on_action(fb, "canvas_wheel", { dy = 1 })
	assert(fb.zoom > 1.0)
	plugin.on_action(fb, "canvas_wheel", { dy = -1 })
	assert(math.abs(fb.zoom - 1.0) < 0.01)

	plugin.on_action(fb, "canvas_drag", { phase = "down", dx = 0, dy = 0, cancelled = false })
	for i = 1, 5 do
		plugin.on_action(fb, "canvas_drag", { phase = "move", dx = i * 10, dy = -i * 4, cancelled = false })
	end
	plugin.on_action(fb, "canvas_drag", { phase = "up", dx = 50, dy = -20, cancelled = false })
	assert(math.abs(fb.pan_x - 50) < 0.01 and math.abs(fb.pan_y + 20) < 0.01)

	plugin.on_action(fb, "canvas_drag", { phase = "down", dx = 0, dy = 0, cancelled = false })
	plugin.on_action(fb, "canvas_drag", { phase = "move", dx = 80, dy = 80, cancelled = false })
	plugin.on_action(fb, "canvas_drag", { phase = "up", dx = 80, dy = 80, cancelled = true })
	assert(math.abs(fb.pan_x - 50) < 0.01 and math.abs(fb.pan_y + 20) < 0.01)

	plugin.on_action(fb, "canvas_drag", { phase = "down", dx = 0, dy = 0, cancelled = false })
	plugin.on_action(fb, "canvas_drag", { phase = "move", dx = 99999, dy = -99999, cancelled = false })
	plugin.on_action(fb, "canvas_drag", { phase = "up", dx = 99999, dy = -99999, cancelled = false })
	assert(fb.pan_x < 1000 and fb.pan_y > -1000)

	plugin.on_action(fb, "zoom_fit", nil)
	assert(fb.zoom == 1.0 and fb.pan_x == 0 and fb.pan_y == 0)
	assert(plugin.on_key(fb, { key = "+", ctrl = false, alt = false, shift = false, super_key = false }) == true)
	assert(plugin.on_key(fb, { key = "f", ctrl = false, alt = false, shift = false, super_key = false }) == false)
	plugin.on_action(fb, "set_tab", "bom")
	assert(plugin.on_key(fb, { key = "+", ctrl = false, alt = false, shift = false, super_key = false }) == false)
	plugin.on_action(fb, "set_tab", "board")
end

function tests.tabs_find_and_clipboard_exports()
	local box = install_strata({})
	local state = plugin.open(open_ctx())

	local fs = plugin.on_find(state, "SDA")
	assert(fs ~= nil and fs.total == 2 and fs.current == 1)
	local fs2 = plugin.on_find_step(state, true)
	assert(fs2 ~= nil and fs2.current == 2)
	plugin.on_find_end(state)

	plugin.on_action(state, "set_tab", "bom")
	assert(plugin.render(state, panel_ctx).node ~= nil)
	plugin.on_action(state, "copy_bom", nil)
	assert(string.find(box.clipboard, "Reference,Value,Footprint", 1, true) ~= nil)
	plugin.on_action(state, "toggle_bom_group", true)
	assert(plugin.render(state, panel_ctx).node ~= nil)
	plugin.on_action(state, "copy_bom", nil)
	assert(string.find(box.clipboard, "Qty,Value,Footprint,References", 1, true) ~= nil)

	plugin.on_action(state, "set_tab", "nets")
	assert(plugin.render(state, panel_ctx).node ~= nil)
	plugin.on_action(state, "copy_nets", nil)
	assert(string.find(box.clipboard, "Net,Pads,Tracks,Vias,Zones,Total", 1, true) ~= nil)

	plugin.on_action(state, "highlight_net", "SDA")
	assert(state.tab == "board" and state.selected_net == "SDA")

	plugin.on_action(state, "set_tab", "info")
	assert(plugin.render(state, panel_ctx).node ~= nil)
end

for name, test in tests do
	test()
	print("ok", name)
end

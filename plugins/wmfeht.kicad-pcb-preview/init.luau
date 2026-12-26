--!strict

local kicad = require("./kicad")
local renderer = require("./render")

type TabMode = "board" | "bom" | "nets" | "info"
type ViewSide = renderer.ViewSide

type RasterMode = "auto" | "magick" | "rsvg" | "canvas"

type PcbState = {
	file_name: string,
	file_size: number,
	truncated: boolean,
	board: kicad.BoardModel,
	theme: string,
	tab: TabMode,
	side: ViewSide,
	zoom: number,
	pan_x: number,
	pan_y: number,
	canvas_w: number,
	canvas_h: number,
	drag_start_pan_x: number?,
	drag_start_pan_y: number?,
	show_f_cu: boolean,
	show_b_cu: boolean,
	show_zones: boolean,
	show_silkscreen: boolean,
	show_labels: boolean,
	show_fab: boolean,
	selected_net: string,
	bom_grouped: boolean,
	find_query: string?,
	find_matches: { number },
	find_index: number,
	cached_rgba: RgbaImageData?,
	cached_png: buffer?,
	raster_dirty: boolean,
	raster_mode: RasterMode,
}

local MAX_READ_BYTES = 4 * 1024 * 1024

local M = {}

local function cfg_string(cfg: JsonObject, key: string, default: string): string
	local v = cfg[key]
	if type(v) == "string" and #v > 0 then
		return v
	end
	return default
end

local function cfg_bool(cfg: JsonObject, key: string, default: boolean): boolean
	local v = cfg[key]
	if type(v) == "boolean" then
		return v
	end
	return default
end

local function parse_side(raw: string): ViewSide
	if raw == "front" or raw == "back" or raw == "both" then
		return raw
	end
	return "both"
end

local function extract_string_payload(payload: JsonValue?): string?
	if type(payload) == "string" then
		return payload
	end
	if type(payload) == "table" then
		local v = (payload :: { [string]: any }).value
		if type(v) == "string" then
			return v
		end
	end
	return nil
end

local function extract_bool_payload(payload: JsonValue?): boolean?
	if type(payload) == "boolean" then
		return payload
	end
	if type(payload) == "table" then
		local v = (payload :: { [string]: any }).checked
		if type(v) == "boolean" then
			return v
		end
		local v2 = (payload :: { [string]: any }).value
		if type(v2) == "boolean" then
			return v2
		end
	end
	return nil
end

local function csv_escape(s: string): string
	if string.find(s, '[,"\r\n]') then
		return '"' .. string.gsub(s, '"', '""') .. '"'
	end
	return s
end

local function pad_right(s: string, width: number): string
	local len = #s
	if len >= width then
		return s
	end
	return s .. string.rep(" ", width - len)
end

local function matches_query(fp: kicad.Footprint, lower_q: string): boolean
	if string.find(string.lower(fp.reference), lower_q, 1, true) then
		return true
	end
	if string.find(string.lower(fp.value), lower_q, 1, true) then
		return true
	end
	if string.find(string.lower(fp.name), lower_q, 1, true) then
		return true
	end
	for _, p in fp.pads do
		if p.net and string.find(string.lower(p.net), lower_q, 1, true) then
			return true
		end
	end
	return false
end

local function refresh_find(state: PcbState): FindStatus
	local q = state.find_query
	state.find_matches = {}
	state.find_index = 0
	if not q or #q == 0 then
		return { total = 0 }
	end
	local lower_q = string.lower(q)
	for i, fp in state.board.footprints do
		if matches_query(fp, lower_q) then
			table.insert(state.find_matches, i)
		end
	end
	if #state.find_matches > 0 then
		state.find_index = 1
		return { current = 1, total = #state.find_matches }
	end
	return { total = 0 }
end

local function build_bom_csv(board: kicad.BoardModel, grouped: boolean): string
	if grouped then
		type GroupEntry = { key: string, value: string, name: string, refs: { string } }
		local groups: { [string]: GroupEntry } = {}
		local order: { string } = {}
		for _, fp in board.footprints do
			local key = fp.value .. "\0" .. fp.name
			local g = groups[key]
			if not g then
				g = { key = key, value = fp.value, name = fp.name, refs = {} }
				groups[key] = g
				table.insert(order, key)
			end
			table.insert(g.refs, fp.reference)
		end
		table.sort(order, function(a: string, b: string): boolean
			local ga = groups[a]
			local gb = groups[b]
			if #ga.refs ~= #gb.refs then
				return #ga.refs > #gb.refs
			end
			return ga.value < gb.value
		end)
		local lines: { string } = { "Qty,Value,Footprint,References" }
		for _, key in order do
			local g = groups[key]
			table.insert(lines, string.format(
				"%d,%s,%s,%s",
				#g.refs,
				csv_escape(g.value),
				csv_escape(g.name),
				csv_escape(table.concat(g.refs, " "))
			))
		end
		return table.concat(lines, "\n")
	end

	local lines: { string } = { "Reference,Value,Footprint,Side,Pads,X_mm,Y_mm,Rotation_deg" }
	for _, fp in board.footprints do
		local side = if fp.layer == "B.Cu" then "Back" else "Front"
		table.insert(lines, string.format(
			"%s,%s,%s,%s,%d,%.3f,%.3f,%.1f",
			csv_escape(fp.reference),
			csv_escape(fp.value),
			csv_escape(fp.name),
			side,
			#fp.pads,
			fp.x,
			fp.y,
			fp.angle
		))
	end
	return table.concat(lines, "\n")
end

local function build_bom_table(state: PcbState): (string, number)
	local board = state.board
	local query = state.find_query
	local lower_q = if query and #query > 0 then string.lower(query) else nil

	if state.bom_grouped then
		type GroupEntry = { value: string, name: string, refs: { string } }
		local groups: { [string]: GroupEntry } = {}
		local order: { string } = {}
		for _, fp in board.footprints do
			if lower_q and not matches_query(fp, lower_q) then
				continue
			end
			local key = fp.value .. "\0" .. fp.name
			local g = groups[key]
			if not g then
				g = { value = fp.value, name = fp.name, refs = {} }
				groups[key] = g
				table.insert(order, key)
			end
			table.insert(g.refs, fp.reference)
		end
		table.sort(order, function(a: string, b: string): boolean
			local ga = groups[a]
			local gb = groups[b]
			if #ga.refs ~= #gb.refs then
				return #ga.refs > #gb.refs
			end
			return ga.value < gb.value
		end)
		if #order == 0 then
			return "(no matching footprints)", 0
		end
		local w_qty, w_val, w_fp = 3, 5, 9
		for _, k in order do
			local g = groups[k]
			w_val = math.min(28, math.max(w_val, #g.value))
			w_fp = math.min(30, math.max(w_fp, #g.name))
		end
		local lines: { string } = {
			pad_right("QTY", w_qty) .. " | " .. pad_right("VALUE", w_val) .. " | " .. pad_right("FOOTPRINT", w_fp) .. " | REFERENCES",
			string.rep("-", w_qty) .. "-+-" .. string.rep("-", w_val) .. "-+-" .. string.rep("-", w_fp) .. "-+-" .. string.rep("-", 16),
		}
		for _, k in order do
			local g = groups[k]
			local v_txt = if #g.value > 28 then string.sub(g.value, 1, 27) .. "…" else g.value
			local f_txt = if #g.name > 30 then string.sub(g.name, 1, 29) .. "…" else g.name
			table.insert(lines, string.format(
				"%s | %s | %s | %s",
				pad_right(tostring(#g.refs), w_qty),
				pad_right(v_txt, w_val),
				pad_right(f_txt, w_fp),
				table.concat(g.refs, ", ")
			))
		end
		return table.concat(lines, "\n"), #order
	end

	local filtered: { kicad.Footprint } = {}
	for _, fp in board.footprints do
		if not lower_q or matches_query(fp, lower_q) then
			table.insert(filtered, fp)
		end
	end
	if #filtered == 0 then
		return "(no matching footprints)", 0
	end

	local w_ref, w_val, w_fp = 3, 5, 9
	for _, fp in filtered do
		w_ref = math.min(12, math.max(w_ref, #fp.reference))
		w_val = math.min(22, math.max(w_val, #fp.value))
		w_fp = math.min(26, math.max(w_fp, #fp.name))
	end

	local lines: { string } = {
		pad_right("REF", w_ref) .. " | " .. pad_right("VALUE", w_val) .. " | " .. pad_right("FOOTPRINT", w_fp) .. " | SIDE  | PADS | POSITION (mm)",
		string.rep("-", w_ref) .. "-+-" .. string.rep("-", w_val) .. "-+-" .. string.rep("-", w_fp) .. "-+-------+------+---------------",
	}
	for _, fp in filtered do
		local side = if fp.layer == "B.Cu" then "Back " else "Front"
		local v_txt = if #fp.value > 22 then string.sub(fp.value, 1, 21) .. "…" else fp.value
		local f_txt = if #fp.name > 26 then string.sub(fp.name, 1, 25) .. "…" else fp.name
		table.insert(lines, string.format(
			"%s | %s | %s | %s | %4d | %.2f, %.2f",
			pad_right(fp.reference, w_ref),
			pad_right(v_txt, w_val),
			pad_right(f_txt, w_fp),
			side,
			#fp.pads,
			fp.x,
			fp.y
		))
	end
	return table.concat(lines, "\n"), #filtered
end

local function count_unique_bom(board: kicad.BoardModel): number
	local seen: { [string]: boolean } = {}
	local n = 0
	for _, fp in board.footprints do
		local key = fp.value .. "\0" .. fp.name
		if not seen[key] then
			seen[key] = true
			n += 1
		end
	end
	return n
end

function M.can_preview(_file: PreviewFileInfo): boolean
	local ok, header = pcall(strata.file.read_bytes, 0, 128)
	if not ok or not header or buffer.len(header) == 0 then
		return false
	end
	local s = buffer.readstring(header, 0, buffer.len(header))
	-- Strip optional UTF-8 BOM and leading whitespace.
	if #s >= 3 and string.byte(s, 1) == 0xEF and string.byte(s, 2) == 0xBB and string.byte(s, 3) == 0xBF then
		s = string.sub(s, 4)
	end
	s = string.gsub(s, "^%s+", "")
	return string.sub(s, 1, 10) == "(kicad_pcb"
end

local function clamp_pan(state: PcbState)
	local pad_px = 28
	local avail_w = math.max(40, state.canvas_w - pad_px * 2)
	local avail_h = math.max(40, state.canvas_h - pad_px * 2)
	local base_scale = math.min(avail_w / state.board.width_mm, avail_h / state.board.height_mm)
	local board_w_px = state.board.width_mm * base_scale * state.zoom
	local board_h_px = state.board.height_mm * base_scale * state.zoom
	local max_x = math.max(0, (board_w_px + state.canvas_w) * 0.5 - 64)
	local max_y = math.max(0, (board_h_px + state.canvas_h) * 0.5 - 64)
	if state.pan_x < -max_x then
		state.pan_x = -max_x
	elseif state.pan_x > max_x then
		state.pan_x = max_x
	end
	if state.pan_y < -max_y then
		state.pan_y = -max_y
	elseif state.pan_y > max_y then
		state.pan_y = max_y
	end
end

local function apply_zoom(state: PcbState, factor: number)
	local old_zoom = state.zoom
	local new_zoom = math.max(0.5, math.min(12.0, old_zoom * factor))
	if old_zoom > 0 then
		local ratio = new_zoom / old_zoom
		state.pan_x = state.pan_x * ratio
		state.pan_y = state.pan_y * ratio
	end
	state.zoom = new_zoom
	clamp_pan(state)
end

local function reset_view(state: PcbState)
	state.zoom = 1.0
	state.pan_x = 0
	state.pan_y = 0
	state.drag_start_pan_x = nil
	state.drag_start_pan_y = nil
end

local function rasterize_board(state: PcbState)
	state.cached_rgba = nil
	state.cached_png = nil

	local rendered = renderer.render_svg(state.board, {
		target_max_dim = 1280,
		theme = state.theme,
		side = state.side,
		show_f_cu = state.show_f_cu,
		show_b_cu = state.show_b_cu,
		show_zones = state.show_zones,
		show_silkscreen = state.show_silkscreen,
		show_labels = state.show_labels,
		show_fab = state.show_fab,
		selected_net = state.selected_net,
		find_matches = state.find_matches,
		find_index = state.find_index,
	})
	local expected_bytes = rendered.width * rendered.height * 4

	if state.raster_mode == "auto" or state.raster_mode == "magick" then
		local ok, out = pcall(strata.process.run, {
			program = "magick",
			args = { "rsvg:-", "-depth", "8", "rgba:-" },
			stdin = rendered.svg,
			binary = true,
			timeout_ms = 4000,
		})
		if ok and out and out.exit_code == 0 and not out.timed_out and out.stdout_bytes and buffer.len(out.stdout_bytes) == expected_bytes then
			state.cached_rgba = {
				width = rendered.width,
				height = rendered.height,
				bytes = out.stdout_bytes,
			}
			state.raster_mode = "magick"
			state.raster_dirty = false
			return
		end
	end

	if state.raster_mode == "auto" or state.raster_mode == "rsvg" then
		local ok, out = pcall(strata.process.run, {
			program = "rsvg-convert",
			args = { "-f", "png" },
			stdin = rendered.svg,
			binary = true,
			timeout_ms = 4000,
		})
		if ok and out and out.exit_code == 0 and not out.timed_out and out.stdout_bytes and buffer.len(out.stdout_bytes) >= 8 then
			state.cached_png = out.stdout_bytes
			state.raster_mode = "rsvg"
			state.raster_dirty = false
			return
		end
	end

	state.raster_mode = "canvas"
	state.raster_dirty = false
end

function M.open(ctx: PreviewCtx): PcbState?
	local ok, text = pcall(strata.file.read_text, MAX_READ_BYTES)
	if not ok or type(text) ~= "string" or #text == 0 then
		return nil
	end
	local board = kicad.parse(text)
	if not board then
		return nil
	end

	local state: PcbState = {
		file_name = ctx.file.name,
		file_size = ctx.file.size,
		truncated = ctx.file.size > MAX_READ_BYTES,
		board = board,
		theme = cfg_string(ctx.config, "board_theme", "kicad_dark"),
		tab = "board",
		side = parse_side(cfg_string(ctx.config, "default_side", "both")),
		zoom = 1.0,
		pan_x = 0,
		pan_y = 0,
		canvas_w = math.max(280, math.floor(ctx.viewport.width - 24)),
		canvas_h = math.max(240, math.floor(ctx.viewport.height - 148)),
		drag_start_pan_x = nil,
		drag_start_pan_y = nil,
		show_f_cu = true,
		show_b_cu = true,
		show_zones = cfg_bool(ctx.config, "show_zones", true),
		show_silkscreen = cfg_bool(ctx.config, "show_silkscreen", true),
		show_labels = cfg_bool(ctx.config, "show_labels", true),
		show_fab = cfg_bool(ctx.config, "show_fab", false),
		selected_net = "",
		bom_grouped = false,
		find_query = nil,
		find_matches = {},
		find_index = 0,
		cached_rgba = nil,
		cached_png = nil,
		raster_dirty = true,
		raster_mode = "auto",
	}
	rasterize_board(state)
	return state
end

local function build_toolbar(state: PcbState): ViewNode
	local items: { ViewNode } = {
		ui.segmented({
			value = state.tab,
			options = {
				{ value = "board", label = "Board" },
				{ value = "bom", label = "BOM" },
				{ value = "nets", label = "Nets" },
				{ value = "info", label = "Info" },
			},
			on_change = "set_tab",
		}),
		ui.spacer(1),
	}

	if state.tab == "board" then
		table.insert(items, ui.segmented({
			value = state.side,
			options = {
				{ value = "both", label = "Both" },
				{ value = "front", label = "Front" },
				{ value = "back", label = "Back" },
			},
			on_change = "set_side",
		}))
		table.insert(items, ui.button({
			label = "Flip",
			tooltip = "Flip between Front and Back copper views",
			on_press = "flip_side",
		}))
		if state.cached_rgba == nil and state.cached_png == nil then
			table.insert(items, ui.button({ label = "-", variant = "ghost", on_press = "zoom_out" }))
			table.insert(items, ui.button({
				label = string.format("%d%%", math.floor(state.zoom * 100 + 0.5)),
				variant = "ghost",
				tooltip = "Reset zoom and pan (0)",
				on_press = "zoom_fit",
			}))
			table.insert(items, ui.button({ label = "+", variant = "ghost", on_press = "zoom_in" }))
		end
	elseif state.tab == "bom" then
		table.insert(items, ui.toggle({
			checked = state.bom_grouped,
			label = "Grouped",
			on_change = "toggle_bom_group",
		}))
		table.insert(items, ui.button({
			label = "Copy CSV",
			on_press = "copy_bom",
		}))
	elseif state.tab == "nets" then
		table.insert(items, ui.button({
			label = "Copy Nets",
			on_press = "copy_nets",
		}))
	end

	return ui.row({
		gap = 8,
		padding = { v = 6, h = 10 },
		align = "center",
		bg = "surface_muted",
		border_color = "border_muted",
		border_width = 1,
		radius = 6,
	}, items)
end

local function build_board_tab(state: PcbState, panel_ctx: PanelCtx): { ViewNode }
	local board = state.board
	local net_options: { ChoiceOption } = {
		{ value = "", label = "All nets" },
	}
	for _, ns in board.nets do
		table.insert(net_options, {
			value = ns.name,
			label = string.format("%s (%d)", ns.name, ns.total),
		})
	end

	local filter_bar = ui.row({
		gap = 6,
		padding = { v = 2, h = 2 },
		align = "center",
		wrap = true,
	}, {
		ui.button({
			label = "F.Cu",
			variant = "pill",
			active = state.show_f_cu,
			on_press = { handler = "toggle_layer", payload = "f_cu" },
		}),
		ui.button({
			label = "B.Cu",
			variant = "pill",
			active = state.show_b_cu,
			on_press = { handler = "toggle_layer", payload = "b_cu" },
		}),
		ui.button({
			label = "Zones",
			variant = "pill",
			active = state.show_zones,
			on_press = { handler = "toggle_layer", payload = "zones" },
		}),
		ui.button({
			label = "Silk",
			variant = "pill",
			active = state.show_silkscreen,
			on_press = { handler = "toggle_layer", payload = "silk" },
		}),
		ui.button({
			label = "Fab",
			variant = "pill",
			active = state.show_fab,
			on_press = { handler = "toggle_layer", payload = "fab" },
		}),
		ui.button({
			label = "Labels",
			variant = "pill",
			active = state.show_labels,
			on_press = { handler = "toggle_layer", payload = "labels" },
		}),
		ui.spacer(1),
		ui.dropdown({
			value = state.selected_net,
			options = net_options,
			placeholder = "Highlight net",
			on_change = "select_net",
		}),
	})

	local nodes: { ViewNode } = { filter_bar }

	if state.find_query and #state.find_query > 0 then
		local match_msg = if #state.find_matches > 0
			then (function(): string
				local fp = board.footprints[state.find_matches[state.find_index]]
				local ref = if fp then fp.reference else "?"
				return string.format("Match %d / %d · %s", state.find_index, #state.find_matches, ref)
			end)()
			else "No matching footprints"
		table.insert(nodes, ui.row({
			gap = 8,
			padding = { v = 4, h = 10 },
			align = "center",
			bg = "surface",
			border_color = "border_muted",
			border_width = 1,
			radius = 6,
		}, {
			ui.badge("Find", { tone = "accent" }),
			ui.text(match_msg, { color = "text_muted", monospace = true }),
		}))
	end

	if state.raster_dirty and state.raster_mode ~= "canvas" then
		rasterize_board(state)
	end

	local hint_text: string
	if state.cached_rgba ~= nil or state.cached_png ~= nil then
		local side_label = if state.side == "front"
			then "Front"
			elseif state.side == "back" then "Back (mirrored)"
			else "Both sides"
		local vp_node: ViewNode
		if state.cached_rgba ~= nil then
			vp_node = ui.image_viewport({
				key = "pcb-viewport",
				rgba = state.cached_rgba,
				fit = "contain",
				flex = 1,
				caption = string.format("%.1f × %.1f mm · %s", board.width_mm, board.height_mm, side_label),
			})
		else
			vp_node = ui.image_viewport({
				key = "pcb-viewport",
				png_bytes = state.cached_png,
				fit = "contain",
				flex = 1,
				caption = string.format("%.1f × %.1f mm · %s", board.width_mm, board.height_mm, side_label),
			})
		end
		table.insert(nodes, ui.col({
			flex = 1,
			radius = 8,
			clip = true,
			border_color = "border_muted",
			border_width = 1,
		}, { vp_node }))
		hint_text = "Ctrl+Scroll zoom · Drag to pan when zoomed"
	else
		local canvas_w = math.max(280, math.floor(panel_ctx.viewport.width - 24))
		local canvas_h = math.max(240, math.floor(panel_ctx.viewport.height - 148))
		state.canvas_w = canvas_w
		state.canvas_h = canvas_h
		clamp_pan(state)
		local rendered = renderer.render(board, {
			width = canvas_w,
			height = canvas_h,
			theme = state.theme,
			side = state.side,
			zoom = state.zoom,
			pan_x = state.pan_x,
			pan_y = state.pan_y,
			show_f_cu = state.show_f_cu,
			show_b_cu = state.show_b_cu,
			show_zones = state.show_zones,
			show_silkscreen = state.show_silkscreen,
			show_labels = state.show_labels,
			show_fab = state.show_fab,
			selected_net = state.selected_net,
			find_matches = state.find_matches,
			find_index = state.find_index,
		})

		table.insert(nodes, ui.canvas({
			key = "pcb-canvas",
			width = rendered.width,
			height = rendered.height,
			ops = rendered.ops,
			radius = 8,
			border_color = "border_muted",
			border_width = 1,
			on_wheel = "canvas_wheel",
			on_drag = "canvas_drag",
			on_double_press = "zoom_fit",
		}))
		hint_text = "Scroll zoom · Drag pan · F flip · 0 fit"
	end

	local st = board.stats
	local footer_right: ViewNode
	if #state.selected_net > 0 then
		local ns = board.nets_by_name[state.selected_net]
		local detail = if ns
			then string.format("%s · %d pads, %d tracks, %d vias, %d zones", ns.name, ns.pads, ns.tracks, ns.vias, ns.zones)
			else state.selected_net
		footer_right = ui.text(detail, { color = "accent", monospace = true })
	else
		footer_right = ui.text(hint_text, { color = "text_muted" })
	end

	table.insert(nodes, ui.row({ gap = 6, align = "center", padding = { v = 2, h = 2 } }, {
		ui.badge(string.format("%.1f × %.1f mm", board.width_mm, board.height_mm), { tone = "accent" }),
		ui.badge(string.format("%dL · %.2f mm", st.copper_layer_count, board.thickness_mm), { tone = "muted" }),
		ui.badge(string.format("%d parts", st.footprint_count), { tone = "muted" }),
		ui.badge(string.format("%d nets", st.net_count), { tone = "muted" }),
		ui.spacer(1),
		footer_right,
	}))

	return nodes
end

local function build_bom_tab(state: PcbState): { ViewNode }
	local st = state.board.stats
	local unique = count_unique_bom(state.board)
	local table_text, shown_count = build_bom_table(state)

	return {
		ui.row({ gap = 6, align = "center", padding = { v = 2, h = 2 } }, {
			ui.badge(string.format("%d total", st.footprint_count), { tone = "accent" }),
			ui.badge(string.format("%d unique", unique), { tone = "muted" }),
			ui.badge(string.format("%d SMD", st.smd_count), { tone = "muted" }),
			ui.badge(string.format("%d THT", st.tht_count), { tone = "muted" }),
			ui.badge(string.format("F:%d / B:%d", st.front_fp_count, st.back_fp_count), { tone = "muted" }),
			ui.spacer(1),
			ui.text(string.format("%d row(s)", shown_count), { color = "text_muted", monospace = true }),
		}),
		ui.scroll({ axis = "both", flex = 1 }, {
			ui.code_block(table_text, {
				language = "text",
				wrap = false,
			}),
		}),
	}
end

local function build_nets_tab(state: PcbState): { ViewNode }
	local lower_q = if state.find_query and #state.find_query > 0 then string.lower(state.find_query) else nil
	local rows: { ViewNode } = {}
	local cap = 150
	for _, ns in state.board.nets do
		if lower_q and not string.find(string.lower(ns.name), lower_q, 1, true) then
			continue
		end
		if #rows >= cap then
			break
		end
		local active = (state.selected_net == ns.name)
		table.insert(rows, ui.row({
			gap = 8,
			padding = { v = 6, h = 10 },
			align = "center",
			bg = "surface",
			border_color = if active then "accent" else "border_muted",
			border_width = 1,
			radius = 6,
		}, {
			ui.text(ns.name, { color = if active then "accent" else "text_base", monospace = true, font_weight = "semibold" }),
			ui.spacer(1),
			ui.badge(string.format("%dP", ns.pads), { tone = "muted" }),
			ui.badge(string.format("%dT", ns.tracks), { tone = "muted" }),
			ui.badge(string.format("%dV", ns.vias), { tone = "muted" }),
			ui.badge(string.format("%dZ", ns.zones), { tone = "muted" }),
			ui.button({
				label = if active then "Shown" else "Highlight",
				variant = "pill",
				active = active,
				on_press = { handler = "highlight_net", payload = ns.name },
			}),
		}))
	end
	if #rows == 0 then
		table.insert(rows, ui.text("No matching nets found.", { color = "text_muted", padding = 12 }))
	end
	return {
		ui.scroll({ axis = "vertical", flex = 1 }, {
			ui.col({ gap = 6, padding = { v = 2, h = 2 } }, rows),
		}),
	}
end

local function build_info_tab(state: PcbState): { ViewNode }
	local b = state.board
	local st = b.stats
	local items: { ViewNode } = {
		ui.section_header("Board Geometry"),
		ui.info_row("DIMENSIONS", string.format("%.2f × %.2f mm", b.width_mm, b.height_mm), { monospace = true, copyable = true }),
		ui.info_row("THICKNESS", string.format("%.2f mm", b.thickness_mm), { monospace = true }),
		ui.info_row("COPPER LAYERS", tostring(st.copper_layer_count), { monospace = true }),
		ui.info_row("OUTLINE", if b.has_edge_cuts then string.format("%d Edge.Cuts segments", st.edge_cut_count) else "Inferred from features"),
		ui.separator({}),
		ui.section_header("File & Generator"),
		ui.info_row("FILE", state.file_name, { copyable = true }),
		ui.info_row("SIZE", string.format("%d B", state.file_size), { monospace = true }),
		ui.info_row("GENERATOR", (b.generator or "Unknown") .. (if b.generator_version then " " .. b.generator_version else "")),
		ui.info_row("FORMAT VERSION", b.version or "Unknown", { monospace = true }),
		ui.info_row("PAPER", b.paper or "Unspecified"),
	}
	if b.title and #b.title > 0 then
		table.insert(items, ui.info_row("TITLE", b.title))
	end
	if b.rev and #b.rev > 0 then
		table.insert(items, ui.info_row("REVISION", b.rev, { monospace = true }))
	end
	if b.date and #b.date > 0 then
		table.insert(items, ui.info_row("DATE", b.date, { monospace = true }))
	end
	if b.company and #b.company > 0 then
		table.insert(items, ui.info_row("COMPANY", b.company))
	end

	table.insert(items, ui.separator({}))
	table.insert(items, ui.section_header("Component & Routing Summary"))
	table.insert(items, ui.info_row("FOOTPRINTS", string.format("%d (%d SMD · %d THT)", st.footprint_count, st.smd_count, st.tht_count), { monospace = true }))
	table.insert(items, ui.info_row("PLACEMENT", string.format("%d Front · %d Back", st.front_fp_count, st.back_fp_count), { monospace = true }))
	table.insert(items, ui.info_row("PADS", tostring(st.pad_count), { monospace = true }))
	table.insert(items, ui.info_row("TRACKS", string.format("%d segments · %d arcs", st.track_count, st.arc_track_count), { monospace = true }))
	table.insert(items, ui.info_row("VIAS / DRILLS", string.format("%d vias · %d total holes", st.via_count, st.drill_count), { monospace = true }))
	table.insert(items, ui.info_row("ZONES / NETS", string.format("%d zones · %d nets", st.zone_count, st.net_count), { monospace = true }))

	table.insert(items, ui.separator({}))
	table.insert(items, ui.section_header("Layer Stackup", { subtitle = string.format("%d declared layers", #b.layers) }))
	for _, l in b.layers do
		local val = l.kind .. (if l.user_name then " (" .. l.user_name .. ")" else "")
		table.insert(items, ui.info_row(string.format("%2d  %s", l.id, l.name), val, { monospace = true }))
	end

	return {
		ui.scroll({ axis = "vertical", flex = 1 }, {
			ui.col({ gap = 6, padding = 10 }, items),
		}),
	}
end

function M.render(state: PcbState, panel_ctx: PanelCtx): PanelResult
	local children: { ViewNode } = { build_toolbar(state) }

	if state.truncated then
		table.insert(children, ui.row({
			gap = 8,
			padding = { v = 4, h = 10 },
			align = "center",
			bg = "surface",
			border_color = "warning",
			border_width = 1,
			radius = 6,
		}, {
			ui.badge("Truncated", { tone = "warning" }),
			ui.text("File exceeds 4 MiB preview read limit; showing parsed portion.", { color = "text_muted" }),
		}))
	end

	local body_nodes = if state.tab == "board"
		then build_board_tab(state, panel_ctx)
		elseif state.tab == "bom" then build_bom_tab(state)
		elseif state.tab == "nets" then build_nets_tab(state)
		else build_info_tab(state)

	for _, node in body_nodes do
		table.insert(children, node)
	end

	local st = state.board.stats
	return {
		node = ui.col({ flex = 1, gap = 8 }, children),
		header_details = {
			string.format("%.1f × %.1f mm", state.board.width_mm, state.board.height_mm),
			string.format("%dL", st.copper_layer_count),
			string.format("%d parts", st.footprint_count),
		},
		searchable = true,
	}
end

function M.on_action(state: PcbState, action_id: string, payload: JsonValue?)
	if action_id == "set_tab" then
		local t = extract_string_payload(payload)
		if t == "board" or t == "bom" or t == "nets" or t == "info" then
			state.tab = t
		end
	elseif action_id == "set_side" then
		local s = extract_string_payload(payload)
		if (s == "both" or s == "front" or s == "back") and s ~= state.side then
			state.side = s
			state.raster_dirty = true
		end
	elseif action_id == "flip_side" then
		if state.side == "back" then
			state.side = "front"
		else
			state.side = "back"
		end
		state.raster_dirty = true
	elseif action_id == "toggle_layer" then
		local which = extract_string_payload(payload)
		if which == "f_cu" then
			state.show_f_cu = not state.show_f_cu
			state.raster_dirty = true
		elseif which == "b_cu" then
			state.show_b_cu = not state.show_b_cu
			state.raster_dirty = true
		elseif which == "zones" then
			state.show_zones = not state.show_zones
			state.raster_dirty = true
		elseif which == "silk" then
			state.show_silkscreen = not state.show_silkscreen
			state.raster_dirty = true
		elseif which == "fab" then
			state.show_fab = not state.show_fab
			state.raster_dirty = true
		elseif which == "labels" then
			state.show_labels = not state.show_labels
			state.raster_dirty = true
		end
	elseif action_id == "select_net" then
		local n = extract_string_payload(payload) or ""
		if n ~= state.selected_net then
			state.selected_net = n
			state.raster_dirty = true
		end
	elseif action_id == "highlight_net" then
		local n = extract_string_payload(payload)
		if n and #n > 0 then
			if state.selected_net == n then
				state.selected_net = ""
			else
				state.selected_net = n
			end
			state.raster_dirty = true
			state.tab = "board"
		end
	elseif action_id == "zoom_in" then
		apply_zoom(state, 1.25)
	elseif action_id == "zoom_out" then
		apply_zoom(state, 1 / 1.25)
	elseif action_id == "zoom_fit" then
		reset_view(state)
	elseif action_id == "canvas_wheel" then
		if type(payload) == "table" then
			local dy = (payload :: { [string]: any }).dy
			if type(dy) == "number" and dy ~= 0 then
				local steps = math.max(-4, math.min(4, dy))
				apply_zoom(state, 1.15 ^ steps)
			end
		end
	elseif action_id == "canvas_drag" then
		if type(payload) == "table" then
			local tbl = payload :: { [string]: any }
			local phase = tbl.phase
			local cancelled = tbl.cancelled == true
			if phase == "down" then
				state.drag_start_pan_x = state.pan_x
				state.drag_start_pan_y = state.pan_y
			end
			local start_x = if state.drag_start_pan_x ~= nil then state.drag_start_pan_x else state.pan_x
			local start_y = if state.drag_start_pan_y ~= nil then state.drag_start_pan_y else state.pan_y
			if cancelled then
				state.pan_x = start_x
				state.pan_y = start_y
			else
				local dx = tbl.dx
				local dy = tbl.dy
				if type(dx) == "number" and type(dy) == "number" then
					state.pan_x = start_x + dx
					state.pan_y = start_y + dy
					clamp_pan(state)
				end
			end
			if phase == "up" or cancelled then
				state.drag_start_pan_x = nil
				state.drag_start_pan_y = nil
			end
		end
	elseif action_id == "toggle_bom_group" then
		local b = extract_bool_payload(payload)
		if b ~= nil then
			state.bom_grouped = b
		else
			state.bom_grouped = not state.bom_grouped
		end
	elseif action_id == "copy_bom" then
		pcall(strata.clipboard.copy, build_bom_csv(state.board, state.bom_grouped))
	elseif action_id == "copy_nets" then
		local lines: { string } = { "Net,Pads,Tracks,Vias,Zones,Total" }
		for _, ns in state.board.nets do
			table.insert(lines, string.format("%s,%d,%d,%d,%d,%d", csv_escape(ns.name), ns.pads, ns.tracks, ns.vias, ns.zones, ns.total))
		end
		pcall(strata.clipboard.copy, table.concat(lines, "\n"))
	end
end

function M.on_key(state: PcbState, key: KeyEvent): boolean?
	if key.ctrl or key.alt or key.super_key then
		return false
	end
	-- Let Strata's native ImageView handle zoom/pan keys when image_viewport is active.
	if state.cached_rgba ~= nil or state.cached_png ~= nil then
		return false
	end
	local k = key.key
	if k == "+" or k == "=" then
		apply_zoom(state, 1.25)
		return true
	elseif k == "-" then
		apply_zoom(state, 1 / 1.25)
		return true
	elseif k == "0" then
		reset_view(state)
		return true
	end
	return false
end

function M.on_find(state: PcbState, query: string): FindStatus?
	state.find_query = query
	state.raster_dirty = true
	return refresh_find(state)
end

function M.on_find_step(state: PcbState, forward: boolean): FindStatus?
	local total = #state.find_matches
	if total == 0 then
		return { total = 0 }
	end
	if forward then
		state.find_index = (state.find_index % total) + 1
	else
		state.find_index = if state.find_index <= 1 then total else state.find_index - 1
	end
	state.raster_dirty = true
	return { current = state.find_index, total = total }
end

function M.on_find_end(state: PcbState)
	state.find_query = nil
	state.find_matches = {}
	state.find_index = 0
	state.raster_dirty = true
end

function M.on_config_change(state: PcbState, config: JsonObject)
	state.theme = cfg_string(config, "board_theme", state.theme)
	state.side = parse_side(cfg_string(config, "default_side", state.side))
	state.show_zones = cfg_bool(config, "show_zones", state.show_zones)
	state.show_silkscreen = cfg_bool(config, "show_silkscreen", state.show_silkscreen)
	state.show_labels = cfg_bool(config, "show_labels", state.show_labels)
	state.show_fab = cfg_bool(config, "show_fab", state.show_fab)
	state.raster_dirty = true
end

return M

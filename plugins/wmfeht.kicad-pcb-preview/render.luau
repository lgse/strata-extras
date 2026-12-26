--!strict

-- 2D vector ui.canvas renderer for KiCad PCB models.
-- Emits ALL vector ops first and ALL text ops LAST so Strata/Rune merges the
-- entire board into a single GPU VectorBatch.

local kicad = require("./kicad")

export type ViewSide = "both" | "front" | "back"

export type RenderOptions = {
	width: number,
	height: number,
	theme: string,
	side: ViewSide,
	zoom: number,
	pan_x: number,
	pan_y: number,
	show_f_cu: boolean,
	show_b_cu: boolean,
	show_zones: boolean,
	show_silkscreen: boolean,
	show_labels: boolean,
	show_fab: boolean,
	selected_net: string,
	find_matches: { number },
	find_index: number,
}

export type RenderResult = {
	ops: { CanvasOp },
	scale: number,
	width: number,
	height: number,
}

type Palette = {
	bg: string,
	substrate: string,
	grid: string,
	f_cu: string,
	b_cu: string,
	in_cu: string,
	f_zone_fill: string,
	f_zone_stroke: string,
	b_zone_fill: string,
	b_zone_stroke: string,
	keepout_fill: string,
	keepout_stroke: string,
	f_silk: string,
	b_silk: string,
	edge_cuts: string,
	pad_f: string,
	pad_b: string,
	pad_tht: string,
	drill: string,
	via: string,
	fab: string,
	crtyd: string,
	label: string,
	highlight: string,
	search_active: string,
	search_other: string,
	dim_cu: string,
	hud_text: string,
}

local PALETTES: { [string]: Palette } = {
	kicad_dark = {
		bg = "#14161b",
		substrate = "#1a1f24",
		grid = "#262d36",
		f_cu = "#c83434",
		b_cu = "#4d7fc4",
		in_cu = "#c2c24a",
		f_zone_fill = "#c8343424",
		f_zone_stroke = "#c8343470",
		b_zone_fill = "#4d7fc426",
		b_zone_stroke = "#4d7fc470",
		keepout_fill = "#d977061e",
		keepout_stroke = "#d9770688",
		f_silk = "#e2e8f0",
		b_silk = "#e879a8",
		edge_cuts = "#facc15",
		pad_f = "#df4a4a",
		pad_b = "#6495dc",
		pad_tht = "#d4a64a",
		drill = "#111318",
		via = "#cbd5e1",
		fab = "#94a3b888",
		crtyd = "#c084fc66",
		label = "#f8fafc",
		highlight = "#00e5ff",
		search_active = "#fbbf24",
		search_other = "#38bdf8",
		dim_cu = "#47556966",
		hud_text = "#94a3b8",
	},
	green_pcb = {
		bg = "#0f1512",
		substrate = "#14422a",
		grid = "#1d5839",
		f_cu = "#3ba562",
		b_cu = "#247647",
		in_cu = "#6abf84",
		f_zone_fill = "#2d8f5333",
		f_zone_stroke = "#52c97e88",
		b_zone_fill = "#1e6e4033",
		b_zone_stroke = "#3aa86b77",
		keepout_fill = "#f59e0b22",
		keepout_stroke = "#f59e0b99",
		f_silk = "#f1f5f0",
		b_silk = "#cbe3d2",
		edge_cuts = "#e2e8d8",
		pad_f = "#d4b254",
		pad_b = "#b8963e",
		pad_tht = "#e5c66b",
		drill = "#0d120f",
		via = "#d6be76",
		fab = "#a7c4b077",
		crtyd = "#94d2b455",
		label = "#ffffff",
		highlight = "#00f0ff",
		search_active = "#fde047",
		search_other = "#38bdf8",
		dim_cu = "#2d6a4f55",
		hud_text = "#a3c4b0",
	},
	black_pcb = {
		bg = "#0d0e11",
		substrate = "#17181c",
		grid = "#262830",
		f_cu = "#3e424c",
		b_cu = "#2b2f38",
		in_cu = "#555b66",
		f_zone_fill = "#4a4f5c30",
		f_zone_stroke = "#6c738277",
		b_zone_fill = "#32364030",
		b_zone_stroke = "#52586670",
		keepout_fill = "#f59e0b20",
		keepout_stroke = "#f59e0b88",
		f_silk = "#f4f4f5",
		b_silk = "#a1a1aa",
		edge_cuts = "#d4d4d8",
		pad_f = "#d9b85c",
		pad_b = "#b59643",
		pad_tht = "#e6ca73",
		drill = "#090a0d",
		via = "#d8be73",
		fab = "#a1a1aa66",
		crtyd = "#94a3b855",
		label = "#fafafa",
		highlight = "#00e5ff",
		search_active = "#facc15",
		search_other = "#38bdf8",
		dim_cu = "#3f3f4655",
		hud_text = "#a1a1aa",
	},
	blue_pcb = {
		bg = "#0d131c",
		substrate = "#143563",
		grid = "#1d4982",
		f_cu = "#3673bd",
		b_cu = "#23528f",
		in_cu = "#609be0",
		f_zone_fill = "#2d6bb533",
		f_zone_stroke = "#5c9ce688",
		b_zone_fill = "#1c4a8233",
		b_zone_stroke = "#4785cc77",
		keepout_fill = "#f59e0b22",
		keepout_stroke = "#f59e0b99",
		f_silk = "#f0f7ff",
		b_silk = "#bfd8f5",
		edge_cuts = "#dbeafe",
		pad_f = "#d7dee8",
		pad_b = "#b7c2d0",
		pad_tht = "#e2e8f0",
		drill = "#0b1017",
		via = "#cbd5e1",
		fab = "#9ec0e677",
		crtyd = "#93c5fd55",
		label = "#ffffff",
		highlight = "#00f5d4",
		search_active = "#fde047",
		search_other = "#fb923c",
		dim_cu = "#335c8a55",
		hud_text = "#9ec0e6",
	},
	purple_pcb = {
		bg = "#130f1a",
		substrate = "#3a1f5d",
		grid = "#4f2c7c",
		f_cu = "#6c3da8",
		b_cu = "#512985",
		in_cu = "#9466cc",
		f_zone_fill = "#63379c33",
		f_zone_stroke = "#9a6bd488",
		b_zone_fill = "#49247833",
		b_zone_stroke = "#8052ba77",
		keepout_fill = "#f59e0b22",
		keepout_stroke = "#f59e0b99",
		f_silk = "#f8f5fc",
		b_silk = "#d6c5eb",
		edge_cuts = "#e9d5ff",
		pad_f = "#e5b84b",
		pad_b = "#c99b34",
		pad_tht = "#f3cf6a",
		drill = "#0f0c14",
		via = "#e3c062",
		fab = "#c4b5fd66",
		crtyd = "#d8b4fe55",
		label = "#ffffff",
		highlight = "#00f0ff",
		search_active = "#fde047",
		search_other = "#38bdf8",
		dim_cu = "#4c356e55",
		hud_text = "#c4b5fd",
	},
	red_pcb = {
		bg = "#170e10",
		substrate = "#6e1a22",
		grid = "#8c242e",
		f_cu = "#b83540",
		b_cu = "#8c222b",
		in_cu = "#d95d68",
		f_zone_fill = "#a82e3833",
		f_zone_stroke = "#e0606b88",
		b_zone_fill = "#7d1f2733",
		b_zone_stroke = "#c74c5777",
		keepout_fill = "#f59e0b22",
		keepout_stroke = "#f59e0b99",
		f_silk = "#fff5f5",
		b_silk = "#f5cdd0",
		edge_cuts = "#fee2e2",
		pad_f = "#d9b95b",
		pad_b = "#bf9d42",
		pad_tht = "#e8cb72",
		drill = "#120a0c",
		via = "#d9bf6f",
		fab = "#fca5a566",
		crtyd = "#fda4af55",
		label = "#ffffff",
		highlight = "#00f0ff",
		search_active = "#fde047",
		search_other = "#38bdf8",
		dim_cu = "#6b313655",
		hud_text = "#fca5a5",
	},
}

local M = {}

local function is_finite(v: number): boolean
	return v == v and math.abs(v) < 1e7
end

local function make_poly_points(
	pts: { number },
	board_cx: number,
	board_cy: number,
	cx_screen: number,
	cy_screen: number,
	scale: number,
	mirror_x: boolean
): { CanvasPoint }
	local out: { CanvasPoint } = {}
	local x_sign = if mirror_x then -scale else scale
	for i = 1, #pts - 1, 2 do
		local sx = cx_screen + (pts[i] - board_cx) * x_sign
		local sy = cy_screen + (pts[i + 1] - board_cy) * scale
		if is_finite(sx) and is_finite(sy) then
			table.insert(out, { x = sx, y = sy })
		end
	end
	return out
end

local function choose_scale_bar_mm(scale: number, target_px: number?): number
	local tgt = target_px or 68
	local min_px = tgt * 0.48
	local max_px = tgt * 1.9
	local steps = { 0.5, 1, 2, 5, 10, 20, 50, 100 }
	local best = 10
	local best_diff = math.huge
	for _, mm in steps do
		local px = mm * scale
		if px >= min_px and px <= max_px then
			local diff = math.abs(px - tgt)
			if diff < best_diff then
				best_diff = diff
				best = mm
			end
		end
	end
	if best_diff == math.huge then
		if 0.5 * scale > max_px then
			return 0.5
		end
		return 100
	end
	return best
end

local function rotated_rect_points(
	cx: number,
	cy: number,
	hw: number,
	hh: number,
	deg: number
): { CanvasPoint }
	local rad = math.rad(deg)
	local c = math.cos(rad)
	local s = math.sin(rad)
	-- KiCad CCW in Y-down: (x*c + y*s, -x*s + y*c)
	return {
		{ x = cx + (-hw * c + -hh * s), y = cy + (hw * s + -hh * c) },
		{ x = cx + (hw * c + -hh * s), y = cy + (-hw * s + -hh * c) },
		{ x = cx + (hw * c + hh * s), y = cy + (-hw * s + hh * c) },
		{ x = cx + (-hw * c + hh * s), y = cy + (hw * s + hh * c) },
	}
end

local function emit_pad(
	ops: { CanvasOp },
	p: kicad.Pad,
	sx: number,
	sy: number,
	scale: number,
	mirror_x: boolean,
	color: string,
	drill_color: string,
	draw_drill: boolean
)
	local pw = p.w * scale
	local ph = p.h * scale
	if not (is_finite(sx) and is_finite(sy) and is_finite(pw) and is_finite(ph)) then
		return
	end
	if pw < 0.8 then
		pw = 0.8
	end
	if ph < 0.8 then
		ph = 0.8
	end

	if p.shape == "circle" then
		local r = math.max(0.6, math.max(pw, ph) * 0.5)
		table.insert(ops, ui.draw.circle({ cx = sx, cy = sy, radius = r, fill = color }))
	else
		local raw_ang = p.angle % 360
		if raw_ang < 0 then
			raw_ang += 360
		end
		local eff_ang = if mirror_x then (180 - raw_ang) % 360 else raw_ang
		if eff_ang < 0 then
			eff_ang += 360
		end

		local rad = 0
		if p.shape == "oval" then
			rad = math.min(pw, ph) * 0.5
		elseif p.shape == "roundrect" then
			rad = math.min(pw, ph) * math.max(0.05, math.min(0.5, p.roundrect_rratio))
		end

		local near_0 = math.abs(eff_ang) < 1 or math.abs(eff_ang - 360) < 1 or math.abs(eff_ang - 180) < 1
		local near_90 = math.abs(eff_ang - 90) < 1 or math.abs(eff_ang - 270) < 1

		if near_0 then
			table.insert(ops, ui.draw.rect({
				x = sx - pw * 0.5,
				y = sy - ph * 0.5,
				width = pw,
				height = ph,
				radius = rad,
				fill = color,
			}))
		elseif near_90 then
			table.insert(ops, ui.draw.rect({
				x = sx - ph * 0.5,
				y = sy - pw * 0.5,
				width = ph,
				height = pw,
				radius = rad,
				fill = color,
			}))
		else
			local pts = rotated_rect_points(sx, sy, pw * 0.5, ph * 0.5, eff_ang)
			table.insert(ops, ui.draw.polygon({ points = pts, fill = color }))
		end
	end

	if draw_drill and p.drill_w > 0 then
		local dr_w = p.drill_w * scale
		local dr_h = p.drill_h * scale
		if dr_w >= 1.2 or dr_h >= 1.2 then
			if math.abs(dr_w - dr_h) < 0.25 then
				table.insert(ops, ui.draw.circle({
					cx = sx,
					cy = sy,
					radius = math.max(0.6, dr_w * 0.5),
					fill = drill_color,
				}))
			else
				table.insert(ops, ui.draw.rect({
					x = sx - dr_w * 0.5,
					y = sy - dr_h * 0.5,
					width = dr_w,
					height = dr_h,
					radius = math.min(dr_w, dr_h) * 0.5,
					fill = drill_color,
				}))
			end
		end
	end
end

local function emit_graphic(
	ops: { CanvasOp },
	g: kicad.Graphic,
	board_cx: number,
	board_cy: number,
	cx_screen: number,
	cy_screen: number,
	scale: number,
	mirror_x: boolean,
	color: string,
	min_stroke: number
)
	local x_sign = if mirror_x then -scale else scale
	if g.kind == "line" then
		local x1 = cx_screen + (g.x1 - board_cx) * x_sign
		local y1 = cy_screen + (g.y1 - board_cy) * scale
		local x2 = cx_screen + (g.x2 - board_cx) * x_sign
		local y2 = cy_screen + (g.y2 - board_cy) * scale
		if is_finite(x1) and is_finite(y1) and is_finite(x2) and is_finite(y2) then
			table.insert(ops, ui.draw.line({
				x1 = x1,
				y1 = y1,
				x2 = x2,
				y2 = y2,
				stroke = color,
				stroke_width = math.max(min_stroke, g.width * scale),
			}))
		end
	elseif g.kind == "circle" then
		local cx = cx_screen + (g.cx - board_cx) * x_sign
		local cy = cy_screen + (g.cy - board_cy) * scale
		local r = g.radius * scale
		if is_finite(cx) and is_finite(cy) and is_finite(r) and r > 0.3 then
			if g.filled then
				table.insert(ops, ui.draw.circle({
					cx = cx,
					cy = cy,
					radius = r,
					fill = color,
				}))
			else
				table.insert(ops, ui.draw.circle({
					cx = cx,
					cy = cy,
					radius = r,
					stroke = color,
					stroke_width = math.max(min_stroke, g.width * scale),
				}))
			end
		end
	elseif g.kind == "arc" then
		if g.is_line then
			local x1 = cx_screen + (g.x1 - board_cx) * x_sign
			local y1 = cy_screen + (g.y1 - board_cy) * scale
			local x2 = cx_screen + (g.x2 - board_cx) * x_sign
			local y2 = cy_screen + (g.y2 - board_cy) * scale
			if is_finite(x1) and is_finite(y1) and is_finite(x2) and is_finite(y2) then
				table.insert(ops, ui.draw.line({
					x1 = x1,
					y1 = y1,
					x2 = x2,
					y2 = y2,
					stroke = color,
					stroke_width = math.max(min_stroke, g.width * scale),
				}))
			end
		else
			local cx = cx_screen + (g.cx - board_cx) * x_sign
			local cy = cy_screen + (g.cy - board_cy) * scale
			local r = g.radius * scale
			if is_finite(cx) and is_finite(cy) and is_finite(r) and r > 0.3 then
				local sa = g.start_angle
				local ea = g.end_angle
				if mirror_x then
					sa = math.pi - g.start_angle
					ea = math.pi - g.end_angle
				end
				table.insert(ops, ui.draw.arc({
					cx = cx,
					cy = cy,
					radius = r,
					start_angle = sa,
					end_angle = ea,
					stroke = color,
					stroke_width = math.max(min_stroke, g.width * scale),
				}))
			end
		end
	elseif g.kind == "poly" then
		local pts = make_poly_points(g.pts, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x)
		if #pts >= 3 then
			if g.filled then
				table.insert(ops, ui.draw.polygon({
					points = pts,
					fill = color,
				}))
			else
				table.insert(ops, ui.draw.polyline({
					points = pts,
					stroke = color,
					stroke_width = math.max(min_stroke, g.width * scale),
					closed = g.closed,
				}))
			end
		end
	end
end

local function emit_track_arc(
	ops: { CanvasOp },
	ta: kicad.TrackArc,
	board_cx: number,
	board_cy: number,
	cx_screen: number,
	cy_screen: number,
	scale: number,
	mirror_x: boolean,
	color: string
)
	local x_sign = if mirror_x then -scale else scale
	local sw = math.max(1.0, ta.width * scale)
	if ta.is_line then
		table.insert(ops, ui.draw.line({
			x1 = cx_screen + (ta.x1 - board_cx) * x_sign,
			y1 = cy_screen + (ta.y1 - board_cy) * scale,
			x2 = cx_screen + (ta.x2 - board_cx) * x_sign,
			y2 = cy_screen + (ta.y2 - board_cy) * scale,
			stroke = color,
			stroke_width = sw,
		}))
	else
		local cx = cx_screen + (ta.cx - board_cx) * x_sign
		local cy = cy_screen + (ta.cy - board_cy) * scale
		local r = ta.radius * scale
		if is_finite(cx) and is_finite(cy) and is_finite(r) and r > 0.3 then
			local sa = ta.start_angle
			local ea = ta.end_angle
			if mirror_x then
				sa = math.pi - ta.start_angle
				ea = math.pi - ta.end_angle
			end
			table.insert(ops, ui.draw.arc({
				cx = cx,
				cy = cy,
				radius = r,
				start_angle = sa,
				end_angle = ea,
				stroke = color,
				stroke_width = sw,
			}))
		end
	end
end

local function zone_has_layer(z: kicad.Zone, layer_name: string): boolean
	for _, l in z.layers do
		if l == layer_name or l == "*.Cu" or l == "F&B.Cu" then
			return true
		end
	end
	return false
end

local function emit_zones_for_layer(
	ops: { CanvasOp },
	board: kicad.BoardModel,
	layer_name: string,
	board_cx: number,
	board_cy: number,
	cx_screen: number,
	cy_screen: number,
	scale: number,
	mirror_x: boolean,
	fill_color: string,
	stroke_color: string,
	keepout_fill: string,
	keepout_stroke: string,
	selected_net: string?
)
	for _, z in board.zones do
		if not zone_has_layer(z, layer_name) then
			continue
		end
		if selected_net and z.net ~= selected_net then
			continue
		end
		local fcol = if z.is_keepout then keepout_fill else fill_color
		local scol = if z.is_keepout then keepout_stroke else stroke_color

		if #z.outline >= 6 and (not selected_net or #z.filled_polygons == 0) then
			local opts = make_poly_points(z.outline, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x)
			if #opts >= 3 then
				if #opts <= 32 then
					table.insert(ops, ui.draw.polygon({
						points = opts,
						fill = fcol,
						stroke = scol,
						stroke_width = if z.is_keepout then 1.0 else 0.8,
					}))
				else
					table.insert(ops, ui.draw.polyline({
						points = opts,
						stroke = scol,
						stroke_width = if z.is_keepout then 1.0 else 0.8,
						closed = true,
					}))
				end
			end
		end

		for _, fp in z.filled_polygons do
			if fp.layer == layer_name and #fp.pts >= 6 then
				local fpts = make_poly_points(fp.pts, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x)
				if #fpts >= 3 then
					table.insert(ops, ui.draw.polyline({
						points = fpts,
						stroke = scol,
						stroke_width = if selected_net then 0.8 else 0.9,
						closed = true,
					}))
				end
			end
		end
	end
end

function M.render(board: kicad.BoardModel, opts: RenderOptions): RenderResult
	local w = math.max(120, math.floor(opts.width))
	local h = math.max(120, math.floor(opts.height))
	local pal = PALETTES[opts.theme] or PALETTES["kicad_dark"]

	local bb = board.board_bbox
	local board_cx = (bb.min_x + bb.max_x) * 0.5
	local board_cy = (bb.min_y + bb.max_y) * 0.5
	local pad_px = 28
	local avail_w = math.max(40, w - pad_px * 2)
	local avail_h = math.max(40, h - pad_px * 2)
	local base_scale = math.min(avail_w / board.width_mm, avail_h / board.height_mm)
	local scale = base_scale * math.max(0.25, math.min(20.0, opts.zoom))
	local cx_screen = w * 0.5 + opts.pan_x
	local cy_screen = h * 0.5 + opts.pan_y
	local mirror_x = (opts.side == "back")
	local x_sign = if mirror_x then -scale else scale

	local has_net_filter = #opts.selected_net > 0
	local sel_net = opts.selected_net

	local ops: { CanvasOp } = {}
	-- Defer all text ops until the very end for single-batch GPU vector rendering.
	local text_ops: { CanvasOp } = {}

	-- 1. Canvas background.
	table.insert(ops, ui.draw.rect({
		x = 0,
		y = 0,
		width = w,
		height = h,
		fill = pal.bg,
	}))

	-- 2. Board substrate fill & subtle 10 mm grid.
	local sub_x = cx_screen - (board.width_mm * 0.5) * scale
	local sub_y = cy_screen - (board.height_mm * 0.5) * scale
	local sub_w = board.width_mm * scale
	local sub_h = board.height_mm * scale
	table.insert(ops, ui.draw.rect({
		x = sub_x,
		y = sub_y,
		width = sub_w,
		height = sub_h,
		radius = 3,
		fill = pal.substrate,
	}))

	local grid_step_mm = 10
	if grid_step_mm * scale >= 22 then
		local start_gx = math.ceil(bb.min_x / grid_step_mm) * grid_step_mm
		local gx = start_gx
		while gx < bb.max_x do
			local sx = cx_screen + (gx - board_cx) * x_sign
			table.insert(ops, ui.draw.line({
				x1 = sx,
				y1 = sub_y,
				x2 = sx,
				y2 = sub_y + sub_h,
				stroke = pal.grid,
				stroke_width = 0.75,
			}))
			gx += grid_step_mm
		end
		local start_gy = math.ceil(bb.min_y / grid_step_mm) * grid_step_mm
		local gy = start_gy
		while gy < bb.max_y do
			local sy = cy_screen + (gy - board_cy) * scale
			table.insert(ops, ui.draw.line({
				x1 = sub_x,
				y1 = sy,
				x2 = sub_x + sub_w,
				y2 = sy,
				stroke = pal.grid,
				stroke_width = 0.75,
			}))
			gy += grid_step_mm
		end
	end

	-- 3. Copper layer order.
	local draw_f = opts.show_f_cu and (opts.side ~= "back")
	local draw_b = opts.show_b_cu and (opts.side ~= "front")
	local cu_order: { string } = {}
	if opts.side == "back" then
		if opts.show_f_cu and opts.side == "back" then
			-- Only back copper requested in single-side back view.
		end
		if draw_b then
			table.insert(cu_order, "B.Cu")
		end
	else
		if draw_b then
			table.insert(cu_order, "B.Cu")
		end
		if draw_f then
			table.insert(cu_order, "F.Cu")
		end
	end

	-- 4. Zones, tracks, and SMD pads per copper layer.
	for _, layer_name in cu_order do
		local is_front = (layer_name == "F.Cu")
		local cu_col = if is_front then pal.f_cu else pal.b_cu
		local pad_col = if is_front then pal.pad_f else pal.pad_b
		local z_fill = if is_front then pal.f_zone_fill else pal.b_zone_fill
		local z_stroke = if is_front then pal.f_zone_stroke else pal.b_zone_stroke

		if has_net_filter then
			cu_col = pal.dim_cu
			pad_col = pal.dim_cu
			z_stroke = pal.dim_cu
		end

		if opts.show_zones and not has_net_filter then
			emit_zones_for_layer(
				ops,
				board,
				layer_name,
				board_cx,
				board_cy,
				cx_screen,
				cy_screen,
				scale,
				mirror_x,
				z_fill,
				z_stroke,
				pal.keepout_fill,
				pal.keepout_stroke,
				nil
			)
		end

		for _, seg in board.tracks do
			if seg.layer == layer_name then
				if has_net_filter and seg.net == sel_net then
					continue -- drawn crisp in highlight pass
				end
				table.insert(ops, ui.draw.line({
					x1 = cx_screen + (seg.x1 - board_cx) * x_sign,
					y1 = cy_screen + (seg.y1 - board_cy) * scale,
					x2 = cx_screen + (seg.x2 - board_cx) * x_sign,
					y2 = cy_screen + (seg.y2 - board_cy) * scale,
					stroke = cu_col,
					stroke_width = math.max(1.0, seg.width * scale),
				}))
			end
		end

		for _, ta in board.track_arcs do
			if ta.layer == layer_name then
				if has_net_filter and ta.net == sel_net then
					continue
				end
				emit_track_arc(ops, ta, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x, cu_col)
			end
		end

		for _, fp in board.footprints do
			for _, p in fp.pads do
				if not p.is_tht and not p.is_npth then
					local on_layer = if is_front then p.has_f_cu else p.has_b_cu
					if on_layer then
						if has_net_filter and p.net == sel_net then
							continue
						end
						local px = cx_screen + (p.x - board_cx) * x_sign
						local py = cy_screen + (p.y - board_cy) * scale
						emit_pad(ops, p, px, py, scale, mirror_x, pad_col, pal.drill, false)
					end
				end
			end
		end
	end

	-- 5. Through-hole pads & vias.
	for _, fp in board.footprints do
		for _, p in fp.pads do
			if p.is_tht or p.is_npth then
				if has_net_filter and p.net == sel_net then
					continue
				end
				local px = cx_screen + (p.x - board_cx) * x_sign
				local py = cy_screen + (p.y - board_cy) * scale
				local col = if p.is_npth then pal.drill elseif has_net_filter then pal.dim_cu else pal.pad_tht
				emit_pad(ops, p, px, py, scale, mirror_x, col, pal.drill, not p.is_npth)
			end
		end
	end

	for _, v in board.vias do
		if has_net_filter and v.net == sel_net then
			continue
		end
		local vx = cx_screen + (v.x - board_cx) * x_sign
		local vy = cy_screen + (v.y - board_cy) * scale
		local vr = math.max(1.2, v.size * scale * 0.5)
		local dr = math.max(0.5, v.drill * scale * 0.5)
		local vcol = if has_net_filter then pal.dim_cu else pal.via
		table.insert(ops, ui.draw.circle({ cx = vx, cy = vy, radius = vr, fill = vcol }))
		if dr >= 0.7 then
			table.insert(ops, ui.draw.circle({ cx = vx, cy = vy, radius = dr, fill = pal.drill }))
		end
	end

	-- 6. Fab & Courtyard graphics.
	if opts.show_fab then
		local want_f_fab = (opts.side ~= "back")
		local want_b_fab = (opts.side ~= "front")
		for _, fp in board.footprints do
			for _, g in fp.graphics do
				local l = g.layer
				local is_f = (l == "F.Fab" or l == "F.CrtYd")
				local is_b = (l == "B.Fab" or l == "B.CrtYd")
				if (is_f and want_f_fab) or (is_b and want_b_fab) then
					local col = if string.find(l, "CrtYd", 1, true) then pal.crtyd else pal.fab
					emit_graphic(ops, g, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x, col, 0.7)
				end
			end
		end
		for _, g in board.board_graphics do
			local l = g.layer
			local is_f = (l == "F.Fab" or l == "F.CrtYd")
			local is_b = (l == "B.Fab" or l == "B.CrtYd")
			if (is_f and want_f_fab) or (is_b and want_b_fab) then
				local col = if string.find(l, "CrtYd", 1, true) then pal.crtyd else pal.fab
				emit_graphic(ops, g, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x, col, 0.7)
			end
		end
	end

	-- 7. Silkscreen graphics.
	if opts.show_silkscreen then
		local want_f_silk = (opts.side ~= "back")
		local want_b_silk = (opts.side ~= "front")
		for _, fp in board.footprints do
			for _, g in fp.graphics do
				if g.layer == "F.SilkS" and want_f_silk then
					emit_graphic(ops, g, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x, pal.f_silk, 0.85)
				elseif g.layer == "B.SilkS" and want_b_silk then
					emit_graphic(ops, g, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x, pal.b_silk, 0.85)
				end
			end
		end
		for _, g in board.board_graphics do
			if g.layer == "F.SilkS" and want_f_silk then
				emit_graphic(ops, g, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x, pal.f_silk, 0.85)
			elseif g.layer == "B.SilkS" and want_b_silk then
				emit_graphic(ops, g, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x, pal.b_silk, 0.85)
			end
		end
	end

	-- 8. Edge.Cuts board outline.
	for _, g in board.edge_cuts do
		emit_graphic(ops, g, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x, pal.edge_cuts, 1.6)
	end

	-- 9. Net highlight pass (crisp cyan overlay on top of dimmed copper).
	if has_net_filter then
		if opts.show_zones then
			for _, layer_name in cu_order do
				emit_zones_for_layer(
					ops,
					board,
					layer_name,
					board_cx,
					board_cy,
					cx_screen,
					cy_screen,
					scale,
					mirror_x,
					"#00e5ff28",
					pal.highlight,
					pal.keepout_fill,
					pal.keepout_stroke,
					sel_net
				)
			end
		end
		for _, seg in board.tracks do
			if seg.net == sel_net and ((seg.layer == "F.Cu" and opts.show_f_cu) or (seg.layer == "B.Cu" and opts.show_b_cu)) then
				table.insert(ops, ui.draw.line({
					x1 = cx_screen + (seg.x1 - board_cx) * x_sign,
					y1 = cy_screen + (seg.y1 - board_cy) * scale,
					x2 = cx_screen + (seg.x2 - board_cx) * x_sign,
					y2 = cy_screen + (seg.y2 - board_cy) * scale,
					stroke = pal.highlight,
					stroke_width = math.max(1.5, seg.width * scale * 1.15),
				}))
			end
		end
		for _, ta in board.track_arcs do
			if ta.net == sel_net and ((ta.layer == "F.Cu" and opts.show_f_cu) or (ta.layer == "B.Cu" and opts.show_b_cu)) then
				emit_track_arc(ops, ta, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x, pal.highlight)
			end
		end
		for _, fp in board.footprints do
			for _, p in fp.pads do
				if p.net == sel_net then
					local px = cx_screen + (p.x - board_cx) * x_sign
					local py = cy_screen + (p.y - board_cy) * scale
					emit_pad(ops, p, px, py, scale, mirror_x, pal.highlight, pal.drill, p.is_tht)
				end
			end
		end
		for _, v in board.vias do
			if v.net == sel_net then
				local vx = cx_screen + (v.x - board_cx) * x_sign
				local vy = cy_screen + (v.y - board_cy) * scale
				local vr = math.max(1.8, v.size * scale * 0.55)
				local dr = math.max(0.6, v.drill * scale * 0.5)
				table.insert(ops, ui.draw.circle({ cx = vx, cy = vy, radius = vr, fill = pal.highlight }))
				if dr >= 0.7 then
					table.insert(ops, ui.draw.circle({ cx = vx, cy = vy, radius = dr, fill = pal.drill }))
				end
			end
		end
	end

	-- 10. Search match bounding boxes.
	local match_priority: { [number]: boolean } = {}
	if #opts.find_matches > 0 then
		for idx, fp_idx in opts.find_matches do
			local fp = board.footprints[fp_idx]
			if fp then
				match_priority[fp_idx] = true
				local is_active = (idx == opts.find_index)
				local bx1 = cx_screen + (fp.bbox.min_x - board_cx) * x_sign
				local bx2 = cx_screen + (fp.bbox.max_x - board_cx) * x_sign
				local by1 = cy_screen + (fp.bbox.min_y - board_cy) * scale
				local by2 = cy_screen + (fp.bbox.max_y - board_cy) * scale
				local rx = math.min(bx1, bx2) - 3
				local ry = math.min(by1, by2) - 3
				local rw = math.abs(bx2 - bx1) + 6
				local rh = math.abs(by2 - by1) + 6
				local scol = if is_active then pal.search_active else pal.search_other
				table.insert(ops, ui.draw.rect({
					x = rx,
					y = ry,
					width = rw,
					height = rh,
					radius = 3,
					fill = if is_active then "#fbbf2424" else "#38bdf818",
					stroke = scol,
					stroke_width = if is_active then 2.0 else 1.2,
				}))
			end
		end
	end

	-- 11. Scale bar (bottom-right).
	local bar_mm = choose_scale_bar_mm(scale)
	local bar_px = bar_mm * scale
	local bar_x2 = w - 16
	local bar_x1 = bar_x2 - bar_px
	local bar_y = h - 18
	table.insert(ops, ui.draw.line({
		x1 = bar_x1,
		y1 = bar_y,
		x2 = bar_x2,
		y2 = bar_y,
		stroke = pal.hud_text,
		stroke_width = 1.5,
	}))
	table.insert(ops, ui.draw.line({
		x1 = bar_x1,
		y1 = bar_y - 4,
		x2 = bar_x1,
		y2 = bar_y + 4,
		stroke = pal.hud_text,
		stroke_width = 1.5,
	}))
	table.insert(ops, ui.draw.line({
		x1 = bar_x2,
		y1 = bar_y - 4,
		x2 = bar_x2,
		y2 = bar_y + 4,
		stroke = pal.hud_text,
		stroke_width = 1.5,
	}))

	-- 12. ALL text overlays emitted LAST for single-batch GPU vector rendering.
	if opts.show_labels and scale >= 2.2 then
		local cell_w = 46
		local cell_h = 15
		local occupied: { [string]: boolean } = {}
		local placed = 0
		local max_labels = 60
		local font_sz = math.max(8, math.min(11, math.floor(scale * 1.3)))

		local function try_place_label(fp: kicad.Footprint, force: boolean)
			if placed >= max_labels then
				return
			end
			if #fp.reference == 0 then
				return
			end
			if opts.side == "front" and fp.layer == "B.Cu" then
				return
			end
			if opts.side == "back" and fp.layer == "F.Cu" then
				return
			end
			local lx = cx_screen + (fp.ref_x - board_cx) * x_sign
			local ly = cy_screen + (fp.ref_y - board_cy) * scale - font_sz * 0.5
			if lx < 4 or lx > w - 24 or ly < 18 or ly > h - 24 then
				return
			end
			local gx = math.floor(lx / cell_w)
			local gy = math.floor(ly / cell_h)
			local key = tostring(gx) .. ":" .. tostring(gy)
			if not force and occupied[key] then
				return
			end
			occupied[key] = true
			placed += 1
			table.insert(text_ops, ui.draw.text({
				x = lx,
				y = ly,
				text = fp.reference,
				color = if force then pal.search_active else pal.label,
				font_size = font_sz,
				font_family = "monospace",
				align = "center",
			}))
		end

		-- Active/matched search footprints get label priority.
		for fp_idx, _ in match_priority do
			local fp = board.footprints[fp_idx]
			if fp then
				try_place_label(fp, true)
			end
		end
		for fp_idx, fp in board.footprints do
			if not match_priority[fp_idx] then
				try_place_label(fp, false)
			end
		end
	end

	local side_label = if opts.side == "front"
		then "Front"
		elseif opts.side == "back" then "Back (mirrored)"
		else "Both"
	local hud = string.format("%.1f × %.1f mm · %s", board.width_mm, board.height_mm, side_label)
	if has_net_filter then
		hud = hud .. " · Net: " .. sel_net
	end
	table.insert(text_ops, ui.draw.text({
		x = 12,
		y = 10,
		text = hud,
		color = pal.hud_text,
		font_size = 11,
		font_family = "monospace",
		align = "left",
	}))

	local scale_label = if bar_mm < 1 then string.format("%.1f mm", bar_mm) else string.format("%d mm", bar_mm)
	table.insert(text_ops, ui.draw.text({
		x = (bar_x1 + bar_x2) * 0.5,
		y = bar_y - 16,
		text = scale_label,
		color = pal.hud_text,
		font_size = 10,
		font_family = "monospace",
		align = "center",
	}))

	for _, top in text_ops do
		table.insert(ops, top)
	end

	return {
		ops = ops,
		scale = scale,
		width = w,
		height = h,
	}
end

export type SvgOptions = {
	target_max_dim: number?,
	theme: string,
	side: ViewSide,
	show_f_cu: boolean,
	show_b_cu: boolean,
	show_zones: boolean,
	show_silkscreen: boolean,
	show_labels: boolean,
	show_fab: boolean,
	selected_net: string,
	find_matches: { number },
	find_index: number,
}

local function xml_escape(s: string): string
	local out = string.gsub(s, "&", "&amp;")
	out = string.gsub(out, "<", "&lt;")
	out = string.gsub(out, ">", "&gt;")
	out = string.gsub(out, '"', "&quot;")
	out = string.gsub(out, "'", "&apos;")
	return out
end

local function svg_paint(color: string?, kind: string): string
	if not color or #color == 0 then
		return kind .. '="none"'
	end
	if #color == 9 and string.sub(color, 1, 1) == "#" then
		local rgb = string.sub(color, 1, 7)
		local alpha_byte = tonumber(string.sub(color, 8, 9), 16) or 255
		return string.format('%s="%s" %s-opacity="%.3f"', kind, rgb, kind, alpha_byte / 255)
	end
	return kind .. '="' .. color .. '"'
end

local function svg_pts_str(
	pts: { number },
	board_cx: number,
	board_cy: number,
	cx_screen: number,
	cy_screen: number,
	scale: number,
	mirror_x: boolean
): string
	local x_sign = if mirror_x then -scale else scale
	local items: { string } = {}
	for i = 1, #pts - 1, 2 do
		local sx = cx_screen + (pts[i] - board_cx) * x_sign
		local sy = cy_screen + (pts[i + 1] - board_cy) * scale
		if is_finite(sx) and is_finite(sy) then
			table.insert(items, string.format("%.2f,%.2f", sx, sy))
		end
	end
	return table.concat(items, " ")
end

local function svg_emit_pad(
	parts: { string },
	p: kicad.Pad,
	sx: number,
	sy: number,
	scale: number,
	mirror_x: boolean,
	color: string,
	drill_color: string,
	draw_drill: boolean
)
	local pw = p.w * scale
	local ph = p.h * scale
	if not (is_finite(sx) and is_finite(sy) and is_finite(pw) and is_finite(ph)) then
		return
	end
	if pw < 0.8 then
		pw = 0.8
	end
	if ph < 0.8 then
		ph = 0.8
	end
	local fill_attr = svg_paint(color, "fill")

	if p.shape == "circle" then
		local r = math.max(0.6, math.max(pw, ph) * 0.5)
		table.insert(parts, string.format('<circle cx="%.2f" cy="%.2f" r="%.2f" %s/>', sx, sy, r, fill_attr))
	else
		local raw_ang = p.angle % 360
		if raw_ang < 0 then
			raw_ang += 360
		end
		local eff_ang = if mirror_x then (180 - raw_ang) % 360 else raw_ang
		if eff_ang < 0 then
			eff_ang += 360
		end

		local rad = 0
		if p.shape == "oval" then
			rad = math.min(pw, ph) * 0.5
		elseif p.shape == "roundrect" then
			rad = math.min(pw, ph) * math.max(0.05, math.min(0.5, p.roundrect_rratio))
		end

		-- SVG rotate(+deg) is clockwise in Y-down; KiCad angles are CCW in Y-down.
		local svg_ang = -eff_ang
		local tf = ""
		if math.abs(eff_ang) >= 0.5 and math.abs(eff_ang - 360) >= 0.5 then
			tf = string.format(' transform="rotate(%.2f %.2f %.2f)"', svg_ang, sx, sy)
		end
		table.insert(parts, string.format(
			'<rect x="%.2f" y="%.2f" width="%.2f" height="%.2f" rx="%.2f" ry="%.2f" %s%s/>',
			sx - pw * 0.5,
			sy - ph * 0.5,
			pw,
			ph,
			rad,
			rad,
			fill_attr,
			tf
		))
	end

	if draw_drill and p.drill_w > 0 then
		local dr_w = p.drill_w * scale
		local dr_h = p.drill_h * scale
		if dr_w >= 1.2 or dr_h >= 1.2 then
			local dfill = svg_paint(drill_color, "fill")
			if math.abs(dr_w - dr_h) < 0.25 then
				table.insert(parts, string.format('<circle cx="%.2f" cy="%.2f" r="%.2f" %s/>', sx, sy, math.max(0.6, dr_w * 0.5), dfill))
			else
				local raw_ang = p.angle % 360
				if raw_ang < 0 then
					raw_ang += 360
				end
				local eff_ang = if mirror_x then (180 - raw_ang) % 360 else raw_ang
				local tf = ""
				if math.abs(eff_ang) >= 0.5 and math.abs(eff_ang - 360) >= 0.5 then
					tf = string.format(' transform="rotate(%.2f %.2f %.2f)"', -eff_ang, sx, sy)
				end
				local drad = math.min(dr_w, dr_h) * 0.5
				table.insert(parts, string.format(
					'<rect x="%.2f" y="%.2f" width="%.2f" height="%.2f" rx="%.2f" ry="%.2f" %s%s/>',
					sx - dr_w * 0.5,
					sy - dr_h * 0.5,
					dr_w,
					dr_h,
					drad,
					drad,
					dfill,
					tf
				))
			end
		end
	end
end

local function svg_emit_graphic(
	parts: { string },
	g: kicad.Graphic,
	board_cx: number,
	board_cy: number,
	cx_screen: number,
	cy_screen: number,
	scale: number,
	mirror_x: boolean,
	color: string,
	min_stroke: number
)
	local x_sign = if mirror_x then -scale else scale
	if g.kind == "line" then
		local x1 = cx_screen + (g.x1 - board_cx) * x_sign
		local y1 = cy_screen + (g.y1 - board_cy) * scale
		local x2 = cx_screen + (g.x2 - board_cx) * x_sign
		local y2 = cy_screen + (g.y2 - board_cy) * scale
		if is_finite(x1) and is_finite(y1) and is_finite(x2) and is_finite(y2) then
			table.insert(parts, string.format(
				'<line x1="%.2f" y1="%.2f" x2="%.2f" y2="%.2f" %s stroke-width="%.2f" stroke-linecap="round"/>',
				x1, y1, x2, y2, svg_paint(color, "stroke"), math.max(min_stroke, g.width * scale)
			))
		end
	elseif g.kind == "circle" then
		local cx = cx_screen + (g.cx - board_cx) * x_sign
		local cy = cy_screen + (g.cy - board_cy) * scale
		local r = g.radius * scale
		if is_finite(cx) and is_finite(cy) and is_finite(r) and r > 0.3 then
			if g.filled then
				table.insert(parts, string.format('<circle cx="%.2f" cy="%.2f" r="%.2f" %s/>', cx, cy, r, svg_paint(color, "fill")))
			else
				table.insert(parts, string.format(
					'<circle cx="%.2f" cy="%.2f" r="%.2f" fill="none" %s stroke-width="%.2f"/>',
					cx, cy, r, svg_paint(color, "stroke"), math.max(min_stroke, g.width * scale)
				))
			end
		end
	elseif g.kind == "arc" then
		if g.is_line then
			local x1 = cx_screen + (g.x1 - board_cx) * x_sign
			local y1 = cy_screen + (g.y1 - board_cy) * scale
			local x2 = cx_screen + (g.x2 - board_cx) * x_sign
			local y2 = cy_screen + (g.y2 - board_cy) * scale
			if is_finite(x1) and is_finite(y1) and is_finite(x2) and is_finite(y2) then
				table.insert(parts, string.format(
					'<line x1="%.2f" y1="%.2f" x2="%.2f" y2="%.2f" %s stroke-width="%.2f" stroke-linecap="round"/>',
					x1, y1, x2, y2, svg_paint(color, "stroke"), math.max(min_stroke, g.width * scale)
				))
			end
		else
			local cx = cx_screen + (g.cx - board_cx) * x_sign
			local cy = cy_screen + (g.cy - board_cy) * scale
			local r = g.radius * scale
			if is_finite(cx) and is_finite(cy) and is_finite(r) and r > 0.3 then
				local sa = if mirror_x then math.pi - g.start_angle else g.start_angle
				local ea = if mirror_x then math.pi - g.end_angle else g.end_angle
				local sweep = ea - sa
				local steps = math.max(8, math.min(48, math.ceil(math.abs(sweep) * r * 0.25)))
				local pts: { string } = {}
				for i = 0, steps do
					local theta = sa + sweep * (i / steps)
					table.insert(pts, string.format("%.2f,%.2f", cx + r * math.cos(theta), cy + r * math.sin(theta)))
				end
				table.insert(parts, string.format(
					'<polyline points="%s" fill="none" %s stroke-width="%.2f" stroke-linecap="round" stroke-linejoin="round"/>',
					table.concat(pts, " "), svg_paint(color, "stroke"), math.max(min_stroke, g.width * scale)
				))
			end
		end
	elseif g.kind == "poly" then
		local pstr = svg_pts_str(g.pts, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x)
		if #pstr > 0 then
			if g.filled then
				table.insert(parts, string.format('<polygon points="%s" %s/>', pstr, svg_paint(color, "fill")))
			else
				local tag = if g.closed then "polygon" else "polyline"
				table.insert(parts, string.format(
					'<%s points="%s" fill="none" %s stroke-width="%.2f" stroke-linejoin="round" stroke-linecap="round"/>',
					tag, pstr, svg_paint(color, "stroke"), math.max(min_stroke, g.width * scale)
				))
			end
		end
	end
end

local function svg_emit_track_arc(
	parts: { string },
	ta: kicad.TrackArc,
	board_cx: number,
	board_cy: number,
	cx_screen: number,
	cy_screen: number,
	scale: number,
	mirror_x: boolean,
	color: string
)
	local x_sign = if mirror_x then -scale else scale
	local sw = math.max(1.0, ta.width * scale)
	if ta.is_line then
		table.insert(parts, string.format(
			'<line x1="%.2f" y1="%.2f" x2="%.2f" y2="%.2f" %s stroke-width="%.2f" stroke-linecap="round"/>',
			cx_screen + (ta.x1 - board_cx) * x_sign,
			cy_screen + (ta.y1 - board_cy) * scale,
			cx_screen + (ta.x2 - board_cx) * x_sign,
			cy_screen + (ta.y2 - board_cy) * scale,
			svg_paint(color, "stroke"),
			sw
		))
	else
		local cx = cx_screen + (ta.cx - board_cx) * x_sign
		local cy = cy_screen + (ta.cy - board_cy) * scale
		local r = ta.radius * scale
		if is_finite(cx) and is_finite(cy) and is_finite(r) and r > 0.3 then
			local sa = if mirror_x then math.pi - ta.start_angle else ta.start_angle
			local ea = if mirror_x then math.pi - ta.end_angle else ta.end_angle
			local sweep = ea - sa
			local steps = math.max(8, math.min(48, math.ceil(math.abs(sweep) * r * 0.25)))
			local pts: { string } = {}
			for i = 0, steps do
				local theta = sa + sweep * (i / steps)
				table.insert(pts, string.format("%.2f,%.2f", cx + r * math.cos(theta), cy + r * math.sin(theta)))
			end
			table.insert(parts, string.format(
				'<polyline points="%s" fill="none" %s stroke-width="%.2f" stroke-linecap="round" stroke-linejoin="round"/>',
				table.concat(pts, " "), svg_paint(color, "stroke"), sw
			))
		end
	end
end

local function svg_emit_zones_for_layer(
	parts: { string },
	board: kicad.BoardModel,
	layer_name: string,
	board_cx: number,
	board_cy: number,
	cx_screen: number,
	cy_screen: number,
	scale: number,
	mirror_x: boolean,
	fill_color: string,
	stroke_color: string,
	keepout_fill: string,
	keepout_stroke: string,
	selected_net: string?
)
	for _, z in board.zones do
		if not zone_has_layer(z, layer_name) then
			continue
		end
		if selected_net and z.net ~= selected_net then
			continue
		end
		local fcol = if z.is_keepout then keepout_fill else fill_color
		local scol = if z.is_keepout then keepout_stroke else stroke_color

		local has_filled = false
		for _, fp in z.filled_polygons do
			if fp.layer == layer_name and #fp.pts >= 6 then
				has_filled = true
				local pstr = svg_pts_str(fp.pts, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x)
				if #pstr > 0 then
					table.insert(parts, string.format(
						'<polygon points="%s" fill-rule="evenodd" %s %s stroke-width="%.2f" stroke-linejoin="round"/>',
						pstr,
						svg_paint(fcol, "fill"),
						svg_paint(scol, "stroke"),
						if selected_net then 1.0 else 0.9
					))
				end
			end
		end

		if #z.outline >= 6 and (z.is_keepout or not has_filled) then
			local ostr = svg_pts_str(z.outline, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x)
			if #ostr > 0 then
				table.insert(parts, string.format(
					'<polygon points="%s" %s %s stroke-width="%.2f" stroke-linejoin="round"/>',
					ostr,
					svg_paint(fcol, "fill"),
					svg_paint(scol, "stroke"),
					if z.is_keepout then 1.2 else 0.9
				))
			end
		end
	end
end

export type SvgRenderResult = {
	svg: string,
	width: number,
	height: number,
}

function M.render_svg(board: kicad.BoardModel, opts: SvgOptions): SvgRenderResult
	local target = math.max(600, math.min(1600, math.floor(opts.target_max_dim or 1280)))
	local margin_x = 52
	local margin_top = 56
	local margin_bottom = 72
	local avail = math.max(120, target - math.max(margin_x * 2, margin_top + margin_bottom))
	local max_mm = math.max(board.width_mm, board.height_mm, 0.1)
	local scale = avail / max_mm
	local w = math.max(300, math.floor(board.width_mm * scale + margin_x * 2 + 0.5))
	local h = math.max(300, math.floor(board.height_mm * scale + margin_top + margin_bottom + 0.5))
	local pal = PALETTES[opts.theme] or PALETTES["kicad_dark"]

	local bb = board.board_bbox
	local board_cx = (bb.min_x + bb.max_x) * 0.5
	local board_cy = (bb.min_y + bb.max_y) * 0.5
	local cx_screen = w * 0.5
	local cy_screen = margin_top + (board.height_mm * scale) * 0.5
	local mirror_x = (opts.side == "back")
	local x_sign = if mirror_x then -scale else scale

	local has_net_filter = #opts.selected_net > 0
	local sel_net = opts.selected_net

	local parts: { string } = {
		string.format('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">', w, h, w, h),
		string.format('<rect x="0" y="0" width="%d" height="%d" %s/>', w, h, svg_paint(pal.bg, "fill")),
	}

	-- Board substrate & 10 mm grid.
	local sub_w = board.width_mm * scale
	local sub_h = board.height_mm * scale
	local sub_x = cx_screen - sub_w * 0.5
	local sub_y = cy_screen - sub_h * 0.5
	table.insert(parts, string.format(
		'<rect x="%.2f" y="%.2f" width="%.2f" height="%.2f" rx="4" ry="4" %s/>',
		sub_x, sub_y, sub_w, sub_h, svg_paint(pal.substrate, "fill")
	))

	local grid_step_mm = 10
	if grid_step_mm * scale >= 24 then
		local grid_stroke = svg_paint(pal.grid, "stroke")
		local gx = math.ceil(bb.min_x / grid_step_mm) * grid_step_mm
		while gx < bb.max_x do
			local sx = cx_screen + (gx - board_cx) * x_sign
			table.insert(parts, string.format(
				'<line x1="%.2f" y1="%.2f" x2="%.2f" y2="%.2f" %s stroke-width="1"/>',
				sx, sub_y, sx, sub_y + sub_h, grid_stroke
			))
			gx += grid_step_mm
		end
		local gy = math.ceil(bb.min_y / grid_step_mm) * grid_step_mm
		while gy < bb.max_y do
			local sy = cy_screen + (gy - board_cy) * scale
			table.insert(parts, string.format(
				'<line x1="%.2f" y1="%.2f" x2="%.2f" y2="%.2f" %s stroke-width="1"/>',
				sub_x, sy, sub_x + sub_w, sy, grid_stroke
			))
			gy += grid_step_mm
		end
	end

	-- Copper layer draw order.
	local draw_f = opts.show_f_cu and (opts.side ~= "back")
	local draw_b = opts.show_b_cu and (opts.side ~= "front")
	local cu_order: { string } = {}
	if opts.side == "back" then
		if draw_b then
			table.insert(cu_order, "B.Cu")
		end
	else
		if draw_b then
			table.insert(cu_order, "B.Cu")
		end
		if draw_f then
			table.insert(cu_order, "F.Cu")
		end
	end

	-- Zones, tracks, and SMD pads per copper layer.
	for _, layer_name in cu_order do
		local is_front = (layer_name == "F.Cu")
		local cu_col = if is_front then pal.f_cu else pal.b_cu
		local pad_col = if is_front then pal.pad_f else pal.pad_b
		local z_fill = if is_front then pal.f_zone_fill else pal.b_zone_fill
		local z_stroke = if is_front then pal.f_zone_stroke else pal.b_zone_stroke

		if has_net_filter then
			cu_col = pal.dim_cu
			pad_col = pal.dim_cu
			z_stroke = pal.dim_cu
		end

		if opts.show_zones and not has_net_filter then
			svg_emit_zones_for_layer(
				parts,
				board,
				layer_name,
				board_cx,
				board_cy,
				cx_screen,
				cy_screen,
				scale,
				mirror_x,
				z_fill,
				z_stroke,
				pal.keepout_fill,
				pal.keepout_stroke,
				nil
			)
		end

		local seg_stroke = svg_paint(cu_col, "stroke")
		for _, seg in board.tracks do
			if seg.layer == layer_name then
				if has_net_filter and seg.net == sel_net then
					continue
				end
				table.insert(parts, string.format(
					'<line x1="%.2f" y1="%.2f" x2="%.2f" y2="%.2f" %s stroke-width="%.2f" stroke-linecap="round"/>',
					cx_screen + (seg.x1 - board_cx) * x_sign,
					cy_screen + (seg.y1 - board_cy) * scale,
					cx_screen + (seg.x2 - board_cx) * x_sign,
					cy_screen + (seg.y2 - board_cy) * scale,
					seg_stroke,
					math.max(1.0, seg.width * scale)
				))
			end
		end

		for _, ta in board.track_arcs do
			if ta.layer == layer_name then
				if has_net_filter and ta.net == sel_net then
					continue
				end
				svg_emit_track_arc(parts, ta, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x, cu_col)
			end
		end

		for _, fp in board.footprints do
			for _, p in fp.pads do
				if not p.is_tht and not p.is_npth then
					local on_layer = if is_front then p.has_f_cu else p.has_b_cu
					if on_layer then
						if has_net_filter and p.net == sel_net then
							continue
						end
						local px = cx_screen + (p.x - board_cx) * x_sign
						local py = cy_screen + (p.y - board_cy) * scale
						svg_emit_pad(parts, p, px, py, scale, mirror_x, pad_col, pal.drill, false)
					end
				end
			end
		end
	end

	-- Through-hole pads & vias.
	for _, fp in board.footprints do
		for _, p in fp.pads do
			if p.is_tht or p.is_npth then
				if has_net_filter and p.net == sel_net then
					continue
				end
				local px = cx_screen + (p.x - board_cx) * x_sign
				local py = cy_screen + (p.y - board_cy) * scale
				local col = if p.is_npth then pal.drill elseif has_net_filter then pal.dim_cu else pal.pad_tht
				svg_emit_pad(parts, p, px, py, scale, mirror_x, col, pal.drill, not p.is_npth)
			end
		end
	end

	local dfill = svg_paint(pal.drill, "fill")
	for _, v in board.vias do
		if has_net_filter and v.net == sel_net then
			continue
		end
		local vx = cx_screen + (v.x - board_cx) * x_sign
		local vy = cy_screen + (v.y - board_cy) * scale
		local vr = math.max(1.4, v.size * scale * 0.5)
		local dr = math.max(0.6, v.drill * scale * 0.5)
		local vcol = if has_net_filter then pal.dim_cu else pal.via
		table.insert(parts, string.format('<circle cx="%.2f" cy="%.2f" r="%.2f" %s/>', vx, vy, vr, svg_paint(vcol, "fill")))
		if dr >= 0.8 then
			table.insert(parts, string.format('<circle cx="%.2f" cy="%.2f" r="%.2f" %s/>', vx, vy, dr, dfill))
		end
	end

	-- Fab & Courtyard graphics.
	if opts.show_fab then
		local want_f_fab = (opts.side ~= "back")
		local want_b_fab = (opts.side ~= "front")
		for _, fp in board.footprints do
			for _, g in fp.graphics do
				local l = g.layer
				local is_f = (l == "F.Fab" or l == "F.CrtYd")
				local is_b = (l == "B.Fab" or l == "B.CrtYd")
				if (is_f and want_f_fab) or (is_b and want_b_fab) then
					local col = if string.find(l, "CrtYd", 1, true) then pal.crtyd else pal.fab
					svg_emit_graphic(parts, g, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x, col, 0.8)
				end
			end
		end
		for _, g in board.board_graphics do
			local l = g.layer
			local is_f = (l == "F.Fab" or l == "F.CrtYd")
			local is_b = (l == "B.Fab" or l == "B.CrtYd")
			if (is_f and want_f_fab) or (is_b and want_b_fab) then
				local col = if string.find(l, "CrtYd", 1, true) then pal.crtyd else pal.fab
				svg_emit_graphic(parts, g, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x, col, 0.8)
			end
		end
	end

	-- Silkscreen graphics + visible board gr_text.
	if opts.show_silkscreen then
		local want_f_silk = (opts.side ~= "back")
		local want_b_silk = (opts.side ~= "front")
		for _, fp in board.footprints do
			for _, g in fp.graphics do
				if g.layer == "F.SilkS" and want_f_silk then
					svg_emit_graphic(parts, g, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x, pal.f_silk, 1.0)
				elseif g.layer == "B.SilkS" and want_b_silk then
					svg_emit_graphic(parts, g, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x, pal.b_silk, 1.0)
				end
			end
		end
		for _, g in board.board_graphics do
			if g.layer == "F.SilkS" and want_f_silk then
				svg_emit_graphic(parts, g, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x, pal.f_silk, 1.0)
			elseif g.layer == "B.SilkS" and want_b_silk then
				svg_emit_graphic(parts, g, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x, pal.b_silk, 1.0)
			end
		end
		for _, bt in board.board_texts do
			if not bt.hidden and ((bt.layer == "F.SilkS" and want_f_silk) or (bt.layer == "B.SilkS" and want_b_silk)) then
				local tx = cx_screen + (bt.x - board_cx) * x_sign
				local ty = cy_screen + (bt.y - board_cy) * scale
				local fs = math.max(9, math.min(28, bt.size * scale * 1.1))
				local scol = if bt.layer == "B.SilkS" then pal.b_silk else pal.f_silk
				if is_finite(tx) and is_finite(ty) then
					table.insert(parts, string.format(
						'<text x="%.2f" y="%.2f" font-family="monospace" font-size="%.1f" text-anchor="middle" dominant-baseline="central" %s>%s</text>',
						tx, ty, fs, svg_paint(scol, "fill"), xml_escape(bt.text)
					))
				end
			end
		end
	end

	-- Edge.Cuts board outline.
	for _, g in board.edge_cuts do
		svg_emit_graphic(parts, g, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x, pal.edge_cuts, 2.2)
	end

	-- Net highlight pass.
	if has_net_filter then
		if opts.show_zones then
			for _, layer_name in cu_order do
				svg_emit_zones_for_layer(
					parts,
					board,
					layer_name,
					board_cx,
					board_cy,
					cx_screen,
					cy_screen,
					scale,
					mirror_x,
					"#00e5ff28",
					pal.highlight,
					pal.keepout_fill,
					pal.keepout_stroke,
					sel_net
				)
			end
		end
		local hi_stroke = svg_paint(pal.highlight, "stroke")
		for _, seg in board.tracks do
			if seg.net == sel_net and ((seg.layer == "F.Cu" and opts.show_f_cu) or (seg.layer == "B.Cu" and opts.show_b_cu)) then
				table.insert(parts, string.format(
					'<line x1="%.2f" y1="%.2f" x2="%.2f" y2="%.2f" %s stroke-width="%.2f" stroke-linecap="round"/>',
					cx_screen + (seg.x1 - board_cx) * x_sign,
					cy_screen + (seg.y1 - board_cy) * scale,
					cx_screen + (seg.x2 - board_cx) * x_sign,
					cy_screen + (seg.y2 - board_cy) * scale,
					hi_stroke,
					math.max(1.8, seg.width * scale * 1.15)
				))
			end
		end
		for _, ta in board.track_arcs do
			if ta.net == sel_net and ((ta.layer == "F.Cu" and opts.show_f_cu) or (ta.layer == "B.Cu" and opts.show_b_cu)) then
				svg_emit_track_arc(parts, ta, board_cx, board_cy, cx_screen, cy_screen, scale, mirror_x, pal.highlight)
			end
		end
		for _, fp in board.footprints do
			for _, p in fp.pads do
				if p.net == sel_net then
					local px = cx_screen + (p.x - board_cx) * x_sign
					local py = cy_screen + (p.y - board_cy) * scale
					svg_emit_pad(parts, p, px, py, scale, mirror_x, pal.highlight, pal.drill, p.is_tht)
				end
			end
		end
		local hi_fill = svg_paint(pal.highlight, "fill")
		for _, v in board.vias do
			if v.net == sel_net then
				local vx = cx_screen + (v.x - board_cx) * x_sign
				local vy = cy_screen + (v.y - board_cy) * scale
				local vr = math.max(2.0, v.size * scale * 0.55)
				local dr = math.max(0.8, v.drill * scale * 0.5)
				table.insert(parts, string.format('<circle cx="%.2f" cy="%.2f" r="%.2f" %s/>', vx, vy, vr, hi_fill))
				if dr >= 0.8 then
					table.insert(parts, string.format('<circle cx="%.2f" cy="%.2f" r="%.2f" %s/>', vx, vy, dr, dfill))
				end
			end
		end
	end

	-- Search match bounding boxes.
	local match_priority: { [number]: boolean } = {}
	if #opts.find_matches > 0 then
		for idx, fp_idx in opts.find_matches do
			local fp = board.footprints[fp_idx]
			if fp then
				match_priority[fp_idx] = true
				local is_active = (idx == opts.find_index)
				local bx1 = cx_screen + (fp.bbox.min_x - board_cx) * x_sign
				local bx2 = cx_screen + (fp.bbox.max_x - board_cx) * x_sign
				local by1 = cy_screen + (fp.bbox.min_y - board_cy) * scale
				local by2 = cy_screen + (fp.bbox.max_y - board_cy) * scale
				local rx = math.min(bx1, bx2) - 5
				local ry = math.min(by1, by2) - 5
				local rw = math.abs(bx2 - bx1) + 10
				local rh = math.abs(by2 - by1) + 10
				local scol = if is_active then pal.search_active else pal.search_other
				table.insert(parts, string.format(
					'<rect x="%.2f" y="%.2f" width="%.2f" height="%.2f" rx="5" ry="5" %s %s stroke-width="%.1f"/>',
					rx, ry, rw, rh,
					svg_paint(if is_active then "#fbbf2424" else "#38bdf818", "fill"),
					svg_paint(scol, "stroke"),
					if is_active then 3.0 else 1.8
				))
			end
		end
	end

	-- Footprint reference labels with collision rejection.
	if opts.show_labels then
		local font_sz = math.max(12, math.min(20, math.floor(scale * 1.1)))
		local cell_w = font_sz * 3.8
		local cell_h = font_sz * 1.35
		local occupied: { [string]: boolean } = {}
		local placed = 0
		local max_labels = 120

		local function try_place_svg_label(fp: kicad.Footprint, force: boolean)
			if placed >= max_labels or #fp.reference == 0 then
				return
			end
			if opts.side == "front" and fp.layer == "B.Cu" then
				return
			end
			if opts.side == "back" and fp.layer == "F.Cu" then
				return
			end
			local lx = cx_screen + (fp.ref_x - board_cx) * x_sign
			local ly = cy_screen + (fp.ref_y - board_cy) * scale
			if lx < 12 or lx > w - 12 or ly < 20 or ly > h - 20 then
				return
			end
			local key = tostring(math.floor(lx / cell_w)) .. ":" .. tostring(math.floor(ly / cell_h))
			if not force and occupied[key] then
				return
			end
			occupied[key] = true
			placed += 1
			local lcol = if force then pal.search_active else pal.label
			table.insert(parts, string.format(
				'<text x="%.2f" y="%.2f" font-family="monospace" font-size="%d" font-weight="600" text-anchor="middle" dominant-baseline="central" %s>%s</text>',
				lx, ly, font_sz, svg_paint(lcol, "fill"), xml_escape(fp.reference)
			))
		end

		for fp_idx, _ in match_priority do
			local fp = board.footprints[fp_idx]
			if fp then
				try_place_svg_label(fp, true)
			end
		end
		for fp_idx, fp in board.footprints do
			if not match_priority[fp_idx] then
				try_place_svg_label(fp, false)
			end
		end
	end

	-- Scale bar (cleanly inside bottom margin below Edge.Cuts) & HUD text (top margin).
	local bar_mm = choose_scale_bar_mm(scale, 130)
	local bar_px = bar_mm * scale
	local bar_x2 = math.min(w - 20, cx_screen + (board.width_mm * scale) * 0.5)
	local bar_x1 = bar_x2 - bar_px
	local bar_y = h - 18
	local hud_stroke = svg_paint(pal.hud_text, "stroke")
	local hud_fill = svg_paint(pal.hud_text, "fill")
	table.insert(parts, string.format('<line x1="%.2f" y1="%.2f" x2="%.2f" y2="%.2f" %s stroke-width="2"/>', bar_x1, bar_y, bar_x2, bar_y, hud_stroke))
	table.insert(parts, string.format('<line x1="%.2f" y1="%.2f" x2="%.2f" y2="%.2f" %s stroke-width="2"/>', bar_x1, bar_y - 5, bar_x1, bar_y + 5, hud_stroke))
	table.insert(parts, string.format('<line x1="%.2f" y1="%.2f" x2="%.2f" y2="%.2f" %s stroke-width="2"/>', bar_x2, bar_y - 5, bar_x2, bar_y + 5, hud_stroke))
	local scale_label = if bar_mm < 1 then string.format("%.1f mm", bar_mm) else string.format("%d mm", bar_mm)
	table.insert(parts, string.format(
		'<text x="%.2f" y="%.2f" font-family="monospace" font-size="14" text-anchor="middle" %s>%s</text>',
		(bar_x1 + bar_x2) * 0.5, bar_y - 12, hud_fill, xml_escape(scale_label)
	))

	local side_label = if opts.side == "front"
		then "Front"
		elseif opts.side == "back" then "Back (mirrored)"
		else "Both"
	local hud = string.format("%.1f × %.1f mm · %s", board.width_mm, board.height_mm, side_label)
	if has_net_filter then
		hud = hud .. " · Net: " .. sel_net
	end
	table.insert(parts, string.format(
		'<text x="18" y="30" font-family="monospace" font-size="16" text-anchor="start" %s>%s</text>',
		hud_fill, xml_escape(hud)
	))

	table.insert(parts, "</svg>")
	return {
		svg = table.concat(parts, "\n"),
		width = w,
		height = h,
	}
end

return M

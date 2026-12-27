--!strict

-- KiCad 6/7/8/9/10 `.kicad_pcb` parser & world-space geometry builder.

local sexpr = require("./sexpr")

export type BBox = {
	min_x: number,
	min_y: number,
	max_x: number,
	max_y: number,
}

export type LayerDef = {
	id: number,
	name: string,
	kind: string,
	user_name: string?,
}

export type NetSummary = {
	name: string,
	pads: number,
	tracks: number,
	vias: number,
	zones: number,
	total: number,
}

export type GraphicLine = {
	kind: "line",
	layer: string,
	x1: number,
	y1: number,
	x2: number,
	y2: number,
	width: number,
}

export type GraphicCircle = {
	kind: "circle",
	layer: string,
	cx: number,
	cy: number,
	radius: number,
	width: number,
	filled: boolean,
}

export type GraphicArc = {
	kind: "arc",
	layer: string,
	cx: number,
	cy: number,
	radius: number,
	start_angle: number,
	end_angle: number,
	x1: number,
	y1: number,
	xm: number,
	ym: number,
	x2: number,
	y2: number,
	width: number,
	is_line: boolean,
}

export type GraphicPoly = {
	kind: "poly",
	layer: string,
	pts: { number }, -- flat { x1, y1, ... }
	width: number,
	filled: boolean,
	closed: boolean,
}

export type Graphic = GraphicLine | GraphicCircle | GraphicArc | GraphicPoly

export type BoardText = {
	text: string,
	layer: string,
	x: number,
	y: number,
	angle: number,
	size: number,
	hidden: boolean,
}

export type Pad = {
	num: string,
	pad_type: string,
	shape: string,
	x: number,
	y: number,
	angle: number,
	w: number,
	h: number,
	drill_w: number,
	drill_h: number,
	roundrect_rratio: number,
	net: string?,
	has_f_cu: boolean,
	has_b_cu: boolean,
	is_tht: boolean,
	is_npth: boolean,
}

export type Footprint = {
	name: string,
	layer: string,
	x: number,
	y: number,
	angle: number,
	reference: string,
	value: string,
	ref_x: number,
	ref_y: number,
	pads: { Pad },
	graphics: { Graphic },
	bbox: BBox,
	is_smd: boolean,
	is_tht: boolean,
}

export type TrackSegment = {
	x1: number,
	y1: number,
	x2: number,
	y2: number,
	width: number,
	layer: string,
	net: string?,
}

export type TrackArc = {
	x1: number,
	y1: number,
	xm: number,
	ym: number,
	x2: number,
	y2: number,
	cx: number,
	cy: number,
	radius: number,
	start_angle: number,
	end_angle: number,
	is_line: boolean,
	width: number,
	layer: string,
	net: string?,
}

export type Via = {
	x: number,
	y: number,
	size: number,
	drill: number,
	net: string?,
}

export type FilledPoly = {
	layer: string,
	pts: { number }, -- flat { x1, y1, ... }
}

export type Zone = {
	net: string?,
	layers: { string },
	is_keepout: boolean,
	outline: { number }, -- flat { x1, y1, ... }
	filled_polygons: { FilledPoly },
}

export type BoardStats = {
	footprint_count: number,
	smd_count: number,
	tht_count: number,
	front_fp_count: number,
	back_fp_count: number,
	pad_count: number,
	track_count: number,
	arc_track_count: number,
	via_count: number,
	zone_count: number,
	drill_count: number,
	edge_cut_count: number,
	net_count: number,
	copper_layer_count: number,
}

export type BoardModel = {
	version: string?,
	generator: string?,
	generator_version: string?,
	thickness_mm: number,
	paper: string?,
	title: string?,
	rev: string?,
	date: string?,
	company: string?,
	layers: { LayerDef },
	footprints: { Footprint },
	edge_cuts: { Graphic },
	board_graphics: { Graphic },
	board_texts: { BoardText },
	tracks: { TrackSegment },
	track_arcs: { TrackArc },
	vias: { Via },
	zones: { Zone },
	nets: { NetSummary },
	nets_by_name: { [string]: NetSummary },
	board_bbox: BBox,
	width_mm: number,
	height_mm: number,
	has_edge_cuts: boolean,
	stats: BoardStats,
}

local M = {}

local B_LPAREN = 40
local B_RPAREN = 41
local TWO_PI = math.pi * 2

local function empty_bbox(): BBox
	return {
		min_x = math.huge,
		min_y = math.huge,
		max_x = -math.huge,
		max_y = -math.huge,
	}
end

local function bbox_expand_pt(b: BBox, x: number, y: number)
	if x < b.min_x then
		b.min_x = x
	end
	if y < b.min_y then
		b.min_y = y
	end
	if x > b.max_x then
		b.max_x = x
	end
	if y > b.max_y then
		b.max_y = y
	end
end

local function bbox_valid(b: BBox): boolean
	return b.min_x <= b.max_x and b.min_y <= b.max_y and b.min_x ~= math.huge
end

-- Verified KiCad coordinate transform (Y-down screen space, positive angle = CCW visually).
local function xform(fx: number, fy: number, cos_a: number, sin_a: number, lx: number, ly: number): (number, number)
	return fx + lx * cos_a + ly * sin_a, fy - lx * sin_a + ly * cos_a
end

local function compute_arc_3pt(
	x1: number,
	y1: number,
	xm: number,
	ym: number,
	x2: number,
	y2: number
): (number, number, number, number, number, boolean)
	local d = 2 * (x1 * (ym - y2) + xm * (y2 - y1) + x2 * (y1 - ym))
	if math.abs(d) < 1e-8 then
		return 0, 0, 0, 0, 0, true
	end
	local a2 = x1 * x1 + y1 * y1
	local b2 = xm * xm + ym * ym
	local c2 = x2 * x2 + y2 * y2
	local ux = (a2 * (ym - y2) + b2 * (y2 - y1) + c2 * (y1 - ym)) / d
	local uy = (a2 * (x2 - xm) + b2 * (x1 - x2) + c2 * (xm - x1)) / d
	local r = math.sqrt((x1 - ux) * (x1 - ux) + (y1 - uy) * (y1 - uy))
	if r <= 0 or r > 1e5 or r ~= r then
		return 0, 0, 0, 0, 0, true
	end
	local a1 = math.atan2(y1 - uy, x1 - ux)
	local am = math.atan2(ym - uy, xm - ux)
	local a3 = math.atan2(y2 - uy, x2 - ux)

	local sweep_ccw = (a3 - a1) % TWO_PI
	local mid_ccw = (am - a1) % TWO_PI
	local sweep = if mid_ccw <= sweep_ccw then sweep_ccw else sweep_ccw - TWO_PI
	return ux, uy, r, a1, a1 + sweep, false
end

local function read_xy(c: sexpr.Cursor): (number?, number?)
	local x = sexpr.read_number(c)
	local y = sexpr.read_number(c)
	sexpr.skip_rest_of_list(c)
	return x, y
end

local function read_at(c: sexpr.Cursor): (number, number, number)
	local x = sexpr.read_number(c) or 0
	local y = sexpr.read_number(c) or 0
	local b = sexpr.peek_byte(c)
	local angle = 0
	if b ~= nil and b ~= B_RPAREN and b ~= B_LPAREN then
		angle = sexpr.read_number(c) or 0
	end
	sexpr.skip_rest_of_list(c)
	return x, y, angle
end

local function read_stroke_width(c: sexpr.Cursor): number
	local width = 0.15
	while true do
		local b = sexpr.peek_byte(c)
		if b == nil then
			break
		elseif b == B_RPAREN then
			c.pos += 1
			break
		elseif b == B_LPAREN then
			c.pos += 1
			local tag = sexpr.read_atom(c)
			if tag == "width" then
				local w = sexpr.read_number(c)
				if w then
					width = w
				end
			end
			sexpr.skip_rest_of_list(c)
		else
			sexpr.skip_form(c)
		end
	end
	return width
end

local function read_net_ref(c: sexpr.Cursor, net_id_to_name: { [number]: string }): string?
	local first = sexpr.read_atom(c)
	local b = sexpr.peek_byte(c)
	local second: string? = nil
	if b ~= nil and b ~= B_RPAREN and b ~= B_LPAREN then
		second = sexpr.read_atom(c)
	end
	sexpr.skip_rest_of_list(c)

	if second ~= nil then
		if #second == 0 or second == "0" then
			return nil
		end
		return second
	end
	if first == nil or #first == 0 or first == "0" then
		return nil
	end
	local num = tonumber(first)
	if num ~= nil then
		local mapped = net_id_to_name[num]
		if mapped and #mapped > 0 then
			return mapped
		end
		if num == 0 then
			return nil
		end
	end
	return first
end

local function read_string_list(c: sexpr.Cursor): { string }
	local list: { string } = {}
	while true do
		local b = sexpr.peek_byte(c)
		if b == nil then
			break
		elseif b == B_RPAREN then
			c.pos += 1
			break
		elseif b == B_LPAREN then
			sexpr.skip_form(c)
		else
			local tok = sexpr.read_atom(c)
			if tok and #tok > 0 then
				table.insert(list, tok)
			end
		end
	end
	return list
end

local function parse_graphic_body(
	c: sexpr.Cursor,
	tag: string,
	fx: number,
	fy: number,
	cos_a: number,
	sin_a: number,
	default_layer: string
): Graphic?
	local x1: number? = nil
	local y1: number? = nil
	local xm: number? = nil
	local ym: number? = nil
	local x2: number? = nil
	local y2: number? = nil
	local cx: number? = nil
	local cy: number? = nil
	local layer = default_layer
	local width = 0.12
	local filled = false
	local pts: { number }? = nil

	while true do
		local b = sexpr.peek_byte(c)
		if b == nil then
			break
		elseif b == B_RPAREN then
			c.pos += 1
			break
		elseif b == B_LPAREN then
			c.pos += 1
			local sub = sexpr.read_atom(c)
			if sub == "start" then
				x1, y1 = read_xy(c)
			elseif sub == "mid" then
				xm, ym = read_xy(c)
			elseif sub == "end" then
				x2, y2 = read_xy(c)
			elseif sub == "center" then
				cx, cy = read_xy(c)
			elseif sub == "layer" then
				local l = sexpr.read_atom(c)
				if l then
					layer = l
				end
				sexpr.skip_rest_of_list(c)
			elseif sub == "stroke" then
				width = read_stroke_width(c)
			elseif sub == "width" then
				local w = sexpr.read_number(c)
				if w then
					width = w
				end
				sexpr.skip_rest_of_list(c)
			elseif sub == "fill" then
				local f = sexpr.read_atom(c)
				filled = (f == "solid" or f == "yes")
				sexpr.skip_rest_of_list(c)
			elseif sub == "pts" then
				pts = sexpr.read_pts(c, 0)
			else
				sexpr.skip_rest_of_list(c)
			end
		else
			sexpr.skip_form(c)
		end
	end

	if tag == "fp_line" or tag == "gr_line" then
		local lx1, ly1, lx2, ly2 = x1, y1, x2, y2
		if lx1 == nil or ly1 == nil or lx2 == nil or ly2 == nil then
			return nil
		end
		local wx1, wy1 = xform(fx, fy, cos_a, sin_a, lx1, ly1)
		local wx2, wy2 = xform(fx, fy, cos_a, sin_a, lx2, ly2)
		return {
			kind = "line",
			layer = layer,
			x1 = wx1,
			y1 = wy1,
			x2 = wx2,
			y2 = wy2,
			width = width,
		}
	elseif tag == "fp_rect" or tag == "gr_rect" then
		local lx1, ly1, lx2, ly2 = x1, y1, x2, y2
		if lx1 == nil or ly1 == nil or lx2 == nil or ly2 == nil then
			return nil
		end
		local p1x, p1y = xform(fx, fy, cos_a, sin_a, lx1, ly1)
		local p2x, p2y = xform(fx, fy, cos_a, sin_a, lx2, ly1)
		local p3x, p3y = xform(fx, fy, cos_a, sin_a, lx2, ly2)
		local p4x, p4y = xform(fx, fy, cos_a, sin_a, lx1, ly2)
		return {
			kind = "poly",
			layer = layer,
			pts = { p1x, p1y, p2x, p2y, p3x, p3y, p4x, p4y },
			width = width,
			filled = filled,
			closed = true,
		}
	elseif tag == "fp_circle" or tag == "gr_circle" then
		local lcx, lcy, lx2, ly2 = cx, cy, x2, y2
		if lcx == nil or lcy == nil or lx2 == nil or ly2 == nil then
			return nil
		end
		local wcx, wcy = xform(fx, fy, cos_a, sin_a, lcx, lcy)
		local wex, wey = xform(fx, fy, cos_a, sin_a, lx2, ly2)
		local r = math.sqrt((wex - wcx) * (wex - wcx) + (wey - wcy) * (wey - wcy))
		if r <= 0 then
			return nil
		end
		return {
			kind = "circle",
			layer = layer,
			cx = wcx,
			cy = wcy,
			radius = r,
			width = width,
			filled = filled,
		}
	elseif tag == "fp_arc" or tag == "gr_arc" then
		local lx1, ly1, lxm, lym, lx2, ly2 = x1, y1, xm, ym, x2, y2
		if lx1 == nil or ly1 == nil or lxm == nil or lym == nil or lx2 == nil or ly2 == nil then
			return nil
		end
		local wx1, wy1 = xform(fx, fy, cos_a, sin_a, lx1, ly1)
		local wxm, wym = xform(fx, fy, cos_a, sin_a, lxm, lym)
		local wx2, wy2 = xform(fx, fy, cos_a, sin_a, lx2, ly2)
		local acx, acy, ar, sa, ea, is_line = compute_arc_3pt(wx1, wy1, wxm, wym, wx2, wy2)
		return {
			kind = "arc",
			layer = layer,
			cx = acx,
			cy = acy,
			radius = ar,
			start_angle = sa,
			end_angle = ea,
			x1 = wx1,
			y1 = wy1,
			xm = wxm,
			ym = wym,
			x2 = wx2,
			y2 = wy2,
			width = width,
			is_line = is_line,
		}
	elseif tag == "fp_poly" or tag == "gr_poly" then
		local lpts = pts
		if lpts == nil or #lpts < 4 then
			return nil
		end
		local wpts: { number } = {}
		for i = 1, #lpts - 1, 2 do
			local wx, wy = xform(fx, fy, cos_a, sin_a, lpts[i], lpts[i + 1])
			table.insert(wpts, wx)
			table.insert(wpts, wy)
		end
		return {
			kind = "poly",
			layer = layer,
			pts = wpts,
			width = width,
			filled = filled,
			closed = true,
		}
	end
	return nil
end

local function expand_bbox_with_graphic(b: BBox, g: Graphic)
	if g.kind == "line" then
		bbox_expand_pt(b, g.x1, g.y1)
		bbox_expand_pt(b, g.x2, g.y2)
	elseif g.kind == "circle" then
		bbox_expand_pt(b, g.cx - g.radius, g.cy - g.radius)
		bbox_expand_pt(b, g.cx + g.radius, g.cy + g.radius)
	elseif g.kind == "arc" then
		bbox_expand_pt(b, g.x1, g.y1)
		bbox_expand_pt(b, g.xm, g.ym)
		bbox_expand_pt(b, g.x2, g.y2)
	elseif g.kind == "poly" then
		for i = 1, #g.pts - 1, 2 do
			bbox_expand_pt(b, g.pts[i], g.pts[i + 1])
		end
	end
end

local function pad_layers_classify(layers: { string }, pad_type: string): (boolean, boolean, boolean, boolean)
	local has_f = false
	local has_b = false
	local is_tht = (pad_type == "thru_hole")
	local is_npth = (pad_type == "np_thru_hole")

	for _, l in layers do
		if l == "F.Cu" or l == "*.Cu" or l == "F&B.Cu" then
			has_f = true
		end
		if l == "B.Cu" or l == "*.Cu" or l == "F&B.Cu" then
			has_b = true
		end
	end
	if is_tht and not has_f and not has_b then
		has_f = true
		has_b = true
	end
	return has_f, has_b, is_tht, is_npth
end

type RawProperty = {
	value: string,
	lx: number,
	ly: number,
	has_at: boolean,
}

local function parse_property_or_fp_text(c: sexpr.Cursor): (string?, RawProperty?)
	local key = sexpr.read_atom(c)
	local val = sexpr.read_atom(c) or ""
	local lx = 0
	local ly = 0
	local has_at = false

	while true do
		local b = sexpr.peek_byte(c)
		if b == nil then
			break
		elseif b == B_RPAREN then
			c.pos += 1
			break
		elseif b == B_LPAREN then
			c.pos += 1
			local sub = sexpr.read_atom(c)
			if sub == "at" then
				local ax, ay = read_at(c)
				lx = ax
				ly = ay
				has_at = true
			else
				sexpr.skip_rest_of_list(c)
			end
		else
			sexpr.skip_form(c)
		end
	end

	if not key then
		return nil, nil
	end
	return key, { value = val, lx = lx, ly = ly, has_at = has_at }
end

local function parse_footprint(c: sexpr.Cursor, net_id_to_name: { [number]: string }): Footprint
	local fp_name = sexpr.read_atom(c) or ""
	local layer = "F.Cu"
	local fx = 0
	local fy = 0
	local fangle = 0
	local ref = ""
	local val = ""
	local ref_lx = 0
	local ref_ly = 0
	local has_ref_at = false

	local local_pads: {
		{
			num: string,
			pad_type: string,
			shape: string,
			lx: number,
			ly: number,
			pad_angle: number?,
			w: number,
			h: number,
			drill_w: number,
			drill_h: number,
			roundrect_rratio: number,
			net: string?,
			layers: { string },
		}
	} = {}

	local local_graphics: { Graphic } = {}

	-- Use identity transform during body read, then apply footprint transform once `(at)` is guaranteed known.
	while true do
		local b = sexpr.peek_byte(c)
		if b == nil then
			break
		elseif b == B_RPAREN then
			c.pos += 1
			break
		elseif b == B_LPAREN then
			c.pos += 1
			local sub = sexpr.read_atom(c)
			if sub == "layer" then
				local l = sexpr.read_atom(c)
				if l then
					layer = l
				end
				sexpr.skip_rest_of_list(c)
			elseif sub == "at" then
				fx, fy, fangle = read_at(c)
			elseif sub == "property" then
				local k, prop = parse_property_or_fp_text(c)
				if k and prop then
					if k == "Reference" then
						ref = prop.value
						if prop.has_at then
							ref_lx = prop.lx
							ref_ly = prop.ly
							has_ref_at = true
						end
					elseif k == "Value" then
						val = prop.value
					end
				end
			elseif sub == "fp_text" then
				local k, prop = parse_property_or_fp_text(c)
				if k and prop then
					if k == "reference" and #ref == 0 then
						ref = prop.value
						if prop.has_at then
							ref_lx = prop.lx
							ref_ly = prop.ly
							has_ref_at = true
						end
					elseif k == "value" and #val == 0 then
						val = prop.value
					end
				end
			elseif sub == "pad" then
				local pnum = sexpr.read_atom(c) or ""
				local ptype = sexpr.read_atom(c) or "smd"
				local pshape = sexpr.read_atom(c) or "rect"
				local plx = 0
				local ply = 0
				local pangle: number? = nil
				local psw = 1
				local psh = 1
				local pdw = 0
				local pdh = 0
				local prr = 0.25
				local pnet: string? = nil
				local players: { string } = {}
				while true do
					local pb = sexpr.peek_byte(c)
					if pb == nil then
						break
					elseif pb == B_RPAREN then
						c.pos += 1
						break
					elseif pb == B_LPAREN then
						c.pos += 1
						local psub = sexpr.read_atom(c)
						if psub == "at" then
							local ax, ay = sexpr.read_number(c) or 0, sexpr.read_number(c) or 0
							local ab = sexpr.peek_byte(c)
							if ab ~= nil and ab ~= B_RPAREN and ab ~= B_LPAREN then
								pangle = sexpr.read_number(c)
							end
							plx = ax
							ply = ay
							sexpr.skip_rest_of_list(c)
						elseif psub == "size" then
							psw = sexpr.read_number(c) or 1
							psh = sexpr.read_number(c) or psw
							sexpr.skip_rest_of_list(c)
						elseif psub == "drill" then
							local tok = sexpr.read_atom(c)
							if tok == "oval" then
								pdw = sexpr.read_number(c) or 0
								pdh = sexpr.read_number(c) or pdw
							else
								local d = tonumber(tok)
								if d then
									pdw = d
									pdh = d
								end
							end
							sexpr.skip_rest_of_list(c)
						elseif psub == "roundrect_rratio" then
							local rr = sexpr.read_number(c)
							if rr then
								prr = rr
							end
							sexpr.skip_rest_of_list(c)
						elseif psub == "layers" then
							players = read_string_list(c)
						elseif psub == "net" then
							pnet = read_net_ref(c, net_id_to_name)
						else
							sexpr.skip_rest_of_list(c)
						end
					else
						sexpr.skip_form(c)
					end
				end
				table.insert(local_pads, {
					num = pnum,
					pad_type = ptype,
					shape = pshape,
					lx = plx,
					ly = ply,
					pad_angle = pangle,
					w = psw,
					h = psh,
					drill_w = pdw,
					drill_h = pdh,
					roundrect_rratio = prr,
					net = pnet,
					layers = players,
				})
			elseif sub == "fp_line" or sub == "fp_rect" or sub == "fp_circle" or sub == "fp_arc" or sub == "fp_poly" then
				local g = parse_graphic_body(c, sub, 0, 0, 1, 0, "F.SilkS")
				if g then
					table.insert(local_graphics, g)
				end
			else
				sexpr.skip_rest_of_list(c)
			end
		else
			sexpr.skip_form(c)
		end
	end

	local rad = math.rad(fangle)
	local cos_a = math.cos(rad)
	local sin_a = math.sin(rad)

	local bbox = empty_bbox()
	local pads: { Pad } = {}
	local has_smd = false
	local has_tht = false

	for _, lp in local_pads do
		local wx, wy = xform(fx, fy, cos_a, sin_a, lp.lx, lp.ly)
		local has_f, has_b, is_tht, is_npth = pad_layers_classify(lp.layers, lp.pad_type)
		local pad_ang = if lp.pad_angle ~= nil then lp.pad_angle else fangle
		local p: Pad = {
			num = lp.num,
			pad_type = lp.pad_type,
			shape = lp.shape,
			x = wx,
			y = wy,
			angle = pad_ang,
			w = lp.w,
			h = lp.h,
			drill_w = lp.drill_w,
			drill_h = lp.drill_h,
			roundrect_rratio = lp.roundrect_rratio,
			net = lp.net,
			has_f_cu = has_f,
			has_b_cu = has_b,
			is_tht = is_tht,
			is_npth = is_npth,
		}
		table.insert(pads, p)
		local half_r = math.max(lp.w, lp.h) * 0.5
		bbox_expand_pt(bbox, wx - half_r, wy - half_r)
		bbox_expand_pt(bbox, wx + half_r, wy + half_r)
		if is_tht then
			has_tht = true
		elseif lp.pad_type == "smd" then
			has_smd = true
		end
	end

	local graphics: { Graphic } = {}
	for _, lg in local_graphics do
		local wg: Graphic
		if lg.kind == "line" then
			local wx1, wy1 = xform(fx, fy, cos_a, sin_a, lg.x1, lg.y1)
			local wx2, wy2 = xform(fx, fy, cos_a, sin_a, lg.x2, lg.y2)
			wg = {
				kind = "line",
				layer = lg.layer,
				x1 = wx1,
				y1 = wy1,
				x2 = wx2,
				y2 = wy2,
				width = lg.width,
			}
		elseif lg.kind == "circle" then
			local wcx, wcy = xform(fx, fy, cos_a, sin_a, lg.cx, lg.cy)
			wg = {
				kind = "circle",
				layer = lg.layer,
				cx = wcx,
				cy = wcy,
				radius = lg.radius,
				width = lg.width,
				filled = lg.filled,
			}
		elseif lg.kind == "arc" then
			local wx1, wy1 = xform(fx, fy, cos_a, sin_a, lg.x1, lg.y1)
			local wxm, wym = xform(fx, fy, cos_a, sin_a, lg.xm, lg.ym)
			local wx2, wy2 = xform(fx, fy, cos_a, sin_a, lg.x2, lg.y2)
			local acx, acy, ar, sa, ea, is_line = compute_arc_3pt(wx1, wy1, wxm, wym, wx2, wy2)
			wg = {
				kind = "arc",
				layer = lg.layer,
				cx = acx,
				cy = acy,
				radius = ar,
				start_angle = sa,
				end_angle = ea,
				x1 = wx1,
				y1 = wy1,
				xm = wxm,
				ym = wym,
				x2 = wx2,
				y2 = wy2,
				width = lg.width,
				is_line = is_line,
			}
		else
			local wpts: { number } = {}
			for i = 1, #lg.pts - 1, 2 do
				local wx, wy = xform(fx, fy, cos_a, sin_a, lg.pts[i], lg.pts[i + 1])
				table.insert(wpts, wx)
				table.insert(wpts, wy)
			end
			wg = {
				kind = "poly",
				layer = lg.layer,
				pts = wpts,
				width = lg.width,
				filled = lg.filled,
				closed = lg.closed,
			}
		end
		table.insert(graphics, wg)
		if string.find(wg.layer, "SilkS", 1, true) or string.find(wg.layer, "Fab", 1, true) then
			expand_bbox_with_graphic(bbox, wg)
		end
	end

	if not bbox_valid(bbox) then
		bbox = { min_x = fx - 1, min_y = fy - 1, max_x = fx + 1, max_y = fy + 1 }
	end

	local ref_wx, ref_wy = fx, fy
	if has_ref_at then
		ref_wx, ref_wy = xform(fx, fy, cos_a, sin_a, ref_lx, ref_ly)
	end

	return {
		name = fp_name,
		layer = layer,
		x = fx,
		y = fy,
		angle = fangle,
		reference = ref,
		value = val,
		ref_x = ref_wx,
		ref_y = ref_wy,
		pads = pads,
		graphics = graphics,
		bbox = bbox,
		is_smd = has_smd and not has_tht,
		is_tht = has_tht,
	}
end

local function parse_segment(c: sexpr.Cursor, net_id_to_name: { [number]: string }): TrackSegment?
	local x1: number? = nil
	local y1: number? = nil
	local x2: number? = nil
	local y2: number? = nil
	local width = 0.25
	local layer = "F.Cu"
	local net: string? = nil

	while true do
		local b = sexpr.peek_byte(c)
		if b == nil then
			break
		elseif b == B_RPAREN then
			c.pos += 1
			break
		elseif b == B_LPAREN then
			c.pos += 1
			local sub = sexpr.read_atom(c)
			if sub == "start" then
				x1, y1 = read_xy(c)
			elseif sub == "end" then
				x2, y2 = read_xy(c)
			elseif sub == "width" then
				local w = sexpr.read_number(c)
				if w then
					width = w
				end
				sexpr.skip_rest_of_list(c)
			elseif sub == "layer" then
				local l = sexpr.read_atom(c)
				if l then
					layer = l
				end
				sexpr.skip_rest_of_list(c)
			elseif sub == "net" then
				net = read_net_ref(c, net_id_to_name)
			else
				sexpr.skip_rest_of_list(c)
			end
		else
			sexpr.skip_form(c)
		end
	end

	local lx1, ly1, lx2, ly2 = x1, y1, x2, y2
	if lx1 == nil or ly1 == nil or lx2 == nil or ly2 == nil then
		return nil
	end
	return {
		x1 = lx1,
		y1 = ly1,
		x2 = lx2,
		y2 = ly2,
		width = width,
		layer = layer,
		net = net,
	}
end

local function parse_track_arc(c: sexpr.Cursor, net_id_to_name: { [number]: string }): TrackArc?
	local x1: number? = nil
	local y1: number? = nil
	local xm: number? = nil
	local ym: number? = nil
	local x2: number? = nil
	local y2: number? = nil
	local width = 0.25
	local layer = "F.Cu"
	local net: string? = nil

	while true do
		local b = sexpr.peek_byte(c)
		if b == nil then
			break
		elseif b == B_RPAREN then
			c.pos += 1
			break
		elseif b == B_LPAREN then
			c.pos += 1
			local sub = sexpr.read_atom(c)
			if sub == "start" then
				x1, y1 = read_xy(c)
			elseif sub == "mid" then
				xm, ym = read_xy(c)
			elseif sub == "end" then
				x2, y2 = read_xy(c)
			elseif sub == "width" then
				local w = sexpr.read_number(c)
				if w then
					width = w
				end
				sexpr.skip_rest_of_list(c)
			elseif sub == "layer" then
				local l = sexpr.read_atom(c)
				if l then
					layer = l
				end
				sexpr.skip_rest_of_list(c)
			elseif sub == "net" then
				net = read_net_ref(c, net_id_to_name)
			else
				sexpr.skip_rest_of_list(c)
			end
		else
			sexpr.skip_form(c)
		end
	end

	local lx1, ly1, lxm, lym, lx2, ly2 = x1, y1, xm, ym, x2, y2
	if lx1 == nil or ly1 == nil or lxm == nil or lym == nil or lx2 == nil or ly2 == nil then
		return nil
	end
	local cx, cy, r, sa, ea, is_line = compute_arc_3pt(lx1, ly1, lxm, lym, lx2, ly2)
	return {
		x1 = lx1,
		y1 = ly1,
		xm = lxm,
		ym = lym,
		x2 = lx2,
		y2 = ly2,
		cx = cx,
		cy = cy,
		radius = r,
		start_angle = sa,
		end_angle = ea,
		is_line = is_line,
		width = width,
		layer = layer,
		net = net,
	}
end

local function parse_via(c: sexpr.Cursor, net_id_to_name: { [number]: string }): Via?
	local x: number? = nil
	local y: number? = nil
	local size = 0.8
	local drill = 0.4
	local net: string? = nil

	while true do
		local b = sexpr.peek_byte(c)
		if b == nil then
			break
		elseif b == B_RPAREN then
			c.pos += 1
			break
		elseif b == B_LPAREN then
			c.pos += 1
			local sub = sexpr.read_atom(c)
			if sub == "at" then
				local ax, ay = read_at(c)
				x = ax
				y = ay
			elseif sub == "size" then
				local s = sexpr.read_number(c)
				if s then
					size = s
				end
				sexpr.skip_rest_of_list(c)
			elseif sub == "drill" then
				local d = sexpr.read_number(c)
				if d then
					drill = d
				end
				sexpr.skip_rest_of_list(c)
			elseif sub == "net" then
				net = read_net_ref(c, net_id_to_name)
			else
				sexpr.skip_rest_of_list(c)
			end
		else
			sexpr.skip_form(c)
		end
	end

	local vx, vy = x, y
	if vx == nil or vy == nil then
		return nil
	end
	return {
		x = vx,
		y = vy,
		size = size,
		drill = drill,
		net = net,
	}
end

local function parse_zone(c: sexpr.Cursor, net_id_to_name: { [number]: string }): Zone
	local net: string? = nil
	local layers: { string } = {}
	local is_keepout = false
	local outline: { number } = {}
	local filled_polys: { FilledPoly } = {}

	while true do
		local b = sexpr.peek_byte(c)
		if b == nil then
			break
		elseif b == B_RPAREN then
			c.pos += 1
			break
		elseif b == B_LPAREN then
			c.pos += 1
			local sub = sexpr.read_atom(c)
			if sub == "net" then
				local n = read_net_ref(c, net_id_to_name)
				if n then
					net = n
				end
			elseif sub == "net_name" then
				local nn = sexpr.read_atom(c)
				if nn and #nn > 0 then
					net = nn
				end
				sexpr.skip_rest_of_list(c)
			elseif sub == "layer" then
				local l = sexpr.read_atom(c)
				if l then
					table.insert(layers, l)
				end
				sexpr.skip_rest_of_list(c)
			elseif sub == "layers" then
				local ls = read_string_list(c)
				for _, l in ls do
					table.insert(layers, l)
				end
			elseif sub == "keepout" then
				is_keepout = true
				sexpr.skip_rest_of_list(c)
			elseif sub == "polygon" then
				while true do
					local pb = sexpr.peek_byte(c)
					if pb == nil then
						break
					elseif pb == B_RPAREN then
						c.pos += 1
						break
					elseif pb == B_LPAREN then
						c.pos += 1
						local psub = sexpr.read_atom(c)
						if psub == "pts" then
							outline = sexpr.read_pts(c, 0)
						else
							sexpr.skip_rest_of_list(c)
						end
					else
						sexpr.skip_form(c)
					end
				end
			elseif sub == "filled_polygon" then
				local fp_layer = ""
				local fp_pts: { number }? = nil
				while true do
					local fb = sexpr.peek_byte(c)
					if fb == nil then
						break
					elseif fb == B_RPAREN then
						c.pos += 1
						break
					elseif fb == B_LPAREN then
						c.pos += 1
						local fsub = sexpr.read_atom(c)
						if fsub == "layer" then
							fp_layer = sexpr.read_atom(c) or ""
							sexpr.skip_rest_of_list(c)
						elseif fsub == "pts" then
							-- Pre-filter points closer than 0.2mm (0.04 mm^2) to keep large pours fast.
							fp_pts = sexpr.read_pts(c, 0.04)
						else
							sexpr.skip_rest_of_list(c)
						end
					else
						sexpr.skip_form(c)
					end
				end
				if fp_pts and #fp_pts >= 6 then
					local simplified = sexpr.simplify_polyline(fp_pts, 0.04, 650)
					if #simplified >= 6 then
						table.insert(filled_polys, {
							layer = if #fp_layer > 0 then fp_layer else (layers[1] or "B.Cu"),
							pts = simplified,
						})
					end
				end
			else
				sexpr.skip_rest_of_list(c)
			end
		else
			sexpr.skip_form(c)
		end
	end

	return {
		net = net,
		layers = layers,
		is_keepout = is_keepout,
		outline = outline,
		filled_polygons = filled_polys,
	}
end

local function parse_gr_text(c: sexpr.Cursor): BoardText?
	local txt = sexpr.read_atom(c) or ""
	local x = 0
	local y = 0
	local angle = 0
	local layer = "F.SilkS"
	local size = 1.0
	local hidden = false

	while true do
		local b = sexpr.peek_byte(c)
		if b == nil then
			break
		elseif b == B_RPAREN then
			c.pos += 1
			break
		elseif b == B_LPAREN then
			c.pos += 1
			local sub = sexpr.read_atom(c)
			if sub == "at" then
				x, y, angle = read_at(c)
			elseif sub == "layer" then
				local l = sexpr.read_atom(c)
				if l then
					layer = l
				end
				sexpr.skip_rest_of_list(c)
			elseif sub == "hide" then
				local hv = sexpr.read_atom(c)
				hidden = (hv == nil or hv == "yes")
				sexpr.skip_rest_of_list(c)
			elseif sub == "effects" then
				while true do
					local eb = sexpr.peek_byte(c)
					if eb == nil then
						break
					elseif eb == B_RPAREN then
						c.pos += 1
						break
					elseif eb == B_LPAREN then
						c.pos += 1
						local esub = sexpr.read_atom(c)
						if esub == "hide" then
							local hv = sexpr.read_atom(c)
							hidden = (hv == nil or hv == "yes")
							sexpr.skip_rest_of_list(c)
						elseif esub == "font" then
							while true do
								local fb = sexpr.peek_byte(c)
								if fb == nil then
									break
								elseif fb == B_RPAREN then
									c.pos += 1
									break
								elseif fb == B_LPAREN then
									c.pos += 1
									local fsub = sexpr.read_atom(c)
									if fsub == "size" then
										local s = sexpr.read_number(c)
										if s then
											size = s
										end
									end
									sexpr.skip_rest_of_list(c)
								else
									sexpr.skip_form(c)
								end
							end
						else
							sexpr.skip_rest_of_list(c)
						end
					else
						sexpr.skip_form(c)
					end
				end
			else
				sexpr.skip_rest_of_list(c)
			end
		else
			sexpr.skip_form(c)
		end
	end

	if #txt == 0 then
		return nil
	end
	return {
		text = txt,
		layer = layer,
		x = x,
		y = y,
		angle = angle,
		size = size,
		hidden = hidden,
	}
end

local function parse_layers(c: sexpr.Cursor): ({ LayerDef }, number)
	local layers: { LayerDef } = {}
	local cu_count = 0
	while true do
		local b = sexpr.peek_byte(c)
		if b == nil then
			break
		elseif b == B_RPAREN then
			c.pos += 1
			break
		elseif b == B_LPAREN then
			c.pos += 1
			local id = sexpr.read_number(c)
			local name = sexpr.read_atom(c)
			local kind = sexpr.read_atom(c) or "user"
			local user_name: string? = nil
			local nb = sexpr.peek_byte(c)
			if nb ~= nil and nb ~= B_RPAREN and nb ~= B_LPAREN then
				user_name = sexpr.read_atom(c)
			end
			sexpr.skip_rest_of_list(c)
			if id ~= nil and name then
				table.insert(layers, {
					id = id,
					name = name,
					kind = kind,
					user_name = user_name,
				})
				if string.sub(name, -3) == ".Cu" then
					cu_count += 1
				end
			end
		else
			sexpr.skip_form(c)
		end
	end
	return layers, cu_count
end

function M.parse(src: string): BoardModel?
	local c = sexpr.new(src)
	if not sexpr.consume_lparen(c) then
		return nil
	end
	local root_tag = sexpr.read_atom(c)
	if root_tag ~= "kicad_pcb" then
		return nil
	end

	local version: string? = nil
	local generator: string? = nil
	local generator_version: string? = nil
	local thickness_mm = 1.6
	local paper: string? = nil
	local title: string? = nil
	local rev: string? = nil
	local date: string? = nil
	local company: string? = nil

	local layers: { LayerDef } = {}
	local cu_count = 0
	local net_id_to_name: { [number]: string } = {}
	local footprints: { Footprint } = {}
	local edge_cuts: { Graphic } = {}
	local board_graphics: { Graphic } = {}
	local board_texts: { BoardText } = {}
	local tracks: { TrackSegment } = {}
	local track_arcs: { TrackArc } = {}
	local vias: { Via } = {}
	local zones: { Zone } = {}

	while true do
		local b = sexpr.peek_byte(c)
		if b == nil then
			break
		elseif b == B_RPAREN then
			c.pos += 1
			break
		elseif b == B_LPAREN then
			c.pos += 1
			local tag = sexpr.read_atom(c)
			if tag == "version" then
				version = sexpr.read_atom(c)
				sexpr.skip_rest_of_list(c)
			elseif tag == "generator" then
				generator = sexpr.read_atom(c)
				sexpr.skip_rest_of_list(c)
			elseif tag == "generator_version" then
				generator_version = sexpr.read_atom(c)
				sexpr.skip_rest_of_list(c)
			elseif tag == "paper" then
				paper = sexpr.read_atom(c)
				sexpr.skip_rest_of_list(c)
			elseif tag == "general" then
				while true do
					local gb = sexpr.peek_byte(c)
					if gb == nil then
						break
					elseif gb == B_RPAREN then
						c.pos += 1
						break
					elseif gb == B_LPAREN then
						c.pos += 1
						local gsub = sexpr.read_atom(c)
						if gsub == "thickness" then
							local t = sexpr.read_number(c)
							if t and t > 0 then
								thickness_mm = t
							end
						end
						sexpr.skip_rest_of_list(c)
					else
						sexpr.skip_form(c)
					end
				end
			elseif tag == "title_block" then
				while true do
					local tb = sexpr.peek_byte(c)
					if tb == nil then
						break
					elseif tb == B_RPAREN then
						c.pos += 1
						break
					elseif tb == B_LPAREN then
						c.pos += 1
						local tsub = sexpr.read_atom(c)
						if tsub == "title" then
							title = sexpr.read_atom(c)
						elseif tsub == "rev" then
							rev = sexpr.read_atom(c)
						elseif tsub == "date" then
							date = sexpr.read_atom(c)
						elseif tsub == "company" then
							company = sexpr.read_atom(c)
						end
						sexpr.skip_rest_of_list(c)
					else
						sexpr.skip_form(c)
					end
				end
			elseif tag == "layers" then
				layers, cu_count = parse_layers(c)
			elseif tag == "net" then
				local nid = sexpr.read_number(c)
				local nname = sexpr.read_atom(c)
				sexpr.skip_rest_of_list(c)
				if nid ~= nil and nname and #nname > 0 then
					net_id_to_name[nid] = nname
				end
			elseif tag == "footprint" or tag == "module" then
				table.insert(footprints, parse_footprint(c, net_id_to_name))
			elseif tag == "gr_line" or tag == "gr_rect" or tag == "gr_circle" or tag == "gr_arc" or tag == "gr_poly" then
				local g = parse_graphic_body(c, tag, 0, 0, 1, 0, "F.SilkS")
				if g then
					if g.layer == "Edge.Cuts" then
						table.insert(edge_cuts, g)
					else
						table.insert(board_graphics, g)
					end
				end
			elseif tag == "gr_text" then
				local bt = parse_gr_text(c)
				if bt then
					table.insert(board_texts, bt)
				end
			elseif tag == "segment" then
				local seg = parse_segment(c, net_id_to_name)
				if seg then
					table.insert(tracks, seg)
				end
			elseif tag == "arc" then
				local ta = parse_track_arc(c, net_id_to_name)
				if ta then
					table.insert(track_arcs, ta)
				end
			elseif tag == "via" then
				local v = parse_via(c, net_id_to_name)
				if v then
					table.insert(vias, v)
				end
			elseif tag == "zone" then
				table.insert(zones, parse_zone(c, net_id_to_name))
			else
				sexpr.skip_rest_of_list(c)
			end
		else
			sexpr.skip_form(c)
		end
	end

	-- Aggregate net statistics.
	local nets_by_name: { [string]: NetSummary } = {}
	local function ensure_net(name: string?): NetSummary?
		if not name or #name == 0 then
			return nil
		end
		local existing = nets_by_name[name]
		if existing then
			return existing
		end
		local created: NetSummary = {
			name = name,
			pads = 0,
			tracks = 0,
			vias = 0,
			zones = 0,
			total = 0,
		}
		nets_by_name[name] = created
		return created
	end

	local smd_count = 0
	local tht_count = 0
	local front_fp_count = 0
	local back_fp_count = 0
	local pad_count = 0
	local drill_count = 0

	for _, fp in footprints do
		if fp.is_tht then
			tht_count += 1
		elseif fp.is_smd then
			smd_count += 1
		end
		if fp.layer == "B.Cu" then
			back_fp_count += 1
		else
			front_fp_count += 1
		end
		pad_count += #fp.pads
		for _, p in fp.pads do
			if p.drill_w > 0 then
				drill_count += 1
			end
			local ns = ensure_net(p.net)
			if ns then
				ns.pads += 1
				ns.total += 1
			end
		end
	end

	for _, seg in tracks do
		local ns = ensure_net(seg.net)
		if ns then
			ns.tracks += 1
			ns.total += 1
		end
	end
	for _, ta in track_arcs do
		local ns = ensure_net(ta.net)
		if ns then
			ns.tracks += 1
			ns.total += 1
		end
	end
	for _, v in vias do
		drill_count += 1
		local ns = ensure_net(v.net)
		if ns then
			ns.vias += 1
			ns.total += 1
		end
	end
	for _, z in zones do
		local ns = ensure_net(z.net)
		if ns then
			ns.zones += 1
			ns.total += 1
		end
	end

	local nets: { NetSummary } = {}
	for _, ns in nets_by_name do
		table.insert(nets, ns)
	end
	table.sort(nets, function(a: NetSummary, b: NetSummary): boolean
		if a.total ~= b.total then
			return a.total > b.total
		end
		return a.name < b.name
	end)

	-- Sort footprints naturally by reference designator.
	table.sort(footprints, function(a: Footprint, b: Footprint): boolean
		local pa, na = string.match(a.reference, "^(.-)(%d+)$")
		local pb, nb = string.match(b.reference, "^(.-)(%d+)$")
		if pa and pb and pa == pb and na and nb then
			local ia = tonumber(na)
			local ib = tonumber(nb)
			if ia and ib and ia ~= ib then
				return ia < ib
			end
		end
		return a.reference < b.reference
	end)

	-- Compute board bounding box from Edge.Cuts first, else fallback to all features.
	local board_bbox = empty_bbox()
	local has_edge_cuts = #edge_cuts > 0
	if has_edge_cuts then
		for _, g in edge_cuts do
			expand_bbox_with_graphic(board_bbox, g)
		end
	end
	if not bbox_valid(board_bbox) then
		has_edge_cuts = false
		for _, fp in footprints do
			bbox_expand_pt(board_bbox, fp.bbox.min_x, fp.bbox.min_y)
			bbox_expand_pt(board_bbox, fp.bbox.max_x, fp.bbox.max_y)
		end
		for _, seg in tracks do
			bbox_expand_pt(board_bbox, seg.x1, seg.y1)
			bbox_expand_pt(board_bbox, seg.x2, seg.y2)
		end
		for _, g in board_graphics do
			expand_bbox_with_graphic(board_bbox, g)
		end
	end
	if not bbox_valid(board_bbox) then
		board_bbox = { min_x = 0, min_y = 0, max_x = 50, max_y = 50 }
	end

	local width_mm = math.max(0.1, board_bbox.max_x - board_bbox.min_x)
	local height_mm = math.max(0.1, board_bbox.max_y - board_bbox.min_y)

	return {
		version = version,
		generator = generator,
		generator_version = generator_version,
		thickness_mm = thickness_mm,
		paper = paper,
		title = title,
		rev = rev,
		date = date,
		company = company,
		layers = layers,
		footprints = footprints,
		edge_cuts = edge_cuts,
		board_graphics = board_graphics,
		board_texts = board_texts,
		tracks = tracks,
		track_arcs = track_arcs,
		vias = vias,
		zones = zones,
		nets = nets,
		nets_by_name = nets_by_name,
		board_bbox = board_bbox,
		width_mm = width_mm,
		height_mm = height_mm,
		has_edge_cuts = has_edge_cuts,
		stats = {
			footprint_count = #footprints,
			smd_count = smd_count,
			tht_count = tht_count,
			front_fp_count = front_fp_count,
			back_fp_count = back_fp_count,
			pad_count = pad_count,
			track_count = #tracks,
			arc_track_count = #track_arcs,
			via_count = #vias,
			zone_count = #zones,
			drill_count = drill_count,
			edge_cut_count = #edge_cuts,
			net_count = #nets,
			copper_layer_count = math.max(cu_count, 2),
		},
	}
end

return M

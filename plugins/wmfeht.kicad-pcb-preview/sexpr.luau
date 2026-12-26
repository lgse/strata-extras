--!strict

-- Zero-recursion, low-allocation streaming S-expression cursor parser for KiCad files.

export type Cursor = {
	src: string,
	len: number,
	pos: number,
}

local M = {}

local B_SPACE = 32
local B_TAB = 9
local B_LF = 10
local B_CR = 13
local B_LPAREN = 40
local B_RPAREN = 41
local B_DQUOTE = 34
local B_BSLASH = 92

function M.new(src: string): Cursor
	local pos = 1
	local len = #src
	-- Skip optional UTF-8 BOM (EF BB BF).
	if len >= 3 and string.byte(src, 1) == 0xEF and string.byte(src, 2) == 0xBB and string.byte(src, 3) == 0xBF then
		pos = 4
	end
	return {
		src = src,
		len = len,
		pos = pos,
	}
end

function M.skip_ws(c: Cursor)
	local src = c.src
	local len = c.len
	local pos = c.pos
	while pos <= len do
		local b = string.byte(src, pos)
		if b == B_SPACE or b == B_TAB or b == B_LF or b == B_CR then
			pos += 1
		else
			break
		end
	end
	c.pos = pos
end

function M.peek_byte(c: Cursor): number?
	M.skip_ws(c)
	if c.pos > c.len then
		return nil
	end
	local byte: number? = string.byte(c.src, c.pos)
	return byte
end

function M.consume_lparen(c: Cursor): boolean
	M.skip_ws(c)
	if c.pos <= c.len and string.byte(c.src, c.pos) == B_LPAREN then
		c.pos += 1
		return true
	end
	return false
end

function M.consume_rparen(c: Cursor): boolean
	M.skip_ws(c)
	if c.pos <= c.len and string.byte(c.src, c.pos) == B_RPAREN then
		c.pos += 1
		return true
	end
	return false
end

local function read_quoted(c: Cursor): string
	local src = c.src
	local len = c.len
	local pos = c.pos + 1 -- skip opening quote
	local start = pos
	local parts: { string }? = nil

	while pos <= len do
		local b = string.byte(src, pos)
		if b == B_DQUOTE then
			c.pos = pos + 1
			if parts then
				if pos > start then
					table.insert(parts, string.sub(src, start, pos - 1))
				end
				return table.concat(parts)
			end
			return string.sub(src, start, pos - 1)
		elseif b == B_BSLASH then
			if not parts then
				parts = {}
			end
			if pos > start then
				table.insert(parts :: { string }, string.sub(src, start, pos - 1))
			end
			pos += 1
			if pos <= len then
				local esc = string.byte(src, pos)
				if esc == 110 then -- 'n'
					table.insert(parts :: { string }, "\n")
				elseif esc == 116 then -- 't'
					table.insert(parts :: { string }, "\t")
				elseif esc == 114 then -- 'r'
					table.insert(parts :: { string }, "\r")
				else
					table.insert(parts :: { string }, string.char(esc))
				end
				pos += 1
			end
			start = pos
		else
			pos += 1
		end
	end

	c.pos = len + 1
	if parts then
		if pos > start then
			table.insert(parts, string.sub(src, start, pos - 1))
		end
		return table.concat(parts)
	end
	return string.sub(src, start, pos - 1)
end

function M.read_atom(c: Cursor): string?
	M.skip_ws(c)
	if c.pos > c.len then
		return nil
	end
	local b = string.byte(c.src, c.pos)
	if b == B_LPAREN or b == B_RPAREN then
		return nil
	end
	if b == B_DQUOTE then
		return read_quoted(c)
	end
	local src = c.src
	local len = c.len
	local start = c.pos
	local pos = start
	while pos <= len do
		local ch = string.byte(src, pos)
		if ch == B_SPACE or ch == B_TAB or ch == B_LF or ch == B_CR or ch == B_LPAREN or ch == B_RPAREN then
			break
		end
		pos += 1
	end
	c.pos = pos
	return string.sub(src, start, pos - 1)
end

function M.read_number(c: Cursor): number?
	local tok = M.read_atom(c)
	if not tok then
		return nil
	end
	return tonumber(tok)
end

-- Skips one complete form (atom or balanced parenthesized list) without allocations.
function M.skip_form(c: Cursor)
	M.skip_ws(c)
	local src = c.src
	local len = c.len
	local pos = c.pos
	if pos > len then
		return
	end
	local b = string.byte(src, pos)
	if b == B_RPAREN then
		return
	end
	if b == B_DQUOTE then
		pos += 1
		while pos <= len do
			local ch = string.byte(src, pos)
			if ch == B_BSLASH then
				pos += 2
			elseif ch == B_DQUOTE then
				pos += 1
				break
			else
				pos += 1
			end
		end
		c.pos = math.min(pos, len + 1)
		return
	end
	if b ~= B_LPAREN then
		while pos <= len do
			local ch = string.byte(src, pos)
			if ch == B_SPACE or ch == B_TAB or ch == B_LF or ch == B_CR or ch == B_LPAREN or ch == B_RPAREN then
				break
			end
			pos += 1
		end
		c.pos = pos
		return
	end

	local depth = 1
	pos += 1
	while pos <= len and depth > 0 do
		local ch = string.byte(src, pos)
		if ch == B_LPAREN then
			depth += 1
			pos += 1
		elseif ch == B_RPAREN then
			depth -= 1
			pos += 1
		elseif ch == B_DQUOTE then
			pos += 1
			while pos <= len do
				local qch = string.byte(src, pos)
				if qch == B_BSLASH then
					pos += 2
				elseif qch == B_DQUOTE then
					pos += 1
					break
				else
					pos += 1
				end
			end
		else
			pos += 1
		end
	end
	c.pos = math.min(pos, len + 1)
end

-- Skips remaining elements in the current list and consumes its closing ')'.
function M.skip_rest_of_list(c: Cursor)
	local src = c.src
	local len = c.len
	local pos = c.pos
	local depth = 1
	while pos <= len and depth > 0 do
		local ch = string.byte(src, pos)
		if ch == B_LPAREN then
			depth += 1
			pos += 1
		elseif ch == B_RPAREN then
			depth -= 1
			pos += 1
		elseif ch == B_DQUOTE then
			pos += 1
			while pos <= len do
				local qch = string.byte(src, pos)
				if qch == B_BSLASH then
					pos += 2
				elseif qch == B_DQUOTE then
					pos += 1
					break
				else
					pos += 1
				end
			end
		else
			pos += 1
		end
	end
	c.pos = math.min(pos, len + 1)
end

-- Computes circumcircle arc from 3 points and appends sampled chord points (excluding start).
local function append_arc_points(
	out: { number },
	x1: number,
	y1: number,
	xm: number,
	ym: number,
	x2: number,
	y2: number,
	steps: number
)
	local ax = x1
	local ay = y1
	local bx = xm
	local by = ym
	local cx = x2
	local cy = y2

	local d = 2 * (ax * (by - cy) + bx * (cy - ay) + cx * (ay - by))
	if math.abs(d) < 1e-9 then
		table.insert(out, x2)
		table.insert(out, y2)
		return
	end

	local a2 = ax * ax + ay * ay
	local b2 = bx * bx + by * by
	local c2 = cx * cx + cy * cy
	local ux = (a2 * (by - cy) + b2 * (cy - ay) + c2 * (ay - by)) / d
	local uy = (a2 * (cx - bx) + b2 * (ax - cx) + c2 * (bx - ax)) / d
	local r = math.sqrt((ax - ux) * (ax - ux) + (ay - uy) * (ay - uy))
	if r <= 0 or r > 1e5 or r ~= r then
		table.insert(out, x2)
		table.insert(out, y2)
		return
	end

	local a1 = math.atan2(ay - uy, ax - ux)
	local am = math.atan2(by - uy, bx - ux)
	local a3 = math.atan2(cy - uy, cx - ux)

	-- Determine sweep direction so arc passes through mid angle.
	local TWO_PI = math.pi * 2
	local sweep_ccw = (a3 - a1) % TWO_PI
	local mid_ccw = (am - a1) % TWO_PI
	local sweep = if mid_ccw <= sweep_ccw then sweep_ccw else sweep_ccw - TWO_PI

	for i = 1, steps do
		local t = i / steps
		local theta = a1 + sweep * t
		table.insert(out, ux + r * math.cos(theta))
		table.insert(out, uy + r * math.sin(theta))
	end
end

-- Parses the interior of a `(pts ...)` list into a flat `{ x1, y1, x2, y2, ... }` array.
-- Assumes the opening `(` and tag `pts` have already been consumed; consumes closing `)`.
function M.read_pts(c: Cursor, min_dist_sq: number?): { number }
	local pts: { number } = {}
	local min_sq = min_dist_sq or 0
	local last_x: number? = nil
	local last_y: number? = nil

	while true do
		local b = M.peek_byte(c)
		if b == nil then
			break
		end
		if b == B_RPAREN then
			c.pos += 1
			break
		end
		if b == B_LPAREN then
			c.pos += 1
			local tag = M.read_atom(c)
			if tag == "xy" then
				local x = M.read_number(c)
				local y = M.read_number(c)
				M.skip_rest_of_list(c)
				if x and y then
					local keep = true
					if min_sq > 0 and last_x and last_y then
						local dx = x - last_x
						local dy = y - last_y
						if dx * dx + dy * dy < min_sq then
							keep = false
						end
					end
					if keep then
						table.insert(pts, x)
						table.insert(pts, y)
						last_x = x
						last_y = y
					end
				end
			elseif tag == "arc" then
				local sx: number? = nil
				local sy: number? = nil
				local mx: number? = nil
				local my: number? = nil
				local ex: number? = nil
				local ey: number? = nil
				while true do
					local ab = M.peek_byte(c)
					if ab == nil then
						break
					elseif ab == B_RPAREN then
						c.pos += 1
						break
					elseif ab == B_LPAREN then
						c.pos += 1
						local atag = M.read_atom(c)
						if atag == "start" then
							sx = M.read_number(c)
							sy = M.read_number(c)
						elseif atag == "mid" then
							mx = M.read_number(c)
							my = M.read_number(c)
						elseif atag == "end" then
							ex = M.read_number(c)
							ey = M.read_number(c)
						end
						M.skip_rest_of_list(c)
					else
						M.skip_form(c)
					end
				end
				if sx and sy and mx and my and ex and ey then
					if not last_x or not last_y or (sx - last_x) * (sx - last_x) + (sy - last_y) * (sy - last_y) >= 1e-6 then
						table.insert(pts, sx)
						table.insert(pts, sy)
					end
					append_arc_points(pts, sx, sy, mx, my, ex, ey, 8)
					last_x = ex
					last_y = ey
				end
			else
				M.skip_rest_of_list(c)
			end
		else
			M.skip_form(c)
		end
	end

	return pts
end

local function perp_dist_sq(px: number, py: number, ax: number, ay: number, bx: number, by: number): number
	local dx = bx - ax
	local dy = by - ay
	local len_sq = dx * dx + dy * dy
	if len_sq < 1e-12 then
		local ex = px - ax
		local ey = py - ay
		return ex * ex + ey * ey
	end
	local t = ((px - ax) * dx + (py - ay) * dy) / len_sq
	if t < 0 then
		t = 0
	elseif t > 1 then
		t = 1
	end
	local cx = ax + t * dx
	local cy = ay + t * dy
	local ex = px - cx
	local ey = py - cy
	return ex * ex + ey * ey
end

-- Iterative Ramer-Douglas-Peucker simplification for flat `{ x1, y1, ... }` polylines.
function M.simplify_polyline(pts: { number }, tolerance: number, max_points: number): { number }
	local count = math.floor(#pts / 2)
	if count <= 3 then
		return pts
	end
	if count <= max_points and tolerance <= 0 then
		return pts
	end

	local tol = tolerance
	for _ = 1, 6 do
		local tol_sq = tol * tol
		local keep: { boolean } = table.create(count, false)
		keep[1] = true
		keep[count] = true

		local stack: { number } = { 1, count }
		while #stack > 0 do
			local hi = table.remove(stack) :: number
			local lo = table.remove(stack) :: number
			if hi - lo <= 1 then
				continue
			end
			local ax = pts[(lo - 1) * 2 + 1]
			local ay = pts[(lo - 1) * 2 + 2]
			local bx = pts[(hi - 1) * 2 + 1]
			local by = pts[(hi - 1) * 2 + 2]

			local max_d = -1
			local max_idx = lo
			for i = lo + 1, hi - 1 do
				local px = pts[(i - 1) * 2 + 1]
				local py = pts[(i - 1) * 2 + 2]
				local d = perp_dist_sq(px, py, ax, ay, bx, by)
				if d > max_d then
					max_d = d
					max_idx = i
				end
			end

			if max_d > tol_sq then
				keep[max_idx] = true
				table.insert(stack, lo)
				table.insert(stack, max_idx)
				table.insert(stack, max_idx)
				table.insert(stack, hi)
			end
		end

		local out: { number } = {}
		local kept_count = 0
		for i = 1, count do
			if keep[i] then
				table.insert(out, pts[(i - 1) * 2 + 1])
				table.insert(out, pts[(i - 1) * 2 + 2])
				kept_count += 1
			end
		end

		if kept_count <= max_points then
			return out
		end
		tol = math.max(tol * 2, 0.05)
	end

	-- Hard stride cap fallback if polygon is extraordinarily jagged.
	local step = math.ceil(count / max_points)
	local out: { number } = {}
	for i = 1, count, step do
		table.insert(out, pts[(i - 1) * 2 + 1])
		table.insert(out, pts[(i - 1) * 2 + 2])
	end
	return out
end

return M

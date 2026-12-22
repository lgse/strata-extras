--!nonstrict
-- Runs the plugin against a stand-in for Strata's API. See scripts/plugin_tests.py.

local plugin = require("../entry")
local env = getfenv(plugin.preview)

local PNG = "\137PNG\r\n\26\n" .. string.rep("\0", 25)

-- What Strata returns at most for one read, whatever was asked for.
local READ_LIMIT = 4 * 1024 * 1024

type Host = { bytes: string, run: ((any) -> any)?, calls: { any } }

local function use(host: Host)
	env.strata = {
		file = {
			read_bytes = function(offset: number, len: number)
				return buffer.fromstring(string.sub(host.bytes, offset + 1, offset + math.min(len, READ_LIMIT)))
			end,
		},
		process = {
			run = function(request)
				table.insert(host.calls, request)
				assert(host.run, "no program is installed")
				return host.run(request)
			end,
		},
		i18n = {
			tr = function(key: string)
				return key
			end,
		},
	}
	env.ui = {
		simple_preview = function(spec)
			return spec
		end,
	}
end

local function image(width: number, height: number, pixels: string): string
	return "farbfeld" .. string.pack(">I4I4", width, height) .. pixels
end

local function open(size: number, config: { [string]: any }?)
	return plugin.preview({ file = { size = size }, config = config or {} })
end

local function converted()
	return { exit_code = 0, timed_out = false, stdout_bytes = buffer.fromstring(PNG) }
end

local function find(rows, label: string)
	for _, row in rows do
		if row.label == label then
			return row
		end
	end
	return nil
end

local function has_pair(args: { string }, first: string, second: string): boolean
	local at = table.find(args, first)
	return at ~= nil and args[at + 1] == second
end

local tests = {}

function tests.draws_a_thumbnail_with_imagemagick()
	local host: Host = { bytes = image(1920, 1080, string.rep("\0", 32)), run = converted, calls = {} }
	use(host)
	assert(plugin.can_preview({}))
	local shown = open(16 + 1920 * 1080 * 8)
	assert(buffer.tostring(shown.image.png_bytes) == PNG)
	assert(shown.image.zoomable)
	assert(find(shown.badges, "magick") and find(shown.badges, "Thumbnail"))
	assert(find(shown.info, "DIMENSIONS").value == "1920 × 1080 px")
	assert(find(shown.info, "DECODER").value == "magick (sandboxed)")
	assert(#shown.notices == 0)

	local request = host.calls[1]
	assert(request.program == "magick" and request.binary)
	assert(request.args[1] == "farbfeld:{file}" and request.args[#request.args] == "png:-")
end

function tests.follows_its_settings()
	local host: Host = { bytes = image(1920, 1080, ""), run = converted, calls = {} }
	use(host)
	local config = { alpha_mode = "opaque", max_preview_edge = 512, show_metadata = false }
	local shown = open(16 + 1920 * 1080 * 8, config)
	assert(#shown.info == 0)
	assert(find(shown.badges, "Opaque view").tone == "warning")
	local args = host.calls[1].args
	assert(has_pair(args, "-alpha", "off") and has_pair(args, "-thumbnail", "512x512>"))
end

function tests.falls_back_to_ff2png()
	local bytes = image(4, 4, string.rep("\255", 4 * 4 * 8))
	local host: Host = { bytes = bytes, calls = {} }
	host.run = function(request)
		assert(request.program == "ff2png", "not found")
		assert(request.binary and buffer.tostring(request.stdin) == bytes)
		return converted()
	end
	use(host)
	local shown = open(#bytes)
	assert(buffer.tostring(shown.image.png_bytes) == PNG)
	assert(find(shown.badges, "ff2png") and not find(shown.badges, "Thumbnail"))
end

function tests.gives_ff2png_only_files_it_can_read_whole()
	for _, case in { { size = READ_LIMIT, drawn = true }, { size = READ_LIMIT + 1, drawn = false } } do
		local host: Host = { bytes = image(4, 4, string.rep("\255", case.size - 16)), calls = {} }
		host.run = function(request)
			assert(request.program == "ff2png", "not found")
			assert(buffer.len(request.stdin) == case.size)
			return converted()
		end
		use(host)
		local shown = open(case.size)
		assert((shown.image ~= nil) == case.drawn, case.size)
		assert(host.calls[#host.calls].program == if case.drawn then "ff2png" else "convert")
	end
end

function tests.shows_the_header_without_a_decoder()
	local bytes = image(4, 4, string.rep("\255", 4 * 4 * 8))
	use({ bytes = bytes, calls = {} })
	local shown = open(#bytes)
	assert(shown.image == nil)
	assert(find(shown.info, "PIXEL COUNT").value == "16")
	assert(#shown.notices == 1 and string.find(shown.notices[1], "ImageMagick", 1, true))
end

function tests.says_when_the_file_is_cut_short()
	use({ bytes = image(100, 100, ""), run = converted, calls = {} })
	local shown = open(16)
	assert(#shown.notices == 1 and string.find(shown.notices[1], "smaller than", 1, true))
end

function tests.leaves_other_files_alone()
	local other_magic = "FARBFELD" .. string.pack(">I4I4", 4, 4)
	for _, bytes in { "not farbfeld data", "farbfeld", other_magic, image(0, 4, ""), image(70000, 4, "") } do
		use({ bytes = bytes, run = converted, calls = {} })
		assert(open(#bytes) == nil, bytes)
	end
	use({ bytes = "not farbfeld data", calls = {} })
	assert(not plugin.can_preview({}))
end

for name, test in tests do
	test()
	print("ok", name)
end

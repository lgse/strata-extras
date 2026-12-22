--!nonstrict
-- Runs the plugin against a stand-in for Strata's API. See scripts/plugin_tests.py.

local plugin = require("../entry")
local env = getfenv(plugin.sidebar_items)

local PRIMARY = "/run/tailscale/tailscaled.sock"
local FALLBACK = "/var/run/tailscale/tailscaled.sock"

type Answer = (any) -> any

-- Refreshes the section once. `answer` stands in for tailscaled: it returns a response or raises.
local function refresh(answer: Answer, config: { [string]: any }?, prefix: string?)
	local calls = {}
	env.strata = {
		unix_http = {
			get = function(request)
				table.insert(calls, request)
				return answer(request)
			end,
		},
		json = {
			decode = function(body)
				assert(type(body) == "table", "invalid JSON")
				return body
			end,
		},
		config = {
			get = function()
				return config or {}
			end,
		},
		i18n = {
			tr = function(key: string)
				return (prefix or "") .. key
			end,
		},
		log = { warn = function() end },
	}
	local snapshot = plugin.sidebar_items({ trigger = "startup" })
	assert(#snapshot.sections == 1 and snapshot.sections[1].id == "tailscale")
	return snapshot.sections[1], calls
end

-- A decoded body stands for its JSON.
local function body(status: any, truncated: boolean?): Answer
	return function()
		return { status = 200, body = status, truncated = truncated == true }
	end
end

local function running(peers: { [string]: any }, this: any?): Answer
	return body({ BackendState = "Running", Self = this, Peer = peers })
end

local function peer(id: string, name: string, os: string, ips: { string }, more: { [string]: any }?)
	local made: { [string]: any } = {
		ID = id,
		HostName = name,
		DNSName = name .. ".tail1.ts.net.",
		OS = os,
		TailscaleIPs = ips,
		Online = true,
	}
	for key, value in more or {} do
		made[key] = value
	end
	return made
end

local function equal(found: { any }, expected: { any }, what: string)
	local shown = table.concat(found, ", ")
	assert(shown == table.concat(expected, ", "), what .. ": " .. shown)
end

local function each(items, field: string)
	local values = {}
	for _, item in items do
		table.insert(values, item[field])
	end
	return values
end

local function find(section, id: string)
	for _, item in section.items do
		if item.id == id then
			return item
		end
	end
	error(id .. " is not listed")
end

local function has_uri(section, id: string, uri: string)
	local found = find(section, id).uri
	assert(found == uri, id .. ": " .. found)
end

local tests = {}

local function fleet(): { [string]: any }
	return {
		z = peer("nLinux", "z-server", "linux", { "100.64.0.10", "fd7a:115c:a1e0::10" }),
		m = peer("nMac", "Alpha-Mac", "macOS", { "100.64.0.11" }),
		w = peer("nWin", "win-desk", "windows", { "100.64.0.12" }, { Online = false }),
		i = peer("nPhone", "iphone", "iOS", { "100.64.0.13" }, { Expired = true }),
		a = peer("nAndroid", "pixel", "android", { "100.64.0.14" }, { Online = "unknown" }),
		b = peer("nBsd", "bsd-gw", "FreeBSD", { "100.64.0.15" }),
		o = peer("nOther", "nas", "illumos", {}),
	}
end

function tests.lists_devices_online_first()
	local section = refresh(running(fleet(), peer("nSelf", "local-box", "linux", { "100.64.0.1" })))
	assert(section.error_text == nil)
	local order = { "Alpha-Mac", "bsd-gw", "nas", "z-server", "iphone", "pixel", "win-desk" }
	equal(each(section.items, "label"), order, "order")

	local by_name = refresh(running(fleet()), { sort_by = "name" })
	order = { "Alpha-Mac", "bsd-gw", "iphone", "nas", "pixel", "win-desk", "z-server" }
	equal(each(by_name.items, "label"), order, "order by name")
end

function tests.describes_an_online_device()
	local linux = find(refresh(running(fleet())), "nLinux")
	assert(linux.icon == "terminal" and not linux.disabled)
	assert(linux.subtitle == "100.64.0.10 · linux · Online", linux.subtitle)
	assert(linux.uri == "sftp://z-server.tail1.ts.net/", linux.uri)
	equal(linux.match_uris, { "sftp://100.64.0.10/", "sftp://[fd7a:115c:a1e0::10]/" }, "match_uris")
	assert(linux.badge.dot and linux.badge.tone == "success")
	equal(each(linux.actions, "id"), { "copy_ip", "copy_sftp", "refresh" }, "actions")
	assert(linux.actions[1].text == "100.64.0.10" and linux.actions[2].text == linux.uri)
end

function tests.describes_the_others()
	local section = refresh(running(fleet()))
	for id, icon in { nMac = "monitor", nWin = "monitor", nBsd = "terminal", nPhone = "smartphone", nAndroid = "smartphone", nOther = "network" } do
		assert(find(section, id).icon == icon, id)
	end
	for id, subtitle in {
		nPhone = "100.64.0.13 · iOS · Expired",
		nAndroid = "100.64.0.14 · android · Offline",
		nWin = "100.64.0.12 · windows · Offline",
	} do
		local item = find(section, id)
		assert(item.subtitle == subtitle, item.subtitle)
		assert(item.disabled and item.badge.tone == "muted")
		assert(item.actions[1].id == "connect_anyway" and item.actions[1].uri == item.uri)
	end
	local without_address = find(section, "nOther")
	assert(without_address.subtitle == "illumos · Online")
	equal(each(without_address.actions, "id"), { "copy_sftp", "refresh" }, "actions")
end

function tests.leaves_out_what_the_settings_and_tailscale_hide()
	local keys = { "ssh-ed25519 AAAA" }
	local server = { "tag:server" }
	local function tagged(more: { [string]: any }?)
		local fields: { [string]: any } = { Tags = server, sshHostKeys = keys }
		for key, value in more or {} do
			fields[key] = value
		end
		return fields
	end
	local peers = {
		k1 = peer("nSharee", "funnel", "linux", { "100.64.0.2" }, tagged({ ShareeNode = true })),
		k2 = peer("nMullvadTag", "se-got", "linux", { "100.64.0.3" }, tagged({ Tags = { "TAG:MULLVAD-EXIT-NODE", "tag:server" } })),
		k3 = peer("nMullvadDns", "us-nyc", "linux", { "100.64.0.4" }, tagged({ DNSName = "us-nyc.mullvad.ts.net." })),
		k4 = peer("nServerOnline", "prod-api", "linux", { "100.64.0.5" }, tagged()),
		k5 = peer("nServerNoSsh", "db-box", "linux", { "100.64.0.6" }, { Tags = server }),
		k6 = peer("nServerOffline", "backup-box", "linux", { "100.64.0.7" }, tagged({ Online = false })),
		k7 = peer("nServerExpired", "old-box", "linux", { "100.64.0.8" }, tagged({ Expired = true })),
		k8 = peer("nHidden", "secret-box", "linux", { "100.64.0.9" }, tagged()),
		k9 = peer("nOtherTag", "ci-box", "linux", { "100.64.0.20" }, tagged({ Tags = { "tag:ci" } })),
	}
	local this = peer("nSelf", "my-laptop", "linux", { "100.64.0.1" }, { Tags = { "tag:dev" }, sshHostKeys = keys })
	local section = refresh(running(peers, this), {
		default_username = "ops",
		default_port = 2200,
		default_path = "/srv",
		show_offline = false,
		show_self = true,
		ssh_only = true,
		tag_filter = { "  TAG:Server  ", "tag:dev" },
		device_overrides = {
			{ device = "   ", hidden = true },
			{ device = "100.64.0.9", hidden = true },
			{ device = "PROD-API", username = "deploy", port = 0, path = "/var/www" },
			{ device = "my-laptop.tail1.ts.net", username = "me", port = 2222, path = "/home/me" },
		},
	})
	equal(each(section.items, "id"), { "nSelf", "nServerOnline" }, "listed")
	has_uri(section, "nServerOnline", "sftp://deploy@prod-api.tail1.ts.net:2200/var/www")
	has_uri(section, "nSelf", "sftp://me@my-laptop.tail1.ts.net:2222/home/me")
end

function tests.never_uses_a_host_name_as_the_address()
	local unnamed = { DNSName = "" }
	local peers = {
		a = peer("nV6Only", "ipv6 box", "linux", { "fd7a:115c:a1e0::1" }, unnamed),
		b = peer("nNoDns", "My Laptop With Spaces", "macOS", { "100.64.0.25", "fd7a:115c:a1e0::25" }, unnamed),
		c = peer("nHostOnly", "Unresolvable Name", "linux", {}, unnamed),
		d = peer("node/with spaces?bad", "encode-host", "openbsd", { "100.64.0.30" }),
	}
	local override = { device = "My Laptop With Spaces", username = "-oProxyCommand=id", port = 2222, path = "   " }
	local section = refresh(running(peers), {
		default_username = "alice smith",
		default_path = "srv/my data/./skip/../logs",
		default_port = 22,
		device_overrides = { override },
	})
	assert(#section.items == 3)
	has_uri(section, "nV6Only", "sftp://alice%20smith@[fd7a:115c:a1e0::1]/srv/my%20data/logs")
	has_uri(section, "nNoDns", "sftp://100.64.0.25:2222/srv/my%20data/logs")
	has_uri(section, "node-with-spaces-bad", "sftp://alice%20smith@encode-host.tail1.ts.net/srv/my%20data/logs")

	local by_address = refresh(running(peers), {
		address_mode = "tailscale_ip",
		default_username = "ops+dev%1",
		default_path = "   ",
	})
	has_uri(by_address, "node-with-spaces-bad", "sftp://ops%2Bdev%251@100.64.0.30/")
end

function tests.drops_unsafe_names_addresses_and_paths()
	local names = { nColon = "alice:secret", nSemi = "alice;param=1", nSlash = "alice/sub", nAt = "alice@evil.com" }
	local peers = {
		mixed = peer("nMixed", "good-dns", "linux", { ":::", "1::2::3", "deadbeef:1", ":1", "1:", "fd7a:115c::2" }),
		broken = peer("nBroken", "broken", "linux", { ":::", "1::2::3", "1:2:3:4:5:6:7::8" }, { DNSName = "" }),
	}
	local overrides = {}
	for id, username in names do
		peers[id] = peer(id, string.lower(id), "linux", { "100.64.0.41" })
		table.insert(overrides, { device = id, username = username })
	end
	local section = refresh(running(peers), {
		address_mode = "tailscale_ip",
		default_path = "../../../dir//café\\a?b#c",
		device_overrides = overrides,
	})
	assert(#section.items == 5, "a device without a usable address is not listed")
	has_uri(section, "nMixed", "sftp://[fd7a:115c::2]/dir/caf%C3%A9%5Ca%3Fb%23c")
	for id in names do
		has_uri(section, id, "sftp://100.64.0.41/dir/caf%C3%A9%5Ca%3Fb%23c")
	end

	local too_long = refresh(running(peers), { default_path = "/" .. string.rep("a", 1024) })
	assert(#too_long.items == 0)
end

function tests.tries_the_other_socket_only_when_the_first_is_missing()
	local found, calls = refresh(function(request)
		assert(request.path == "/localapi/v0/status" and request.host == "local-tailscaled.sock")
		assert(request.timeout_ms == 2000)
		if request.socket == PRIMARY then
			error("not found: " .. PRIMARY)
		end
		return running({ k = peer("nFallback", "fb", "linux", { "100.64.0.99" }) })(request)
	end)
	assert(#found.items == 1)
	equal(each(calls, "socket"), { PRIMARY, FALLBACK }, "sockets")

	local missing
	missing, calls = refresh(function(request)
		error("not found: " .. request.socket)
	end)
	assert(#missing.items == 0 and missing.error_text == nil and #calls == 2)

	for _, answer in
		{
			function()
				error("connection timed out")
			end,
			function()
				return { status = 500, body = "internal error", truncated = false }
			end,
		} :: { Answer }
	do
		local failed
		failed, calls = refresh(answer)
		assert(failed.error_text == "Tailscale status unavailable")
		equal(each(calls, "socket"), { PRIMARY }, "sockets")
	end
end

function tests.says_why_there_is_no_list()
	local denied = "Permission denied reading Tailscale status"
	local cases: { { answer: Answer, says: string? } } = {
		{
			answer = function()
				error("denied: permission denied on socket")
			end,
			says = denied,
		},
		{
			answer = function()
				return { status = 403, body = "forbidden", truncated = false }
			end,
			says = denied,
		},
		{ answer = body({}, true), says = "Tailscale status response was too large" },
		{ answer = body("{bad json"), says = "Tailscale status unavailable" },
		{ answer = body({ BackendState = "Stopped" }), says = "Tailscale is stopped" },
		{ answer = body({ BackendState = "NeedsLogin" }), says = "Tailscale needs login" },
		{ answer = body({ BackendState = "Starting" }), says = "Tailscale is starting" },
		{ answer = body({ BackendState = "NoState" }), says = "Tailscale is starting" },
		{ answer = body({ BackendState = "InUseOtherUser" }), says = "Tailscale status unavailable" },
		{ answer = body({ BackendState = "Running" }), says = nil },
	}
	for _, case in cases do
		local section, calls = refresh(case.answer, nil, "[tr]")
		assert(#section.items == 0 and #calls == 1)
		assert(section.error_text == (case.says and "[tr]" .. case.says), section.error_text)
	end
end

function tests.translates_states_and_actions()
	local section = refresh(
		running({
			a = peer("nOn", "on", "linux", { "100.64.0.1" }),
			b = peer("nOff", "off", "linux", { "100.64.0.2" }, { Online = false }),
			c = peer("nExp", "exp", "linux", { "100.64.0.3" }, { Expired = true }),
		}),
		nil,
		"L:"
	)
	assert(find(section, "nOn").subtitle == "100.64.0.1 · linux · L:Online")
	local labels = { "L:Copy Tailscale IP", "L:Copy SFTP address", "L:Refresh" }
	equal(each(find(section, "nOn").actions, "label"), labels, "labels")
	assert(find(section, "nOff").subtitle == "100.64.0.2 · linux · L:Offline")
	assert(find(section, "nExp").subtitle == "100.64.0.3 · linux · L:Expired")
	assert(find(section, "nExp").actions[1].label == "L:Connect anyway")
end

for name, test in tests do
	test()
	print("ok", name)
end

# Tailscale SFTP

Lists the devices of your [Tailscale](https://tailscale.com) network in
[Strata](https://github.com/lgse/strata)'s sidebar. Choosing one opens its files over
SFTP.

Up to 1.5.0, Strata came with this plugin. It keeps its id, so your settings
for it still apply.

- Online devices come first. Offline ones are dimmed, and can still be tried with
  **Connect anyway** in their menu.
- The menu also copies a device's Tailscale IP or SFTP address.
- Mullvad exit nodes are left out, and so are devices listed only because you
  shared one of yours with their owner.
- Nothing is shown while Tailscale is not installed. When it is stopped or needs a
  login, the section says so.

## Requirements

- Tailscale, running and connected
- An SSH server with SFTP on the devices you open

## What it asks for

- To read `/localapi/v0/status` from Tailscale's local socket,
  `/run/tailscale/tailscaled.sock` or `/var/run/tailscale/tailscaled.sock`. It sends
  nothing else and changes nothing.
- To copy to the clipboard when you choose a copy action.

## Settings

The user name, port and folder to open, for all devices or one; MagicDNS name or
Tailscale IP; and which devices to list: offline ones, this one, only those with
Tailscale SSH, or only those with some tags.

## Try it

1. Turn the plugin on in **Settings → Plugins**. **TAILSCALE** appears in the sidebar.
2. Choose a device that runs an SSH server.

Run the tests with `python3 scripts/plugin_tests.py` from the repository's root.

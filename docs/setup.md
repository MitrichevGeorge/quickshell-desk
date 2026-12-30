# Setup

Run `./install` from a terminal as your desktop user. The installer uses Python 3.10+ and curses. The full setup needs a running Hyprland session, a regular user-owned `$XDG_CONFIG_HOME/hypr/hyprland.lua` and a QuickShell build with Wayland, Hyprland, Bluetooth, PipeWire and Qt Quick Controls.

Tested on Arch Linux with Hyprland 0.57.2 and QuickShell 0.3.2. The installer checks the session and loads a small QML module probe. A missing optional tool disables or limits the corresponding feature.

## Installation modes

| Command | Effect |
| --- | --- |
| `./install --check` | Preview paths, conflicts and missing tools. Exit 1 if blocked. |
| `./install --packages --calendar` | Open the installer with package and calendar setup selected. |
| `./install --files-only` | Copy the shell without editing Hyprland or launching Desk. Requires QuickShell. |
| `./install --no-keys --no-autostart --no-start` | Install the shell and window rules only. A running managed instance restarts on update. |
| `./install --uninstall` | Review removal of the managed shell and Hyprland block. |

Add `--apply` to skip the UI and apply the selected options. With redirected input or output the default is preview. For updates, select the same integration options you want to keep. Close Desk before a files-only update.

**Missing tools** previews packages found in the local pacman, APT or DNF catalog. Review the system package manager's transaction before confirming. The installer never adds repositories or enables system services. On a distribution without a QuickShell package, provide `qs` or `quickshell` on PATH and retry.

Custom Hyprland entry points, symlinked configs and other compositors can use **Files only** for manual integration. Full functionality requires Hyprland. Run these commands to try the installed files.

```sh
qs -n -d -p "${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/desk"
qs -p "${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/desk" ipc call desk toggle launcher
```

## Features

| Feature | Tools |
| --- | --- |
| Icons and text | JetBrainsMono Nerd Font, Noto Sans, Papirus |
| Wi-Fi | NetworkManager, nmcli, libnm, PyGObject, iw, iproute2, nm-connection-editor |
| Devices | BlueZ, bluetoothctl, Avahi, Python D-Bus bindings |
| Audio and media | PipeWire, WirePlumber, pavucontrol, playerctl |
| Display and power | brightnessctl, hyprsunset, powerprofilesctl, systemd, hyprlock |
| QR and clipboard | qrencode, librsvg, PyGObject, Pycairo, wl-clipboard |
| Network tests | curl, Python aiohttp |
| Launcher actions | xdg-open, gtk-launch, kitty, CopyQ, SwayNC |
| Calendar | Zenity, notify-send, uv or Python venv with pip |

Desk detects the first backlight and system battery. Sleep and hibernate require a confirmed lock. The installer leaves power buttons, sleep policy, boot settings and hibernation support to the system.

Calendar feeds are optional. Select **Calendar feeds** to install missing Python modules in `$XDG_DATA_HOME/quickshell-desk/calendar`. In Calendar, use the gear to connect a Google Calendar iCal address. The plus button opens the event editor for the selected date. Feed URLs and cached events stay in `$XDG_DATA_HOME/desk-agenda`. Treat that directory as private.

The Wi-Fi device list combines the neighbor table with mDNS and SSDP announcements. A service icon means the device advertised the service. Devices that stay silent may be absent. Password access depends on NetworkManager permissions.

Network tests start when opened. Availability checks contact the [listed services](../shell/libexec/net_checks.py). Speed tests transfer data to [LibreSpeed servers](../shell/libexec/net_speed.py). Direct mode bypasses application proxy variables. Xray mode targets the local HTTP proxy on port 10809.

The system proxy switch expects Xray under its own `xray` account on loopback ports 10809 (HTTP) and 10880 (SOCKS). It needs dconf, the GNOME proxy schemas and kwriteconfig6. The switch changes desktop proxy settings when clicked. Desk does not install a proxy server, import profiles or change routing at installation time.

## Personal settings

Set these variables in the environment that starts Desk.

| Variable | Use |
| --- | --- |
| `DESK_TERMINAL` | Terminal executable supporting `-e` for terminal apps. Default `kitty`. |
| `DESK_HIDE_TAG` | Hyprland tag to omit from Spotlight. Default `desk-hidden`. |
| `DESK_KEYBOARD_LED` | LED directory name under `/sys/class/leds`. Firmware-only keyboards use an estimated three-step indicator. |
| `DESK_WIREGUARD` | Existing wg-quick interface. Explicit connect and disconnect requests use pkexec. |
| `DESK_RU_CA_DIR` | Optional hashed CA directory for the RU availability checks. |

## Waybar

Copy the desired modules from [waybar.jsonc](../integrations/waybar.jsonc) and add their names to a module list. The snippet uses `qs`. Replace it with `quickshell` if needed. The installer leaves your bar untouched.

The IPC methods `openPanel` and `toggle` accept `launcher`, `calendar`, `menu`, `wifi`, `bluetooth`, `shortcuts`, `power`, `qr`, `netcheck` and `speedtest`. Use `openPanel` for `system`, `display`, `actions`, `web` and `windows`. Use `close` to dismiss.

## Recovery

Desk stages files beside the target and records checksums under `$XDG_STATE_HOME/quickshell-desk`. It validates the Lua config before replacement. If reload or startup fails, it restores the prior tree and config. Review the private `backups` directory there after an interrupted install. Never publish those files.

If a managed file was edited, save your changes elsewhere and restore the installed version before updating or removing. Changes outside the marked Lua block are preserved. System packages, the calendar environment, feed data, caches and preferences remain after removal. Turn off any desktop proxy you enabled before uninstalling.

XDG defaults are `~/.config`, `~/.local/share` and `~/.local/state`.

## Tests

```sh
python3 -IB -m unittest discover -s tests
```

The tests use temporary profiles and mock desktop commands.

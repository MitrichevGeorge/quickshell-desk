# quickshell desk

A launcher, system controls and desktop widgets for Hyprland. One QuickShell process.

<p align="center">
  <img src="img/desktop.png" alt="Spotlight quick actions and the system panel with CPU and traffic graphs">
</p>

## Installation

Linux, Python 3.10+ and an active Hyprland 0.57+ session with a Lua config.

```sh
git clone https://github.com/MitrichevGeorge/quickshell-desk.git
cd quickshell-desk
./install
```

Use ↑ ↓ to move, Space to toggle and Enter to review. Press `y` to apply or `q` to quit.

<p align="center">
  <img src="img/setup.png" width="720" alt="Terminal installer with an occupied shortcut skipped">
</p>

`./install --check` previews changes. **Missing tools** checks configured Arch, Debian and Fedora repositories. On other distributions, install the [dependencies](docs/setup.md) first.

Desk keeps occupied shortcuts and refuses to replace an unmanaged `quickshell/desk` directory. Run `./install` again to update or `./install --uninstall` to remove it.

## Shortcuts

| Keys | Action |
| --- | --- |
| Alt + Space | Spotlight |
| Super + [ / ] | System / Controls |
| Super + Ctrl + W | Wi-Fi |
| Super + Ctrl + C | Calendar |
| Super + / | Shortcuts |
| Super + Shift + P | Power |
| Super + P | Dismiss |

[Spotlight and QR](docs/spotlight.md) · [Setup and recovery](docs/setup.md) · [Waybar](integrations/waybar.jsonc)

## Screenshots

<p align="center">
  <img src="img/network.png" alt="Wi-Fi networks and LibreSpeed results">
  <img src="img/qr.png" alt="QR generator and gradient editor">
  <img src="img/calendar.png" width="840" alt="Calendar, power menu and volume indicator">
</p>

Screenshots use sample networks, events and measurements.

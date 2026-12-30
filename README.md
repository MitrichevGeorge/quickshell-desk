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

## Disclaimer

QuickShell Desk is distributed under the [MIT License](LICENSE). The software, installer, scripts and configuration files are provided **“AS IS”**, without express or implied warranties of any kind, including merchantability, fitness for a particular purpose and non-infringement. Compatibility with your hardware, distribution or desktop configuration is not guaranteed.

**Use Desk at your own risk.** The installer can edit your Hyprland configuration and, if you opt in, install system packages. The widgets can change network, proxy and power settings. Back up your configuration, run `./install --check` and review the proposed changes before applying them. Automatic rollback covers Desk files and the managed Hyprland configuration. It does not undo package transactions or changes made through the widgets.

To the fullest extent permitted by applicable law, the authors, contributors and copyright holders disclaim liability for claims, losses or damages arising from installing, using, modifying or removing Desk, or from being unable to use it. This includes direct, indirect, incidental, special and consequential damages such as data loss, configuration damage, downtime or loss of connectivity, even if they were advised of the risk.

This notice does not limit any rights or remedies that cannot be waived under applicable law.

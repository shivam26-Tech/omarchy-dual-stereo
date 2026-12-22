# Dual Stereo

An Omarchy shell bar widget that splits **Left** and **Right** stereo channels across two Bluetooth speakers (or any two PipeWire audio sinks) using a virtual stereo sink and per-channel `pw-loopback` routes.

![Dual Stereo preview](preview.png)

## Features

- Split left (`FL`) and right (`FR`) audio channels to separate speakers
- Side-by-side **Left / Right** cards with per-speaker volume sliders
- One-click **Swap L/R** button
- **Test L**, **Test R**, and **Test Both (L → R)** channel checks
- **Master Volume** slider while stereo routing is active
- **Fill both drivers per speaker** option (mono-per-speaker) so each speaker plays its assigned channel across both internal drivers
- **Wireless Sync Delay** (0–250 ms) to compensate when one Bluetooth speaker plays ahead of the other
- Right-click the bar icon to quickly toggle Dual Stereo on or off
- Automatically remembers your previous default sink and restores it when disabled
- Follows your active Omarchy theme and language settings (`i18n/en.json`)

## Requirements / External Dependencies

- **Omarchy** shell (Quickshell)
- **PipeWire** with `pw-link`, `pw-loopback`, and `pw-play`
- **PulseAudio compatibility tools** (`pactl`, provided by `libpulse` / `pipewire-pulse`)
- **systemd user session** (`systemctl --user`, `systemd-run --user`) — used strictly to manage the two transient loopback units (`shivam-dual-stereo-left` and `shivam-dual-stereo-right`)
- **bash**, **python3**, **jq**, **awk**
- **Optional:** `ffmpeg` (used to channel-filter freedesktop stereo `.oga` test sounds; falls back to a synthesized sine wave tone via Python when unavailable)

## Installation

Install directly from GitHub with Omarchy's plugin CLI:

```bash
omarchy plugin add https://github.com/shivam26-Tech/omarchy-dual-stereo --enable
```

If you prefer to place it on a specific bar section:

```bash
omarchy bar put shivam.dual-stereo --section right
```

## Usage

1. Connect two Bluetooth speakers (or ensure two audio output sinks are available).
2. Click the **Dual Stereo** speaker icon in the bar to open the popup.
3. Under **Assign Speakers**, pick which device is **L** (Left) and which is **R** (Right), or click **Swap L/R** to flip them.
4. Click **Test L**, **Test R**, or **Test Both (L → R)** to verify channel assignment.
5. Toggle the switch in the header (or right-click the bar icon) to activate Dual Stereo routing.
6. Adjust per-speaker volume, master volume, **Fill both drivers per speaker**, or **Wireless Sync Delay** as needed.

### CLI Helper

The bundled `dual-stereo-ctl.sh` script can also be run directly:

```bash
~/.config/omarchy/plugins/shivam.dual-stereo/dual-stereo-ctl.sh status
~/.config/omarchy/plugins/shivam.dual-stereo/dual-stereo-ctl.sh toggle
~/.config/omarchy/plugins/shivam.dual-stereo/dual-stereo-ctl.sh swap
~/.config/omarchy/plugins/shivam.dual-stereo/dual-stereo-ctl.sh test both
```

## State & Permissions

- Saves speaker assignment and options under `${XDG_STATE_HOME:-~/.local/state}/shivam-dual-stereo/config.json`.
- Stores temporary test audio files under `${XDG_RUNTIME_DIR:-/tmp}/shivam-dual-stereo/`.
- Creates a virtual null sink (`dual_stereo_sink`) and two transient user systemd units (`shivam-dual-stereo-left`, `shivam-dual-stereo-right`) only while Dual Stereo is enabled.
- Does not require root privileges (`sudo` / `pkexec`) or network access.

## Removal

Disable and remove the plugin:

```bash
omarchy plugin remove shivam.dual-stereo
```

If Dual Stereo is currently active, disable it from the popup (or run `dual-stereo-ctl.sh disable`) before removing so your previous default sink is restored immediately. To also remove saved settings:

```bash
rm -rf "${XDG_STATE_HOME:-$HOME/.local/state}/shivam-dual-stereo"
```

## License

MIT License — see [LICENSE](LICENSE).

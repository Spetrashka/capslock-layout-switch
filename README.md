# capslock-layout-switch

macOS-like Caps Lock for Linux Mint (Cinnamon) and Ubuntu (GNOME):

- **Short tap** of Caps Lock switches to the **previously used** keyboard layout (toggles between the last two).
- **Long hold** (300 ms by default) works as a regular **Caps Lock**.
- Your usual layout shortcut (e.g. Super+Space) keeps working as before.
- On Cinnamon, the selected layout is shown in the center of the screen on every switch.

## How it works

| Part | What it does |
| --- | --- |
| [keyd](https://github.com/rvaiya/keyd) | Kernel-level key remapper. Turns a Caps Lock tap into another key and a hold into Caps Lock. Works on X11 and Wayland. |
| Cinnamon extension `capslock-layout-switch@spetrashka` | Remembers the last two layouts (per window when Cinnamon's per-window layouts are on), switches between them on `XF86Launch5` (F14) and shows the on-screen layout indicator. |

On GNOME no extension is needed: its Super+Space switcher already keeps layouts in most-recently-used order, so the tap simply sends Super+Space.

## Requirements

- Linux Mint 21+ (Cinnamon 6.x) or Ubuntu 22.04+ (GNOME)
- `sudo` rights (keyd runs as a system service)
- Internet access if keyd has to be built from source (it is not packaged for older releases)

Tested on Linux Mint 22.3, Cinnamon 6.6, X11. The GNOME path is not tested yet; reports are welcome.

## Install

```bash
git clone https://github.com/Spetrashka/capslock-layout-switch.git
cd capslock-layout-switch
./install.sh
```

Options:

```text
--timeout MS        Hold time after which Caps Lock acts as Caps Lock (default: 300)
--desktop NAME      Force desktop mode: cinnamon | gnome | other
--no-keyd           Do not install or configure keyd
--no-extension      Do not install the Cinnamon extension
```

The installer:

1. Installs keyd from apt when available, otherwise builds a pinned release from source.
2. Writes `/etc/keyd/default.conf` (an existing config not created by this project is backed up first) and starts the `keyd` service.
3. On Cinnamon, copies the extension to `~/.local/share/cinnamon/extensions/` and enables it.
4. Warns about XKB layout toggles (`grp:*` options) that switch layouts behind the desktop's back.

Re-run `./install.sh` at any time to update or change the timeout.

## Uninstall

```bash
./uninstall.sh                # remove the keyd config and the extension
./uninstall.sh --remove-keyd  # also stop and disable the keyd service
```

## Troubleshooting

- **Tap switches to a wrong layout / nothing happens on Cinnamon.** Check `setxkbmap -query`. Options like `grp:alt_shift_toggle` or `grp:caps_toggle` change layouts directly in XKB, so Cinnamon (and the extension) do not see the switch. Remove them from autostart entries, `~/.xprofile` or `~/.profile`.
- **Check what keyd sends.** `sudo keyd monitor` shows the keys; `xev -event keyboard` (X11) should show `XF86Launch5` on a tap.
- **Extension logs.** Cinnamon writes them to `~/.xsession-errors`; Looking Glass (`Alt+F2`, `lg`) shows errors live.
- **Other desktops.** keyd still sends F14 on a tap; bind `XF86Launch5` to your layout switch in the desktop's keyboard settings.

## License

[MIT](LICENSE). keyd is a separate project under its own MIT license and is downloaded during installation, not bundled.

# Mesh Manager

One icon on the Omarchy bar for the Yggdrasil and Mycelium overlay networks:
install, start, stop, restart, start at boot, peers, logs, and uninstall.

    omarchy bar put omarchy-mesh-manager --before omarchy.network

Arrow keys move through the panel and Enter presses. Middle click refreshes.

## What it changes

| Action | What runs |
| --- | --- |
| Start, stop, restart | `systemctl` on `yggdrasil.service` or `mycelium.service` |
| Start at boot | `pkexec systemctl enable` or `disable` |
| Yggdrasil peers | Edits only the `Peers` list in `/etc/yggdrasil.conf`, keeping comments. Yggdrasil has to read the result as the same settings with new peers, or the file is left alone. The last version is kept as `/etc/yggdrasil.conf.mesh-manager.bak`. |
| Mycelium peers | Writes `/etc/systemd/system/mycelium.service.d/mesh-manager.conf`; the unit itself is not touched. Delete that file and run `systemctl daemon-reload` to undo. |
| Allow access | Adds your user to the `yggdrasil` group, which can read and change Yggdrasil's peers while it runs |
| Install | `pacman` for Yggdrasil, the AUR for Mycelium, in a terminal. Mycelium's package has no systemd unit, so the project's own is added. |
| Uninstall | Stops and removes the package. `/etc/yggdrasil.conf` and Mycelium's key stay, and with them the addresses. |

Root work goes through `bin/mesh`, which takes a network name and peer
addresses and checks both. It runs as root from this folder, so treat the
folder like any script you would run with sudo.

## Working on it

Omarchy loads plugins from `~/.config/omarchy/plugins`, so link this folder there:

    ln -s ~/Projects/omarchy-mesh-manager ~/.config/omarchy/plugins/omarchy-mesh-manager

The shell keeps the code it loaded first, so run `omarchy restart shell` to see
an edit. `omarchy plugin validate` refuses links; point it at this folder.

## Tests

    node tests/model.test.js
    python3 -B tests/test_mesh.py

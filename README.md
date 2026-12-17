# Mesh Manager

One icon on the Omarchy bar for your mesh networks: install, start, stop,
restart, start at boot, peers, profiles, logs, and uninstall.

| Network | What it is | Comes from |
| --- | --- | --- |
| [Yggdrasil](https://yggdrasil-network.github.io/) | Public encrypted IPv6 mesh | Arch |
| [Mycelium](https://github.com/threefoldtech/mycelium) | Public encrypted IPv6 mesh | AUR |
| [cjdns](https://github.com/cjdelisle/cjdns) | Public encrypted IPv6 mesh, known as Hyperboria | Arch |
| [FIPS](https://github.com/jmcorgan/fips) | Encrypted IPv6 mesh with Nostr keys, experimental | AUR |
| [EasyTier](https://github.com/EasyTier/EasyTier) | Private network between your own computers | Arch |
| [ZeroTier](https://www.zerotier.com/) | Private networks you join by ID | Arch |

## Install

Needs Omarchy with shell plugins (tested on 4.6.1). The networks themselves can
be installed from the panel.

    omarchy plugin add https://github.com/popovoleksandr/omarchy-mesh-manager.git --enable
    omarchy bar move omarchy-mesh-manager --before omarchy.network

The second line puts it next to the Wi-Fi icon.

## Use

The panel lists the networks that are installed, and + offers the rest. A network
starts once it is installed, except EasyTier, which first needs a network name
and secret. Arrow keys move through the panel and Enter presses. Middle click on
the icon refreshes.

What to add in a network's settings:

| Network | Add |
| --- | --- |
| Yggdrasil | `tls://host:port`, also `tcp`, `quic`, `ws`, `wss`, `unix`, `socks` |
| Mycelium | `tcp://` or `quic://` with an IP address and port |
| cjdns | The block you were given: `"ip:port": {"password": "…", "publicKey": "….k"}` |
| FIPS | `npub1… host:port`, with `tcp` after it if it isn't UDP |
| EasyTier | `tcp://host:11010`, also `udp`, `ws`, `wss`, `quic`, and others |
| ZeroTier | A 16-character network ID. Private networks then wait until their owner approves your node ID, which the settings show. |

### Profiles

A network can have several profiles, each a whole set of settings with its own
key and address: home and work, say. One is in use at a time. Type a name under
Profiles in the network's settings, then choose:

- **Copy current** starts with the key, address, and settings in use now.
- **Start fresh** gets a new key and address, and none of your settings. With
  EasyTier it then waits for a network name and secret.

With two or more, the panel shows a button for each. Switching restarts the
network if it was running. Start at boot applies to the network, whichever
profile is in use.

**cjdns 22.3 can be crashed by anyone who can reach it over the network.** Version
22.4 fixes it. The panel warns while Arch still offers, or you still have, an
older one.

## What it changes

| Action | What runs |
| --- | --- |
| Start, stop, restart | `systemctl` on the network's service |
| Start at boot | `pkexec systemctl enable` or `disable` |
| Yggdrasil peers | Edits only the `Peers` list in `/etc/yggdrasil.conf` |
| Mycelium peers | Writes `/etc/systemd/system/mycelium.service.d/mesh-manager.conf`; the unit itself is not touched. Delete that file and run `systemctl daemon-reload` to undo. |
| cjdns peers | Edits only the `connectTo` lists in `/etc/cjdroute.conf` |
| FIPS peers | Edits only `peers` in `/etc/fips/fips.yaml` |
| EasyTier | Edits the peers, name, secret, and IPv4 address in `/etc/easytier/config.toml`. The packaged file can't be loaded, so the first save writes a new one. |
| ZeroTier | `zerotier-cli join` and `leave` |
| Profiles | Stops the network, moves its settings and key to `/etc/mesh-manager`, puts the other profile's in their place, and starts it again. Only root can read the stored ones, but the names are open to every user. Deleting a profile deletes its key. |
| Allow access | Yggdrasil, FIPS: adds your user to the group that can read and change the running daemon. ZeroTier: copies its access token to `~/.zeroTierOneAuthToken`, where its own tools look for it. |
| Install | `pacman` or the AUR, in a terminal. Mycelium's package has no systemd unit, so the project's own is added. FIPS is set to keep its key, or its address would change on every start. |
| Uninstall | Stops the network and removes the package. Settings, keys, and profiles stay, and with them the addresses. |

Config edits keep your comments. Each network's own format has to read the
result as the same settings with only the requested change, or the file is left
alone. The last version is kept beside it as `*.mesh-manager.bak`.

Root work goes through `bin/mesh`, which takes the name of a network and reads
the change from standard input, so passwords and secrets don't show in the
process list or the log. It checks everything again, and runs as root from this
folder, so treat the folder like any script you would run with sudo.

## Working on it

Omarchy loads plugins from `~/.config/omarchy/plugins`, so link your clone there:

    git clone https://github.com/popovoleksandr/omarchy-mesh-manager.git
    ln -s "$PWD/omarchy-mesh-manager" ~/.config/omarchy/plugins/omarchy-mesh-manager

The shell keeps the code it loaded first, so run `omarchy restart shell` to see
an edit. `omarchy plugin validate` refuses links; point it at this folder.

A network is one entry in `ABOUT` in `Model.js`, one class in `bin/mesh`, an icon,
and its strings in `i18n/`.

## Tests

    node tests/model.test.js
    python3 -B tests/test_mesh.py

## License

[MIT](LICENSE), except for these parts:

- The Mycelium systemd unit inside `bin/mesh` comes from
  [threefoldtech/mycelium](https://github.com/threefoldtech/mycelium), and the
  Mycelium mark is redrawn from
  [mycelium_flutter](https://github.com/threefoldtech/mycelium_flutter), both
  copyright TF TECH NV, [Apache License 2.0](LICENSES/Apache-2.0.txt).
- The Yggdrasil leaf comes from
  [yggdrasil-android](https://github.com/yggdrasil-network/yggdrasil-android),
  copyright 2021 Yggdrasil Developers, [MIT](LICENSES/MIT-yggdrasil-android.txt).
- The FIPS mesh is redrawn from [jmcorgan/fips](https://github.com/jmcorgan/fips),
  copyright 2026 Johnathan Corgan, [MIT](LICENSES/MIT-fips.txt).
- `EasyTierIcon.qml` is redrawn from
  [EasyTier](https://github.com/EasyTier/EasyTier) and is under the
  [LGPL 3.0](LICENSES/LGPL-3.0.txt), which builds on the
  [GPL 3.0](LICENSES/GPL-3.0.txt).

The cjdns icon follows the honeycomb of Hyperboria. The ZeroTier mark is a
trademark of ZeroTier, Inc. and only points to their software. The panel is
modelled on Omarchy's own Tailscale panel (MIT, copyright David Heinemeier
Hansson).

Not affiliated with any of these projects or with Omarchy.

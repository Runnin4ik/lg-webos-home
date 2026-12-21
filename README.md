# lg-webos-home

A native **QML Home screen** replacement, ad/telemetry debloat and boot hooks for **rooted LG webOS 4.x TVs**.
No web app, no Chromium: the stock Home app (`com.webos.app.fullhome`, a Qt/QML binary) is bind-mounted over
from persistent storage and gets our own `main.qml`. A small local bridge on `127.0.0.1:8765` feeds it the app
list, icons, inputs, network and CPU/RAM stats.

Tested on an LG 32LM6370PLA (webOS TV Lite 4.10.2, 658 MB RAM, Qt 5.6.2, node 0.12.2 on the TV).

> Requires **root** (Homebrew Channel) and root SSH. This is not an Android/ADB project and does not touch
> the read-only system image: every change is a RAM-only bind-mount or process, re-applied on boot by `boot.sh`.
> Stock Home is always one `npm run rollback` away.

## What you get

- **QML Home** (Home key and after boot): greeting + clock + date, ambient glow tinted by the focused app,
  pills **Inputs / Wi-Fi / Dock / Settings**, a big focused-app title, a dock of 4 tiles in a rounded band and a
  4-column grid below (the focused row sits low and the list scrolls under the header).
- **Inputs panel** with live connection state (green dot + Connected) from `com.webos.service.eim`, plus Live TV.
- **Dock editing**: pick up a tile with OK, move it with arrows (also from the dock down into the grid and back),
  put it down, Back to finish. Layout is saved to `home-config.json` (`dock`, `hide`, `order`, `columns`).
- **Ad/telemetry debloat** (RAM-only): kills and stubs `remotelogger`, `contentminer`, `nudge` (whichever exist),
  blocks LG ad domains in `/etc/hosts`. `admanager` is left alone (some streaming apps wait for it).
- **Boot hardening**: dev-mode token repair, SSH key restore, `swappiness=30`, hosts blocks, root shells,
  dev-mode session renewal, CRIU snapshot purge, preload-manager stop, optional preload trim.
- **Home after cold boot**: `home-boot.sh` raises our Home over the Live TV screen, but only while a boot screen
  is in front (never over an app you opened).

## Requirements

- Rooted LG TV on **webOS 4.x** with **Homebrew Channel** installed and **root SSH on port 2222**
  (dropbear from HBC, or your own copy in `/var/luna/preferences/webosbrew/dropbear`).
  Don't have root yet? See **[docs/root.md](docs/root.md)** — Developer Mode, SSH key, HBC and the
  rooting tools, with recovery steps.
- A `node` binary on the TV (v0.12.2 works; the bridge is ES5).
- PC with Node.js 18+ (`npm install` pulls `ssh2`).

## Install

```bash
npm install

# connection settings (no defaults are stored in the repo)
export TV_HOST=192.168.1.50
export TV_KEY=var/id_rsa          # private key for root@TV:2222
export TV_PASS=123456             # key passphrase (omit if the key is not encrypted)
# optional: TV_PORT=2222 TV_USER=root

npm run probe                     # check which ports answer
npm run setup                   # push scripts, install QML Home, hook boot, start bridge, debloat
```

`npm run setup` does, over root SSH:

1. pushes `device/*` to `/var/luna/preferences/webosbrew/`;
2. copies `dropbear`/`telnetd` from HBC if missing and saves `/home/root/.ssh/authorized_keys` for boot restore;
3. installs the QML Home (bind-mount over `/usr/palm/applications/com.webos.app.fullhome`) with automatic rollback
   if the Home process does not start;
4. adds the `boot.sh` line to the Homebrew Channel `startup.sh` (idempotent);
5. starts the bridge and applies the debloat (`SKIP_DEBLOAT=1` skips the debloat part).

Then **reboot once** so `boot.sh` runs at boot:

```bash
npm run status                    # after boot: Home process, visibility, bridge, debloat, config, QML errors
```

## Everyday commands

```bash
npm run status                    # everything at a glance
node tools/tv.js root "id"        # run any shell command as root on the TV
node tools/tv.js put ./local /remote/path "chmod 755 /remote/path"
npm run deploy:home               # re-deploy device/home/fullhome.qml
npm run deploy:bridge             # re-deploy home-bridge.js + launch-app.sh and restart the bridge
npm run rollback                  # back to stock Home + lift debloat stubs
```

## Remote controls

| Context | Keys |
|---|---|
| Home | ← → move in the row, ↓ go to the next row, ↑ go up (from dock row → pills), OK launch, Back → pills |
| Pills | ← → choose Inputs / Wi-Fi / Dock / Settings, OK open, ↓ back to Home |
| Inputs panel | ↑ ↓ choose, OK launch a connected input (or Live TV), Back close |
| Dock edit (pill Dock) | ← → ↑ ↓ select tile; OK pick up (yellow frame); ← → ↑ ↓ move tile, incl. dock ↔ grid; OK/Back put down; Back with nothing picked saves and exits; ↑ from dock row → pills |
| Anywhere | digits 1–9 launch dock tiles |
| Idle | after 3 min without keys an ambient clock covers the screen; any key returns |

## Configuration

`/var/luna/preferences/webosbrew/home-config.json` (edited by the Dock editor, or by hand):

```json
{
  "dock": ["youtube.leanback.v4", "com.webos.app.browser"],
  "hide": ["com.webos.app.livetv"],
  "order": ["youtube.leanback.v4", "com.webos.app.browser", "com.webos.app.music"],
  "columns": 6
}
```

- `dock` — ids shown in the dock row (first `columns` tiles of the home order; default: first 4 non-input apps).
- `hide` — ids never shown (`/apps` filters them out). Default hides `com.webos.app.livetv`.
- `order` — full home order (dock + grid), written by the Dock editor and honoured by `/apps`.
- `columns` — kept for compatibility; the QML layout uses 4 columns.

HDMI inputs (`com.webos.app.hdmi*`) and Live TV are always excluded from the grid: they live in the Inputs panel.

## Debloat

`device/debloat.sh` (run by `boot.sh` ~30 s after boot, and by `npm run setup`):

- kills and bind-mounts a no-op stub over `/usr/sbin/<name>` for: `remotelogger`, `service-logger`, `contentminer`,
  `nudge`, `sportsalarm`, `acr2`, `adoverlay-service` — only those that exist on the TV;
- **does not touch `admanager`** (HBO Max / Disney+ wait for it at start);
- ad hosts (`eic.ads.lgtvcommon.com`, `nl/ru` smartad/info domains, etc.) are added by `boot.sh` into `/etc/hosts`.

Nothing on the read-only image is modified. Undo: `device/debloat-undo.sh` or reboot without `boot.sh`.

Optional: `sh device/patch-preload.sh` + `touch $PERSIST/preload-trim.enabled` trims the preload policy
(the config path is specific to webOS TV Lite 4.x — adjust `SRC` on other firmware).

## How it works

```
boot -> Homebrew Channel startup.sh -> boot.sh (once per boot)
  |- dev-mode token repair, root key, swappiness, /etc/hosts blocks
  |- dropbear 2222 / telnetd, renew.sh (dev-mode session)
  |- bind-mount /var/luna/preferences/webosbrew/fullhome-ui -> /usr/palm/applications/com.webos.app.fullhome
  |- debloat.sh (30 s later), CRIU snapshot purge, preload trim (optional), preload manager stop
  |- node home-bridge.js (127.0.0.1:8765)
  '- home-boot.sh -> launch com.webos.app.fullhome (if a boot screen is in front)

Home key -> com.webos.app.fullhome (our QML) -> XHR to 127.0.0.1:8765 -> luna-send
```

Important: launching `com.webos.app.fullhome` does **not** change `getForegroundAppInfo` (it keeps reporting
`com.webos.app.livetv`), but surface-manager shows the window. Visibility is checked in
`/tmp/var/log/messages` (`LSM NL_VSC ... "visible":true`), with a process-list fallback.

## Repository layout

```
device/
  boot.sh              persistent boot hook (invoked from HBC startup.sh)
  home-boot.sh         raises the QML Home after cold boot
  home-bridge.js       HTTP bridge 127.0.0.1:8765 (ES5, node 0.12 compatible)
  launch-app.sh        luna-send launch wrapper (payload is mandatory)
  debloat.sh           kill + stub LG telemetry/ad daemons
  debloat-undo.sh      lift the stubs
  patch-preload.sh     optional preload policy trim
  renew.sh             LG dev-mode session renewal (every 6 h)
  home/
    fullhome.qml       the Home screen (Qt 5.6 / QML 2.6)
    install.sh         bind-mount + restart + rollback on failure
    rollback.sh        unmount, remove boot flag, purge snapshots
docs/
  root.md              how to get root: Developer Mode, SSH key, HBC, rooting tools, recovery
tools/
  lib.js               env config + SSH helpers (chunked upload)
  tv.js                probe / root / put / status / reboot
  install.js           full install
  deploy-home.js       QML only
  deploy-bridge.js     bridge only
  rollback.js          stock Home + debloat undo
```

## Troubleshooting

| Symptom | What to do |
|---|---|
| Black or frozen Home after deploy | `npm run rollback`, check `/tmp/var/log/fullhome` for `main.qml` errors, purge CRIU snapshots (`/mnt/lg/cmn_data/checkpoint/com.webos.app.fullhome`, `/tmp/checkpoint/...`) and redeploy |
| QML edits "not visible" | CRIU restores the old snapshot: `install.sh` purges it; if doing it by hand also remove `/tmp/checkpoint/hash_check_com.webos.app.fullhome` |
| Boot shows Live TV "channels not configured" | `home-boot.sh` did not run: check `/tmp/home-boot.log`; it must be executable and started by `boot.sh` |
| Bridge down | `ps -eo args \| grep home-bridge`; start `node /var/luna/preferences/webosbrew/home-bridge.js &` |
| Dev mode expired / apps vanish | Renew in the Developer Mode app or re-enable dev mode; `boot.sh` repairs the token file and `renew.sh` keeps the session alive |
| TV stops answering after `kill WebAppMgr` | **Never kill WebAppMgr** to reload a web app — on this firmware it takes the UI down until a power cycle. Not needed here: our Home is QML |
| Long push fails | dropbear rejects long command lines; always upload with `tools/lib.js` `pushFile` / `tools/push-chunked.js` (1500-byte base64 chunks) |

## Credits

- Design and config keys inspired by [CleanYourTV](https://github.com/Gathin23/cleanyourtv) and its webOS
  ports ([lasharor/cleanyourtv-WebOS](https://github.com/lasharor/cleanyourtv-WebOS),
  [SamuelSHernandez/cleanyourtv-webOS](https://github.com/SamuelSHernandez/cleanyourtv-webOS)).
- Debloat service list adapted from lasharor/cleanyourtv-WebOS (`scripts/debloat-stop.sh`), reimplemented for
  webOS 4 without systemd.

## License

MIT — see [LICENSE](LICENSE).

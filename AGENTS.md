# AGENTS.md

Guidance for LLM agents working on this repository.

## Root access

Root on the TV is a prerequisite, not something this repo installs: Developer Mode → fetch the key from
`http://<TV_IP>:9991/webos_rsa` → Homebrew Channel → rooting tool (faultmanager / DejaVuln) → root SSH.
Full step-by-step guide, including recovery and dev-mode token caveats: **[docs/root.md](docs/root.md)**.

## What this is

A rooted **LG webOS 4.x TV** mod:
- `device/home/fullhome.qml` — native QML replacement for the stock Home app (`com.webos.app.fullhome`),
  installed by bind-mounting `fullhome-ui` over the stock package on every boot (nothing on the read-only image changes).
- `device/home-bridge.js` — HTTP server on `127.0.0.1:8765` that serves the QML: app list/icons, launch via
  `launch-app.sh` (luna), external inputs (EIM), network status, CPU/RAM stats, `home-config.json`.
- `device/boot.sh` — persistent boot hook (run from Homebrew Channel `startup.sh`): dev-mode token repair, SSH key,
  swappiness, `/etc/hosts` ad blocks, root shells, `renew.sh`, bind-mount Home, CRIU purge, preload trim (optional),
  preload manager stop, bridge start, `home-boot.sh`.
- `device/home-boot.sh` — after cold boot raises our Home over the Live TV boot screen.
- `device/debloat.sh` / `debloat-undo.sh` — kill + stub LG telemetry/ad daemons (RAM-only).
- `tools/*.js` — PC-side helpers over root SSH (port 2222) using `ssh2`; config comes from env only.

## Commands

All commands need: `TV_HOST` (required), `TV_KEY` (default `var/id_rsa`), `TV_PASS` (key passphrase), optional
`TV_PORT` (2222), `TV_USER` (root). Run `npm install` once on the PC.

```bash
npm run probe          # port scan (root 2222, 22, 9922, 23, 3000)
npm run status         # Home process + LSM visibility + bridge + debloat + config + QML errors
npm run setup        # push everything, install QML Home, hook boot, start bridge, debloat (SKIP_DEBLOAT=1 skips debloat)
npm run deploy:home    # QML only (device/home/fullhome.qml)
npm run deploy:bridge  # home-bridge.js + launch-app.sh, restart bridge
npm run rollback       # stock Home + lift debloat stubs
node tools/tv.js root "id" [...]
node tools/tv.js put <local> <remote> ["chmod ..."]
node tools/tv.js reboot
```

TV paths:
- persistent: `/var/luna/preferences/webosbrew/` (`boot.sh`, `home-bridge.js`, `fullhome-ui/`, `home-config.json`,
  flags `fullhome-ui.enabled`, `preload-trim.enabled`)
- stock Home app: `/usr/palm/applications/com.webos.app.fullhome` (bind-mounted from `fullhome-ui`)
- logs: `/tmp/var/log/fullhome` (QML), `/tmp/var/log/messages` (LSM, luna), `/tmp/debloat.log`,
  `/tmp/home-boot.log`, `/tmp/devmode-renew.log`, `/tmp/keys.log` (unknown remote keys)
- Homebrew Channel hook: `/var/lib/webosbrew/startup.sh` and
  `/media/developer/apps/usr/palm/services/org.webosbrew.hbchannel.service/startup.sh`

## Invariants and pitfalls (read before editing)

1. **Qt 5.6.2 / QML 2.6 only.** No `Qt.color(...)` function (raises `Qt.color is not a function` at load — the whole
   Home fails), no `letterSpacing`, no `Canvas.reset()`, no `var` with `let/const/=>` in QML. Use ES5 everywhere in
   `fullhome.qml` and `home-bridge.js` (the TV runs **node 0.12.2**).
2. **CRIU restores snapshots of `fullhome` from `/mnt/lg/cmn_data/checkpoint/` and `/tmp/checkpoint/`.**
   After deploying a QML change you MUST purge `com.webos.app.fullhome` in both dirs plus
   `/tmp/checkpoint/hash_check_com.webos.app.fullhome` and kill the Home process; `install.sh` and `rollback.sh` do it.
   Without the purge the old UI comes back silently.
3. **`getForegroundAppInfo` lies about fullhome**: after launching it, it keeps reporting `com.webos.app.livetv`.
   Real visibility is in `/tmp/var/log/messages`: `LSM NL_VSC {"app_id":"com.webos.app.fullhome","visible":true}`.
   `home-boot.sh` uses that (with a `ps` fallback) and only acts while a boot screen is in front.
4. **Never kill WebAppMgr** to reload web content — on this firmware it kills the whole UI until a power cycle.
5. **Launching: luna-send always needs a payload**, e.g.
   `luna-send -n 1 luna://com.webos.applicationManager/launch '{"id":"com.webos.app.fullhome"}'`.
   `device/launch-app.sh` encapsulates this.
6. **Uploads over dropbear must be chunked** (tool: `pushFile` in `tools/lib.js`, 1500-byte base64 chunks; or
   `tools/push-chunked.js`). Dropbear refuses long command lines. `install.sh` command output must stay within limits too;
   the script is already uploaded, never inline a big payload.
7. **Do not touch `admanager`** in debloat (HBO Max / Disney+ wait for it). Stubs are RAM-only bind-mounts; undo
   with `debloat-undo.sh`.
8. **Config keys** (`home-config.json`): `dock` (ids; first `columns` of order), `hide` (ids), `order` (full order),
   `columns` (kept for compat; grid is 4 columns). QML saves the full order through `POST /config`; the bridge exposes
   them in `/apps` as `apps[]` (in order), `dock[]`, `columns`. `DEFAULT_CONFIG` hides `com.webos.app.livetv`.
9. **QML code structure** (`fullhome.qml`): clock/greeting top-left; pills row (`Inputs`, `Wi-Fi`, `Dock`/`Done`,
   `Settings`) top-right; ambient glow tinted by focused app; big title row with accent underline; horizontal app row
   in a rounded band (the dock row: 4 visible tiles of `columns` across); grid 4 columns *vertical* paging (focused row
   sits low, list scrolls up under the header; row offsets 0, 1.04, 2.08); pills panel overlays (inputs/network).
   Dock edit: OK picks up (`picked`), arrows move `tileOrder` (dock ↔ grid), OK/Back put down, Back with nothing
   picked saves via `saveLayout()` and exits. Unknown remote key codes are logged via `reportKey()`.
10. **Home button** is handled by the system and always opens fullhome; we only control QML inner focus
    (`Keys.onPressed`, `windowIsActive` → `forceActiveFocus()`).
11. **Home after boot**: boot order is bootd → last input (Live TV shows "channels not configured" without channels) →
    `boot.sh` → `home-boot.sh`. Do not make `home-boot.sh` launch over normal screens (screensavers etc. cause cycling);
    only `''`, `home`, `fullhome`, `livetv`, `hdmi1-4` count as boot screens.
12. **QML loading with no network** must stay O(1): `/apps` comes from the cache when `age < 60 s`; icons reuse the
    webOS folder or `qrc://` urls; fallback initials when `/icon` 404s.
13. **Dev mode expiry** wipes `/media/developer` and custom settings on reboot; `boot.sh` repairs
    `/var/luna/preferences/devmode_enabled` (a directory) from `$PERSIST/devmode_token` (a file) and `renew.sh`
    extends the session every 6 h. If the dev-mode app is removed or an account key changes, re-enable dev mode.
14. **`fullhome-ui`** lives under `/var/luna/preferences/webosbrew/fullhome-ui`; `qml/main.original.qml` is the stock
    QML backup. `rollback.sh` unmounts and restores the stock Home; `fullhome-ui.enabled` flag gates the mount/launch.

## Change checklist

- Editing QML: `node -e "..."` is not available for QML; keep it ES5/Qt 5.6 and deploy with `npm run deploy:home`,
  then check `npm run status` for `QML errors` and `LSM` visible=true. On error roll back with `npm run rollback`.
- Editing bridge: `node --check device/home-bridge.js` locally (ES5), deploy with `npm run deploy:bridge`, check
  `/apps` JSON and restart the Home process or `deploy:home` to redraw.
- Editing `boot.sh` / `home-boot.sh`: `sh -n` locally, push, and verify on a reboot with `npm run status`
  (`/tmp/home-boot.log`, `/tmp/webosbrew.applied`).
- Never commit personal data: no IPs, keys, tokens, passphrases, local absolute paths. Use env vars in tools.

# Getting root on an LG webOS TV

This project needs a **rooted** LG TV on webOS 4.x with the Homebrew Channel (HBC) installed.
There is no supported "password root" on LG TVs: you enable Developer Mode, fetch the TV's SSH key,
install HBC, then run a public rooting tool from HBC. Everything below is the same path used to bring
up the reference device (LG 32LM6370PLA, webOS TV Lite 4.10.2).

> Check first whether your model + firmware can be rooted: <https://cani.rootmy.tv/>.
> Official rooting overview: <https://www.webosbrew.org/rooting/>.
> Homebrew Channel: <https://github.com/webosbrew/webos-homebrew-channel>.

## 1. Enable Developer Mode

1. Install **Developer Mode** from the LG Content Store on the TV, sign in with an LG account.
2. Open the app → turn Developer Mode **on** → the TV restarts.
3. In the app, note the **passphrase** (6 characters) and the TV's **IP address** (`<TV_IP>` below).
   The passphrase is also the first 6 characters of the TV's `nduid`, uppercased:
   ```sh
   tail /var/lib/secretagent/nduid -c 40 | head -c 6 | tr a-z A-Z
   ```
4. While Developer Mode is active the TV listens on:
   - `9922/tcp` — LG dev-mode sshd (user `prisoner`, public key only),
   - `3000/tcp`, `3001/tcp` — SSAP / web inspector (used by Dev Manager),
   - `9991/tcp` — key server that hands out the SSH private key.

## 2. Fetch the SSH key

Dev-mode SSH does **not** accept password or keyboard-interactive auth, only a public key. The TV
generates that key and serves it from the key server:

```sh
mkdir -p var
curl -s "http://<TV_IP>:9991/webos_rsa" -o var/webos_rsa
chmod 600 var/webos_rsa
ssh-keygen -y -P "<PASSPHRASE>" -f var/webos_rsa     # prints the public key if the passphrase is right
```

The key is encrypted with the passphrase from the Developer Mode app. Keep `var/` out of git
(it is ignored).

Connect as `prisoner`:

```sh
ssh -i var/webos_rsa -p 9922 prisoner@<TV_IP>
```

This is a dev-mode shell, **not root**. Root comes in step 4.

## 3. Install the Homebrew Channel (HBC)

Use [Dev Manager Desktop](https://github.com/webosbrew/dev-manager-desktop) (add device with the key
above and the passphrase, then install HBC from the catalogue), or `ares-cli` / `luna-send-pub`.
Once installed, the Homebrew Channel icon appears on the TV and its autostart hook is
`/var/lib/webosbrew/startup.sh` (plus the copy inside the HBC service directory).

## 4. Root the TV

Rooting tools are run from HBC (they exploit a system service to get a root shell). Pick the method
listed on <https://www.webosbrew.org/rooting/> for your webOS version / firmware:

- **faultmanager** — webOS 4.0 and up, no known patched firmware as of 2025:
  <https://github.com/throwaway96/faultmanager-autoroot> (this is what the reference TV uses).
- **DejaVuln** — webOS 3.5 and up, if patches haven't reached your firmware:
  <https://github.com/throwaway96/dejavuln-autoroot>.

Follow the tool's own instructions (it rebuilds/downloads HBC and installs its root service, then
reboots). When it finishes, HBC starts a `dropbear` SSH server as **root** on port `22`, and the
WebOS Brew app list becomes editable.

Verify from the PC:

```sh
ssh -i var/webos_rsa -p 22 root@<TV_IP> id
# uid=0(root) gid=0(root)
```

Notes:

- The port-`22` shell belongs to the HBC service and dies with it. `device/boot.sh` copies HBC's
  `dropbear` (and `telnetd`) to `/var/luna/preferences/webosbrew/` and starts a detached root
  `dropbear` on **2222**, which survives HBC restarts and makes `npm run setup` work with
  `TV_PORT=2222` (the default).
- `autoroot` variants may leave `/var/luna/preferences/devmode_enabled` as a **directory** instead of
  a file. LG's `start-devmode.sh` then reads an empty token and wipes the dev-mode session on the
  next boot (no sshd, no HBC). `device/boot.sh` repairs this from `$PERSIST/devmode_token`; save
  the token there before rebooting after rooting:
  ```sh
  cat /var/luna/preferences/devmode_enabled > /var/luna/preferences/webosbrew/devmode_token
  ```
  Only do that if `devmode_enabled` is a regular file at that moment.
- Root survives reboots (HBC re-applies it at boot). A **firmware update**, factory reset, or a
  Developer Mode reset removes it — repeat from step 1.

## 5. After root

From this repo, with root SSH on 2222 reachable:

```sh
export TV_HOST=<TV_IP>
export TV_KEY=var/webos_rsa
export TV_PASS=<PASSPHRASE>
node tools/tv.js probe      # 2222 root OPEN
npm run setup
```

`device/boot.sh` hooks itself into HBC's `startup.sh` (both copies). `device/renew.sh` keeps the
Developer Mode session alive (it is still needed for the app store / dev-mode services).

## Recovery

| Situation | What to do |
|---|---|
| `9922` is closed | Open the **Developer Mode** app on the TV; its sshd comes back while dev mode is active |
| `2222`/`22` closed but `9922` works | Run the HBC autostart through luna: `luna-send-pub -n 1 luna://org.webosbrew.hbchannel.service/autostart '{}'`, or just reboot |
| HBC icon is gone | Re-install HBC via Dev Manager; then re-run the rooting tool |
| Dev mode expired / apps gone | Re-enable Developer Mode on the TV and refetch the key if the key server rotated it |
| Everything else fails | Factory reset (Settings → General → Reset to initial settings), then repeat from step 1 |

## Cautions

- **Do not update the firmware** if your only root path is an exploit without a patch for the new
  version — check <https://cani.rootmy.tv/> before accepting an update.
- Do not touch the read-only system partition or LG partitions; this project never needs it
  (everything is a bind-mount from `/var/luna/preferences/webosbrew`).
- Never kill `WebAppMgr` on webOS TV Lite 4.x for debugging — it takes the UI down until a power
  cycle.

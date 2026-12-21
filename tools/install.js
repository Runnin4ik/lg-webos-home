#!/usr/bin/env node
/**
 * Full install over root SSH:
 *   1. push device scripts and the bridge to /var/luna/preferences/webosbrew
 *   2. install the QML Home (bind-mount over com.webos.app.fullhome) and enable it on boot
 *   3. add the boot.sh hook to the Homebrew Channel startup script (if present)
 *   4. start the bridge and apply the debloat (skip with SKIP_DEBLOAT=1)
 *
 * Environment: TV_HOST, TV_PORT (2222), TV_USER (root), TV_KEY (var/id_rsa), TV_PASS.
 */
const fs = require('fs');
const path = require('path');
const { ROOT, PERSIST, env, connect, exec, pushFile } = require('./lib');

const SCRIPTS = ['boot.sh', 'home-boot.sh', 'debloat.sh', 'debloat-undo.sh', 'renew.sh', 'patch-preload.sh',
  'launch-app.sh', 'home-bridge.js'];
const HOOK = '[ -f ' + PERSIST + '/boot.sh ] && sh ' + PERSIST + '/boot.sh 200>&-';

(async () => {
  const cfg = env();
  const c = await connect(cfg);
  const skipDebloat = !!process.env.SKIP_DEBLOAT;
  try {
    await exec(c, 'mkdir -p ' + PERSIST);
    for (const f of SCRIPTS) {
      if (skipDebloat && (f === 'debloat.sh' || f === 'debloat-undo.sh')) continue;
      await pushFile(c, path.join(ROOT, 'device', f), PERSIST + '/' + f);
    }
    await exec(c, 'chmod 755 ' + PERSIST + '/*.sh; chmod 644 ' + PERSIST + '/home-bridge.js');
    // keep dropbear/telnetd and the root key in persistent storage so boot.sh can restore them
    const prep =
      'HB=/media/developer/apps/usr/palm/services/org.webosbrew.hbchannel.service; ' +
      'for b in dropbear telnetd; do ' +
      '[ -x ' + PERSIST + '/$b ] || { [ -x "$HB/bin/$b" ] && cp -f "$HB/bin/$b" ' + PERSIST + '/$b && chmod 755 ' + PERSIST + '/$b; }; done; ' +
      '[ -f /home/root/.ssh/authorized_keys ] && cp -f /home/root/.ssh/authorized_keys ' + PERSIST + '/authorized_keys; ' +
      'echo "dropbear=$(test -x ' + PERSIST + '/dropbear && echo yes || echo no) key=$(test -f ' + PERSIST + '/authorized_keys && echo yes || echo no)"';
    console.log(await exec(c, prep));
    console.log('scripts pushed to ' + PERSIST);

    // QML Home
    await pushFile(c, path.join(ROOT, 'device', 'home', 'fullhome.qml'), '/tmp/fullhome.qml');
    await pushFile(c, path.join(ROOT, 'device', 'home', 'install.sh'), '/tmp/install-home.sh');
    const ins = await exec(c, 'sh /tmp/install-home.sh /tmp/fullhome.qml 2>&1 | tail -6');
    console.log('home install:\n' + ins);
    if (!/^OK /m.test(ins)) {
      console.error('Home install failed; stock Home was left/restored.');
      process.exitCode = 1;
      return;
    }
    await exec(c, 'touch ' + PERSIST + '/fullhome-ui.enabled');

    // boot hook in the Homebrew Channel startup script(s)
    const hookCmd =
      'for f in /var/lib/webosbrew/startup.sh /media/developer/apps/usr/palm/services/org.webosbrew.hbchannel.service/startup.sh; do ' +
      'if [ -f "$f" ]; then grep -q "webosbrew/boot.sh" "$f" || echo \'' + HOOK + '\' >> "$f"; echo "hook: $f"; fi; done';
    console.log(await exec(c, hookCmd));

    // bridge
    const bridgeCmd =
      "ps -eo args | grep -q '[h]ome-bridge.js' || (node " + PERSIST + '/home-bridge.js </dev/null >/dev/null 2>&1 &); ' +
      'sleep 2; curl -s -m 3 http://127.0.0.1:8765/apps | head -c 120';
    console.log('bridge:', await exec(c, bridgeCmd));

    if (!skipDebloat) {
      console.log('debloat:\n' + await exec(c, 'sh ' + PERSIST + '/debloat.sh; tail -3 /tmp/debloat.log'));
    }

    console.log('surface-manager:', await exec(c,
      "grep 'LSM NL_VSC' /tmp/var/log/messages 2>/dev/null | grep com.webos.app.fullhome | tail -1"));
    console.log('QML errors:', await exec(c,
      "grep -iE 'main.qml|TypeError|ReferenceError' /tmp/var/log/fullhome 2>/dev/null | grep -v UserInterfaceLayer | tail -3"));
    console.log('done. Reboot once to verify the boot hook brings the Home up by itself.');
  } finally {
    c.end();
  }
})().catch((e) => {
  console.error('FATAL: ' + e.message);
  process.exit(1);
});

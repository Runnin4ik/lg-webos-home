#!/usr/bin/env node
/**
 * Upload the QML Home and install it on the TV.
 *
 *   node tools/deploy-home.js [path/to/fullhome.qml]
 */
const path = require('path');
const { ROOT, env, connect, exec, pushFile } = require('./lib');

(async () => {
  const cfg = env();
  const qml = process.argv[2] || path.join(ROOT, 'device', 'home', 'fullhome.qml');
  const c = await connect(cfg);
  try {
    await pushFile(c, qml, '/tmp/fullhome.qml');
    await pushFile(c, path.join(ROOT, 'device', 'home', 'install.sh'), '/tmp/install-home.sh');
    console.log(await exec(c, 'sh /tmp/install-home.sh /tmp/fullhome.qml 2>&1 | tail -8'));
    console.log('surface-manager:', await exec(c,
      "grep 'LSM NL_VSC' /tmp/var/log/messages 2>/dev/null | grep com.webos.app.fullhome | tail -1"));
    console.log('QML errors:', await exec(c,
      "grep -iE 'main.qml|TypeError|ReferenceError' /tmp/var/log/fullhome 2>/dev/null | grep -v UserInterfaceLayer | tail -3"));
  } finally {
    c.end();
  }
})().catch((e) => {
  console.error('FATAL: ' + e.message);
  process.exit(1);
});

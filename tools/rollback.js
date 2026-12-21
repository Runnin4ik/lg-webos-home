#!/usr/bin/env node
/**
 * Roll back to the stock LG Home and lift the debloat stubs (RAM-only changes).
 *
 *   node tools/rollback.js
 */
const path = require('path');
const { ROOT, PERSIST, env, connect, exec, pushFile } = require('./lib');

(async () => {
  const cfg = env();
  const c = await connect(cfg);
  try {
    await pushFile(c, path.join(ROOT, 'device', 'home', 'rollback.sh'), '/tmp/rollback-home.sh');
    console.log(await exec(c, 'sh /tmp/rollback-home.sh 2>&1 | tail -6'));
    if (await exec(c, 'test -x ' + PERSIST + '/debloat-undo.sh && echo yes')) {
      console.log(await exec(c, 'sh ' + PERSIST + '/debloat-undo.sh'));
    }
    console.log('home mount:', await exec(c, 'mount | grep com.webos.app.fullhome || echo none'));
    console.log('home-boot off: boot hook stays, but without fullhome-ui.enabled it does not mount or launch our Home.');
  } finally {
    c.end();
  }
})().catch((e) => {
  console.error('FATAL: ' + e.message);
  process.exit(1);
});

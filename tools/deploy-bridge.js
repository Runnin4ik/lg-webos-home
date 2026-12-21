#!/usr/bin/env node
/**
 * Upload the local bridge (home-bridge.js + launch-app.sh) and restart it.
 *
 *   node tools/deploy-bridge.js
 */
const path = require('path');
const { ROOT, PERSIST, env, connect, exec, pushFile } = require('./lib');

(async () => {
  const cfg = env();
  const c = await connect(cfg);
  try {
    await pushFile(c, path.join(ROOT, 'device', 'launch-app.sh'), PERSIST + '/launch-app.sh');
    await pushFile(c, path.join(ROOT, 'device', 'home-bridge.js'), PERSIST + '/home-bridge.js');
    console.log(await exec(c, 'chmod 755 ' + PERSIST + '/launch-app.sh; chmod 644 ' + PERSIST + '/home-bridge.js'));
    // stop the old bridge (skip our own sh -c), start the new one
    const restart =
      "for p in $(ps -eo pid,args | grep '[h]ome-bridge.js' | grep -v 'sh -c' | awk '{print $1}'); do kill $p; done; " +
      'sleep 1; (node ' + PERSIST + '/home-bridge.js </dev/null >/dev/null 2>&1 &); sleep 2; ' +
      "ps -eo pid,args | grep '[h]ome-bridge.js' | grep -v 'sh -c' | head -1";
    console.log('bridge:', await exec(c, restart));
    console.log('apps:', await exec(c, 'curl -s -m 4 http://127.0.0.1:8765/apps | head -c 200'));
  } finally {
    c.end();
  }
})().catch((e) => {
  console.error('FATAL: ' + e.message);
  process.exit(1);
});

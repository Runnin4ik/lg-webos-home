#!/usr/bin/env node
/**
 * Small CLI for the TV over root SSH (port 2222 by default).
 *
 *   node tools/tv.js probe
 *   node tools/tv.js root "id" "uname -a"
 *   node tools/tv.js put ./device/boot.sh /var/luna/preferences/webosbrew/boot.sh
 *   node tools/tv.js status
 *   node tools/tv.js reboot
 *
 * Connection settings come from the environment (see tools/lib.js).
 */
const { env, connect, exec, sleep, probe, pushFile } = require('./lib');

const PORTS = { root: 2222, rootLegacy: 22, prisoner: 9922, telnet: 23, ssap: 3000, ssapTls: 3001 };

async function status(c) {
  const cmd = [
    'echo "== home process =="',
    "ps -eo pid,rss,etimes,args | grep '/usr/bin/com.webos.app.fullhome' | grep -v grep | cut -c1-80",
    'echo "== surface-manager (last Home visibility) =="',
    "grep 'LSM NL_VSC' /tmp/var/log/messages 2>/dev/null | grep com.webos.app.fullhome | tail -1",
    'echo "== bridge =="',
    "ps -eo args | grep '[h]ome-bridge.js' | head -1",
    "curl -s -m 3 http://127.0.0.1:8765/apps 2>/dev/null | head -c 200",
    'echo',
    'echo "== debloat stubs =="',
    "grep -cE '/usr/sbin/(remotelogger|contentminer|nudge)' /proc/mounts",
    'echo "== home config =="',
    "tr -d '\\n' < /var/luna/preferences/webosbrew/home-config.json 2>/dev/null",
    'echo',
    'echo "== QML errors =="',
    "grep -iE 'main.qml|TypeError|ReferenceError' /tmp/var/log/fullhome 2>/dev/null | grep -v UserInterfaceLayer | tail -3",
  ].join('; ');
  return exec(c, cmd);
}

async function main() {
  const [cmd, ...rest] = process.argv.slice(2);
  const cfg = env();

  if (cmd === 'probe') {
    for (const [name, port] of Object.entries(PORTS)) {
      console.log(`${String(port).padEnd(5)} ${name.padEnd(9)} ${await probe(cfg.host, port)}`);
    }
    return;
  }

  if (cmd === 'root') {
    if (!rest.length) return console.error('usage: node tools/tv.js root "cmd" ...');
    const c = await connect(cfg);
    try {
      for (const one of rest) console.log(await exec(c, one));
    } finally {
      c.end();
    }
    return;
  }

  if (cmd === 'put') {
    const [local, remote, after] = rest;
    if (!local || !remote) return console.error('usage: node tools/tv.js put <local> <remote> ["chmod ..."]');
    const c = await connect(cfg);
    try {
      console.log('uploaded -> ' + remote + ' (' + (await pushFile(c, local, remote)) + ' bytes)');
      if (after) console.log(await exec(c, after));
    } finally {
      c.end();
    }
    return;
  }

  if (cmd === 'status') {
    const c = await connect(cfg);
    try {
      console.log(await status(c));
    } finally {
      c.end();
    }
    return;
  }

  if (cmd === 'reboot') {
    const c = await connect(cfg);
    console.log(await exec(c, "luna-send -n 1 luna://com.webos.service.sleep/shutdown/machineReboot '{\"reason\":\"remoteKey\"}'"));
    c.end();
    const deadline = Date.now() + 300000;
    while (Date.now() < deadline && (await probe(cfg.host, PORTS.root)) !== 'OPEN') await sleep(3000);
    await sleep(3000);
    const link = await connect(cfg);
    try {
      console.log('TV is back:\n' + (await status(link)));
    } finally {
      link.end();
    }
    return;
  }

  console.log('usage: node tools/tv.js probe|root|put|status|reboot');
  process.exitCode = 1;
}

main().catch((e) => {
  console.error('FATAL: ' + e.message);
  process.exit(1);
});

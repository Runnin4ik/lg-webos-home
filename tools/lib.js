'use strict';
/**
 * Shared helpers: configuration from the environment and a small SSH wrapper.
 *
 * Environment:
 *   TV_HOST   TV IP or hostname (required)
 *   TV_PORT   root SSH port (default 2222)
 *   TV_USER   SSH user (default root)
 *   TV_KEY    path to the private key (default var/id_rsa)
 *   TV_PASS   key passphrase (default empty)
 */
const { Client } = require('ssh2');
const fs = require('fs');
const net = require('net');
const path = require('path');

const ROOT = path.join(__dirname, '..');
const PERSIST = '/var/luna/preferences/webosbrew';

function fail(msg) {
  console.error(msg);
  process.exit(2);
}

function env() {
  const host = process.env.TV_HOST;
  if (!host) {
    fail('TV_HOST is not set.\n' +
      'Example: TV_HOST=192.168.1.50 TV_KEY=var/id_rsa TV_PASS=123456 npm run probe');
  }
  const keyPath = process.env.TV_KEY || path.join(ROOT, 'var', 'id_rsa');
  return {
    host,
    port: Number(process.env.TV_PORT || 2222),
    user: process.env.TV_USER || 'root',
    pass: process.env.TV_PASS || '',
    keyPath,
    persist: PERSIST,
  };
}

function connect(cfg, port, user) {
  return new Promise((resolve, reject) => {
    const c = new Client();
    const opts = {
      host: cfg.host,
      port: port || cfg.port,
      username: user || cfg.user,
      readyTimeout: 20000,
    };
    if (fs.existsSync(cfg.keyPath)) {
      opts.privateKey = fs.readFileSync(cfg.keyPath);
      if (cfg.pass) opts.passphrase = cfg.pass;
    } else if (opts.username === 'root') {
      return reject(new Error('SSH key not found: ' + cfg.keyPath + ' (set TV_KEY)'));
    }
    c.on('ready', () => resolve(c));
    c.on('error', reject);
    c.connect(opts);
  });
}

function exec(c, cmd) {
  return new Promise((resolve) => {
    c.exec(cmd, (err, s) => {
      if (err) return resolve('[' + err.message + ']');
      let out = '';
      s.on('data', (d) => (out += d));
      s.stderr.on('data', (d) => (out += d));
      s.on('close', () => resolve(out.trim()));
    });
  });
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

function probe(host, port) {
  return new Promise((res) => {
    const s = new net.Socket();
    s.setTimeout(1500);
    const done = (v) => { s.destroy(); res(v); };
    s.on('connect', () => done('OPEN'));
    s.on('timeout', () => done('timeout'));
    s.on('error', () => done('closed'));
    s.connect(port, host);
  });
}

/**
 * Upload a file over the root shell in base64 chunks. The TV's dropbear rejects
 * very long exec command lines, so a single base64 line breaks above ~8 KB.
 */
async function pushFile(c, local, remote, chunk = 1500) {
  const data = fs.readFileSync(local).toString('base64');
  await exec(c, ': > ' + remote + '.b64');
  for (let i = 0; i < data.length; i += chunk) {
    await exec(c, "printf '%s' '" + data.slice(i, i + chunk) + "' >> " + remote + '.b64');
  }
  return exec(c, 'base64 -d ' + remote + '.b64 > ' + remote + ' && rm -f ' + remote + '.b64 && chmod 644 ' + remote +
    ' && wc -c < ' + remote);
}

module.exports = { ROOT, PERSIST, env, fail, connect, exec, sleep, probe, pushFile };

#!/usr/bin/env node
/**
 * Upload one file to the TV over the root shell in base64 chunks.
 *
 *   node tools/push-chunked.js <local> <remote> [chunkBytes]
 */
const { env, connect, pushFile } = require('./lib');

async function main() {
  const [local, remote, chunkArg] = process.argv.slice(2);
  if (!local || !remote) {
    console.error('usage: node tools/push-chunked.js <local> <remote> [chunkBytes]');
    process.exit(2);
  }
  const cfg = env();
  const c = await connect(cfg);
  try {
    const out = await pushFile(c, local, remote, parseInt(chunkArg || '1500', 10));
    console.log(out);
  } finally {
    c.end();
  }
}

main().catch((e) => {
  console.error('FATAL: ' + e.message);
  process.exit(1);
});

import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { delimiter, dirname, resolve } from 'node:path';

const require = createRequire(import.meta.url);
const hostNode = process.execPath;
const npmCli = process.env.npm_execpath;
const args = process.argv.slice(2);
const [major, minor] = process.versions.node.split('.').map(Number);

if (!npmCli) {
  throw new Error('Run this script through npm test or npm run test:watch.');
}

// Match the installed Vitest major's engines without raising the SDK's runtime floor.
const supported = (major === 22 && minor >= 12) || major === 24 || major >= 26;
const testNode = supported
  ? hostNode
  : execFileSync(
      hostNode,
      [npmCli, 'exec', '--yes', '--package=node@24.24.0', '--', 'node', '-p', 'process.execPath'],
      { encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit'] },
    ).trim();

const vitestManifest = require.resolve('vitest/package.json');
const vitestCli = resolve(dirname(vitestManifest), require(vitestManifest).bin.vitest);
const testEnv = { ...process.env, PATH: [dirname(testNode), process.env.PATH].join(delimiter) };
execFileSync(testNode, [vitestCli, ...args], { env: testEnv, stdio: 'inherit' });

if (major === 18 && args[0] === 'run') {
  execFileSync(testNode, [npmCli, 'run', 'build'], { env: testEnv, stdio: 'inherit' });
  // Resolve the published export map in both module formats on the actual Node 18 binary.
  execFileSync(
    hostNode,
    [
      '--input-type=module',
      '--eval',
      `import { createRequire } from 'node:module';
       const require = createRequire(import.meta.url);
       for (const entry of ['@tesote.com/sdk', '@tesote.com/sdk/v1', '@tesote.com/sdk/v2']) {
         await import(entry);
         require(entry);
         console.log('Node ' + process.versions.node + ': imported and required ' + entry);
       }`,
    ],
    { stdio: 'inherit' },
  );
}

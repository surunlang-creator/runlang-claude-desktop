#!/usr/bin/env node
import { access, lstat, mkdir, mkdtemp, readFile, rename, rm } from 'node:fs/promises';
import { createWriteStream } from 'node:fs';
import { createHash } from 'node:crypto';
import { execFile, execFileSync, spawn } from 'node:child_process';
import { homedir, tmpdir } from 'node:os';
import { basename, dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { pipeline } from 'node:stream/promises';
import { Readable, Transform } from 'node:stream';
import { promisify } from 'node:util';

const execFileAsync = promisify(execFile);
const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const args = process.argv.slice(2);
const command = args[0] || 'help';
const manifest = JSON.parse(await readFile(join(root, 'release.json'), 'utf8'));
const release = manifest.platforms?.[process.platform];
const option = name => {
  const index = args.indexOf(name);
  if (index < 0) return null;
  if (!args[index + 1] || args[index + 1].startsWith('--')) throw Error(`${name} requires a path`);
  return args[index + 1];
};
const exists = async path => { try { await access(path); return true; } catch { return false; } };
const defaultFolder = process.platform === 'win32'
  ? join(process.env.LOCALAPPDATA || join(homedir(), 'AppData', 'Local'), 'Programs', 'runlang-claude-desktop')
  : join(homedir(), 'Applications');
const folder = resolve(option('--dir') || defaultFolder);
const target = release ? join(folder, release.appName) : folder;

if (command === 'help' || command === '--help' || command === '-h') {
  console.log(`runlang-claude-desktop ${manifest.version} · runlang

Commands:
  install [--dir PATH] [--replace]  Download, verify and install this companion
  open [--dir PATH]                 Open the installed companion
  settings [--dir PATH]             Open Windows companion settings
  doctor [--dir PATH]               Show platform and installation diagnostics

No security settings are changed automatically.`);
  process.exit(0);
}

if (!release) throw Error('Supported platforms are macOS and Windows.');

const executable = process.platform === 'win32'
  ? join(target, command === 'settings' ? release.settingsExecutable : release.executable)
  : target;

if (command === 'doctor') {
  const officialClaude = process.platform === 'darwin'
    ? await exists('/Applications/Claude.app')
    : Boolean(process.env.LOCALAPPDATA) && await exists(join(process.env.LOCALAPPDATA, 'AnthropicClaude'));
  console.log(JSON.stringify({
    packageVersion: manifest.version,
    artifactVersion: release.version,
    platform: process.platform,
    architecture: process.arch,
    node: process.version,
    officialClaude,
    installed: await exists(target),
    target
  }, null, 2));
  process.exit(0);
}

if (command === 'open' || command === 'settings') {
  if (!await exists(executable)) throw Error('Run install first.');
  if (process.platform === 'darwin') execFileSync('/usr/bin/open', [target]);
  else spawn(executable, [], { detached: true, stdio: 'ignore', windowsHide: true }).unref();
  process.exit(0);
}

if (command !== 'install') throw Error('Unknown command. Use --help.');
if (!/^https:\/\/github\.com\/surunlang-creator\/runlang-claude-desktop\/releases\/download\//.test(release.url)) throw Error('Invalid release URL.');
if (!/^[0-9a-f]{64}$/.test(release.sha256)) throw Error('Invalid release checksum.');
if (await exists(target)) {
  if ((await lstat(target)).isSymbolicLink()) throw Error('Refusing a symlink destination.');
  if (!args.includes('--replace')) throw Error('Target exists. Quit the companion, then use --replace.');
}

await mkdir(folder, { recursive: true });
const staging = await mkdtemp(join(tmpdir(), 'runlang-claude-desktop-'));
const archive = join(staging, basename(new URL(release.url).pathname));

try {
  console.log(`Downloading ${release.version} from GitHub Releases…`);
  const response = await fetch(release.url, { signal: AbortSignal.timeout(300000) });
  if (!response.ok || !response.body) throw Error(`Download failed: HTTP ${response.status}`);
  const hash = createHash('sha256');
  let size = 0;
  const verify = new Transform({
    transform(chunk, encoding, callback) {
      size += chunk.length;
      if (size > 250 * 1024 * 1024) return callback(Error('Release exceeds expected size limit.'));
      hash.update(chunk);
      callback(null, chunk);
    }
  });
  await pipeline(Readable.fromWeb(response.body), verify, createWriteStream(archive, { flags: 'wx', mode: 0o600 }));
  if (hash.digest('hex') !== release.sha256) throw Error('SHA-256 mismatch. The companion was not installed.');

  let extracted;
  if (process.platform === 'darwin') {
    const paths = execFileSync('/usr/bin/unzip', ['-Z1', archive], { encoding: 'utf8' }).trim().split('\n');
    if (paths.some(path => !path.startsWith(`${release.appName}/`) || path.split('/').includes('..'))) throw Error('Unexpected archive contents.');
    execFileSync('/usr/bin/ditto', ['-x', '-k', archive, staging]);
    extracted = join(staging, release.appName);
    execFileSync('/usr/bin/codesign', ['--verify', '--deep', '--strict', extracted]);
  } else {
    const { stdout } = await execFileAsync('tar.exe', ['-tf', archive], { encoding: 'utf8', maxBuffer: 8 * 1024 * 1024 });
    const prefix = `${release.archiveRoot}/`;
    const paths = stdout.trim().split(/\r?\n/);
    if (!paths.length || paths.some(path => !path.startsWith(prefix) || path.split('/').includes('..'))) throw Error('Unexpected archive contents.');
    const unpacked = join(staging, 'unpacked');
    await mkdir(unpacked);
    await execFileAsync('tar.exe', ['-xf', archive, '-C', unpacked]);
    extracted = join(unpacked, ...release.archiveRoot.split('/'));
    if (!await exists(join(extracted, release.executable))) throw Error('Windows launcher is missing from the archive.');
  }

  if (await exists(target)) {
    const backup = `${target}.backup-${new Date().toISOString().replaceAll(':', '-')}`;
    await rename(target, backup);
    try { await rename(extracted, target); } catch (error) { await rename(backup, target); throw error; }
    console.log(`Previous installation backed up to ${backup}`);
  } else {
    await rename(extracted, target);
  }
  console.log(`Installed: ${target}\nOpen it with: npx runlang-claude-desktop open`);
} finally {
  await rm(staging, { recursive: true, force: true });
}


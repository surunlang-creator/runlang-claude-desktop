#!/usr/bin/env node
import { access, lstat, mkdir, mkdtemp, readFile, rename, rm } from 'node:fs/promises';
import { createReadStream, createWriteStream } from 'node:fs';
import { createHash } from 'node:crypto';
import { execFile, execFileSync, spawn } from 'node:child_process';
import { get as httpsGet } from 'node:https';
import { homedir, tmpdir } from 'node:os';
import { basename, dirname, join, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';
import { pipeline } from 'node:stream/promises';
import { Transform } from 'node:stream';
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
const quotePowerShell = value => `'${value.replaceAll("'", "''")}'`;
const runPowerShell = async script => {
  const { stdout } = await execFileAsync('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', script], {
    encoding: 'utf8',
    maxBuffer: 16 * 1024 * 1024
  });
  return stdout;
};
const listZip = async archive => {
  const script = [
    '$ErrorActionPreference = "Stop"',
    '[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)',
    'Add-Type -AssemblyName System.IO.Compression.FileSystem',
    `$zip = [IO.Compression.ZipFile]::OpenRead(${quotePowerShell(archive)})`,
    'try { $zip.Entries | ForEach-Object { $_.FullName } } finally { $zip.Dispose() }'
  ].join('; ');
  return (await runPowerShell(script)).trim().split(/\r?\n/).filter(Boolean);
};
const extractZip = async (archive, destination) => {
  const script = [
    '$ErrorActionPreference = "Stop"',
    'Add-Type -AssemblyName System.IO.Compression.FileSystem',
    `[IO.Compression.ZipFile]::ExtractToDirectory(${quotePowerShell(archive)}, ${quotePowerShell(destination)})`
  ].join('; ');
  await runPowerShell(script);
};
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
const downloadFrom = url => new Promise((resolveDownload, rejectDownload) => {
  const request = httpsGet(url, {
    headers: {
      'Accept': 'application/octet-stream',
      'User-Agent': `runlang-claude-desktop/${manifest.version}`
    }
  }, response => {
    const status = response.statusCode || 0;
    const location = response.headers.location;
    if (status >= 300 && status < 400 && location) {
      response.resume();
      resolveDownload(downloadFrom(new URL(location, url)));
      return;
    }
    if (status !== 200) {
      response.resume();
      rejectDownload(Error(`Download failed: HTTP ${status}`));
      return;
    }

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
    pipeline(response, verify, createWriteStream(archive, { flags: 'w', mode: 0o600 }))
      .then(() => resolveDownload(hash.digest('hex')))
      .catch(rejectDownload);
  });
  request.setTimeout(120000, () => request.destroy(Error('Download stalled for 120 seconds.')));
  request.on('error', rejectDownload);
});

try {
  let downloadedHash;
  const bundledArchive = release.bundled ? resolve(root, release.bundled) : null;
  if (bundledArchive && bundledArchive.startsWith(`${root}${sep}`) && await exists(bundledArchive)) {
    console.log(`Using bundled Windows ${release.version} archive…`);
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
    await pipeline(createReadStream(bundledArchive), verify, createWriteStream(archive, { flags: 'w', mode: 0o600 }));
    downloadedHash = hash.digest('hex');
  } else {
    for (let attempt = 1; attempt <= 6; attempt += 1) {
      try {
        console.log(`${attempt === 1 ? 'Downloading' : 'Retrying download of'} ${release.version} from GitHub Releases…`);
        downloadedHash = await downloadFrom(new URL(release.url));
        if (downloadedHash !== release.sha256) throw Error('SHA-256 mismatch.');
        break;
      } catch (error) {
        if (attempt === 6) throw error;
        console.warn(`Download attempt ${attempt} failed: ${error.message}. Retrying…`);
        await new Promise(resolveDelay => setTimeout(resolveDelay, attempt * 1500));
      }
    }
  }
  if (downloadedHash !== release.sha256) throw Error('SHA-256 mismatch. The companion was not installed.');

  let extracted;
  if (process.platform === 'darwin') {
    const paths = execFileSync('/usr/bin/unzip', ['-Z1', archive], { encoding: 'utf8' }).trim().split('\n');
    if (paths.some(path => !path.startsWith(`${release.appName}/`) || path.split('/').includes('..'))) throw Error('Unexpected archive contents.');
    execFileSync('/usr/bin/ditto', ['-x', '-k', archive, staging]);
    extracted = join(staging, release.appName);
    execFileSync('/usr/bin/codesign', ['--verify', '--deep', '--strict', extracted]);
  } else {
    const prefix = `${release.archiveRoot}/`;
    const allowedDirectories = new Set();
    let directory = '';
    for (const segment of release.archiveRoot.split('/')) {
      directory = directory ? `${directory}/${segment}` : segment;
      allowedDirectories.add(`${directory}/`);
    }
    const paths = (await listZip(archive)).map(path => path.replaceAll('\\', '/'));
    if (!paths.some(path => path.startsWith(prefix)) || paths.some(path =>
      path.split('/').includes('..')
      || (!path.startsWith(prefix) && !allowedDirectories.has(path))
    )) throw Error('Unexpected archive contents.');
    const unpacked = join(staging, 'unpacked');
    await mkdir(unpacked);
    await extractZip(archive, unpacked);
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


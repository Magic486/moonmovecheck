'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { createHash } = require('node:crypto');

function safeDirectory(root) {
  const resolved = path.resolve(root);
  const stat = fs.lstatSync(resolved);
  if (stat.isSymbolicLink() || !stat.isDirectory()) {
    throw new Error('Expected a directory, not a link: ' + root);
  }
  return fs.realpathSync.native(resolved);
}

function checkWriteProfile(profile) {
  if (process.platform === 'win32' && profile === 'posix') {
    throw new Error('Writing Windows targets requires the windows or fat32 profile');
  }
}

function prepareRepair(source, target, profile) {
  checkWriteProfile(profile);
  const old = safeDirectory(source);
  const next = safeDirectory(target);
  const isInside = (parent, child) => {
    const relative = path.relative(parent, child);
    return !path.isAbsolute(relative) && relative.split(path.sep)[0] !== '..';
  };
  if (isInside(old, next) || isInside(next, old)) {
    throw new Error('Source and target roots must not overlap');
  }
}

function segments(relative) {
  const parts = relative.split('/');
  if (parts.some(part => !part || part === '.' || part === '..' || part.includes('\0') ||
      (process.platform === 'win32' && /[\\:]/.test(part)))) {
    throw new Error('Invalid relative path: ' + relative);
  }
  return parts;
}

function directory(root, parts, create) {
  let current = root;
  for (const part of parts) {
    current = path.join(current, part);
    if (create) {
      try {
        fs.mkdirSync(current);
      } catch (error) {
        if (error.code !== 'EEXIST') throw error;
      }
    }
    const stat = fs.lstatSync(current);
    if (!stat.isDirectory() || stat.isSymbolicLink()) {
      throw new Error('Blocked directory: ' + part);
    }
  }
  return current;
}

function fingerprint(file) {
  const observed = fs.lstatSync(file, { bigint: true });
  if (!observed.isFile() || observed.isSymbolicLink()) throw new Error('Expected a regular file');
  const fd = fs.openSync(file, fs.constants.O_RDONLY | (fs.constants.O_NOFOLLOW || 0));
  try {
    const before = fs.fstatSync(fd, { bigint: true });
    if (!before.isFile() || observed.ino !== before.ino || observed.dev !== before.dev) {
      throw new Error('File changed during open');
    }
    const buffer = Buffer.allocUnsafe(128 * 1024);
    const hash = createHash('sha256');
    let size = 0n;
    for (;;) {
      const count = fs.readSync(fd, buffer, 0, buffer.length, null);
      if (!count) break;
      hash.update(buffer.subarray(0, count));
      size += BigInt(count);
    }
    const after = fs.fstatSync(fd, { bigint: true });
    const current = fs.lstatSync(file, { bigint: true });
    if (before.size !== size || after.size !== size || before.mtimeNs !== after.mtimeNs ||
        before.ctimeNs !== after.ctimeNs || current.ino !== after.ino || current.dev !== after.dev ||
        current.mtimeNs !== after.mtimeNs || current.ctimeNs !== after.ctimeNs) {
      throw new Error('File changed during read');
    }
    return { size: size.toString(), sha256: hash.digest('hex') };
  } finally {
    fs.closeSync(fd);
  }
}

function scanTree(rootPath, readContents) {
  const root = safeDirectory(rootPath);
  const result = { files: [], directories: [], issues: [] };
  const pending = [{ relative: '', full: root }];
  while (pending.length) {
    const { relative, full } = pending.pop();
    try {
      const stat = fs.lstatSync(full);
      if (!stat.isDirectory() || stat.isSymbolicLink()) throw new Error('Directory changed during scan');
      // Round-trip bytes on POSIX, where names need not be UTF-8.
      const entries = fs.readdirSync(full, { encoding: 'buffer' }).sort(Buffer.compare);
      for (const bytes of entries) {
        const name = bytes.toString('utf8');
        const child = relative ? relative + '/' + name : name;
        if (!Buffer.from(name, 'utf8').equals(bytes)) {
          result.issues.push({ path: relative, reason: 'Non-UTF-8 entry: ' + bytes.toString('hex') });
          continue;
        }
        const absolute = path.join(full, name);
        try {
          const stat = fs.lstatSync(absolute);
          if (stat.isDirectory() && !stat.isSymbolicLink()) {
            result.directories.push(child);
            pending.push({ relative: child, full: absolute });
          } else if (stat.isFile() && !stat.isSymbolicLink()) {
            result.files.push(readContents ? { path: child, ...fingerprint(absolute) } : { path: child });
          } else {
            result.issues.push({ path: child, reason: 'Link or unsupported file type' });
          }
        } catch (error) {
          result.issues.push({ path: child, reason: error.code || error.message });
        }
      }
    } catch (error) {
      result.issues.push({ path: relative, reason: error.code || error.message });
    }
  }
  const byPath = (a, b) => a.path < b.path ? -1 : a.path > b.path ? 1 : 0;
  result.files.sort(byPath);
  result.directories.sort();
  result.issues.sort(byPath);
  return result;
}

function copyOne(sourceRoot, sourcePath, targetRoot, targetPath, size, sha256) {
  try {
    const sourceParts = segments(sourcePath);
    const targetParts = segments(targetPath);
    const source = path.join(directory(safeDirectory(sourceRoot), sourceParts.slice(0, -1), false), sourceParts.at(-1));
    const parent = directory(safeDirectory(targetRoot), targetParts.slice(0, -1), true);
    const target = path.join(parent, targetParts.at(-1));
    const expected = actual => actual.size === size && actual.sha256 === sha256;
    if (!expected(fingerprint(source))) return 'Source differs from approved inventory';
    const tempDir = fs.mkdtempSync(path.join(parent, '.moonmovecheck-'));
    const staged = path.join(tempDir, 'file');
    try {
      fs.copyFileSync(source, staged, fs.constants.COPYFILE_EXCL);
      if (!expected(fingerprint(staged))) return 'Source changed while copying';
      try {
        fs.linkSync(staged, target);
      } catch (error) {
        if (!['EPERM', 'EOPNOTSUPP', 'ENOTSUP', 'ENOSYS'].includes(error.code)) throw error;
        // FAT32 and exFAT may only support an exclusive copy.
        fs.copyFileSync(staged, target, fs.constants.COPYFILE_EXCL);
      }
      if (!expected(fingerprint(target))) return 'Content did not match on readback';
    } finally {
      if (fs.existsSync(staged)) fs.unlinkSync(staged);
      fs.rmdirSync(tempDir);
    }
    return '';
  } catch (error) {
    return error.code || error.message;
  }
}

module.exports = {
  scan: root => JSON.stringify(scanTree(root, true)),
  layout(root) {
    const result = scanTree(root, false);
    return JSON.stringify({ ...result, files: result.files.map(file => file.path) });
  },
  copyOne,
  checkWriteProfile,
  prepareRepair,
  ensureDirectory(root, relative) {
    try {
      directory(safeDirectory(root), segments(relative), true);
      return '';
    } catch (error) {
      return error.code || error.message;
    }
  },
  readText: file => fs.readFileSync(file, 'utf8'),
  writeText: (file, text) => fs.writeFileSync(file, text + '\n', { encoding: 'utf8', flag: 'wx' }),
};

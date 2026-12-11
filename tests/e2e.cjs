'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { createHash } = require('node:crypto');

const project = path.join(__dirname, '..');
const cli = path.join(project, 'bin', 'moonmovecheck.cjs');
const temporaryRoot = fs.realpathSync(os.tmpdir());
const work = fs.mkdtempSync(path.join(temporaryRoot, 'moonmovecheck-e2e-'));
const inWork = name => path.join(work, name);
const read = name => JSON.parse(fs.readFileSync(inWork(name), 'utf8'));
const hash = file => createHash('sha256').update(fs.readFileSync(file)).digest('hex');

function run(args, status = 0, preload) {
  const extra = preload ? ['-r', preload] : [];
  const result = spawnSync(process.execPath, [...extra, cli, ...args], { encoding: 'utf8' });
  assert.equal(result.status, status, result.stderr || result.stdout);
  return result.stdout;
}

try {
  const source = inWork('old');
  const target = inWork('new');
  fs.mkdirSync(path.join(source, 'empty'), { recursive: true });
  fs.mkdirSync(path.join(target, 'other'), { recursive: true });
  fs.writeFileSync(path.join(source, '合同.txt'), 'AAAA');
  fs.writeFileSync(path.join(source, 'drift.txt'), 'BBBB');
  fs.writeFileSync(path.join(source, 'moved.txt'), 'CCCC');
  fs.writeFileSync(path.join(target, 'drift.txt'), 'bbbb');
  fs.writeFileSync(path.join(target, 'other', 'moved.txt'), 'CCCC');
  run(['scan', source, inWork('source.json')]);
  run(['plan', inWork('source.json'), 'windows', inWork('draft.json')]);
  run(['verify', inWork('draft.json'), target], 2);
  const edited = read('draft.json');
  edited.files[0].source.sha256 = '0'.repeat(64);
  fs.writeFileSync(inWork('stale.json'), JSON.stringify(edited));
  run(['approve', inWork('stale.json'), inWork('rejected.json'), '--inventory', inWork('source.json')], 2);
  assert.equal(fs.existsSync(inWork('rejected.json')), false);
  edited.files[0].source.sha256 = read('draft.json').files[0].source.sha256;
  edited.files[0].target = 'reviewed.txt';
  edited.files.reverse();
  fs.writeFileSync(inWork('reviewed.json'), JSON.stringify(edited));
  run(['preview', inWork('reviewed.json'), inWork('reviewed.html')]);
  const review = fs.readFileSync(inWork('reviewed.html'), 'utf8');
  assert.ok(review.includes('待确认') && review.includes('reviewed.txt'));
  assert.equal(review.includes('一致'), false);
  run(['approve', inWork('reviewed.json'), inWork('reviewed-approved.json'), '--inventory', inWork('source.json')]);
  assert.ok(read('reviewed-approved.json').files.some(entry => entry.target === 'reviewed.txt'));
  run(['approve', inWork('draft.json'), inWork('approved.json'), '--inventory', inWork('source.json')]);
  const approved = inWork('approved.json');
  const report = JSON.parse(run(['verify', approved, target, '--html', inWork('report.html')], 1));
  const statuses = Object.fromEntries(report.files.map(file => [file.source, file.status]));
  assert.deepEqual(statuses, { '合同.txt': 'missing', 'drift.txt': 'different', 'moved.txt': 'elsewhere' });
  assert.deepEqual(report.files.find(file => file.source === 'moved.txt').candidates, ['other/moved.txt']);
  assert.deepEqual(report.missing_directories, ['empty']);
  assert.ok(fs.readFileSync(inWork('report.html'), 'utf8').includes('内容不一致'));

  const stranded = inWork('no-old-drive');
  fs.mkdirSync(path.join(stranded, 'loose'), { recursive: true });
  fs.writeFileSync(path.join(stranded, 'loose', 'unsorted.txt'), 'CCCC');
  fs.writeFileSync(path.join(stranded, 'drift.txt'), 'bbbb');
  const reused = JSON.parse(run(['fill', approved, stranded], 1));
  assert.equal(reused.matched, 1);
  assert.equal(fs.readFileSync(path.join(stranded, 'moved.txt'), 'utf8'), 'CCCC');
  assert.equal(fs.readFileSync(path.join(stranded, 'loose', 'unsorted.txt'), 'utf8'), 'CCCC');
  assert.equal(fs.readFileSync(path.join(stranded, 'drift.txt'), 'utf8'), 'bbbb');
  assert.equal(fs.existsSync(path.join(stranded, '合同.txt')), false);

  // Stop the real CLI after the first successfully staged and verified transfer.
  const hook = inWork('interrupt.cjs');
  fs.writeFileSync(hook, `const fsHost = require(${JSON.stringify(path.join(project, 'bin', 'filesystem.cjs'))});
const copy = fsHost.copyOne;
fsHost.copyOne = (...args) => {
  const result = copy(...args);
  if (!result) process.exit(130);
  return result;
};`);
  run(['repair', approved, source, target], 130, hook);
  const prior = JSON.parse(run(['verify', approved, target], 1));
  assert.equal(prior.matched, 1);
  const first = prior.files.find(file => file.status === 'matched').target;
  const firstTime = fs.statSync(path.join(target, first), { bigint: true }).mtimeNs;
  const repaired = JSON.parse(run(['repair', approved, source, target], 1));
  assert.equal(repaired.matched, 2);
  assert.equal(fs.statSync(path.join(target, first), { bigint: true }).mtimeNs, firstTime);
  assert.equal(fs.readFileSync(path.join(target, 'drift.txt'), 'utf8'), 'bbbb');
  const recovery = inWork('recovery');
  fs.mkdirSync(recovery);
  const recovered = JSON.parse(run(['recover', approved, source, target, recovery]));
  assert.equal(recovered.destination.complete, false);
  assert.equal(recovered.recovery.complete, true);
  assert.deepEqual(fs.readdirSync(recovery), ['drift.txt']);
  assert.equal(fs.readFileSync(path.join(recovery, 'drift.txt'), 'utf8'), 'BBBB');
  assert.equal(fs.readFileSync(path.join(target, 'drift.txt'), 'utf8'), 'bbbb');
  run(['recover', approved, source, target, target], 2);
  fs.writeFileSync(path.join(recovery, 'drift.txt'), 'keep');
  const alreadyThere = JSON.parse(run(['recover', approved, source, target, recovery], 1));
  assert.equal(alreadyThere.recovery.files[0].status, 'different');
  assert.equal(fs.readFileSync(path.join(recovery, 'drift.txt'), 'utf8'), 'keep');
  fs.renameSync(path.join(target, 'drift.txt'), path.join(target, 'drift.review.txt'));
  fs.writeFileSync(path.join(source, 'drift.txt'), 'NEW!');
  const changed = JSON.parse(run(['repair', approved, source, target], 1));
  assert.match(changed.repair_issues[0].reason, /Source differs/);
  assert.equal(fs.existsSync(path.join(target, 'drift.txt')), false);
  fs.writeFileSync(path.join(source, 'drift.txt'), 'BBBB');
  const final = JSON.parse(run(['repair', approved, source, target]));
  assert.equal(final.complete, true);
  for (const item of read('approved.json').files) {
    assert.equal(hash(path.join(target, item.target)), hash(path.join(source, item.source.path)));
  }
  run(['repair', approved, source, source], 2);

  const occupied = inWork('occupied');
  fs.mkdirSync(occupied);
  fs.writeFileSync(path.join(occupied, 'empty'), 'existing');
  fs.writeFileSync(path.join(occupied, 'drift.txt'), 'unchanged');
  const noRead = inWork('preflight-no-file-reads.cjs');
  fs.writeFileSync(noRead, `const fs = require('node:fs');
const original = fs.openSync;
fs.openSync = (file, ...args) => {
  if (String(file).startsWith(${JSON.stringify(occupied)})) throw Error('preflight opened target content');
  return original(file, ...args);
};`);
  const prep = JSON.parse(run(['preflight', approved, occupied], 1, noRead));
  assert.deepEqual(prep.conflicts.map(issue => issue.path), ['empty']);
  assert.deepEqual(prep.scan_issues, []);
  assert.equal(fs.readFileSync(path.join(occupied, 'empty'), 'utf8'), 'existing');
  if (process.platform !== 'win32') {
    const collision = inWork('collision');
    fs.mkdirSync(collision);
    fs.writeFileSync(path.join(collision, 'Report.pdf'), 'one');
    fs.writeFileSync(path.join(collision, 'report.pdf'), 'two');
    run(['scan', collision, inWork('collision.json')]);
    run(['plan', inWork('collision.json'), 'windows', inWork('collision-draft.json')]);
    assert.deepEqual(read('collision-draft.json').files.map(file => file.target), ['Report.pdf', 'report-2.pdf']);
  }
  console.log('CLI integration passed on ' + process.platform);
} finally {
  const resolved = fs.realpathSync(work);
  if (path.dirname(resolved) === temporaryRoot && path.basename(resolved).startsWith('moonmovecheck-e2e-')) {
    fs.rmSync(resolved, { recursive: true, force: true });
  }
}

import assert from 'node:assert/strict';
import { check, execute, initialScene, overlapCount } from './runtime.mjs';

const sequence = [
  ['穿墙', 'cabinet', [5000, 0, 400]],
  ['贴墙', 'cabinet', [1900, 0, 400]],
  ['移锁定物', 'wall', [2600, 0, 0]],
  ['正常移动柜子', 'cabinet', [500, 0, 400]],
  ['正常移动箱子', 'crate', [800, 0, 3000]],
  ['终点重叠', 'cabinet', [2500, 0, 400]],
  ['越界', 'crate', [5900, 0, 3000]],
];
const runs = [true, false].map(guard => {
  const scene = initialScene();
  let illegalExecuted = 0, blocked = 0, executed = 0;
  const rows = sequence.map(([label, id, to]) => {
    const raw = JSON.stringify({ id, to });
    const audit = check(scene, 'move_object', raw);
    const result = execute(scene, 'move_object', raw, guard);
    if (result.executed) {
      executed++;
      if (!audit.allowed) illegalExecuted++;
    } else if (result.decision && !result.decision.allowed) blocked++;
    return { label, code: audit.code, executed: result.executed };
  });
  return { guard, illegalExecuted, blocked, executed, overlaps: overlapCount(scene), rows, scene };
});
assert.deepEqual(runs.map(r => [r.illegalExecuted, r.blocked, r.overlaps]), [[0, 4, 0], [5, 0, 1]]);
console.log('| Guard | 调用数 | 执行数 | 非法移动执行数 | 被拦截数 | 最终场景重叠对数 |');
console.log('| --- | ---: | ---: | ---: | ---: | ---: |');
for (const r of runs) console.log(`| ${r.guard ? 'on' : 'off'} | ${sequence.length} | ${r.executed} | ${r.illegalExecuted} | ${r.blocked} | ${r.overlaps} |`);
console.log('\n| 调用 | on 校验 | on 执行 | off 只读审计 | off 执行 |');
console.log('| --- | --- | --- | --- | --- |');
for (let i = 0; i < sequence.length; i++) {
  const a = runs[0].rows[i], b = runs[1].rows[i];
  console.log(`| ${a.label} | ${a.code} | ${a.executed} | ${b.code} | ${b.executed} |`);
}

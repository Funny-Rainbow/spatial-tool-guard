import test from 'node:test';
import assert from 'node:assert/strict';
import { execute, initialScene } from './runtime.mjs';

const cabinet = { id: 'cabinet', to: [1900, 0, 400] };
const crate = { id: 'crate', to: [800, 0, 3000] };
for (const guard of [true, false]) {
  test(`batch commits both updates (guard=${guard})`, () => {
    const scene = initialScene();
    const result = execute(scene, 'move_objects', JSON.stringify({ moves: [cabinet, crate] }), guard);
    assert.equal(result.executed, true);
    assert.deepEqual(result.moves, [cabinet, crate]);
    assert.deepEqual(scene.objects[0].min, cabinet.to);
    assert.deepEqual(scene.objects[2].min, crate.to);
  });
  for (const moves of [[], [cabinet, cabinet], [crate, { id: 'ghost', to: [0, 0, 0] }],
    [crate, { id: 'cabinet', to: [0.5, 0, 0] }]]) {
    test(`invalid batch never partially writes (guard=${guard}, moves=${JSON.stringify(moves)})`, () => {
      const scene = initialScene(), before = structuredClone(scene);
      assert.equal(execute(scene, 'move_objects', JSON.stringify({ moves }), guard).executed, false);
      assert.deepEqual(scene, before);
    });
  }
}

test('guard rejects endpoint overlap for moving peers without writing', () => {
  const scene = initialScene(), before = structuredClone(scene);
  const result = execute(scene, 'move_objects', JSON.stringify({ moves: [
    { id: 'cabinet', to: [500, 0, 3000] }, crate,
  ] }), true);
  assert.equal(result.decision.code, 'COLLISION');
  assert.equal(result.decision.index, 1);
  assert.deepEqual(scene, before);
});

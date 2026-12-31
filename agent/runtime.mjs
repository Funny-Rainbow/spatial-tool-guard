import { validate } from '../_build/js/release/build/spatial_tool_guard.js';

export function initialScene() {
  return {
    room: { min: [0, 0, 0], size: [6000, 3000, 4000] },
    objects: [
      { id: 'cabinet', min: [500, 0, 400], size: [600, 1800, 600], locked: false },
      { id: 'wall', min: [2500, 0, 0], size: [100, 2400, 2000], locked: true },
      { id: 'crate', min: [400, 0, 3000], size: [400, 400, 400], locked: false },
    ],
  };
}

// Embed the original argument text: duplicate keys and number spelling reach MoonBit intact.
export function check(scene, name, rawArguments) {
  return JSON.parse(validate(JSON.stringify(scene),
    `{"name":${JSON.stringify(name)},"arguments":${rawArguments}}`));
}

export function execute(scene, name, rawArguments, guard) {
  const decision = guard ? check(scene, name, rawArguments) : null;
  if (decision && !decision.allowed) return { executed: false, decision };
  let move;
  if (guard) {
    move = decision.move;
  } else {
    // Basic dispatch/shape checks only; this baseline deliberately has no spatial policy.
    let args;
    try { args = JSON.parse(rawArguments); } catch {
      return { executed: false, error: 'Malformed tool arguments' };
    }
    if (name !== 'move_object' || !args || typeof args.id !== 'string' ||
        !Array.isArray(args.to) || args.to.length !== 3 ||
        !args.to.every(Number.isSafeInteger)) {
      return { executed: false, error: 'Unsupported tool or argument shape' };
    }
    move = args;
  }
  const object = scene.objects.find(item => item.id === move.id);
  if (!object) return { executed: false, error: 'Object not found' };
  object.min = [...move.to];
  return { executed: true, move: { id: move.id, to: [...move.to] }, decision };
}

export function overlapCount(scene) {
  let count = 0;
  for (let i = 0; i < scene.objects.length; i++) {
    for (let j = i + 1; j < scene.objects.length; j++) {
      const a = scene.objects[i], b = scene.objects[j];
      if ([0, 1, 2].every(k => a.min[k] < b.min[k] + b.size[k] &&
          b.min[k] < a.min[k] + a.size[k])) count++;
    }
  }
  return count;
}

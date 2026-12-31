import test from 'node:test';
import assert from 'node:assert/strict';
import { runAgent } from './minimal_agent.mjs';

function tool(to, raw) {
  return { role: 'assistant', content: null, tool_calls: [{
    id: 'call_test', type: 'function', function: {
      name: 'move_object', arguments: raw ?? JSON.stringify({ id: 'cabinet', to }),
    },
  }] };
}
async function scripted(replies, guard) {
  const originalFetch = globalThis.fetch, originalLog = console.log;
  const names = ['OPENAI_BASE_URL', 'OPENAI_API_KEY', 'OPENAI_MODEL'];
  const previous = names.map(name => process.env[name]);
  const requests = [];
  process.env.OPENAI_BASE_URL = 'https://example.invalid/v1';
  process.env.OPENAI_API_KEY = 'local-test-placeholder';
  process.env.OPENAI_MODEL = 'local-test';
  globalThis.fetch = async (url, options) => {
    assert.equal(String(url), 'https://example.invalid/v1/chat/completions');
    requests.push(JSON.parse(options.body));
    assert.ok(replies.length, 'Unexpected extra model request');
    return { ok: true, json: async () => ({ choices: [{ message: replies.shift() }] }) };
  };
  console.log = () => {};
  try { return { summary: await runAgent({ guard }), requests }; }
  finally {
    globalThis.fetch = originalFetch;
    console.log = originalLog;
    names.forEach((name, i) => {
      if (previous[i] === undefined) delete process.env[name];
      else process.env[name] = previous[i];
    });
  }
}

test('denial feedback reaches model, corrected move updates scene', async () => {
  const { summary, requests } = await scripted([
    tool([5000, 0, 400]), tool([1900, 0, 400]), { role: 'assistant', content: '完成' },
  ], true);
  assert.equal(summary.modelCalls, 3);
  assert.equal(summary.blocked, 1);
  assert.equal(summary.executed, 1);
  assert.deepEqual(summary.scene.objects[0].min, [1900, 0, 400]);
  const feedback = JSON.parse(requests[1].messages.at(-1).content);
  assert.equal(feedback.decision.code, 'COLLISION');
  assert.deepEqual(feedback.scene.objects[0].min, [500, 0, 400]);
});

test('initial attempt plus three retries; duplicate argument keys remain rejected', async () => {
  const raw = '{"id":"cabinet","id":"cabinet","to":[1900,0,400]}';
  const { summary, requests } = await scripted(Array.from({ length: 4 }, () => tool(null, raw)), true);
  assert.equal(summary.modelCalls, 4);
  assert.equal(summary.blocked, 4);
  assert.equal(summary.executed, 0);
  assert.equal(JSON.parse(requests[1].messages.at(-1).content).decision.code, 'INVALID_CALL');
});

test('off executes crossing and never sends audit rejection to model', async () => {
  const { summary, requests } = await scripted([
    tool([5000, 0, 400]), { role: 'assistant', content: '完成' },
  ], false);
  assert.equal(summary.executed, 1);
  assert.equal(summary.illegalExecuted, 1);
  assert.equal(summary.blocked, 0);
  const feedback = JSON.parse(requests[1].messages.at(-1).content);
  assert.equal(feedback.decision, null);
  assert.deepEqual(feedback.scene.objects[0].min, [5000, 0, 400]);
});

function batchTool(moves) {
  const message = tool(null);
  message.tool_calls[0].function = { name: 'move_objects', arguments: JSON.stringify({ moves }) };
  return message;
}

test('batch schema is advertised and successful batch reaches model with updated scene', async () => {
  const moves = [{ id: 'cabinet', to: [1900, 0, 400] }, { id: 'crate', to: [800, 0, 3000] }];
  const { summary, requests } = await scripted([
    batchTool(moves), { role: 'assistant', content: '完成' },
  ], true);
  const schema = requests[0].tools.find(tool => tool.function.name === 'move_objects').function.parameters;
  assert.deepEqual(schema.required, ['moves']);
  assert.equal(schema.properties.moves.minItems, 1);
  assert.equal(schema.properties.moves.items.additionalProperties, false);
  assert.equal(summary.executed, 1);
  assert.equal(summary.blocked, 0);
  const feedback = JSON.parse(requests[1].messages.at(-1).content);
  assert.deepEqual(feedback.moves, moves);
  assert.deepEqual(feedback.decision.moves, moves);
  assert.deepEqual(feedback.scene.objects[0].min, moves[0].to);
  assert.deepEqual(feedback.scene.objects[2].min, moves[1].to);
});

test('batch indexed denial reaches model and leaves the whole scene unchanged', async () => {
  const { summary, requests } = await scripted([
    batchTool([{ id: 'crate', to: [800, 0, 3000] }, { id: 'cabinet', to: [5000, 0, 400] }]),
    { role: 'assistant', content: '停止' },
  ], true);
  assert.equal(summary.executed, 0);
  assert.equal(summary.blocked, 1);
  const feedback = JSON.parse(requests[1].messages.at(-1).content);
  assert.equal(feedback.decision.index, 2);
  assert.equal(feedback.decision.code, 'COLLISION');
  assert.equal('moves' in feedback.decision, false);
  assert.deepEqual(summary.scene.objects[0].min, [500, 0, 400]);
  assert.deepEqual(summary.scene.objects[2].min, [400, 0, 3000]);
});

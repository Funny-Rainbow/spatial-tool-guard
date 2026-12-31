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

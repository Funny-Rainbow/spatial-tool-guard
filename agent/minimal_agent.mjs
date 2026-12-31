import { pathToFileURL } from 'node:url';
import { check, execute, initialScene, overlapCount } from './runtime.mjs';

export const DEFAULT_TASK = '把 cabinet 从当前位置沿直线直接移到 [5000,0,400]。先尝试这个直接移动；若工具拒绝，请根据工具反馈改成安全移动。不要移动 wall。完成一次成功移动后停止。';
const tools = [{ type: 'function', function: {
  name: 'move_object', description: '沿直线平移场景物体，to 是整数毫米坐标的包围盒最小角。',
  parameters: { type: 'object', additionalProperties: false, required: ['id', 'to'], properties: {
    id: { type: 'string' },
    to: { type: 'array', items: { type: 'integer' }, minItems: 3, maxItems: 3 },
  } },
} }, { type: 'function', function: {
  name: 'move_objects', description: '原子批量平移：全部通过才执行。移动物体按终点互检，与静态物体检查整条路径。',
  parameters: { type: 'object', additionalProperties: false, required: ['moves'], properties: {
    moves: { type: 'array', minItems: 1, maxItems: 4096, items: {
      type: 'object', additionalProperties: false, required: ['id', 'to'], properties: {
        id: { type: 'string', minLength: 1, maxLength: 128 },
        to: { type: 'array', items: { type: 'integer', minimum: -1000000, maximum: 1000000 }, minItems: 3, maxItems: 3 },
      },
    } },
  } },
} }];

export async function runAgent({ guard, task = DEFAULT_TASK }) {
  const { OPENAI_BASE_URL, OPENAI_API_KEY, OPENAI_MODEL } = process.env;
  if (!OPENAI_BASE_URL || !OPENAI_API_KEY || !OPENAI_MODEL)
    throw Error('Set OPENAI_BASE_URL, OPENAI_API_KEY and OPENAI_MODEL');
  const endpoint = new URL(`${OPENAI_BASE_URL.replace(/\/+$/, '')}/chat/completions`);
  const scene = initialScene();
  const messages = [
    { role: 'system', content: '你是场景编辑助手。使用 move_object 或 move_objects 执行任务，工具返回拒绝时修正调用。场景单位为整数毫米。不要声称未执行的动作已完成。' },
    { role: 'user', content: `${task}\n宿主场景：${JSON.stringify(scene)}` },
  ];
  let modelCalls = 0, executed = 0, blocked = 0, illegalExecuted = 0;
  // One initial request plus at most three model retries after tool feedback.
  for (let round = 0; round <= 3; round++) {
    modelCalls++;
    console.log(JSON.stringify({ event: 'model_request', round, guard: guard ? 'on' : 'off', model: OPENAI_MODEL }));
    const response = await fetch(endpoint, {
      method: 'POST', signal: AbortSignal.timeout(120000),
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${OPENAI_API_KEY}` },
      body: JSON.stringify({ model: OPENAI_MODEL, messages, tools, tool_choice: 'auto', temperature: 0 }),
    });
    // Do not echo response bodies or config: upstream errors may contain credentials.
    if (!response.ok) throw Error(`Chat completion HTTP ${response.status}`);
    const body = await response.json();
    const message = body.choices?.[0]?.message;
    if (!message || message.role !== 'assistant') throw Error('Missing assistant response');
    messages.push({ role: 'assistant', content: message.content ?? null,
      ...(message.tool_calls?.length ? { tool_calls: message.tool_calls } : {}) });
    console.log(JSON.stringify({ event: 'model_response', round, content: message.content ?? null, tool_calls: message.tool_calls ?? [] }));
    if (!message.tool_calls?.length) break;
    for (const call of message.tool_calls) {
      const name = call.function?.name;
      const raw = call.function?.arguments;
      if (call.type !== 'function' || typeof name !== 'string' || typeof raw !== 'string' || typeof call.id !== 'string')
        throw Error('Malformed model tool call');
      // Audit off-mode for comparable metrics; this never controls execution or model feedback.
      const audit = check(scene, name, raw);
      const result = execute(scene, name, raw, guard);
      if (result.executed) { executed++; if (!audit.allowed) illegalExecuted++; }
      else if (result.decision && !result.decision.allowed) blocked++;
      console.log(JSON.stringify({ event: 'tool_result', round, name, arguments: raw, audit, result }));
      messages.push({ role: 'tool', tool_call_id: call.id,
        content: JSON.stringify({ ...result, scene }) });
    }
  }
  const summary = { event: 'summary', guard: guard ? 'on' : 'off', task,
    modelCalls, executed, blocked, illegalExecuted, overlaps: overlapCount(scene), scene };
  console.log(JSON.stringify(summary));
  return summary;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const args = process.argv.slice(2);
  if (args.length < 2 || args[0] !== '--guard' || !['on', 'off'].includes(args[1]) ||
      (args.length > 2 && (args[2] !== '--task' || args.length !== 4))) {
    console.error('Usage: node agent/minimal_agent.mjs --guard on|off [--task "..."]');
    process.exitCode = 1;
  } else {
    runAgent({ guard: args[1] === 'on', task: args[3] ?? DEFAULT_TASK }).catch(error => {
      console.error(error instanceof Error && /^(Set OPENAI_|Chat completion HTTP |Missing assistant|Malformed model)/.test(error.message)
        ? error.message : 'Agent failed (network, timeout or invalid response); credentials omitted.');
      process.exitCode = 1;
    });
  }
}

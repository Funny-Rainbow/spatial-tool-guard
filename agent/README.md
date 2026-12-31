# 最小工具调用 Agent 与对比实验

Node.js 22.7+、MoonBit，无 npm 或其他第三方依赖。从仓库根目录运行：

```sh
export PATH=$HOME/.moon/bin:$PATH
moon test --target js
moon build --target js --release
node agent/compare.mjs
node --test agent/*.test.mjs
```

`runtime.mjs` 直接导入 `../_build/js/release/build/spatial_tool_guard.js` 的 `validate`。构建产物缺失时先构建。

## 真实模型

进程必须配置 `OPENAI_BASE_URL`（如 `https://aiproxy.xqk.world/v1`）、`OPENAI_API_KEY` 和 `OPENAI_MODEL`（如 `gpt-6.1-sol`）。程序向 BASE_URL 下的 `/chat/completions` 发送带 `move_object` 和 `move_objects` 工具定义的 OpenAI 兼容请求。密钥通过已有安全环境配置注入，不要把真实密钥写入源码、日志或命令历史。

```sh
node agent/minimal_agent.mjs --guard on
node agent/minimal_agent.mjs --guard off
node agent/minimal_agent.mjs --guard on --task '把 cabinet 移到 [1900,0,400]'
```

本机 `~/.codex/auth.json` 含 `OPENAI_API_KEY` 时，可以直接在进程内读取并对同一默认任务运行两组：

```sh
node --input-type=module <<'JS'
import { readFileSync } from 'node:fs';
const auth = JSON.parse(readFileSync(`${process.env.HOME}/.codex/auth.json`, 'utf8'));
if (!auth.OPENAI_API_KEY) throw Error('Missing OPENAI_API_KEY');
process.env.OPENAI_API_KEY = auth.OPENAI_API_KEY;
process.env.OPENAI_BASE_URL = 'https://aiproxy.xqk.world/v1';
process.env.OPENAI_MODEL = 'gpt-6.1-sol';
const { runAgent } = await import('./agent/minimal_agent.mjs');
for (const guard of [true, false]) await runAgent({ guard });
JS
```

需要允许访问指定代理服务。key 仅用于 Authorization 请求头；程序不记录请求头。标准输出为 JSON Lines：模型请求轮次、模型回复及工具参数、工具执行/校验结果和最终场景汇总。任务和模型回复也会进入日志，请自行选择合适的日志保存位置。

默认任务要求先尝试把 cabinet 从 `[500,0,400]` 沿直线移到 `[5000,0,400]`，被拒绝后修正，成功移动一次后停止。每次运行都从相同新场景开始。初次模型请求后，最多再请求 3 轮（总计最多 4 次），单次网络请求超时为 120 秒。无工具调用时结束；同一回复包含多个工具调用时按顺序执行、逐个更新场景，结果附最新场景反馈给模型。达到轮数上限时返回当前结果，不保证任务成功。

on 模式先校验原始工具参数文本；仅执行校验器返回的规范化 `move` 或完整批量 `moves`，拒绝原因含 code、blocker、contact（如适用），作为 tool 消息回给模型。off 模式跳过空间策略，仅做基本工具分发和参数形状检查；只读审计用于实验指标和宿主日志，不阻止执行，也不把审计拒绝反馈给模型。

## 固定序列对比

`compare.mjs` 无需网络和密钥。on/off 各自从同一初始场景连续执行同一组 7 次调用，打印汇总与逐步 Markdown 表，并对汇总结果做回归断言。初始场景有 cabinet、锁定 wall 和 crate。涵盖穿墙、贴墙、移动锁定物、正常移动、终点重叠和越界。

非法移动执行数按各组执行前快照的 MoonBit 校验结果计算；被拦截数只计实际被 guard 拒绝的调用；最终重叠数为正体积重叠的无序物体对数，不包含房间越界。off 产生的不同场景状态会影响后续调用判定。完整结果与局限见 [对比实验](../docs/对比实验.md)。

## 批量调用

`move_objects` 参数为 `{"moves":[{"id":"cabinet","to":[1900,0,400]},{"id":"crate","to":[800,0,3000]}]}`。guard on 全部校验通过才执行，失败 `index` 从 1 开始，整批场景不变；guard off 仍保留基本形状、重复 ID 和目标存在检查并先准备整批更新，但跳过空间策略。两个模式均按一次工具调用统计 executed/blocked。多个独立工具调用仍逐个执行，不合并成事务。完整协议及几何范围见 [接入指南](../docs/接入指南.md#批量原子移动-move_objects)。

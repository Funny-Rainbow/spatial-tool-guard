# spatial-tool-guard

Safe validation for AI agent tool calls in 3D scene editing, written in MoonBit.

当 AI 提议把一个柜子从隔墙左边移到右边，起点和终点都可能是空的。Spatial Tool Guard 在编辑器执行 `move_object` 之前检查整条直线路径，返回第一个障碍物和接触时刻。它只做预检，场景仍由编辑器管理。

## 两分钟复现

使用 [MoonBit](https://www.moonbitlang.com/download/) 和 Node.js 22.7+。本项目验证时使用 moonc 1.0.0-rc3、moon 0.1.20261218 和 Node.js 24.24.0。无需 npm 依赖、模型密钥或联网的 3D 服务。

```sh
moon test --target wasm-gc
moon test --target js
moon build --target js --release
node demo.mjs
```

在浏览器中打开生成的 `_build/spatial-tool-guard.html`。页面嵌入本地编译的校验库，四个预设都从同一份场景快照开始，拖动滑块或用方向键微调坐标。

| 目标最小角 [x, y, z]，单位 mm | 预期 | 原因 |
| --- | --- | --- |
| [5000, 0, 400] | COLLISION | 移动 1400 / 4500 时碰到 wall，尽管终点没有重叠 |
| [1900, 0, 400] | OK | 宽 600 的柜子右侧刚好抵达 x = 2500 的墙面 |
| [2900, 0, 3400] | OK | 斜向到达墙边时，柜子已经绕过墙的末端 |
| [5600, 0, 3000] | OUT_OF_BOUNDS | 柜子右侧超过房间边界 200 mm |

## 在编辑器中接入

`validate(scene_json, call_json)` 接收两个 JSON 字符串，返回一个 JSON 字符串。以下示例使用构建产物的 ES 模块。场景由宿主提供，代理只提供工具调用。保留请求原文可让校验器识别重复键和不合法的数字写法。

```js
import { validate } from './_build/js/release/build/spatial_tool_guard.js'

const scene = {
  room: { min: [0, 0, 0], size: [6000, 3000, 4000] },
  objects: [
    { id: 'cabinet', min: [500, 0, 400], size: [600, 1800, 600], locked: false },
    { id: 'wall', min: [2500, 0, 0], size: [100, 2400, 2000], locked: true }
  ]
}
const call = '{"name":"move_object","arguments":{"id":"cabinet","to":[5000,0,400]}}'
const decision = JSON.parse(validate(JSON.stringify(scene), call))
console.log(decision)
```

```json
{"allowed":false,"code":"COLLISION","blocker":"wall","contact":{"num":1400,"den":4500}}
```

`contact.num / contact.den` 是首次接触占总路程的比例。上述请求从 x = 500 出发，接触时 x = 1900。若将目标改到接触位置并重新校验，则得到以下结果。

```json
{"allowed":true,"code":"OK","move":{"id":"cabinet","to":[1900,0,400]}}
```

仅当 `allowed === true` 且快照版本仍然有效时，宿主才可按自身权限策略执行返回的 `move`。将版本核对和写入放在同一事务内。场景已变更时，获取新快照再校验。代理不应同时拥有绕过预检直接修改场景的入口。

## 输入和判定约定

- 使用世界坐标，向量固定为三个整数毫米，顺序为 X、Y、Z。示例采用 Y 轴朝上。`min` 与绝对目标 `to` 都指包围盒的最小角。各输入分量绝对值不超过 1,000,000，尺寸严格大于零。小数和指数记法均拒绝。
- 场景必须提供房间、物体列表和每个物体的锁定状态。物体 ID 不可为空白或重复，最多 128 个 UTF-16 代码单元。物体须完全位于房间内。场景最多 4096 个物体，场景与调用文本长度上限分别为 1,048,576 和 4096 个 UTF-16 代码单元。
- 只接受示例所列字段。重复键、额外字段、未知工具或畸形请求返回 `INVALID_CALL`，非法场景返回 `INVALID_SCENE`。随后依次检查 `OBJECT_NOT_FOUND`、`LOCKED`、`OUT_OF_BOUNDS`、`COLLISION`。拒绝时没有可执行的 `move`。
- 物体可贴面、贴边、触角，但不能出现正体积重叠。目标物体初始已重叠时拒绝移动。多个障碍同时命中时选场景数组中靠前的一个。只检查目标物体与其他物体之间的干涉。

## 技术选型

| 决策 | 理由 | 何时再评估 |
| --- | --- | --- |
| MoonBit 核心库与标准库 JSON | 解析、权限标记和几何判定共用一套逻辑。分离场景与请求，拒绝伪造解锁字段 | 工具类型增多后再评估通用 Schema 层 |
| 连续轴对齐包围盒检测（swept AABB） | 三轴各求内部重叠的时间区间，取交集即可发现中途穿墙。以 64 位整数交叉相乘比较分数，无需逐帧采样 | 旋转物体或凹形模型对精度有要求时引入精细检测 |
| 小场景逐物体扫描 | 单次几何检测为 O(n)。可直接解释首次接触的来源 | 重复查询大规模静态场景出现瓶颈时，评估 [MOctree](https://github.com/OrisGo/MOctree) 做候选筛选 |
| JS 模块接入和俯视演示，Wasm GC 交叉测试 | 浏览器与 Node.js 能直接调用，演示无需安装编辑器 | 需要真实场景时，优先做 Three.js 世界包围盒适配 |

当前原型限定为静态场景中单个轴对齐包围盒的直线平移。复杂网格使用外包盒可能误报，旋转、缩放、重力、支撑、多个物体同时移动以及编辑器授权均超出当前校验范围。演示使用固定的工具调用样例，未连接大模型或实际编辑器。

实现入口包括 [请求解析](decode.mbt)、[几何检测](geometry.mbt)、[判定与导出](guard.mbt) 和 [黑盒测试](guard_test.mbt)。本仓库的预检逻辑独立实现。可结合 [MoonBit 外部库导出文档](https://docs.moonbitlang.com/en/latest/toolchain/moon/package.html) 和 [a3dfm 的 3D 场景方案](https://github.com/asdshuaishuai/a3dfm) 理解宿主与校验库的分工。

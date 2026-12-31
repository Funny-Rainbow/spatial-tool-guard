# spatial-tool-guard

给三维编辑 Agent 的工具调用加一道执行前校验。用 MoonBit 实现。

模型说「把柜子移到墙那边」，起点和终点都可以是空的，路径却直接穿墙。只看终点的校验放行这种调用，场景改坏了还很难追溯。这个库站在模型和编辑器中间：编辑器把当前场景快照和模型提交的调用交给它，它返回能不能执行；拒绝时带上障碍物和接触位置，模型可以据此改一版再试。

它只做预检，不碰场景。场景以宿主快照为准，不接受模型自报。

## 快速验证

需要 [MoonBit](https://www.moonbitlang.com/download/) 和 Node.js 22.7+，无第三方依赖。

```sh
moon test --target wasm-gc
moon test --target js
moon build --target js --release
node demo.mjs
```

`demo.mjs` 会生成 `_build/spatial-tool-guard.html`，浏览器打开即可拖动坐标看判定变化。四个预设：

| 目标 [x, y, z]（mm） | 结果 | 说明 |
| --- | --- | --- |
| [5000, 0, 400] | COLLISION | 终点不重叠，但行程 1400/4500 处撞上 wall |
| [1900, 0, 400] | OK | 柜子右侧刚好贴住墙面 |
| [2900, 0, 3400] | OK | 斜向移动，到墙边时已绕过墙的末端 |
| [5600, 0, 3000] | OUT_OF_BOUNDS | 超出房间边界 200 mm |

## 接入方式

一个函数，两个 JSON 字符串进、一个 JSON 字符串出：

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
console.log(JSON.parse(validate(JSON.stringify(scene), call)))
// {"allowed":false,"code":"COLLISION","blocker":"wall","contact":{"num":1400,"den":4500}}
```

`contact` 是首次接触占整条路径的比例。把目标改到接触位置 `[1900,0,400]` 重新校验即通过。宿主只在 `allowed` 为真、且快照版本未变时执行返回的 `move`；版本对不上就重新取快照再校验。细节见 [接入指南](docs/接入指南.md)。

请求原文建议原样传入，不要先解析再序列化——重复键、小数、指数写法这类问题，校验器靠原文才能识别。

## 批量原子移动

同一 `validate` 接口新增 `move_objects`：`arguments` 为 `{"moves":[{"id":"cabinet","to":[1900,0,400]},…]}`。全部通过才返回完整 `moves`；任一失败整批拒绝，条目错误以从 1 开始的 `index` 标明。批内物体按移动后终点互检，与未移动物体检测完整路径；不检查批内物体运动途中的相撞。原有单物体行为不变，下文单物体边界仍适用；批量协议与事务要求见 [接入指南](docs/接入指南.md#批量原子移动-move_objects)。

## 有它和没它，差多少

仓库里带了一个最小 Agent（OpenAI 兼容接口）和一组对比实验，同一批调用开/关校验各跑一遍：

- 离线固定序列 7 次调用：开校验拦截 4 次非法移动、执行 0 次；关校验 5 次非法移动全部执行，最终场景出现重叠、物体越界。
- 真实模型实测：关校验时模型穿墙移动并报告「成功」；开校验时穿墙被拒，模型根据反馈改到安全位置。

方法、逐次记录和局限都在 [对比实验](docs/对比实验.md)，Agent 的运行方式见 [agent/README.md](agent/README.md)。

## 约定与边界

- 世界坐标，整数毫米，`[X, Y, Z]`；`min` 和 `to` 都是包围盒最小角。分量绝对值上限 1,000,000，尺寸须为正；小数和指数记法直接拒绝。
- 场景最多 4096 个物体，ID 不可重复；每个物体必须完全在房间内，锁定状态由宿主给出。
- 判定顺序：请求解析 → 场景解析 → 目标存在 → 锁定 → 边界 → 路径碰撞。错误码：`INVALID_CALL`、`INVALID_SCENE`、`OBJECT_NOT_FOUND`、`LOCKED`、`OUT_OF_BOUNDS`、`COLLISION`、`OK`。拒绝时不返回可执行的 `move`。
- 贴面、贴边、触角都允许，只禁止正体积重叠；初始已重叠的物体不许移动；同时命中多个障碍时报场景顺序靠前的那个。
- 当前范围：静态场景、单个轴对齐包围盒、直线平移。旋转、缩放、重力、支撑、多物体同时移动不在检查范围内；复杂网格用外包盒近似可能误报。

## 实现说明

核心是 swept AABB：三个轴分别求内部重叠的时间区间，取交集得到首次接触，分数用 64 位整数交叉相乘比较，不采样、不会漏检快速穿过薄墙的移动。单次检测对场景逐物体扫描，O(n)；场景规模真成为瓶颈时再考虑空间索引做候选筛选。

代码入口：[请求解析](decode.mbt)、[几何检测](geometry.mbt)、[判定与导出](guard.mbt)、[黑盒测试](guard_test.mbt)。预检逻辑为独立实现。

## 许可证

Apache-2.0，见 [LICENSE](LICENSE)。

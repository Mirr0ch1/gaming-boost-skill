# risk-gate — 风险闸门（Phase 4，不可跳过）

> **本文件是检索任务清单 + 稳定流程，不是事实表。** 本次运行必须联网核实：反作弊组件、官方表态、封号/误判案例、工具当前口径都会随时间变化，**不得凭本文件任何文字作结论**。核实结果写入 `research.md` / `risk.md`，每条结论必须带**检索日期 + 来源链接**；与本文件任何文字冲突时，以**现场官方信息为准**。检索不到或与文档冲突时，取保守默认（按不允许处理 / 降级到零注入方案 / 不部署），**不要猜**。
>
> 总原则：**闸门不通过就默认拒绝注入，只给零注入方案（T0/T3）。用户坚持才走 override，且 override 只改变「是否部署」，不改变「不规避」。**
>
> 先读：`references/alternatives.md`（T0/T1/T3 分层与检索方法）；需要引用工具官方口径时读 `references/tools.md`。

## 1. 稳定判定流程

按 Step 1 → 6 顺序执行，每步结果写入 `risk.md`。

### Step 1 — 是否联网

问用户 + 查商店页 / PCGamingWiki / SteamDB：

- 该游戏是否有多人 / 联机模式、是否在线-only、是否含线上强制反作弊、是否有联机合作后可离线单机等形态；
- 检索式：`site:pcgamingwiki.com "<GameName>" multiplayer`、`site:store.steampowered.com "<GameName>" multiplayer`、`site:protondb.com "<GameName>"`、SteamDB 页面 `https://steamdb.info/app/<appid>/`；
- 判据：任一来源显示存在联机/在线组件即记 `online: true`；不确定时按「联网」处理并向用户确认。

### Step 2 — 是否内置反作弊（现场核实组件与名称）

证据源（按可信度从高到低）：

1. **areweanticheatyet.com** — 该游戏的反作弊类型与兼容性状态；检索式：`site:areweanticheatyet.com "<GameName>"`、站内搜索游戏名。
2. **PCGamingWiki** — 游戏页的 DRM / Anti-cheat 段；检索式：`site:pcgamingwiki.com "<GameName>" anti-cheat`。
3. **SteamDB 启动项 / Depot** — `https://steamdb.info/app/<appid>/`，查启动项与反作弊相关可执行/参数（启动器实际入口以现场页面为准）。
4. **游戏目录特征**（Phase 2 `game.json` 一并采集，**以实际目录为准**）：
   - 任何已知反作弊客户端的目录/可执行/驱动文件名特征（EAC、BattlEye、Riot Vanguard、GameGuard / nProtect、XIGNCODE、PunkBuster 等类目，特征名现场核对厂商文档）；
   - 游戏启动器/保护壳可执行（如需要先验证再进游戏的 launcher 形态）；
   - 命中任意一项即视为「存在反作弊」，直到有反证；不命中**不能**断定无反作弊（需检索佐证）。
5. **官方 FAQ / ToS / PCGamingWiki** 中关于第三方插件、覆盖层、mod 的条款。

要在 `risk.md` 写清：反作弊**名称、类型（内核级/用户态/服务）、是否随单机模式常驻、来源链接与日期**。

### Step 3 — 检索封号 / 误判案例与官方表态（必查，多为现场任务）

**要核实的具体问题（逐个回答，记入 `risk.md`）**：

1. **目标工具的官方当前口径**：仓库 README / docs / wiki 当前是否仍写「不要用于联网/反作弊游戏」或「仅单机」？是否列有「带反作弊的游戏」清单或特别说明（例如要求离线且反作弊未运行）？是否新增「允许」条目？
   - 入口：各工具官方 GitHub 仓库的 README、`docs/`、wiki（URL 入口见 `tools.md` 与 `alternatives.md`）；Luma 看 wiki Mod List 的联机/反作弊提示；HSF 看其 README 限定。
   - 检索式：`site:github.com/<tool-org>/<tool-repo> "anti-cheat"`、`site:github.com/<tool-org>/<tool-repo> issues "ban"`；按**当前**页面内容判定，不引用历史版本记忆。
2. **工具仓库 issues / 讨论中的封号与误判案例**：当前是否存在该工具的封号、误判、反作弊触发报告？是否有针对**该游戏**的报告或维护者答复？
   - 检索式：`site:github.com/<tool-org>/<tool-repo>/issues "<GameName>"`、`site:github.com/<tool-org>/<tool-repo>/issues (ban OR kick OR anti-cheat)`；打开命中的 issue 记编号、状态（open/closed）、日期与结论。
   - 判据：有任何针对该游戏或同类反作弊的实测封号/触发报告 → 记 `cases` 并把风险等级按 §Step 4 取下限；只有泛泛提问无实例 → 记为「无公开实例」，**不**等于允许。
3. **社区与论坛的封号/误判报告**：官方论坛、Reddit、Steam 讨论是否有该游戏因 DLL / 覆盖层 / mod 被封或误判的帖子？
   - 检索式：`"<GameName>" anti-cheat ban DLL mod`、`"<GameName>" ban OptiScaler`、`"<GameName>" ban MFG-Unlocker`、`"<GameName>" ban ReShade`、`site:reddit.com "<GameName>" reshade ban`、`site:steamcommunity.com "<GameName>" ban overlay`。
   - 判据：有实例 → 记链接与日期；仅有猜测/无链接 → 不采信为允许，按无官方许可处理。
4. **官方立场**：官方 ToS / FAQ / 开发者公告当前是否**明确允许**第三方插件/覆盖层/mod？
   - 检索式：`site:<official-domain> "third-party" mod`、`site:<official-domain> "anti-cheat" overlay`、`site:store.steampowered.com "<GameName>" EULA`。
   - 判据：**明确允许** → 记 `officialStance: allowed` 并附链接；**明确禁止** → `forbidden`；**无表态/找不到** → `unknown`，按**不允许**处理。
5. **该游戏当前反作弊组件与启动方式**：当前版本是否更换了反作弊、是否加入内核级组件、单机模式是否绕过/禁用反作弊、是否需要离线启动？
   - 来源：SteamDB 更新记录、PCGamingWiki 反作弊段、官方补丁说明、areweanticheatyet；判据以**当前**信息为准，变化即更新 `risk.md`。

**规则**：以上 5 项每项必须给出「检索了什么 / 找到什么 / 链接 / 日期 / 结论」。没有找到 ≠ 允许；冲突时取更保守结论；结论以现场官方信息为准。

### Step 4 — 分级

| 分级 | 判据 | 默认动作 |
|---|---|---|
| **高** | 联网 + 有反作弊，且存在封号/误判案例，或官方无允许表态 | **默认拒绝注入**；给 T0/T3 替代；用户坚持才 override |
| **中** | 联网但未发现反作弊；或**单机但反作弊常驻** | **默认拒绝注入**；告知前提（断网 / 离线启动 / 反作弊保持原样且不运行）；用户坚持才 override |
| **低** | 纯单机、无反作弊、无在线组件（均已核实） | 放行，正常走 Phase 5 |

写进 `risk.md` 的字段至少：`online`、`anticheat`（名称/类型/来源）、`cases`（链接列表）、`officialStance`（`allowed`/`forbidden`/`unknown`）、`level`（`high`/`medium`/`low`）、`decision`（放行/默认拒绝/已 override）、`verifiedAt`（检索日期）。

### Step 5 — 默认拒绝时的替代建议（零注入，现场核查能力）

只给类别，具体能力/价格/型号边界**每次现场检索**（见 `alternatives.md` §2/§3）：

1. **T0 零注入**：驱动级/官方能力（如 GPU 厂商 App 的超分/帧生成覆盖、游戏自身更新或内置超分/帧生成）——现场查官方帮助页确认该游戏是否被当前驱动能力覆盖、哪些 GPU 支持，不凭记忆断言。
2. **T3 外部叠加**：不注入游戏进程的外部插帧/缩放工具（如 Lossless Scaling 及其 Linux 社区路线）——现场查其官方商店页/项目页确认平台支持、显示模式限制、当前反作弊官方口径（必须如实转述，不得说成「保证安全」）；为付费软件时须事先告知用户、由用户决定是否购买。
3. **游戏自身更新 / 官方超分 / 内置帧生成**：先查游戏是否已有，有则优先用游戏自带设置（T0）。
4. **范围护栏**：AMD 驱动级插帧（AFMF 一类）**不在本 skill 候选范围**。

不承诺帧数、不给增益系数。

### Step 6 — 写入决策

`decision = 放行 | 默认拒绝 | 已 override`；默认拒绝时向用户列出零注入替代，并说明「若坚持注入需走 override 协议并可能封号/被误判」。

## 2. Override 协议（用户坚持部署）

触发条件：`risk.md` 决策为「默认拒绝」，但用户明确表示「已知风险仍要求部署」。

协议：

1. 向用户复述风险等级、现场检索到的案例/官方口径与「可能封号 / 被反作弊误判」；说明本 skill **不会做任何规避**，也不会关闭/改名反作弊组件。
2. 得到用户的明确确认原话，记录到 `riskOverride`。
3. 把 `riskOverride` 对象写进 `plan.json` 并最终进 `manifest.json`（`install.ps1` 原样写入，不省略字段）；格式（字段名以 `scripts/install.ps1` / `scripts/uninstall.ps1` 头部注释为准）：

```json
"riskOverride": {
  "granted": true,
  "level": "high",
  "decidedAt": "YYYY-MM-DDTHH:MM:SS+08:00",
  "userStatement": "用户确认原话摘录",
  "acknowledgedRisks": ["可能被封号", "可能触发反作弊误判"],
  "scope": "仅本游戏本次部署；不含任何反作弊规避动作",
  "constraints": ["反作弊组件保持原样", "仅离线启动（如适用）"]
}
```

4. 校验规则（与 `install.ps1` 一致）：`granted` 为 `false` 时拒绝执行；时间戳接受 `decidedAt` 或 `acknowledgedAt`（至少一个非空）；用户确认说明接受 `userStatement` 或 `note`（至少一个非空）。本文件统一写 `decidedAt` + `userStatement`。
5. 部署按正常 Phase 5–8 进行；验证仍必须先问用户是否同意运行游戏（Phase 7）。
6. 无 override 时 `manifest.riskOverride` 为 `null`。

## 3. 严禁事项（override 也不改变）

- **不做任何反作弊规避**：不改名躲扫描、不 spoof、不隐藏 DLL、不伪造签名、不 patch 反作弊、不以「绕过检测」为目标选代理名。
- **不自动化关闭 / 删除 / 改名 / 停用反作弊组件**（例如不自动停 EAC 服务、不自动改名保护启动器、不自动卸载 Vanguard/BattlEye）。
- **不在联网状态下部署「需要反作弊不运行」的方案**；不得把「先关掉反作弊再玩」当作默认步骤。
- 不篡改游戏本体文件、不自动改驱动/BIOS、不更改游戏 ToS 相关的联网校验。
- 不承诺帧数、不编造增益；不推荐第三方 manager/client/installer/一键包；不要求用户为免费工具付费。
- 不把任何外部叠加工具说成「保证反作弊安全」；不隐瞒其官方「不作保证」口径。
- 不跳过 Phase 4，不以「用户说没事」代替分级记录。

## 4. 证据源清单（入口 URL 需现场确认可达）

| 类别 | 入口 | 用途 |
|---|---|---|
| 反作弊兼容库 | `https://areweanticheatyet.com/` | 反作弊类型与兼容状态 |
| 游戏百科 | `https://www.pcgamingwiki.com/` | 反作弊/DRM 段、API/位数、已知 mod |
| Steam 数据 | `https://steamdb.info/app/<appid>/` | 更新历史、启动项/Depot、反作弊线索 |
| 官方 ToS / FAQ | 游戏官网 / Steam 商店页 | 官方对第三方插件/覆盖层的立场 |
| 工具仓库 | 各工具官方 GitHub（见 `tools.md`）README / docs / wiki / issues | 工具当前口径、案例与维护者答复 |
| 社区讨论 | 官方论坛、Reddit、Steam 社区讨论 | 封号/误判实例 |
| 商店 / 项目页 | 外部叠加工具官方商店页 / 项目页 | 当前价格、平台、反作弊口径 |

结论一律写「检索日期 + 链接」。**所有易变事实以现场官方信息为准。**

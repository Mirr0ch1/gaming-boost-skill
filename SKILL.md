---
name: gaming-boost-skill
description: 帮玩家给某一款 Windows 或 Linux/SteamOS 游戏部署「提升帧率」的插件（OptiScaler / MFG-Unlocker / Luma Framework / HSF，或更合适的免费/零注入替代方案）。覆盖超分、插帧、帧生成、DLSS 多帧生成解锁。当用户说「给某游戏装 OptiScaler / Luma / MFG-Unlocker」「开插帧 / 帧生成 / 超分」「提升某游戏帧率」「有没有更合适的免费 mod / Lossless Scaling 替代」「这个游戏能装帧生成吗」时使用。运行时联网核实官方现状；联网/反作弊游戏默认不注入、只推荐零注入方案；不承诺帧数、不做反作弊规避。
---

# gaming-boost-skill

给**一台机器上的某一款游戏**选并部署「提升帧率」的插件：先联网核实官方现状，再过风险闸门，从官方文档写明的能力上限里排序，最后可回滚地安装、按验证等级验收。

> **本 skill 的任何文字都只是检索起点，不是事实表。** 版本号、支持边界、文件名、按键、ini 键值等都会随时间变化；每次运行必须按 Phase 3 联网核实，**冲突时以现场官方信息为准**，**未核实的项不得作为部署依据**。

## 硬护栏（任何 Phase 都不可违反）

1. **风险闸门不可跳过**：Phase 4 必须产出 `risk.md`。联网或内置反作弊 → **默认拒绝注入**，只推荐零注入方案（如外部叠加工具或官方驱动级开关）；用户明确坚持才走 override 协议。
2. **绝不规避反作弊**：不改名躲扫描、不 spoof、不隐藏 DLL、不自动禁用/删除/改名反作弊组件；不在联网状态下部署需要反作弊不运行的方案。
3. **不编造帧数、不承诺帧数、不写增益系数**：不写任何「能提升 N 帧」或倍数。排序只依据官方文档写明的能力上限 + 兼容表/社区报告；帧数只由用户实测或可选的 V2 外部采集确认。
4. **供应链**：只从官方仓库 Releases / 官方 Nexus 页下载；拒绝第三方 manager/client/installer/一键包与假冒官网；免费工具绝不付费；提供校验和就必须校验。
5. **不覆盖游戏本体或他人 mod 的 DLL**：冲突时换代理文件名或侧载；`dxgi.dll` 被 Luma 与 MFG-Unlocker/HSF 同时想要时**每次问用户**，不设默认。
6. **易变事实政策**：版本/日期/驱动地板/兼容边界/代理文件名/菜单键/ini 键值/issue 号/价格等一律不在文档里写死，全部作为 Phase 3 的现场检索任务（见 `references/tools.md`、`references/decision-matrix.md`）。
7. **先问再启动游戏**：部署后必须先问用户「是否希望我直接运行游戏，帮你确认插件是否工作正常」，同意才启动；不同意只做 V0。
8. **可回滚**：所有新增/替换/改名文件、备份路径、配置改动、版本、日期写入 `manifest.json`；卸载是一条命令（`uninstall.ps1` / `uninstall.sh`）。
9. **不越权**：不自动改游戏本体文件、不自动改驱动/BIOS、不做反作弊组件的任何改动。
10. **范围护栏**：AMD 驱动级插帧（AFMF 一类）不在本 skill 候选范围内。

## 已拍板决议

1. 平台范围 = **Windows + Linux/SteamOS**。
2. 目标函数 = 约束下最大化：base FPS ≥ 30，并列时 **画质 > 延迟 > 稳定性**；**不承诺帧数、不写任何增益系数**。
3. 执行通道 A 本机 / B ssh / C 引导式；运行时按 A→B→C 判定，判不到就问。
4. Luma 专用 mod 与 MFG-Unlocker/HSF 抢 `dxgi.dll` 时**每次问用户**，不设默认。
5. 一次一款游戏；多款循环 Phase 0–8，主机画像（Phase 1）复用。
6. 其余（范围护栏、验证分级、风险闸门、供应链、可回滚）已写进「硬护栏」与「验证分级」两节，不在此重复。

## 执行通道（运行时按 A → B → C 判定，判不到就问）

| 通道 | 判定 | 动作差异 |
|---|---|---|
| **A 本机** | 目标游戏机就是当前机器 | Windows 直接跑 `scripts/probe.ps1`、`find-game.ps1`、`install.ps1`、`uninstall.ps1`；Linux/SteamOS 直接跑 `scripts/*.sh` |
| **B 远程** | `ssh` 可达目标机 | 经 `ssh` 在目标机跑同一套脚本（按目标机 OS 选 `.ps1` 或 `.sh`；Linux 目标不依赖 pwsh） |
| **C 引导式** | A/B 都不可达 | 生成自包含的 PowerShell 或 shell 脚本 + 步骤，用户在本机运行后贴回输出，agent 判读 |

通道 C 下最高只能做到 **V0 文件级 + 请用户回报游戏内表现**；不要假装看到了运行结果。

## 主流程（Phase 0–8）

| Phase | 做什么 | 读哪个 reference | 产物 | 退出条件 |
|---|---|---|---|---|
| 0 受理 | 问清游戏名 + 商店/版本、OS、GPU、目标（纯帧数 or 画质/延迟取舍）、执行通道 | — | （对话） | 关键信息齐；缺则停在这里问 |
| 1 主机画像 | OS build、GPU 型号 + 驱动版本、CPU、内存、分辨率、刷新率 | `references/tools.md` | `probe.json` | 字段齐全，驱动版本可对照工具要求 |
| 2 游戏画像 | 定位安装目录与**真实 exe**（非 launcher；UE 找 `Binaries\Win64`；Game Pass 在 `XboxGames\<Game>\Content`）、位数、API、已有注入 DLL、是否已被 `dxgi.dll` 等占用 | `references/playbooks.md`、`references/pitfalls.md` | `game.json` | exe 路径、API、位数、现有 DLL 清单确认 |
| **3 资料检索与现场核实（强制，本 skill 核心）** | 联网核实官方现状：各工具当前版本与发布渠道、支持的 OS/API/位数、GPU × 功能支持边界、受支持代理文件名、菜单键、依赖与版本地板、ini 键名与取值、对联网/反作弊的立场、是否仍在维护；以及该游戏的原生超分/FG、引擎、HDR、已有 mod、反作弊状态 | `references/tools.md`、`references/alternatives.md`、`references/risk-gate.md` | `research.md` | 每条结论带**检索日期 + 官方链接**，并标注「已核实 / 未核实 / 与本 skill 文字冲突」三态；未核实项不得作为部署依据 |
| 4 风险闸门 | 判定联网 / 反作弊 / 封号案例 / 分级；不通过则给零注入建议并结束（除非 override） | `references/risk-gate.md` | `risk.md` + 决策 | 分级与决策明确、证据带链接与日期 |
| 5 方案排序 | 用 `research.md` 填「能力可用性矩阵」，过滤可行栈并按官方写明的能力上限排序；给 top-2 及代价（画质/延迟/风险/可回滚）；差异大时让用户选；不承诺帧数；旋钮按本次检索到的官方文档确认 | `references/decision-matrix.md`、`references/playbooks.md` | `plan.md`、`plan.json` | 用户确认栈与旋钮 |
| 6 部署 | 只从官方源下载；有校验和就校验；备份被改名/被替换文件；冲突检查；按 `plan.json` 执行 `install.ps1` 或 `install.sh`；写 manifest | `references/playbooks.md`、`references/pitfalls.md`、`references/verify-rollback.md` | `manifest.json` + `backupDir` | 文件级校验通过、manifest 完整 |
| 7 验证 | **先问用户是否同意我运行游戏**；不同意/通道 C → V0；同意 → V1；V2 可选且需用户配合 | `references/verify-rollback.md` | `verify.md`（写明做到 V0/V1/V2 哪级） | 达到声明等级且记录证据 |
| 8 交付 | 报告装了什么、怎么开关（按键以本次检索到的官方文档为准）、怎么卸载（一条命令）、什么会让它失效、已知副作用、验证等级 | — | 最终答复 | 用户拿到可照做的开关/卸载/失效说明 |

多款游戏：一次一款，循环 Phase 0–8；主机画像（Phase 1）可复用。

### Phase 3 的强制要求

- 必须实际联网检索官方源（仓库 Releases、README、docs、wiki、Nexus 官方页），不能凭记忆或本 skill 的旧文字作答。
- `research.md` 每条结论必须带：**检索日期 + 官方链接 + 三态标记**（`已核实` / `未核实` / `与本 skill 文字冲突`）。
- 标记为 `未核实` 的项**不得**作为部署依据；标记为 `与本 skill 文字冲突` 的项以现场官方信息为准，并在 `research.md` 记下冲突内容。
- 检索不到 → 降级到零注入方案或不部署，不要猜。

## 验证分级（Phase 7，写进 `verify.md`）

| 等级 | 内容 | 默认 | 前提 |
|---|---|---|---|
| **V0 文件级** | manifest 对账：文件存在、哈希一致、备份存在、配置已写 | 默认（也是通道 C 的上限 + 请用户回报游戏内表现） | 无需运行游戏 |
| **V1 启动验证** | 启动游戏看是否闪退（进程存活/退出码/事件日志/崩溃转储）、确认代理 DLL 真被游戏进程加载、读插件日志确认后端与 FG provider | 需用户同意 | **必须先问用户「是否希望我直接运行游戏，帮你确认插件是否工作正常」**，同意才启动 |
| **V2 外部帧时间** | 外部工具采集帧时间；不评画质、不做同场景 A/B | 可选，默认不做 | 能执行命令 + 工具可用 + 用户愿意停在固定场景 |

启动游戏前必须已得到用户明确同意；不同意时不得启动，只做 V0 并写明「未做 V1」。报告必须写明做到哪一级。

## 产物与脚本

- 产物：`probe.json`、`game.json`、`research.md`、`risk.md`、`plan.md`、`plan.json`、`manifest.json`、`verify.md`。
  - `plan.json` 是 `install.ps1` / `install.sh` 的输入；`manifest.json` 由 install 脚本写、uninstall 脚本读。
  - `plan.json` / `manifest.json` schema 以 `scripts/install.ps1`、`scripts/uninstall.ps1` 头部注释为准：`stack` ∈ `mfg-standalone|mfg-optiscaler-plugin|optiscaler|luma|hsf|none`；`operations` 为 `mkdir{path}` / `copy{from,to,sha256,replace?}` / `rename{from,to}` / `ini-set{file,section,key,value}`；`copy` 目标已存在时必须 `"replace": true`；`backupDir`；`riskOverride`（非 null 需含 `acknowledgedAt` 或 `decidedAt` **且** `note` 或 `userStatement`；`granted:false` 拒绝执行；通过后原样写入 manifest）；路径一律相对 `game.exeDir`，禁止绝对路径 / `..` / 越界（`backupDir` 除外）。

### 脚本矩阵（两套并存，参数语义对齐）

| 平台 | 脚本 | 参数 | 退出码 |
|---|---|---|---|
| Windows | `scripts/probe.ps1` | `-OutFile` | 0 / 1 |
| Windows | `scripts/find-game.ps1` | `-GameName -AppId -Store -OutFile` | 0 / 2 / 1 |
| Windows | `scripts/install.ps1` | `-PlanFile -ManifestFile [-WhatIf]` | 0 / 1（已回滚）/ 2（预检拒绝） |
| Windows | `scripts/uninstall.ps1` | `-ManifestFile [-KeepConfig] [-WhatIf]` | 0 / 1 |
| Linux | `scripts/probe.sh` | `[-o OUT]` | 0 / 1 / 2（缺 jq/python3） |
| Linux | `scripts/find-game.sh` | `[-n NAME] [-a APPID] [-s STORE] [-o OUT]` | 0 / 2（无候选**或**缺 jq/python3）/ 1 |
| Linux | `scripts/install.sh` | `-p PLAN [-m MANIFEST] [--what-if]` | 0 / 1（已回滚）/ 2（预检拒绝**或**缺 jq/python3） |
| Linux | `scripts/uninstall.sh` | `-m MANIFEST [--keep-config] [--what-if]` | 0 / 1 / 2（缺 jq/python3） |

Linux 脚本的 JSON 读写依赖 `jq`，无 `jq` 回落 `python3`，两者都无 → 提示并 `exit 2`，绝不猜。**判读退出码前先看 stderr**：Linux 脚本的 `2` 同时表示「缺少 `jq`/`python3`」（会打印安装提示），不要误判成「游戏没找到」或「预检不通过」。

## References 索引

> 所有 reference 都是**检索任务清单 + 稳定流程**，不是事实表；本次运行必须联网核实，结论写入 `research.md` 并带检索日期 + 链接；与本 skill 任何文字冲突时以现场官方信息为准。

| 文件 | 何时读 | 内容 |
|---|---|---|
| `references/tools.md` | Phase 1/3/5/6 | 每款工具（OptiScaler / MFG-Unlocker / Luma Framework / HSF）的定位、必须现场核实的问题清单、官方信息源、判据与保守默认、常见误判 |
| `references/decision-matrix.md` | Phase 3/5/6 | 用 `research.md` 填能力可用性矩阵、推导流程与判据、每栈必须现场确认的配置旋钮清单 |
| `references/risk-gate.md` | Phase 4（每次必读） | 判定流程、证据源与检索式、分级、默认替代、override 协议、严禁事项 |
| `references/alternatives.md` | Phase 3/4/5 | 零注入/替代方案与检索方法 |
| `references/playbooks.md` | Phase 2/5/6 | 各栈部署步骤（以现场官方文档为准） |
| `references/verify-rollback.md` | Phase 6/7/8 | V0/V1/V2 验证分级、崩溃与加载判据、可选外部帧时间采集、manifest、卸载 |
| `references/pitfalls.md` | Phase 2/5/6/7 | 已知坑与运行时复核点 |

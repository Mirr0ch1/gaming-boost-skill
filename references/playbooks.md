# 部署手册（playbooks）

> 本文件是**检索任务清单 + 稳定流程**，不是事实表；本次运行必须联网核实；结论写入 `research.md` 并带**检索日期 + 链接**；与本文件任何文字冲突时以现场官方信息为准。
> 适用：Phase 6 部署。按 Phase 5 选定的栈执行对应小节。本文件只保留稳定的流程骨架、护栏与共享契约；所有会随上游版本变化的事实（release 资产名与校验和文件名、受支持的代理文件名清单与该游戏推荐名、ini 键名与取值、菜单键与快捷键、依赖与版本地板、Proton/GE-Proton 开关及其当前是否有效、掌机特殊开关、GPU × 功能支持边界、对反作弊的立场、维护状态与更名）一律在运行时按「本节必须现场核实的问题」从官方源取回。
> 本文件不承诺任何帧数或增益系数；排序与预期只依据官方文档写明的能力上限（见 `decision-matrix.md`）。

## 易变事实检索总则（每个栈都要过一遍）

| 待核实事实 | 官方信息源（入口） | 判据 | 检索不到 / 与旧记录冲突时的保守默认 |
|---|---|---|---|
| 当前 release 资产名与校验和文件名 | 工具官方 GitHub Releases / 官方 Nexus 页（见文末「官方来源索引」） | 以 release 页面**当前列出**的资产为准；有校验和文件（如 `SHA256SUMS.txt` 一类）就下载并用其核对；记录资产名、URL、sha256、检索日期 | 无官方校验和文件仍需记录实际 sha256 并在 `research.md` 说明；来源不是官方仓库 Releases / 官方 Nexus 页 → 不下载、不部署 |
| 当前受支持的代理文件名清单与该游戏推荐名 | 工具官方文档的兼容表 / 安装说明 / wiki（如 MFG-Unlocker compatibility、OptiScaler Manual-Installation、Luma wiki、HSF 文档） | 兼容表列出该游戏时以表里标注的名称为准；未列出则按官方安装文档当前的「受支持文件名」顺序逐个试，以「菜单不出现且无日志 = 该名未被加载」为失败判据 | 列表取不到 → 不猜文件名，降级到零注入方案（`stack = none`）或请用户提供官方页面内容 |
| 当前 ini 键名与取值 | 工具官方安装/配置文档、官方 wiki，以及插件首启自己生成的 ini | 键名、section、默认值、取值范围均以当前文档或首启生成文件为准；写入前先让插件首启一次再改，或按文档明确说明的键写入 | 键名无法确认 → 不写该 ini 项，改由用户在游戏内菜单设置，并记入 `manifest.notes` |
| 当前菜单键与快捷键 | 工具官方 README / 安装文档 / wiki | 以当前文档写明的按键为准；ini 中对应的快捷键键名同样现场核实 | 不确定就写「按键以插件当前文档为准」，并请用户在游戏内确认 |
| 当前依赖与版本地板（驱动、运行时 DLL、宿主版本、Streamline/ReShade 版本等） | 工具官方 README / 安装文档 / release notes | 对比 `probe.json` 的驱动版本与游戏现有依赖版本；不满足时按官方文档先补齐或改用其它栈；不满足且无法补齐 → 不部署 | 版本地板无法确认 → 不部署依赖它的栈；不要用「大概够新」推断 |
| 当前 GPU × 功能支持边界（哪代卡支持什么、是否实验性） | 工具官方 README / 兼容表 / 需求说明 | 用 `probe.json` 的 GPU 型号对照官方支持矩阵；标注实验性的功能不作为首选，需在 `plan.md` 写明代价与回滚 | 对不上号 → 视为不支持；实验性功能失败时按官方文档降级到稳态路线 |
| Proton / GE-Proton 开关及当前是否有效 | GE-Proton / Proton 官方 release notes 与 issue、OptiScaler wiki 的 Linux 说明 | 以当前版本说明与已知 issue 为准；**装完必须实测**（进程存活 + 菜单键 + 日志），实测失败即视为无效 | 开关无效或无法确认 → 走手工 `WINEDLLOVERRIDES` 路线，或回退 lsfg-vk / 驱动级 FSR |
| 掌机特殊开关 | 工具官方 wiki / issue 跟踪 / 掌机相关文档 | 只在官方文档或当前 issue 明确写出时采用，并在 `plan.md` 记录它是非官方支持范围外的强制项 | 无法确认 → 不用该开关，按常规路线或零注入方案 |
| 官方对反作弊 / 在线游戏的立场 | 工具官方 README / 兼容表 / 许可说明 + `risk-gate.md` 的证据源 | 官方明确不支持或警告在线游戏 → 默认拒绝注入；是否 override 走 Phase 4 流程 | 立场查不到 → 默认拒绝注入，只推荐零注入方案 |
| 工具是否仍在维护、是否更名或下架 | 工具官方仓库（Releases / README / archive 状态） | 仓库归档、长期无更新、更名或迁移时以当前官方入口为准，必要时换替代品（见 `alternatives.md`） | 无法确认维护状态 → 不进首选排序，只在无替代品时使用并提示用户 |

## 通用约定

- **风险闸门先行**：进入本手册前，`risk.md` 必须已给出放行结论；若为拒绝注入+用户坚持，`plan.json.riskOverride` 非空且 `manifest.json.riskOverride` 记录同一确认。**绝不做反作弊规避、绝不改名/删除/禁用反作弊组件、不在联网状态部署需要反作弊关闭的方案**。
- **供应链**：只从官方 GitHub Releases / 官方 Nexus 页下载；有校验和必须校验；拒绝第三方 manager/client/installer/一键包与假冒官网；免费工具绝不付费（官方付费应用的购买走官方商店，不提供第三方破解/整合包）。
- **计划与清单**：部署前生成 `plan.json`（schema 见下），由 `scripts/install.ps1`（Windows）或 `scripts/install.sh`（Linux/SteamOS）执行并写 `manifest.json`。`copy`/`rename`/`mkdir`/`ini-set` 的路径一律相对 `game.exeDir`；`copy.from` 为绝对路径或相对 `plan.json` 所在目录；执行前对每个给了 `sha256` 的 `copy` 校验。
- **`stack` 取值**：`mfg-standalone` | `mfg-optiscaler-plugin` | `optiscaler` | `luma` | `hsf` | `none`。Linux/SteamOS 的 OptiScaler 路线记为 `optiscaler`（`notes` 注明 Linux/Proton 与路线）；不注入路线记为 `none`。
- **绝不覆盖游戏或他人 mod 的 DLL**：目标文件名先用 Phase 2 `game.json` 的「已有注入 DLL」核对；冲突时换名或侧载，或按第 4 节询问用户。
- **备份**：任何被替换/改名的原文件先复制到 `backupDir`（建议 `<exeDir>/_fpsmod_backup/<timestamp>/`），`manifest.files[].backup` 记录备份路径。
- **不改 Steam / 启动器配置**：需要加启动项（如 Linux 的 `WINEDLLOVERRIDES`、`%command%` 环境变量）或改兼容性设置时，生成明确的步骤交给用户自己设置，把改动内容记录到 `manifest.notes`；脚本不自动改 Steam 配置。
- **收尾（所有栈共通）**：写完 `manifest.json` → 删除游戏目录中的临时下载残留（下载 zip 与解包临时目录可留在 `backupDir/downloads/` 供审计，但不得放进游戏目录）→ 进入 Phase 7 验证：**先问用户是否同意直接运行游戏做 V1**，不同意为 V0。验证与回滚见 `verify-rollback.md`。

```json
// plan.json
{
  "stack": "mfg-standalone|mfg-optiscaler-plugin|optiscaler|luma|hsf|none",
  "tool": {"name": "", "version": "", "source": "", "sha256": ""},
  "game": {"exeDir": ""},
  "operations": [
    {"op": "mkdir", "path": ""},
    {"op": "copy", "from": "", "to": "", "sha256": ""},
    {"op": "rename", "from": "", "to": ""},
    {"op": "ini-set", "file": "", "section": "", "key": "", "value": ""}
  ],
  "backupDir": "",
  "riskOverride": null
}
```

### 脚本调用速查（参数名以各脚本头部注释为准；Windows 与 Linux 两套并存、语义对齐）

| 平台 | 脚本 | 典型调用 | 退出码 |
|---|---|---|---|
| Windows | `scripts/probe.ps1` | `powershell -ExecutionPolicy Bypass -File scripts\probe.ps1 -OutFile probe.json` | 0 成功 / 1 失败 |
| Windows | `scripts/find-game.ps1` | `powershell -ExecutionPolicy Bypass -File scripts\find-game.ps1 -GameName "<名字>" -AppId <id> -Store any -OutFile game.json` | 0 找到候选 / 2 未找到（仍写空 `candidates` + `notes`）/ 1 失败 |
| Windows | `scripts/install.ps1` | `powershell -ExecutionPolicy Bypass -File scripts\install.ps1 -PlanFile plan.json -ManifestFile manifest.json`（`-WhatIf` 只校验、不改文件） | 0 成功 / 1 失败且已回滚 / 2 预检拒绝（未改动任何文件） |
| Windows | `scripts/uninstall.ps1` | `powershell -ExecutionPolicy Bypass -File scripts\uninstall.ps1 -ManifestFile manifest.json`（`-KeepConfig` 保留 ini 改动，`-WhatIf` 只打印） | 0 完成（含跳过项）/ 1 失败 |
| Linux/SteamOS | `scripts/probe.sh` | `bash scripts/probe.sh -o probe.json` | 0 成功 / 1 失败 / 2 缺 jq/python3 |
| Linux/SteamOS | `scripts/find-game.sh` | `bash scripts/find-game.sh -n "<名字>" -a <id> -s any -o game.json` | 0 找到候选 / 2 未找到**或**缺 jq/python3 / 1 失败 |
| Linux/SteamOS | `scripts/install.sh` | `bash scripts/install.sh -p plan.json -m manifest.json`（`--what-if` 只校验、不改文件） | 0 成功 / 1 失败且已回滚 / 2 预检拒绝（未改动任何文件）**或**缺 jq/python3 |
| Linux/SteamOS | `scripts/uninstall.sh` | `bash scripts/uninstall.sh -m manifest.json`（`--keep-config` 保留 ini 改动，`--what-if` 只打印） | 0 完成（含跳过项）/ 1 失败 / 2 缺 jq/python3 |

- `.sh` 脚本的 JSON 读写依赖 `jq`，无 `jq` 时回落 `python3`；两者都没有 → 打印提示并 `exit 2`，绝不猜测或自行拼 JSON。**判读退出码前先看 stderr**：Linux 脚本的 `2` 同时表示「缺少 `jq`/`python3`」，不要误判成「游戏没找到」或「预检不通过」。
- Linux/SteamOS 目标机不应依赖 PowerShell：一律用 `.sh` 脚本；`.ps1` 仅用于 Windows 目标机。

`install` 脚本（`.ps1` / `.sh` 语义相同）对 `plan.json` 的额外约定（与上面的 schema 一起读）：

- `copy` 的可选字段 **`"replace": true`**：目标文件已存在时**必须显式给出**，否则预检直接拒绝（退出码 2）——绝不覆盖游戏或他人 mod 的 DLL。升级/重装同一个插件、替换已存在的同名代理文件之类都要写它。
- `game` 除 `exeDir` 外可选透传 `name` / `store` / `appId` / `exe`（用于填 `manifest.game`；`exe` 省略时自动挑非 launcher 的首个 exe）；`host`（`{os, gpu, driver}`）与 `notes` 可选；`tool.sha256` 可空。
- Linux 专用可选字段 `steamLaunchOptions`（字符串或数组）：`install.sh` 只把它**打印**并追加到 `manifest.notes`，绝不改 Steam 配置；它也会根据本次复制的代理 DLL 名打印一条 override 提示。具体启动项写法以官方当前文档为准，由**用户自己**在 Steam 属性里设置。
- `backupDir` 留空时默认 `plan.json` 同目录下的 `backup`。
- `riskOverride` 非 `null` 时必须含确认时间（`acknowledgedAt` 或 `decidedAt`）与说明（`note` 或 `userStatement`）；`granted` 存在且为 `false` 时拒绝执行（退出码 2）；校验通过后**整个对象原样**写入 `manifest.riskOverride`（格式与使用规则见 `risk-gate.md`）。
- 路径安全：`mkdir.path` / `copy.to` / `rename.from` / `rename.to` / `ini-set.file` 一律相对 `game.exeDir`；绝对路径、含 `:` 或 `..` 的路径一律拒绝；解析后越出 `game.exeDir` 的也拒绝（`backupDir` 除外）。
- 事务性：改动前先备份到 `backupDir`（保留相对路径结构）；给了 `sha256` 的 `copy` 在预检与执行时各校验一次；任何一步失败都按已记录操作逆序回滚并以退出码 1 结束；只有全部成功才写 `manifest.json`。
- manifest 细节：新建目录也记为 `files[].action = "add"`（卸载时用于清空目录）；`ini-set` 的键原本不存在时 `config[].from` 为 `null`（卸载时删除该键）。

## 官方来源索引（本文件引用缩写；运行时仍需现场确认可达与路径是否迁移）

| 缩写 | 官方 URL |
|---|---|
| MFG-README | https://github.com/dashdogy/MFG-Unlocker |
| MFG-RELEASES | https://github.com/dashdogy/MFG-Unlocker/releases |
| MFG-INSTALL | https://github.com/dashdogy/MFG-Unlocker/blob/main/docs/install.md |
| MFG-COMPAT | https://github.com/dashdogy/MFG-Unlocker/blob/main/docs/compatibility.md |
| MFG-OPTISCALER | https://github.com/dashdogy/MFG-Unlocker/blob/main/docs/optiscaler.md |
| MFG-SCENEFEED | https://github.com/dashdogy/MFG-Unlocker/blob/main/docs/scene-feed.md |
| MFG-XEMFG | https://github.com/dashdogy/MFG-Unlocker/blob/main/docs/xemfg.md |
| MFG-TROUBLE | https://github.com/dashdogy/MFG-Unlocker/blob/main/docs/troubleshooting.md |
| OPTI-README | https://github.com/optiscaler/OptiScaler |
| OPTI-INSTALL | https://github.com/optiscaler/OptiScaler/wiki/Manual-Installation |
| OPTI-WIKI | https://github.com/optiscaler/OptiScaler/wiki |
| OPTI-NIGHTLY | https://github.com/optiscaler/OptiScaler-nightly/releases |
| LUMA-REPO | https://github.com/Filoppi/Luma-Framework |
| LUMA-WIKI | https://github.com/Filoppi/Luma-Framework/wiki |
| HSF-README | https://github.com/Capt-Hunter/HSF |
| HSF-GUIDE | https://github.com/Capt-Hunter/HSF/blob/main/docs/user-guide.md |
| HSF-TROUBLE | https://github.com/Capt-Hunter/HSF/blob/main/docs/troubleshooting.md |
| HSF-ANR | https://github.com/apex-compute/ANR/releases |
| GE-REPO | https://github.com/GloriousEggroll/proton-ge-custom |
| LS-STEAM | https://store.steampowered.com/app/993090/Lossless_Scaling/ |
| LSFG-VK | https://lsfg-vk.dev |
| NVAPP-NEWS | https://www.nvidia.com/en-us/geforce/news/nvidia-app-dlss-4-5-dynamic-multi-frame-generation-available-now |
| NVAPP-REL | https://www.nvidia.com/en-us/software/nvidia-app/release-highlights |

---

## 1. MFG-Unlocker 独立 DLL（`stack = mfg-standalone`）

**工作原理（稳定）**：单 DLL 代理注入。对已内置 DLSS Frame Generation 的游戏解锁更高倍率或暴露菜单控制；对不支持或没有 DLSS 的受支持游戏可走 scene feed 路线；另有 XeMFG 路线（需另行提供 Intel 运行时）与 Bink 代理名路线。仅适用于单机；带反作弊的游戏不支持（立场以当前官方文档为准，判据见下）。

### 前置检查

- 风险闸门通过（`risk.md`）；游戏为单机、反作弊未运行。
- `game.json`：真实 exe 路径（非 launcher；UE 为 `<Project>\Binaries\Win64`；Game Pass 为 `XboxGames\<Game>\Content`）；位数、图形 API、exe 目录已有 DLL 清单。
- `probe.json`：GPU 型号与驱动版本 → 对照官方兼容表/支持矩阵，确定走哪条子路线（DLSS MFG 解锁 / scene feed / XeMFG）。
- 下载：从 [MFG-RELEASES] 取当前 release 资产并解压；同 release 有校验和文件就用它校验 DLL 的 sha256（改名不改变哈希）。资产名、版本号、校验和文件名**现场核实**，记入 `research.md`。

### 本节必须现场核实的问题

1. 当前 release 的 zip / DLL / 校验和文件名是什么？→ [MFG-RELEASES]（判据：release 页面资产列表；取不到 → 不部署）。
2. 官方当前支持哪些位数 / API / GPU（DLSS MFG 解锁、scene feed、XeMFG 各自的边界，哪些是实验性）？→ [MFG-README]、[MFG-COMPAT]、[MFG-SCENEFEED]、[MFG-XEMFG]（判据：用 `probe.json` 的 GPU 与 `game.json` 的 API 逐项对照；边界不明 → 视为不支持）。
3. 当前受支持的代理文件名清单是什么？该游戏官方兼容表推荐哪个名字？→ [MFG-COMPAT]、[MFG-INSTALL]（判据：表里标「Use」的名字优先；未列出按安装文档当前顺序逐个试）。
4. 当前依赖与版本地板：scene feed 需要哪些 Streamline 文件与哪个驱动地板、旧驱动需补哪些 DLSS DLL；XeMFG 需要哪些 Intel 运行时文件、放在哪个子目录、对版本有何要求？→ [MFG-SCENEFEED]、[MFG-XEMFG]、[MFG-INSTALL]。
5. 当前设置/状态文件名、ini section/key 与取值、日志目录与文件名、菜单键与首次打开行为是什么？→ [MFG-INSTALL]、[MFG-SCENEFEED]、[MFG-XEMFG]、[MFG-TROUBLE]。
6. 官方当前对反作弊/在线游戏的立场与已知不支持清单是什么？→ [MFG-README]、[MFG-COMPAT]。

### 选代理文件名与失败判据（流程骨架）

1. 先查当前兼容表里该游戏的推荐名；表里没有 → 按当前安装文档的受支持文件名顺序逐个试（Vulkan 游戏优先试官方文档指出的对 Vulkan 有效的代理名）。
2. 把下载包里的 DLL 改名为选定名放进 `<exeDir>`；不能保留原始 DLL 名（不会被自动加载），同一游戏只装一份。
3. **失败判据（以官方 troubleshooting 当前说法为准）**：启动游戏 → 按当前菜单键菜单不出现，且插件日志目录（exe 旁插件目录，或官方文档说明的回退位置）没有生成本次启动的日志 → 该文件名未被加载。关闭游戏，换下一个名字重试；每次结果记入 `research.md`。
4. 某名字成功（菜单出现且有本次日志）即停止换名，把最终生效名写入 `plan.md`。

### 冲突处理

- 目标名已被游戏或他人 mod 占用：**换名，不覆盖**（常见占用见 `pitfalls.md` 的稳定原理条目）。
- Bink 路线：先备份游戏原 Bink DLL，并按官方文档当前说明把它改名为官方指定的 hooked 名，再把插件放到原名；两者都留在 exe 旁；`manifest.renames` 记录原→hooked 改名。
- 游戏已有 `dxgi.dll` 类 mod（ReShade / Special K 等）可能遮住菜单或让独立路线失效 → 换名；与 OptiScaler 同时用于同一游戏时改走第 3 节插件形态，不要既放独立代理又装插件。

### 写配置

- 基础：`copy` 下载包中的 DLL → `<exeDir>/<选定名>.dll`。
- 按选定的子路线（scene feed / XeMFG）把官方文档当前要求附带复制的目录用 `copy` 写入 `<exeDir>`（目录名、文件清单、放置层级**现场核实**：注意不要把外层包装目录一起拷进去）。
- 可选 `ini-set`：**先让插件首次运行生成 ini 再改**。文件路径、section、key、默认值与取值范围一律按当前官方文档与首启生成文件核实后写入；未核实就不写。
- 装完必须在游戏内开启对应功能（DLSS Frame Generation 或 scene feed 的 MFG 模式与质量）才生效；操作路径按当前文档在 `plan.md` 写明。
- 菜单键 / 快捷键按当前文档现场核实后写入交付说明。

### 收尾

- `manifest.json`：`stack = mfg-standalone`；`tool` 填版本/来源/资产 sha256；`files` 记录新增 DLL（`action: add`）、子路线附加文件、被改名的 Bink DLL；`renames` 记录改名；`config` 记录任何 ini 改动；`notes` 记录最终生效的代理名与试过的名字。
- 卸载提示（按官方安装文档当前 Uninstall 节核实）：关闭游戏 → 删除新增 DLL → 还原被改名的原 DLL → 删除子路线附加目录 → 对走过 scene feed 的游戏，**先在菜单恢复原生分辨率（官方文档指定的选项，如 DLAA）再卸载**（原理见 `pitfalls.md`）→ 插件设置目录保留或删除；全局共享缓存按官方文档说明在最后一个游戏卸载后清理。

---

## 2. OptiScaler 手工安装（`stack = optiscaler`）

**工作原理（稳定）**：超分/插帧中间层，以代理 DLL 或 ASI 形式注入，把游戏的超分/帧生成输入接到可选后端。适用前提是游戏**已内置** DLSS2+ / FSR2+ / XeSS 之一；Windows 上支持其文档写明的图形 API，Linux 走 Wine/Proton。官方通常警告不要用于联网游戏（立场以当前 README 为准）。

### 前置检查

- 风险闸门通过；官方对在线游戏的当前立场已核实并记录。
- 下载：从 [OPTI-README] 的 Releases（稳定版）或 [OPTI-NIGHTLY]（滚动版）取当前资产并校验（有校验和文件就用）；资产名与是否提供校验和**现场核实**。官方无网站、无 manager app，仅官方 GitHub / Discord / 官方 Nexus 页；免费。
- 先查当前 Wiki 的兼容列表与各后端兼容列表，看该游戏是否有已知修复/变通。
- `game.json`：真实 exe 目录（UE 找 `<Project>\Binaries\Win64` 或 `WinGDK`，**忽略 `Engine` 文件夹）；已有注入 DLL；游戏内置的超分/帧生成类型。
- 输入确认：游戏内置哪种超分器；若是 FSR-only 且想用 DLSS 路线，按官方文档当前说明准备所需的 `nvngx_dlss.dll`（来源与版本现场核实）。

### 本节必须现场核实的问题

1. 当前 release 资产名（含稳定版 / nightly 命名规则）、DLL 文件名与校验和文件名是什么？→ [OPTI-README]、[OPTI-NIGHTLY]。
2. 当前受支持的代理文件名清单有哪些？官方对默认首选名、失败时的备选名有何说明？→ [OPTI-INSTALL]、[OPTI-WIKI]。
3. 当前 ini 文件名、section/key、各后端/帧生成选项的可选取值与默认值是什么？→ 官方安装文档 + 插件首启生成的 ini。
4. 当前菜单键与各功能快捷键（含可改快捷键的 ini 键名、个别键盘布局的备用组合）？→ [OPTI-README]、[OPTI-INSTALL]。
5. Linux/Wine 是否需要 DLL override，当前官方写法是什么？→ [OPTI-INSTALL]（Linux 节）。
6. 与 RTSS / 性能监控类工具的当前共存要求（RTSS 的 hooking 选项、是否需关闭 Reflex Markers 注入等）？→ [OPTI-INSTALL]。
7. 官方当前写明的能力边界（后端支持、帧生成输出档位、DX11 走其它后端的性能惩罚、实验性功能、FSR4 支持范围）与反作弊立场？→ [OPTI-README]、[OPTI-WIKI]。

### 选代理文件名与失败判据（流程骨架）

- 把当前发布包里的主 DLL（文件名以当前 release 为准）改名为当前文档列出的受支持代理名之一，优先用官方安装文档建议的首选名；或走 ASI 路线（需已有兼容的 ASI 加载器，且不与其冲突）。**不要改 `OptiScaler.ini` 一类配置文件名**。
- 失败判据：进游戏按当前菜单键无浮层，且 exe 目录（或 ini 指定的日志位置）没有本次启动的 `OptiScaler.log`/无加载记录 → 换下一个受支持名重试；官方文档列出的崩溃备选名一并按当前说明尝试。

### 冲突处理

- 目标名被占用（ReShade / SpecialK / 其它 OptiScaler / 各类 ASI 加载器 / 游戏自带加载器）：**绝不覆盖**；查 `game.json` 与当前兼容表，改选其它受支持名；ASI 路线需要已有 ASI 加载器且不与其冲突。
- 与 RTSS（MSI Afterburner / CapFrameX 等）共存：按官方安装文档**当前**要求的 RTSS 设置调整（选项名称以 RTSS 界面与官方文档为准）；使用特定帧生成后端时按文档关闭对应的 marker 注入。
- 与 MFG-Unlocker 同时用于同一游戏：不要既放独立代理 DLL 又装插件；按第 3 节走插件形态。

### 写配置

- 整包解压到 `<exeDir>`（用 `copy` 列出每个文件；`OptiScaler.ini` 用首启生成或随包提供的版本）。
- Linux/Wine：按官方文档当前写法在 Steam 启动项加 DLL override（代理名与 `%command%` 前缀形式以官方 wiki 为准）；由**用户自己**在 Steam 属性里设置，步骤写入 `plan.md`。
- `ini-set`：section/key/取值一律以当前版本官方文档与菜单显示为准（原生超分后端选择、帧生成输入/输出/生成器替换、插件加载开关、日志级别与文件输出、伪装开关、掌机特殊开关等）。写入前先在 `research.md` 记下「键名 → 取值 → 来源链接」，未核实的键不写。
- 能力边界（官方文档数值，非估算）写入 `plan.md` 的代价说明。

### 收尾

- `manifest.json`：`stack = optiscaler`；`tool` 版本/来源/校验和；`files` 记录每个新增文件（`action: add`）；若覆盖了游戏原有同名文件必须记 `replace` + 备份路径（原则上不应发生）。`config` 记录 ini 改动；`notes` 记录 Linux override 写法与最终生效的代理名。
- 卸载：删除新增文件并按 manifest 还原被替换文件；插件日志可删。

---

## 3. MFG-Unlocker 作为 OptiScaler 插件（`stack = mfg-optiscaler-plugin`）

**工作原理（稳定）**：在 OptiScaler 宿主上以 ASI 插件形式加载 MFG-Unlocker，同时使用 DLSS MFG / XeMFG / scene feed；也是 AMD/Intel 走 XeMFG 时需要 OptiScaler 的路径。

### 前置检查

- 先满足第 2 节 OptiScaler 前置检查与风险闸门。
- **宿主版本**：查官方 optiscaler 文档当前要求的最低 OptiScaler 版本/nightly 日期，以及是否需要作者 fork 构建及其版本标签；旧主版本与过旧 nightly 不支持。宿主版本、fork 仓库与 release 标签**现场核实**。
- 若需要 fork：先按第 2 节装好官方版，再用 fork release 的宿主 DLL 替换并保持已安装文件名（`replace: true` + 备份）；fork 与上游 nightly 的特性差异按当前 release notes 核实后写入 `plan.md`。

### 本节必须现场核实的问题

1. 当前宿主最低版本 / nightly 日期地板是什么？哪些功能（插件标签、scene feed、运行中切换）需要作者 fork 或更新的 nightly？→ [MFG-OPTISCALER]、[MFG-XEMFG]、[MFG-RELEASES]。
2. 插件文件名与放置目录（当前是否仍是 `OptiScaler\plugins\` 下的 ASI）、以及是否不再允许以代理名安装第二份？→ [MFG-OPTISCALER]。
3. 当前宿主加载 ASI 插件的 ini 键与默认值（旧版是否需要手动开启）？→ [MFG-OPTISCALER]、[OPTI-INSTALL]。
4. 当前帧生成输出/输入/生成器替换的 ini 键名、可选取值与菜单对应项（真 DLSS MFG、XeMFG、XeMFG 作 DLSS FG、scene feed 各组合）？→ [MFG-OPTISCALER]、[MFG-XEMFG]、[MFG-SCENEFEED]。
5. scene feed 当前需要 author fork 的哪个构建、需要哪些 Streamline / 运行时文件及放置目录、对 XeSS FG runtime 的版本要求？→ [MFG-OPTISCALER]、[MFG-XEMFG]、[MFG-SCENEFEED]。
6. 插件日志与状态文件位置、确认 provider 已加载/回退的日志关键行、菜单标签位置？→ [MFG-OPTISCALER]、[MFG-TROUBLE]。

### 文件名选择与失败判据（流程骨架）

- 把下载包里的插件 DLL 改名为官方文档指定的插件文件名，放进宿主插件目录；**不再以代理名安装 MFG-Unlocker**（避免双份加载）。
- 旧版本残留（官方文档提到过的老式 custom/provider 目录或文件）：对照当前文档检查并清理，删除动作写入 `plan.json` 前先确认它属于本次部署还是用户既有文件（用户既有文件走 `rename`/备份，不直接删）。
- 失败判据：宿主日志没有 provider 加载行（生成器为「真 DLSS MFG」形态时按官方文档本来就没有该行）且宿主菜单没有 MFG Unlocker 标签 → 按当前文档核查宿主版本、插件加载开关、文件名/目录、是否重启了游戏。

### 冲突处理

- 宿主插件目录内不得有同名文件；与其它 ASI 插件并存时逐个禁用定位。
- 宿主 fork 与上游 nightly 不要混用当前文档标为不兼容的 ini 项；升级宿主时重查帧生成相关 section。
- RTSS 规则同第 2 节（按当前官方要求调整）。

### 写配置

`OptiScaler.ini` 的 `ini-set` 每次运行以当前官方文档与菜单显示为准；三类组合按**能力类别**落实（键名与取值现场核实后写入 `research.md`）：

1. **真 DLSS MFG**：帧生成输出设为 DLSSG 类，且生成器替换设为「真实 DLSSG / None」类（留自动值可能被宿主找到的替代实现顶替成 FSR 类）；倍率在宿主菜单的倍率覆盖项里选；改完**重启游戏**。
2. **XeMFG 直接输出**：帧生成输出设为 XeFG 类；在宿主菜单选倍率；注意宿主帧限对输出帧的作用（按当前文档）。
3. **XeMFG 作为宿主的 DLSS Frame Generation（实验性，Vulkan 推荐）**：输出设为 DLSSG 类 + 生成器替换指向 MFGUnlocker；按当前文档保留所需 Streamline 目录与 XeSS FG runtime 版本；模型切换键（若有）改后重启；无自带 DLSS FG 的游戏输入设为 Upscaler 类，有则设为游戏的 NGX FG 输入类。
- **scene feed（无 DLSS 游戏）**：按当前文档使用 author fork 构建，按需复制 Streamline 拦截 DLL 到指定目录；菜单把 FG Input 设为 Plugin (MFGUnlocker) 后重启；在 MFG Unlocker 标签设 Scene feed 质量（存档键名与取值现场核实；Auto 在无超分游戏里等于原生，要缩放需选更低档；退出后可能保留低分辨率，卸载前恢复原生分辨率）；纯超分不要 FG：输入/输出设 None 并勾 Upscaling only。DX12 与 Vulkan 的热切换/重启要求按当前文档。
- 菜单：宿主菜单键打开，Plugins 下有 MFG Unlocker 标签（宿主版本够新时）；合并菜单的键与取值以当前文档为准。

### 收尾

- `manifest.json`：`stack = mfg-optiscaler-plugin`；`files` 记录宿主插件文件及（若替换）宿主 DLL（`replace` 必须带备份）、scene feed 所需 Streamline 文件；`config` 记录 `OptiScaler.ini` 改动；`notes` 记录宿主来源（官方 nightly / author fork 标签）与最终 ini 取值。
- 卸载：删除插件文件；宿主回退按第 2 节；把改过的 ini 值还原（uninstall 的 `config` 还原）。

---

## 4. Luma 逐游戏 mod（`stack = luma`）

**工作原理（稳定）**：ReShade addon 逐游戏框架，包内自带自己的 `dxgi.dll` 与 addon 配置，提供 HDR 与超分等能力（个别游戏含帧生成）。**必须有该游戏的专用 mod 才适用**。

### 前置检查

- 风险闸门通过；单机/无反作弊（wiki 标注含在线模式的游戏按 wiki 当前提示处理）。
- 在 [LUMA-WIKI] 查该游戏是否有专用 mod、当前状态标记与已知限制；下载链接只取 wiki 表格中的 GitHub Releases 直链或该游戏官方 Nexus 页；有校验和则校验。GitHub 版与 Nexus 版可能不同（wiki 当前说明为准）。
- `game.json`：确认现有 ReShade / 其它 `dxgi.dll` 占用者与版本；是否已有 MFG-Unlocker / HSF。

### 本节必须现场核实的问题

1. 该游戏当前是否有专用 mod、状态标记是什么、下载链接指向哪里？→ [LUMA-WIKI]（判据：无专用 mod 或状态不成熟 → 不选本栈）。
2. 当前发布包包含哪些文件、占用的代理文件名是什么、是否覆盖 `dxgi.dll`？→ wiki 该游戏条目 + release 资产列表。
3. 当前菜单键是什么、包内配置文件/设置文件名是什么？→ [LUMA-WIKI] + 包内文件。
4. wiki 当前对该游戏的游戏内设置要求（如关闭游戏内抗锯齿等）与已有 ReShade 的处理建议？
5. 工具当前是否仍在维护、是否有更名或仓库迁移？→ [LUMA-REPO]。

### 文件名选择与失败判据（流程骨架）

- 包解压到**游戏主 exe 所在目录**（按 wiki 当前说明覆盖更新旧文件；每个被覆盖的文件先备份）。
- 包自身占用其自带的代理文件名（当前为 `dxgi.dll`，以当前包核实为准）。
- 失败判据：进游戏按当前菜单键无 ReShade/Luma 菜单（或日志报错）→ 未正确安装、被其它同代理名占用者遮蔽，或该游戏 mod 状态不成熟；检查占用者与日志。

### 冲突处理

- **已装 ReShade（同名 `dxgi.dll`）**：按 wiki 当前原话处理（通常覆盖它，除非同版本）；覆盖前必须备份原文件（`files[].action = replace`）。
- **与 MFG-Unlocker / HSF 抢 `dxgi.dll`（或发生注入冲突）→ 必须每次问用户，不设默认**。提问时给出两边代价：保 Luma = 保留 HDR + 专用超分，放弃更高倍率插帧；保 MFG/HSF = 保留插帧能力，放弃 Luma 的 HDR 与专用修复。把用户选择写入 `plan.md` / `manifest.notes`。
- 不得用改名硬塞来同时加载两个同代理名占用者；无法共存时按用户选择只留一方。

### 写配置

- `copy` 整个 Luma 包文件到 `<exeDir>`（文件清单以当前包为准；替换前逐个备份，`replace: true`）。
- 游戏内设置：按 wiki 该游戏条目当前说明调整，写入 `plan.md`。
- Luma/ReShade 的设置保存在游戏内 ReShade 界面或包内配置文件（文件名以当前包为准）；如需 `ini-set`，键名与取值现场核实后再写。

### 收尾

- `manifest.json`：`stack = luma`；`files` 记录新增与替换（含原 `dxgi.dll` 备份路径）；`notes` 记录用户对冲突的选择、游戏内设置项与菜单键。
- 卸载：删除 Luma 新增文件；若替换了 ReShade 的 `dxgi.dll`，按 manifest 备份还原（或重装原 ReShade）。

---

## 5. HSF（`stack = hsf`）

**工作原理（稳定）**：ReShade addon（需要带完整 addon 支持的 ReShade），覆盖 MFG-Unlocker/OptiScaler 覆盖不到的图形 API、位数与老游戏；在 ReShade 内以 HSF 标签提供帧生成与超分设置。官方对单机/在线游戏有立场要求（以当前 README 为准）。

### 前置检查

- 风险闸门通过，且确认为单机。
- 系统：按 `probe.json` 的 GPU/驱动对照官方 README 当前的显卡与驱动要求；ReShade 当前要求的版本与 addon 支持（以官方 README / user guide 为准）；无 DLSS 的游戏需按当前文档自备 flow source（以其官方页为准，注意目录结构要求）。
- 从 [HSF-README] 的 Releases 取当前资产并校验（资产名、是否带校验和**现场核实**）；可选官方推荐的配套安装器按当前文档核实。
- 文件清单：按当前 release 包核实（addon 文件按位数区分、Streamline 目录、shader 目录、ini 与 ReShade 本体）。

### 本节必须现场核实的问题

1. 当前 ReShade 版本要求与 addon 支持要求是什么？ReShade 本体从官方何处获取？→ [HSF-README]、[HSF-GUIDE]。
2. 当前 release 资产名与校验和文件名是什么？包内文件清单（含 32/64 位 addon 文件名、Streamline 目录、ini）？→ [HSF-README] releases。
3. 当前支持的 GPU / 驱动 / 图形 API / 位数 / 帧生成引擎选项（哪些是实验性）？→ [HSF-README]、[HSF-GUIDE]。
4. 无 DLSS 游戏的 flow source 当前官方推荐清单与放置方式？→ [HSF-GUIDE]。
5. 菜单入口（ReShade 内的 HSF 标签）与当前 ReShade 菜单键？→ [HSF-GUIDE]、ReShade 官方文档。
6. Vulkan 游戏的 layer 要求、同目录 `dxgi.dll` 的注意事项？→ [HSF-README]、[HSF-TROUBLE]。
7. 当前可共存的其它工具清单与反作弊立场？→ [HSF-README]。

### 文件名选择与失败判据（流程骨架）

- 用 `plan.json` 的 `copy` 把当前包内的 addon 文件（按位数）、Streamline 目录、shader 目录、ini 复制到 `<exeDir>`；ReShade 本体按其官方安装方式或随包提供的文件部署；替换同名文件前备份（`replace: true`）。
- 失败判据：进游戏打开 ReShade 无 **HSF** 标签，或 HSF 标签长期显示 WAITING / PROBLEM → 读该行原因与 [HSF-TROUBLE]，并按官方说明复制调试日志。
- **Vulkan 游戏**：按当前文档使用 ReShade 的 Vulkan layer 机制；同目录多放一份 `dxgi.dll` 拷贝可能把 HSF 挡在外面（以当前官方说明为准）。

### 冲突处理

- 代理名已被 Luma / OptiScaler / SpecialK 等占用：不覆盖；**Luma vs HSF 抢 `dxgi.dll` 必须问用户**（按第 4 节提问并记录选择）。
- 与 MFG-Unlocker 同时用：会抢占注入点，默认只留一个注入栈；若用户坚持叠加，先问清并记录风险（不在默认计划内）。
- 可共存的其它工具以官方 README 当前清单为准。

### 写配置

- 文件复制：按当前包文件清单写入 `<exeDir>`（文件夹合并、同名替换前备份）。
- 无 DLSS 游戏的 flow source：按用户下载的 flow source 与 [HSF-GUIDE] 当前说明放进游戏目录（目录结构现场核实）。
- `HSF.ini` 与游戏内 ReShade → HSF 标签：按当前文档设置帧生成引擎、倍率、帧限、延迟相关项、运动源、HUD 保护、叠加层等；修改后重启游戏或按菜单提示生效。需要 `ini-set` 时键名/取值现场核实。
- 实验性引擎（如官方文档标注的第三方帧生成引擎）：按当前文档要求由用户从官方页取对应 runtime 放到指定目录，不运行其 installer（以文档为准）。

### 收尾

- `manifest.json`：`stack = hsf`；`files` 记录新增 addon 与替换文件（备份原文件）；`config` 记录 `HSF.ini` 若改动；`notes` 记录 flow source 与 ReShade 来源。
- 卸载：删除 HSF 文件与本次放置的 flow source（按 manifest）；ReShade 若系本次安装可一并删除或按备份回退。

---

## 6. Linux / SteamOS（Proton 路线）

**工作原理（稳定）**：Linux/SteamOS 上没有原生注入路线，目标游戏经 Proton/GE-Proton 运行 Windows 版本；OptiScaler / MFG-Unlocker 等仍以 Windows DLL 形式放进 Wine 前缀内真实 exe 目录，并需 Wine 的 DLL override 或 Proton 集成的自动注入开关。目标平台只有这一条路线；GE-Proton 的功能开关当前是否有效**装完必须实测**（有已知 issue 报告过开关在新版失效，需按当前 release notes/issue 核实）。

### 前置检查

- 风险闸门通过（同 Windows 规则）。
- 通道判定：B（ssh 到目标机）或 C（引导用户贴回输出）；一律用 `scripts/*.sh`（不依赖 PowerShell）。通道 C 最高 V0 + 请用户回报。
- `probe.sh` 已产出 `probe.json`（OS/发行版、GPU、驱动、Proton 版本）；`find-game.sh` 已产出 `game.json`（Wine 前缀内真实 exe 路径）。
- 确认目标机可用 `jq` 或 `python3`（`.sh` 脚本的 JSON 依赖；都没有则脚本会 `exit 2`，需先在通道 C 请用户安装或手工执行并贴回输出）。

### 本节必须现场核实的问题

1. 当前 GE-Proton 是否提供 OptiScaler 自动注入开关？开关名、写法（启动项 / 环境变量）与是否有效（已知 issue/回归）？→ [GE-REPO] 的 release notes 与 issue。
2. 手工路线的 Wine DLL override 当前官方写法（`WINEDLLOVERRIDES=<代理名>=n,b %command%`）以及代理名与 Windows 路线是否一致？→ [OPTI-INSTALL]。
3. Decky Loader / DeckyScaler 类插件当前仓库地址、是否仍在维护、支持哪些游戏配置方式？→ 现场检索其官方仓库。
4. 掌机是否仍需官方支持范围外的手写 ini 开关才能选某个后端（当前 issue/wiki 的说法、键名与取值）？→ [OPTI-WIKI] / issue 跟踪。
5. lsfg-vk 与驱动级 FSR 当前可用性、安装方式？→ [LSFG-VK] / 目标机发行版文档。
6. 目标机真实 exe 路径与前缀路径（Steam 库的 `steamapps/common/...` 与前缀 `compatdata/<appid>/pfx/...`）？→ `find-game.sh` / `probe.sh` 输出。

### 三条路线与失败判据（流程骨架）

| 路线 | 操作 | 失败判据 / 处理 |
|---|---|---|
| GE-Proton 集成开关 | 用户在 Steam 属性 → 兼容性强制当前支持该功能的 GE-Proton；按当前 release notes 在启动项/环境变量加开关（`%command%` 前缀，名称与写法现场核实） | 启动后游戏内按当前菜单键无浮层 / exe 旁无插件日志 / 游戏不启动 → 该开关在本机失效 → 退回手工路线或 lsfg-vk / 驱动级 FSR |
| 手工 DLL override | 按第 2 节把 OptiScaler 解到 Wine 前缀内真实 exe 目录并改名；**由用户自己**在 Steam 启动项加 `WINEDLLOVERRIDES=<代理名>=n,b %command%`（官方当前写法为准） | 菜单键无菜单 → 确认改名与 override 名一致、确认解到真实 exe 目录（不是 launcher）；仍失败同上回退 |
| DeckyScaler 类插件 | 在 Steam Deck 的 Decky Loader 中安装 DeckyScaler，按游戏配置（自动下载 OptiScaler） | 插件报错 / 无菜单 → 换 GE-Proton 或手工路线 |

- **掌机特殊开关**：只在当前官方文档或 issue 明确写出时按第 2 节 `ini-set` 写入，并记录它是支持范围外的强制项、按实测与回滚流程处理；不承诺稳定性或帧数。
- 快捷键与 Windows 相同，以当前官方文档为准。
- 失败回退：**lsfg-vk**（Lossless Scaling 的 Linux 社区移植，[LSFG-VK]）或**驱动级 FSR**（游戏/驱动自带 FSR 开关）。回退方案不注入，不需要 manifest 恢复（但若先前已注入，必须先按 manifest 还原）。

### 写配置

- OptiScaler 手工路线：同第 2 节（`OptiScaler.ini` 在 exe 目录；Linux 下用 `ini-set` 等价编辑，注意 Wine 路径大小写）。
- 所有通过 Steam 启动项 / 兼容性设置的改动：生成给用户的步骤，记录到 `manifest.notes`（不改 Steam 配置）。
- DeckyScaler：配置由插件管理。

### 收尾

- **装完必须实测**：V1（征得用户同意后由用户或 ssh 启动游戏，确认进程存活 + 游戏内菜单 + 插件日志）；通道 C 最高 V0 + 请用户回报。实测不过 → 回滚注入文件 → 推荐 lsfg-vk 或驱动级 FSR。
- `manifest.json`：`stack = optiscaler`（或回退后 `none`）；`host.os` 记录发行版/SteamOS 与 Proton/GE-Proton 版本；`tool` 来源/版本/校验和；`notes` 记录路线（GE-Proton 开关 / 手工 / DeckyScaler）、启动项改动与测试结果。

---

## 7. 不注入方案（`stack = none`）

用于：风险闸门拒绝注入（联网/反作弊）时的默认推荐、用户不想注入、或 Linux 回退（lsfg-vk）。**先判断游戏是否已有内置 DLSS FG / FSR / XeSS**，T0 驱动级与游戏自带优先于 T3 Lossless Scaling。

### 本节必须现场核实的问题

1. NVIDIA App 当前是否提供逐游戏 DLSS Override（模型预设、帧生成模式/多帧生成、Dynamic 等）？界面路径与选项名称是什么？支持哪些 GPU 与已内置 DLSS 的游戏？→ [NVAPP-NEWS]、[NVAPP-REL]。
2. NVIDIA App / 驱动更新是否会重置逐游戏 Override？→ [NVAPP-REL] 与 MFG troubleshooting 当前说法。
3. Lossless Scaling 当前价格、支持的帧生成模式/倍率、窗口化要求与反作弊口径？→ [LS-STEAM]。
4. lsfg-vk 当前安装方式与支持环境？→ [LSFG-VK]。

### 7a. NVIDIA App「DLSS Override」（零注入）

- 前置：NVIDIA 显卡 + 当前 NVIDIA App 与驱动；**游戏已内置 DLSS Frame Generation / 超分**（没有内置 FG 的游戏无法靠 Override 凭空加 FG）。
- 操作路径按当前 App 版本核实后写入 `plan.md`：打开 NVIDIA App → 图形（Graphics）标签 → 全局或「程序设置」里的目标游戏 → 模型预设/Latest 类选项 → 帧生成模式（含 Dynamic / 固定倍率，按当前 App 与显卡支持）。
- 已知注意：驱动更新可能重置逐游戏 Override 设置（交付时提醒用户）；这是零封号风险方案，但只对已有 DLSS FG 的游戏有效。
- 收尾：无文件写入，`manifest.stack = none`，`notes` 记录用户手动改动的设置项；`verify.md` 只能 V0（无注入文件）/ 或由用户回报游戏内结果。

### 7b. Lossless Scaling（小黄鸭 / LSFG）

- 官方 Steam 页 [LS-STEAM]（付费应用，价格以页面当前为准，由用户自行购买；不提供第三方破解/一键包；「免费工具绝不付费」不适用于官方付费应用）。
- 使用要点：
  - 仅 **窗口化 / 无边框全屏**（独占全屏需按官方/当前文档的变通方式处理）；按游戏生效（LS 需捕获目标窗口）。
  - 需要 GPU 有剩余算力（插帧占用 GPU；若 GPU 已满载会拖低基础帧率）。
  - 在 LS 菜单选择帧生成（LSFG）模式/倍率并应用；该倍率是显示帧率倍数，不代表基础帧率或响应速度。
  - 官方/社区口径：社区认为对带反作弊的联网游戏安全，但**不作保证**。本 skill 不替用户做任何反作弊安全保证；风险闸门拒绝注入时这是默认推荐（不需要继续询问用户是否接受注入风险）。
- Linux：lsfg-vk（[LSFG-VK]）是社区移植，按该站说明在 Steam Deck/SteamOS 安装；失败退回驱动级 FSR 或游戏自带超分。
- 收尾：`stack = none`；无文件写入 `exeDir`；`manifest.notes` 记录 LS 版本/设置（用户在 Steam 安装）。验证只能 V0（无需文件检查）+ 用户回报观感/帧数。

---

## 附：部署后必须写入 `plan.md` / `manifest.notes` 的内容

- 选定栈、工具名称、版本（来自现场核实）、来源 URL、sha256（有则填）。
- 文件名决策（若试了多个代理名，记录每个名字的结果；最终生效名）。
- 冲突与取舍（尤其 Luma vs MFG/HSF 的用户选择）。
- 所有 `ini-set` 的 section/key/value 及其官方来源链接。
- 本次检索日期与 `research.md` 中对应条目的链接。
- 回滚要点（哪些文件是新增、哪些替换自哪个备份、哪些原文件被改名）。
- 验证计划：默认 V0；是否已征得用户同意做 V1；是否做 V2。

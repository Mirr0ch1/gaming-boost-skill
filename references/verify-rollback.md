# 验证与回滚（verify-rollback）

> 本文件是**检索任务清单 + 稳定流程**，不是事实表；本次运行必须联网核实；结论写入 `research.md` 并带**检索日期 + 链接**；与本文件任何文字冲突时以现场官方信息为准。
> 适用：Phase 7 验证与 Phase 8 交付中的卸载说明。
> 硬规则：**不编造帧数或增益系数，不承诺具体帧数**；**V1 启动游戏前必须先问用户并得到同意**；报告必须写明验证做到哪一级（V0 / V1 / V2）；日志文件名/位置、日志关键行、菜单键、外部采集工具的参数与输出列一律**查官方当前文档确认**，不得照抄旧记录。

## 验证分级总览

| 级别 | 做什么 | 何时做 | 不做/限制 |
|---|---|---|---|
| **V0 文件级**（默认） | 只检查磁盘：manifest 完整性、文件存在与 sha256、目标文件名未被占用、备份存在、配置已写 | **任何部署后默认做**；用户不同意运行游戏、或执行通道 C 无法启动时最高只到 V0 | 不能证明插件被游戏加载或菜单可用 |
| **V1 启动与加载验证** | 启动游戏 → 进程存活 → 代理 DLL 被加载 → 插件日志显示已加载/后端 → 菜单键能打开 | **必须先问用户**「是否希望我直接运行游戏，帮你确认插件是否工作正常」；同意才做 | 不能证明帧率变化；不评画质；游戏内菜单需有人看画面/截图 |
| **V2 外部帧时间采集**（可选，**默认不做**） | 外部工具（如 PresentMon 一类 CLI，若可用）采 present 间隔，计算**显示帧率** | 仅当：能执行命令 + 外部采集工具可用 + 用户明确同意并把游戏停在固定场景 | 测的是显示帧率不是 base FPS；不评画质、不做同场景 A/B；不做正式基准结论 |

> 通道说明：A 本机可做 V0/V1/V2（需用户同意）；B 远程 ssh 同样需用户同意启动；**C 引导式最高只能到 V0**，V1/V2 只能由用户按步骤自查并回报结果（报告里注明由用户执行、agent 未直接验证）。

### 验证前必须现场核实的项（写入本轮 `research.md`，带检索日期 + 链接）

1. 本次部署栈的**插件日志文件名、位置与回退位置**（查该工具官方文档/troubleshooting）。
2. 当前版本的**日志关键行**：确认插件已加载、确认后端、确认帧生成（FG）provider/生成器替换是否加载或回退（查官方文档当前说明）。
3. 当前**菜单键**与备用组合、ini 中可改快捷键的键名（查官方 README/安装文档）。
4. 当前插件的**卸载前提示**（如需先在菜单恢复原生分辨率）与全局缓存的清理时机（查官方安装文档 Uninstall 节）。
5. 外部采集工具若使用：**现场确认其 CLI 参数与输出列**（以其 `--help`/官方文档为准）。
6. 已加载模块的判定方式（Windows 查进程模块；Linux/Proton 查进程映射或 Proton 日志，按现场可用方式）。

---

## V0 文件级检查清单（默认）

逐项执行并记录 Pass/Fail 到 `verify.md`。相对路径基于 `game.exeDir`，`$manifest` 为 `manifest.json` 的 JSON 对象。Windows 用 PowerShell，Linux/SteamOS 用 shell + `jq`（无 `jq` 用 `python3`）。

### 1. manifest 完整性

- `schema` 等于 1；`installedAt`、`stack`、`tool.{name,version,source,sha256}`、`game.{name,store,appId,exeDir,exe}`、`host.{os,gpu,driver}`、`backupDir` 字段存在且非空（`sha256` 若上游无校验和可为空，但需在 `notes` 说明）。
- `stack` 合法：`mfg-standalone` | `mfg-optiscaler-plugin` | `optiscaler` | `luma` | `hsf` | `none`。
- 若 `riskOverride` 非空：确认与用户确认记录一致（拒绝注入场景被 override 时必须有）。

### 2. 文件与 sha256 一致

Windows（PowerShell）：

```powershell
$manifest = Get-Content .\manifest.json -Raw | ConvertFrom-Json
foreach ($f in $manifest.files) {
  $p = Join-Path $manifest.game.exeDir $f.path
  $exists = Test-Path -LiteralPath $p -PathType Leaf
  $hash = if ($exists) { (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLower() } else { $null }
  [pscustomobject]@{ path=$f.path; action=$f.action; exists=$exists; hashOk=($hash -eq $f.sha256.ToLower()) }
}
```

Linux/SteamOS（shell，示例）：

```bash
exe_dir=$(jq -r '.game.exeDir' manifest.json)
jq -r '.files[] | [.path, .action, (.sha256 // "")] | @tsv' manifest.json |
while IFS=$'\t' read -r rel action sha; do
  p="$exe_dir/$rel"
  if [ -e "$p" ]; then h=$(sha256sum "$p" | cut -d' ' -f1); else h=""; fi
  printf '%s\t%s\texists=%s\tsha_ok=%s\n' "$rel" "$action" "$([ -e "$p" ] && echo yes || echo no)" "$([ -n "$sha" ] && [ "$h" = "$sha" ] && echo yes || echo no)"
done
```

- 每个 `action: add`：文件（或新建目录）存在；文件的 sha256 与 manifest 匹配。
- 每个 `action: replace`：文件存在且 sha256 匹配 manifest 记录（新值），且 `backup` 指向的备份文件存在。
- 每个 `config` 条目：目标 ini 文件的 `[section] key` 当前值等于 `to`（若游戏首次启动后插件重写了默认值，记录差异并在报告说明，不算失败）。
- 每个 `renames` 条目：按 manifest 记录的实际改名方向核对（原文件已改名为 hooked 名，且原名位置由插件 DLL 占据 / 或卸载后已还原）。

### 3. 目标 DLL 名未被占用 / 冲突检查

- 对每个部署到 exe 目录的代理名：确认 `manifest.files` 中该路径是本次新增（`add`）；若该名字原来属于游戏或他人 mod，必须存在对应 `replace` 记录 + 备份（原则：**绝不覆盖游戏或他人 mod 的 DLL**，除 Luma 覆盖 ReShade 的 `dxgi.dll` 已在计划中说明并备份）。
- 扫描 exe 目录的已知 mod 加载器占位（类别：ReShade/SpecialK/OptiScaler/Luma 一类 `dxgi.dll` 占用者、ASI 加载器与各游戏专属 mod loader、游戏自带 Bink DLL），与计划无冲突；具体哪些名字当前被谁占用，**以官方文档的兼容表与 `game.json` 的现场扫描为准**（见 MFG-Unlocker `docs/compatibility.md` 与 OptiScaler `Manual-Installation` 当前内容）。
- 独立 DLL 形态：exe 目录只有本次改名后的代理 DLL，没有同时留插件原始 DLL 名；插件形态：宿主插件目录有指定插件文件且 exe 目录没有同名代理副本（官方要求不双份加载）。

### 4. 备份存在

- `backupDir` 存在且不是空目录；`files[].backup` 指向的文件都存在、大小非 0；`renames` 涉及的游戏原 DLL 在 `backupDir` 有副本。
- 记下备份路径进 `verify.md`，并确认对应平台的 `uninstall` 脚本（`.ps1` / `.sh`）能读取到 manifest 的绝对路径。

### V0 结论

- 全部通过：写明「V0 通过，未启动游戏」。
- 有失败：列出失败项，**不要进入 V1**；修复（重新执行对应 `plan.json` 操作或先回滚）后再检查。

---

## V1 启动与加载验证（必须先征得用户同意）

### 0. 先问用户（硬性顺序）

在启动任何游戏进程之前，**必须**明确问用户一句，例如：

> 「部署完成。是否希望我直接运行游戏，帮你确认插件是否工作正常？（只做启动/加载/日志验证；如果不方便，我就只做 V0 文件检查，并给你手动验证步骤。）」

- 用户不同意 / 不回应 / 通道 C：**停在 V0**，把下面第 1–5 步的手动检查步骤写入 `verify.md` 请用户自行确认菜单与日志，不启动游戏。
- 用户同意：在 `verify.md` 记录「用户同意运行游戏（时间）」与验证命令/结果。
- 只启动目标游戏，不修改游戏设置之外的系统设置；退出时正常关闭游戏进程（如用户同意关闭）。

### 1. 启动游戏

- 优先按用户平时的方式启动（Steam 启动项/启动器），保持启动器环境（Steam/Epic 覆盖层、启动参数）不变；若用户同意直接运行：Windows `Start-Process -FilePath "<exeDir>\<game>.exe" -WorkingDirectory "<exeDir>" -PassThru`；Linux/Proton 必须经 Steam/Proton 启动（`%command%` 环境变量与 override 才有意义），不要绕过 Steam 直接跑 exe。
- 等待时长：启动后至少等到游戏主菜单（视游戏而定，通常数十秒）；若官方 troubleshooting 提到首次启动需下载/生成文件或需重启游戏，按当前文档处理（记入 `verify.md`）。进入游戏场景后再观察一段时间并尝试菜单键。重型着色器编译可更长，记录实际等待时间。

### 2. 判崩溃（任一项命中即视为一次崩溃/启动失败，记录到 `verify.md`）

1. **进程是否存活**：启动等待期与进入场景后检查进程是否仍在（Windows `Get-Process -Id $proc.Id -ErrorAction SilentlyContinue`；Linux 查 `/proc` 或 `pgrep`）；进程消失即退出。
2. **退出码**：Windows `$proc.WaitForExit(); $proc.ExitCode`（正常退出通常 0；非 0 或异常代码如 `0xC0000005` 需记录）；Proton 下看游戏 — Steam 的退出记录或启动日志。
3. **Windows 事件日志**：查 Application 日志最近的 Application Error / WER / .NET Runtime 条目（Id 1000/1001/1026），看 Faulting application name 与 Faulting module name 是否指向游戏 exe、代理 DLL、插件 DLL 或 ReShade/HSF 等（字段按当前系统与官方文档核实）。示例：
   ```powershell
   Get-WinEvent -FilterHashtable @{LogName='Application'; Id=1000,1001,1026; StartTime=(Get-Date).AddMinutes(-10)} -MaxEvents 50 |
     Where-Object { $_.Message -match '<game>.exe' } | Format-List TimeCreated, Id, ProviderName, Message
   ```
4. **崩溃转储**：Windows 查 `%LOCALAPPDATA%\CrashDumps\`、`%LOCALAPPDATA%\Microsoft\Windows\WER\ReportArchive\` / `ReportQueue\` 中最近时间的对应条目；Linux/Proton 查官方文档/日志提到的崩溃报告位置或 Steam 日志。
5. **游戏自身日志**：按游戏类型查 exe 目录或用户存档目录下的 `Saved/Logs` / `Logs` 等（Phase 2 `game.json` 若已记录则用其路径）；插件相关日志同时看下方第 4 步。
- 判定：启动后闪退、卡在黑屏/加载、进入场景后崩溃均算失败。失败时先按 `pitfalls.md` 对照（多数是文件名未被加载或 DLL 冲突），必要时回滚后重试；把事件/日志原文路径写入 `verify.md`。

### 3. 判插件是否加载（检查游戏进程已加载模块）

Windows（PowerShell）：

```powershell
$p = Get-Process -Name "<game>" -ErrorAction SilentlyContinue   # 用实际进程名；64 位游戏需在 64 位 PowerShell 中查询模块
$p.Modules | Where-Object { $_.FileName -like "<exeDir>\*" } |
  Select-Object ModuleName, FileName, FileVersion
```

- 关注：部署的代理文件名是否出现在模块列表且 `FileName` 等于 `<exeDir>/<代理名>.dll`。
- Linux/Proton：查游戏进程的 `/proc/<pid>/maps`（或 Wine 的模块加载日志）中是否出现该代理 DLL 的 Wine 路径；具体方式按现场可用性记录到 `verify.md`。
- 插件形态（作为宿主 addon/插件加载的文件）通常不会作为独立模块出现在进程模块列表，由宿主加载；以宿主日志与菜单为准（是否如此以当前官方文档为准）。
- 模块加载成功 ≠ 功能生效：仍需第 4 步日志和第 5 步菜单。

### 4. 读插件日志

**日志文件名、目录与回退位置必须查官方当前文档确认**（各栈的官方 README / troubleshooting / 安装文档），下表只说明每个栈需要确认什么、看什么：

| 栈 | 需现场确认的日志/状态 | 看什么（稳定判据） |
|---|---|---|
| MFG-Unlocker 独立 DLL | 插件日志目录（exe 旁插件目录；不可写时的回退目录）、日志文件名模式、状态文件位置（查官方 install/troubleshooting） | 文件存在且时间戳为本次启动；有本次 DLL 已被加载的证据；scene feed 状态；官方 troubleshooting 列出的限制/提示类日志行。官方失败判据：菜单不出现且该次日志未生成 = 该文件名未被加载（以当前官方说法为准） |
| OptiScaler | 日志文件名与位置（exe 目录或 ini 指定位置；详细日志开关查官方文档） | 启动/初始化行；确认 FG provider/生成器替换是否加载（真 DLSS MFG 形态下按官方文档可能没有 provider 加载行）；FG 输入/输出；与官方 troubleshooting 对照的回退或错误行 |
| MFG-Unlocker 插件 | MFG 插件日志与状态 + 宿主日志 | 插件标签/provider 加载；宿主日志里是否有 provider 未加载/回退信息；确认没有以代理名安装的第二份 |
| HSF | 游戏内 ReShade 的 HSF 标签 WAITING / PROBLEM 行；DEBUG 区复制日志；ReShade 日志（文件名按 ReShade/HSF 当前文档） | HSF 是否运行、所选引擎、缺失的 flow source / ReShade 版本 / 冲突；Vulkan 游戏注意同目录 `dxgi.dll` 是否把 HSF 挡在外面（以官方 README 为准） |
| Luma | 游戏内 ReShade/Luma 菜单是否出现；ReShade 日志 | mod 是否加载；是否被其它同代理名占用者遮蔽 |

- 每次只记录实际看到的原文关键行（可贴进 `verify.md` 的日志摘要），**不得编造日志行**；未看到某日志就直接写「未发现/未生成」，并核对官方文档该日志应生成的位置是否一致。

### 5. 菜单键确认（由看到游戏画面的一方执行）

- 菜单键与备用组合、快捷键**查官方当前文档核实**后写入 `verify.md`（`research.md` 记录来源链接）；不要照抄旧版本文档。
- 通道 A/B 且用户同意时，让用户确认菜单是否出现；若 agent 能截图/看屏幕可按对应界面确认。菜单出现且日志无错误 → V1 通过（记录「V1 通过：进程存活 + 代理模块已加载 + 日志确认 + 菜单可用」）。
- V1 不检查画质，也不测帧数；不要从日志的倍率设置推断实际帧数。

---

## V2 外部帧时间采集（可选，默认不做）

**触发条件（全部满足才做）**：用户明确同意 + 能执行命令（通道 A/B 或用户配合在 C 执行）+ 外部采集工具（如 PresentMon 一类 CLI）**可用** + 用户愿意把游戏停在**固定场景/固定视角**并保持足够时间（例如数十秒）。

- **现场确认工具当前 CLI 参数与输出列**（以其 `--help` 与官方文档为准），不照抄旧参数；把工具名、版本、命令与所用列名写入 `verify.md`。
- 它测的是**显示帧率**（presented frames / display interval），**不是 base FPS**（游戏模拟/渲染的基础帧率）；插帧让显示帧率变高不代表基础帧率或响应速度变高。报告中必须同时写明「V2 仅测显示帧率，未测 base FPS」。
- 不做画质评价；不做同场景 A/B（不切换插件开关做前后对比）；不把单次结果外推成承诺。
- 计算：取 CSV 中表示 present 间隔的列（列名以该工具当前输出为准），对稳定窗口求平均间隔，显示帧率 ≈ `1000 / mean(间隔ms)`；剔除加载/切场景等离群段并在 `verify.md` 说明剔除规则。
- 结果如实写为「在用户固定场景下经外部采集的显示帧率约 X」，不给增益倍数、不做跨游戏对比、不写成保证。
- 通道 C 无法直接执行时，给用户明确命令与 CSV 贴回方式；用户不配合 / 工具不可用 → 明确写「V2 未做」。

---

## `verify.md` 报告模板

```markdown
# 验证报告：<游戏名>

- 日期：ISO8601
- **本次检索日期**：YYYY-MM-DD（本轮核实的官方文档链接与结论见 `research.md`）
- 验证级别：**V0** / **V1** / **V2**（实际做到的最高级；V1/V2 未做时写明原因，如「用户不同意运行游戏」）
- 栈：<stack>；工具：<name> <version>（来源：<URL>；sha256：<hash>）
- 主机：<os> / <gpu> / <driver>；游戏：<exeDir>/<exe>

## V0 文件级：通过 / 失败
| 检查项 | 结果 | 说明 |
|---|---|---|
| manifest 完整 | | |
| 文件存在 + sha256 | | |
| 目标 DLL 名无冲突 | | |
| 备份存在 | | |

## V1 启动与加载（未做 / 通过 / 失败）
- 用户是否同意运行游戏：是/否（时间）
- 启动方式与等待时长：
- 进程存活 / 退出码：
- 事件日志与崩溃转储：未发现 / 发现 <摘要>
- 已加载模块（代理 DLL）：<列表>
- 日志关键行：<原文摘录 + 文件路径（本轮从官方文档核实的位置）>
- 菜单键是否出现：是/否（由谁确认；使用的按键）
- 结论：通过 / 失败（若失败：现象、初步原因、是否回滚）

## V2 外部帧时间采集（默认未做）
- 是否做：否 / 是（条件说明）
- 方法：工具名与版本、命令与参数、所用 CSV 列、固定场景说明、采样时长、剔除规则
- 结果：显示帧率约 X（**仅显示帧率，未测 base FPS**；不评画质，不做同场景 A/B）

## 回滚方法与已知副作用
- 卸载命令（Windows）：`powershell -ExecutionPolicy Bypass -File scripts\uninstall.ps1 -ManifestFile "<path>\manifest.json"`（`-KeepConfig` 保留 ini 改动，`-WhatIf` 只打印将执行的动作）
- 卸载命令（Linux/SteamOS）：`bash scripts/uninstall.sh -m "<path>/manifest.json"`（`--keep-config` 保留 ini 改动，`--what-if` 只打印）
- 游戏更新 / 启动器校验可能移除或覆盖注入文件，需重装；重装前重新走风险闸门
- 其他已知副作用：<如走过 scene feed 的游戏卸载前需先在菜单恢复原生分辨率>
```

---

## 回滚（`scripts/uninstall.ps1` / `scripts/uninstall.sh`）

### 用法

- 卸载是 Phase 8 交付的必备内容：**一条命令**。脚本读取 `manifest.json`，不猜测文件名。
- 典型调用（参数名与脚本头注释一致）：

  ```powershell
  powershell -ExecutionPolicy Bypass -File scripts\uninstall.ps1 -ManifestFile "C:\path\to\game\manifest.json"
  powershell -ExecutionPolicy Bypass -File scripts\uninstall.ps1 -ManifestFile "C:\path\to\game\manifest.json" -KeepConfig
  powershell -ExecutionPolicy Bypass -File scripts\uninstall.ps1 -ManifestFile "C:\path\to\game\manifest.json" -WhatIf
  ```

  ```bash
  bash scripts/uninstall.sh -m "/path/to/game/manifest.json"
  bash scripts/uninstall.sh -m "/path/to/game/manifest.json" --keep-config
  bash scripts/uninstall.sh -m "/path/to/game/manifest.json" --what-if
  ```

- 退出码：0 = 卸载完成（含部分项已缺失/跳过，会逐项报告）；1 = 失败（manifest 无法读取/非法、IO 错误）；`.sh` 在既无 `jq` 又无 `python3` 时提示并 `exit 2`（需先补依赖或按下方手工等效回滚）。
- 通道 C：把对应平台的 `uninstall` 脚本与 `manifest.json` 一起交给用户，让用户在游戏机上执行并把输出贴回；通道 B：ssh 到目标机执行同一脚本。Linux/SteamOS 一律用 `uninstall.sh`，不依赖 PowerShell；实在无法运行脚本时按 manifest 的 `files`/`renames`/`config` 手工等效回滚（删除 `add` 文件、从 `backup` 还原 `replace` 文件、把 `renames` 反向改回、把 `config` 从 `to` 改回 `from`）。

### manifest 字段含义与回滚动作

| 字段 | 含义 | 回滚时动作 |
|---|---|---|
| `schema` | manifest 版本（当前 1） | 校验版本 |
| `installedAt` | 安装时间（ISO8601） | 报告展示 |
| `stack` | 部署形态（`mfg-standalone` 等） | 决定附加清理提示（如 scene feed 的卸载前恢复分辨率） |
| `tool.{name,version,source,sha256}` | 工具与来源 | 展示；核对来源合法 |
| `game.{name,store,appId,exeDir,exe}` | 游戏身份与 exe 目录 | 所有相对路径的根 |
| `host.{os,gpu,driver}` | 部署时主机信息 | 展示；驱动更新后重装参考 |
| `backupDir` | 备份根目录 | 还原 `files[].backup` 的来源 |
| `files[]` | 每个新增/替换文件（含新建目录）：`action`（`add`/`replace`）、`path`（相对 exeDir）、`sha256`、`backup`（replace 的备份路径） | `add` → 删除（目录仅空时删）；`replace` → 从 `backup` 复制回原路径；先校验当前文件 sha256，若已被改变（例如游戏更新恢复了原版）则跳过并报告，不强删 |
| `renames[]` | 改名记录 `from` → `to`（如 Bink 路线的原名 → hooked 名） | 删除插件放置在 `from` 的文件，再把 `to` 改回 `from` |
| `config[]` | 配置文件改动：`file`、`section`、`key`、`from`、`to` | 把 `key` 从 `to` 改回 `from`（若原键不存在即 `from` 为 `null` 则删除该键；文件位置按相对 exeDir 解析） |
| `riskOverride` | 拒绝注入场景下用户的书面 override 记录；默认 `null` | 无回滚动作；交付报告需保留提示 |
| `notes` | 冲突取舍、手动步骤、插件设置说明 | 交付报告引用 |

- 回滚顺序（脚本应遵循）：先关闭游戏（若在运行则提示/拒绝）→ 删除 `add` 文件 → 还原 `replace` 文件 → 反向处理 `renames` → 还原 `config` → 删除因此变空的目录（插件目录、附加运行库目录等；插件设置目录是否保留按官方文档，作为可选）→ 输出摘要并把 manifest 标记为已卸载或移入备份。
- 卸载前特殊提示（以官方当前 Uninstall 文档为准，写入 `verify.md` 与交付说明）：走过 scene feed 的游戏若被降过分辨率，**先在菜单选官方文档指定的原生分辨率选项再卸载**，否则游戏可能保留低分辨率；全局共享缓存按官方文档说明在最后一个游戏卸载后再删。
- HSF / Luma 卸载：删除 manifest 中新增的 addon 与配置；若覆盖了 ReShade `dxgi.dll`，从 `backup` 还原；flow source 若系本次放置也一并删除。

### 会让部署失效的情况（交付报告必须写）

- **游戏更新 / 启动器文件校验**（Steam「验证游戏文件完整性」、Epic 校验、Game Pass 修复、反作弊启动器）会清掉新增的代理 DLL/addon 或还原被替换/改名的原文件 → 需要**按原 `plan.json` 重装**；重装前先按 manifest 检查当前文件状态，避免在已改名的 Bink 文件名上二次改名。
- **启动器/反作弊组件校验**可能把注入文件清掉或阻止加载；若风险状态改变，不得沿用旧放行结论。
- 驱动更新可能重置 NVIDIA App 的逐游戏 DLSS Override 设置（界面与行为以当前官方文档为准）。
- 游戏补丁可能改变可用的代理文件名（官方兼容表注明名称可能随补丁失效，需重查当前兼容表）。
- 反作弊/更新后风险状态可能变化：每次重装仍要重新走 Phase 4 风险闸门，不沿用旧的放行结论。

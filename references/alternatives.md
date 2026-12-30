# alternatives — 替代品发现任务（T0 / T1 / T3）与检索方法

> **本文件是检索任务清单 + 稳定流程，不是事实表。** 每层有哪些具体成员、当前能力边界、是否仍在维护、当前价格、当前反作弊口径、版本与文件名都会随时间变化；**本次运行必须联网核实**，结论写入 `research.md`，每条带**检索日期 + 链接**；与本文件任何文字冲突时以**现场官方信息为准**。检索不到或与文档冲突时取保守默认（不部署该方案 / 降级到零注入方案 / 不做），不要猜。
>
> 适用 Phase：3 资料检索、4 风险闸门、5 方案排序。
> 本文件不写增益系数、不承诺帧数；插帧抬高的是**显示帧率**，不是 base FPS，两者不混。
> 分层：**T0 零注入 → T1 游戏专用免费 mod → T2 通用注入（OptiScaler / MFG-Unlocker，见 `tools.md`）→ T3 外部叠加**。**T1/T2 都是注入，必须过 Phase 4 风险闸门。**
> 范围护栏：AMD 驱动级插帧（AFMF 一类）**不在本 skill 候选范围**。

---

## 1. 分层与判据（稳定）

| 层级 | 判据 | 注入 | 何时优先 |
|---|---|---|---|
| **T0 零注入** | 不改游戏文件、不注入进程：官方驱动/系统级能力或游戏自身内置/官方更新 | 否 | 风险闸门不通过时的唯一允许路线（连同 T3）；或游戏/GPU 已具备该能力 |
| **T1 游戏专用免费 mod** | 该游戏有**专用**、免费、官方发布的 mod（框架 addon 或专用框架），覆盖目标能力 | 是 | 存在功能覆盖的专用 mod 时优先于 T2（集成更贴合、通常更稳） |
| **T2 通用注入** | OptiScaler / MFG-Unlocker 等跨游戏中间层（见 `tools.md`） | 是 | 无专用 mod、且工具明确覆盖该 API/位数/GPU |
| **T3 外部叠加** | 不注入游戏进程的外部插帧/缩放工具 | 否 | 风险闸门不通过时的零注入替代；或 DX9/32 位/OpenGL 等注入不可用场景 |

**每个候选在 `research.md` 里必须现场核实**：当前是否仍维护 / 是否更名或下架 / 官方下载入口与校验和 / 支持的 API 与位数 / GPU 边界 / 依赖 / 反作弊官方口径 / 是否付费 / 版本日期。

---

## 2. T0 零注入（现场核实）

### 2.1 驱动级 / 官方 App 能力（现场检索）

- **要核实的问题**：当前 GPU 厂商 App（NVIDIA / AMD / Intel 各自官方工具）是否提供**不改游戏文件**的超分/帧生成/模型覆盖能力？该能力当前覆盖哪些游戏、哪些 GPU 代次与哪些游戏内前提（例如游戏内某开关必须开启）？是否全局/逐游戏可配？有哪些当前已知限制？该能力是否仍被官方继续维护、是否实验性？
- **官方信息源**：各厂商 App 的官方帮助页、驱动发布说明、官方新闻页；按品牌取对应 `https://www.nvidia.com/`、`https://www.amd.com/`、`https://www.intel.com/` 下的支持/驱动文档入口；并查 GPU 厂商对游戏内 FG 模型/倍率覆盖的官方口径。
- **检索式**：`site:nvidia.custhelp.com "<feature>" override`、`site:nvidia.com DLSS override <game>`、`site:amd.com FSR <feature>`、`site:intel.com XeSS <feature>`；以该游戏名 + 品牌加检索。
- **判据**：只有官方帮助页/新闻页明确列出「该游戏可被该能力覆盖」且该 GPU 代次在官方支持范围内才记可用；官方标注实验性或未列出 → 记「待核实」，不据此推荐。
- **保守默认**：查不到官方支持 → 不推荐该 T0 能力，改走游戏自带能力或 T3。

### 2.2 游戏自带 FSR / XeSS / 官方更新（现场检索）

- **要核实的问题**：该游戏当前版本是否已内置超分（DLSS / FSR / XeSS，具体版本）、内置帧生成、HDR 或官方更新已替换为新实现？最新补丁说明是否提到超分/帧生成更新？
- **官方信息源**：PCGamingWiki 该游戏页 Upscaling / Frame generation / HDR 字段、Steam 商店页与新闻/补丁说明、官方公告、SteamDB 更新记录。
- **检索式**：`site:pcgamingwiki.com "<GameName>" upscaling`、`site:steamcommunity.com "<GameName>" patch notes DLSS`、`site:steamdb.info/app/<appid>/`。
- **判据**：游戏设置内已有且可用 → 先推游戏自带（T0），避免叠加注入；不要凭游戏发布年份推断。
- **何时 T0 首选/唯一允许**：风险闸门不通过（只允许 T0/T3）；游戏已有原生帧生成且诉求在官方能力范围内；只需模型/预设升级。

---

## 3. T1 游戏专用免费 mod（现场检索）

### 3.1 发现范围

- **要核实的问题**：该游戏当前是否已有专用免费 mod？属于哪类框架（如 ReShade addon 逐游戏框架、HDR/超分增强项目、通用 DLSS 补齐路线、单机帧生成 addon 等）？当前支持矩阵（API、位数、GPU、依赖）、是否标注联机/反作弊限制、是否仍维护、官方下载源在哪？
- **检索入口**（只认作者官方发布页 / 官方仓库 Releases / 官方 Nexus 页）：
  - Luma Framework 类逐游戏框架：`https://github.com/Filoppi/Luma-Framework` 与 wiki Mod List；
  - RenoDX 类 HDR/后处理增强：`https://github.com/clshortfuse/renodx`；
  - DLSS Enabler 类通用补齐：Nexus Mods 该 mod 页；
  - HSF 类 ReShade addon 帧生成：`https://github.com/Capt-Hunter/HSF`、Releases、docs；
  - 其它该游戏专用 mod：Nexus Mods 该游戏页面、GitHub 搜索、PCGamingWiki 的 Essential improvements / Mods / Known issues 段。
- **检索式**：`site:nexusmods.com "<GameName>"`、`site:github.com "<GameName>" DLSS`、`site:pcgamingwiki.com "<GameName>" mods`、`site:github.com/Filoppi/Luma-Framework/wiki "<GameName>"`。
- **判据**：工具/框架官方文档当前明确列出该游戏（或明确覆盖该 API/位数/GPU）且提供官方下载 → 记候选；状态（可用/开发中/计划中）以当前页面为准；只在社区帖子出现、无官方页面 → 仅记为线索，不推荐。
- **风险口径**：注入类一律受 Phase 4 约束；官方 README/docs 当前是否写「仅单机 / 不要用于反作弊联网游戏」必须现场读取，并如实写入 `risk.md`。

### 3.2 冲突与共存（现场核实）

- **要核实的问题**：候选 mod 是否与其它注入共存（是否占用同一代理 DLL，例如 `dxgi.dll` 一类；是否需要同一 ReShade 实例；是否有依赖或排序要求）？
- **判据**：多个候选都要同一代理文件名时，**每次问用户**，不设默认（见 SKILL 硬护栏）；不要自行改写/覆盖他人 mod 的 DLL。

---

## 4. T3 外部叠加（零注入，现场核实）

- **要核实的问题**：当前有哪些外部插帧/缩放工具**不注入游戏进程**？平台（Windows / Linux-社区路线）、支持显示模式（窗口/无边框/独占全屏）、当前是否付费与价格、是否需要 GPU 余量或第二 GPU、当前反作弊官方口径（必须原文转述）、是否仍维护？
- **官方信息源**：Steam 商店页（如 Lossless Scaling 类应用）、其 Linux 社区项目官方页面（如 lsfg-vk 类 Vulkan layer 项目）。
- **检索式**：`site:store.steampowered.com Lossless Scaling`、`site:lsfg-vk.dev`、`site:steamcommunity.com "<tool>" anti-cheat`。
- **判据**：以官方商店页/项目页**当前**文字为准记录平台、模式限制、价格、反作弊口径；官方写「不作保证」时不得转述成「保证安全」。
- **告知义务**：付费工具必须事先告知用户当前价格区间/以商店页为准，购买由用户决定；不外传标价。不承诺帧数。
- **风险闸门不通过时**的默认推荐之一；明确告知付费、显示模式限制、需要 GPU 余量、官方反作弊口径。

---

## 5. 检索方法（Phase 3 资料检索必跑清单）

按顺序查，每条结果记入 `research.md`：**结论 + 来源 URL + 拉取日期 + 是否需运行时复核**。以下入口 URL 需现场确认可达。

### 5.1 PCGamingWiki

- 入口：`https://www.pcgamingwiki.com/wiki/<Game>`（用站内搜索定位准确页面）。
- 必看栏目：技术信息（API：DirectX 9/10/11/12、Vulkan、OpenGL；32/64-bit；引擎；DRM/启动器）；视频设置（Upscaling：DLSS / FSR / XeSS 及当前版本、Frame generation、HDR、分辨率/刷新率）；Essential improvements / Mods / Known issues / Anti-cheat。
- 用途：判断 T2 是否可用（是否已有 DLSS2+/FSR2+/XeSS）、是否只能走 T1/T3、是否已有官方更新（T0）。

### 5.2 Nexus Mods

- 入口：`https://www.nexusmods.com/` → 该游戏 mod 页。
- 必看：作者、版本日期、Requirements、安装说明、Posts 中的兼容性与崩溃报告、是否要求离线；只认作者官方页面，拒绝第三方打包。

### 5.3 GitHub

- 搜该游戏 mod、各框架 Releases（Luma、HSF、RenoDX、OptiScaler、MFG-Unlocker 等），读 README 的 API/位数/GPU 要求、Releases 版本日期、Issues 里该游戏的崩溃/反作弊报告、LICENSE。
- 用途：确认官方源、当前能力边界、已知限制与依赖。

### 5.4 SteamDB

- 入口：`https://steamdb.info/app/<appid>/`。
- 必看：更新历史（频繁更新可能覆盖 mod）、启动选项/Depot、DLC/启动器结构、真实 exe 位置；反作弊线索结合 areweanticheatyet 与 PCGamingWiki。

### 5.5 OptiScaler wiki 该游戏专页 / 兼容表

- 入口：`https://github.com/optiscaler/OptiScaler/wiki`（Compatibility List 及该游戏条目）。
- 必看：该游戏输入类型（DLSS/FSR/XeSS）、推荐代理文件名、已知崩溃/workaround、当前 FSR 后端兼容边界。

### 5.6 MFG-Unlocker `docs/compatibility.md`

- 入口：`https://github.com/dashdogy/MFG-Unlocker/blob/main/docs/compatibility.md`。
- 必看：该游戏可用/同时加载/不可用文件名、是否需要前置框架、是否在「带反作弊的游戏」段、是否可作 OptiScaler 插件工作；未列出的游戏按官方「通用尝试」说明处理并准备换名重试。

### 5.7 Luma wiki Mod List 与 HSF / RenoDX 文档

- Luma：`https://github.com/Filoppi/Luma-Framework/wiki` Mod List——该游戏条目状态、Features（HDR/DLSS/FSR/XeSS/FG/其它）、Special Notes、下载链接。
- HSF：`https://github.com/Capt-Hunter/HSF` README 与 `docs/user-guide.md`——当前 API/位数/GPU/引擎/依赖/反作弊口径。
- RenoDX：仓库当前支持的 games/addons 列表。

### 5.8 反作弊证据源（Phase 4 用）

- `https://areweanticheatyet.com/`、PCGamingWiki 反作弊字段、SteamDB 启动项/目录特征；官方 ToS/开发者表态。**无官方许可按不允许处理。** 详见 `risk-gate.md`。

### 5.9 官方商店页/项目页

- 游戏 Steam 商店页（`https://store.steampowered.com/`）与官方公告；外部叠加工具官方商店页与 Linux 社区项目页。

---

## 6. 「什么情况下必须改推替代品」判定（稳定）

满足任一条件，就**不得**把 OptiScaler / MFG-Unlocker 作为首选或唯一方案：

1. **风险闸门不通过**（联网 + 反作弊 + 有误判/封号案例或无官方许可）→ 只推 **T0** 或 **T3**；用户坚持 override 才部署，且绝不做反作弊规避。
2. **存在功能覆盖的游戏专用 mod**（现场检索到 T1 官方条目覆盖目标能力）→ 优先推该 T1 mod；与 MFG-Unlocker/HSF 抢 `dxgi.dll` 时**每次问用户**，不设默认。
3. **目标工具不覆盖该 API / 位数 / 图形接口 / GPU 范围**（以现场官方文档为准）→ 改推覆盖该场景的 T1/T3；不凭历史能力表断言。
4. **GPU 能力不匹配官方口径**（如某后端仅限特定 GPU 代次、某工具仅限某品牌）→ 查官方兼容表后改推其它后端或 T3。
5. **游戏本身已有官方能力**（内置超分/帧生成/官方更新）→ 先推游戏自带（T0），避免无谓注入。
6. **依赖不满足**（框架/addon 宿主版本、flow source、驱动版本等以官方当前文档为准）→ 先补依赖，补不上则改推不需该依赖的替代品。
7. **Linux / SteamOS**：Proton 启动项或兼容开关是否仍有效必须实测（查工具官方 issue/wiki 当前状态）；失败就退 **T3 Linux 路线**或驱动/游戏自带能力。
8. **macOS**：无解，直接告知，不折腾。

> 排序与「不承诺帧数」纪律见 `decision-matrix.md`；风险流程与 override 协议见 `risk-gate.md`；三款工具细节见 `tools.md`。

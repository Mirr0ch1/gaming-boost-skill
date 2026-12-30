# 已知坑速查（pitfalls）

> 本文件是**检索任务清单 + 稳定流程**，不是事实表；本次运行必须联网核实；结论写入 `research.md` 并带**检索日期 + 链接**；与本文件任何文字冲突时以现场官方信息为准。
> 格式：**现象 → 原因 → 处理**。本文件分两类：
> - **A. 稳定原理型**：不随版本变化的工作原理、护栏与处理流程，可直接照做；
> - **B. 版本/构建相关型（检索线索）**：只写现象与检索方向（去哪查、搜什么关键词、判据、保守默认），**不写版本号、issue 号、日期**；本次运行必须到官方源现场核实后再处理。
> 本文件不含帧数估算/增益系数；涉及性能的句子只引用官方文档当前原文口径。

## 检索索引

### A. 稳定原理型

| 编号 | 症状关键词 | 所属栈 |
|---|---|---|
| P-01 | 目标 DLL 名被占用、覆盖别人 mod | 全部注入栈 |
| P-02 | Bink 游戏崩溃 / 原名被占 | MFG-Unlocker |
| P-03 | 原始 DLL 名未改 / 双份加载 / 旧版残留 | MFG-Unlocker |
| P-04 | 卸载后游戏仍是低分辨率 | 全部注入栈（尤其 scene feed） |
| P-05 | 装了插件没生效：游戏内未开启对应功能 | 全部注入栈 |
| P-06 | 生成器被自动选择顶替（静默回退） | MFG/HSF/OptiScaler |
| P-07 | RTSS / 监控 / hook 类工具冲突 | OptiScaler / HSF |
| P-08 | 游戏更新 / 启动器校验后插件消失 | 全部注入栈 |
| P-09 | 联网 / 反作弊游戏被封或误判 | 全部注入栈 |
| P-10 | 装错目录（launcher / UE 的 Engine / Game Pass） | 全部注入栈 |
| P-11 | Vulkan 游戏不加载 DirectX 代理名 | MFG / OptiScaler |
| P-12 | Linux/Proton 手工注入不生效 | Linux / SteamOS |
| P-13 | DX9 / 32 位 / OpenGL 游戏无效 | 全部注入栈 |
| P-14 | 假冒官网、付费 / scam、第三方一键包、杀毒误报 | 全部 |
| P-15 | `dxgi.dll` 被抢 / ReShade 覆盖 / Luma 与 MFG、HSF 冲突 | Luma / HSF |
| P-16 | HSF 不工作：ReShade 版本、缺 flow source、Vulkan 被 dxgi 挡、位数的 addon | HSF |
| P-17 | 游戏按显卡隐藏 FG 选项 / 需硬件加速 GPU 计划 | MFG / 不注入 |
| P-18 | 菜单打开了但鼠标用不了 | OptiScaler |
| P-19 | Lossless Scaling 没效果 / 限制 | 不注入 |
| P-20 | NVIDIA App DLSS Override 设置不生效 / 被重置 | 不注入 |

### B. 版本 / 构建相关型（检索线索）

| 编号 | 现象关键词 | 检索方向（官方源） |
|---|---|---|
| Q-01 | 按菜单键无菜单 / 无日志 | 工具官方 troubleshooting / install / compatibility |
| Q-02 | 菜单一直 waiting for frame generation | 官方 troubleshooting「waiting」 |
| Q-03 | 高端卡只能 2x / provider 不支持多帧 | 官方 troubleshooting 多帧/DLSS-G 版本说明 + 驱动模型预设 |
| Q-04 | 旧卡帧生成不启动 / wrapper 报错 / diagnostics 编号 | 官方 troubleshooting 诊断项 + Streamline 版本说明 |
| Q-05 | 画面冻结 | 官方 troubleshooting + issue 跟踪 |
| Q-06 | 插件不加载 / 菜单无插件标签 | 官方 optiscaler 文档宿主版本、插件开关、目录 |
| Q-07 | `FGOutput` 类设置是 DLSSG 却像 FSR 在插帧 | 官方文档帧生成生成器替换项与日志关键字 |
| Q-08 | scene feed 没效果 / 没有 Plugin 输入项 | 官方 optiscaler / xemfg 文档 fork 与依赖说明 |
| Q-09 | 升级后 Vulkan 不出帧 / 旧特性消失 | 官方 release notes / optiscaler / xemfg 文档 |
| Q-10 | 日志说 provider 加载但插帧仍关闭 | 官方 optiscaler 文档已知问题 + 日志 |
| Q-11 | 菜单键不工作 / 备用组合 / 键盘布局 | 官方 README / 安装文档 / issue 跟踪 |
| Q-12 | 某后端不可用 / 掌机强制开关 | 官方 wiki 后端兼容表 + issue 跟踪 |
| Q-13 | 无 DLSS 游戏缺运行时 / 驱动地板 / Auto 不缩放 | 官方 scene-feed / xemfg 文档 |
| Q-14 | XeMFG standalone 打不开 / 不识别版本 | 官方 xemfg 文档运行时版本与目录 |
| Q-15 | 生成帧里菜单/文字扭曲 | 官方 xemfg / scene-feed 文档 HUD 选项 |
| Q-16 | GE-Proton 集成开关不生效 / 开关名是什么 | GE-Proton release notes 与 issue 跟踪 |
| Q-17 | 某图形 API 选后端后性能下降 / 实验性功能限制 | 官方 README / wiki 能力边界 |
| Q-18 | 旧版本历史问题是否仍存在 | 官方 troubleshooting / release notes |

---

## A. 稳定原理型（现象 → 原因 → 处理）

### P-01 目标代理 DLL 名被别的 mod 或游戏占用 / 覆盖了别人 DLL
- **现象**：装上插件后原有 mod（ReShade、脚本加载器、各游戏 mod loader 等）失效；或插件不加载。
- **原因**：同一游戏目录下多个 mod 抢同一个代理 DLL 名；或直接把游戏自带 DLL 覆盖了。
- **处理**：**绝不覆盖游戏或他人 mod 的 DLL**。先查 `game.json` 已有注入 DLL 与**官方兼容表当前内容**；换一个未被占用的受支持文件名，或走侧载（插件目录 / ASI 加载器）。占用者按类别排查：`dxgi.dll` 一类常被 ReShade/SpecialK/其它超分层占用；`version.dll` / `winmm.dll` / `dinput8.dll` / `dsound.dll` 等常被游戏专属脚本加载器或 ASI loader 占用；Bink 相关名通常属于游戏自带的视频 DLL（走 P-02）。具体名字与当前占用关系以官方兼容表当前内容为准。游戏已有 `dxgi.dll` 类 mod 可能遮住菜单或让独立路线失效 → 换名。
- **出处**：MFG-Unlocker 兼容/安装文档、OptiScaler Manual-Installation（当前内容，运行时复核）。

### P-02 Bink 路线不先备份改名会崩或丢视频
- **现象**：把插件直接覆盖到游戏自带的 Bink 视频 DLL 名上，视频播不出 / 游戏出错。
- **原因**：该名字属于游戏自带 DLL；插件需要原名加载，但又不能弄丢原 DLL。
- **处理**：先备份并改名原文件为**官方安装文档当前指定的 hooked 名**，把插件放到原文件名，两个文件都留在 exe 旁；把改名记录到 `manifest.renames`，并备份原 DLL。卸载时恢复。
- **出处**：MFG-Unlocker install 文档当前 Uninstall / Bink 相关说明（运行时复核）。

### P-03 原始 DLL 名未改 / 双份加载 / 旧版残留
- **现象**：插件不加载，或同一游戏里行为异常、出现两份加载。
- **原因**：保留插件原始 DLL 名（不会被游戏自动加载）；或既以代理名安装又以插件形式安装；或升级/降级后旧版本组件残留。
- **处理**：文件名按当前文档更改，同一游戏只装一份；升级/降级时对照官方安装/升级文档当前列出的旧组件清单清理残留（不要碰用户既有文件）。
- **出处**：MFG-Unlocker install / troubleshooting、OptiScaler Manual-Installation（当前内容，运行时复核）。

### P-04 卸载后游戏仍保持低分辨率
- **现象**：删除插件后游戏画面仍糊 / 仍按低分辨率渲染。
- **原因**：scene feed 一类的超分质量档位让 mod 主动改了游戏内部渲染分辨率；个别游戏退出后保留了最后一次分辨率。
- **处理**：**卸载前**在插件菜单先选**官方文档当前指定的原生分辨率选项**（如 DLAA 类项），再删除插件文件。`verify-rollback.md` 的卸载流程与报告提醒同样要求。
- **出处**：MFG-Unlocker install（Uninstall）/ scene-feed 文档当前原文（运行时复核）。

### P-05 装了插件没生效：游戏内未开启对应功能
- **现象**：插件菜单能开或日志已加载，但没有帧生成/超分效果，状态提示等待。
- **原因**：mod 已找到游戏的帧生成/超分管线，但游戏尚未在图形设置中开启对应功能（或仍在主菜单，未进入实际游戏场景）。
- **处理**：在游戏图形设置里开启对应的 DLSS Frame Generation / 超分（有些游戏要求先开超分或原生抗锯齿项）；进入实际游戏场景；若提示等待活动管线，核对文件名并重启。装完必须**在游戏里开对应功能**才生效。
- **出处**：MFG-Unlocker troubleshooting、OptiScaler 文档当前内容（运行时复核）。

### P-06 生成器被自动选择顶替（静默回退）
- **现象**：以为在用自己的目标帧生成实现，日志/行为却显示是另一个后端在插帧。
- **原因**：帧生成「生成器替换」类选项留在自动/default 时，宿主找到替代实现就会使用替代；「帧生成输出」类选项只决定帧如何显示，不决定真正生成器。宿主版本过旧或不匹配时也可能静默回退到内置生成器。
- **处理**：按当前官方文档显式设置「帧生成输出」+「生成器替换」为文档要求的真 DLSS MFG 组合（或目标后端组合），改完重启游戏；看插件日志确认实际加载的 provider/生成器（真 DLSS MFG 形态下按官方文档可能没有 provider 加载行）；宿主版本按当前文档的地板核实。
- **出处**：MFG-Unlocker optiscaler 文档、OptiScaler 文档当前内容（运行时复核）。

### P-07 RTSS / 监控 / hook 类工具冲突
- **现象**：装了 RTSS（MSI Afterburner / CapFrameX 等）后游戏崩溃、hook 失败，或某帧生成后端工作不正常。
- **原因**：监控工具的注入/API hook 与插帧层冲突；部分帧生成后端要求关闭 Marker 注入。
- **处理**：按官方安装文档**当前要求**勾选 RTSS 的 Detours hooking 类选项并更新 RTSS；使用对应后端时按文档关闭 Reflex/Marker 类注入（选项名称以 RTSS 界面与当前文档为准）。
- **出处**：OptiScaler Manual-Installation 当前内容（运行时复核）。

### P-08 游戏更新或启动器校验后插件消失/失效
- **现象**：之前正常，游戏更新或 Steam「验证游戏文件完整性」后菜单没了，或原名被改回来。
- **原因**：更新/校验会删除未知 DLL 或还原游戏原有/被替换/被改名的原文件；启动器可能把原版文件放回；反作弊更新也可能改变加载行为。
- **处理**：先看 `manifest.json` 记录的文件清单，确认哪些被清掉/还原；按原 `plan.json` 重装（重装前检查 Bink 路线是否已经还原，避免二次改名）；**重装前重新走 Phase 4 风险闸门**（更新可能改变反作弊/联机状态）；游戏更新后官方文件名兼容表也可能变化，重查。
- **出处**：MFG-Unlocker troubleshooting / install、verify-rollback 契约（运行时复核）。

### P-09 联网/反作弊游戏被封或误判
- **现象**：在联网游戏注入后收到封号/反作弊警告。
- **原因**：各上游项目普遍警告不要用于在线/带反作弊游戏；即使单机但反作弊常驻也需离线且反作弊未运行。
- **处理**：先走 Phase 4 风险闸门（查 areweanticheatyet.com、PCGamingWiki、SteamDB 启动项、官方兼容表与 issue 跟踪）；高风险默认拒绝注入，推荐 Lossless Scaling 或驱动级方案；用户坚持则记录 `riskOverride`，且**绝不做反作弊规避、绝不自动禁用/改名反作弊组件、不在联网状态下部署需要反作弊关闭的方案**。
- **出处**：OptiScaler README / MFG-Unlocker compatibility / HSF README 当前内容（运行时复核）。

### P-10 装错目录（launcher / UE 的 Engine 目录 / Game Pass）
- **现象**：文件放进了游戏根目录或启动器目录，插件永不生效；或 UE 游戏把 DLL 放进 `Engine\...`。
- **原因**：真实游戏 exe 不在 launcher 或游戏根目录；UE 游戏真实 exe 在 `<Project>\Binaries\Win64`（或 `WinGDK`），不是 `Engine` 文件夹；Game Pass / Microsoft Store 游戏在 `XboxGames\<Game>\Content`。
- **处理**：Phase 2 用 `find-game.ps1` / `find-game.sh` / `probe` 定位真实 exe；UE 忽略 `Engine` 文件夹；所有 `plan.json` 路径相对 `game.exeDir`。
- **出处**：OptiScaler Manual-Installation、MFG-Unlocker compatibility 当前内容（运行时复核）。

### P-11 Vulkan 游戏不加载 DirectX 代理名
- **现象**：代理 DLL 在 Vulkan 游戏里没有任何日志/菜单。
- **原因**：Vulkan 游戏可能根本不加载 DirectX 代理 DLL 名（或需要官方文档指出的、对 Vulkan 有效的代理名）。
- **处理**：按官方文档当前的 Vulkan 说明换取代理名重试；scene feed 的 Vulkan 游戏若带超分，先开启游戏超分以取深度与运动矢量；Linux/Proton 需要 DLL override（见 P-12）。按失败判据（无日志/无菜单）判定，不靠猜。
- **出处**：MFG-Unlocker scene-feed 文档、OptiScaler Manual-Installation 当前内容（运行时复核）。

### P-12 Linux/Proton 手工注入不生效
- **现象**：把 DLL 改名放进游戏目录，Proton 启动后没菜单、没日志。
- **原因**：Wine/Proton 默认不加载游戏目录的同名 `dxgi.dll` 一类系统 DLL，必须走 DLL override（或 Proton 集成开关）；也可能解到了 launcher/宿主机路径而不是 Wine 前缀里真实 exe 目录。
- **处理**：**由用户自己**在 Steam 启动项加 `WINEDLLOVERRIDES=<代理名>=n,b %command%`（写法与代理名以官方 wiki 当前内容为准）；确认文件在 Wine 前缀内真实 exe 同目录；GE-Proton 集成开关当前是否有效须现场核实并实测，失败退回手工路线或 lsfg-vk / 驱动级 FSR。不支持的反作弊在线游戏仍不注入。
- **出处**：OptiScaler Manual-Installation（Linux 节）、GE-Proton release notes 当前内容（运行时复核）。

### P-13 DX9 / 32 位 / OpenGL 游戏装错栈无效
- **现象**：老游戏（DX9、32 位、OpenGL）装完无反应。
- **原因**：各栈覆盖的图形 API 与位数不同（单 DLL 插帧类通常只覆盖较新的 API 与 64 位；超分中间层需要游戏内置超分器；ReShade addon 类覆盖更广）。
- **处理**：按当前官方文档的 API/位数支持边界选栈；这类游戏优先考虑覆盖更广的 addon 类路线（HSF / Luma 专用 mod，若有）或 Lossless Scaling。别在不支持的 API/位数上装单 DLL 栈。
- **出处**：MFG-Unlocker compatibility、HSF README、OptiScaler README 当前内容（运行时复核）。

### P-14 假冒官网 / 付费包 / 第三方 manager / 一键包 / 杀毒误报
- **现象**：搜到「官网」要求付费或下载 manager/客户端；或第三方一键包/整合包；或下载后被 Defender 隔离。
- **原因**：上游项目通常只有官方 GitHub / Discord / 官方 Nexus 页且免费，存在假冒官网与收费包；mod 以系统 DLL 名加载并 hook 游戏，启发式容易被误报。
- **处理**：只从官方 GitHub Releases / 官方 Nexus 页下载；有校验和文件必须核对 sha256（改名不改变哈希）；拒绝第三方 manager/client/installer/一键包与假冒官网；免费工具绝不付费；哈希一致仍被删则向厂商报误报。遇到已付费/可疑包停止并回滚。
- **出处**：OptiScaler README、MFG-Unlocker troubleshooting、HSF README 当前内容（运行时复核）。

### P-15 `dxgi.dll` 被抢 / ReShade 覆盖 / Luma 与 MFG、HSF 冲突
- **现象**：解压 Luma 后另一个用 `dxgi.dll` 的 mod 消失了；或 Luma 与要更高倍率的 MFG/HSF 同时想用；或已有 ReShade。
- **原因**：Luma 是 ReShade addon，包内带自己的 `dxgi.dll`；已有 ReShade 或其它 `dxgi.dll` mod 会冲突；HSF 也基于 ReShade 的 `dxgi.dll`；没有该游戏专用 mod 也可能不工作。
- **处理**：已有 ReShade 按 wiki 当前说明处理（覆盖前必须备份）；**Luma 专用 mod 与 MFG-Unlocker / HSF 抢 `dxgi.dll`（或注入冲突）时必须每次问用户、不设默认**：给出两边代价（保 Luma = 保留 HDR + 专用超分，放弃更高倍率；保 MFG/HSF = 保留插帧，放弃 Luma 的 HDR 与专用修复），把选择写入 `plan.md` / `manifest.notes`；不得用改名硬塞两个同代理名占用者。游戏内按 wiki 当前条目调整设置。
- **出处**：Luma-Framework wiki / README、HSF README 当前内容（运行时复核）。

### P-16 HSF 不工作：ReShade 版本 / 缺 flow source / Vulkan 被 dxgi 挡 / 位数
- **现象**：游戏里没有 ReShade 的 HSF 标签，或一直 WAITING / PROBLEM。
- **原因**：没有达到官方要求的 ReShade 版本与 addon 支持；游戏无 DLSS 却没有按当前文档准备 flow source；Vulkan 游戏需要 ReShade Vulkan layer，而同目录多放一份 `dxgi.dll` 拷贝会把 HSF 挡在外面；文件未放对（addon 文件名按位数、Streamline 目录、shader 目录、ini 都要在真实 exe 目录）；32 位用了 64 位 addon。
- **处理**：按当前文档装够 ReShade 与 addon 支持；放对文件（位数对应）；无 DLSS 游戏自备 flow source（目录结构按指南）；Vulkan 按当前说明处理 `dxgi.dll`；看 HSF 标签 WAITING/PROBLEM 行并用 COPY LOG TO CLIPBOARD；HSF 仅限单机。
- **出处**：HSF README / user guide / troubleshooting 当前内容（运行时复核）。

### P-17 游戏按显卡隐藏 FG 选项 / 需硬件加速 GPU 计划
- **现象**：游戏在部分显卡上隐藏 DLSS Frame Generation 选项；装插件后仍看不到，或打开后不起作用。
- **原因**：游戏按显卡型号隐藏选项；DLSS FG 依赖 Windows 的**硬件加速 GPU 计划（HAGS）**开启。
- **处理**：按官方 troubleshooting 当前说明使用插件的解锁 FG 选项（GPU 适用边界现场核实）；在 Windows 设置里打开硬件加速 GPU 计划并重启 PC；处于官方支持范围外的实验性路线时在 `plan.md` 说明代价。
- **出处**：MFG-Unlocker troubleshooting 当前内容（运行时复核）。

### P-18 菜单打开了但鼠标用不了
- **现象**：插件浮层打开，但鼠标无法操作菜单。
- **原因**：部分游戏不向插件传递鼠标输入，或钩子与游戏输入冲突。
- **处理**：用方向键 / Tab / Space 操作；快捷键可在 ini 或菜单 Keybinds 页改（键名现场核实）；必要时按当前文档换代理名或查 issue。
- **出处**：OptiScaler README / Manual-Installation 当前内容（运行时复核）。

### P-19 Lossless Scaling 没效果或体验异常
- **现象**：开 LS 后没帧生成、卡顿或画面异常。
- **原因**：LS 只适合窗口/无边框全屏；GPU 没有余量时插帧会压基础帧率与延迟；反作弊联网游戏官方不作安全保证；付费 Steam 应用。
- **处理**：游戏设窗口/无边框全屏；降低游戏画质/分辨率留 GPU 余量；在 LS 里选 LSFG 倍率；联网反作弊场景默认推荐 LS 但明确「社区认为安全、官方不作保证」；Steam Deck 用 lsfg-vk 社区移植。**LS 的倍率是显示帧率倍数，不代表基础帧率或响应速度**。
- **出处**：Lossless Scaling Steam 页、lsfg-vk 当前内容（运行时复核）。

### P-20 NVIDIA App DLSS Override 设置不生效 / 被重置
- **现象**：在 NVIDIA App 里设了 DLSS Override 没感觉；或驱动更新后设置没了。
- **原因**：Override 只对**已内置 DLSS/DLSS FG** 的游戏有效；逐游戏 Override 设置可能被驱动更新重置。
- **处理**：在 Graphics 标签按游戏（Program Settings）或全局设置模型预设 / 帧生成模式（含 Dynamic 类选项，界面文案随 App 版本变化，现场核实）；驱动更新后复查；没有内置 DLSS FG 的游戏不适用 Override（改走注入或 LS）。
- **出处**：NVIDIA GeForce 新闻 / NVIDIA App 更新说明、MFG-Unlocker troubleshooting 当前内容（运行时复核）。

---

## B. 版本 / 构建相关型（现象 + 检索方向；数字与具体取值一律现场核实）

> 用法：按现象查官方源（下方「官方源」），把当前版本下的结论（含链接）写进 `research.md`；查不到或与旧记录冲突时按「保守默认」处理，不猜。

### Q-01 按菜单键无菜单 / 无日志
- **现象**：游戏正常启动，但菜单不出现，也找不到插件日志。
- **检索方向**：工具官方 troubleshooting / install / compatibility：当前失败判据（菜单不出现 + 无本次日志 = 该文件名未被加载？）、当前受支持代理名清单、日志目录与回退位置、旧版残留组件清单；以及是否被其它 `dxgi.dll` mod 遮蔽。
- **保守默认**：视为该名未被加载，关闭游戏换下一个官方受支持名重试（先查兼容表）；无官方清单则不猜，降级零注入。

### Q-02 菜单一直显示 waiting for frame generation
- **现象**：插件菜单能开，但倍率不生效，状态提示等待。
- **检索方向**：官方 troubleshooting 搜「waiting / active DLSS-G pipeline」；确认游戏内已开启对应帧生成与超分；官方要求是否需进实际场景或重启。
- **保守默认**：先确认游戏内已开 FG 并进入场景；仍等待则按 Q-01 核对文件名并重启。

### Q-03 高端卡最高只能 2x / provider 不支持多帧
- **现象**：菜单最高只有 2x，或提示当前 DLSS-G provider 不支持多帧。
- **检索方向**：官方 troubleshooting 搜「multi-frame / held at 2X / DLSS-G before」——当前哪些游戏自带旧版 DLSS-G、官方给出的变通（NVIDIA App 逐游戏模型预设设 Latest；或按文档替换 DLSS-G DLL 的版本与来源）；日志中对应的提示行；驱动更新是否会重置。
- **保守默认**：不改游戏文件，先按文档做 App 模型预设变通并提示用户驱动更新后复查；不做无把握的 DLL 替换。

### Q-04 旧卡帧生成不启动 / wrapper 报错 / diagnostics 编号
- **现象**：部分较旧显卡上帧生成始终关闭，日志报 wrapper 分配布局不识别，菜单 diagnostics 显示失败编号。
- **检索方向**：官方 troubleshooting 搜「Ampere / wrapper / diagnostics」——当前变通是否仍被官方列为「非通用修复」、需要替换哪些 Streamline 文件及版本/目录（`bin\x64` 而非 development）、必须保留哪些原 DLL、是否需重启；以及官方推荐的替代后端（如 XeMFG 路线）。
- **保守默认**：官方未确认为通用修复时不覆盖游戏 Streamline 文件；改用官方推荐的替代路线或回滚。

### Q-05 画面冻结
- **现象**：画面卡住/冻结。
- **检索方向**：官方 troubleshooting 与 issue 跟踪搜「Frozen picture / preset」——当前是否有官方确认的原因、预设变通或已修复版本。
- **保守默认**：视为未修复风险；不默认改预设，必要时按 `verify-rollback.md` 回滚。

### Q-06 插件不加载 / 宿主菜单没有插件标签
- **现象**：把插件文件放进宿主插件目录后无效果、无标签。
- **检索方向**：官方 optiscaler 文档与 release notes：当前宿主版本/nightly 日期地板（含需要 author fork 的范围）、插件文件名与目录、旧版是否需要手动打开插件加载开关、是否有旧 custom 目录残留需清理、是否禁止同时以代理名安装第二份。
- **保守默认**：宿主版本不能确认满足地板就不部署插件形态；改走独立栈或零注入。

### Q-07 帧生成输出设为 DLSSG 却像 FSR 在插帧
- **现象**：以为在用真 DLSS MFG，但日志/provider 显示不是目标生成器。
- **检索方向**：官方文档当前帧生成输出/生成器替换的键名与可选取值（真 DLSS MFG、各替代实现、自动值的后果）、日志中标识已加载 provider 的行、菜单对应项名称。
- **保守默认**：显式设为官方文档的真 DLSS MFG 取值并重启；未核实键名就不写 ini，改由用户在菜单选。

### Q-08 scene feed 没效果 / 菜单没有 Plugin 输入项
- **现象**：无 DLSS 游戏用插件形态时 scene feed 不生效，或 FG Input 列表里没有 Plugin 项。
- **检索方向**：官方 optiscaler / scene-feed 文档：当前是否需要 author fork 构建及其标签、需要哪些 Streamline 文件放到哪个目录、FG Input 的正确设置与重启要求、无超分时质量档位的缩放行为。
- **保守默认**：宿主不满足文档要求则不启用 plugin 输入；只想要超分不插帧时按文档设输入/输出为 None + Upscaling only。

### Q-09 升级后 Vulkan 不出帧 / 旧特性消失
- **现象**：升级宿主或插件后 Vulkan 游戏不再生成帧且无报错；或某些旧特性不再存在。
- **检索方向**：官方 release notes / optiscaler / xemfg 文档：当前对 Vulkan 推荐哪种生成器组合（是否必须走 XeMFG 作 DLSS FG）、旧构建的哪些特性已移除、保留旧版的代价。
- **保守默认**：换到官方当前推荐的组合；不为了旧特性停留在已废弃构建。

### Q-10 日志说 provider 已加载但插帧仍关闭
- **现象**：日志出现 provider 加载行，但游戏内帧生成起不来。
- **检索方向**：官方 optiscaler 文档/issue 跟踪：当前已知的 module 角色冲突、修复构建、缺失的导出项；要求上报的日志与字段。
- **保守默认**：先确认游戏内已开 FG；按官方说明换用修复构建或回滚；不自行改系统 DLL。

### Q-11 菜单键不工作 / 备用组合 / 键盘布局
- **现象**：游戏内按菜单键无反应、浮层一闪即消，或某些键盘布局上组合键不同。
- **检索方向**：官方 README / 安装文档当前菜单键与备用组合、ini 中可改快捷键的键名；issue 跟踪中当前键盘布局与游戏兼容问题。
- **保守默认**：按当前文档密钥操作并告诉用户可用备用组合；不确定时请用户在游戏内确认或改 ini 快捷键。

### Q-12 某后端不可用 / 掌机强制开关
- **现象**：某后端（如 FSR4 类）在非官方支持显卡或掌机上选不了。
- **检索方向**：官方 README / wiki 当前后端支持范围（哪代 GPU、是否实验性）；wiki 兼容列表；掌机相关 issue 里是否有手写 ini 强制开关及键名/取值；是否属官方支持范围外。
- **保守默认**：不在官方支持范围内就不承诺该后端；强制开关只在当前官方文档/issue 明确写出时采用，并记录为非官方项、按实测与回滚流程处理。

### Q-13 无 DLSS 游戏缺运行时 / 驱动地板 / Auto 不缩放
- **现象**：scene feed 在无 DLSS 游戏里没反应、提示缺文件/驱动旧，或质量选 Auto 仍按原生渲染。
- **检索方向**：官方 scene-feed / xemfg 文档：当前需要的 Streamline 目录与文件、驱动版本地板、旧驱动需补的 DLL、Auto 各档位的缩放语义、AMD/Intel 是否需要 Streamline。
- **保守默认**：依赖不满足就不部署该子路线；质量选官方文档明确会缩放的档位或默认原生（DLAA 类）。

### Q-14 XeMFG standalone 打不开 / 版本不识别
- **现象**：勾选 XeMFG standalone 后菜单提示未识别版本或保持关闭。
- **检索方向**：官方 xemfg 文档：当前所需 Intel XeSS runtime 文件清单、版本（及已测版本）、放置目录；插件形态下的 runtime 版本要求与 provider 回退行为；支持的 API 与实验性说明。
- **保守默认**：运行时版本对不上就不启用 XeMFG；改用官方当前的插件路线或回滚。

### Q-15 生成帧里菜单/文字扭曲
- **现象**：HUD/菜单文字扭曲，或菜单/光标以基础帧率移动。
- **检索方向**：官方 xemfg / scene-feed 文档：当前 HUD 保护选项（如 Block Hudless 类）的菜单项与 JSON/ini 键名、默认值及副作用；scene feed 的调试视图选项。
- **保守默认**：不动默认值；按当前文档提供的选项在菜单里调整，不评画质。

### Q-16 GE-Proton 集成开关不生效 / 开关名是什么
- **现象**：Steam Deck / GE-Proton 设了环境变量，进游戏没有菜单也没有日志。
- **检索方向**：GE-Proton / Proton 官方 release notes 与 issue 跟踪：当前是否仍提供自动注入开关、开关名称与写法、已知回归与修复版本；Decky 插件仓库当前地址与维护状态。
- **保守默认**：开关名无法确认或实测失败 → 走手工 `WINEDLLOVERRIDES` 路线，或回退 lsfg-vk / 驱动级 FSR。

### Q-17 某图形 API 选后端后性能下降 / 实验性功能限制
- **现象**：某 API 下选某些后端帧率不如原生；或实验性功能崩溃/无效；或某引擎只有特定输入可用。
- **检索方向**：官方 README / wiki 当前写明的能力边界（各 API 后端性能惩罚上限、实验性功能范围、引擎输入限制、仅内置某超分器时需自备的 DLL）。
- **保守默认**：官方标为实验性或需转换后端的不作首选；只在用户接受代价时使用并在 `plan.md` 写明。

### Q-18 旧版本历史问题是否仍存在
- **现象**：旧文档/社区提到某版本有某缺陷或旧版残留组件干扰。
- **检索方向**：官方 troubleshooting / release notes / issue 跟踪：该问题在当前版本是否已修复、升级/降级时需清理的旧组件清单、是否有回归。
- **保守默认**：不以旧版本的结论为依据；未确认已修复就当仍存在，按官方当前说明处理。

---

## 官方源（现场检索入口）

- MFG-Unlocker：https://github.com/dashdogy/MFG-Unlocker （README / docs/install / docs/compatibility / docs/optiscaler / docs/scene-feed / docs/xemfg / docs/troubleshooting / issues）
- OptiScaler：https://github.com/optiscaler/OptiScaler 、wiki https://github.com/optiscaler/OptiScaler/wiki 、nightly https://github.com/optiscaler/OptiScaler-nightly/releases
- Luma：https://github.com/Filoppi/Luma-Framework 、wiki https://github.com/Filoppi/Luma-Framework/wiki
- HSF：https://github.com/Capt-Hunter/HSF （README / docs/user-guide / docs/troubleshooting / issues）
- GE-Proton：https://github.com/GloriousEggroll/proton-ge-custom （release notes / issues）
- Lossless Scaling：https://store.steampowered.com/app/993090/Lossless_Scaling/ ；lsfg-vk：https://lsfg-vk.dev
- NVIDIA App / DLSS Override：https://www.nvidia.com/en-us/software/nvidia-app/release-highlights 、https://www.nvidia.com/en-us/geforce/news/nvidia-app-dlss-4-5-dynamic-multi-frame-generation-available-now

<p align="center">
  <img src="assets/readme/banner-zh-Hans.png" alt="gaming-boost-skill" width="100%">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/license-MIT-2ea44f?style=for-the-badge&logo=opensourceinitiative&logoColor=white" alt="MIT license">
  <img src="https://img.shields.io/badge/platform-Windows-0A84FF?style=for-the-badge&logo=windows&logoColor=white" alt="Windows">
  <img src="https://img.shields.io/badge/platform-Linux%20%7C%20SteamOS-555555?style=for-the-badge&logo=linux&logoColor=white" alt="Linux / SteamOS">
  <img src="https://img.shields.io/badge/harness-any-8A2BE2?style=for-the-badge" alt="Any harness">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/plugins-4-8A2BE2?style=for-the-badge" alt="4 plugins">
  <img src="https://img.shields.io/badge/scripts-8-6e7781?style=for-the-badge" alt="8 scripts">
  <img src="https://img.shields.io/badge/references-7-6e7781?style=for-the-badge" alt="7 references">
  <img src="https://img.shields.io/badge/runtime%20files-16-6e7781?style=for-the-badge" alt="16 runtime files">
  <img src="https://img.shields.io/badge/verify-V0%20%7C%20V1%20%7C%20V2-2ea44f?style=for-the-badge" alt="Verify levels">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/anti--cheat-no%20evasion-2ea44f?style=flat-square" alt="No anti-cheat evasion">
  <img src="https://img.shields.io/badge/rollback-manifest-2ea44f?style=flat-square" alt="Rollback by manifest">
  <img src="https://img.shields.io/badge/live%20verify-web%20search-3370FF?style=flat-square" alt="Live verification">
  <a href="https://github.com/Mirr0ch1/gaming-boost-skill"><img src="https://img.shields.io/github/stars/Mirr0ch1/gaming-boost-skill?style=flat-square&logo=github&label=stars" alt="Stars"></a>
</p>

<h1 align="center">gaming-boost-skill</h1>

<p align="center">
  <b>给玩家的任意一款游戏，选对并装好帧率插件。</b><br>
  覆盖超分、插帧、帧生成；先联网核实官方现状，再过风险闸门，最后可回滚地安装、按等级验收。
</p>

---

## 这是什么

一个给 AI agent 用的 skill：玩家说「帮我把某款游戏的帧数拉上去」，agent 就按一套固定流程把事情做完——查机器、查游戏、联网核实官方现状、评估封号风险、选方案、部署、验证、交付回滚办法。

它不绑定某一款插件。候选池里有四款通用注入工具（OptiScaler、MFG-Unlocker、Luma Framework、HSF），也有零注入的驱动级方案、该游戏专用的免费 mod，以及外部叠加方案（如 Lossless Scaling）。哪套组合在**这台机器、这个游戏、这个时间点**最合适，由 agent 现场核实后决定。

两条贯穿全程的原则：

- **不承诺帧数。** 排序只用官方文档写明的能力上限与社区兼容报告；插帧抬的是显示帧率而不是 base FPS，两者不混。
- **不写死易变事实。** 版本、每游戏可用的文件名、支持的显卡边界、菜单键、官方对反作弊的立场——这些全部是运行时必须联网核实的检索任务；文档里任何文字都只是检索起点，冲突时以现场官方信息为准。

## 部署（for agent）

把下面这段话发给你的 agent 即可，任何支持 skills 的 harness 都适用：

```
阅读 https://github.com/Mirr0ch1/gaming-boost-skill 的 Skill，并安装到本机。
```

需要整目录安装（`SKILL.md` + `references/` + `scripts/`），单独一个 `SKILL.md` 不够用。装完可以让它确认能解析到 `gaming-boost-skill`，并保持 `scripts/*.sh` 的可执行位。

## 它怎么工作

| Phase | 做什么 | 产物 |
|---|---|---|
| 0 受理 | 问清游戏、商店版本、系统、显卡、目标取向 | — |
| 1 主机画像 | 采集系统、显卡与驱动、CPU、内存、显示信息 | `probe.json` |
| 2 游戏画像 | 定位真实 exe（非 launcher）、位数、已有 mod 占用、反作弊痕迹 | `game.json` |
| 3 资料检索与现场核实 | 逐条核实官方现状，带日期与链接；未核实的项不得作为部署依据 | `research.md` |
| 4 风险闸门 | 联网？反作弊？有无封号或误判报告？分级后决定是否放行 | `risk.md` |
| 5 方案排序 | 填能力可用性矩阵，按稳定规则推导，给出候选与代价 | `plan.md` / `plan.json` |
| 6 部署 | 只从官方源下载、校验、备份、事务性安装，写清单 | `manifest.json` |
| 7 验证 | 文件级 → 启动看闪退与加载 → （可选）外部帧时间采集 | `verify.md` |
| 8 交付 | 装了什么、怎么开关、怎么卸载、什么会让它失效 | 最终答复 |

agent 跑在目标机上就直接执行；够不到目标机就通过 ssh；再不行就生成一份自包含脚本交给玩家运行、把输出贴回来。

## 覆盖哪些方案

| 层级 | 方案 | 说明 |
|---|---|---|
| 零注入 | 驱动级 / 官方能力、游戏自带更新 | 没有封号风险，能力范围以官方当前支持为准 |
| 游戏专用 mod | Luma 逐游戏 mod、RenoDX、DLSS Enabler、HSF 等 | 比通用注入更贴合，优先检索是否存在 |
| 通用注入 | OptiScaler、MFG-Unlocker，或两者组合 | 本 skill 的主要落地手段 |
| 外部叠加 | Lossless Scaling 一类 | 反作弊游戏的默认替代 |

具体成员、当前能力边界、当前价格与官方口径都**不写死**，每次运行现场检索。

## 安全护栏

- 联网或带反作弊的游戏**默认拒绝注入**，只推荐零注入方案。玩家坚持才放行，且绝不规避反作弊、绝不自动禁用或改名反作弊组件。
- 部署完**必须先问玩家**同不同意运行游戏。验证分三级：文件级（默认）／启动游戏看闪退、确认代理 DLL 真被加载、读插件日志／外部帧时间采集（可选，默认不做）。报告必须写明做到了哪一级。
- 只从官方仓库 Releases 或官方 Nexus 页下载；拒绝第三方 manager、client、一键包与假冒官网；有校验和必校验。
- 不覆盖游戏或他人 mod 的 DLL；`dxgi.dll` 这类抢手文件名冲突时，换名、侧载，或问玩家。
- 全程可回滚：清单记录每个新增、替换、改名的文件与配置改动，卸载是一条命令。

## 目录

```
gaming-boost-skill/
├── SKILL.md                      # 主入口：硬护栏、Phase 0–8、通道、验证分级、references 索引
├── references/                   # 检索任务清单 + 稳定流程（不是事实表）
│   ├── tools.md                  # 四款工具「必须现场核实的问题」+ 官方源 + 判据
│   ├── decision-matrix.md        # 能力可用性矩阵 → 推导规则 → 每栈待确认旋钮
│   ├── risk-gate.md              # 联网/反作弊判定、证据源、分级、override 协议、严禁事项
│   ├── alternatives.md           # 零注入 / 专用 mod / 外部叠加 的发现任务与判据
│   ├── playbooks.md              # 各栈部署流程 + plan.json schema + 脚本调用速查
│   ├── verify-rollback.md        # 三级验证判据、清单字段、回滚方法
│   └── pitfalls.md               # 稳定原理型坑 + 版本相关型检索线索
├── scripts/
│   ├── probe.ps1 / probe.sh              # 主机画像 → probe.json
│   ├── find-game.ps1 / find-game.sh      # 定位游戏目录、exe、位数、占用与反作弊痕迹 → game.json
│   ├── install.ps1 / install.sh          # 事务性部署：预检 → 备份 → 执行 → 写清单，失败自动回滚
│   └── uninstall.ps1 / uninstall.sh      # 按清单精确回滚
└── assets/readme/                 # 首屏横幅与图标
```

## 运行前提

- **agent 侧**：必须能联网，Phase 3 是强制的。
- **目标机**：Windows 用自带的 PowerShell 5.1 即可（不需要 PowerShell 7，不装模块）；Linux / SteamOS 需要 bash、coreutils、`sha256sum`，读写 JSON 需要 `jq` 或 `python3`（两者都无时脚本会提示并以退出码 2 结束）。
- 目标机与跑 agent 的机器可以不是同一台。

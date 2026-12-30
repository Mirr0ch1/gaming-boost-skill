<#
.SYNOPSIS
    install.ps1 —— 按 plan.json 事务性部署帧率插件，写 manifest.json。

.DESCRIPTION
    用途：Skill Phase 6「部署」的执行器。读取 plan.json，逐条执行 operations（mkdir / copy / rename / ini-set），
    改动前先备份到 backupDir，全部成功后写 manifest.json；任何一步失败按已记录的操作逐条回滚并以非零退出码结束。

    运行环境：Windows PowerShell 5.1（Win10/11 自带），无外部依赖。

    参数：
      -PlanFile       plan.json 路径（必填）。
      -ManifestFile   manifest.json 输出路径；省略时写到 plan.json 同目录的 manifest.json。
                      若显式给出相对路径，则相对当前目录。
      -WhatIf         只做校验并打印将执行的步骤，不修改任何文件（不备份、不写 manifest）。

    退出码：
      0 = 成功（或 -WhatIf 校验通过）
      1 = 执行失败（已按记录回滚）
      2 = plan 校验 / 预检拒绝（未做任何改动）

    plan.json 约定（共享契约）：
      stack: mfg-standalone | mfg-optiscaler-plugin | optiscaler | luma | hsf | none
      tool:  {name, version, source, sha256}
      game:  {exeDir}；可选透传字段 name / store / appId / exe 用于填 manifest.game
      operations: [{op:"mkdir", path},
                   {op:"copy", from, to, sha256, [replace]},
                   {op:"rename", from, to},
                   {op:"ini-set", file, section, key, value}]
      backupDir: 备份目录（绝对路径，或相对 plan.json 所在目录）；留空默认 plan.json 同目录下 backup
      riskOverride: null 或对象；非 null 时必须含确认时间与说明（见下），字段原样写入 manifest

    riskOverride 校验（非 null 时）：
      - 时间戳：acknowledgedAt 或 decidedAt，至少一个非空；
      - 说明：note 或 userStatement，至少一个非空；
      - 若 granted 存在且为 false，拒绝执行；
      - 校验通过后整个对象原样写入 manifest.riskOverride，不裁剪字段。

    安全约束：
      - copy / rename / mkdir / ini-set 的目标路径一律相对 game.exeDir；绝对路径、含 ':'、含 '..' 的路径一律拒绝；
        解析后必须仍在 game.exeDir 之内（backupDir 除外）。
      - copy 目标已存在时必须显式带 "replace": true；否则拒绝（绝不覆盖游戏或他人 mod 的 DLL）。
      - 给了 sha256 的 copy 在预检与执行时都校验，不符立即中止。
      - 新建的目录也以 {"action":"add", path:"相对目录"} 记录进 manifest.files，供 uninstall.ps1 清理空目录。
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
param(
    [Parameter(Mandatory = $true)]
    [string]$PlanFile,
    [string]$ManifestFile = ''
)

$ErrorActionPreference = 'Stop'

# ---------- 全局状态 ----------
$script:RollbackStack = New-Object System.Collections.ArrayList
$script:BackedUp = @{}
$script:IniBackedUp = @{}
$script:ManifestFiles = New-Object System.Collections.ArrayList
$script:ManifestRenames = New-Object System.Collections.ArrayList
$script:ManifestConfig = New-Object System.Collections.ArrayList

function Stop-WithError {
    param([string]$Message, [int]$ExitCode = 1)
    Write-Host "[错误] $Message"
    Write-Error -Message $Message -ErrorAction Continue
    exit $ExitCode
}

function Get-ObjectPropertyValue {
    param($Object, [string]$Name)
    if ($null -eq $Object) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

function Get-FileSha256Lower {
    param([string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Test-HasDotDotSegment {
    param([string]$RelativePath)
    $parts = $RelativePath -split '[\\/]'
    foreach ($part in $parts) {
        if ($part -eq '..') { return $true }
    }
    return $false
}

function Get-RelativeFromRoot {
    param([string]$RootFull, [string]$FullPath)
    $rootWithSep = $RootFull.TrimEnd('\') + '\'
    if ($FullPath.StartsWith($rootWithSep, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $FullPath.Substring($rootWithSep.Length)
    }
    return $FullPath
}

# 把相对 game.exeDir 的路径解析为绝对路径；拒绝绝对路径、':'、'..'、越界。
function Resolve-GameRelativePath {
    param([string]$RootFull, [string]$RelativePath, [string]$Label)
    if ([string]::IsNullOrWhiteSpace($RelativePath)) { throw "$Label 路径为空" }
    if ([System.IO.Path]::IsPathRooted($RelativePath)) { throw "$Label 必须是相对 game.exeDir 的路径，拒绝绝对路径: $RelativePath" }
    if ($RelativePath.StartsWith('\') -or $RelativePath.StartsWith('/')) { throw "$Label 必须是相对路径: $RelativePath" }
    if ($RelativePath.Contains(':')) { throw "$Label 含非法字符 ':': $RelativePath" }
    if (Test-HasDotDotSegment -RelativePath $RelativePath) { throw "$Label 含路径穿越 '..'，拒绝: $RelativePath" }
    $cleanRel = $RelativePath.TrimEnd('\', '/')
    if ([string]::IsNullOrWhiteSpace($cleanRel)) { throw "$Label 路径无效: $RelativePath" }
    $rootTrim = $RootFull.TrimEnd('\')
    $full = [System.IO.Path]::GetFullPath((Join-Path $rootTrim $cleanRel))
    if ($full -ieq $rootTrim) { throw "$Label 不能指向 game.exeDir 本身: $RelativePath" }
    $rootWithSep = $rootTrim + '\'
    if (-not $full.StartsWith($rootWithSep, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "$Label 解析后越出 game.exeDir，拒绝: $RelativePath"
    }
    return $full
}

# 解析 plan 中的绝对路径 / 相对 plan.json 目录的路径（用于 copy.from 与 backupDir）。
function Resolve-PlanRelativePath {
    param([string]$PlanDir, [string]$PathValue)
    if ([System.IO.Path]::IsPathRooted($PathValue)) {
        return [System.IO.Path]::GetFullPath($PathValue)
    }
    return [System.IO.Path]::GetFullPath((Join-Path $PlanDir $PathValue))
}

# 备份文件到 backupDir（保留相对路径结构），同一相对路径只备份一次。
function Backup-FileToDir {
    param([string]$FullPath, [string]$RelPath, [string]$BackupDirFull)
    $key = $RelPath.ToLowerInvariant()
    if ($script:BackedUp.ContainsKey($key)) { return $script:BackedUp[$key] }
    $backupPath = Join-Path $BackupDirFull $RelPath
    $parent = Split-Path -Parent $backupPath
    if (-not [string]::IsNullOrWhiteSpace($parent) -and -not (Test-Path -LiteralPath $parent -PathType Container)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    [System.IO.File]::Copy($FullPath, $backupPath, $true)
    $script:BackedUp[$key] = $backupPath
    return $backupPath
}

# 确保目录存在（仅 game.exeDir 之下）；新建的目录记入回滚栈与 manifest.files。
function Ensure-GameDirectory {
    param([string]$TargetDirFull, [string]$RootFull)
    $created = New-Object System.Collections.ArrayList
    $rootTrim = $RootFull.TrimEnd('\')
    $targetTrim = $TargetDirFull.TrimEnd('\')
    if ($targetTrim -ieq $rootTrim) { return $created }
    if (-not $targetTrim.StartsWith($rootTrim + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "目录越出 game.exeDir: $TargetDirFull"
    }
    $missing = New-Object System.Collections.ArrayList
    $cursor = $targetTrim
    while ($cursor.Length -gt $rootTrim.Length) {
        if (Test-Path -LiteralPath $cursor -PathType Container) { break }
        if (Test-Path -LiteralPath $cursor -PathType Leaf) { throw "目录路径被同名文件占用: $cursor" }
        [void]$missing.Insert(0, $cursor)
        $parent = Split-Path -Parent $cursor
        if ([string]::IsNullOrWhiteSpace($parent)) { break }
        $parentTrim = $parent.TrimEnd('\')
        if ($parentTrim -ieq $cursor) { break }
        $cursor = $parentTrim
    }
    foreach ($dir in $missing) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        $rel = Get-RelativeFromRoot -RootFull $rootTrim -FullPath $dir
        [void]$script:RollbackStack.Add(@{ Kind = 'rmdir'; Path = $dir })
        [void]$script:ManifestFiles.Add(@{ action = 'add'; path = $rel; sha256 = ''; backup = '' })
        [void]$created.Add($dir)
        Write-Host "[mkdir] 新建目录 $rel"
    }
    return $created
}

# 读取文本并识别 BOM（保持原编码写回）。
function Read-TextWithEncoding {
    param([string]$Path)
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $encoding = New-Object System.Text.UTF8Encoding($false)
    $start = 0
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        $encoding = New-Object System.Text.UTF8Encoding($true)
        $start = 3
    } elseif ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) {
        $encoding = New-Object System.Text.UnicodeEncoding($false, $true)
        $start = 2
    }
    $text = $encoding.GetString($bytes, $start, $bytes.Length - $start)
    return @{ Text = $text; Encoding = $encoding }
}

# 设置 ini 的 [Section] Key=Value；返回 @{ Existed; OldValue }（键不存在时 OldValue 为 $null）。
function Set-IniValue {
    param([string]$FilePath, [string]$Section, [string]$Key, [string]$Value)
    $data = Read-TextWithEncoding -Path $FilePath
    $text = $data.Text
    $newline = "`r`n"
    if (($text -notmatch "`r`n") -and ($text -match "`n")) { $newline = "`n" }

    $raw = $text -split "\r\n|\n|\r"
    $trailing = $false
    if ($raw.Length -gt 0 -and $raw[$raw.Length - 1] -eq '') {
        $trailing = $true
        if ($raw.Length -eq 1) { $raw = @() } else { $raw = $raw[0..($raw.Length - 2)] }
    }
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($l in $raw) { $lines.Add($l) }

    $sectionHeaderIdx = -1
    $sectionEndIdx = $lines.Count - 1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $t = $lines[$i].Trim()
        if ($t -match '^\[(.+)\]$') {
            if ($sectionHeaderIdx -ge 0) {
                $sectionEndIdx = $i - 1
                break
            }
            $headerName = $matches[1].Trim()
            if ($headerName -ieq $Section) { $sectionHeaderIdx = $i }
        }
    }

    $keyPattern = '^\s*' + [regex]::Escape($Key) + '\s*='
    $existed = $false
    $oldValue = $null

    if ($sectionHeaderIdx -ge 0) {
        $foundKeyIdx = -1
        for ($i = $sectionHeaderIdx + 1; $i -le $sectionEndIdx; $i++) {
            if ($lines[$i] -match $keyPattern) { $foundKeyIdx = $i; break }
        }
        if ($foundKeyIdx -ge 0) {
            $oldLine = $lines[$foundKeyIdx]
            $eq = $oldLine.IndexOf('=')
            $oldValue = $oldLine.Substring($eq + 1).Trim()
            $lines[$foundKeyIdx] = $Key + '=' + $Value
            $existed = $true
        } else {
            $insertAt = $sectionHeaderIdx + 1
            for ($i = $sectionHeaderIdx + 1; $i -le $sectionEndIdx; $i++) {
                if ($lines[$i].Trim() -ne '') { $insertAt = $i + 1 }
            }
            $lines.Insert($insertAt, ($Key + '=' + $Value))
        }
    } else {
        if ($lines.Count -gt 0 -and $lines[$lines.Count - 1].Trim() -ne '') { $lines.Add('') }
        $lines.Add('[' + $Section + ']')
        $lines.Add($Key + '=' + $Value)
    }

    $outText = [string]::Join($newline, $lines.ToArray())
    if ($trailing -or $lines.Count -gt 0) { $outText = $outText + $newline }
    [System.IO.File]::WriteAllText($FilePath, $outText, $data.Encoding)
    return @{ Existed = $existed; OldValue = $oldValue }
}

# 失败回滚：逆序执行已记录的动作。
function Invoke-Rollback {
    if ($script:RollbackStack.Count -eq 0) {
        Write-Host '[回滚] 没有需要回滚的操作。'
        return
    }
    for ($i = $script:RollbackStack.Count - 1; $i -ge 0; $i--) {
        $a = $script:RollbackStack[$i]
        try {
            if ($a.Kind -eq 'delete') {
                if (Test-Path -LiteralPath $a.Path -PathType Leaf) {
                    Remove-Item -LiteralPath $a.Path -Force
                    Write-Host "[回滚] 删除新增文件 $($a.Path)"
                }
            } elseif ($a.Kind -eq 'replace') {
                if (Test-Path -LiteralPath $a.Backup -PathType Leaf) {
                    [System.IO.File]::Copy($a.Backup, $a.Path, $true)
                    Write-Host "[回滚] 还原文件 $($a.Path) <- $($a.Backup)"
                } else {
                    Write-Warning "[回滚] 备份丢失，无法还原 $($a.Path)（备份: $($a.Backup)）"
                }
            } elseif ($a.Kind -eq 'rename') {
                if ((Test-Path -LiteralPath $a.To -PathType Leaf) -and (-not (Test-Path -LiteralPath $a.From))) {
                    [System.IO.File]::Move($a.To, $a.From)
                    Write-Host "[回滚] 逆向重命名 $($a.To) -> $($a.From)"
                } else {
                    Write-Warning "[回滚] 无法逆向重命名 $($a.To) -> $($a.From)（状态不符合预期）"
                }
            } elseif ($a.Kind -eq 'rmdir') {
                if (Test-Path -LiteralPath $a.Path -PathType Container) {
                    $children = @(Get-ChildItem -LiteralPath $a.Path -Force -ErrorAction SilentlyContinue)
                    if ($children.Count -eq 0) {
                        Remove-Item -LiteralPath $a.Path -Force
                        Write-Host "[回滚] 删除新建目录 $($a.Path)"
                    }
                }
            }
        } catch {
            Write-Warning "[回滚] 回滚步骤失败（$($a.Kind) $($a.Path)）: $($_.Exception.Message)"
        }
    }
}

# 在 exeDir 下找一个默认 exe（供 manifest.game.exe 留空时填充）。
function Find-DefaultExe {
    param([string]$ExeDirFull)
    $best = ''
    $bestScore = -1
    try {
        $files = @(Get-ChildItem -LiteralPath $ExeDirFull -Filter '*.exe' -Recurse -File -ErrorAction SilentlyContinue)
        foreach ($f in $files) {
            $lowerName = $f.Name.ToLowerInvariant()
            if ($lowerName -eq 'steam.exe' -or $lowerName -eq 'epicgameslauncher.exe' -or $lowerName -eq 'galaxy64.exe') { continue }
            if ($lowerName -like '*launcher*') { continue }
            $rel = Get-RelativeFromRoot -RootFull $ExeDirFull -FullPath $f.FullName
            $lowerRel = $rel.ToLowerInvariant()
            $score = 0
            if ($lowerRel -like 'binaries\win64\*' -or $lowerRel -like '*\binaries\win64\*') { $score += 30 }
            if ($lowerName -like '*shipping.exe') { $score += 25 }
            if ($lowerRel -notmatch '\\') { $score += 2 }
            if ($score -gt $bestScore) { $bestScore = $score; $best = $f.FullName }
        }
    } catch { }
    return $best
}

# =====================================================================
# 1. 读取 plan.json
# =====================================================================
if (-not (Test-Path -LiteralPath $PlanFile -PathType Leaf)) {
    Stop-WithError "plan 文件不存在: $PlanFile" 2
}
try {
    $planFull = (Resolve-Path -LiteralPath $PlanFile).Path
} catch {
    Stop-WithError "无法解析 plan 文件路径: $($_.Exception.Message)" 2
}
$planDir = Split-Path -Parent $planFull

try {
    $plan = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($planFull))
} catch {
    Stop-WithError "plan.json 不是有效 JSON: $($_.Exception.Message)" 2
}
if ($null -eq $plan) { Stop-WithError 'plan.json 内容为空' 2 }

# manifest 输出路径
if ([string]::IsNullOrWhiteSpace($ManifestFile)) {
    $manifestFull = Join-Path $planDir 'manifest.json'
} elseif ([System.IO.Path]::IsPathRooted($ManifestFile)) {
    $manifestFull = [System.IO.Path]::GetFullPath($ManifestFile)
} else {
    $manifestFull = [System.IO.Path]::GetFullPath((Join-Path (Get-Location).Path $ManifestFile))
}

# =====================================================================
# 2. 校验 plan 字段（任何不符 → 退出码 2，未做任何改动）
# =====================================================================
$allowedStacks = @('mfg-standalone', 'mfg-optiscaler-plugin', 'optiscaler', 'luma', 'hsf', 'none')
$stack = ''
if ($null -ne (Get-ObjectPropertyValue $plan 'stack')) { $stack = [string](Get-ObjectPropertyValue $plan 'stack') }
if ($allowedStacks -notcontains $stack) {
    Stop-WithError "plan.stack 非法: '$stack'（允许值: $($allowedStacks -join ', ')）" 2
}

$toolObj = Get-ObjectPropertyValue $plan 'tool'
if ($null -eq $toolObj) { Stop-WithError 'plan.tool 缺失' 2 }
$toolName = [string](Get-ObjectPropertyValue $toolObj 'name')
$toolVersion = [string](Get-ObjectPropertyValue $toolObj 'version')
$toolSource = [string](Get-ObjectPropertyValue $toolObj 'source')
$toolSha = ''
if ($null -ne (Get-ObjectPropertyValue $toolObj 'sha256')) { $toolSha = [string](Get-ObjectPropertyValue $toolObj 'sha256') }
if ([string]::IsNullOrWhiteSpace($toolName) -or [string]::IsNullOrWhiteSpace($toolVersion) -or [string]::IsNullOrWhiteSpace($toolSource)) {
    Stop-WithError 'plan.tool 必须包含非空的 name / version / source' 2
}

$gameObj = Get-ObjectPropertyValue $plan 'game'
if ($null -eq $gameObj) { Stop-WithError 'plan.game 缺失' 2 }
$exeDirRaw = [string](Get-ObjectPropertyValue $gameObj 'exeDir')
if ([string]::IsNullOrWhiteSpace($exeDirRaw)) { Stop-WithError 'plan.game.exeDir 缺失或为空' 2 }
if (-not (Test-Path -LiteralPath $exeDirRaw -PathType Container)) {
    Stop-WithError "plan.game.exeDir 不存在或不是目录: $exeDirRaw" 2
}
$exeDirFull = (Resolve-Path -LiteralPath $exeDirRaw).Path.TrimEnd('\')

$exeFound = @(Get-ChildItem -LiteralPath $exeDirFull -Filter '*.exe' -File -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1)
if ($exeFound.Count -eq 0) {
    Stop-WithError "plan.game.exeDir 下没有任何 .exe 文件，拒绝部署: $exeDirFull" 2
}

# riskOverride：null 或带确认时间 + 说明的对象
$riskOverride = Get-ObjectPropertyValue $plan 'riskOverride'
if ($null -ne $riskOverride) {
    $grantedVal = Get-ObjectPropertyValue $riskOverride 'granted'
    if ($null -ne $grantedVal) {
        $grantedBool = $false
        if ($grantedVal -is [bool]) { $grantedBool = $grantedVal }
        elseif ([string]$grantedVal -ieq 'true') { $grantedBool = $true }
        if (-not $grantedBool) {
            Stop-WithError 'plan.riskOverride.granted 为 false，用户未确认风险，拒绝部署' 2
        }
    }
    $ackAt = [string](Get-ObjectPropertyValue $riskOverride 'acknowledgedAt')
    if ([string]::IsNullOrWhiteSpace($ackAt)) { $ackAt = [string](Get-ObjectPropertyValue $riskOverride 'decidedAt') }
    $noteText = [string](Get-ObjectPropertyValue $riskOverride 'note')
    if ([string]::IsNullOrWhiteSpace($noteText)) { $noteText = [string](Get-ObjectPropertyValue $riskOverride 'userStatement') }
    if ([string]::IsNullOrWhiteSpace($ackAt) -or [string]::IsNullOrWhiteSpace($noteText)) {
        Stop-WithError 'plan.riskOverride 非 null 时必须包含确认时间（acknowledgedAt 或 decidedAt）与说明（note 或 userStatement）' 2
    }
}

$opsProp = $plan.PSObject.Properties['operations']
if ($null -eq $opsProp -or $null -eq $opsProp.Value) { Stop-WithError 'plan.operations 缺失' 2 }
$rawOps = @($opsProp.Value)
if ($stack -eq 'none' -and $rawOps.Count -gt 0) {
    Stop-WithError 'plan.stack 为 none 时不应包含 operations' 2
}

# backupDir
$backupDirValue = ''
if ($null -ne (Get-ObjectPropertyValue $plan 'backupDir')) { $backupDirValue = [string](Get-ObjectPropertyValue $plan 'backupDir') }
if ([string]::IsNullOrWhiteSpace($backupDirValue)) {
    $backupDirFull = Join-Path $planDir 'backup'
} else {
    $backupDirFull = Resolve-PlanRelativePath -PlanDir $planDir -PathValue $backupDirValue
}
if ($backupDirFull.TrimEnd('\') -ieq $exeDirFull) {
    Stop-WithError "plan.backupDir 不能等于 game.exeDir: $backupDirFull" 2
}

# =====================================================================
# 3. 预检与规范化 operations（全部通过后才开始改文件）
# =====================================================================
$plannedOps = New-Object System.Collections.ArrayList
$plannedTargets = @{}   # 相对路径小写 -> 由前面操作创建/写入的目标

for ($i = 0; $i -lt $rawOps.Count; $i++) {
    $raw = $rawOps[$i]
    $opName = ''
    if ($null -ne $raw) { $opName = [string](Get-ObjectPropertyValue $raw 'op') }
    $label = "operations[$i] ($opName)"

    if ($opName -eq 'mkdir') {
        $rel = [string](Get-ObjectPropertyValue $raw 'path')
        $full = $null
        try { $full = Resolve-GameRelativePath -RootFull $exeDirFull -RelativePath $rel -Label $label }
        catch { Stop-WithError $_.Exception.Message 2 }
        if (Test-Path -LiteralPath $full -PathType Leaf) {
            Stop-WithError "$label mkdir 目标位置已存在同名文件: $rel" 2
        }
        $relNorm = Get-RelativeFromRoot -RootFull $exeDirFull -FullPath $full
        [void]$plannedOps.Add(@{ op = 'mkdir'; full = $full; rel = $relNorm; label = $label })
    } elseif ($opName -eq 'copy') {
        $fromRaw = [string](Get-ObjectPropertyValue $raw 'from')
        $toRaw = [string](Get-ObjectPropertyValue $raw 'to')
        $shaRaw = ''
        if ($null -ne (Get-ObjectPropertyValue $raw 'sha256')) { $shaRaw = [string](Get-ObjectPropertyValue $raw 'sha256') }
        $replace = $false
        $replaceVal = Get-ObjectPropertyValue $raw 'replace'
        if ($null -ne $replaceVal) {
            if ($replaceVal -is [bool]) { $replace = $replaceVal }
            elseif ([string]$replaceVal -ieq 'true') { $replace = $true }
            elseif ([string]$replaceVal -ieq 'false') { $replace = $false }
            else { Stop-WithError "$label replace 字段必须是布尔值" 2 }
        }
        if ([string]::IsNullOrWhiteSpace($fromRaw)) { Stop-WithError "$label 缺少 from" 2 }
        if ([string]::IsNullOrWhiteSpace($toRaw)) { Stop-WithError "$label 缺少 to" 2 }
        $fromFull = Resolve-PlanRelativePath -PlanDir $planDir -PathValue $fromRaw
        if (-not (Test-Path -LiteralPath $fromFull -PathType Leaf)) {
            Stop-WithError "$label copy 源文件不存在: $fromFull" 2
        }
        $toFull = $null
        try { $toFull = Resolve-GameRelativePath -RootFull $exeDirFull -RelativePath $toRaw -Label $label }
        catch { Stop-WithError $_.Exception.Message 2 }
        if ($toFull -ieq $fromFull) { Stop-WithError "$label copy 的源与目标相同: $toRaw" 2 }
        if (Test-Path -LiteralPath $toFull -PathType Container) {
            Stop-WithError "$label 目标已是目录，拒绝覆盖: $toRaw" 2
        }
        $toRel = Get-RelativeFromRoot -RootFull $exeDirFull -FullPath $toFull
        $targetKey = $toRel.ToLowerInvariant()
        if ($plannedTargets.ContainsKey($targetKey)) {
            Stop-WithError "$label 目标与前面的操作冲突，拒绝: $toRel" 2
        }
        $targetExists = Test-Path -LiteralPath $toFull -PathType Leaf
        if ($targetExists -and (-not $replace)) {
            Stop-WithError "$label 目标文件已存在且未声明 replace=true，拒绝覆盖: $toRel" 2
        }
        $fromHash = Get-FileSha256Lower -Path $fromFull
        $expectedSha = ''
        if (-not [string]::IsNullOrWhiteSpace($shaRaw)) {
            $expectedSha = $shaRaw.ToLowerInvariant()
            if ($fromHash -ne $expectedSha) {
                Stop-WithError "$label sha256 校验失败: 期望 $expectedSha，实际 $fromHash（$fromFull）" 2
            }
        }
        $plannedTargets[$targetKey] = $true
        [void]$plannedOps.Add(@{
            op = 'copy'; fromFull = $fromFull; toFull = $toFull; toRel = $toRel
            replace = $replace; expectedSha = $expectedSha; label = $label
        })
    } elseif ($opName -eq 'rename') {
        $fromRelRaw = [string](Get-ObjectPropertyValue $raw 'from')
        $toRelRaw = [string](Get-ObjectPropertyValue $raw 'to')
        $fromFull = $null
        $toFull = $null
        try { $fromFull = Resolve-GameRelativePath -RootFull $exeDirFull -RelativePath $fromRelRaw -Label "$label from" }
        catch { Stop-WithError $_.Exception.Message 2 }
        try { $toFull = Resolve-GameRelativePath -RootFull $exeDirFull -RelativePath $toRelRaw -Label "$label to" }
        catch { Stop-WithError $_.Exception.Message 2 }
        if ($fromFull -ieq $toFull) { Stop-WithError "$label rename 源与目标相同: $fromRelRaw" 2 }
        $fromRel = Get-RelativeFromRoot -RootFull $exeDirFull -FullPath $fromFull
        $toRel = Get-RelativeFromRoot -RootFull $exeDirFull -FullPath $toFull
        $fromKey = $fromRel.ToLowerInvariant()
        $toKey = $toRel.ToLowerInvariant()
        if (Test-Path -LiteralPath $toFull) {
            Stop-WithError "$label rename 目标已存在，拒绝: $toRel" 2
        }
        if ($plannedTargets.ContainsKey($toKey)) {
            Stop-WithError "$label rename 目标与前面的操作冲突，拒绝: $toRel" 2
        }
        if (Test-Path -LiteralPath $fromFull -PathType Container) {
            Stop-WithError "$label rename 源是目录，不支持: $fromRel" 2
        }
        $fromExists = Test-Path -LiteralPath $fromFull -PathType Leaf
        if (-not $fromExists -and (-not $plannedTargets.ContainsKey($fromKey))) {
            Stop-WithError "$label rename 源不存在: $fromRel" 2
        }
        $plannedTargets[$toKey] = $true
        [void]$plannedOps.Add(@{ op = 'rename'; fromFull = $fromFull; toFull = $toFull; fromRel = $fromRel; toRel = $toRel; label = $label })
    } elseif ($opName -eq 'ini-set') {
        $fileRaw = [string](Get-ObjectPropertyValue $raw 'file')
        $section = [string](Get-ObjectPropertyValue $raw 'section')
        $iniKey = [string](Get-ObjectPropertyValue $raw 'key')
        if ([string]::IsNullOrWhiteSpace($section)) { Stop-WithError "$label 缺少 section" 2 }
        if ([string]::IsNullOrWhiteSpace($iniKey)) { Stop-WithError "$label 缺少 key" 2 }
        if ($null -eq (Get-ObjectPropertyValue $raw 'value')) { Stop-WithError "$label 缺少 value" 2 }
        $iniValue = [string](Get-ObjectPropertyValue $raw 'value')
        $fileFull = $null
        try { $fileFull = Resolve-GameRelativePath -RootFull $exeDirFull -RelativePath $fileRaw -Label $label }
        catch { Stop-WithError $_.Exception.Message 2 }
        $fileRel = Get-RelativeFromRoot -RootFull $exeDirFull -FullPath $fileFull
        $fileKey = $fileRel.ToLowerInvariant()
        if (Test-Path -LiteralPath $fileFull -PathType Container) {
            Stop-WithError "$label ini-set 目标是目录: $fileRel" 2
        }
        if (-not (Test-Path -LiteralPath $fileFull -PathType Leaf)) {
            if (-not $plannedTargets.ContainsKey($fileKey)) {
                Stop-WithError "$label ini-set 文件不存在: $fileRel" 2
            }
        }
        [void]$plannedOps.Add(@{
            op = 'ini-set'; fileFull = $fileFull; fileRel = $fileRel
            section = $section; key = $iniKey; value = $iniValue; label = $label
        })
    } else {
        Stop-WithError "$label 未知操作类型（允许: mkdir / copy / rename / ini-set）" 2
    }
}

Write-Host "[install] 预检通过：stack=$stack，操作数=$($plannedOps.Count)，目标目录=$exeDirFull"
Write-Host "[install] manifest 将写入: $manifestFull"
Write-Host "[install] 备份目录: $backupDirFull"

# =====================================================================
# 4. 执行（事务性；任何异常回滚）
# =====================================================================
try {
    foreach ($p in $plannedOps) {
        if ($p.op -eq 'mkdir') {
            if (Test-Path -LiteralPath $p.full -PathType Container) {
                Write-Host "[mkdir] 已存在，跳过 $($p.rel)"
            } else {
                if ($PSCmdlet.ShouldProcess($p.full, '创建目录')) {
                    [void](Ensure-GameDirectory -TargetDirFull $p.full -RootFull $exeDirFull)
                }
            }
        } elseif ($p.op -eq 'copy') {
            if ($PSCmdlet.ShouldProcess($p.toFull, '复制文件')) {
                $targetExistsNow = Test-Path -LiteralPath $p.toFull -PathType Leaf
                if ($targetExistsNow -and (-not $p.replace)) {
                    throw "copy 目标在执行时已存在且未声明 replace=true: $($p.toRel)"
                }
                $srcHashNow = Get-FileSha256Lower -Path $p.fromFull
                if (-not [string]::IsNullOrWhiteSpace($p.expectedSha) -and $srcHashNow -ne $p.expectedSha) {
                    throw "copy 源在预检后发生变化，sha256 不再匹配: $($p.fromFull)"
                }
                $parentDir = Split-Path -Parent $p.toFull
                if (-not [string]::IsNullOrWhiteSpace($parentDir)) {
                    [void](Ensure-GameDirectory -TargetDirFull $parentDir -RootFull $exeDirFull)
                }
                if ($targetExistsNow) {
                    $backupPath = Backup-FileToDir -FullPath $p.toFull -RelPath $p.toRel -BackupDirFull $backupDirFull
                    [System.IO.File]::Copy($p.fromFull, $p.toFull, $true)
                    [void]$script:RollbackStack.Add(@{ Kind = 'replace'; Path = $p.toFull; Backup = $backupPath })
                    [void]$script:ManifestFiles.Add(@{ action = 'replace'; path = $p.toRel; sha256 = $srcHashNow; backup = $backupPath })
                    Write-Host "[copy] 替换 $($p.toRel)（原文件已备份到 $backupPath）"
                } else {
                    [System.IO.File]::Copy($p.fromFull, $p.toFull, $false)
                    [void]$script:RollbackStack.Add(@{ Kind = 'delete'; Path = $p.toFull })
                    [void]$script:ManifestFiles.Add(@{ action = 'add'; path = $p.toRel; sha256 = $srcHashNow; backup = '' })
                    Write-Host "[copy] 新增 $($p.toRel)（sha256 $srcHashNow）"
                }
                $copiedHash = Get-FileSha256Lower -Path $p.toFull
                if ($copiedHash -ne $srcHashNow) {
                    throw "复制后校验失败: $($p.toRel)"
                }
            }
        } elseif ($p.op -eq 'rename') {
            if ($PSCmdlet.ShouldProcess($p.fromFull, "重命名到 $($p.toRel)")) {
                if (-not (Test-Path -LiteralPath $p.fromFull -PathType Leaf)) {
                    throw "rename 源在执行时不存在: $($p.fromRel)"
                }
                if (Test-Path -LiteralPath $p.toFull) {
                    throw "rename 目标在执行时已存在: $($p.toRel)"
                }
                $parentDir = Split-Path -Parent $p.toFull
                if (-not [string]::IsNullOrWhiteSpace($parentDir)) {
                    [void](Ensure-GameDirectory -TargetDirFull $parentDir -RootFull $exeDirFull)
                }
                $backupPath = Backup-FileToDir -FullPath $p.fromFull -RelPath $p.fromRel -BackupDirFull $backupDirFull
                [System.IO.File]::Move($p.fromFull, $p.toFull)
                [void]$script:RollbackStack.Add(@{ Kind = 'rename'; From = $p.fromFull; To = $p.toFull })
                [void]$script:ManifestRenames.Add(@{ from = $p.fromRel; to = $p.toRel })
                Write-Host "[rename] $($p.fromRel) -> $($p.toRel)（原文件已备份到 $backupPath）"
            }
        } elseif ($p.op -eq 'ini-set') {
            if (-not (Test-Path -LiteralPath $p.fileFull -PathType Leaf)) {
                throw "ini 文件在执行时不存在: $($p.fileRel)"
            }
            if ($PSCmdlet.ShouldProcess($p.fileFull, "设置 [$($p.section)] $($p.key)=$($p.value)")) {
                $fileKey = $p.fileFull.ToLowerInvariant()
                if (-not $script:IniBackedUp.ContainsKey($fileKey)) {
                    $backupPath = Backup-FileToDir -FullPath $p.fileFull -RelPath $p.fileRel -BackupDirFull $backupDirFull
                    $script:IniBackedUp[$fileKey] = $backupPath
                    [void]$script:RollbackStack.Add(@{ Kind = 'replace'; Path = $p.fileFull; Backup = $backupPath })
                }
                $res = Set-IniValue -FilePath $p.fileFull -Section $p.section -Key $p.key -Value $p.value
                [void]$script:ManifestConfig.Add(@{ file = $p.fileRel; section = $p.section; key = $p.key; from = $res.OldValue; to = $p.value })
                Write-Host "[ini-set] $($p.fileRel) [$($p.section)] $($p.key): '$($res.OldValue)' -> '$($p.value)'"
            }
        }
    }

    # ---------- 写 manifest.json ----------
    $gameName = [string](Get-ObjectPropertyValue $gameObj 'name')
    $gameStore = [string](Get-ObjectPropertyValue $gameObj 'store')
    $gameAppId = [string](Get-ObjectPropertyValue $gameObj 'appId')
    $gameExe = [string](Get-ObjectPropertyValue $gameObj 'exe')
    if ([string]::IsNullOrWhiteSpace($gameExe)) { $gameExe = Find-DefaultExe -ExeDirFull $exeDirFull }

    $hostObj = Get-ObjectPropertyValue $plan 'host'
    $hostOs = ''
    $hostGpu = ''
    $hostDriver = ''
    if ($null -ne $hostObj) {
        $hostOs = [string](Get-ObjectPropertyValue $hostObj 'os')
        $hostGpu = [string](Get-ObjectPropertyValue $hostObj 'gpu')
        $hostDriver = [string](Get-ObjectPropertyValue $hostObj 'driver')
    } else {
        try {
            $osInfo = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
            $hostOs = ([string]$osInfo.Caption).Trim() + ' ' + [string]$osInfo.Version + ' build ' + [string]$osInfo.BuildNumber
        } catch { $hostOs = '' }
        try {
            $vcs = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop)
            $names = New-Object System.Collections.ArrayList
            $drivers = New-Object System.Collections.ArrayList
            foreach ($vc in $vcs) {
                if ($null -ne $vc.Name) { [void]$names.Add([string]$vc.Name) }
                if ($null -ne $vc.DriverVersion) { [void]$drivers.Add([string]$vc.DriverVersion) }
            }
            $hostGpu = ($names.ToArray() -join '; ')
            $hostDriver = ($drivers.ToArray() -join '; ')
        } catch {
            $hostGpu = ''
            $hostDriver = ''
        }
    }

    $notes = [string](Get-ObjectPropertyValue $plan 'notes')

    $manifestObj = [ordered]@{
        schema       = 1
        installedAt  = (Get-Date).ToString('o')
        stack        = $stack
        tool         = [ordered]@{ name = $toolName; version = $toolVersion; source = $toolSource; sha256 = $toolSha }
        game         = [ordered]@{ name = $gameName; store = $gameStore; appId = $gameAppId; exeDir = $exeDirFull; exe = $gameExe }
        host         = [ordered]@{ os = $hostOs; gpu = $hostGpu; driver = $hostDriver }
        backupDir    = $backupDirFull
        files        = [object[]]$script:ManifestFiles.ToArray()
        renames      = [object[]]$script:ManifestRenames.ToArray()
        config       = [object[]]$script:ManifestConfig.ToArray()
        riskOverride = $riskOverride
        notes        = $notes
    }
    $manifestJson = ConvertTo-Json -InputObject $manifestObj -Depth 6

    if ($PSCmdlet.ShouldProcess($manifestFull, '写入 manifest.json')) {
        $mParent = Split-Path -Parent $manifestFull
        if (-not [string]::IsNullOrWhiteSpace($mParent) -and -not (Test-Path -LiteralPath $mParent -PathType Container)) {
            New-Item -ItemType Directory -Path $mParent -Force | Out-Null
        }
        [System.IO.File]::WriteAllText($manifestFull, $manifestJson, (New-Object System.Text.UTF8Encoding($false)))
        Write-Host "[manifest] 已写入 $manifestFull"
    } else {
        Write-Host "[WhatIf] 跳过写入 manifest: $manifestFull"
    }
} catch {
    $errMsg = $_.Exception.Message
    Write-Host "[错误] 执行失败: $errMsg"
    Write-Host '[回滚] 开始按已记录操作逆序回滚...'
    Invoke-Rollback
    Write-Error -Message "部署失败并已回滚: $errMsg" -ErrorAction Continue
    exit 1
}

Write-Host "[install] 完成：stack=$stack，新增/替换文件 $($script:ManifestFiles.Count) 项，重命名 $($script:ManifestRenames.Count) 项，配置改动 $($script:ManifestConfig.Count) 项。"
exit 0

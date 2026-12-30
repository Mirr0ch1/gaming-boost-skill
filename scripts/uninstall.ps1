<#
.SYNOPSIS
    uninstall.ps1 —— 按 manifest.json 精确回滚 install.ps1 的改动。

.DESCRIPTION
    用途：Skill Phase 8「交付」与回滚入口。读取 manifest.json，按记录逆序撤销：
      1. files：action=add 的删除（文件或目录；目录仅当为空时删除）；action=replace 的用 backup 覆盖回去。
      2. renames：逆序把 to 改回 from（仅当 to 存在且 from 不存在时），并删掉对应的重命名备份副本。
      3. config：按 from 还原 ini 键值（from 为 null 表示安装前该键不存在 → 删除该键）；-KeepConfig 跳过。
      4. 清理 backupDir 中已用完的空目录。
    文件已不存在 / 已还原 / 冲突时跳过并报告，不中止。

    运行环境：Windows PowerShell 5.1（Win10/11 自带），无外部依赖。

    参数：
      -ManifestFile   manifest.json 路径（必填）。
      -KeepConfig     保留 ini 配置改动，不还原 config 部分。
      -WhatIf         只打印将执行的动作，不改动任何文件。

    退出码：
      0 = 卸载完成（含部分项已缺失/跳过的情况）
      1 = 执行失败（manifest 无法读取/非法、IO 错误等）

    说明：
      - manifest 未记录 riskOverride 的处理（与本脚本无关）。
      - 本脚本不触碰 manifest 未记录的文件。
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
param(
    [Parameter(Mandatory = $true)]
    [string]$ManifestFile,
    [switch]$KeepConfig
)

$ErrorActionPreference = 'Stop'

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

function Test-HasDotDotSegment {
    param([string]$RelativePath)
    $parts = $RelativePath -split '[\\/]'
    foreach ($part in $parts) {
        if ($part -eq '..') { return $true }
    }
    return $false
}

# 把 manifest 中相对 game.exeDir 的路径解析为绝对路径；拒绝绝对路径、':'、'..'、越界。
function Resolve-ManifestPath {
    param([string]$RootFull, [string]$RelativePath, [string]$Label)
    if ([string]::IsNullOrWhiteSpace($RelativePath)) { throw "$Label 路径为空" }
    if ([System.IO.Path]::IsPathRooted($RelativePath)) { throw "$Label 记录的不是相对路径: $RelativePath" }
    if ($RelativePath.StartsWith('\') -or $RelativePath.StartsWith('/')) { throw "$Label 记录的不是相对路径: $RelativePath" }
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

function ConvertTo-IniLines {
    param([string]$Text)
    $newline = "`r`n"
    if (($Text -notmatch "`r`n") -and ($Text -match "`n")) { $newline = "`n" }
    $raw = $Text -split "\r\n|\n|\r"
    $trailing = $false
    if ($raw.Length -gt 0 -and $raw[$raw.Length - 1] -eq '') {
        $trailing = $true
        if ($raw.Length -eq 1) { $raw = @() } else { $raw = $raw[0..($raw.Length - 2)] }
    }
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($l in $raw) { $lines.Add($l) }
    return @{ Lines = $lines; Newline = $newline; Trailing = $trailing }
}

function Find-IniSectionRange {
    param($Lines, [string]$Section)
    $headerIdx = -1
    $endIdx = $Lines.Count - 1
    for ($i = 0; $i -lt $Lines.Count; $i++) {
        $t = $Lines[$i].Trim()
        if ($t -match '^\[(.+)\]$') {
            if ($headerIdx -ge 0) { $endIdx = $i - 1; break }
            $headerName = $matches[1].Trim()
            if ($headerName -ieq $Section) { $headerIdx = $i }
        }
    }
    return @{ Header = $headerIdx; End = $endIdx }
}

# 设置 ini 的 [Section] Key=Value；返回 @{ Existed; OldValue }。
function Set-IniValue {
    param([string]$FilePath, [string]$Section, [string]$Key, [string]$Value)
    $data = Read-TextWithEncoding -Path $FilePath
    $parsed = ConvertTo-IniLines -Text $data.Text
    $lines = $parsed.Lines
    $newline = $parsed.Newline
    $trailing = $parsed.Trailing

    $range = Find-IniSectionRange -Lines $lines -Section $Section
    $headerIdx = $range.Header
    $endIdx = $range.End

    $keyPattern = '^\s*' + [regex]::Escape($Key) + '\s*='
    $existed = $false
    $oldValue = $null

    if ($headerIdx -ge 0) {
        $foundKeyIdx = -1
        for ($i = $headerIdx + 1; $i -le $endIdx; $i++) {
            if ($lines[$i] -match $keyPattern) { $foundKeyIdx = $i; break }
        }
        if ($foundKeyIdx -ge 0) {
            $oldLine = $lines[$foundKeyIdx]
            $eq = $oldLine.IndexOf('=')
            $oldValue = $oldLine.Substring($eq + 1).Trim()
            $lines[$foundKeyIdx] = $Key + '=' + $Value
            $existed = $true
        } else {
            $insertAt = $headerIdx + 1
            for ($i = $headerIdx + 1; $i -le $endIdx; $i++) {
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

# 从 ini 删除 [Section] 下的 Key；找到并删除返回 $true，否则 $false。
function Remove-IniKey {
    param([string]$FilePath, [string]$Section, [string]$Key)
    $data = Read-TextWithEncoding -Path $FilePath
    $parsed = ConvertTo-IniLines -Text $data.Text
    $lines = $parsed.Lines
    $newline = $parsed.Newline
    $trailing = $parsed.Trailing

    $range = Find-IniSectionRange -Lines $lines -Section $Section
    $headerIdx = $range.Header
    $endIdx = $range.End
    if ($headerIdx -lt 0) { return $false }

    $keyPattern = '^\s*' + [regex]::Escape($Key) + '\s*='
    $foundKeyIdx = -1
    for ($i = $headerIdx + 1; $i -le $endIdx; $i++) {
        if ($lines[$i] -match $keyPattern) { $foundKeyIdx = $i; break }
    }
    if ($foundKeyIdx -lt 0) { return $false }

    $lines.RemoveAt($foundKeyIdx)
    $outText = [string]::Join($newline, $lines.ToArray())
    if ($trailing -or $lines.Count -gt 0) { $outText = $outText + $newline }
    [System.IO.File]::WriteAllText($FilePath, $outText, $data.Encoding)
    return $true
}

# =====================================================================
# 1. 读取并校验 manifest
# =====================================================================
if (-not (Test-Path -LiteralPath $ManifestFile -PathType Leaf)) {
    Stop-WithError "manifest 文件不存在: $ManifestFile" 1
}
try {
    $manifestFull = (Resolve-Path -LiteralPath $ManifestFile).Path
    $manifest = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($manifestFull))
} catch {
    Stop-WithError "读取或解析 manifest 失败: $($_.Exception.Message)" 1
}
if ($null -eq $manifest) { Stop-WithError 'manifest 内容为空' 1 }

$schemaVal = Get-ObjectPropertyValue $manifest 'schema'
if ($null -eq $schemaVal -or [int]$schemaVal -ne 1) {
    Stop-WithError "不支持的 manifest schema: '$schemaVal'（只支持 1）" 1
}

$gameObj = Get-ObjectPropertyValue $manifest 'game'
$exeDirRaw = ''
if ($null -ne $gameObj) { $exeDirRaw = [string](Get-ObjectPropertyValue $gameObj 'exeDir') }
if ([string]::IsNullOrWhiteSpace($exeDirRaw)) { Stop-WithError 'manifest.game.exeDir 缺失或为空' 1 }
try {
    $exeDirFull = [System.IO.Path]::GetFullPath($exeDirRaw).TrimEnd('\')
} catch {
    Stop-WithError "manifest.game.exeDir 不是合法路径: $exeDirRaw" 1
}

$backupDirFull = [string](Get-ObjectPropertyValue $manifest 'backupDir')
if (-not [string]::IsNullOrWhiteSpace($backupDirFull)) {
    try { $backupDirFull = [System.IO.Path]::GetFullPath($backupDirFull) } catch { $backupDirFull = '' }
}

$filesVal = Get-ObjectPropertyValue $manifest 'files'
$files = @()
if ($null -ne $filesVal) { $files = @($filesVal) }
$renamesVal = Get-ObjectPropertyValue $manifest 'renames'
$renames = @()
if ($null -ne $renamesVal) { $renames = @($renamesVal) }
$configVal = Get-ObjectPropertyValue $manifest 'config'
$configEntries = @()
if ($null -ne $configVal) { $configEntries = @($configVal) }

Write-Host "[uninstall] manifest: $manifestFull"
Write-Host "[uninstall] 游戏目录: $exeDirFull"
Write-Host "[uninstall] 待处理: files=$($files.Count) renames=$($renames.Count) config=$($configEntries.Count) KeepConfig=$KeepConfig"

$deletedCount = 0
$restoredCount = 0
$renamedCount = 0
$configCount = 0
$cleanedDirCount = 0
$skippedCount = 0

# =====================================================================
# 2. files（逆序）：先删新增/还原替换，再处理目录条目
# =====================================================================
for ($i = $files.Count - 1; $i -ge 0; $i--) {
    $f = $files[$i]
    $action = [string](Get-ObjectPropertyValue $f 'action')
    $rel = [string](Get-ObjectPropertyValue $f 'path')
    $backup = [string](Get-ObjectPropertyValue $f 'backup')
    $full = $null
    try {
        $full = Resolve-ManifestPath -RootFull $exeDirFull -RelativePath $rel -Label 'files'
    } catch {
        Write-Warning "跳过非法路径记录: $($_.Exception.Message)"
        $skippedCount++
        continue
    }

    if ($action -eq 'add') {
        if (-not (Test-Path -LiteralPath $full)) {
            Write-Host "[跳过] 已不存在: $rel"
            $skippedCount++
            continue
        }
        if (Test-Path -LiteralPath $full -PathType Container) {
            $children = @(Get-ChildItem -LiteralPath $full -Force -ErrorAction SilentlyContinue)
            if ($children.Count -gt 0) {
                Write-Host "[跳过] 目录非空，保留: $rel"
                $skippedCount++
                continue
            }
            if ($PSCmdlet.ShouldProcess($full, '删除新增空目录')) {
                Remove-Item -LiteralPath $full -Force
                Write-Host "[删除] 目录 $rel"
                $deletedCount++
            }
        } else {
            if ($PSCmdlet.ShouldProcess($full, '删除新增文件')) {
                Remove-Item -LiteralPath $full -Force
                Write-Host "[删除] 文件 $rel"
                $deletedCount++
            }
        }
    } elseif ($action -eq 'replace') {
        if ([string]::IsNullOrWhiteSpace($backup)) {
            Write-Host "[跳过] replace 记录缺少 backup 字段: $rel"
            $skippedCount++
            continue
        }
        if (-not (Test-Path -LiteralPath $backup -PathType Leaf)) {
            Write-Host "[跳过] 备份文件不存在，无法还原: $rel（备份: $backup）"
            $skippedCount++
            continue
        }
        if ($PSCmdlet.ShouldProcess($full, '用备份还原文件')) {
            $parent = Split-Path -Parent $full
            if (-not [string]::IsNullOrWhiteSpace($parent) -and -not (Test-Path -LiteralPath $parent -PathType Container)) {
                New-Item -ItemType Directory -Path $parent -Force | Out-Null
            }
            [System.IO.File]::Copy($backup, $full, $true)
            Write-Host "[还原] 文件 $rel <- $backup"
            $restoredCount++
        }
    } else {
        Write-Host "[跳过] 未知 action '$action': $rel"
        $skippedCount++
    }
}

# =====================================================================
# 3. renames（逆序改回）
# =====================================================================
for ($i = $renames.Count - 1; $i -ge 0; $i--) {
    $r = $renames[$i]
    $fromRel = [string](Get-ObjectPropertyValue $r 'from')
    $toRel = [string](Get-ObjectPropertyValue $r 'to')
    $fromFull = $null
    $toFull = $null
    try {
        $fromFull = Resolve-ManifestPath -RootFull $exeDirFull -RelativePath $fromRel -Label 'renames.from'
        $toFull = Resolve-ManifestPath -RootFull $exeDirFull -RelativePath $toRel -Label 'renames.to'
    } catch {
        Write-Warning "跳过非法重命名记录: $($_.Exception.Message)"
        $skippedCount++
        continue
    }
    $toExists = Test-Path -LiteralPath $toFull -PathType Leaf
    $fromExists = Test-Path -LiteralPath $fromFull -PathType Leaf
    if (-not $toExists -and $fromExists) {
        Write-Host "[跳过] 已还原（$toRel 不存在，$fromRel 已存在）"
        $skippedCount++
        continue
    }
    if (-not $toExists -and -not $fromExists) {
        Write-Host "[跳过] 两个路径都不存在: $fromRel / $toRel"
        $skippedCount++
        continue
    }
    if ($toExists -and $fromExists) {
        Write-Host "[跳过] 冲突：$toRel 与 $fromRel 同时存在，不覆盖"
        $skippedCount++
        continue
    }
    if ($PSCmdlet.ShouldProcess($toFull, "重命名回 $fromRel")) {
        $parent = Split-Path -Parent $fromFull
        if (-not [string]::IsNullOrWhiteSpace($parent) -and -not (Test-Path -LiteralPath $parent -PathType Container)) {
            New-Item -ItemType Directory -Path $parent -Force | Out-Null
        }
        [System.IO.File]::Move($toFull, $fromFull)
        Write-Host "[还原] 重命名 $toRel -> $fromRel"
        $renamedCount++
        # 删除重命名时留下的备份副本（原文件已回到原位）
        if (-not [string]::IsNullOrWhiteSpace($backupDirFull)) {
            $dupPath = Join-Path $backupDirFull $fromRel
            if (Test-Path -LiteralPath $dupPath -PathType Leaf) {
                if ($PSCmdlet.ShouldProcess($dupPath, '删除重命名备份副本')) {
                    Remove-Item -LiteralPath $dupPath -Force -ErrorAction SilentlyContinue
                    Write-Host "[清理] 重命名备份副本 $dupPath"
                }
            }
        }
    }
}

# =====================================================================
# 4. config（逆序还原；-KeepConfig 跳过）
# =====================================================================
if ($KeepConfig) {
    Write-Host "[config] -KeepConfig 已指定，跳过 $($configEntries.Count) 项配置还原。"
} else {
    for ($i = $configEntries.Count - 1; $i -ge 0; $i--) {
        $c = $configEntries[$i]
        $fileRel = [string](Get-ObjectPropertyValue $c 'file')
        $section = [string](Get-ObjectPropertyValue $c 'section')
        $key = [string](Get-ObjectPropertyValue $c 'key')
        $fromVal = Get-ObjectPropertyValue $c 'from'
        if ([string]::IsNullOrWhiteSpace($fileRel) -or [string]::IsNullOrWhiteSpace($section) -or [string]::IsNullOrWhiteSpace($key)) {
            Write-Host "[跳过] config 记录不完整: file='$fileRel' section='$section' key='$key'"
            $skippedCount++
            continue
        }
        $full = $null
        try {
            $full = Resolve-ManifestPath -RootFull $exeDirFull -RelativePath $fileRel -Label 'config.file'
        } catch {
            Write-Warning "跳过非法 config 路径: $($_.Exception.Message)"
            $skippedCount++
            continue
        }
        if (-not (Test-Path -LiteralPath $full -PathType Leaf)) {
            Write-Host "[跳过] ini 文件已不存在: $fileRel"
            $skippedCount++
            continue
        }
        try {
            if ($null -eq $fromVal) {
                if ($PSCmdlet.ShouldProcess($full, "删除配置项 [$section] $key")) {
                    $removed = Remove-IniKey -FilePath $full -Section $section -Key $key
                    if ($removed) {
                        Write-Host "[还原] 配置 $fileRel [$section] $key：删除（安装前不存在）"
                        $configCount++
                    } else {
                        Write-Host "[跳过] 配置 $fileRel [$section] $key 未找到，无需删除"
                        $skippedCount++
                    }
                }
            } else {
                $fromString = [string]$fromVal
                if ($PSCmdlet.ShouldProcess($full, "还原配置项 [$section] $key=$fromString")) {
                    $res = Set-IniValue -FilePath $full -Section $section -Key $key -Value $fromString
                    Write-Host "[还原] 配置 $fileRel [$section] $key: '$($res.OldValue)' -> '$fromString'"
                    $configCount++
                }
            }
        } catch {
            Write-Warning "还原配置 $fileRel [$section] $key 失败: $($_.Exception.Message)"
            $skippedCount++
        }
    }
}

# =====================================================================
# 5. 清理 backupDir 中已用完的空目录（自底向上）
# =====================================================================
if (-not [string]::IsNullOrWhiteSpace($backupDirFull) -and (Test-Path -LiteralPath $backupDirFull -PathType Container)) {
    $subDirs = @(Get-ChildItem -LiteralPath $backupDirFull -Recurse -Directory -ErrorAction SilentlyContinue |
        Sort-Object -Property @{ Expression = { $_.FullName.Length }; Descending = $true })
    foreach ($d in $subDirs) {
        $children = @(Get-ChildItem -LiteralPath $d.FullName -Force -ErrorAction SilentlyContinue)
        if ($children.Count -eq 0) {
            if ($PSCmdlet.ShouldProcess($d.FullName, '删除空的备份目录')) {
                Remove-Item -LiteralPath $d.FullName -Force -ErrorAction SilentlyContinue
                Write-Host "[清理] 空备份目录 $($d.FullName)"
                $cleanedDirCount++
            }
        }
    }
    $rootChildren = @(Get-ChildItem -LiteralPath $backupDirFull -Force -ErrorAction SilentlyContinue)
    if ($rootChildren.Count -eq 0) {
        if ($PSCmdlet.ShouldProcess($backupDirFull, '删除空的备份根目录')) {
            Remove-Item -LiteralPath $backupDirFull -Force -ErrorAction SilentlyContinue
            Write-Host "[清理] 空备份目录 $backupDirFull"
            $cleanedDirCount++
        }
    } else {
        Write-Host "[保留] 备份目录仍有文件未清理: $backupDirFull"
    }
} elseif (-not [string]::IsNullOrWhiteSpace($backupDirFull)) {
    Write-Host "[跳过] 备份目录不存在: $backupDirFull"
}

Write-Host ''
Write-Host "[uninstall] 完成：删除 $deletedCount 项，还原替换 $restoredCount 项，重命名还原 $renamedCount 项，配置还原 $configCount 项，清理空目录 $cleanedDirCount 个，跳过 $skippedCount 项。"
exit 0

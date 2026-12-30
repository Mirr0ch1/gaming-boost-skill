<#
.SYNOPSIS
    find-game.ps1 —— 定位游戏安装目录与真实 exe，采集 PE 位数、已有注入文件与反作弊痕迹，输出 game.json。

.DESCRIPTION
    用途：Skill Phase 2「游戏画像」，产物 game.json。
    运行环境：Windows PowerShell 5.1（Win10/11 自带），不要求管理员权限，无外部依赖。

    参数：
      -GameName   游戏名（模糊匹配：Steam appmanifest 的 name、Epic 的 DisplayName/AppName、
                  GOG 的 gameName、Game Pass 的 XboxGames 子目录名）。
      -AppId      商店 AppId（与 -GameName 同时给出时，Steam/Epic/GOG 优先按 AppId 精确匹配；
                  Game Pass 仅按子目录名匹配，无法保证覆盖所有 AppId）。
      -Store      商店范围：steam / epic / gog / gamepass / any（默认 any）。
      -OutFile    输出 JSON 路径，默认 game.json（相对当前目录）。
      -WhatIf     只打印将写入的路径，不写文件。

    退出码：
      0 = 正常完成且至少找到 1 个候选
      2 = 正常完成但未找到任何候选（仍写出空数组 + notes 说明）
      1 = 执行失败（参数非法、写出失败等）

    说明：
      - 找不到就返回空 candidates + notes，不猜测安装目录。
      - 不扫描整个磁盘；只检查各商店的标准记录位置。
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$GameName = '',
    [string]$AppId = '',
    [ValidateSet('steam', 'epic', 'gog', 'gamepass', 'any')]
    [string]$Store = 'any',
    [string]$OutFile = 'game.json'
)

$ErrorActionPreference = 'Stop'

$script:Notes = New-Object System.Collections.ArrayList

function Add-Note {
    param([string]$Message)
    if (-not [string]::IsNullOrWhiteSpace($Message)) {
        [void]$script:Notes.Add($Message)
    }
}

function Resolve-OutputPath {
    param([string]$Path)
    if ([System.IO.Path]::IsPathRooted($Path)) {
        return [System.IO.Path]::GetFullPath($Path)
    }
    return [System.IO.Path]::GetFullPath((Join-Path (Get-Location).Path $Path))
}

function ConvertFrom-VdfEscapedPath {
    param([string]$Value)
    if ($null -eq $Value) { return '' }
    return $Value.Replace('\\', '\')
}

function Get-RelativeUnderRoot {
    param([string]$Root, [string]$FullPath)
    $rootWithSep = $Root.TrimEnd('\') + '\'
    if ($FullPath.StartsWith($rootWithSep, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $FullPath.Substring($rootWithSep.Length)
    }
    return $FullPath
}

function Get-ObjectString {
    param($Object, [string]$Name)
    if ($null -eq $Object) { return '' }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p) { return '' }
    if ($null -eq $p.Value) { return '' }
    return [string]$p.Value
}

# =====================================================================
# 商店定位
# =====================================================================

function Get-SteamInstallRoots {
    $roots = New-Object System.Collections.ArrayList
    $regPaths = @(
        'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam',
        'HKLM:\SOFTWARE\Valve\Steam',
        'HKCU:\Software\Valve\Steam'
    )
    foreach ($reg in $regPaths) {
        try {
            if (-not (Test-Path -LiteralPath $reg)) { continue }
            $props = Get-ItemProperty -LiteralPath $reg -ErrorAction Stop
            $p = ''
            if ($null -ne $props.PSObject.Properties['InstallPath']) { $p = [string]$props.InstallPath }
            elseif ($null -ne $props.PSObject.Properties['SteamPath']) { $p = [string]$props.SteamPath }
            if (-not [string]::IsNullOrWhiteSpace($p) -and (Test-Path -LiteralPath $p -PathType Container)) {
                if (-not $roots.Contains($p)) { [void]$roots.Add($p) }
            }
        } catch {
            Add-Note "读取 Steam 注册表 $reg 失败: $($_.Exception.Message)"
        }
    }
    $defaultRoots = @(
        'C:\Program Files (x86)\Steam',
        'C:\Program Files\Steam'
    )
    foreach ($d in $defaultRoots) {
        if ((Test-Path -LiteralPath $d -PathType Container) -and (-not $roots.Contains($d))) {
            [void]$roots.Add($d)
        }
    }
    return $roots
}

function Get-SteamLibraryPaths {
    $libraries = New-Object System.Collections.ArrayList
    $steamRoots = @(Get-SteamInstallRoots)
    foreach ($root in $steamRoots) {
        if (-not $libraries.Contains($root)) { [void]$libraries.Add($root) }
        $steamApps = Join-Path $root 'steamapps'
        $vdf = Join-Path $steamApps 'libraryfolders.vdf'
        if (-not (Test-Path -LiteralPath $vdf -PathType Leaf)) {
            Add-Note "未找到 Steam libraryfolders.vdf: $vdf"
            continue
        }
        try {
            $lines = [System.IO.File]::ReadAllLines($vdf)
            foreach ($line in $lines) {
                # 新版格式: "path" "D:\\SteamLibrary"
                $m = [regex]::Match($line, '^\s*"path"\s+"([^"]+)"')
                if ($m.Success) {
                    $p = ConvertFrom-VdfEscapedPath $m.Groups[1].Value
                    if ((Test-Path -LiteralPath $p -PathType Container) -and (-not $libraries.Contains($p))) {
                        [void]$libraries.Add($p)
                    }
                    continue
                }
                # 旧版格式: "1" "D:\\SteamLibrary"
                $m2 = [regex]::Match($line, '^\s*"\d+"\s+"([A-Za-z]:[^"]+)"')
                if ($m2.Success) {
                    $p = ConvertFrom-VdfEscapedPath $m2.Groups[1].Value
                    if ((Test-Path -LiteralPath $p -PathType Container) -and (-not $libraries.Contains($p))) {
                        [void]$libraries.Add($p)
                    }
                }
            }
        } catch {
            Add-Note "解析 libraryfolders.vdf 失败 ($vdf): $($_.Exception.Message)"
        }
    }
    return $libraries
}

function Find-SteamGames {
    param([string]$GameName, [string]$AppId)
    $found = New-Object System.Collections.ArrayList
    $libraries = @(Get-SteamLibraryPaths)
    if ($libraries.Count -eq 0) {
        Add-Note 'Steam：未找到 Steam 安装目录或库路径。'
        return $found
    }
    $nameLower = $GameName.ToLowerInvariant()
    foreach ($lib in $libraries) {
        $steamApps = Join-Path $lib 'steamapps'
        if (-not (Test-Path -LiteralPath $steamApps -PathType Container)) { continue }
        $manifests = @(Get-ChildItem -LiteralPath $steamApps -Filter 'appmanifest_*.acf' -File -ErrorAction SilentlyContinue)
        foreach ($mf in $manifests) {
            $text = ''
            try { $text = [System.IO.File]::ReadAllText($mf.FullName) } catch { continue }
            $appIdM = [regex]::Match($text, '"appid"\s+"(\d+)"')
            $nameM = [regex]::Match($text, '"name"\s+"([^"]*)"')
            $dirM = [regex]::Match($text, '"installdir"\s+"([^"]*)"')
            $mfAppId = ''
            $mfName = ''
            $mfDir = ''
            if ($appIdM.Success) { $mfAppId = $appIdM.Groups[1].Value }
            if ($nameM.Success) { $mfName = $nameM.Groups[1].Value }
            if ($dirM.Success) { $mfDir = $dirM.Groups[1].Value }
            if ([string]::IsNullOrWhiteSpace($mfDir)) { continue }

            $matched = $false
            if (-not [string]::IsNullOrWhiteSpace($AppId)) {
                if ($mfAppId -eq $AppId) { $matched = $true }
            } elseif (-not [string]::IsNullOrWhiteSpace($GameName)) {
                $mfNameLower = $mfName.ToLowerInvariant()
                $mfDirLower = $mfDir.ToLowerInvariant()
                if ($mfNameLower.Contains($nameLower)) { $matched = $true }
                elseif ($nameLower.Contains($mfNameLower) -and $mfName.Length -ge 3) { $matched = $true }
                elseif ($mfDirLower.Contains($nameLower)) { $matched = $true }
            }
            if (-not $matched) { continue }

            # Steam 的 installdir 位于 steamapps\common\<installdir>；极少数布局回退到 steamapps\<installdir>。
            $installDir = Join-Path (Join-Path $steamApps 'common') $mfDir
            if (-not (Test-Path -LiteralPath $installDir -PathType Container)) {
                $legacyDir = Join-Path $steamApps $mfDir
                if (Test-Path -LiteralPath $legacyDir -PathType Container) { $installDir = $legacyDir }
            }
            if (-not (Test-Path -LiteralPath $installDir -PathType Container)) {
                Add-Note "Steam：manifest $($mf.Name) 命中（$mfName）但 installdir 不存在: $installDir"
                continue
            }
            [void]$found.Add(@{
                Store = 'steam'; InstallDir = $installDir; Source = $mf.FullName
                AppId = $mfAppId; Name = $mfName
            })
        }
    }
    return $found
}

function Find-EpicGames {
    param([string]$GameName, [string]$AppId)
    $found = New-Object System.Collections.ArrayList
    if ([string]::IsNullOrWhiteSpace($env:ProgramData)) {
        Add-Note 'Epic：环境变量 ProgramData 为空，跳过。'
        return $found
    }
    $manifestDir = Join-Path $env:ProgramData 'Epic\EpicGamesLauncher\Data\Manifests'
    if (-not (Test-Path -LiteralPath $manifestDir -PathType Container)) {
        Add-Note "Epic：未找到 manifest 目录 $manifestDir"
        return $found
    }
    $nameLower = $GameName.ToLowerInvariant()
    $items = @(Get-ChildItem -LiteralPath $manifestDir -Filter '*.item' -File -ErrorAction SilentlyContinue)
    foreach ($item in $items) {
        $obj = $null
        try { $obj = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($item.FullName)) } catch { continue }
        $displayName = Get-ObjectString $obj 'DisplayName'
        $appName = Get-ObjectString $obj 'AppName'
        $installLocation = Get-ObjectString $obj 'InstallLocation'
        $appFolder = Get-ObjectString $obj 'AppFolderName'
        if ([string]::IsNullOrWhiteSpace($installLocation)) { continue }

        $matched = $false
        if (-not [string]::IsNullOrWhiteSpace($AppId)) {
            if ($appName -ieq $AppId) { $matched = $true }
        } elseif (-not [string]::IsNullOrWhiteSpace($GameName)) {
            if ($displayName.ToLowerInvariant().Contains($nameLower)) { $matched = $true }
            elseif ($appName.ToLowerInvariant().Contains($nameLower)) { $matched = $true }
            elseif ($appFolder.ToLowerInvariant().Contains($nameLower)) { $matched = $true }
        }
        if (-not $matched) { continue }
        if (-not (Test-Path -LiteralPath $installLocation -PathType Container)) {
            Add-Note "Epic：manifest $($item.Name) 命中（$displayName）但 InstallLocation 不存在: $installLocation"
            continue
        }
        [void]$found.Add(@{
            Store = 'epic'; InstallDir = $installLocation; Source = $item.FullName
            AppId = $appName; Name = $displayName
        })
    }
    return $found
}

function Find-GogGames {
    param([string]$GameName, [string]$AppId)
    $found = New-Object System.Collections.ArrayList
    $regRoots = @(
        'HKLM:\SOFTWARE\WOW6432Node\GOG.com\Games',
        'HKLM:\SOFTWARE\GOG.com\Games',
        'HKCU:\Software\GOG.com\Games'
    )
    $nameLower = $GameName.ToLowerInvariant()
    $anyRoot = $false
    foreach ($root in $regRoots) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        $anyRoot = $true
        $subKeys = @(Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)
        foreach ($key in $subKeys) {
            $props = $null
            try { $props = Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction Stop } catch { continue }
            $folderName = $key.PSChildName
            $gogName = ''
            if ($null -ne $props.PSObject.Properties['gameName']) { $gogName = [string]$props.gameName }
            $gogId = ''
            if ($null -ne $props.PSObject.Properties['gameID']) { $gogId = [string]$props.gameID }
            $path = ''
            if ($null -ne $props.PSObject.Properties['PATH']) { $path = [string]$props.PATH }
            if ([string]::IsNullOrWhiteSpace($path)) { continue }

            $matched = $false
            if (-not [string]::IsNullOrWhiteSpace($AppId)) {
                if ($folderName -eq $AppId -or $gogId -eq $AppId) { $matched = $true }
            } elseif (-not [string]::IsNullOrWhiteSpace($GameName)) {
                if ($gogName.ToLowerInvariant().Contains($nameLower)) { $matched = $true }
                elseif ($folderName.ToLowerInvariant().Contains($nameLower)) { $matched = $true }
            }
            if (-not $matched) { continue }
            if (-not (Test-Path -LiteralPath $path -PathType Container)) {
                Add-Note "GOG：注册表 $($key.PSPath) 命中（$gogName）但 PATH 不存在: $path"
                continue
            }
            $rowName = $gogName
            if ([string]::IsNullOrWhiteSpace($rowName)) { $rowName = $folderName }
            [void]$found.Add(@{
                Store = 'gog'; InstallDir = $path; Source = $key.PSPath
                AppId = $folderName; Name = $rowName
            })
        }
    }
    if (-not $anyRoot) {
        Add-Note 'GOG：未找到 GOG.com\Games 注册表键。'
    }
    return $found
}

function Find-GamePassGames {
    param([string]$GameName, [string]$AppId)
    $found = New-Object System.Collections.ArrayList
    $xboxRoot = 'C:\XboxGames'
    if (-not (Test-Path -LiteralPath $xboxRoot -PathType Container)) {
        Add-Note 'Game Pass：未找到 C:\XboxGames 目录。'
        return $found
    }
    $nameLower = $GameName.ToLowerInvariant()
    $dirs = @(Get-ChildItem -LiteralPath $xboxRoot -Directory -ErrorAction SilentlyContinue)
    foreach ($dir in $dirs) {
        $leaf = $dir.Name
        $matched = $false
        if (-not [string]::IsNullOrWhiteSpace($AppId)) {
            if ($leaf -ieq $AppId) { $matched = $true }
            elseif ($leaf.ToLowerInvariant().Contains($AppId.ToLowerInvariant())) { $matched = $true }
        } elseif (-not [string]::IsNullOrWhiteSpace($GameName)) {
            if ($leaf.ToLowerInvariant().Contains($nameLower)) { $matched = $true }
        }
        if (-not $matched) { continue }
        $installDir = $dir.FullName
        $contentDir = Join-Path $dir.FullName 'Content'
        if (Test-Path -LiteralPath $contentDir -PathType Container) { $installDir = $contentDir }
        [void]$found.Add(@{
            Store = 'gamepass'; InstallDir = $installDir; Source = $dir.FullName
            AppId = ''; Name = $leaf
        })
    }
    return $found
}

# =====================================================================
# 候选 exe、PE 位数、占用文件、反作弊痕迹
# =====================================================================

function Get-PeArchitecture {
    param([string]$FilePath)
    $result = @{ machine = $null; arch = 'unknown'; bits = $null }
    try {
        $fs = [System.IO.File]::Open($FilePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        try {
            if ($fs.Length -lt 64) { return $result }
            $br = New-Object System.IO.BinaryReader($fs)
            $fs.Position = 0x3C
            $peOffset = $br.ReadInt32()
            if ($peOffset -lt 0 -or (([int64]$peOffset + 6) -gt $fs.Length)) { return $result }
            $fs.Position = $peOffset
            $sig = $br.ReadUInt32()
            if ($sig -ne 0x00004550) { return $result }
            $machine = $br.ReadUInt16()
            $result.machine = ('0x{0:X4}' -f $machine)
            if ($machine -eq 0x014c) { $result.arch = 'x86'; $result.bits = 32 }
            elseif ($machine -eq 0x8664) { $result.arch = 'x64'; $result.bits = 64 }
            elseif ($machine -eq 0x01c4) { $result.arch = 'arm'; $result.bits = 32 }
            elseif ($machine -eq 0xaa64) { $result.arch = 'arm64'; $result.bits = 64 }
        } finally {
            $fs.Dispose()
        }
    } catch {
        # 读取失败保持 unknown，不编造
    }
    return $result
}

# 排除的文件名规则（launcher / 安装器 / 反作弊组件 / 安装包自带运行库）
$script:ExcludedExeNames = @(
    'steam.exe', 'steamwebhelper.exe', 'epicgameslauncher.exe', 'galaxy64.exe', 'galaxyclient.exe',
    'beservice.exe', 'vgc.exe', 'easyanticheat.exe', 'easyanticheat_eos_setup.exe',
    'start_protected_game.exe', 'dxsetup.exe', 'vcredist_x86.exe', 'vcredist_x64.exe'
)

function Test-ExcludedExe {
    param([string]$Name)
    $lower = $Name.ToLowerInvariant()
    if ($script:ExcludedExeNames -contains $lower) { return $true }
    if ($lower -like '*launcher*') { return $true }
    if ($lower -like 'unins*') { return $true }
    if ($lower -like '*unins*.exe') { return $true }
    if ($lower -like '*prereq*') { return $true }
    if ($lower -like 'vcredist*') { return $true }
    if ($lower -like '*crashhandler*') { return $true }
    if ($lower -like '*crashreport*') { return $true }
    if ($lower -like '*setup*.exe') { return $true }
    return $false
}

function Get-ExeScore {
    param([string]$RelativePath, [string]$Name)
    $score = 0
    $lowerRel = $RelativePath.ToLowerInvariant()
    $lowerName = $Name.ToLowerInvariant()
    if ($lowerRel -like 'binaries\win64\*' -or $lowerRel -like '*\binaries\win64\*') { $score += 30 }
    if ($lowerName -like '*shipping.exe') { $score += 25 }
    if ($lowerName -like '*win64-shipping.exe') { $score += 10 }
    if ($lowerRel -notmatch '\\') { $score += 2 }
    if ($lowerName -like '*game*.exe') { $score += 1 }
    return $score
}

function Get-CandidateExeList {
    param([string]$InstallDir)
    $items = New-Object System.Collections.ArrayList
    $files = @(Get-ChildItem -LiteralPath $InstallDir -Filter '*.exe' -Recurse -File -ErrorAction SilentlyContinue)
    foreach ($f in $files) {
        if (Test-ExcludedExe -Name $f.Name) { continue }
        $rel = Get-RelativeUnderRoot -Root $InstallDir -FullPath $f.FullName
        $score = Get-ExeScore -RelativePath $rel -Name $f.Name
        $archInfo = Get-PeArchitecture -FilePath $f.FullName
        [void]$items.Add([ordered]@{
            path         = $f.FullName
            relativePath = $rel
            name         = $f.Name
            arch         = $archInfo.arch
            bits         = $archInfo.bits
            machine      = $archInfo.machine
            score        = $score
        })
    }
    # 按分数降序（同分按路径）
    $sorted = @($items | Sort-Object -Property @{ Expression = { $_.score }; Descending = $true }, @{ Expression = { $_.relativePath }; Descending = $false })
    return $sorted
}

function Get-OccupiedEntries {
    param([string]$InstallDir, [string[]]$ScanDirs)
    $knownFiles = @(
        'dxgi.dll', 'version.dll', 'winmm.dll', 'dinput8.dll', 'd3d11.dll', 'd3d12.dll',
        'dsound.dll', 'binkw64.dll', 'bink2w64.dll', 'OptiScaler.asi', 'dxgi.ini', 'ReShade.ini'
    )
    $knownDirs = @('reshade-shaders', 'plugins', 'MFG-Unlocker')
    $seen = @{}
    $rows = New-Object System.Collections.ArrayList
    foreach ($base in $ScanDirs) {
        if ([string]::IsNullOrWhiteSpace($base)) { continue }
        if (-not (Test-Path -LiteralPath $base -PathType Container)) { continue }
        foreach ($f in $knownFiles) {
            $full = Join-Path $base $f
            if (Test-Path -LiteralPath $full -PathType Leaf) {
                $rel = Get-RelativeUnderRoot -Root $InstallDir -FullPath $full
                $k = $rel.ToLowerInvariant()
                if (-not $seen.ContainsKey($k)) {
                    $seen[$k] = $true
                    [void]$rows.Add([ordered]@{ type = 'file'; path = $rel; kind = 'inject-or-config' })
                }
            }
        }
        foreach ($d in $knownDirs) {
            $full = Join-Path $base $d
            if (Test-Path -LiteralPath $full -PathType Container) {
                $rel = Get-RelativeUnderRoot -Root $InstallDir -FullPath $full
                $k = $rel.ToLowerInvariant()
                if (-not $seen.ContainsKey($k)) {
                    $seen[$k] = $true
                    [void]$rows.Add([ordered]@{ type = 'directory'; path = $rel; kind = 'inject-or-config' })
                }
            }
        }
        $logs = @(Get-ChildItem -LiteralPath $base -Filter 'RTXMFG-*.log' -File -ErrorAction SilentlyContinue)
        foreach ($log in $logs) {
            $rel = Get-RelativeUnderRoot -Root $InstallDir -FullPath $log.FullName
            $k = $rel.ToLowerInvariant()
            if (-not $seen.ContainsKey($k)) {
                $seen[$k] = $true
                [void]$rows.Add([ordered]@{ type = 'file'; path = $rel; kind = 'rtx-log' })
            }
        }
    }
    return $rows
}

function Get-AntiCheatTraces {
    param([string]$InstallDir)
    $rows = New-Object System.Collections.ArrayList
    $seen = @{}
    $entries = @(Get-ChildItem -LiteralPath $InstallDir -Recurse -Depth 3 -ErrorAction SilentlyContinue)
    foreach ($e in $entries) {
        $nameLower = $e.Name.ToLowerInvariant()
        $hit = $false
        $kind = ''
        if ($nameLower -eq 'easyanticheat' -or $nameLower -eq 'easyanticheat_eos') { $hit = $true; $kind = 'EasyAntiCheat' }
        elseif ($nameLower -eq 'beservice.exe') { $hit = $true; $kind = 'BattlEye' }
        elseif ($nameLower -eq 'vgc.exe') { $hit = $true; $kind = 'Riot Vanguard' }
        elseif ($nameLower -like '*gameguard*') { $hit = $true; $kind = 'GameGuard' }
        elseif ($nameLower -like '*anticheat*' -or $nameLower -like '*anti-cheat*') { $hit = $true; $kind = 'name-match' }
        if (-not $hit) { continue }
        # 命中反作弊目录时，只记目录本身，不再逐项记其子文件
        $parent = Split-Path -Parent $e.FullName
        $parentName = ''
        if (-not [string]::IsNullOrWhiteSpace($parent)) { $parentName = (Split-Path -Leaf $parent).ToLowerInvariant() }
        if ($e.PSIsContainer -eq $false -and ($parentName -eq 'easyanticheat' -or $parentName -eq 'easyanticheat_eos' -or $parentName -like '*gameguard*')) {
            continue
        }
        $rel = Get-RelativeUnderRoot -Root $InstallDir -FullPath $e.FullName
        $k = $rel.ToLowerInvariant()
        if ($seen.ContainsKey($k)) { continue }
        $seen[$k] = $true
        $type = 'file'
        if ($e.PSIsContainer) { $type = 'directory' }
        [void]$rows.Add([ordered]@{ type = $type; path = $rel; kind = $kind })
    }
    return $rows
}

# =====================================================================
# 主流程
# =====================================================================

if ([string]::IsNullOrWhiteSpace($GameName) -and [string]::IsNullOrWhiteSpace($AppId)) {
    Write-Error -Message '至少需要提供 -GameName 或 -AppId 之一。' -ErrorAction Continue
    exit 1
}

$rawCandidates = New-Object System.Collections.ArrayList

try {
    if ($Store -eq 'steam' -or $Store -eq 'any') {
        foreach ($c in @(Find-SteamGames -GameName $GameName -AppId $AppId)) { [void]$rawCandidates.Add($c) }
    }
    if ($Store -eq 'epic' -or $Store -eq 'any') {
        foreach ($c in @(Find-EpicGames -GameName $GameName -AppId $AppId)) { [void]$rawCandidates.Add($c) }
    }
    if ($Store -eq 'gog' -or $Store -eq 'any') {
        foreach ($c in @(Find-GogGames -GameName $GameName -AppId $AppId)) { [void]$rawCandidates.Add($c) }
    }
    if ($Store -eq 'gamepass' -or $Store -eq 'any') {
        foreach ($c in @(Find-GamePassGames -GameName $GameName -AppId $AppId)) { [void]$rawCandidates.Add($c) }
    }
} catch {
    Write-Error -Message "定位游戏时出错: $($_.Exception.Message)" -ErrorAction Continue
    exit 1
}

$candidatesOut = New-Object System.Collections.ArrayList
$seenInstallDirs = @{}

foreach ($c in $rawCandidates) {
    $dirKey = ([string]$c.InstallDir).TrimEnd('\').ToLowerInvariant()
    if ($seenInstallDirs.ContainsKey($dirKey)) { continue }
    $seenInstallDirs[$dirKey] = $true

    $exes = @(Get-CandidateExeList -InstallDir $c.InstallDir)
    $scanDirs = New-Object System.Collections.ArrayList
    [void]$scanDirs.Add($c.InstallDir)
    foreach ($e in $exes) {
        $d = Split-Path -Parent $e.path
        if (-not [string]::IsNullOrWhiteSpace($d) -and (-not $scanDirs.Contains($d))) { [void]$scanDirs.Add($d) }
    }
    $occupied = @(Get-OccupiedEntries -InstallDir $c.InstallDir -ScanDirs ([string[]]$scanDirs.ToArray()))
    $antiCheat = @(Get-AntiCheatTraces -InstallDir $c.InstallDir)

    [void]$candidatesOut.Add([ordered]@{
        store       = $c.Store
        appId       = $c.AppId
        name        = $c.Name
        installDir  = $c.InstallDir
        source      = $c.Source
        exes        = [object[]]$exes
        occupied    = [object[]]$occupied
        antiCheat   = [object[]]$antiCheat
    })
}

if ($candidatesOut.Count -eq 0) {
    Add-Note "未找到匹配的安装目录（GameName='$GameName', AppId='$AppId', Store='$Store'）。不猜测路径；请确认游戏已安装，或手动提供安装目录。"
}

$result = [ordered]@{
    schema      = 1
    generatedAt = (Get-Date).ToString('o')
    query       = [ordered]@{
        gameName = $GameName
        appId    = $AppId
        store    = $Store
    }
    candidates  = [object[]]$candidatesOut.ToArray()
    notes       = [object[]]$script:Notes.ToArray()
}

try {
    $outPath = Resolve-OutputPath -Path $OutFile
    $json = ConvertTo-Json -InputObject $result -Depth 6
    if ($PSCmdlet.ShouldProcess($outPath, '写入游戏画像 game.json')) {
        $outDir = Split-Path -Parent $outPath
        if (-not [string]::IsNullOrWhiteSpace($outDir) -and -not (Test-Path -LiteralPath $outDir -PathType Container)) {
            New-Item -ItemType Directory -Path $outDir -Force | Out-Null
        }
        [System.IO.File]::WriteAllText($outPath, $json, (New-Object System.Text.UTF8Encoding($false)))
        Write-Host "[find-game] 已写入 $outPath（候选 $($candidatesOut.Count) 个）"
    } else {
        Write-Host "[find-game] WhatIf: 跳过写入 $outPath（候选 $($candidatesOut.Count) 个）"
    }
} catch {
    Write-Error -Message "写出 game.json 失败: $($_.Exception.Message)" -ErrorAction Continue
    exit 1
}

if ($candidatesOut.Count -eq 0) { exit 2 }
exit 0

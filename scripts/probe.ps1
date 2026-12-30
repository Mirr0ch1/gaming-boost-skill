<#
.SYNOPSIS
    probe.ps1 —— 采集主机画像（OS / CPU / 内存 / GPU / 显示器），输出 probe.json。

.DESCRIPTION
    用途：Skill Phase 1「主机画像」，产物 probe.json。
    运行环境：Windows PowerShell 5.1（Win10/11 自带），不要求管理员权限，无外部依赖。

    参数：
      -OutFile    输出 JSON 路径，默认 probe.json（相对当前目录）。
      -WhatIf     只打印将写入的路径，不写文件。

    退出码：
      0 = 成功
      1 = 执行失败（例如无法写出 JSON）

    说明：
      采集不到的字段写 null（或空数组），原因记入 warnings；不编造任何数据。
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$OutFile = 'probe.json'
)

$ErrorActionPreference = 'Stop'

$warnings = New-Object System.Collections.ArrayList

function Add-Warning {
    param([string]$Message)
    if (-not [string]::IsNullOrWhiteSpace($Message)) {
        [void]$warnings.Add($Message)
    }
}

function Resolve-OutputPath {
    param([string]$Path)
    if ([System.IO.Path]::IsPathRooted($Path)) {
        return [System.IO.Path]::GetFullPath($Path)
    }
    return [System.IO.Path]::GetFullPath((Join-Path (Get-Location).Path $Path))
}

# 显示器 fallback：通过 user32!EnumDisplaySettings 读当前显示模式；失败返回 $null。
function Get-NativeDisplayInfo {
    try {
        if (-not ('FpsModSkill.NativeDisplay' -as [type])) {
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace FpsModSkill {
    public class NativeDisplay {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
        public struct DEVMODE {
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
            public short dmSpecVersion;
            public short dmDriverVersion;
            public short dmSize;
            public short dmDriverExtra;
            public int dmFields;
            public int dmPositionX;
            public int dmPositionY;
            public int dmDisplayOrientation;
            public int dmDisplayFixedOutput;
            public short dmColor;
            public short dmDuplex;
            public short dmYResolution;
            public short dmTTOption;
            public short dmCollate;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
            public short dmLogPixels;
            public int dmBitsPerPel;
            public int dmPelsWidth;
            public int dmPelsHeight;
            public int dmDisplayFlags;
            public int dmDisplayFrequency;
            public int dmICMMethod;
            public int dmICMIntent;
            public int dmMediaType;
            public int dmDitherType;
            public int dmReserved1;
            public int dmReserved2;
            public int dmPanningWidth;
            public int dmPanningHeight;
        }
        [DllImport("user32.dll", CharSet = CharSet.Ansi)]
        public static extern bool EnumDisplaySettings(string deviceName, int modeNum, ref DEVMODE devMode);
        public static int[] GetCurrent() {
            DEVMODE dm = new DEVMODE();
            dm.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
            if (!EnumDisplaySettings(null, -1, ref dm)) {
                return null;
            }
            return new int[] { dm.dmPelsWidth, dm.dmPelsHeight, dm.dmDisplayFrequency };
        }
    }
}
'@
        }
        $r = [FpsModSkill.NativeDisplay]::GetCurrent()
        if ($null -eq $r) {
            return $null
        }
        return @{ Width = [int]$r[0]; Height = [int]$r[1]; RefreshRateHz = [int]$r[2] }
    } catch {
        return $null
    }
}

# ---------- Windows 判定 ----------
$isWindows = $false
try {
    if ($env:OS -eq 'Windows_NT') {
        $isWindows = $true
    } elseif ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT) {
        $isWindows = $true
    }
} catch {
    $isWindows = $false
}

# ---------- OS ----------
$osInfo = [ordered]@{
    caption        = $null
    version        = $null
    build          = $null
    ubr            = $null
    displayVersion = $null
}

try {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
    if ($null -ne $os.Caption) { $osInfo.caption = [string]$os.Caption }
    if ($null -ne $os.Version) { $osInfo.version = [string]$os.Version }
    if ($null -ne $os.BuildNumber) { $osInfo.build = [string]$os.BuildNumber }
} catch {
    Add-Warning "Win32_OperatingSystem 采集失败: $($_.Exception.Message)"
}

if ($isWindows) {
    try {
        $cv = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop
        if ($null -ne $cv.PSObject.Properties['CurrentBuildNumber']) { $osInfo.build = [string]$cv.CurrentBuildNumber }
        if ($null -ne $cv.PSObject.Properties['UBR']) { $osInfo.ubr = [int]$cv.UBR }
        if ($null -ne $cv.PSObject.Properties['DisplayVersion']) { $osInfo.displayVersion = [string]$cv.DisplayVersion }
        if ($null -eq $osInfo.caption -and $null -ne $cv.PSObject.Properties['ProductName']) { $osInfo.caption = [string]$cv.ProductName }
    } catch {
        Add-Warning "注册表 CurrentVersion 采集失败: $($_.Exception.Message)"
    }
}

# ---------- CPU ----------
$cpuInfo = [ordered]@{
    name             = $null
    cores            = $null
    logicalProcessors = $null
    maxClockMHz      = $null
}

try {
    $cpu = Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop | Select-Object -First 1
    if ($null -ne $cpu) {
        if ($null -ne $cpu.Name) { $cpuInfo.name = ([string]$cpu.Name).Trim() }
        if ($null -ne $cpu.NumberOfCores) { $cpuInfo.cores = [int]$cpu.NumberOfCores }
        if ($null -ne $cpu.NumberOfLogicalProcessors) { $cpuInfo.logicalProcessors = [int]$cpu.NumberOfLogicalProcessors }
        if ($null -ne $cpu.MaxClockSpeed) { $cpuInfo.maxClockMHz = [int]$cpu.MaxClockSpeed }
    }
} catch {
    Add-Warning "Win32_Processor 采集失败: $($_.Exception.Message)"
}

# ---------- 内存 ----------
$memoryInfo = [ordered]@{
    totalBytes = $null
    totalGB    = $null
}

try {
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
    if ($null -ne $cs.TotalPhysicalMemory) {
        $memoryInfo.totalBytes = [int64]$cs.TotalPhysicalMemory
        $memoryInfo.totalGB = [math]::Round(([double]$cs.TotalPhysicalMemory / 1GB), 2)
    }
} catch {
    Add-Warning "Win32_ComputerSystem 采集失败: $($_.Exception.Message)"
}

# ---------- GPU 与显示器（来自 Win32_VideoController） ----------
$gpuList = New-Object System.Collections.ArrayList
$displayList = New-Object System.Collections.ArrayList

try {
    $controllers = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop)
    foreach ($vc in $controllers) {
        $driverDate = $null
        if ($null -ne $vc.DriverDate) {
            try { $driverDate = $vc.DriverDate.ToString('yyyy-MM-dd') } catch { $driverDate = $null }
        }
        $adapterRam = $null
        if ($null -ne $vc.AdapterRAM) {
            try { $adapterRam = [int64]$vc.AdapterRAM } catch { $adapterRam = $null }
        }
        [void]$gpuList.Add([ordered]@{
            name          = $(if ($null -ne $vc.Name) { [string]$vc.Name } else { $null })
            driverVersion = $(if ($null -ne $vc.DriverVersion) { [string]$vc.DriverVersion } else { $null })
            driverDate    = $driverDate
            adapterRamBytes = $adapterRam
            pnpDeviceId   = $(if ($null -ne $vc.PNPDeviceID) { [string]$vc.PNPDeviceID } else { $null })
            status        = $(if ($null -ne $vc.Status) { [string]$vc.Status } else { $null })
        })

        $w = $null; $h = $null; $hz = $null
        if ($null -ne $vc.CurrentHorizontalResolution) {
            try { $w = [int]$vc.CurrentHorizontalResolution } catch { $w = $null }
        }
        if ($null -ne $vc.CurrentVerticalResolution) {
            try { $h = [int]$vc.CurrentVerticalResolution } catch { $h = $null }
        }
        if ($null -ne $vc.CurrentRefreshRate) {
            try {
                $tmp = [int]$vc.CurrentRefreshRate
                if ($tmp -gt 0) { $hz = $tmp }
            } catch { $hz = $null }
        }
        if ($null -ne $w -or $null -ne $h -or $null -ne $hz) {
            [void]$displayList.Add([ordered]@{
                width         = $w
                height        = $h
                refreshRateHz = $hz
                source        = 'Win32_VideoController'
                gpu           = $(if ($null -ne $vc.Name) { [string]$vc.Name } else { $null })
            })
        }
    }
} catch {
    Add-Warning "Win32_VideoController 采集失败: $($_.Exception.Message)"
}

# 所有 CIM 显示器值为空时，尝试 Win32 API fallback
$needFallback = $true
foreach ($d in $displayList) {
    if ($null -ne $d.width -and $null -ne $d.height) { $needFallback = $false; break }
}
if ($needFallback -and $isWindows) {
    $native = Get-NativeDisplayInfo
    if ($null -ne $native) {
        [void]$displayList.Add([ordered]@{
            width         = $native.Width
            height        = $native.Height
            refreshRateHz = $native.RefreshRateHz
            source        = 'user32!EnumDisplaySettings'
            gpu           = $null
        })
    }
}

if ($displayList.Count -eq 0) {
    Add-Warning '未能获取当前显示器分辨率与刷新率，字段写 null。'
    [void]$displayList.Add([ordered]@{
        width         = $null
        height        = $null
        refreshRateHz = $null
        source        = 'unavailable'
        gpu           = $null
    })
}

# ---------- 组装并写出 ----------
$result = [ordered]@{
    schema     = 1
    capturedAt = (Get-Date).ToString('o')
    isWindows  = $isWindows
    os         = $osInfo
    cpu        = $cpuInfo
    memory     = $memoryInfo
    gpus       = [object[]]$gpuList.ToArray()
    displays   = [object[]]$displayList.ToArray()
    warnings   = [object[]]$warnings.ToArray()
}

try {
    $outPath = Resolve-OutputPath -Path $OutFile
    $json = ConvertTo-Json -InputObject $result -Depth 6
    if ($PSCmdlet.ShouldProcess($outPath, '写入主机画像 probe.json')) {
        $outDir = Split-Path -Parent $outPath
        if (-not [string]::IsNullOrWhiteSpace($outDir) -and -not (Test-Path -LiteralPath $outDir -PathType Container)) {
            New-Item -ItemType Directory -Path $outDir -Force | Out-Null
        }
        [System.IO.File]::WriteAllText($outPath, $json, (New-Object System.Text.UTF8Encoding($false)))
        Write-Host "[probe] 已写入 $outPath"
    } else {
        Write-Host "[probe] WhatIf: 跳过写入 $outPath"
    }
    exit 0
} catch {
    Write-Error -Message "写出 probe.json 失败: $($_.Exception.Message)" -ErrorAction Continue
    exit 1
}

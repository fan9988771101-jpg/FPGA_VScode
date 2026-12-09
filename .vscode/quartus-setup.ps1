# 一键配置：找 Quartus、检查 OSS CAD Suite（没有就自动下载解压）、写好环境变量和 toolchain.json
# 用法（在解压出来的目录里）：右键 → 使用 PowerShell 运行
#      或：powershell -NoProfile -ExecutionPolicy Bypass -File 安装.ps1
$ErrorActionPreference = 'Continue'

$here = $PSScriptRoot
Write-Output "======================================"
Write-Output "  FPGA 环境一键配置"
Write-Output "======================================"
Write-Output ""

# ==================== 1. Quartus ====================
function Find-Quartus {
    $cands = @()
    if ($env:QUARTUS_ROOTDIR) { $cands += $env:QUARTUS_ROOTDIR }
    foreach ($pat in @('C:\altera\*\quartus', 'D:\altera\*\quartus', 'C:\Quartus*\quartus', 'D:\Quartus*\quartus',
                       'C:\intelFPGA*\*\quartus', 'D:\intelFPGA*\*\quartus', 'C:\intelFPGA_lite\*\quartus')) {
        $cands += @(Get-ChildItem -Path $pat -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
    }
    foreach ($rk in @('HKLM:\SOFTWARE\Altera', 'HKLM:\SOFTWARE\WOW6432Node\Altera')) {
        if (Test-Path $rk) {
            $cands += @(Get-ChildItem $rk -ErrorAction SilentlyContinue | ForEach-Object {
                $p = Join-Path $_.PSPath 'quartus'
                $v = (Get-ItemProperty -Path $p -ErrorAction SilentlyContinue).QUARTUS_ROOTDIR
                if ($v) { $v }
            })
        }
    }
    foreach ($c in $cands) {
        if ($c -and (Test-Path (Join-Path $c 'bin64\quartus_sh.exe'))) { return $c }
    }
    return ""
}

$qroot = Find-Quartus
if (-not $qroot) {
    Write-Output "[!] 没找到 Quartus"
    $in = Read-Host "请手动输入 Quartus 目录（到 quartus 这一层，如 D:\Quartus_II13.0\quartus；回车跳过）"
    if ($in -and (Test-Path (Join-Path $in.Trim() 'bin64\quartus_sh.exe'))) { $qroot = $in.Trim() }
}
if ($qroot) {
    Write-Output ("[OK] Quartus: " + $qroot)
    [Environment]::SetEnvironmentVariable('QUARTUS_ROOTDIR', $qroot, 'User')
    $bin64 = Join-Path $qroot 'bin64'
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    if (-not $userPath) { $userPath = '' }
    $parts = @($userPath -split ';' | Where-Object { $_ })
    if ($parts -notcontains $bin64) {
        [Environment]::SetEnvironmentVariable('Path', ((@($bin64) + $parts) -join ';'), 'User')
        Write-Output "     已把 bin64 加入用户 PATH"
    }
    else {
        Write-Output "     PATH 里已有 bin64"
    }
    $env:QUARTUS_ROOTDIR = $qroot
    $env:Path = "$bin64;$env:Path"
}
else {
    Write-Output "[!] Quartus 未配置（编译/烧录会不可用）"
}

# ==================== 2. OSS CAD Suite ====================
function Find-OssSuite {
    $cands = @()
    if ($env:OSS_CAD_SUITE) { $cands += $env:OSS_CAD_SUITE }
    $cands += @('D:\tools\oss-cad-suite', 'C:\tools\oss-cad-suite', 'D:\oss-cad-suite', 'C:\oss-cad-suite',
                (Join-Path $env:USERPROFILE 'oss-cad-suite'), (Join-Path $env:LOCALAPPDATA 'tools\oss-cad-suite'),
                (Join-Path $here 'oss-cad-suite'))
    foreach ($drive in @('C:', 'D:', 'E:', 'F:')) {
        if (Test-Path ($drive + '\')) { $cands += ($drive + '\tools\oss-cad-suite') }
    }
    $cmd = Get-Command iverilog.exe -ErrorAction SilentlyContinue
    if ($cmd) { $cands += (Split-Path (Split-Path $cmd.Source -Parent) -Parent) }
    foreach ($c in $cands) {
        if ($c -and (Test-Path (Join-Path $c 'bin\iverilog.exe'))) { return $c }
    }
    return ""
}

function Install-OssSuite {
    $destRoot = if (Test-Path 'D:\') { 'D:\tools' } else { Join-Path $env:LOCALAPPDATA 'tools' }
    $dest = Join-Path $destRoot 'oss-cad-suite'

    # 注意：某些日期的发布可能没有 Windows 资产，要往前翻几个版本
    $url = ""
    Write-Output "[查询] 正在找最新的 Windows 版 ..."
    try {
        $rels = Invoke-RestMethod -Uri 'https://api.github.com/repos/YosysHQ/oss-cad-suite-build/releases?per_page=30' `
            -Headers @{ 'User-Agent' = 'fpga-setup' } -TimeoutSec 40
        foreach ($r in @($rels)) {
            $a = @($r.assets) | Where-Object { $_.name -match 'windows-x64.*\.tgz$' } | Select-Object -First 1
            if ($a) {
                $url = $a.browser_download_url
                Write-Output ("     版本 " + $r.tag_name + "，" + [math]::Round($a.size / 1MB, 0) + " MB")
                break
            }
        }
    }
    catch {
        Write-Output ("[!] 查询失败：" + $_.Exception.Message)
    }
    if (-not $url) {
        $url = Read-Host "请粘贴 oss-cad-suite windows-x64 .tgz 的下载地址（回车跳过）"
        if (-not $url) { return "" }
        $url = $url.Trim()
    }
    Write-Output ("[下载] " + $url)

    $tgz = Join-Path $env:TEMP (Split-Path $url -Leaf)
    if (Test-Path $tgz) { Remove-Item $tgz -Force -ErrorAction SilentlyContinue }
    try {
        $old = $ProgressPreference
        $ProgressPreference = 'Continue'
        Invoke-WebRequest -Uri $url -OutFile $tgz -UseBasicParsing -TimeoutSec 3600
        $ProgressPreference = $old
    }
    catch {
        Write-Output ("[失败] 下载出错：" + $_.Exception.Message)
        Write-Output ("       可手动下载后解压到 " + $destRoot + " 再重跑本脚本")
        return ""
    }
    if (-not (Test-Path $tgz)) { Write-Output "[失败] 没下到文件"; return "" }
    Write-Output ("     已下载 " + [math]::Round((Get-Item $tgz).Length / 1MB, 0) + " MB")

    Write-Output "[解压] 正在解压（约 2 GB，需要几分钟）..."
    New-Item -ItemType Directory -Force -Path $destRoot | Out-Null
    $tar = Get-Command tar.exe -ErrorAction SilentlyContinue
    if ($tar) {
        & tar.exe -xzf $tgz -C $destRoot 2>&1 | Select-Object -First 5 | ForEach-Object { "     " + $_ }
    }
    else {
        Write-Output "[失败] 系统没有 tar.exe（需 Windows 10 1803 以上）"
        return ""
    }

    if (Test-Path (Join-Path $destRoot 'oss-cad-suite\bin\iverilog.exe')) { $dest = Join-Path $destRoot 'oss-cad-suite' }
    if (-not (Test-Path (Join-Path $dest 'bin\iverilog.exe'))) {
        Write-Output "[失败] 解压后没找到 bin\iverilog.exe"
        return ""
    }
    Remove-Item $tgz -Force -ErrorAction SilentlyContinue
    Write-Output ("[OK] 已安装: " + $dest)
    return $dest
}

$oss = Find-OssSuite
if ($oss) {
    Write-Output ("[OK] OSS CAD Suite: " + $oss)
}
else {
    Write-Output ""
    Write-Output "[!] 没找到 OSS CAD Suite（iverilog / vvp / gtkwave）"
    $ans = Read-Host "现在自动下载并解压？(直接回车 = 是，输入 n = 跳过)"
    if (-not $ans -or $ans.Trim().ToLower() -ne 'n') {
        $oss = Install-OssSuite
    }
}

if ($oss) {
    [Environment]::SetEnvironmentVariable('OSS_CAD_SUITE', $oss, 'User')
    $env:OSS_CAD_SUITE = $oss

    $rootDir = $here
    if (Test-Path (Join-Path $here '.vscode')) { $rootDir = $here }
    elseif ((Split-Path $here -Leaf) -eq '.vscode') { $rootDir = Split-Path $here -Parent }

    $targets = @()
    $v1 = Join-Path $rootDir '.vscode'
    if (Test-Path $v1) { $targets += $v1 }
    $targets += @(Get-ChildItem -Path $rootDir -Directory -ErrorAction SilentlyContinue |
        ForEach-Object { Join-Path $_.FullName '.vscode' } |
        Where-Object { Test-Path $_ })
    $targets = @($targets | Select-Object -Unique)

    foreach ($t in $targets) {
        $tcPath = Join-Path $t 'toolchain.json'
        $wv = 'gtkwave'
        if (Test-Path $tcPath) {
            try {
                $oldCfg = Get-Content -LiteralPath $tcPath -Raw -Encoding UTF8 | ConvertFrom-Json
                if ($oldCfg.waveViewer -in @('gtkwave', 'vscode')) { $wv = $oldCfg.waveViewer }
            } catch { }
        }
        $json = '{' + "`r`n" + '  "ossCadSuite": "' + $oss.Replace('\', '\\') + '",' + "`r`n" + '  "waveViewer": "' + $wv + '"' + "`r`n" + '}' + "`r`n"
        [System.IO.File]::WriteAllText($tcPath, $json, (New-Object System.Text.UTF8Encoding($false)))
    }
    Write-Output ("     已写入 toolchain.json：" + $targets.Count + " 处")
}
else {
    Write-Output "[!] 仿真/看波形暂不可用（可稍后重跑本脚本）"
}


# ==================== 3. VS Code 波形插件 ====================
function Find-CodeCli {
    $cmd = Get-Command code -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    foreach ($p in @(
        (Join-Path $env:LOCALAPPDATA 'Programs\Microsoft VS Code\bin\code.cmd'),
        'C:\Program Files\Microsoft VS Code\bin\code.cmd',
        'D:\VS Code\Microsoft VS Code\bin\code.cmd'
    )) {
        if ($p -and (Test-Path -LiteralPath $p)) { return $p }
    }
    return ""
}

function Find-VsCodeWaveExt([string]$CodeExe) {
    try {
        $exts = @(& $CodeExe --list-extensions 2>&1 | ForEach-Object { "$_" })
        foreach ($e in $exts) {
            if ($e -match '(?i)(vaporview|surfer|wavetrace|vcd-?viewer|waveform)') {
                return $e.Trim()
            }
        }
    } catch { }
    return ""
}

function Set-VaporViewDefaults {
    $vsUserDir = Join-Path $env:APPDATA 'Code\User'
    $settingsPath = Join-Path $vsUserDir 'settings.json'
    try {
        New-Item -ItemType Directory -Force -Path $vsUserDir | Out-Null
        $obj = $null
        if (Test-Path -LiteralPath $settingsPath) {
            $raw = Get-Content -LiteralPath $settingsPath -Raw -Encoding UTF8
            if ($raw -and $raw.Trim()) {
                $obj = $raw | ConvertFrom-Json
            }
        }
        if ($null -eq $obj) { $obj = New-Object PSObject }
        $defaults = [ordered]@{
            'vaporview.defaultNameType'    = 'signalName'
            'vaporview.defaultAutoReload'  = $true
            'vaporview.promptLoadSettings' = 'Always'
        }
        $changed = $false
        foreach ($k in $defaults.Keys) {
            $prop = $obj.PSObject.Properties[$k]
            if ($null -eq $prop) {
                $obj | Add-Member -NotePropertyName $k -NotePropertyValue $defaults[$k]
                $changed = $true
            }
        }
        if ($changed) {
            $json = ($obj | ConvertTo-Json -Depth 10) + "`r`n"
            [System.IO.File]::WriteAllText($settingsPath, $json, (New-Object System.Text.UTF8Encoding($false)))
            Write-Output "     已写入 VaporView 默认设置（短信号名 / 自动刷新 / 自动静默保存会话）"
        }
    }
    catch {
        Write-Output "     [提示] 未能自动写入 VS Code settings.json（可手动设置 vaporview.defaultNameType = signalName）"
    }
}

$codeExe = Find-CodeCli
$waveExt = ""
$defaultWaveExt = 'lramseyer.vaporview'

if ($codeExe) {
    $waveExt = Find-VsCodeWaveExt $codeExe
    if ($waveExt) {
        Write-Output ("[OK] VS Code 波形插件: " + $waveExt)
    }
    else {
        Write-Output ""
        Write-Output "[!] 没找到 VS Code 内置波形查看插件（不装不影响 GTKWave）"
        $ans = Read-Host ("现在自动安装 VaporView（" + $defaultWaveExt + "）？(直接回车 = 是，输入 n = 跳过)")
        if (-not $ans -or $ans.Trim().ToLower() -ne 'n') {
            Write-Output ("[安装] 正在执行：code --install-extension " + $defaultWaveExt + " ...")
            & $codeExe --install-extension $defaultWaveExt 2>&1 | ForEach-Object { if ("$_".Trim()) { Write-Output ("     " + $_) } }
            if ($LASTEXITCODE -eq 0) {
                $waveExt = $defaultWaveExt
                Write-Output ("[OK] 已安装: " + $waveExt)
            }
            else {
                Write-Output "[!] 安装失败（可联网后重跑本脚本，或使用 GTKWave）"
            }
        }
        else {
            Write-Output "[!] 已跳过 VS Code 波形插件（仍可使用 GTKWave，或稍后在任务中安装）"
        }
    }
    if ($waveExt -match '(?i)vaporview') {
        Set-VaporViewDefaults
    }
}
else {
    Write-Output "[!] 没找到 code 命令，跳过 VS Code 波形插件检测（仍可使用 GTKWave）"
}


# ==================== 4. 体检 ====================
Write-Output ""
Write-Output "======================================"
Write-Output "  环境检查"
Write-Output "======================================"
$okCount = 0; $badCount = 0
function Chk($name, $ready, $detail) {
    $tag = if ($ready) { '[OK]  ' } else { '[缺失]' }
    if ($ready) { $script:okCount++ } else { $script:badCount++ }
    Write-Output ("  {0} {1,-16} {2}" -f $tag, $name, $detail)
}
$qsh = if ($qroot) { Join-Path $qroot 'bin64\quartus_sh.exe' } else { '' }
Chk 'Quartus' ([bool]$qroot) $(if ($qroot) { $qroot } else { '未配置' })
Chk 'quartus_sh' ([bool]$qsh -and (Test-Path $qsh)) $(if ($qsh) { $qsh } else { '-' })
foreach ($exe in 'iverilog.exe', 'vvp.exe', 'gtkwave.exe') {
    $p = if ($oss) { Join-Path $oss ('bin\' + $exe) } else { '' }
    Chk $exe ([bool]$p -and (Test-Path $p)) $(if ($p) { $p } else { '-' })
}
if ($waveExt) {
    Write-Output ("  {0} {1,-16} {2}" -f '[OK]  ', 'VSCode波形插件', $waveExt)
}
else {
    Write-Output ("  {0} {1,-16} {2}" -f '[可选]', 'VSCode波形插件', '未安装（可用 GTKWave）')
}

Write-Output ""
if ($badCount -eq 0) {
    Write-Output "[完成] 全部就绪。"
    Write-Output "       环境变量是用户级的，请重开 VS Code 后再用。"
}
else {
    Write-Output ("[注意] 还有 " + $badCount + " 项缺失，补齐后重跑本脚本。")
}
Write-Output ""
Read-Host "按回车关闭"
exit 0

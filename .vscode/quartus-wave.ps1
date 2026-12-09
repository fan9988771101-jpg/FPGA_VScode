# 查看波形：支持 GTKWave / VS Code 双模式打开 .vcd，支持切换默认查看器与按需安装内置波形插件
# 用法（看波形）：powershell -File quartus-wave.ps1 [-Vcd 路径] [-Viewer gtkwave|vscode]
# 用法（切模式）：powershell -File quartus-wave.ps1 -Switch [-Viewer gtkwave|vscode]
param(
    [string]$Vcd = "",
    [string]$Viewer = "",
    [switch]$Switch
)

$ErrorActionPreference = 'Continue'

function Fail($msg, $code) {
    Write-Output ""
    Write-Output ("[失败] " + $msg)
    exit $code
}

# ---------- 读写 toolchain.json ----------
$cfgFile = Join-Path $PSScriptRoot 'toolchain.json'
function Read-ToolchainConfig {
    $res = [ordered]@{
        ossCadSuite = ""
        waveViewer  = "gtkwave"
    }
    if (Test-Path -LiteralPath $cfgFile) {
        try {
            $cfg = Get-Content -LiteralPath $cfgFile -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($cfg.ossCadSuite) { $res.ossCadSuite = [string]$cfg.ossCadSuite }
            if ($cfg.waveViewer) {
                $wv = ([string]$cfg.waveViewer).Trim().ToLower()
                if ($wv -eq 'gtkwave' -or $wv -eq 'vscode') { $res.waveViewer = $wv }
            }
        } catch { }
    }
    return $res
}

function Save-ToolchainConfig([string]$OssPath, [string]$WaveViewer) {
    $lines = @('{')
    if ($OssPath) {
        $lines += ('  "ossCadSuite": "' + $OssPath.Replace('\', '\\') + '",')
    }
    $lines += ('  "waveViewer": "' + $WaveViewer + '"')
    $lines += '}'
    $json = ($lines -join "`r`n") + "`r`n"
    [System.IO.File]::WriteAllText($cfgFile, $json, (New-Object System.Text.UTF8Encoding($false)))
}

# ---------- 检测 VS Code 波形查看插件 ----------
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

$tcCfg = Read-ToolchainConfig

# ---------- 切换波形查看器模式 ----------
if ($Switch) {
    $cur = $tcCfg.waveViewer
    $other = if ($cur -eq 'vscode') { 'gtkwave' } else { 'vscode' }
    $curLabel = if ($cur -eq 'vscode') { 'vscode（VS Code 内置窗口）' } else { 'gtkwave（GTKWave 外部窗口）' }

    $target = ""
    if ($Viewer) {
        $v = $Viewer.Trim().ToLower()
        if ($v -ne 'gtkwave' -and $v -ne 'vscode') {
            Fail ("不支持的查看器模式：" + $Viewer + "（仅支持 gtkwave 或 vscode）") 3
        }
        $target = $v
    }
    else {
        $m1 = if ($cur -eq 'gtkwave') { '   <= 当前选择' } else { '' }
        $m2 = if ($cur -eq 'vscode') { '   <= 当前选择' } else { '' }
        Write-Output ("[信息] 当前波形查看器：" + $curLabel)
        Write-Output ""
        Write-Output "可选模式："
        Write-Output ("  1) gtkwave   使用 GTKWave 外部窗口打开 .vcd" + $m1)
        Write-Output ("  2) vscode    使用 VS Code 内置窗口打开 .vcd" + $m2)
        Write-Output ""
        $sel = Read-Host "输入序号（1-2，直接回车保持当前）"
        if ($null -eq $sel -or $sel.Trim() -eq "") {
            Write-Output ("[保持] 当前模式不变：" + $curLabel)
            exit 0
        }
        $s = $sel.Trim().ToLower()
        if ($s -eq '1' -or $s -eq 'gtkwave') { $target = 'gtkwave' }
        elseif ($s -eq '2' -or $s -eq 'vscode') { $target = 'vscode' }
        else { Fail ("选项无效：" + $sel) 3 }
    }

    Save-ToolchainConfig -OssPath $tcCfg.ossCadSuite -WaveViewer $target
    $newLabel = if ($target -eq 'vscode') { 'vscode（VS Code 内置窗口）' } else { 'gtkwave（GTKWave 外部窗口）' }
    Write-Output ""
    Write-Output ("[完成] 波形查看器已切换为：" + $newLabel)
    Write-Output ("[信息] 已写入：" + $cfgFile)

    # 切到 vscode 模式时只做状态提醒，不弹安装询问
    if ($target -eq 'vscode') {
        $codeCmd = Get-Command code -ErrorAction SilentlyContinue
        if ($codeCmd) {
            $ext = Find-VsCodeWaveExt $codeCmd.Source
            if ($ext) {
                Write-Output ("[信息] 已检测到 VS Code 波形插件：" + $ext)
            }
            else {
                Write-Output "[提示] 当前未检测到 VS Code 波形查看插件，请先运行 安装.cmd 安装后再使用内置波形查看。"
            }
        }
    }
    exit 0
}

# ---------- 定位工程 ----------
$projDir = $PWD.Path
$qpfs = @(Get-ChildItem -LiteralPath $PWD -Filter '*.qpf' -File -ErrorAction SilentlyContinue)
if ($qpfs.Count -eq 0) {
    $qpfs = @(Get-ChildItem -LiteralPath $PWD -Filter '*.qpf' -File -Recurse -Depth 1 -ErrorAction SilentlyContinue)
}
if ($qpfs.Count -eq 1) { $projDir = Split-Path -Path $qpfs[0].FullName -Parent }
elseif ($qpfs.Count -eq 0) { Fail "当前目录（及其下一层）找不到 .qpf 工程文件。" 1 }

# ---------- 选 .vcd ----------
if (-not $Vcd) {
    $all = @(Get-ChildItem -LiteralPath $projDir -Filter '*.vcd' -File -Recurse -Depth 2 -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending)
    if ($all.Count -eq 0) { Fail "找不到 .vcd 波形文件。请先运行仿真。" 2 }

    if ($all.Count -eq 1) {
        $Vcd = $all[0].FullName
    }
    else {
        Write-Output ("[信息] 找到 " + $all.Count + " 个波形文件：")
        Write-Output ""
        Write-Output "序号  文件                          修改时间       大小"
        Write-Output "----  ----------------------------  -------------  --------"
        $i = 0
        foreach ($v in $all) {
            $i++
            "  {0,2}  {1,-28}  {2}  {3,6} KB" -f $i, $v.Name, $v.LastWriteTime.ToString('MM-dd HH:mm:ss'), [math]::Round($v.Length / 1KB, 1) | Write-Output
        }
        Write-Output ""
        $sel = Read-Host "选哪个（1-$($all.Count)，直接回车 = 最新那个）"
        if (-not $sel -or $sel.Trim() -eq "") {
            $Vcd = $all[0].FullName
        }
        else {
            $idx = 0
            if (-not [int]::TryParse($sel.Trim(), [ref]$idx) -or $idx -lt 1 -or $idx -gt $all.Count) {
                Fail ("序号无效：" + $sel) 4
            }
            $Vcd = $all[$idx - 1].FullName
        }
    }
}
if (-not (Test-Path -LiteralPath $Vcd)) { Fail ("指定的波形文件不存在：" + $Vcd) 2 }

# ---------- 决定使用哪个查看器 ----------
$mode = $tcCfg.waveViewer
if ($Viewer) {
    $v = $Viewer.Trim().ToLower()
    if ($v -ne 'gtkwave' -and $v -ne 'vscode') {
        Fail ("不支持的查看器模式：" + $Viewer + "（仅支持 gtkwave 或 vscode）") 3
    }
    $mode = $v
}

Write-Output ("[信息] 波形：" + $Vcd)
Write-Output ("[信息] 查看器模式：" + $mode)

# ---------- 模式 A：VS Code 内置打开 ----------
if ($mode -eq 'vscode') {
    $codeCmd = Get-Command code -ErrorAction SilentlyContinue
    if (-not $codeCmd) {
        Fail "未找到 code 命令，无法用 VS Code 内置打开波形。请将 VS Code 加入 PATH，或运行「切换波形查看器」切回 gtkwave。" 127
    }
    $ext = Find-VsCodeWaveExt $codeCmd.Source
    if (-not $ext) {
        Fail "未检测到 VS Code 波形查看插件（如 VaporView），直接打开 .vcd 只会显示纯文本。`n       请先运行 安装.cmd 安装波形插件，或运行任务「07 切换波形查看器」切回 gtkwave。" 6
    }
    # VaporView：预先准备同名空白 .json 会话文件，避免跑任务/保存时弹出「另存为 Save session」对话框
    if ($ext -match '(?i)vaporview') {
        $sessFile = [System.IO.Path]::ChangeExtension($Vcd, '.json')
        if (-not (Test-Path -LiteralPath $sessFile)) {
            $emptySess = "{`r`n  `"displayedSignals`": [],`r`n  `"autoReload`": true`r`n}`r`n"
            [System.IO.File]::WriteAllText($sessFile, $emptySess, (New-Object System.Text.UTF8Encoding($false)))
        }
    }
    Write-Output ("[打开] 正在 VS Code 中打开波形（插件：" + $ext + "）...")
    Start-Process -FilePath $codeCmd.Source -ArgumentList @('-r', $Vcd) -WindowStyle Hidden
    Write-Output "[完成] 已在 VS Code 中打开波形。"
    exit 0
}

# ---------- 模式 B：GTKWave ----------
$gtkwave = ""
$cands = @()
if ($tcCfg.ossCadSuite) { $cands += (Join-Path $tcCfg.ossCadSuite 'bin\gtkwave.exe') }
if ($env:OSS_CAD_SUITE) { $cands += (Join-Path $env:OSS_CAD_SUITE 'bin\gtkwave.exe') }
$cands += 'D:\tools\oss-cad-suite\bin\gtkwave.exe'
$cmd = Get-Command gtkwave.exe -ErrorAction SilentlyContinue
if ($cmd) { $cands += $cmd.Source }
foreach ($c in $cands) { if ($c -and (Test-Path -LiteralPath $c)) { $gtkwave = $c; break } }
if (-not $gtkwave) { Fail "找不到 gtkwave.exe（应在 D:\tools\oss-cad-suite\bin\）。" 127 }

Write-Output "[打开] 正在启动 GTKWave ..."

$suiteBin = Split-Path $gtkwave -Parent
$suiteLib = Join-Path (Split-Path $suiteBin -Parent) 'lib'
$env:Path = "$suiteBin;$suiteLib;$env:Path"

# 只传 .vcd：信号由你在界面里手动加
Start-Process -FilePath $gtkwave -ArgumentList @($Vcd) -WorkingDirectory (Split-Path $Vcd -Parent) -WindowStyle Hidden
Write-Output "[完成] GTKWave 已启动。"
Write-Output ""
Write-Output "在窗口里这样操作："
Write-Output "  1) 左侧 SST 面板点 > 展开层级，双击信号 → 加进波形区"
Write-Output "     （或选中后点底部 Append / Insert / Replace）"
Write-Output "  2) 显示全程：菜单 Time → Zoom → Zoom Full"
Write-Output "  3) 滚轮缩放，中键拖动平移，左键放 Cursor"
exit 0

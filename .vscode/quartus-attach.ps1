# 把 .vscode（任务 + 脚本）添加或更新到工程目录（无 .vscode = 新增，已有 = 更新覆盖）
# 用法（交互）：双击包根目录的「添加工程.cmd」
# 用法（直接）：powershell -NoProfile -ExecutionPolicy Bypass -File quartus-attach.ps1 -Path "D:\FPGA_Projects" -Yes
param(
    [string]$Path = "",
    [switch]$Yes
)

$ErrorActionPreference = 'Continue'

$here = $PSScriptRoot          # 本脚本所在的 .vscode（就是模板来源）
$templateVscode = $here
$templateParent = Split-Path $templateVscode -Parent
$interactive = (-not $Path)

Write-Output "======================================"
Write-Output "  添加 / 更新工程 .vscode"
Write-Output "======================================"
Write-Output ("模板来源：" + $templateVscode)
if (-not (Test-Path (Join-Path $templateVscode 'tasks.json'))) {
    Write-Output "[失败] 这个目录里没有 tasks.json，不是有效的模板"
    if ($interactive) { Read-Host "按回车关闭" }
    exit 1
}

# ---------- 取 toolchain.json 里的 ossCadSuite 与 waveViewer ----------
$ossPath = ""
$tplWaveViewer = "gtkwave"
$tc = Join-Path $templateVscode 'toolchain.json'
if (Test-Path $tc) {
    try {
        $cfg = Get-Content -LiteralPath $tc -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($cfg.ossCadSuite) { $ossPath = $cfg.ossCadSuite }
        if ($cfg.waveViewer -in @('gtkwave', 'vscode')) { $tplWaveViewer = $cfg.waveViewer }
    } catch { }
}

# 校验：路径无效就依次退回 环境变量 / 常见位置
function Test-Oss([string]$p) { return ($p -and (Test-Path (Join-Path $p 'bin\iverilog.exe'))) }
if (-not (Test-Oss $ossPath)) { $ossPath = '' }
if (-not $ossPath -and $env:OSS_CAD_SUITE -and (Test-Oss $env:OSS_CAD_SUITE)) { $ossPath = $env:OSS_CAD_SUITE }
if (-not $ossPath) {
    foreach ($cand in @('D:\tools\oss-cad-suite', 'C:\tools\oss-cad-suite', 'D:\oss-cad-suite', 'C:\oss-cad-suite',
                        (Join-Path $env:USERPROFILE 'oss-cad-suite'), (Join-Path $env:LOCALAPPDATA 'tools\oss-cad-suite'))) {
        if (Test-Oss $cand) { $ossPath = $cand; break }
    }
}

# ---------- 问路径 ----------
$projInput = $Path
if (-not $projInput) {
    Write-Output ""
    Write-Output "输入要添加或更新 .vscode 的目录（无 .vscode = 新增，已有 = 更新覆盖）："
    Write-Output "  · 单个工程目录（有没有 .qpf 都行）"
    Write-Output "  · 或者装着多个工程的父目录"
    Write-Output "多个用分号 ; 隔开；直接回车退出"
    $projInput = Read-Host "路径"
}

if (-not $projInput) {
    Write-Output "[退出] 没有输入路径"
    if ($interactive) { Read-Host "按回车关闭" }
    exit 0
}

# ---------- 算出要处理哪些目录 ----------
$targets = @()
foreach ($p in ($projInput -split ';')) {
    $p = $p.Trim().Trim('"')
    if (-not $p) { continue }
    if (-not (Test-Path -LiteralPath $p)) {
        Write-Output ("  [!] 路径不存在：" + $p)
        continue
    }
    $resolved = (Resolve-Path -LiteralPath $p).Path

    $selfQpf = @(Get-ChildItem -LiteralPath $resolved -Filter '*.qpf' -File -ErrorAction SilentlyContinue).Count -gt 0
    if ($selfQpf) {
        $targets += $resolved
        continue
    }

    # 当父目录：找"像工程"的子目录（有 .qpf、已有 .vscode、或有 .v/.sv 源码），跳过缓存目录
    $junk = @('db', 'incremental_db', 'output_files', 'simulation', 'tb', 'rtl', '.vscode', '.git')
    $subs = @(Get-ChildItem -LiteralPath $resolved -Directory -ErrorAction SilentlyContinue |
        Where-Object {
            if ($junk -contains $_.Name) { return $false }
            if ($_.FullName -ieq $templateParent) { return $false }
            $hasQpf = @(Get-ChildItem -LiteralPath $_.FullName -Filter '*.qpf' -File -ErrorAction SilentlyContinue).Count -gt 0
            $hasVscode = Test-Path -LiteralPath (Join-Path $_.FullName '.vscode')
            $hasSrc = @(Get-ChildItem -LiteralPath $_.FullName -File -Include '*.v', '*.sv' -ErrorAction SilentlyContinue).Count -gt 0
            return ($hasQpf -or $hasVscode -or $hasSrc)
        })
    if ($subs.Count -gt 0) {
        $targets += @($subs | ForEach-Object { $_.FullName })
    }
    else {
        # 既不是工程、下面也没有工程：就把这个目录本身当作目标（允许无 .qpf）
        $targets += $resolved
    }
}
# 去重并防止覆盖模板来源目录本身
$targets = @($targets | Select-Object -Unique | Where-Object { $_ -ine $templateParent })

if ($targets.Count -eq 0) {
    Write-Output "[未处理] 没有有效的目标目录"
    if ($interactive) { Read-Host "按回车关闭" }
    exit 0
}

# ---------- 分类：无 .vscode = 新增，已有 .vscode = 更新覆盖 ----------
$plan = @()
$addCount = 0
$updCount = 0
foreach ($t in $targets) {
    $hasVscode = Test-Path -LiteralPath (Join-Path $t '.vscode')
    $hasQpf = @(Get-ChildItem -LiteralPath $t -Filter '*.qpf' -File -ErrorAction SilentlyContinue).Count -gt 0
    $mode = if ($hasVscode) { 'update' } else { 'add' }
    if ($mode -eq 'update') { $updCount++ } else { $addCount++ }
    $plan += [pscustomobject]@{
        Dir    = $t
        Mode   = $mode
        HasQpf = $hasQpf
    }
}

$tplFiles = @(Get-ChildItem -LiteralPath $templateVscode -File -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -notin @('devices.cache', 'last-project.json') -and $_.Name -notlike '*.bak*' })

# ---------- 确认 ----------
Write-Output ""
Write-Output "──────── 请确认 ────────"
Write-Output ("  将要处理 " + $plan.Count + " 个目录（新增 " + $addCount + " 个，更新覆盖 " + $updCount + " 个）：")
foreach ($item in $plan) {
    $actTag = if ($item.Mode -eq 'update') { '更新覆盖' } else { '新增' }
    $projTag = if ($item.HasQpf) { '工程' } else { '无 .qpf' }
    Write-Output ("    · " + $item.Dir + "   [" + $actTag + " | " + $projTag + "]")
}
Write-Output ("  模板文件：" + $tplFiles.Count + " 个（更新覆盖时保留各工程原有波形查看器设置）")
Write-Output "────────────────────────"
Write-Output ""

if (-not $Yes) {
    $ans = Read-Host "回车 = 开始执行；输入 n = 取消"
    if ($ans -and $ans.Trim().ToLower() -eq 'n') {
        Write-Output "[取消] 未修改任何文件。"
        if ($interactive) { Read-Host "按回车关闭" }
        exit 0
    }
}

# ---------- 执行 ----------
Write-Output ""
$addedList = @()
$updatedList = @()
foreach ($item in $plan) {
    $proj = $item.Dir
    $dst = Join-Path $proj '.vscode'
    New-Item -ItemType Directory -Force -Path $dst | Out-Null

    # 保留目标工程已配置的 waveViewer（以及在模板未检出 ossPath 时保留目标原本有效的 ossCadSuite）
    $dstTc = Join-Path $dst 'toolchain.json'
    $curWaveViewer = $tplWaveViewer
    $curOssPath = $ossPath
    if (Test-Path -LiteralPath $dstTc) {
        try {
            $dstCfg = Get-Content -LiteralPath $dstTc -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($dstCfg.waveViewer -in @('gtkwave', 'vscode')) { $curWaveViewer = $dstCfg.waveViewer }
            if (-not $curOssPath -and $dstCfg.ossCadSuite -and (Test-Oss $dstCfg.ossCadSuite)) { $curOssPath = $dstCfg.ossCadSuite }
        } catch { }
    }

    $n = 0
    foreach ($src in $tplFiles) {
        Copy-Item -LiteralPath $src.FullName -Destination $dst -Force
        $n++
    }
    # 不搬本机缓存
    Remove-Item (Join-Path $dst 'devices.cache') -Force -ErrorAction SilentlyContinue
    Remove-Item (Join-Path $dst 'last-project.json') -Force -ErrorAction SilentlyContinue

    # 写 toolchain.json
    if ($curOssPath) {
        $json = '{' + "`r`n" + '  "ossCadSuite": "' + $curOssPath.Replace('\', '\\') + '",' + "`r`n" + '  "waveViewer": "' + $curWaveViewer + '"' + "`r`n" + '}' + "`r`n"
        [System.IO.File]::WriteAllText($dstTc, $json, (New-Object System.Text.UTF8Encoding($false)))
    }

    if ($item.Mode -eq 'update') {
        $updatedList += $proj
        Write-Output ("  [已更新] " + $proj + "  (" + $n + " 个文件，保留 waveViewer=" + $curWaveViewer + ")")
    }
    else {
        $addedList += $proj
        Write-Output ("  [已新增] " + $proj + "  (" + $n + " 个文件)")
    }
}

Write-Output ""
Write-Output ("[完成] 共处理 " + ($addedList.Count + $updatedList.Count) + " 个目录（新增 " + $addedList.Count + " 个，更新覆盖 " + $updatedList.Count + " 个）：")
foreach ($d in $addedList) { Write-Output ("       [新增] " + $d) }
foreach ($d in $updatedList) { Write-Output ("       [更新] " + $d) }
Write-Output ""
Write-Output "下一步：用 VS Code 打开这些目录 → Tasks: Run Task 应能看到 13 个任务"
if (-not $ossPath) {
    Write-Output "注意：没读到有效的 ossCadSuite 路径，仿真可能不可用（先跑一次 安装.cmd）"
}
Write-Output ""
if ($interactive) { Read-Host "按回车关闭" }
exit 0

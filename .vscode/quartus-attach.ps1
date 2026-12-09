# 把 .vscode（任务 + 脚本）装进你已有的工程目录（没有 .qpf 也可以）
# 用法：powershell -NoProfile -ExecutionPolicy Bypass -File quartus-attach.ps1
#      或双击包根目录的「添加工程.cmd」
$ErrorActionPreference = 'Continue'

$here = $PSScriptRoot          # 本脚本所在的 .vscode（就是模板来源）
$templateVscode = $here

Write-Output "======================================"
Write-Output "  把 .vscode 装进已有工程"
Write-Output "======================================"
Write-Output ("模板来源：" + $templateVscode)
if (-not (Test-Path (Join-Path $templateVscode 'tasks.json'))) {
    Write-Output "[失败] 这个目录里没有 tasks.json，不是有效的模板"
    Read-Host "按回车关闭"
    exit 1
}

# ---------- 取 toolchain.json 里的 ossCadSuite 与 waveViewer（有就写进目标工程） ----------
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
Write-Output ""
Write-Output "输入要加 .vscode 的目录："
Write-Output "  · 工程目录（有没有 .qpf 都行）"
Write-Output "  · 或者装着多个工程的父目录"
Write-Output "多个用分号 ; 隔开；直接回车退出"
$projInput = Read-Host "路径"

if (-not $projInput) {
    Write-Output "[退出] 没有输入路径"
    Read-Host "按回车关闭"
    exit 0
}

# ---------- 算出要装到哪些目录 ----------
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
        # 自己就是工程
        $targets += $resolved
        continue
    }

    # 当父目录：找"像工程"的子目录（有 .qpf，或有 .v/.sv 源码），跳过缓存目录
    $junk = @('db', 'incremental_db', 'output_files', 'simulation', 'tb', '.vscode', '.git')
    $subs = @(Get-ChildItem -LiteralPath $resolved -Directory -ErrorAction SilentlyContinue |
        Where-Object {
            if ($junk -contains $_.Name) { return $false }
            $hasQpf = @(Get-ChildItem -LiteralPath $_.FullName -Filter '*.qpf' -File -ErrorAction SilentlyContinue).Count -gt 0
            $hasSrc = @(Get-ChildItem -LiteralPath $_.FullName -File -Include '*.v', '*.sv' -ErrorAction SilentlyContinue).Count -gt 0
            return ($hasQpf -or $hasSrc)
        })
    if ($subs.Count -gt 0) {
        $targets += @($subs | ForEach-Object { $_.FullName })
    }
    else {
        # 既不是工程、下面也没有工程：就把这个目录本身当作目标（允许无 .qpf）
        $targets += $resolved
    }
}
$targets = @($targets | Select-Object -Unique)

if ($targets.Count -eq 0) {
    Write-Output "[未安装] 没有有效的目录"
    Read-Host "按回车关闭"
    exit 0
}

# ---------- 确认 ----------
Write-Output ""
Write-Output "──────── 请确认 ────────"
Write-Output ("  将要安装到 " + $targets.Count + " 个目录：")
foreach ($t in $targets) {
    $hasQpf = @(Get-ChildItem -LiteralPath $t -Filter '*.qpf' -File -ErrorAction SilentlyContinue).Count -gt 0
    $tag = if ($hasQpf) { '工程' } else { '无 .qpf' }
    Write-Output ("    · " + $t + "   [" + $tag + "]")
}
Write-Output ("  复制内容：" + $targets.Count + " × .vscode（" + @(Get-ChildItem -LiteralPath $templateVscode -File).Count + " 个文件）")
Write-Output "────────────────────────"
Write-Output ""
$ans = Read-Host "回车 = 开始安装；输入 n = 取消"
if ($ans -and $ans.Trim().ToLower() -eq 'n') {
    Write-Output "[取消] 没有复制任何文件。"
    Read-Host "按回车关闭"
    exit 0
}

# ---------- 执行 ----------
Write-Output ""
$installed = @()
foreach ($proj in $targets) {
    $dst = Join-Path $proj '.vscode'
    New-Item -ItemType Directory -Force -Path $dst | Out-Null

    # 已有 tasks.json 先备份
    $oldTasks = Join-Path $dst 'tasks.json'
    if (Test-Path $oldTasks) {
        Copy-Item $oldTasks ($oldTasks + '.bak-' + (Get-Date -Format 'HHmmss')) -Force
    }

    # 保留目标工程已配置的 waveViewer（没有则沿用模板）
    $dstTc = Join-Path $dst 'toolchain.json'
    $curWaveViewer = $tplWaveViewer
    if (Test-Path $dstTc) {
        try {
            $dstCfg = Get-Content -LiteralPath $dstTc -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($dstCfg.waveViewer -in @('gtkwave', 'vscode')) { $curWaveViewer = $dstCfg.waveViewer }
        } catch { }
    }

    $n = 0
    foreach ($src in @(Get-ChildItem -LiteralPath $templateVscode -File -ErrorAction SilentlyContinue)) {
        Copy-Item -LiteralPath $src.FullName -Destination $dst -Force
        $n++
    }
    # 不搬本机缓存
    Remove-Item (Join-Path $dst 'devices.cache') -Force -ErrorAction SilentlyContinue
    Remove-Item (Join-Path $dst 'last-project.json') -Force -ErrorAction SilentlyContinue

    # 写 toolchain.json
    if ($ossPath) {
        $json = '{' + "`r`n" + '  "ossCadSuite": "' + $ossPath.Replace('\', '\\') + '",' + "`r`n" + '  "waveViewer": "' + $curWaveViewer + '"' + "`r`n" + '}' + "`r`n"
        [System.IO.File]::WriteAllText($dstTc, $json, (New-Object System.Text.UTF8Encoding($false)))
    }

    $installed += $proj
    Write-Output ("  [已装] " + $proj + "  (" + $n + " 个文件)")
}

Write-Output ""
Write-Output ("[完成] 共 " + $installed.Count + " 个目录：")
foreach ($d in $installed) { Write-Output ("       " + $d) }
Write-Output ""
Write-Output "下一步：用 VS Code 打开这些目录 → Tasks: Run Task 应能看到 13 个任务"
if (-not $ossPath) {
    Write-Output "注意：没读到有效的 ossCadSuite 路径，仿真可能不可用（先跑一次 安装.cmd）"
}
Write-Output ""
Read-Host "按回车关闭"
exit 0
# 把最新的 .vscode 模板（tasks.json + 各脚本）同步到所有工程子目录
# 用法：在「仓库」目录下运行（例如 D:\FPGA_Projects\.vscode\quartus-sync.ps1）
#   模板来源 = 本脚本所在的 .vscode 目录
#   目标 = 同一层下所有「含 .qpf 且已有 .vscode」的工程目录
param([switch]$DryRun)

$ErrorActionPreference = 'Continue'

$masterDir = $PSScriptRoot                 # ...\仓库\.vscode
$repoDir = Split-Path $masterDir -Parent   # ...\仓库

if (-not (Test-Path -LiteralPath (Join-Path $masterDir 'tasks.json'))) {
    Write-Output ("[失败] 模板目录里没有 tasks.json：" + $masterDir)
    exit 1
}

# 要同步的文件
$assets = @('tasks.json', 'toolchain.json', 'check-env.ps1') + @(Get-ChildItem -LiteralPath $masterDir -Filter 'quartus-*.ps1' -File | ForEach-Object { $_.Name })
Write-Output ("[信息] 仓库：" + $repoDir)
Write-Output ("[信息] 模板：" + $masterDir)
Write-Output ("[信息] 文件：" + ($assets -join ', '))
Write-Output ""

$projects = @(Get-ChildItem -LiteralPath $repoDir -Directory -ErrorAction SilentlyContinue |
    Where-Object {
        $_.FullName -ne $masterDir -and
        (Test-Path -LiteralPath (Join-Path $_.FullName '.vscode'))
    })

if ($projects.Count -eq 0) {
    Write-Output "[提示] 没有找到带 .vscode 的工程子目录。"
    exit 0
}

$changed = 0
foreach ($p in $projects) {
    $dstDir = Join-Path $p.FullName '.vscode'
    $need = @()
    foreach ($a in $assets) {
        $src = Join-Path $masterDir $a
        $dst = Join-Path $dstDir $a
        if (-not (Test-Path -LiteralPath $src)) { continue }
        if (-not (Test-Path -LiteralPath $dst)) { $need += $a; continue }
        $h1 = (Get-FileHash -LiteralPath $src -Algorithm SHA256).Hash
        $h2 = (Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash
        if ($h1 -ne $h2) { $need += $a }
    }
    if ($need.Count -eq 0) {
        Write-Output ("  [跳过] " + $p.Name + "（已是最新）")
        continue
    }
    if ($DryRun) {
        Write-Output ("  [待更新] " + $p.Name + " -> " + ($need -join ', '))
        continue
    }
    foreach ($a in $need) {
        Copy-Item -LiteralPath (Join-Path $masterDir $a) -Destination $dstDir -Force
    }
    $changed++
    Write-Output ("  [更新] " + $p.Name + " -> " + ($need -join ', '))
}

Write-Output ""
if ($DryRun) { Write-Output ("[预演] " + $projects.Count + " 个工程，未实际修改。") }
else { Write-Output ("[完成] 共 " + $projects.Count + " 个工程，更新 " + $changed + " 个。") }
exit 0
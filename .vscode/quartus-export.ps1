# 导出可移植包：.vscode 模板 + 两个 cmd 入口（可选带示例工程）
# 用法：powershell -File quartus-export.ps1 [-OutDir 目标目录] [-NoProjects]
param(
    [string]$OutDir = "",
    [switch]$NoProjects
)

$ErrorActionPreference = 'Continue'

$repo = Split-Path $PSScriptRoot -Parent
if (-not $OutDir) {
    $OutDir = Join-Path (Split-Path $repo -Parent) ('fpga-port-' + (Get-Date -Format 'yyyyMMdd-HHmm'))
}

Write-Output ("[信息] 仓库：" + $repo)
Write-Output ("[信息] 导出到：" + $OutDir)

$excludeDirNames = @('db', 'incremental_db', 'output_files', 'simulation')
$excludeFiles = @('*.vcd', '*.gtkw', '*.sof', '*.pof', '*.rpt', '*.jdi', 'devices.cache', 'last-project.json', '*.bak*')

function Test-Skip($fileInfo) {
    $fullName = $fileInfo.FullName
    $parts = $fullName.Split([System.IO.Path]::DirectorySeparatorChar)
    foreach ($p in $parts) { if ($excludeDirNames -contains $p) { return $true } }
    $leaf = $fileInfo.Name
    foreach ($pat in $excludeFiles) {
        if ($leaf -like $pat) { return $true }
        if ($leaf -like $pat.Trim('*')) { return $true }
    }
    return $false
}

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

# ---------- 1) .vscode 模板 ----------
$rootVscode = Join-Path $repo '.vscode'
$dstVscode = Join-Path $OutDir '.vscode'
New-Item -ItemType Directory -Force -Path $dstVscode | Out-Null
$nVscode = 0
foreach ($f in @(Get-ChildItem -LiteralPath $rootVscode -File -ErrorAction SilentlyContinue)) {
    if (Test-Skip $f) { continue }
    Copy-Item -LiteralPath $f.FullName -Destination $dstVscode -Force
    $nVscode++
}
Write-Output ("  [复制] .vscode\  " + $nVscode + " 个文件")

# ---------- 2) 示例工程（-NoProjects 时跳过） ----------
$copiedFiles = 0
if (-not $NoProjects) {
    $projects = @(Get-ChildItem -LiteralPath $repo -Directory | Where-Object { $_.Name -ne '.vscode' })
    foreach ($proj in $projects) {
        if (@(Get-ChildItem -LiteralPath $proj.FullName -Filter '*.qpf' -File -ErrorAction SilentlyContinue).Count -eq 0) { continue }
        $dstProj = Join-Path $OutDir $proj.Name
        New-Item -ItemType Directory -Force -Path $dstProj | Out-Null
        $files = @(Get-ChildItem -LiteralPath $proj.FullName -Recurse -File -ErrorAction SilentlyContinue | Where-Object { -not (Test-Skip $_) })
        foreach ($fl in $files) {
            $rel = $fl.FullName.Substring($proj.FullName.Length).TrimStart('\')
            $dst = Join-Path $dstProj $rel
            $dstDir = Split-Path $dst -Parent
            if (-not (Test-Path $dstDir)) { New-Item -ItemType Directory -Force -Path $dstDir | Out-Null }
            Copy-Item -LiteralPath $fl.FullName -Destination $dst -Force
            $copiedFiles++
        }
        Write-Output ("  [复制] " + $proj.Name + "  (" + $files.Count + " 个文件)")
    }
}

# ---------- 3) 两个 cmd 入口 ----------
$installCmd = @"
@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo 正在配置环境...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0.vscode\quartus-setup.ps1"
if errorlevel 1 echo.
echo.
pause
"@
[System.IO.File]::WriteAllText((Join-Path $OutDir '安装.cmd'), ($installCmd -replace "`r?`n", "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
Write-Output "  [生成] 安装.cmd"

$attachCmd = @"
@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo 正在添加/更新工程 .vscode...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0.vscode\quartus-attach.ps1"
if errorlevel 1 echo.
echo.
pause
"@
[System.IO.File]::WriteAllText((Join-Path $OutDir '添加工程.cmd'), ($attachCmd -replace "`r?`n", "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
Write-Output "  [生成] 添加工程.cmd"

# ---------- 4) 说明 ----------
$readme = @'
FPGA 环境安装包
================

两个双击即可运行的入口：

  安装.cmd      配环境：找 Quartus、缺 OSS CAD Suite 自动下载、检测 VS Code 波形插件、写环境变量、体检
  添加工程.cmd  添加或更新工程的 .vscode（无 .vscode 为新增，已有则更新覆盖）

用法
----
1) 先装好 Quartus II 13.0（版本和原来一致）
2) 双击 安装.cmd，按提示走完
3) 双击 添加工程.cmd，输入工程目录（含 .qpf 的目录，或装着多个工程的父目录）
4) 重开 VS Code，打开那个工程目录，Tasks: Run Task 能看到 13 个任务

说明
----
· 全部功能都在 .vscode 里，装到哪个工程都能用
· 环境变量写用户级，不需要管理员
· 每个工程的 .vscode\toolchain.json 记录 OSS CAD Suite 的路径
· 以后工具升级，重跑 添加工程.cmd 即可一键更新覆盖已有工程的 .vscode
'@
[System.IO.File]::WriteAllText((Join-Path $OutDir '如何安装.txt'), $readme, (New-Object System.Text.UTF8Encoding($false)))
Write-Output "  [生成] 如何安装.txt"

# ---------- 5) 打包 ----------
Write-Output ""
Write-Output ("[完成] .vscode " + $nVscode + " 个文件" + $(if ($NoProjects) { "，未含示例工程" } else { "，示例工程 " + $copiedFiles + " 个文件" }))

$zip = $OutDir.TrimEnd('\') + '.zip'
if (Test-Path $zip) { Remove-Item $zip -Force }
try {
    Compress-Archive -Path (Join-Path $OutDir '*') -DestinationPath $zip -CompressionLevel Optimal -Force
    Write-Output ("[打包] " + $zip + "  (" + [math]::Round((Get-Item $zip).Length / 1MB, 2) + " MB)")
}
catch {
    Write-Output ("[警告] 打包失败：" + $_.Exception.Message)
}
Write-Output ""
Write-Output "用法："
Write-Output "  1) 把 zip 拷到目标电脑，解压"
Write-Output "  2) 双击 安装.cmd（配环境）"
Write-Output "  3) 双击 添加工程.cmd（把 .vscode 装进你的工程）"
exit 0
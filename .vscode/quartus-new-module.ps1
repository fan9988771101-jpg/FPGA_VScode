# 新建模块 / 顶层文件：统一在 rtl\ 下生成纯注释 .v 文件、自动登记 .qsf，并可选设为顶层实体
# 用法（任务栏传入）：powershell -File quartus-new-module.ps1 -Sel "模块名|是否设为顶层"
# 用法（命令行直接）：powershell -File quartus-new-module.ps1 -Name uart_tx [-Dir rtl] [-SetTop] [-Force]
param(
    [string]$Name = "",
    [string]$Dir = "rtl",
    [string]$Sel = "",
    [switch]$SetTop,
    [switch]$Force
)

$ErrorActionPreference = 'Continue'

function Fail($msg, $code) {
    Write-Output ""
    Write-Output ("[失败] " + $msg)
    exit $code
}

# ---------- 定位工程 ----------
$projDir = $PWD.Path
$projName = ""
$qpfs = @(Get-ChildItem -LiteralPath $PWD -Filter '*.qpf' -File -ErrorAction SilentlyContinue)
if ($qpfs.Count -eq 0) {
    $qpfs = @(Get-ChildItem -LiteralPath $PWD -Filter '*.qpf' -File -Recurse -Depth 1 -ErrorAction SilentlyContinue)
}
if ($qpfs.Count -eq 1) {
    $projName = $qpfs[0].BaseName
    $projDir = Split-Path -Path $qpfs[0].FullName -Parent
}
elseif ($qpfs.Count -eq 0) { Fail "当前目录（及其下一层）找不到 .qpf 工程文件。" 1 }
else {
    $names = ($qpfs | ForEach-Object { $_.BaseName }) -join ', '
    Fail ("找到多个工程（" + $names + "），请进到具体工程目录再运行。") 1
}

$qsf = Join-Path $projDir ($projName + '.qsf')
if (-not (Test-Path -LiteralPath $qsf)) { Fail ("找不到 " + $qsf) 2 }

# ---------- 解析任务栏参数 -Sel "模块名|是否设为顶层" ----------
if ($Sel) {
    $parts = $Sel -split '\|', 2
    if ($parts.Count -ge 1) { $Name = $parts[0].Trim() }
    if ($parts.Count -ge 2) {
        $flag = $parts[1].Trim()
        if ($flag -match '^(?i)(是|y|yes|true|1)') { $SetTop = $true }
    }
}

# 没给模块名 = 直接回车取消
if (-not $Name) {
    Write-Output ""
    Write-Output "[取消] 未输入模块名，未创建任何文件。"
    exit 0
}
if ($Name -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
    Fail ("模块名只能用字母/数字/下划线，且不能以数字开头（当前：" + $Name + "）") 2
}

# ---------- 固定目录（默认 rtl\） ----------
$Dir = $Dir.Trim().Trim('\', '/')
if ($Dir -eq "" -or $Dir -eq "." -or $Dir -ieq "root") {
    $targetDir = $projDir
    $relPath = $Name + '.v'
}
else {
    $targetDir = Join-Path $projDir $Dir
    $relPath = ($Dir -replace '\\', '/') + '/' + $Name + '.v'
}

$targetFile = Join-Path $targetDir ($Name + '.v')
if ((Test-Path -LiteralPath $targetFile) -and (-not $Force)) {
    Fail ("文件已存在：" + $targetFile + "`n       要覆盖请加 -Force") 4
}

# ---------- 创建纯注释 .v 文件（延续 v1.0 手写风格） ----------
New-Item -ItemType Directory -Force -Path $targetDir | Out-Null
$tpl = @"
// 模块：$Name
// 手写你的 module $Name (...) ... endmodule；保存后 Ctrl+Shift+B 编译
"@
[System.IO.File]::WriteAllText($targetFile, $tpl, (New-Object System.Text.UTF8Encoding($false)))

# ---------- 写入 .qsf（登记 VERILOG_FILE，必要时切换 TOP_LEVEL_ENTITY） ----------
$qsfLines = @(Get-Content -LiteralPath $qsf -Encoding UTF8)
$relNorm = ($relPath -replace '\\', '/').ToLower()
$hasFileReg = $false
$oldTop = ""
$newLines = @()

foreach ($line in $qsfLines) {
    if ($line -match '^\s*set_global_assignment\s+-name\s+(?:VERILOG_FILE|SYSTEMVERILOG_FILE)\s+(.+?)\s*$') {
        $existingRel = ($Matches[1].Trim().Trim('"') -replace '\\', '/').ToLower()
        if ($existingRel -eq $relNorm) { $hasFileReg = $true }
    }
    if ($SetTop -and ($line -match '^\s*set_global_assignment\s+-name\s+TOP_LEVEL_ENTITY\s+')) {
        $oldTop = $line.Trim()
        continue
    }
    $newLines += $line
}

$qsfChanges = @()
if (-not $hasFileReg) {
    $regLine = "set_global_assignment -name VERILOG_FILE $relPath"
    $newLines += $regLine
    $qsfChanges += $regLine
}
if ($SetTop) {
    $topLine = "set_global_assignment -name TOP_LEVEL_ENTITY $Name"
    $newLines += $topLine
    $qsfChanges += $topLine
}

if ($qsfChanges.Count -gt 0) {
    $qsfText = ($newLines -join "`r`n") + "`r`n"
    [System.IO.File]::WriteAllText($qsf, $qsfText, (New-Object System.Text.UTF8Encoding($false)))
}

Write-Output ("[信息] 工程：" + $projName)
Write-Output ("[完成] 已创建：" + $targetFile)
if ($hasFileReg) {
    Write-Output ("[信息] .qsf 已有登记：" + $relPath)
}
else {
    Write-Output ("[登记] set_global_assignment -name VERILOG_FILE " + $relPath)
}
if ($SetTop) {
    if ($oldTop) { Write-Output ("[替换] 原顶层：" + $oldTop) }
    Write-Output ("[顶层] set_global_assignment -name TOP_LEVEL_ENTITY " + $Name)
}

# ---------- 在当前 VS Code 窗口打开新文件 ----------
$codeCmd = (Get-Command code -ErrorAction SilentlyContinue)
if ($codeCmd) {
    try {
        Start-Process -FilePath $codeCmd.Source -ArgumentList @('-r', $targetFile) -WindowStyle Hidden -ErrorAction Stop
    }
    catch { }
}
exit 0

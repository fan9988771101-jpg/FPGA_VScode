# 切换顶层实体：扫描工程源码列出所有模块，选序号写入 .qsf
# 用法（交互）：powershell -File quartus-set-top.ps1 -Pick
# 用法（直接）：powershell -File quartus-set-top.ps1 -Top led_blink
# 用法（只看）：powershell -File quartus-set-top.ps1 -List
param(
    [string]$Top = "",
    [switch]$Pick,
    [switch]$List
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
else { Fail "找到多个工程，请进到具体工程目录再运行。" 1 }

$qsf = Join-Path $projDir ($projName + '.qsf')
if (-not (Test-Path -LiteralPath $qsf)) { Fail ("找不到 " + $qsf) 2 }

# 当前顶层
$curTop = ""
foreach ($line in (Get-Content -LiteralPath $qsf -Encoding ASCII)) {
    if ($line -match '^\s*set_global_assignment\s+-name\s+TOP_LEVEL_ENTITY\s+(\S+)') {
        $curTop = $Matches[1].Trim('"')
    }
}

# ---------- 扫描模块（排除 tb/db/输出目录） ----------
$srcs = @(Get-ChildItem -LiteralPath $projDir -Include '*.v', '*.sv' -File -Recurse -Depth 2 -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -notmatch '\\(tb|db|incremental_db|output_files|simulation)\\' })

$mods = @()
foreach ($s in $srcs) {
    $content = Get-Content -LiteralPath $s.FullName -Raw -Encoding UTF8
    # 去掉注释，避免注释里的 module 字样被当成模块
    $content = [regex]::Replace($content, '(?s)/\*.*?\*/', ' ')
    $content = [regex]::Replace($content, '//[^\r\n]*', ' ')
    foreach ($m in [regex]::Matches($content, '(?im)^\s*module\s+([A-Za-z_][A-Za-z0-9_$]*)')) {
        $mods += [pscustomobject]@{
            Name = $m.Groups[1].Value
            File = $s.FullName.Replace($projDir + '\', '')
        }
    }
}
if ($mods.Count -eq 0) { Fail ("工程里还没有任何 module —— 先在 .v 里写 module ... endmodule。`n       新建工程生成的 .v 只有两行注释，没有任何代码。") 3 }

Write-Output ("[信息] 工程：" + $projName)
if ($curTop) { Write-Output ("[信息] 当前顶层：" + $curTop) }

function Show-Mods {
    param($Mods, $Current)
    Write-Output ""
    Write-Output "序号  模块名                    文件"
    Write-Output "----  ------------------------  ------------------------------"
    $i = 0
    foreach ($m in $Mods) {
        $i++
        $mark = ""
        if ($m.Name -ieq $Current) { $mark = "   <= 当前顶层" }
        "  {0,2}  {1,-24}  {2}{3}" -f $i, $m.Name, $m.File, $mark | Write-Output
    }
}

# ---------- -List：只列出来 ----------
if ($List) {
    Show-Mods -Mods $mods -Current $curTop
    exit 0
}

# ---------- 交互：选序号 ----------
if ($Pick -or $Top -eq "") {
    Show-Mods -Mods $mods -Current $curTop
    Write-Output ""
    $sel = Read-Host "输入要设为顶层的序号（1-$($mods.Count)，直接回车取消）"
    if (-not $sel -or $sel.Trim() -eq "") { Write-Output "[取消] 未修改"; exit 0 }
    $idx = 0
    if (-not [int]::TryParse($sel.Trim(), [ref]$idx) -or $idx -lt 1 -or $idx -gt $mods.Count) {
        Fail ("序号无效：" + $sel) 4
    }
    $Top = $mods[$idx - 1].Name
}

# ---------- 直接指定时校验一下 ----------
if (-not ($mods | Where-Object { $_.Name -ieq $Top })) {
    Write-Output ("[可用模块] " + (($mods | ForEach-Object { $_.Name }) -join ', '))
    Fail ("源码里找不到模块 " + $Top + "。") 5
}

# ---------- 改 .qsf ----------
$lines = @(Get-Content -LiteralPath $qsf -Encoding ASCII)
$kept = @()
$oldTop = ""
foreach ($line in $lines) {
    if ($line -match '^\s*set_global_assignment\s+-name\s+TOP_LEVEL_ENTITY\s+') {
        $oldTop = $line.Trim()
    }
    else { $kept += $line }
}
$newLine = "set_global_assignment -name TOP_LEVEL_ENTITY $Top"
$kept += $newLine
Set-Content -LiteralPath $qsf -Value $kept -Encoding ASCII

Write-Output ""
if ($oldTop) { Write-Output ("[替换] 原顶层：" + $oldTop) }
else { Write-Output "[新增] 原来没有 TOP_LEVEL_ENTITY 设置" }
Write-Output ("[完成] " + $newLine)
Write-Output ""
Write-Output "提示：重新编译（Ctrl+Shift+B）才会按新顶层综合。"
exit 0
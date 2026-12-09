# 运行仿真：用 iverilog 编译 testbench + 设计文件，再用 vvp 执行，产出 .vcd
# 用法：powershell -File quartus-sim.ps1 [-Tb 文件] [-Top 顶层]
param(
    [string]$Tb = "",
    [string]$Top = "",
    [string]$Viewer = "",
    [switch]$Open
)

$ErrorActionPreference = 'Continue'

function Fail($msg, $code) {
    Write-Output ""
    Write-Output ("[失败] " + $msg)
    exit $code
}

# ---------- 定位 iverilog ----------
$iverilog = ""
$cands = @()
# 1) 工程内配置 .vscode\toolchain.json（移植到别的电脑时改这里就行）
$cfgFile = Join-Path $PSScriptRoot 'toolchain.json'
if (Test-Path -LiteralPath $cfgFile) {
    try {
        $cfg = Get-Content -LiteralPath $cfgFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($cfg.ossCadSuite) { $cands += (Join-Path $cfg.ossCadSuite 'bin\iverilog.exe') }
    } catch { }
}
# 2) 环境变量
if ($env:OSS_CAD_SUITE) { $cands += (Join-Path $env:OSS_CAD_SUITE 'bin\iverilog.exe') }
$cands += 'D:\tools\oss-cad-suite\bin\iverilog.exe'
$cmd = Get-Command iverilog.exe -ErrorAction SilentlyContinue
if ($cmd) { $cands += $cmd.Source }
foreach ($c in $cands) { if ($c -and (Test-Path -LiteralPath $c)) { $iverilog = $c; break } }
if (-not $iverilog) {
    Fail "找不到 iverilog.exe。请确认已安装 OSS CAD Suite（D:\tools\oss-cad-suite\bin\iverilog.exe）。" 127
}
$vvp = Join-Path (Split-Path $iverilog -Parent) 'vvp.exe'
if (-not (Test-Path -LiteralPath $vvp)) { Fail ("找不到 vvp.exe：" + $vvp) 127 }

# iverilog 依赖套件自带的 DLL，必须把 bin/lib 加进 PATH，否则报 0xC0000135
$suiteBin = Split-Path $iverilog -Parent
$suiteLib = Join-Path (Split-Path $suiteBin -Parent) 'lib'
$env:Path = "$suiteBin;$suiteLib;$env:Path"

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

# 顶层实体（决定默认 tb 文件名）
if (-not $Top) {
    $qsf = Join-Path $projDir ($projName + '.qsf')
    if (Test-Path -LiteralPath $qsf) {
        $line = Select-String -LiteralPath $qsf -Pattern 'TOP_LEVEL_ENTITY\s+(\S+)' | Select-Object -First 1
        if ($line -and ($line.Line -match 'TOP_LEVEL_ENTITY\s+(\S+)')) { $Top = $Matches[1].Trim('"') }
    }
    if (-not $Top) { $Top = $projName }
}

# ---------- 找 testbench ----------
$tbDir = Join-Path $projDir 'tb'
if (-not $Tb) {
    $preferred = Join-Path $tbDir ($Top + '_tb.v')
    if (Test-Path -LiteralPath $preferred) { $Tb = $preferred }
    elseif (Test-Path -LiteralPath $tbDir) {
        $first = Get-ChildItem -LiteralPath $tbDir -Filter '*_tb.v' -File | Select-Object -First 1
        if ($first) { $Tb = $first.FullName }
    }
}
if (-not $Tb -or -not (Test-Path -LiteralPath $Tb)) {
    Fail ("找不到 testbench。请先用任务「新建 Testbench」生成 tb\" + $Top + "_tb.v，或手动指定 -Tb。") 2
}
# 空文件的 tb 直接给出友好提示（新建 Testbench 生成的就是空白文件）
$tbRaw = (Get-Content -LiteralPath $Tb -Raw -Encoding UTF8)
if (-not $tbRaw -or $tbRaw.Trim() -eq "") {
    Fail ("testbench 是空文件：" + $Tb + "`n       先在里面写 testbench 内容，再运行仿真。") 6
}
Write-Output ("[信息] 工程：" + $projName)
Write-Output ("[信息] testbench：" + $Tb)

# ---------- 收集设计文件：以 .qsf 登记的源文件为准（不扫目录，避免把 db 里的二进制当源码） ----------
$designs = @()
$qsfPath = Join-Path $projDir ($projName + '.qsf')
if (Test-Path -LiteralPath $qsfPath) {
    foreach ($line in (Get-Content -LiteralPath $qsfPath -Encoding ASCII)) {
        if ($line -match '^\s*set_global_assignment\s+-name\s+(?:VERILOG_FILE|SYSTEMVERILOG_FILE)\s+(.+)$') {
            $rel = $Matches[1].Trim().Trim('"')
            $full = if ([System.IO.Path]::IsPathRooted($rel)) { $rel } else { Join-Path $projDir $rel }
            if (Test-Path -LiteralPath $full) { $designs += (Get-Item -LiteralPath $full) }
        }
    }
}
# 兜底：.qsf 里没登记 Verilog 文件时，才扫目录（并排除生成目录）
if ($designs.Count -eq 0) {
    $designs = @(Get-ChildItem -LiteralPath $projDir -Include '*.v', '*.sv' -File -Recurse -Depth 2 -ErrorAction SilentlyContinue |
        Where-Object {
            $_.FullName -notmatch '\\(tb|db|incremental_db|output_files|simulation)\\' -and
            $_.FullName -ne $Tb
        })
}
if ($designs.Count -eq 0) { Fail "没找到可仿真的设计文件（.qsf 里没有 VERILOG_FILE 登记，目录下也没有 .v/.sv）。" 3 }
Write-Output ("[信息] 设计文件：" + $designs.Count + " 个（" + (($designs | ForEach-Object { $_.Name }) -join ', ') + "）")

# ---------- 编译 ----------
$outDir = Join-Path $projDir 'output_files'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$simExe = Join-Path $outDir ($Top + '_tb.vvp')

$args = @('-g2005', '-o', $simExe, $Tb) + ($designs | ForEach-Object { $_.FullName })
Write-Output ("[编译] " + (Split-Path $iverilog -Leaf) + " ...")
$cOut = @(& $iverilog @args 2>&1 | ForEach-Object { "$_" })
$cCode = $LASTEXITCODE
foreach ($l in $cOut) { Write-Output ("  " + $l) }
if ($cCode -ne 0) {
    Fail ("iverilog 编译失败（退出码 " + $cCode + "）。看上面带文件行号的报错。") 4
}

# ---------- 运行 ----------
Write-Output ""
Write-Output "[运行] vvp ..."
Push-Location -LiteralPath $projDir
# 相对路径必须在工程目录下拼，否则 vvp 找不到 .vvp
$simRel = Join-Path 'output_files' (Split-Path $simExe -Leaf)
$rOut = @(& $vvp $simRel 2>&1 | ForEach-Object { "$_" })
$rCode = $LASTEXITCODE
Pop-Location
# 只打印有信息量的行，避免刷屏
foreach ($l in $rOut) {
    if ($l -match '仿真结束|error|Error|warning|Warning|FATAL') { Write-Output ("  " + $l) }
}

Write-Output ""
if ($rCode -ne 0) { Fail ("仿真执行失败（退出码 " + $rCode + "）。") 5 }

# ---------- 自动去重：移除顶层激励中与子模块共享同一 ID 的重复信号定义 ----------
function Remove-VcdDuplicateTopVars([string]$VcdPath) {
    try {
        $headerLines = New-Object System.Collections.Generic.List[string]
        $sr = New-Object System.IO.StreamReader($VcdPath, [System.Text.Encoding]::ASCII)
        $foundEndDef = $false
        $restText = ""
        try {
            while (-not $sr.EndOfStream) {
                $line = $sr.ReadLine()
                $headerLines.Add($line)
                if ($line -match '^\s*\$enddefinitions\b') {
                    $foundEndDef = $true
                    break
                }
            }
            if (-not $foundEndDef) { return }
            $restText = $sr.ReadToEnd()
        }
        finally { $sr.Close() }

        # 第一遍：收集所有子模块（depth >= 2）里的 VCD 信号 ID
        $depth = 0
        $innerIds = New-Object 'System.Collections.Generic.HashSet[string]'
        foreach ($l in $headerLines) {
            if ($l -match '^\s*\$scope\b') { $depth++ }
            elseif ($l -match '^\s*\$upscope\b') { if ($depth -gt 0) { $depth-- } }
            elseif ($depth -ge 2 -and $l -match '^\s*\$var\s+\S+\s+\d+\s+(\S+)\s+') {
                [void]$innerIds.Add($Matches[1])
            }
        }
        if ($innerIds.Count -eq 0) { return }

        # 第二遍：移除顶层（depth == 1）中与子模块重复的信号定义
        $depth = 0
        $newHeader = New-Object System.Collections.Generic.List[string]
        $removed = 0
        foreach ($l in $headerLines) {
            if ($l -match '^\s*\$scope\b') { $depth++; $newHeader.Add($l) }
            elseif ($l -match '^\s*\$upscope\b') { if ($depth -gt 0) { $depth-- }; $newHeader.Add($l) }
            elseif ($depth -eq 1 -and $l -match '^\s*\$var\s+\S+\s+\d+\s+(\S+)\s+' -and $innerIds.Contains($Matches[1])) {
                $removed++
            }
            else { $newHeader.Add($l) }
        }
        if ($removed -eq 0) { return }

        $out = ($newHeader -join "`r`n") + "`r`n" + $restText
        [System.IO.File]::WriteAllText($VcdPath, $out, [System.Text.Encoding]::ASCII)
    }
    catch { }
}

# ---------- 找 .vcd ----------
$vcd = Get-ChildItem -LiteralPath $projDir -Filter '*.vcd' -File -Recurse -Depth 2 -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1

if ($vcd) {
    Remove-VcdDuplicateTopVars $vcd.FullName
    $vcd = Get-Item -LiteralPath $vcd.FullName
    Write-Output ("[完成] 波形：" + $vcd.FullName)
    Write-Output ("       大小 " + [math]::Round($vcd.Length / 1KB, 1) + " KB，生成于 " + $vcd.LastWriteTime.ToString('HH:mm:ss'))
}
else {
    Write-Output "[注意] 仿真跑完了，但没有生成 .vcd。检查 testbench 里有没有 `$dumpfile / `$dumpvars。"
    exit 0
}

# -Open：顺势打开 GTKWave（信号和缩放交给 quartus-wave.ps1）
if ($Open) {
    Write-Output ""
    # 工程里有多个 .vcd 时提示一下（本次打开的是刚生成的这个）
    $others = @(Get-ChildItem -LiteralPath $projDir -Filter '*.vcd' -File -Recurse -Depth 2 -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -ne $vcd.FullName })
    if ($others.Count -gt 0) {
        Write-Output ("[提示] 工程里还有 " + $others.Count + " 个其它 .vcd；要打开别的波形，手动运行 .vscode\quartus-wave.ps1 会列出菜单。")
        Write-Output ""
    }
    $waveScript = Join-Path $PSScriptRoot 'quartus-wave.ps1'
    if (Test-Path -LiteralPath $waveScript) {
        if ($Viewer) { & $waveScript -Vcd $vcd.FullName -Viewer $Viewer }
        else { & $waveScript -Vcd $vcd.FullName }
    }
    else {
        Write-Output ("[提示] 找不到 quartus-wave.ps1，请手动打开：" + $vcd.FullName)
    }
}
else {
    Write-Output ""
    Write-Output "下一步：运行任务「查看波形」，或用 GTKWave 打开上面的 .vcd。"
}
exit 0
# 工具链体检：确认这台机器能不能编译 / 仿真 / 看波形，缺什么会直接说
# 用法：powershell -NoProfile -ExecutionPolicy Bypass -File check-env.ps1
$ErrorActionPreference = 'Continue'

$ok = 0
$bad = 0

function Item($label, $passed, $detail) {
    $tag = if ($passed) { '[OK]  ' } else { '[缺失]' }
    if ($passed) { $script:ok++ } else { $script:bad++ }
    Write-Output ("  {0} {1,-16} {2}" -f $tag, $label, $detail)
}

Write-Output "===== FPGA 工具链体检 ====="
Write-Output ""

# ---------- Quartus ----------
$root = $env:QUARTUS_ROOTDIR
Item 'Quartus 根目录' ([bool]$root -and (Test-Path -LiteralPath $root)) ("= " + $root)

$qsh = Get-Command quartus_sh.exe -ErrorAction SilentlyContinue
Item 'quartus_sh' ([bool]$qsh) ($(if ($qsh) { '-> ' + $qsh.Source } else { 'PATH 里找不到' }))

$qpgm = Get-Command quartus_pgm.exe -ErrorAction SilentlyContinue
Item 'quartus_pgm' ([bool]$qpgm) ($(if ($qpgm) { '-> ' + $qpgm.Source } else { 'PATH 里找不到' }))

$qcpf = Get-Command quartus_cpf.exe -ErrorAction SilentlyContinue
Item 'quartus_cpf' ([bool]$qcpf) ($(if ($qcpf) { '-> ' + $qcpf.Source } else { 'PATH 里找不到' }))

# ---------- OSS CAD Suite（仿真 / 波形）----------
$cfgFile = Join-Path $PSScriptRoot 'toolchain.json'
$cfgPath = ""
if (Test-Path -LiteralPath $cfgFile) {
    try {
        $cfg = Get-Content -LiteralPath $cfgFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($cfg.ossCadSuite) { $cfgPath = $cfg.ossCadSuite }
    } catch { }
}
if (Test-Path -LiteralPath $cfgFile) {
    Item 'toolchain.json' ([bool]$cfgPath -and (Test-Path -LiteralPath $cfgPath)) ($(if ($cfgPath) { 'ossCadSuite = ' + $cfgPath } else { '文件存在但读不出 ossCadSuite' }))
}
else {
    Item 'toolchain.json' $true '没配置，使用默认路径（可选）'
}

function Find-Tool($exe) {
    $cands = @()
    if ($cfgPath) { $cands += (Join-Path $cfgPath ('bin\' + $exe)) }
    if ($env:OSS_CAD_SUITE) { $cands += (Join-Path $env:OSS_CAD_SUITE ('bin\' + $exe)) }
    $cands += ('D:\tools\oss-cad-suite\bin\' + $exe)
    $c = Get-Command $exe -ErrorAction SilentlyContinue
    if ($c) { $cands += $c.Source }
    foreach ($p in $cands) { if ($p -and (Test-Path -LiteralPath $p)) { return $p } }
    return ""
}

foreach ($exe in 'iverilog.exe', 'vvp.exe', 'gtkwave.exe') {
    $p = Find-Tool $exe
    Item $exe ([bool]$p) ($(if ($p) { '-> ' + $p } else { '找不到' }))
}

# ---------- 当前工程 ----------
$qpfs = @(Get-ChildItem -LiteralPath $PWD -Filter '*.qpf' -File -ErrorAction SilentlyContinue)
Item '当前目录工程' ($qpfs.Count -gt 0) ($(if ($qpfs.Count -gt 0) { $qpfs[0].Name } else { '没有 .qpf（不在工程目录里？）' }))

# ---------- 结论 ----------
Write-Output ""
if ($bad -eq 0) {
    Write-Output ("[结论] 全部就绪（" + $ok + " 项通过）")
    exit 0
}
else {
    Write-Output ("[结论] " + $bad + " 项缺失（" + $ok + " 项通过）")
    Write-Output ""
    Write-Output "怎么补："
    Write-Output "  · Quartus II 13.0：装完把 <Quartus目录>\bin64 加进 PATH，并设 QUARTUS_ROOTDIR"
    Write-Output "  · OSS CAD Suite（iverilog/vvp/gtkwave）：解压后改 .vscode\toolchain.json 的 ossCadSuite"
    Write-Output "      https://github.com/YosysHQ/oss-cad-suite-build/releases"
    exit 1
}
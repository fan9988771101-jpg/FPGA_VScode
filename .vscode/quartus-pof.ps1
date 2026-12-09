# 生成固化文件：output_files\<工程>.sof -> <工程>.pof（烧到 EPCS 配置芯片，断电不丢）
# 用法：powershell -NoProfile -ExecutionPolicy Bypass -File quartus-pof.ps1 [-Project 名字] [-ConfigDevice EPCS16]
param(
    [string]$Project = "",
    [string]$Sof = "",
    [string]$Pof = "",
    [string]$ConfigDevice = 'EPCS16'
)

$ErrorActionPreference = 'Continue'

function Fail($msg, $code) {
    Write-Output ""
    Write-Output ("[失败] " + $msg)
    exit $code
}

$root = $env:QUARTUS_ROOTDIR
if (-not $root) { Fail "未设置 QUARTUS_ROOTDIR。" 127 }
$cpf = Join-Path $root 'bin64\quartus_cpf.exe'
if (-not (Test-Path -LiteralPath $cpf)) { Fail ("找不到 quartus_cpf.exe，检查 QUARTUS_ROOTDIR=" + $root) 127 }

# 定位工程（与烧录脚本同一套规则：找不到就往下探一层）
$projDir = $PWD.Path
$projName = ""

if ($Project -and (Test-Path -LiteralPath (Join-Path $PWD ($Project + '.qpf')))) {
    $projName = $Project
}
else {
    $qpfs = @(Get-ChildItem -LiteralPath $PWD -Filter '*.qpf' -File -ErrorAction SilentlyContinue)
    if ($qpfs.Count -eq 0) {
        $qpfs = @(Get-ChildItem -LiteralPath $PWD -Filter '*.qpf' -File -Recurse -Depth 1 -ErrorAction SilentlyContinue)
    }
    if ($qpfs.Count -eq 1) {
        $projName = $qpfs[0].BaseName
        $projDir = Split-Path -Path $qpfs[0].FullName -Parent
    }
    elseif ($qpfs.Count -eq 0) { Fail "当前目录（及其下一层）找不到任何 .qpf 工程文件。" 1 }
    else {
        $names = ($qpfs | ForEach-Object { $_.BaseName }) -join ', '
        Fail ("找到多个工程（" + $names + "），请用 -Project 指定。") 1
    }
}

if (-not $Sof) { $Sof = Join-Path (Join-Path $projDir 'output_files') ($projName + '.sof') }
if (-not (Test-Path -LiteralPath $Sof)) {
    Fail ("找不到比特流：" + $Sof + "`n       请先编译。") 2
}
if (-not $Pof) { $Pof = Join-Path (Join-Path $projDir 'output_files') ($projName + '.pof') }

$sofInfo = Get-Item -LiteralPath $Sof
Write-Output ("[信息] 工程：" + $projName)
Write-Output ("[信息] 输入：" + $sofInfo.FullName + "  " + [math]::Round($sofInfo.Length / 1KB, 1) + " KB")
Write-Output ("[信息] 配置芯片：" + $ConfigDevice)

# EPCS 容量参考，用来提示 sof 是否放得下
$capKB = switch ($ConfigDevice.ToUpper()) {
    'EPCS1' { 128 }
    'EPCS4' { 512 }
    'EPCS16' { 2048 }
    'EPCS64' { 8192 }
    'EPCQ16' { 2048 }
    default { 0 }
}
if ($capKB -gt 0 -and $sofInfo.Length / 1KB -gt $capKB) {
    Fail ("比特流 " + [math]::Round($sofInfo.Length / 1KB, 1) + " KB 超过 " + $ConfigDevice + " 容量 " + $capKB + " KB，换更大的配置芯片。") 3
}

Write-Output ""
Write-Output ("[转换] quartus_cpf -c -d " + $ConfigDevice + " `"" + $sofInfo.FullName + "`" `"" + $Pof + "`"")
$out = @(& $cpf -c -d $ConfigDevice $sofInfo.FullName $Pof 2>&1 | ForEach-Object { "$_" })
$code = $LASTEXITCODE
# 只打印有信息量的行，避免几十行版权声明刷屏
foreach ($l in $out) {
    if ($l -match 'Error|Warning|Info: Convert|Info \(') { Write-Output ("  " + $l.Trim()) }
}

Write-Output ""
if ($code -ne 0 -or -not (Test-Path -LiteralPath $Pof)) {
    Fail ("转换成 .pof 失败（退出码 " + $code + "）。") 4
}

$pofInfo = Get-Item -LiteralPath $Pof
Write-Output ("[完成] 已生成：" + $pofInfo.FullName)
Write-Output ("       大小 " + [math]::Round($pofInfo.Length / 1KB, 1) + " KB")
Write-Output ""
Write-Output "烧录固化文件（需接下载器）："
Write-Output ("  quartus_pgm -m jtag -c `"USB-BlasterII`" -o `"p;" + $pofInfo.FullName + "`"")
exit 0
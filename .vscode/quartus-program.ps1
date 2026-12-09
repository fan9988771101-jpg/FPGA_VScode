# Quartus 一键烧录脚本：自动找下载器、找 .sof、执行 jtag 烧录
# 用法：powershell -NoProfile -ExecutionPolicy Bypass -File quartus-program.ps1 [-Project 名字] [-Sof 路径]
param(
    [string]$Project = "",
    [string]$Sof = ""
)

$ErrorActionPreference = 'Continue'

# 统一的中文失败出口
function Fail($msg, $code) {
    Write-Output ""
    Write-Output ("[失败] " + $msg)
    exit $code
}

# ---------- 0. 定位工具 ----------
$root = $env:QUARTUS_ROOTDIR
if (-not $root) {
    Fail "未设置 QUARTUS_ROOTDIR，无法定位 Quartus 工具。" 127
}
$pgm = Join-Path $root 'bin64\quartus_pgm.exe'
$jt = Join-Path $root 'bin64\jtagconfig.exe'
if (-not (Test-Path -LiteralPath $pgm)) {
    Fail ("找不到 quartus_pgm.exe，检查 QUARTUS_ROOTDIR=" + $root) 127
}

# ---------- 1. 定位工程（找不到就往下找一层，避免工作区根目录下误判） ----------
$projDir = $PWD.Path
$projName = ""

# 显式指定且当前目录确实有同名 .qpf 时优先用
if ($Project -and (Test-Path -LiteralPath (Join-Path $PWD ($Project + '.qpf')))) {
    $projName = $Project
}
else {
    $qpfs = @(Get-ChildItem -LiteralPath $PWD -Filter '*.qpf' -File -ErrorAction SilentlyContinue)
    if ($qpfs.Count -eq 0) {
        # 再往下找一层（工作区根目录套工程子目录的常见结构）
        $qpfs = @(Get-ChildItem -LiteralPath $PWD -Filter '*.qpf' -File -Recurse -Depth 1 -ErrorAction SilentlyContinue)
    }
    if ($qpfs.Count -eq 1) {
        $projName = $qpfs[0].BaseName
        $projDir = Split-Path -Path $qpfs[0].FullName -Parent
    }
    elseif ($qpfs.Count -eq 0) {
        Fail "当前目录（及其下一层）找不到任何 .qpf 工程文件。" 1
    }
    else {
        $names = ($qpfs | ForEach-Object { $_.BaseName }) -join ', '
        Fail ("找到多个工程（" + $names + "），请用 -Project 指定其中一个。") 1
    }
}
Write-Output ("[信息] 工程：" + $projName)

# ---------- 2. 定位比特流 ----------
if (-not $Sof) {
    $Sof = Join-Path (Join-Path $projDir 'output_files') ($projName + '.sof')
}
if (-not (Test-Path -LiteralPath $Sof)) {
    Fail ("找不到比特流：" + $Sof + "`n       请先编译（Ctrl+Shift+B 或任务「Quartus: 编译工程 (--flow compile)」）。") 2
}
$sofInfo = Get-Item -LiteralPath $Sof
Write-Output ("[信息] 比特流：" + $sofInfo.FullName)
Write-Output ("       大小 " + [math]::Round($sofInfo.Length / 1KB, 1) + " KB，生成于 " + $sofInfo.LastWriteTime.ToString('MM-dd HH:mm:ss'))

# ---------- 3. 检测下载器 ----------
Write-Output "[信息] 正在检测下载器 ..."
$list = @(& $pgm -l 2>&1 | ForEach-Object { "$_" })
$cables = @()
foreach ($line in $list) {
    # 形如 "1) USB-BlasterII [USB-1]"
    if ($line -match '^\s*\d+\)\s*(.+?)\s*$') { $cables += $Matches[1] }
}
$noCable = ($list -join "`n") -match 'No JTAG hardware'
if ($noCable -or $cables.Count -eq 0) {
    Fail "没检测到下载器（USB-Blaster）。请确认：`n       1) USB 线插好；`n       2) 驱动装好（设备管理器里应有 USB-Blaster）；`n       3) 板子已上电。" 3
}
$cable = $cables[0]
Write-Output ("[信息] 下载器：" + $cable)

# ---------- 4. 检测板载芯片 ----------
$jtag = @(& $jt 2>&1 | ForEach-Object { "$_" })
# 芯片行形如 "  020F10DD   EP3C(10|5)/EP4CE(10|6)"
$devLine = $jtag | Where-Object { $_ -match '^\s+[0-9A-Fa-f]{8}\s+\S' } | Select-Object -First 1
if (-not $devLine) {
    Fail "下载器在线，但没有识别到芯片。请检查板子供电与 JTAG 排线。" 4
}
Write-Output ("[信息] 芯片：" + $devLine.Trim())

# ---------- 5. 烧录 ----------
# 下载器名形如 "USB-BlasterII [USB-1]" 时，取类型名更兼容
$cableArg = $cable
if ($cable -match '^([^\[]+?)\s*\[') { $cableArg = $Matches[1].Trim() }

$sofArg = "p;" + $sofInfo.FullName
Write-Output ""
Write-Output ("[烧录] quartus_pgm -m jtag -c `"" + $cableArg + "`" -o `"" + $sofArg + "`"")
Write-Output ""

$out = @(& $pgm -m jtag -c $cableArg -o $sofArg 2>&1 | ForEach-Object { "$_" })
$code = $LASTEXITCODE
foreach ($l in $out) { Write-Output ("  " + $l) }

Write-Output ""
if ($code -ne 0) {
    Fail ("烧录失败（退出码 " + $code + "）。常见原因：`n       1) .sof 的器件型号与板上芯片不一致；`n       2) JTAG 速率过高，可换 USB 口或降速；`n       3) 板子未上电。") 5
}
Write-Output "[完成] 烧录成功，FPGA 已配置。"
exit 0
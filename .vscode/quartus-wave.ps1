# 查看波形：用 GTKWave 打开 .vcd（信号手动添加；多个波形时让你选）
# 用法：powershell -File quartus-wave.ps1 [-Vcd 路径]
param([string]$Vcd = "")

$ErrorActionPreference = 'Continue'

function Fail($msg, $code) {
    Write-Output ""
    Write-Output ("[失败] " + $msg)
    exit $code
}

# ---------- 定位工程 ----------
$projDir = $PWD.Path
$qpfs = @(Get-ChildItem -LiteralPath $PWD -Filter '*.qpf' -File -ErrorAction SilentlyContinue)
if ($qpfs.Count -eq 0) {
    $qpfs = @(Get-ChildItem -LiteralPath $PWD -Filter '*.qpf' -File -Recurse -Depth 1 -ErrorAction SilentlyContinue)
}
if ($qpfs.Count -eq 1) { $projDir = Split-Path -Path $qpfs[0].FullName -Parent }
elseif ($qpfs.Count -eq 0) { Fail "当前目录（及其下一层）找不到 .qpf 工程文件。" 1 }

# ---------- 选 .vcd ----------
if (-not $Vcd) {
    $all = @(Get-ChildItem -LiteralPath $projDir -Filter '*.vcd' -File -Recurse -Depth 2 -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending)
    if ($all.Count -eq 0) { Fail "找不到 .vcd 波形文件。请先运行仿真。" 2 }

    if ($all.Count -eq 1) {
        $Vcd = $all[0].FullName
    }
    else {
        Write-Output ("[信息] 找到 " + $all.Count + " 个波形文件：")
        Write-Output ""
        Write-Output "序号  文件                          修改时间       大小"
        Write-Output "----  ----------------------------  -------------  --------"
        $i = 0
        foreach ($v in $all) {
            $i++
            "  {0,2}  {1,-28}  {2}  {3,6} KB" -f $i, $v.Name, $v.LastWriteTime.ToString('MM-dd HH:mm:ss'), [math]::Round($v.Length / 1KB, 1) | Write-Output
        }
        Write-Output ""
        $sel = Read-Host "选哪个（1-$($all.Count)，直接回车 = 最新那个）"
        if (-not $sel -or $sel.Trim() -eq "") {
            $Vcd = $all[0].FullName
        }
        else {
            $idx = 0
            if (-not [int]::TryParse($sel.Trim(), [ref]$idx) -or $idx -lt 1 -or $idx -gt $all.Count) {
                Fail ("序号无效：" + $sel) 4
            }
            $Vcd = $all[$idx - 1].FullName
        }
    }
}
if (-not (Test-Path -LiteralPath $Vcd)) { Fail ("指定的波形文件不存在：" + $Vcd) 2 }

# ---------- 定位 GTKWave ----------
$gtkwave = ""
$cands = @()
$cfgFile = Join-Path $PSScriptRoot 'toolchain.json'
if (Test-Path -LiteralPath $cfgFile) {
    try {
        $cfg = Get-Content -LiteralPath $cfgFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($cfg.ossCadSuite) { $cands += (Join-Path $cfg.ossCadSuite 'bin\gtkwave.exe') }
    } catch { }
}
if ($env:OSS_CAD_SUITE) { $cands += (Join-Path $env:OSS_CAD_SUITE 'bin\gtkwave.exe') }
$cands += 'D:\tools\oss-cad-suite\bin\gtkwave.exe'
$cmd = Get-Command gtkwave.exe -ErrorAction SilentlyContinue
if ($cmd) { $cands += $cmd.Source }
foreach ($c in $cands) { if ($c -and (Test-Path -LiteralPath $c)) { $gtkwave = $c; break } }
if (-not $gtkwave) { Fail "找不到 gtkwave.exe（应在 D:\tools\oss-cad-suite\bin\）。" 127 }

Write-Output ("[信息] 波形：" + $Vcd)
Write-Output "[打开] 正在启动 GTKWave ..."

$suiteBin = Split-Path $gtkwave -Parent
$suiteLib = Join-Path (Split-Path $suiteBin -Parent) 'lib'
$env:Path = "$suiteBin;$suiteLib;$env:Path"

# 只传 .vcd：信号由你在界面里手动加
Start-Process -FilePath $gtkwave -ArgumentList @($Vcd) -WorkingDirectory (Split-Path $Vcd -Parent) -WindowStyle Hidden
Write-Output "[完成] GTKWave 已启动。"
Write-Output ""
Write-Output "在窗口里这样操作："
Write-Output "  1) 左侧 SST 面板点 > 展开层级，双击信号 → 加进波形区"
Write-Output "     （或选中后点底部 Append / Insert / Replace）"
Write-Output "  2) 显示全程：菜单 Time → Zoom → Zoom Full"
Write-Output "  3) 滚轮缩放，中键拖动平移，左键放 Cursor"
exit 0
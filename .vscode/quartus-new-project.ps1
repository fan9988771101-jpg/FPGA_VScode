# 新建 Quartus 工程：终端里选系列和型号（从 Quartus 器件库读，不会被写错）
# 用法（交互）：powershell -File quartus-new-project.ps1 -Pick
# 用法（直接）：powershell -File quartus-new-project.ps1 -Name led -Family "Cyclone IV E" -Device EP4CE6E22C8
param(
    [string]$Name = "",
    [string]$Family = "",
    [string]$Device = "",
    [string]$Top = "",
    [string]$Sel = "",
    [switch]$Pick,
    [switch]$Force
)

$ErrorActionPreference = 'Continue'

function Fail($msg, $code) {
    Write-Output ""
    Write-Output ("[失败] " + $msg)
    exit $code
}

$root = $env:QUARTUS_ROOTDIR
if (-not $root) { Fail "未设置 QUARTUS_ROOTDIR。" 127 }
$qsh = Join-Path $root 'bin64\quartus_sh.exe'
if (-not (Test-Path -LiteralPath $qsh)) { Fail ("找不到 quartus_sh.exe，检查 QUARTUS_ROOTDIR=" + $root) 127 }

# ---------- 读 Quartus 器件库（带缓存） ----------
function Get-DeviceDB {
    $cache = Join-Path $PSScriptRoot 'devices.cache'
    if (Test-Path -LiteralPath $cache) {
        $age = (Get-Date) - (Get-Item -LiteralPath $cache).LastWriteTime
        if ($age.TotalDays -lt 30) {
            try {
                $c = Get-Content -LiteralPath $cache -Raw -Encoding UTF8 | ConvertFrom-Json
                $h = [ordered]@{}
                foreach ($p in $c.PSObject.Properties) { $h[$p.Name] = @($p.Value) }
                return $h
            } catch { }
        }
    }

    $families = @(
        'Cyclone IV E', 'Cyclone IV GX', 'Cyclone III', 'Cyclone III LS', 'Cyclone II', 'Cyclone',
        'MAX II', 'MAX V', 'MAX 10', 'Arria II GX', 'Arria II GZ', 'Arria V', 'Arria V GZ',
        'Stratix III', 'Stratix IV', 'Stratix V'
    )
    $listLiteral = '[list ' + (($families | ForEach-Object { '"' + $_ + '"' }) -join ' ') + ']'
    $tcl = @"
set fams $listLiteral
foreach f `$fams {
    if {[catch {set l [get_part_list -family `$f]} e]} { puts "PF|`$f|0"; continue }
    puts "PF|`$f|[llength `$l]"
    foreach p `$l { puts "P|`$f|`$p" }
}
"@
    $tmp = Join-Path $env:TEMP ('_devdb_' + [guid]::NewGuid().ToString('N') + '.tcl')
    [System.IO.File]::WriteAllText($tmp, $tcl, (New-Object System.Text.UTF8Encoding($false)))
    $out = @(& $qsh -t $tmp 2>&1 | ForEach-Object { "$_" })
    Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue

    $h = [ordered]@{}
    foreach ($line in $out) {
        if ($line -match '^PF\|(.+)\|(\d+)$') { $h[$Matches[1]] = @() }
        elseif ($line -match '^P\|(.+)\|(\S+)$') {
            $f = $Matches[1]; $p = $Matches[2]
            if (-not $h.Contains($f)) { $h[$f] = @() }
            $h[$f] = @($h[$f]) + $p
        }
    }
    # 只留真有器件的系列，并按「常用优先」排序，保证每次顺序一致
    $prefer = @('Cyclone IV E', 'Cyclone IV GX', 'Cyclone III', 'Cyclone III LS', 'Cyclone II', 'Cyclone')
    $h2 = [ordered]@{}
    foreach ($p in $prefer) { if ($h.Contains($p) -and @($h[$p]).Count -gt 0) { $h2[$p] = @($h[$p]) } }
    foreach ($k in ($h.Keys | Sort-Object)) {
        if ($h2.Contains($k)) { continue }
        if (@($h[$k]).Count -gt 0) { $h2[$k] = @($h[$k]) }
    }

    try { ($h2 | ConvertTo-Json -Depth 4) | Set-Content -LiteralPath $cache -Encoding UTF8 } catch { }
    return $h2
}

# ---------- 记住上次用的工程名/器件 ----------
$lastFile = Join-Path $PSScriptRoot 'last-project.json'
$last = $null
if (Test-Path -LiteralPath $lastFile) {
    try { $last = Get-Content -LiteralPath $lastFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }
}


# 任务用 -Sel "工程名|型号" 传入（空值也不会丢参数）
if ($Sel) {
    $parts2 = $Sel -split '\|', 2
    if ($parts2.Count -ge 1) { $Name = $parts2[0].Trim() }
    if ($parts2.Count -ge 2) { $Device = $parts2[1].Trim() }
}

# 没给工程名/型号 = 用户直接回车 = 取消
if (-not $Name) {
    Write-Output ""
    Write-Output "[取消] 没有输入工程名，未创建任何东西。"
    exit 0
}
if (-not $Device) {
    Write-Output ""
    Write-Output "[取消] 没有选择器件型号，未创建任何东西。"
    exit 0
}
if ($Name -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
    Fail ("工程名只能用字母/数字/下划线，且不能以数字开头（当前：" + $Name + "）") 2
}

if (-not $Top) { $Top = $Name }

$interactive = ($Pick -or -not $Name -or -not $Device)

# 下拉框的型号标签可能带系列前缀："Cyclone IV E · EP4CE6E22C8"
if ($Device -match '^\s*(.+?)\s*·\s*(\S+)\s*$') {
    if (-not $Family) { $Family = $Matches[1] }
    $Device = $Matches[2]
}

# ---------- 交互：选系列 → 选型号 ----------
if ($interactive) {
    Write-Output ""
    Write-Output "[信息] 正在读取 Quartus 器件库 ..."
    $db = Get-DeviceDB
    if (-not $db -or $db.Count -eq 0) { Fail "读取 Quartus 器件库失败（检查安装是否完整）。" 3 }

    # 1) 系列
    if (-not $Family -or -not $db.Contains($Family)) {
        Write-Output ""
        Write-Output "可选系列："
        Write-Output "序号  系列                      型号数"
        Write-Output "----  ------------------------  ------"
        $i = 0
        $famList = @($db.Keys)
        foreach ($f in $famList) {
            $i++
            "  {0,2}  {1,-24}  {2,6}" -f $i, $f, @($db[$f]).Count | Write-Output
        }
        Write-Output ""
        $defFam = if ($last -and $last.family -and $db.Contains($last.family)) { [array]::IndexOf($famList, $last.family) + 1 } else { 1 }
        $sel = Read-Host ("选系列（1-" + $famList.Count + "，回车 = " + $defFam + "）")
        $idx = $defFam
        if ($sel -and $sel.Trim() -ne "") {
            if (-not [int]::TryParse($sel.Trim(), [ref]$idx) -or $idx -lt 1 -or $idx -gt $famList.Count) {
                Fail ("序号无效：" + $sel) 4
            }
        }
        $Family = $famList[$idx - 1]
    }

    # 2) 型号：一个输入框，数字=选序号，文字=过滤
    $all = @($db[$Family])

    if (-not $Device) {
        $filter = ''
        while ($true) {
            $cand = if ($filter) { @($all | Where-Object { $_ -match [regex]::Escape($filter) }) } else { $all }
            Write-Output ""
            if ($filter) { Write-Output ("过滤 [" + $filter + "]：" + $cand.Count + " 个 / 共 " + $all.Count) }
            else { Write-Output ("系列 " + $Family + " 共 " + $all.Count + " 个型号") }
            if ($cand.Count -eq 0) {
                Write-Output "  没有匹配，换个关键字"
            }
            else {
                $show = [Math]::Min($cand.Count, 30)
                for ($k = 0; $k -lt $show; $k++) {
                    $mark = if ($last -and $last.device -eq $cand[$k]) { "   <= 上次用的" } else { "" }
                    "  {0,2}  {1}{2}" -f ($k + 1), $cand[$k], $mark | Write-Output
                }
                if ($cand.Count -gt $show) { Write-Output ("  ... 还有 " + ($cand.Count - $show) + " 个，再输入更长的关键字") }
            }
            Write-Output ""
            $sel = Read-Host "输入序号选择，或直接输关键字过滤（回车 = 清空过滤）"
            if (-not $sel -or $sel.Trim() -eq "") { $filter = ''; continue }
            $sel = $sel.Trim()
            if ($sel -match '^\d+$') {
                $idx = 0
                if (-not [int]::TryParse($sel, [ref]$idx) -or $idx -lt 1 -or $idx -gt $cand.Count) {
                    Write-Output ("  [!] 序号超范围（1-" + $cand.Count + "）")
                    continue
                }
                $Device = $cand[$idx - 1]
                break
            }
            $exact = @($all | Where-Object { $_ -eq $sel })
            if ($exact.Count -eq 1) { $Device = $exact[0]; break }
            $filter = $sel
        }
    }
    else {
        # 命令行指定了型号：校验是否存在
        if (-not ($all | Where-Object { $_ -eq $Device })) {
            $near = @($all | Where-Object { $_ -like ($Device.Substring(0, [Math]::Min(6, $Device.Length)) + '*') })
            Write-Output ("[可用型号] " + (($near | Select-Object -First 10) -join ', '))
            Fail ("型号 " + $Device + " 不在 " + $Family + " 的器件库里。") 5
        }
    }
}

else {
    # 命令行/任务给了型号：校验并推导系列
    $db = Get-DeviceDB
    if (-not $db -or $db.Count -eq 0) { Fail "读取 Quartus 器件库失败。" 3 }
    $found = ""
    foreach ($k in @($db.Keys)) {
        if (@($db[$k]) -contains $Device) { $found = $k; break }
    }
    if (-not $found) { Fail ("型号 " + $Device + " 不在 Quartus 器件库里（共 " + (($db.Keys | ForEach-Object { @($db[$_]).Count } | Measure-Object -Sum).Sum) + " 个）。") 5 }
    if (-not $Family) { $Family = $found }
    elseif ($Family -ne $found) { Fail ("型号 " + $Device + " 属于系列 " + $found + "，不是 " + $Family + "。") 6 }
}

Write-Output ""
Write-Output ("[信息] 工程：" + $Name)
Write-Output ("[信息] 器件：" + $Family + " / " + $Device)

# ---------- 先确认，再动手 ----------
Write-Output ""
Write-Output "──────── 请确认 ────────"
Write-Output ("  工程名：" + $Name)
Write-Output ("  器件  ：" + $Family + " / " + $Device)
Write-Output ("  目录  ：" + (Join-Path (Get-Location) $Name))
Write-Output ("  顶层  ：" + $Top)
Write-Output "────────────────────────"
Write-Output ""
$ans = Read-Host "回车 = 创建并打开；输入 n = 取消（什么都不建）"
if ($ans -and $ans.Trim().ToLower() -eq 'n') {
    Write-Output "[取消] 未创建任何东西。"
    exit 0
}

# ---------- 建目录 ----------
$projDir = Join-Path (Get-Location) $Name
$qpf = Join-Path $projDir ($Name + '.qpf')
if ((Test-Path -LiteralPath $qpf) -and (-not $Force)) {
    Fail ("工程已存在：" + $qpf + "`n       要覆盖请加 -Force") 1
}
New-Item -ItemType Directory -Force -Path $projDir | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $projDir '.vscode') | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $projDir 'rtl') | Out-Null

# 顶层 Verilog 模板：统一放在 rtl\ 下，只放注释，代码全部手写
$topPath = Join-Path (Join-Path $projDir 'rtl') ($Name + '.v')
$topTpl = @"
// 顶层模块：$Name
// 手写你的 module ... endmodule；保存后 Ctrl+Shift+B 编译
"@
[System.IO.File]::WriteAllText($topPath, $topTpl, (New-Object System.Text.UTF8Encoding($false)))

# 用 Quartus 自己的 Tcl 接口建工程，保证 .qpf/.qsf 格式与版本一致
$tclPath = Join-Path $projDir '_new_project.tcl'
$tcl = @"
# 由 quartus-new-project.ps1 生成，建完后可删除
project_new $Name -overwrite
set_global_assignment -name FAMILY "$Family"
set_global_assignment -name DEVICE $Device
set_global_assignment -name TOP_LEVEL_ENTITY $Top
set_global_assignment -name VERILOG_FILE rtl/$Name.v
set_global_assignment -name PROJECT_OUTPUT_DIRECTORY output_files
project_close
"@
[System.IO.File]::WriteAllText($tclPath, $tcl, (New-Object System.Text.UTF8Encoding($false)))

Push-Location $projDir
Write-Output "[信息] 正在调用 quartus_sh 建工程 ..."
$out = @(& $qsh -t $tclPath 2>&1 | ForEach-Object { "$_" })
$code = $LASTEXITCODE
Pop-Location
Remove-Item -LiteralPath $tclPath -Force -ErrorAction SilentlyContinue

if ($code -ne 0 -or -not (Test-Path -LiteralPath $qpf)) {
    foreach ($l in $out) { Write-Output ("  " + $l) }
    Fail ("建工程失败（退出码 " + $code + "）。") 2
}

# 记住这次的选择
try {
    @{ name = $Name; family = $Family; device = $Device } | ConvertTo-Json | Set-Content -LiteralPath $lastFile -Encoding UTF8
} catch { }

# 把模板一起放到新工程的 .vscode 下
# 必须整目录扫，不能写死名单——写死的结果是 tasks.json 引用了没拷过来的脚本
$here = $PSScriptRoot
$assets = @('tasks.json', 'toolchain.json', 'check-env.ps1') + @(
    Get-ChildItem -LiteralPath $here -Filter 'quartus-*.ps1' -File -ErrorAction SilentlyContinue |
        ForEach-Object { $_.Name }
)
$copied = 0
foreach ($a in $assets) {
    $src = Join-Path $here $a
    if (Test-Path -LiteralPath $src) {
        Copy-Item -LiteralPath $src -Destination (Join-Path $projDir '.vscode') -Force
        $copied++
    }
}
Write-Output ("[信息] 模板已复制：" + $copied + " 个文件")

Write-Output ""
Write-Output "[完成] 工程已创建："
Write-Output ("  " + $qpf)
Write-Output ("  " + (Join-Path $projDir ($Name + '.qsf')))
Write-Output ("  " + $topPath)
Write-Output ""
Write-Output "下一步："
Write-Output  "  1) Ctrl+Shift+B 编译（产出 output_files\<工程>.sof）"
Write-Output  "  2) 任务「配置引脚」把 clk/led 绑到板子的脚上"

# ---------- 直接在新窗口打开 ----------
$codeCmd = (Get-Command code -ErrorAction SilentlyContinue)
if ($codeCmd) {
    Write-Output ""
    Write-Output ("[打开] 正在新窗口打开：" + $projDir)
    try {
        Start-Process -FilePath $codeCmd.Source -ArgumentList @('-n', $projDir) -WindowStyle Hidden -ErrorAction Stop
    }
    catch {
        Write-Output ("      自动打开失败，请手动执行：code -n `"" + $projDir + "`"")
    }
}
else {
    Write-Output ""
    Write-Output ("[提示] 没找到 code 命令，请手动打开目录：" + $projDir)
}
exit 0

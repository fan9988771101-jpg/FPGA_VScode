# 从 Quartus 器件库生成 tasks.json 的两个 pickString：fpgaFamily + fpgaDevice
# 型号标签形如 "Cyclone IV E · EP4CE6E22C8"，输入系列名即可过滤
# 用法：powershell -File quartus-gen-devices.ps1
$ErrorActionPreference = 'Continue'

$root = $env:QUARTUS_ROOTDIR
if (-not $root) { Write-Output "[failed] QUARTUS_ROOTDIR not set"; exit 127 }
$qsh = Join-Path $root 'bin64\quartus_sh.exe'

$families = @('Cyclone IV E', 'Cyclone IV GX', 'Cyclone III', 'Cyclone III LS', 'Cyclone II', 'Cyclone')
$listLiteral = '[list ' + (($families | ForEach-Object { '"' + $_ + '"' }) -join ' ') + ']'
$tcl = @"
set fams $listLiteral
foreach f `$fams {
    if {[catch {set l [get_part_list -family `$f]} e]} { continue }
    foreach p `$l { puts "P|`$f|`$p" }
}
"@
$tmp = Join-Path $env:TEMP ('_gen_' + [guid]::NewGuid().ToString('N') + '.tcl')
[System.IO.File]::WriteAllText($tmp, $tcl, (New-Object System.Text.UTF8Encoding($false)))
$out = @(& $qsh -t $tmp 2>&1 | ForEach-Object { "$_" })
Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue

$parts = New-Object System.Collections.ArrayList
foreach ($line in $out) {
    if ($line -match '^P\|(.+)\|(\S+)$') { [void]$parts.Add([pscustomobject]@{ Family = $Matches[1]; Part = $Matches[2] }) }
}
if ($parts.Count -eq 0) { Write-Output "[failed] no devices"; exit 1 }
Write-Output ("[info] devices=" + $parts.Count)

$famOpts = @()
foreach ($f in $families) {
    if (@($parts | Where-Object { $_.Family -eq $f }).Count -gt 0) { $famOpts += ('"' + $f + '"') }
}
$famText = '        ' + ($famOpts -join ', ')

# 系列内部按「器件规模 → 封装 → 引脚数 → 速度等级」自然排序
# 例：EP4CE6E22C8 排在 EP4CE10F17C6 前面（6 < 10），而不是字母序
function Get-SortKey([string]$Part) {
    $num = 0; $pkg = ''; $pins = 0; $spd = ''
    if ($Part -match '^[A-Z]+(\d+)([A-Z]+)(\d+)(.*)$') {
        $num = [int]$Matches[1]
        $pkg = $Matches[2]
        $pins = [int]$Matches[3]
        $spd = $Matches[4]
    }
    return ('{0:D4}|{1}|{2:D4}|{3}' -f $num, $pkg, $pins, $spd)
}

$opts = @()
foreach ($f in $families) {
    $sub = @($parts | Where-Object { $_.Family -eq $f })
    $sorted = @($sub | Sort-Object -Property @{ Expression = { Get-SortKey $_.Part } })
    foreach ($p in $sorted) { $opts += ('        "' + $f + ' · ' + $p.Part + '"') }
}
$optsText = $opts -join ",`r`n"

$inputsBlock = @"
"inputs": [
    {
      "id": "projectName",
      "type": "promptString",
      "description": "工程名（同时作为目录名和顶层模块名）",
      "default": "my_fpga_proj"
    },
    {
      "id": "fpgaFamily",
      "type": "pickString",
      "description": "第 1 步：选器件系列",
      "options": [
$famText
      ],
      "default": "Cyclone IV E"
    },
    {
      "id": "fpgaDevice",
      "type": "pickString",
      "description": "第 2 步：选型号（输入系列名可过滤，如 IV E；也可直接输型号 EP4CE6）——共 $($parts.Count) 个",
      "options": [
$optsText
      ],
      "default": "Cyclone IV E · EP4CE6E22C8"
    },
    {
      "id": "configDevice",
      "type": "pickString",
      "description": "板上配置芯片（EPCS 系列，看芯片丝印）",
      "options": ["EPCS4", "EPCS16", "EPCS64"],
      "default": "EPCS16"
    }
  ]
}
"@

$tasksFile = Join-Path $PSScriptRoot 'tasks.json'
$t = [System.Text.Encoding]::UTF8.GetString([System.IO.File]::ReadAllBytes($tasksFile)).TrimStart([char]0xFEFF)
$i = $t.IndexOf('"inputs"')
if ($i -lt 0) { Write-Output "[failed] no inputs"; exit 1 }
$t = $t.Substring(0, $i) + $inputsBlock.TrimEnd() + "`r`n"
[System.IO.File]::WriteAllText($tasksFile, $t, (New-Object System.Text.UTF8Encoding($false)))

try {
    $j = ((($t -split "`n") | Where-Object { $_ -notmatch '^\s*//' }) -join "`n") | ConvertFrom-Json
    $fam = $j.inputs | Where-Object { $_.id -eq 'fpgaFamily' }
    $dev = $j.inputs | Where-Object { $_.id -eq 'fpgaDevice' }
    Write-Output ("[ok] families=" + $fam.options.Count + " devices=" + $dev.options.Count + " tasks=" + $j.tasks.Count)
}
catch {
    Write-Output ("[failed] invalid json: " + $_.Exception.Message)
    exit 1
}
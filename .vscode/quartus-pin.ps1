# 配置引脚：自动从顶层模块源码里解析端口，列表选择后绑定引脚，写入 .qsf
# 用法（交互）：powershell -File quartus-pin.ps1 -Pick
# 用法（直接）：powershell -File quartus-pin.ps1 -Signal clk -Pin 23
# 用法（只看）：powershell -File quartus-pin.ps1 -List
param(
    [switch]$Pick,
    [switch]$List,
    [string]$Signal = "",
    [string]$Pin = "",
    [string]$Map = ""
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

# ---------- 从 .qsf 读当前顶层与已有约束 ----------
$qsfLines = @(Get-Content -LiteralPath $qsf -Encoding ASCII)
$topName = ""
$assigned = @{}
foreach ($line in $qsfLines) {
    if ($line -match '^\s*set_global_assignment\s+-name\s+TOP_LEVEL_ENTITY\s+(\S+)') {
        $topName = $Matches[1].Trim('"')
    }
    if ($line -match '^\s*set_location_assignment\s+(\S+)\s+-to\s+"?([^"\s]+)"?') {
        $assigned[$Matches[2]] = $Matches[1]
    }
}
if (-not $topName) { $topName = $projName }

# ---------- 解析顶层模块的端口 ----------
function Get-ModulePorts {
    param([string]$Dir, [string]$Module)

    $srcs = @(Get-ChildItem -LiteralPath $Dir -Include '*.v', '*.sv', '*.vh', '*.svh' -File -Recurse -Depth 2 -ErrorAction SilentlyContinue)
    $ports = @()

    foreach ($s in $srcs) {
        $content = Get-Content -LiteralPath $s.FullName -Raw -Encoding UTF8
        # 抓 module <名字> ( ... ); 这一段（允许多行、允许 #(参数) 前缀）
        $pat = '(?is)\bmodule\s+' + [regex]::Escape($Module) + '\s*(?:#\s*\(.*?\)\s*)?\((.*?)\)\s*;'
        $m = [regex]::Match($content, $pat)
        if (-not $m.Success) { continue }

        $body = $m.Groups[1].Value
        # 先去掉注释，否则 "// 板上的 LED" 这类注释会被当成端口名
        $body = [regex]::Replace($body, '(?s)/\*.*?\*/', ' ')
        $body = [regex]::Replace($body, '//[^\r\n]*', ' ')
        # 按顶层逗号切分（忽略方括号/圆括号内的逗号）
        $depth = 0; $cur = ''
        $tokens = @()
        foreach ($ch in $body.ToCharArray()) {
            if ($ch -eq '(' -or $ch -eq '[') { $depth++ }
            elseif ($ch -eq ')' -or $ch -eq ']') { $depth-- }
            if ($ch -eq ',' -and $depth -eq 0) { $tokens += $cur; $cur = '' }
            else { $cur += $ch }
        }
        if ($cur.Trim()) { $tokens += $cur }

        foreach ($t in $tokens) {
            $t = $t.Trim()
            if (-not $t) { continue }
            if ($t -notmatch '(?i)\b(input|output|inout)\b') { continue }
            $dir = $Matches[1].ToLower()
            $width = ''
            if ($t -match '(\[[^\]]*\])') { $width = $Matches[1] }
            # 端口名：整段里最后一个标识符
            $ids = [regex]::Matches($t, '[A-Za-z_][A-Za-z0-9_$]*')
            if ($ids.Count -eq 0) { continue }
            $name = $ids[$ids.Count - 1].Value
            if ($name -match '^(?i)(input|output|inout|wire|reg|logic|signed|unsigned)$') { continue }
            $ports += [pscustomobject]@{ Name = $name; Dir = $dir; Width = $width }
        }
        break
    }

    # 非 ANSI 写法兜底：module m(a,b); 再在模块体内声明 input/output
    if ($ports.Count -eq 0) {
        foreach ($s in $srcs) {
            $content = Get-Content -LiteralPath $s.FullName -Raw -Encoding UTF8
            $patBody = '(?is)\bmodule\s+' + [regex]::Escape($Module) + '\b(.*?)\bendmodule'
            $mb = [regex]::Match($content, $patBody)
            if (-not $mb.Success) { continue }
            # 同样先去掉注释
            $bodyTxt = [regex]::Replace($mb.Groups[1].Value, '(?s)/\*.*?\*/', ' ')
            $bodyTxt = [regex]::Replace($bodyTxt, '//[^\r\n]*', ' ')
            foreach ($mm in [regex]::Matches($bodyTxt, '(?im)^\s*(input|output|inout)\b[^;]*;')) {
                $stmt = $mm.Value
                if ($stmt -notmatch '(?i)\b(input|output|inout)\b') { continue }
                $dir = $Matches[1].ToLower()
                $width = ''
                if ($stmt -match '(\[[^\]]*\])') { $width = $Matches[1] }
                $ids = [regex]::Matches(($stmt -replace '^\s*(input|output|inout)',''), '[A-Za-z_][A-Za-z0-9_$]*')
                if ($ids.Count -eq 0) { continue }
                $name = $ids[$ids.Count - 1].Value
                $ports += [pscustomobject]@{ Name = $name; Dir = $dir; Width = $width }
            }
            if ($ports.Count -gt 0) { break }
        }
    }

    return $ports
}

$ports = @(Get-ModulePorts -Dir $projDir -Module $topName)

Write-Output ("[信息] 工程：" + $projName + "    顶层：" + $topName)

if ($ports.Count -eq 0 -and $Signal -eq "") {
    Fail ("没能从源码里解析出顶层 " + $topName + " 的端口。`n       检查：1) 顶层名是否正确；2) 源码是否在工程目录下；3) 端口是否还没写（新建工程的模板端口是空的）；4) 端口是否用了非常规写法。") 3
}

function Show-Ports {
    param($Ports, $Assigned)
    Write-Output ""
    Write-Output "序号  端口名            方向     位宽        当前引脚"
    Write-Output "----  ----------------  -------  ----------  ----------------"
    $i = 0
    foreach ($p in $Ports) {
        $i++
        $cur = if ($Assigned.ContainsKey($p.Name)) { $Assigned[$p.Name] } else { "(未绑定)" }
        $w = if ($p.Width) { $p.Width } else { "" }
        "  {0,2}  {1,-16}  {2,-7}  {3,-10}  {4}" -f $i, $p.Name, $p.Dir, $w, $cur | Write-Output
    }
}

# ---------- -List：只打印端口和当前绑定 ----------
if ($List) {
    Show-Ports -Ports $ports -Assigned $assigned
    exit 0
}

# ---------- -List：只打印端口和当前绑定 ----------
if ($List) {
    Show-Ports -Ports $ports -Assigned $assigned
    exit 0
}

# ---------- 规整引脚号：23 / PIN_23 / pin23 → PIN_23 ----------
function Normalize-Pin {
    param([string]$Raw)
    $x = $Raw.Trim() -replace '^(?i)pin_?', ''
    if ($x -notmatch '^[0-9]+$') { return $null }
    return ('PIN_' + $x)
}

# 收集改动：signal -> 新引脚（空字符串表示清除约束）
$changes = [ordered]@{}

# ---------- 批量指定：-Map "clk=23,led=46" ----------
if ($Map) {
    foreach ($kv in ($Map -split ',')) {
        $pair = $kv.Split('=')
        if ($pair.Count -ne 2) { Fail ("-Map 格式应为 信号=引脚,信号=引脚（收到：" + $kv + "）") 5 }
        $sigName = $pair[0].Trim()
        $pinNorm = Normalize-Pin $pair[1]
        if (-not $pinNorm) { Fail ("引脚号非法：" + $pair[1]) 5 }
        if (-not ($ports | Where-Object { $_.Name -ieq $sigName })) {
            Fail ("顶层 " + $topName + " 没有端口 " + $sigName + "。可用：" + (($ports | ForEach-Object { $_.Name }) -join ', ')) 6
        }
        $changes[$sigName] = $pinNorm
    }
}

# ---------- 交互模式：一次性把所有端口问一遍 ----------
elseif ($Pick -or $Signal -eq "") {
    Show-Ports -Ports $ports -Assigned $assigned
    Write-Output ""
    Write-Output "逐个输入引脚号（直接回车 = 跳过/保持当前值；输入 - = 清除该约束）"
    Write-Output ""

    $i = 0
    foreach ($p in $ports) {
        $i++
        $cur = if ($assigned.ContainsKey($p.Name)) { $assigned[$p.Name] } else { "" }
        $hint = if ($cur) { " [当前 " + $cur + "]" } else { " [未绑定]" }
        $w = if ($p.Width) { " " + $p.Width } else { "" }
        $prompt = "[$i/$($ports.Count)] " + $p.Name + $w + " (" + $p.Dir + ")" + $hint + " 引脚号"
        $in = Read-Host $prompt
        if ($null -eq $in -or $in.Trim() -eq "") { continue }      # 跳过
        if ($in.Trim() -eq "-") { $changes[$p.Name] = ""; continue }  # 清除
        $norm = Normalize-Pin $in
        if (-not $norm) {
            Write-Output ("      [!] " + $in + " 不是合法引脚号，跳过 " + $p.Name)
            continue
        }
        $changes[$p.Name] = $norm
    }

    if ($changes.Count -eq 0) { Write-Output ""; Write-Output "[取消] 未做任何修改"; exit 0 }
}

# ---------- 单个指定：-Signal clk -Pin 23（兼容旧用法） ----------
else {
    $norm = Normalize-Pin $Pin
    if (-not $norm) { Fail ("引脚号只能是数字，例如 23（当前输入：" + $Pin + "）。") 5 }
    if (-not ($ports | Where-Object { $_.Name -ieq $Signal })) {
        Fail ("顶层 " + $topName + " 没有端口 " + $Signal + "。") 6
    }
    $changes[$Signal] = $norm
}

# ---------- 查重：同一个引脚不能给两个信号 ----------
$byPin = @{}
foreach ($s in $changes.Keys) {
    $v = $changes[$s]
    if (-not $v) { continue }
    if ($byPin.ContainsKey($v)) {
        Fail ("引脚 " + $v + " 被重复分配：" + $byPin[$v] + " 和 " + $s + "。本次未修改任何文件。") 7
    }
    $byPin[$v] = $s
}

# ---------- 沿用 .qsf 里已有的大小写，避免 led / LED 两套写法 ----------
$resolved = [ordered]@{}
foreach ($s in $changes.Keys) {
    $exist = @($assigned.Keys | Where-Object { $_ -ieq $s })
    $name = if ($exist.Count -gt 0) { $exist[0] } else { $s }
    $resolved[$name] = $changes[$s]
}

# ---------- 一次性改 .qsf ----------
$keep = @()
foreach ($line in $qsfLines) {
    $drop = $false
    foreach ($s in $resolved.Keys) {
        if ($line -match ('^\s*set_location_assignment\s+\S+\s+-to\s+"?' + [regex]::Escape($s) + '"?\s*$')) { $drop = $true; break }
    }
    if (-not $drop) { $keep += $line }
}

$added = @()
foreach ($s in $resolved.Keys) {
    $v = $resolved[$s]
    if ($v) {
        $line = "set_location_assignment $v -to $s"
        $keep += $line
        $added += $line
    }
    else {
        $added += ("[清除] " + $s)
    }
}
Set-Content -LiteralPath $qsf -Value $keep -Encoding ASCII

Write-Output ""
Write-Output "=== 本次写入 ==="
foreach ($a in $added) { Write-Output ("  " + $a) }
Write-Output ""
Write-Output ("[完成] 共处理 " + $resolved.Count + " 个信号，写入 " + $qsf)

# 未绑定的还有哪些
$noPin = @($ports | Where-Object { $n = $_.Name; -not ($keep | Where-Object { $_ -match ('-to\s+"?' + [regex]::Escape($n) + '"?\s*$') }) })
if ($noPin.Count -gt 0) {
    Write-Output ("[提醒] 还有 " + $noPin.Count + " 个端口没有引脚约束：" + (($noPin | ForEach-Object { $_.Name }) -join ', '))
}
Write-Output ""
Write-Output "提示：重新编译（Ctrl+Shift+B）后约束才生效。"
exit 0
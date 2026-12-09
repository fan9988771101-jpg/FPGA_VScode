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
$qsfLines = @(Get-Content -LiteralPath $qsf -Encoding UTF8)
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

# ---------- 辅助：从指定下标起提取一对平衡圆括号内部内容 ----------
function Read-BalancedParen {
    param([string]$Text, [int]$OpenIndex)
    if ($OpenIndex -lt 0 -or $OpenIndex -ge $Text.Length -or $Text[$OpenIndex] -ne '(') { return $null }
    $depth = 0
    for ($i = $OpenIndex; $i -lt $Text.Length; $i++) {
        $c = $Text[$i]
        if ($c -eq '(') { $depth++ }
        elseif ($c -eq ')') {
            $depth--
            if ($depth -eq 0) {
                return [pscustomobject]@{
                    Inner    = $Text.Substring($OpenIndex + 1, $i - $OpenIndex - 1)
                    EndIndex = $i
                }
            }
        }
    }
    return $null
}

# ---------- 解析顶层模块的端口 ----------
function Get-ModulePorts {
    param([string]$Dir, [string]$Module)

    $srcs = @(Get-ChildItem -LiteralPath $Dir -Include '*.v', '*.sv', '*.vh', '*.svh' -File -Recurse -Depth 2 -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -notmatch '\\(tb|db|incremental_db|output_files|simulation)\\' })
    $ports = @()

    foreach ($s in $srcs) {
        $raw = Get-Content -LiteralPath $s.FullName -Raw -Encoding UTF8
        if (-not $raw) { continue }
        # 先去掉注释，防止注释里的括号/关键字干扰解析
        $content = [regex]::Replace($raw, '(?s)/\*.*?\*/', ' ')
        $content = [regex]::Replace($content, '//[^\r\n]*', ' ')

        $mHead = [regex]::Match($content, '(?is)\bmodule\s+' + [regex]::Escape($Module) + '\b')
        if (-not $mHead.Success) { continue }

        $pos = $mHead.Index + $mHead.Length
        while ($pos -lt $content.Length -and [char]::IsWhiteSpace($content[$pos])) { $pos++ }
        # 跳过可选的 #(参数列表)，支持嵌套括号
        if ($pos -lt $content.Length -and $content[$pos] -eq '#') {
            $pos++
            while ($pos -lt $content.Length -and [char]::IsWhiteSpace($content[$pos])) { $pos++ }
            $paramBlk = Read-BalancedParen -Text $content -OpenIndex $pos
            if (-not $paramBlk) { continue }
            $pos = $paramBlk.EndIndex + 1
            while ($pos -lt $content.Length -and [char]::IsWhiteSpace($content[$pos])) { $pos++ }
        }
        $portBlk = Read-BalancedParen -Text $content -OpenIndex $pos
        if (-not $portBlk) { continue }

        $body = $portBlk.Inner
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

        # ANSI 端口列表：支持逗号连写（如 input wire clk, rst_n）继承前一项的方向与位宽
        $lastDir = ''
        $lastWidth = ''
        foreach ($t in $tokens) {
            $t = $t.Trim()
            if (-not $t) { continue }
            $tClean = [regex]::Replace($t, '=.*$', '').Trim()
            if ($tClean -match '(?i)\b(input|output|inout)\b') {
                $dir = $Matches[1].ToLower()
                $width = ''
                if ($tClean -match '(\[[^\]]*\])') { $width = $Matches[1] }
                $lastDir = $dir
                $lastWidth = $width
            }
            elseif ($lastDir) {
                $dir = $lastDir
                $width = if ($tClean -match '(\[[^\]]*\])') { $Matches[1] } else { $lastWidth }
            }
            else {
                continue
            }
            # 端口名：整段里最后一个标识符
            $ids = [regex]::Matches($tClean, '[A-Za-z_][A-Za-z0-9_$]*')
            if ($ids.Count -eq 0) { continue }
            $name = $ids[$ids.Count - 1].Value
            if ($name -match '^(?i)(input|output|inout|wire|reg|logic|signed|unsigned)$') { continue }
            $ports += [pscustomobject]@{ Name = $name; Dir = $dir; Width = $width }
        }
        break
    }

    # 非 ANSI 写法兜底：module m(a,b); 再在模块体内声明 input/output（同样支持逗号连写）
    if ($ports.Count -eq 0) {
        foreach ($s in $srcs) {
            $raw = Get-Content -LiteralPath $s.FullName -Raw -Encoding UTF8
            if (-not $raw) { continue }
            $content = [regex]::Replace($raw, '(?s)/\*.*?\*/', ' ')
            $content = [regex]::Replace($content, '//[^\r\n]*', ' ')
            $patBody = '(?is)\bmodule\s+' + [regex]::Escape($Module) + '\b(.*?)\bendmodule'
            $mb = [regex]::Match($content, $patBody)
            if (-not $mb.Success) { continue }
            $bodyTxt = $mb.Groups[1].Value
            foreach ($mm in [regex]::Matches($bodyTxt, '(?im)^\s*(input|output|inout)\b[^;]*;')) {
                $stmt = $mm.Value.Trim().TrimEnd(';')
                if ($stmt -notmatch '(?i)\b(input|output|inout)\b') { continue }
                $dir = $Matches[1].ToLower()
                $width = ''
                if ($stmt -match '(\[[^\]]*\])') { $width = $Matches[1] }
                $rest = $stmt -replace '^\s*(?i)(input|output|inout)\b', ''
                $rest = [regex]::Replace($rest, '\[[^\]]*\]', ' ')
                foreach ($part in ($rest -split ',')) {
                    $ids = [regex]::Matches($part, '[A-Za-z_][A-Za-z0-9_$]*')
                    if ($ids.Count -eq 0) { continue }
                    $name = $ids[$ids.Count - 1].Value
                    if ($name -match '^(?i)(input|output|inout|wire|reg|logic|signed|unsigned)$') { continue }
                    $ports += [pscustomobject]@{ Name = $name; Dir = $dir; Width = $width }
                }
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

# ---------- 规整引脚号：23 / PIN_23 / E1 / pin_aa12 → PIN_23 / PIN_E1 / PIN_AA12 ----------
function Normalize-Pin {
    param([string]$Raw)
    $x = $Raw.Trim() -replace '^(?i)pin_?', ''
    if ($x -notmatch '^[A-Za-z]{0,2}[0-9]{1,3}$') { return $null }
    return ('PIN_' + $x.ToUpper())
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
    if (-not $norm) { Fail ("引脚号格式非法，例如 23 或 E1（当前输入：" + $Pin + "）。") 5 }
    if (-not ($ports | Where-Object { $_.Name -ieq $Signal })) {
        Fail ("顶层 " + $topName + " 没有端口 " + $Signal + "。") 6
    }
    $changes[$Signal] = $norm
}

# ---------- 沿用 .qsf 里已有的大小写，避免 led / LED 两套写法 ----------
$resolved = [ordered]@{}
foreach ($s in $changes.Keys) {
    $exist = @($assigned.Keys | Where-Object { $_ -ieq $s })
    $name = if ($exist.Count -gt 0) { $exist[0] } else { $s }
    $resolved[$name] = $changes[$s]
}

# ---------- 查重：合并 .qsf 已有约束与本次改动，同一引脚不能给两个信号 ----------
$finalAssigned = [ordered]@{}
foreach ($k in $assigned.Keys) { $finalAssigned[$k] = $assigned[$k] }
foreach ($s in $resolved.Keys) {
    if ($resolved[$s]) { $finalAssigned[$s] = $resolved[$s] }
    else { $finalAssigned.Remove($s) }
}
$byPin = @{}
foreach ($s in $finalAssigned.Keys) {
    $v = $finalAssigned[$s].ToUpper()
    if (-not $v) { continue }
    if ($byPin.ContainsKey($v)) {
        Fail ("引脚 " + $v + " 被重复分配：" + $byPin[$v] + " 和 " + $s + "。本次未修改任何文件。") 7
    }
    $byPin[$v] = $s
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
[System.IO.File]::WriteAllText($qsf, (($keep -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($false)))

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
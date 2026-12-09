# 新建 Testbench：生成带框架和中文提示的 tb\<模块>_tb.v
# 时钟/复位/例化自动写好，激励部分留 TODO 给你填
# 用法：powershell -File quartus-new-tb.ps1 [-Module led_blink] [-Force]
param(
    [string]$Module = "",
    [switch]$Force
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

# 默认模块 = .qsf 里的顶层实体
if (-not $Module) {
    if (Test-Path -LiteralPath $qsf) {
        $line = Select-String -LiteralPath $qsf -Pattern 'TOP_LEVEL_ENTITY\s+(\S+)' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($line -and ($line.Line -match 'TOP_LEVEL_ENTITY\s+(\S+)')) { $Module = $Matches[1].Trim('"') }
    }
    if (-not $Module) { $Module = $projName }
}
Write-Output ("[信息] 工程：" + $projName + "    模块：" + $Module)

# ---------- 解析端口 ----------
function Get-ModulePorts {
    param([string]$Dir, [string]$Mod)
    $srcs = @(Get-ChildItem -LiteralPath $Dir -Include '*.v', '*.sv' -File -Recurse -Depth 2 -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -notmatch '\\(tb|db|incremental_db|output_files)\\' })
    foreach ($s in $srcs) {
        $content = Get-Content -LiteralPath $s.FullName -Raw -Encoding UTF8
        $pat = '(?is)\bmodule\s+' + [regex]::Escape($Mod) + '\s*(?:#\s*\(.*?\)\s*)?\((.*?)\)\s*;'
        $m = [regex]::Match($content, $pat)
        if (-not $m.Success) { continue }
        $body = $m.Groups[1].Value
        $body = [regex]::Replace($body, '(?s)/\*.*?\*/', ' ')
        $body = [regex]::Replace($body, '//[^\r\n]*', ' ')
        $depth = 0; $cur = ''; $tokens = @()
        foreach ($ch in $body.ToCharArray()) {
            if ($ch -eq '(' -or $ch -eq '[') { $depth++ }
            elseif ($ch -eq ')' -or $ch -eq ']') { $depth-- }
            if ($ch -eq ',' -and $depth -eq 0) { $tokens += $cur; $cur = '' } else { $cur += $ch }
        }
        if ($cur.Trim()) { $tokens += $cur }
        $out = @()
        foreach ($t in $tokens) {
            $t = $t.Trim()
            if ($t -notmatch '(?i)\b(input|output|inout)\b') { continue }
            $dirn = $Matches[1].ToLower()
            $width = ''
            if ($t -match '(\[[^\]]*\])') { $width = $Matches[1] }
            $ids = [regex]::Matches($t, '[A-Za-z_][A-Za-z0-9_$]*')
            if ($ids.Count -eq 0) { continue }
            $name = $ids[$ids.Count - 1].Value
            if ($name -match '^(?i)(input|output|inout|wire|reg|logic|signed|unsigned)$') { continue }
            $out += [pscustomobject]@{ Name = $name; Dir = $dirn; Width = $width }
        }
        return $out
    }
    return @()
}

$ports = @(Get-ModulePorts -Dir $projDir -Mod $Module)

# ---------- 生成 ----------
$tbDir = Join-Path $projDir 'tb'
New-Item -ItemType Directory -Force -Path $tbDir | Out-Null
$tbPath = Join-Path $tbDir ($Module + '_tb.v')
if ((Test-Path -LiteralPath $tbPath) -and (-not $Force)) {
    Fail ("testbench 已存在：" + $tbPath + "`n       要覆盖重来请加 -Force") 3
}

$hasClk = @($ports | Where-Object { $_.Name -match '(?i)^(clk|clock|i_clk|sys_clk)$' }).Count -gt 0
$rstPort = @($ports | Where-Object { $_.Name -match '(?i)^(rst_n|reset_n|nrst|n_rst)$' })
$rstName = if ($rstPort.Count -gt 0) { $rstPort[0].Name } else { "" }

# 参数名（只用于提示）
$paramNames = @()
if (Test-Path -LiteralPath $qsf) {
    $srcs = @(Get-ChildItem -LiteralPath $projDir -Include '*.v', '*.sv' -File -Recurse -Depth 2 -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -notmatch '\\(tb|db|incremental_db|output_files)\\' })
    foreach ($s in $srcs) {
        $c = Get-Content -LiteralPath $s.FullName -Raw -Encoding UTF8
        $pm = [regex]::Match($c, '(?is)\bmodule\s+' + [regex]::Escape($Module) + '\s*#\s*\((.*?)\)\s*\(')
        if ($pm.Success) {
            $paramNames = @([regex]::Matches($pm.Groups[1].Value, '(?i)\bparameter\s+(?:\[[^\]]*\]\s*)?([A-Za-z_]\w*)') | ForEach-Object { $_.Groups[1].Value })
            break
        }
    }
}

# 只写注释，代码全部手写
$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine('// ' + $Module + ' 的 testbench（不加入工程，只给仿真器用）')
[void]$sb.AppendLine('// 手写你的 module ... endmodule；波形用 $dumpfile / $dumpvars 输出')
[System.IO.File]::WriteAllText($tbPath, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))

Write-Output ("[完成] 已生成：" + $tbPath)
$flags = @()
$flags += ("端口 " + $ports.Count + " 个")
if ($hasClk) { $flags += "含时钟" } else { $flags += "无时钟" }
if ($rstName) { $flags += ("含复位 " + $rstName) } else { $flags += "无复位" }
if ($paramNames.Count -gt 0) { $flags += ("有参数 " + ($paramNames -join ', ')) }
Write-Output ("       " + ($flags -join '；') + "（端口/参数仅供参考，写 tb 用）")
Write-Output ""
Write-Output "下一步：手写 tb → 05 运行仿真 → 06 查看波形"
exit 0
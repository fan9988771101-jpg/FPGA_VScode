# Quartus 编译包装器：把子进程输出逐行当字符串吐回，保证行首干净
# 用法：powershell -File quartus-build.ps1 [-Project 名字.qpf]
#   按 Quartus 习惯：一个目录对应一个工程，直接编该目录下的 .qpf
#   目录里有多个工程时报错，让你进到具体工程目录（不做猜测）
param([string]$Project = "")

$ErrorActionPreference = 'Continue'

# 定位 quartus_sh：优先用 QUARTUS_ROOTDIR，拼不到就报错退出
$exe = Join-Path $env:QUARTUS_ROOTDIR 'bin64\quartus_sh.exe'

if (-not (Test-Path -LiteralPath $exe)) {
    Write-Output "ERROR: 找不到 quartus_sh.exe，QUARTUS_ROOTDIR=$env:QUARTUS_ROOTDIR"
    exit 127
}

# ---------- 定位工程：目录即工程，和 Quartus 的用法一致 ----------
$projPath = ""

if ($Project -ne "") {
    if (Test-Path -LiteralPath $Project) {
        $projPath = (Resolve-Path -LiteralPath $Project).Path
    }
    else {
        Write-Output ("ERROR: 指定的工程不存在：" + $Project)
        exit 2
    }
}
else {
    $cands = @(Get-ChildItem -LiteralPath (Get-Location) -Filter '*.qpf' -File -ErrorAction SilentlyContinue)
    if ($cands.Count -eq 1) {
        $projPath = $cands[0].FullName
        Write-Output ("[信息] 工程：" + $projPath)
    }
    elseif ($cands.Count -eq 0) {
        # 兼容「工作区根目录套工程子目录」的结构，但只在结果唯一时才用
        $deep = @(Get-ChildItem -LiteralPath (Get-Location) -Filter '*.qpf' -File -Recurse -Depth 1 -ErrorAction SilentlyContinue)
        if ($deep.Count -eq 1) {
            $projPath = $deep[0].FullName
            Write-Output ("[信息] 工程（下一层）：" + $projPath)
        }
        else {
            Write-Output "ERROR: 当前目录没有 .qpf 工程文件。请进到工程目录再编译。"
            exit 2
        }
    }
    else {
        Write-Output "ERROR: 当前目录有多个工程，无法确定编哪个。请进到具体工程目录："
        foreach ($c in $cands) { Write-Output ("       " + $c.FullName) }
        exit 2
    }
}

# ---------- 编译 ----------
# 切到工程所在目录，保证 .qpf 里的相对路径（源文件/输出目录）解析正确
$projDir = Split-Path -Path $projPath -Parent
$projName = Split-Path -Path $projPath -Leaf
Push-Location -LiteralPath $projDir

# 顺便把当前顶层实体打出来，让「编的是谁」一眼可见
$qsf = [System.IO.Path]::ChangeExtension($projPath, '.qsf')
if (Test-Path -LiteralPath $qsf) {
    $topLine = Select-String -LiteralPath $qsf -Pattern '^\s*set_global_assignment\s+-name\s+TOP_LEVEL_ENTITY\s+(\S+)' -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if ($topLine -and ($topLine.Line -match 'TOP_LEVEL_ENTITY\s+(\S+)')) {
        Write-Output ("[信息] 顶层实体：" + $Matches[1].Trim('"'))
    }
}
Write-Output ("[信息] 编译：" + $projName + "   目录：" + $projDir)

# 2>&1 把 stderr 并入管道，再逐行转成普通字符串输出（不带 ErrorRecord 装饰）
& $exe --flow compile $projName 2>&1 | ForEach-Object { "$_" }
$code = $LASTEXITCODE
Pop-Location

# 把 Quartus 的退出码原样传给 VS Code，任务失败才能被识别
exit $code
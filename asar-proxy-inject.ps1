# Gemini 桌面版不读系统代理，只认 Chromium 的 --proxy-server 开关。
# 这里把 app.asar 解开，在入口 js 最前面插一段 app.commandLine.appendSwitch 的代码，再打回原处；
# 默认一起带上 --ignore-certificate-errors，原文件先留一份 app.asar.bak，-Revert 从备份还原。
param(
    [string[]]$Path,          # 不填就找 %LOCALAPPDATA%\Google\Gemini 下的 app.asar
    [string]$Proxy = "127.0.0.1:8080",
    [switch]$NoCertBypass,    # 不带 --ignore-certificate-errors
    [switch]$Revert           # 从 .bak 还原
)

$ErrorActionPreference = "Stop"
$Marker = "[Added by Proxy Script]"

function Find-AsarFiles {
    param([string[]]$Paths)
    $list = New-Object System.Collections.Generic.List[string]
    if ($Paths) {
        foreach ($p in $Paths) {
            if (Test-Path -LiteralPath $p -PathType Leaf) {
                $list.Add((Resolve-Path -LiteralPath $p).Path)
            } elseif (Test-Path -LiteralPath $p -PathType Container) {
                Get-ChildItem -LiteralPath $p -Filter "app.asar" -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object { $list.Add($_.FullName) }
            } else {
                Write-Host "[跳过] 找不到路径: $p" -ForegroundColor Yellow
            }
        }
    } else {
        $dir = "$env:LOCALAPPDATA\Google\Gemini"
        if (Test-Path -LiteralPath $dir) {
            Get-ChildItem -LiteralPath $dir -Filter "app.asar" -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object { $list.Add($_.FullName) }
        }
    }
    return @($list | Select-Object -Unique)
}

function Find-EntryFile {
    param([string]$Root)
    foreach ($rel in @("main.js", "index.js", "dist\main.js", "app.js")) {
        $f = Join-Path $Root $rel
        if (Test-Path -LiteralPath $f -PathType Leaf) { return $f }
    }
    $pkg = Join-Path $Root "package.json"
    if (Test-Path -LiteralPath $pkg -PathType Leaf) {
        try {
            $json = Get-Content -LiteralPath $pkg -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($json.main) {
                $rel = ($json.main -replace '^\.[\\/]', '') -replace '/', '\'
                $f = Join-Path $Root $rel
                if (Test-Path -LiteralPath $f -PathType Leaf) { return $f }
            }
        } catch {
        }
    }
    foreach ($f in (Get-ChildItem -LiteralPath $Root -Filter "*.js" -Recurse -File -ErrorAction SilentlyContinue)) {
        $text = Get-Content -LiteralPath $f.FullName -Raw -ErrorAction SilentlyContinue
        if ($text -match "app\.(whenReady|on|setName)") { return $f.FullName }
    }
    return $null
}

function Get-InjectCode {
    param([string]$ProxyServer, [bool]$SkipCert)
    $lines = @(
        "",
        "// --- $Marker ---",
        "try {",
        "    const { app } = require('electron');",
        "    if (app) {",
        "        app.commandLine.appendSwitch('proxy-server', '$ProxyServer');"
    )
    if (-not $SkipCert) {
        $lines += "        app.commandLine.appendSwitch('ignore-certificate-errors');"
    }
    $lines += @(
        "        console.log('[Proxy Injected] $ProxyServer');",
        "    }",
        "} catch (e) {",
        "    console.error('[Proxy Inject Failed]', e);",
        "}",
        "// --- end $Marker ---",
        ""
    )
    return (($lines -join "`r`n") + "`r`n")
}

function Ensure-Asar {
    if (Get-Command asar -ErrorAction SilentlyContinue) { return $true }
    if (-not (Get-Command npm -ErrorAction SilentlyContinue)) {
        Write-Host "[错误] 没找到 asar 也没有 npm，先把 Node.js 装上" -ForegroundColor Red
        return $false
    }
    Write-Host "[*] 没找到 asar，用 npm 装一个..."
    npm install -g asar
    if ($LASTEXITCODE -ne 0) {
        Write-Host "[错误] asar 安装失败" -ForegroundColor Red
        return $false
    }
    if (-not (Get-Command asar -ErrorAction SilentlyContinue)) {
        Write-Host "[错误] asar 装好了但当前窗口还认不到，重开一个终端再试" -ForegroundColor Red
        return $false
    }
    return $true
}

$targets = @(Find-AsarFiles -Paths $Path)
if ($targets.Count -eq 0) {
    Write-Host "[错误] 没找到 app.asar，用 -Path 指定路径" -ForegroundColor Red
    exit 1
}

if ($Revert) {
    $restored = 0
    foreach ($t in $targets) {
        if (Test-Path -LiteralPath "$t.bak" -PathType Leaf) {
            Copy-Item -LiteralPath "$t.bak" -Destination $t -Force
            Write-Host "[完成] 已还原: $t" -ForegroundColor Green
            $restored++
        } else {
            Write-Host "[跳过] 没有备份: $t" -ForegroundColor DarkGray
        }
    }
    Write-Host "[完成] 还原了 $restored 个"
    exit 0
}

if (-not (Ensure-Asar)) { exit 1 }

$work = Join-Path $env:TEMP "asar_proxy_inject_work"
$done = 0
$skipped = 0
$failed = 0
$i = 0
foreach ($t in $targets) {
    $i++
    $name = Split-Path -Leaf $t
    $bak = "$t.bak"
    $tmp = "$t.tmp"
    Write-Host ""
    Write-Host "[$i/$($targets.Count)] $t"

    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
    New-Item -ItemType Directory -Path $work -Force | Out-Null

    & asar extract "$t" "$work"
    if ($LASTEXITCODE -ne 0) {
        Write-Host "    解包失败，跳过" -ForegroundColor Red
        $failed++
        continue
    }

    $entry = Find-EntryFile -Root $work
    if (-not $entry) {
        Write-Host "    没找到入口 js，跳过" -ForegroundColor Red
        $failed++
        continue
    }

    $text = [System.IO.File]::ReadAllText($entry, [System.Text.Encoding]::UTF8)
    if ($text.Contains($Marker)) {
        Write-Host "    之前注入过了，跳过" -ForegroundColor DarkGray
        $skipped++
        continue
    }

    if (-not (Test-Path -LiteralPath $bak -PathType Leaf)) {
        Copy-Item -LiteralPath $t -Destination $bak -Force
        Write-Host "    原文件备份到 $name.bak"
    }

    $newText = (Get-InjectCode -ProxyServer $Proxy -SkipCert:$NoCertBypass.IsPresent) + $text
    [System.IO.File]::WriteAllText($entry, $newText, (New-Object System.Text.UTF8Encoding($false)))

    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
    & asar pack "$work" "$tmp"
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $tmp -PathType Leaf)) {
        Write-Host "    重新打包失败，原文件没动" -ForegroundColor Red
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
        $failed++
        continue
    }
    try {
        Move-Item -LiteralPath $tmp -Destination $t -Force
    } catch {
        Write-Host "    替换失败，客户端可能还开着: $_" -ForegroundColor Red
        $failed++
        continue
    }
    Write-Host "    注入好了，代理 $Proxy" -ForegroundColor Green
    $done++
}

if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
Write-Host ""
Write-Host "[完成] 成功 $done 个，跳过 $skipped 个，失败 $failed 个；重启 Gemini 生效"
if ($failed -gt 0) { exit 1 }

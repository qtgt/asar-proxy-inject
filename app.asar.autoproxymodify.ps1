# ==========================================
# 交互式客户端自动代理注入脚本（支持输入路径）
# ==========================================

$ErrorActionPreference = "Stop"

# 配置参数
$ProxyServer = "127.0.0.1:8080"
$WorkDir = "$env:TEMP\asar_patch_work"

Write-Host "[+] 正在检查环境与依赖..." -ForegroundColor Cyan

# 1. 检查 asar 工具
if (!(Get-Command "asar" -ErrorAction SilentlyContinue)) {
    Write-Host "[*] 未检测到 asar 工具，正在通过 npm 安装..." -ForegroundColor Yellow
    if (!(Get-Command "npm" -ErrorAction SilentlyContinue)) {
        Write-Host "[-] 错误：未检测到 Node.js / npm 环境，请先安装 Node.js！" -ForegroundColor Red
        Exit 1
    }
    npm install -g asar
}

# 2. 交互式获取目标 app.asar 路径
Write-Host ""
$DefaultPath = "$env:LOCALAPPDATA\Google\Gemini\app-1.16.0\resources\app.asar"
$InputPath = Read-Host "请输入目标 app.asar 文件的路径 (直接回车默认使用 Gemini)"

if ([string]::IsNullOrWhiteSpace($InputPath)) {
    $TargetAsarPath = $DefaultPath
} else {
    # 自动去除直接拖入文件时可能带有的首尾引号
    $TargetAsarPath = $InputPath.Trim('"', "'")
}

Write-Host "[+] 正在检查目标文件..." -ForegroundColor Cyan
if (!(Test-Path $TargetAsarPath)) {
    Write-Host "[-] 错误：找不到目标文件: $TargetAsarPath" -ForegroundColor Red
    Exit 1
}

$ResourcesDir = Split-Path $TargetAsarPath -Parent
Write-Host "[+] 找到目标实例: $TargetAsarPath" -ForegroundColor Green

# 开始处理目标 asar
Write-Host "`n----------------------------------------" -ForegroundColor DarkCyan
Write-Host "[+] 正在处理目标: $TargetAsarPath" -ForegroundColor Cyan

# 清理并准备临时工作目录
if (Test-Path $WorkDir) { Remove-Item -Recurse -Force $WorkDir }
New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null

# 【已修正】为路径变量强制加上双引号，防止空格导致 asar 报 EISDIR 错误
Write-Host "[+] 解包中..." -ForegroundColor Cyan
asar extract "$TargetAsarPath" "$WorkDir"

# 3. 寻找入口 JS 文件
$EntryFile = $null
$PossibleEntries = @("main.js", "index.js", "dist/main.js", "app.js")

foreach ($entry in $PossibleEntries) {
    $fullPath = Join-Path $WorkDir $entry
    if (Test-Path $fullPath) {
        $EntryFile = $fullPath
        break
    }
}

if ($null -eq $EntryFile -and (Test-Path "$WorkDir\package.json")) {
    $pkgJson = Get-Content "$WorkDir\package.json" | ConvertFrom-Json
    if ($pkgJson.main) {
        $EntryFile = Join-Path $WorkDir $pkgJson.main
    }
}

if ($null -eq $EntryFile) {
    $jsFiles = Get-ChildItem -Path $WorkDir -Filter "*.js" -Recurse
    foreach ($file in $jsFiles) {
        $content = Get-Content $file.FullName -Raw -ErrorAction SilentlyContinue
        if ($content -match "app\.(whenReady|on|setName)") {
            $EntryFile = $file.FullName
            break
        }
    }
}

if ($null -eq $EntryFile -or !(Test-Path $EntryFile)) {
    Write-Host "[-] 错误：在此目录未能定位到 Electron 主进程入口文件！" -ForegroundColor Red
    if (Test-Path $WorkDir) { Remove-Item -Recurse -Force $WorkDir }
    Exit 1
}

Write-Host "[+] 找到入口文件: $EntryFile" -ForegroundColor Green

# 4. 注入代理代码
$originalContent = [System.IO.File]::ReadAllText($EntryFile, [System.Text.Encoding]::UTF8)

if ($originalContent -match "\[Added by Proxy Script\]") {
    Write-Host "[!] 该版本已经注入过代理，正在跳过注入..." -ForegroundColor Yellow
} else {
    $InjectCode = @"
// --- [Added by Proxy Script] ---
try {
    const { app } = require('electron');
    if (app) {
        app.commandLine.appendSwitch('proxy-server', '$ProxyServer');
        app.commandLine.appendSwitch('ignore-certificate-errors');
        console.log('[Proxy Injected] Proxy set to $ProxyServer');
    }
} catch (e) {
    console.error('[Proxy Inject Failed]', e);
}
// ---------------------------------------

"@

    # 直接将代理代码拼在文件最前方，简单稳妥，绝不报错
    $newContent = $InjectCode + $originalContent

    [System.IO.File]::WriteAllText($EntryFile, $newContent, [System.Text.Encoding]::UTF8)
    Write-Host "[+] 代理代码成功注入！" -ForegroundColor Green
}

# 5. 备份原 asar 并重新打包
$BackupAsar = "$ResourcesDir\app.asar.bak"
if (!(Test-Path $BackupAsar)) {
    Write-Host "[+] 备份原 asar -> app.asar.bak" -ForegroundColor Cyan
    Copy-Item $TargetAsarPath $BackupAsar
}

# 【已修正】为路径变量强制加上双引号，确保重新打包安全稳定
Write-Host "[+] 重新打包 asar..." -ForegroundColor Cyan
Remove-Item -Force $TargetAsarPath
asar pack "$WorkDir" "$TargetAsarPath"
Write-Host "[?] 该版本处理完成！" -ForegroundColor Green

# 6. 清理临时文件夹
if (Test-Path $WorkDir) { Remove-Item -Recurse -Force $WorkDir }

Write-Host "`n========================================" -ForegroundColor Cyan
Write-Host "[?] 目标实例处理完毕！" -ForegroundColor Green
Write-Host "[*] 现在可以直接启动客户端，它将自动走代理。" -ForegroundColor Cyan

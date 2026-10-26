# ==========================================
# Gemini 客户端自动注入代理脚本
# 适配路径: $env:LOCALAPPDATA\Google\Gemini\app-1.15.0
# ==========================================

$ErrorActionPreference = "Stop"

# 配置参数
$ProxyServer = "127.0.0.1:8080"
$GeminiVersionDir = "$env:LOCALAPPDATA\Google\Gemini\app-1.16.0"
$ResourcesDir = "$GeminiVersionDir\resources"
$AsarPath = "$ResourcesDir\app.asar"
$WorkDir = "$env:TEMP\gemini_patch_work"

Write-Host "[+] 正在检查环境..." -ForegroundColor Cyan

# 1. 检查 asar 工具是否已安装，没有则自动全局安装
if (!(Get-Command "asar" -ErrorAction SilentlyContinue)) {
    Write-Host "[*] 未检测到 asar 工具，正在通过 npm 安装..." -ForegroundColor Yellow
    if (!(Get-Command "npm" -ErrorAction SilentlyContinue)) {
        Write-Host "[-] 错误：未检测到 Node.js / npm 环境，请先安装 Node.js 后再运行此脚本！" -ForegroundColor Red
        Exit 1
    }
    npm install -g asar
}

# 2. 检查 Gemini 目录是否存在
if (!(Test-Path $AsarPath)) {
    Write-Host "[-] 错误：找不到目标 app.asar 文件，请确认路径是否正确: $AsarPath" -ForegroundColor Red
    Exit 1
}

# 3. 准备工作目录
if (Test-Path $WorkDir) { Remove-Item -Recurse -Force $WorkDir }
New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null

Write-Host "[+] 正在解包 app.asar..." -ForegroundColor Cyan
asar extract $AsarPath $WorkDir

# 4. 寻找入口 JS 文件
$EntryFile = $null
$PossibleEntries = @("main.js", "index.js", "dist/main.js", "app.js")

foreach ($entry in $PossibleEntries) {
    $fullPath = Join-Path $WorkDir $entry
    if (Test-Path $fullPath) {
        $EntryFile = $fullPath
        break
    }
}

# 如果常见名字没找到，通过 package.json 中的 main 字段查找
if ($null -eq $EntryFile -and (Test-Path "$WorkDir\package.json")) {
    $pkgJson = Get-Content "$WorkDir\package.json" | ConvertFrom-Json
    if ($pkgJson.main) {
        $EntryFile = Join-Path $WorkDir $pkgJson.main
    }
}

# 如果还是没找到，递归遍历查找包含应用初始化特征的 js 文件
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
    Write-Host "[-] 错误：未能自动定位到 Electron 主进程入口 JS 文件，无法注入代理。" -ForegroundColor Red
    Remove-Item -Recurse -Force $WorkDir
    Exit 1
}

Write-Host "[+] 找到入口文件: $EntryFile" -ForegroundColor Green

# 5. 注入代理代码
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

$originalContent = Get-Content $EntryFile -Raw
if ($originalContent -match "\[Added by Proxy Script\]") {
    Write-Host "[!] 检测到已经注入过代理，正在跳过注入步骤..." -ForegroundColor Yellow
} else {
    Set-Content -Path $EntryFile -Value ($InjectCode + $originalContent) -Encoding UTF8
    Write-Host "[+] 代理代码成功注入入口文件头部！" -ForegroundColor Green
}

# 6. 备份原 asar 并重新打包
$BackupAsar = "$ResourcesDir\app.asar.bak"
if (!(Test-Path $BackupAsar)) {
    Write-Host "[+] 备份原 app.asar -> app.asar.bak" -ForegroundColor Cyan
    Copy-Item $AsarPath $BackupAsar
}

Write-Host "[+] 正在重新打包 app.asar..." -ForegroundColor Cyan
Remove-Item -Force $AsarPath
asar pack $WorkDir $AsarPath

# 7. 清理临时文件
Remove-Item -Recurse -Force $WorkDir

Write-Host "[?] 恭喜！Gemini 客户端代理注入完成！" -ForegroundColor Green
Write-Host "[*] 现在你可以直接双击运行 Gemini.exe（或通过快捷方式），它会自动走代理且不会报错。" -ForegroundColor Cyan
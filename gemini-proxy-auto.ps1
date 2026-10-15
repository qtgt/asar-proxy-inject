# ==========================================
# Gemini 客户端自动搜寻与代理注入脚本
# ==========================================

$ErrorActionPreference = "Stop"

# 配置参数
$ProxyServer = "127.0.0.1:8080"
$BaseSearchDir = "$env:LOCALAPPDATA\Google\Gemini"
$WorkDir = "$env:TEMP\gemini_patch_work"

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

# 2. 自动搜寻 Gemini 的 app.asar 文件
Write-Host "[+] 正在本地搜寻 Gemini 客户端..." -ForegroundColor Cyan
if (!(Test-Path $BaseSearchDir)) {
    Write-Host "[-] 错误：找不到 Gemini 根目录: $BaseSearchDir" -ForegroundColor Red
    Exit 1
}

# 递归寻找所有名为 app.asar 的文件
$AsarFiles = Get-ChildItem -Path$BaseSearchDir -Filter "app.asar" -Recurse

if ($null -eq $AsarFiles -or$AsarFiles.Count -eq 0) {
    Write-Host "[-] 错误：在 $BaseSearchDir 下未找到任何 app.asar 文件！" -ForegroundColor Red
    Exit 1
}

Write-Host "[+] 找到了 $($AsarFiles.Count) 个 Gemini 实例/版本：" -ForegroundColor Green
foreach ($file in$AsarFiles) {
    Write-Host "    -> $($file.FullName)" -ForegroundColor DarkGray
}

# 遍历每一个找到的 app.asar 进行处理
foreach ($AsarFile in$AsarFiles) {
    $ResourcesDir =$AsarFile.DirectoryName
    $AsarPath =$AsarFile.FullName
    Write-Host "`n----------------------------------------" -ForegroundColor DarkCyan
    Write-Host "[+] 正在处理目标: $AsarPath" -ForegroundColor Cyan

    # 清理并准备临时工作目录
    if (Test-Path $WorkDir) { Remove-Item -Recurse -Force $WorkDir }
    New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null

    Write-Host "[+] 解包中..." -ForegroundColor Cyan
    asar extract $AsarPath $WorkDir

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
        Write-Host "[-] 警告：在此目录未能定位到 Electron 主进程入口文件，跳过此版本。" -ForegroundColor Yellow
        continue
    }

    Write-Host "[+] 找到入口文件: $EntryFile" -ForegroundColor Green

    # 4. 注入代理代码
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
        Write-Host "[!] 该版本已经注入过代理，正在跳过注入..." -ForegroundColor Yellow
    } else {
        Set-Content -Path $EntryFile -Value ($InjectCode + $originalContent) -Encoding UTF8
        Write-Host "[+] 代理代码成功注入！" -ForegroundColor Green
    }

    # 5. 备份原 asar 并重新打包
    $BackupAsar = "$ResourcesDir\app.asar.bak"
    if (!(Test-Path $BackupAsar)) {
        Write-Host "[+] 备份原 asar -> app.asar.bak" -ForegroundColor Cyan
        Copy-Item $AsarPath $BackupAsar
    }

    Write-Host "[+] 重新打包 asar..." -ForegroundColor Cyan
    Remove-Item -Force $AsarPath
    asar pack $WorkDir $AsarPath
    Write-Host "[?] 该版本处理完成！" -ForegroundColor Green
}

# 6. 清理临时文件夹
if (Test-Path $WorkDir) { Remove-Item -Recurse -Force $WorkDir }

Write-Host "`n========================================" -ForegroundColor Cyan
Write-Host "[?] 所有 Gemini 实例处理完毕！" -ForegroundColor Green
Write-Host "[*] 现在可以直接启动 Gemini 客户端，它将自动走代理。" -ForegroundColor Cyan
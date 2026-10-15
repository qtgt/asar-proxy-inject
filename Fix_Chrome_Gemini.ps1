# 1. 强制关闭 Chrome
Stop-Process -Name "chrome" -ErrorAction SilentlyContinue
Start-Sleep -Seconds 2

# 2. 获取 Local State 路径
$localStatePath = "$env:LOCALAPPDATA\Google\Chrome\User Data\Local State"

if (-not (Test-Path $localStatePath)) {
    Write-Host "[错误] 未找到 Local State 文件: $localStatePath" -ForegroundColor Red
    Pause
    exit
}

# 3. 备份文件
Copy-Item -Path $localStatePath -Destination "$localStatePath.bak" -Force
Write-Host "已生成备份文件 Local State.bak" -ForegroundColor Green

# 4. 解除只读属性（如果之前设置过）
Set-ItemProperty -Path $localStatePath -Name IsReadOnly -Value $false

# 5. 读取并修改配置
$content = Get-Content -Path $localStatePath -Raw -Encoding UTF8

$content = $content -replace '"variations_country"\s*:\s*"[^"]*"', '"variations_country":"us"'
$content = $content -replace '"variations_permanent_consistency_country"\s*:\s*"[^"]*"', '"variations_permanent_consistency_country":"us"'
$content = $content -replace '"is_glic_eligible"\s*:\s*false', '"is_glic_eligible":true'

[System.IO.File]::WriteAllText($localStatePath, $content, [System.Text.Encoding]::UTF8)
Write-Host "地区与资格字段修改完成！" -ForegroundColor Green

# 6. 设置只读防止被 Chrome 复原
Set-ItemProperty -Path $localStatePath -Name IsReadOnly -Value $true
Write-Host "已锁定文件为只读模式。" -ForegroundColor Green

Write-Host "======================================"
Write-Host "修复完成！请开启代理后重新打开 Chrome。" -ForegroundColor Yellow
Write-Host "======================================"
Pause
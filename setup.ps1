# 1. 管理员权限检查
$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Error "请以管理员身份运行此脚本！"
    break
}

$currentDir = Get-Location
$backupDir = "$currentDir\Backups_$(Get-Date -Format 'yyyyMMdd_HHmmss')"
New-Item -ItemType Directory -Path $backupDir -Force | Out-Null

Write-Host "--- 开始安全配置环境 (含备份与合并逻辑) ---" -ForegroundColor Cyan

# 2. 备份原始文件 (安全第一)
$wtConfigPath = "$env:LOCALAPPDATA\Microsoft\WindowsTerminal\settings.json"
# 如果你用的是便携版，请取消下行的注释并修改路径：
# $wtConfigPath = "$currentDir\settings.json" 

if (Test-Path $wtConfigPath) {
    Copy-Item $wtConfigPath "$backupDir\settings_old.json"
    Write-Host "√ 已备份原有 WT 配置至 $backupDir" -ForegroundColor Green
}
if (Test-Path $PROFILE) {
    Copy-Item $PROFILE "$backupDir\Microsoft.PowerShell_profile.ps1.bak"
    Write-Host "√ 已备份原有 Profile 至 $backupDir" -ForegroundColor Green
}

# 3. 安装 Oh My Posh
Write-Host "[1/4] 正在安装 Oh My Posh..." -ForegroundColor Yellow
$msiPath = "$currentDir\install-x64.msi"
if (Test-Path $msiPath) {
    Start-Process msiexec.exe -ArgumentList "/i `"$msiPath`" /quiet /norestart" -Wait
    Write-Host "√ Oh My Posh 安装完成" -ForegroundColor Green
}

# 4. 安装字体 (JetBrainsMono)
Write-Host "[2/4] 正在安装 Nerd Font 字体..." -ForegroundColor Yellow
$fontZip = "$currentDir\JetBrainsMono.zip"
if (Test-Path $fontZip) {
    $tempFontDir = "$currentDir\temp_fonts"
    Expand-Archive -Path $fontZip -DestinationPath $tempFontDir -Force
    $fontFiles = Get-ChildItem -Path $tempFontDir -Recurse -Include "*.ttf", "*.otf"
    $shellApp = New-Object -ComObject Shell.Application
    $fontsFolder = $shellApp.Namespace(0x14)
    foreach ($file in $fontFiles) {
        if (-not (Test-Path "C:\Windows\Fonts\$($file.Name)")) {
            $fontsFolder.CopyHere($file.FullName)
        }
    }
    Remove-Item -Recurse -Force $tempFontDir
    Write-Host "√ 字体安装完成" -ForegroundColor Green
}

# 5. 智能合并 settings.json (防止环境污染)
Write-Host "[3/4] 正在合并 Terminal 配置..." -ForegroundColor Yellow
if (Test-Path $wtConfigPath) {
    try {
        $jsonContent = Get-Content $wtConfigPath -Raw | ConvertFrom-Json
        
        # 修改字体 (应用到 defaults 以免污染每个 Profile)
        if (-not $jsonContent.profiles.defaults) { $jsonContent.profiles.defaults = @{} }
        $jsonContent.profiles.defaults.font = @{ "face" = "JetBrainsMonoNL Nerd Font Mono" }
        
        # 合并快捷键
        $myKeys = @(
            @{ "id" = "Terminal.CopyToClipboard"; "keys" = "ctrl+c" },
            @{ "id" = "Terminal.PasteFromClipboard"; "keys" = "ctrl+v" }
        )
        if ($null -eq $jsonContent.keybindings) { $jsonContent.keybindings = @() }
        foreach ($key in $myKeys) {
            # 简单的排重检查
            if (-not ($jsonContent.keybindings | Where-Object { $_.keys -eq $key.keys })) {
                $jsonContent.keybindings += $key
            }
        }

        $jsonContent | ConvertTo-Json -Depth 10 | Set-Content $wtConfigPath -Encoding UTF8
        Write-Host "√ 智能合并完成 (保留了当前系统的 GUID)" -ForegroundColor Green
    } catch {
        Write-Warning "合并 JSON 失败，可能文件格式不规范。已跳过合并。"
    }
}

# 6. 增量更新 Profile
Write-Host "[4/4] 正在更新 PowerShell Profile..." -ForegroundColor Yellow
$profileSource = "$currentDir\Microsoft.PowerShell_profile.ps1"
if (Test-Path $profileSource) {
    $newConfig = Get-Content $profileSource -Raw
    if (Test-Path $PROFILE) {
        $oldConfig = Get-Content $PROFILE -Raw
        if ($oldConfig -notlike "*oh-my-posh init*") {
            Add-Content -Path $PROFILE -Value "`n$newConfig"
            Write-Host "√ 已在原有 Profile 末尾追加配置" -ForegroundColor Green
        } else {
            Write-Host "! Profile 中已存在相关配置，未做修改" -ForegroundColor Yellow
        }
    } else {
        $profileDir = Split-Path -Parent $PROFILE
        if (-not (Test-Path $profileDir)) { New-Item -Path $profileDir -ItemType Directory -Force }
        Copy-Item $profileSource $PROFILE -Force
        Write-Host "√ 已创建并配置新的 Profile" -ForegroundColor Green
    }
}

Write-Host "`n--- 所有操作已完成！ ---" -ForegroundColor Cyan
Write-Host "如果效果不满意，可在 $backupDir 找回原始文件。" -ForegroundColor Gray
pause
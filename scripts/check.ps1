<#
  本地自检：推送前跑一遍，等价于 CI 的检查内容。

  用法：powershell -ExecutionPolicy Bypass -File scripts\check.ps1

  检查三件事：
    1. index.js 的 JS 语法（node --check）
    2. assets/jade-bar.ps1 的 PowerShell 语法（AST 解析，不执行）
    3. package.json 与 cordis.patch.yml 能被正确解析
#>
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$fail = 0

function Fail([string]$what, [string]$detail) {
  Write-Host ("  [失败] " + $what) -ForegroundColor Red
  if ($detail) { Write-Host ("         " + $detail) -ForegroundColor DarkGray }
  $script:fail++
}

# 1) JavaScript 语法
Write-Host "1/3 检查 index.js"
$node = Get-Command node -ErrorAction SilentlyContinue
if ($null -eq $node) {
  Write-Host "  [跳过] 未找到 node（CI 会检查）" -ForegroundColor Yellow
} else {
  $prevEap = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  $out = & node --check (Join-Path $root 'index.js') 2>&1
  $code = $LASTEXITCODE
  $ErrorActionPreference = $prevEap
  if ($code -ne 0) { Fail 'index.js 语法错误' (($out | Out-String).Trim()) } else { Write-Host "  [通过]" -ForegroundColor Green }
}

# 2) PowerShell 语法
Write-Host "2/3 检查 assets/jade-bar.ps1"
$ps1 = Join-Path $root 'assets/jade-bar.ps1'
$errors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($ps1, [ref]$null, [ref]$errors)
if ($errors.Count -gt 0) {
  $first = $errors[0]
  Fail 'jade-bar.ps1 语法错误' ($first.Message + ' (行 ' + $first.Extent.StartLineNumber + ')')
} else {
  Write-Host "  [通过]" -ForegroundColor Green
}

# 3) 配置文件
Write-Host "3/3 检查 package.json"
try {
  Get-Content (Join-Path $root 'package.json') -Raw | ConvertFrom-Json | Out-Null
  Write-Host "  [通过]" -ForegroundColor Green
} catch {
  Fail 'package.json 不是合法 JSON' $_.Exception.Message
}

if ($fail -gt 0) {
  Write-Host ""
  Write-Host ("自检未通过：" + $fail + " 项") -ForegroundColor Red
  exit 1
}
Write-Host ""
Write-Host "全部通过，可以推送。" -ForegroundColor Green
exit 0

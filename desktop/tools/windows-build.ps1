# 在 Windows 上构建字苗桌面版（NSIS 安装包，未签名）
#
#   powershell -ExecutionPolicy Bypass -File tools\windows-build.ps1
#   powershell -ExecutionPolicy Bypass -File tools\windows-build.ps1 -Deb C:\path\zimiao_1.5.1_amd64.deb
#
# 要求：Windows 10/11、Node 20+、Rust stable（MSVC 工具链）、WebView2（Win11 自带）。
param(
  [string]$Deb = "",
  [switch]$SkipCheck
)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent (Split-Path -Parent $PSCommandPath)   # desktop/
$Repo = Split-Path -Parent $Root                                 # 仓库根
$All = Join-Path $Repo "entry\src\main\resources\rawfile\lexicon\all.json"
$ReleaseUrl = "https://codeberg.org/songwupei/zimiao-harmony/releases/download/v1.5.1/zimiao_1.5.1_amd64.deb"

function Fail($msg) { Write-Host "✗ $msg" -ForegroundColor Red; exit 1 }

Write-Host "== 1/4 环境检查"
if (-not $IsWindows -and $env:OS -ne "Windows_NT") { Fail "这个脚本只能在 Windows 上跑" }
foreach ($cmd in @("node", "npm", "cargo")) {
  if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) { Fail "缺 $cmd（Node 22 LTS + Rust stable MSVC）" }
}
Write-Host ("  node {0} / cargo {1}" -f (node -v), ((cargo -V) -join " "))

Write-Host "== 2/4 数据（all.json）"
if (-not (Test-Path $All)) {
  if (-not $Deb) {
    $Deb = Get-ChildItem "$env:USERPROFILE\Downloads\zimiao_*.deb" -ErrorAction SilentlyContinue |
      Sort-Object LastWriteTime -Descending | Select-Object -First 1 -ExpandProperty FullName
  }
  if (-not $Deb) {
    Write-Host "  下载 deb（约 29MB）..."
    $Deb = Join-Path $env:TEMP "zimiao_1.5.1_amd64.deb"
    Invoke-WebRequest -Uri $ReleaseUrl -OutFile $Deb
  }
  Write-Host "  从 $Deb 取 all.json"
  $Tmp = Join-Path $Root ".cache\deb"
  Remove-Item $Tmp -Recurse -Force -ErrorAction SilentlyContinue
  New-Item -ItemType Directory -Force -Path $Tmp | Out-Null
  $Tar = Join-Path $env:SystemRoot "System32\tar.exe"
  & $Tar -xf $Deb -C $Tmp
  if ($LASTEXITCODE -ne 0) { Fail "tar 解 deb 失败" }
  $DataTar = Get-ChildItem $Tmp -Filter "data.tar.*" | Select-Object -First 1
  if (-not $DataTar) { Fail "deb 里没有 data.tar.*" }
  & $Tar -xf $DataTar.FullName -C $Tmp
  if ($LASTEXITCODE -ne 0) { Fail "tar 解 data.tar 失败" }
  $Inner = Join-Path $Tmp "usr\lib\zimiao\resources\data\lexicon\all.json"
  if (-not (Test-Path $Inner)) { Fail "deb 里没有 $Inner" }
  New-Item -ItemType Directory -Force -Path (Split-Path $All) | Out-Null
  Copy-Item $Inner $All
  Write-Host ("  写入 {0:N0} 字节" -f (Get-Item $All).Length)
} else {
  Write-Host "  已有 $All"
}

Write-Host "== 3/4 依赖与数据"
Push-Location $Root
try {
  if (-not (Test-Path "node_modules")) { npm ci } else { Write-Host "  node_modules 已存在，跳过 npm ci" }
  npm run data
  if (-not $SkipCheck) { npm run check }

  Write-Host "== 4/4 构建 NSIS 安装包"
  npm run tauri build -- --bundles nsis

  $Setup = Get-ChildItem "src-tauri\target\release\bundle\nsis\*.exe" -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
  if (-not $Setup) { Fail "没找到 NSIS 产物，检查构建日志" }
  $Hash = (Get-FileHash $Setup.FullName -Algorithm SHA256).Hash.ToLower()
  Write-Host ""
  Write-Host "  产物   $($Setup.FullName)"
  Write-Host "  体积   $([math]::Round($Setup.Length / 1MB, 2)) MiB"
  Write-Host "  sha256 $Hash"
  Write-Host ""
  Write-Host "未签名分发：用户双击会看到 SmartScreen 提示 → 「更多信息」→「仍要运行」；"
  Write-Host "或先 Unblock-File .\$(Split-Path $Setup.FullName -Leaf)"
} finally {
  Pop-Location
}

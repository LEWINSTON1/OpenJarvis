# J.A.R.V.I.S. installer, last step: the program's libraries and settings.
# Run by the installer (jarvis.iss); safe to run again by hand:
#   powershell -ExecutionPolicy Bypass -File installer\bootstrap.ps1 -AppDir <folder>
param(
    [Parameter(Mandatory = $true)][string]$AppDir,
    [switch]$Ollama
)

$ErrorActionPreference = "Continue"
$log = Join-Path $AppDir "install.log"
Start-Transcript -Path $log -Force | Out-Null
$Host.UI.RawUI.WindowTitle = "J.A.R.V.I.S. - установка"

function Say([string]$text) { Write-Host ""; Write-Host "== $text" -ForegroundColor Cyan }
function Fail([string]$text) {
    Write-Host ""; Write-Host "ОШИБКА: $text" -ForegroundColor Red
    Stop-Transcript | Out-Null
    exit 1
}

# 1. uv: installs Python and the libraries
Say "Проверяю uv"
$uv = (Get-Command uv -ErrorAction SilentlyContinue).Source
if (-not $uv) {
    $candidate = Join-Path $env:USERPROFILE ".local\bin\uv.exe"
    if (Test-Path $candidate) { $uv = $candidate }
}
if (-not $uv) {
    Say "Устанавливаю uv (astral.sh)"
    powershell -NoProfile -ExecutionPolicy ByPass -c "irm https://astral.sh/uv/install.ps1 | iex"
    $candidate = Join-Path $env:USERPROFILE ".local\bin\uv.exe"
    if (Test-Path $candidate) { $uv = $candidate }
}
if (-not $uv) { Fail "uv не установился. Проверьте интернет." }
Write-Host "uv: $uv"

# 2. what to install
$infoPath = Join-Path $AppDir "install.json"
$info = Get-Content $infoPath -Raw -Encoding UTF8 | ConvertFrom-Json
$extras = @("desktop", "assistant")
if (Get-Command nvidia-smi -ErrorAction SilentlyContinue) {
    $extras += "speech-gpu"
    Write-Host "Найдена видеокарта NVIDIA: распознавание речи будет на ней."
}

# 3. the libraries (Python 3.11, Whisper, the window, ...)
Say "Скачиваю и устанавливаю библиотеки. Это может занять 5-20 минут."
$env:SETUPTOOLS_SCM_PRETEND_VERSION = $info.version
$syncArgs = @("sync", "--frozen", "--no-dev")
foreach ($e in $extras) { $syncArgs += @("--extra", $e) }
Push-Location $AppDir
& $uv @syncArgs
$code = $LASTEXITCODE
Pop-Location
if ($code -ne 0) { Fail "uv sync завершился с кодом $code." }

$jarvis = Join-Path $AppDir ".venv\Scripts\jarvis.exe"
if (-not (Test-Path $jarvis)) { Fail "не найден $jarvis" }

# 4. remember how updates are installed
$info | Add-Member -NotePropertyName uv -NotePropertyValue $uv -Force
$info | Add-Member -NotePropertyName extras -NotePropertyValue $extras -Force
$info | Add-Member -NotePropertyName installed_at -NotePropertyValue (Get-Date -Format "yyyy-MM-dd HH:mm") -Force
[IO.File]::WriteAllText($infoPath, ($info | ConvertTo-Json -Depth 4), (New-Object System.Text.UTF8Encoding($false)))

# 5. settings: only when this computer has none yet (yours are kept)
$config = Join-Path $env:USERPROFILE ".openjarvis\config.toml"
if (-not (Test-Path $config)) {
    Say "Создаю настройки"
    & $jarvis init --preset chat-simple
    & $jarvis config set speech.language ru
} else {
    Write-Host "Настройки уже есть: $config"
}

# 6. the brain: Ollama and the model (only when chosen in the installer)
if ($Ollama) {
    $ollama = (Get-Command ollama -ErrorAction SilentlyContinue).Source
    if (-not $ollama) {
        $candidate = Join-Path $env:LOCALAPPDATA "Programs\Ollama\ollama.exe"
        if (Test-Path $candidate) { $ollama = $candidate }
    }
    if (-not $ollama) {
        Say "Устанавливаю Ollama"
        winget install -e --id Ollama.Ollama --accept-package-agreements --accept-source-agreements
        $candidate = Join-Path $env:LOCALAPPDATA "Programs\Ollama\ollama.exe"
        if (Test-Path $candidate) { $ollama = $candidate }
    }
    if ($ollama) {
        Say "Скачиваю модель qwen3.5:4b"
        & $ollama pull qwen3.5:4b
    } else {
        Write-Host "Ollama не установилась: поставьте её с ollama.com" -ForegroundColor Yellow
    }
}

Say "Готово"
Stop-Transcript | Out-Null
exit 0

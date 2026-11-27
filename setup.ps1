# Windows version of setup.sh: rebuilds the toolchain entirely inside this folder (uv, Python, venvs, fonts).
#   powershell -ExecutionPolicy Bypass -File setup.ps1          core: Kokoro voice, captions alignment, studio
#   powershell -ExecutionPolicy Bypass -File setup.ps1 -Clone   also the voice-cloning engine (Chatterbox, in .venv-clone)
param([switch]$Clone)
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
$env:UV_PYTHON_INSTALL_DIR = "$PWD\.tools\python"; $env:UV_CACHE_DIR = "$PWD\.cache\uv"; $env:HF_HOME = "$PWD\.cache\hf"
$env:UV_PYTHON_PREFERENCE = "only-managed"   # never reuse a Python from outside this folder
if (-not $env:UV_HTTP_TIMEOUT) { $env:UV_HTTP_TIMEOUT = "300" }  # torch is a single ~1 GB download
"brand\fonts", "data", "work", "out", "secrets", ".tools\bin" | ForEach-Object { New-Item -ItemType Directory -Force $_ | Out-Null }
$uv = "$PWD\.tools\bin\uv.exe"
if (-not (Test-Path $uv)) {
  $env:UV_UNMANAGED_INSTALL = "$PWD\.tools\bin"
  Invoke-RestMethod https://astral.sh/uv/install.ps1 | Invoke-Expression
}
& $uv python install 3.12
if (-not (Test-Path .venv)) { & $uv venv --python 3.12 .venv }
& $uv pip install --python .venv\Scripts\python.exe "kokoro>=0.9.4" soundfile pillow imageio-ffmpeg `
  google-api-python-client google-auth-oauthlib trafilatura faster-whisper yt-dlp anthropic demucs edge-tts `
  "en_core_web_sm @ https://github.com/explosion/spacy-models/releases/download/en_core_web_sm-3.8.0/en_core_web_sm-3.8.0-py3-none-any.whl"
if ($Clone) {  # Chatterbox pins its own torch, so it lives in a separate venv
  & $uv python install 3.11
  if (-not (Test-Path .venv-clone)) { & $uv venv --python 3.11 .venv-clone }
  & $uv pip install --python .venv-clone\Scripts\python.exe chatterbox-tts "setuptools<81"
}
$G = "https://github.com/google/fonts/raw/main/ofl"
if (-not (Test-Path brand\fonts\Anton-Regular.ttf)) { Invoke-WebRequest "$G/anton/Anton-Regular.ttf" -OutFile brand\fonts\Anton-Regular.ttf }
if (-not (Test-Path brand\fonts\Inter.ttf)) { Invoke-WebRequest "$G/inter/Inter%5Bopsz,wght%5D.ttf" -OutFile brand\fonts\Inter.ttf }
& $uv cache clean
.\rw.cmd selftest

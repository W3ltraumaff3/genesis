# Usage: run_flux.ps1 <jobs.json> <outsubdir> <logname>   -- takes the GPU lock, runs a Flux batch, always releases the lock
param([string]$Jobs, [string]$Out, [string]$Log)
$lock = Join-Path $env:TEMP "genesis-gpu.lock"
while ($true) { try { New-Item -ItemType Directory $lock -ErrorAction Stop | Out-Null; break } catch { Start-Sleep 60 } }
"assets" | Set-Content (Join-Path $lock "owner.txt")
Set-Location C:\PythonProjekte\flux3-klein
try {
  & .\.venv\Scripts\python.exe "C:\PythonProjekte\The Retreat\Tools\AssetGen\flux.py" $Jobs --out $Out *> "outputs\$Log.log"
} finally {
  Remove-Item -Recurse -Force $lock
  "done" | Add-Content "outputs\$Log.log"
}

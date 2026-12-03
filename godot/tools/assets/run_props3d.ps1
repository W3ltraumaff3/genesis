# Runs the Pixal3D prop pipeline for each chosen Flux image, taking the GPU lock per prop (released on error too)
# and pausing 3 minutes between props so other streams can take the lock.
# Usage: run_props3d.ps1 [name ...]   (default: all)
param([string[]]$Only)
$props = @(
  @("barrel","s1",0.9), @("crate","s1",0.6), @("bench","s1",1.5), @("bucket","s1",0.35), @("fence","s2",2.0),
  @("hand_cart","s2",1.8), @("market_stall","s1",2.5), @("haystack","s1",2.0), @("lantern_post","s2",2.5), @("wheelbarrow","s1",1.4)
)
if ($Only) { $props = $props | Where-Object { $Only -contains $_[0] } }
$lock = Join-Path $env:TEMP "genesis-gpu.lock"
Set-Location C:\PythonProjekte\flux3-klein
foreach ($p in $props) {
  $name = $p[0]
  $img = "C:\PythonProjekte\flux3-klein\outputs\genesis\props\prop_$($name)_$($p[1]).png"
  while ($true) { try { New-Item -ItemType Directory $lock -ErrorAction Stop | Out-Null; break } catch { Start-Sleep 20 } }
  "assets" | Set-Content (Join-Path $lock "owner.txt")
  try {
    & .\.venv\Scripts\python.exe "C:\PythonProjekte\The Retreat\Tools\AssetGen\asset3d.py" $img "genesis_$name" --size $p[2] *> "outputs\p3d_$name.log"
  } finally { Remove-Item -Recurse -Force $lock }
  "finished $name" | Add-Content outputs\p3d_all.log
  Start-Sleep 180
}
"done" | Add-Content outputs\p3d_all.log

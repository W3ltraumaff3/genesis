# Retries of props whose first Pixal3D result failed QA: different Flux image and/or Pixal3D seed; 3 min pause between props.
$jobs = @(
  @("market_stall","s2",2.5,7), @("crate","s2",0.6,7), @("bucket","s2",0.35,7), @("hand_cart","s1",1.8,7), @("crate","s1",0.6,123), @("bucket","s1",0.35,123)
)
$lock = Join-Path $env:TEMP "genesis-gpu.lock"
Set-Location C:\PythonProjekte\flux3-klein
foreach ($p in $jobs) {
  $name = "$($p[0])_v$($p[3])"
  $img = "C:\PythonProjekte\flux3-klein\outputs\genesis\props\prop_$($p[0])_$($p[1]).png"
  while ($true) { try { New-Item -ItemType Directory $lock -ErrorAction Stop | Out-Null; break } catch { Start-Sleep 20 } }
  "assets" | Set-Content (Join-Path $lock "owner.txt")
  try {
    & .\.venv\Scripts\python.exe "C:\PythonProjekte\The Retreat\Tools\AssetGen\asset3d.py" $img "genesis_$name" --size $p[2] --seed $p[3] *> "outputs\p3d_$name.log"
  } finally { Remove-Item -Recurse -Force $lock }
  "finished $name" | Add-Content outputs\p3d_all.log
  Start-Sleep 180
}
"retry-done" | Add-Content outputs\p3d_all.log

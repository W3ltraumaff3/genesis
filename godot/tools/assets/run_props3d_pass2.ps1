# Pixal3D pass 2 on the simplified Flux shots (outputs\genesis\props2). Lock per prop, 3 min pause between props.
$jobs = @( @("market_stall2","s1",2.0), @("haystack2","s2",1.5), @("hand_cart2","s1",1.5), @("crate2","s1",0.6), @("bucket2","s1",0.35) )
$lock = Join-Path $env:TEMP "genesis-gpu.lock"
Set-Location C:\PythonProjekte\flux3-klein
foreach ($p in $jobs) {
  $name = $p[0]
  $img = "C:\PythonProjekte\flux3-klein\outputs\genesis\props2\prop_$($name)_$($p[1]).png"
  while ($true) { try { New-Item -ItemType Directory $lock -ErrorAction Stop | Out-Null; break } catch { Start-Sleep 20 } }
  "assets" | Set-Content (Join-Path $lock "owner.txt")
  try {
    & .\.venv\Scripts\python.exe "C:\PythonProjekte\The Retreat\Tools\AssetGen\asset3d.py" $img "genesis_$name" --size $p[2] *> "outputs\p3d_$name.log"
  } finally { Remove-Item -Recurse -Force $lock }
  "finished $name" | Add-Content outputs\p3d_all.log
  Start-Sleep 180
}
"pass2-done" | Add-Content outputs\p3d_all.log

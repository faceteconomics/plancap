# Wait for a running capacityengine re-run, then run Auckland in plancap with
# the alternative standards beside the headline, under the memory guard.
# Start it detached (WMI), so it outlives the session. Tiles already written
# are skipped, so running it again resumes.
#   powershell -ExecutionPolicy Bypass -File data-raw/gate/then_alternatives.ps1 [-Run alt1] [-Workers 3]
param([string]$Run = "alt1", [int]$Workers = 3)
$dir = Join-Path $PSScriptRoot "..\cache\region\auckland"
$log = Join-Path $dir "then_$Run.log"
$guard = "D:\Projects_cl\facet-apps-web\scripts\capacity\memguard.ps1"
function Say($m) { "$(Get-Date -Format s) $m" | Out-File $log -Append -Encoding utf8 }
Say "waiting for any capacityengine re-run"
while (Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'bash.exe' -and $_.CommandLine -match 'rerun_after_engine_change' }) { Start-Sleep -Seconds 60 }
$env:PLANCAP_ALTERNATIVES = "1"
$want = (Get-ChildItem $dir -Filter "t_*.rds").Count
Start-Process powershell -WindowStyle Hidden -ArgumentList "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $guard, "-RerunLog", $log
# A second pass, on one worker, picks up tiles lost to the memory guard.
foreach ($w in @($Workers, 1)) {
  Say "running on $w worker(s)"
  & (Join-Path $PSScriptRoot "run_region.ps1") -Council auckland -Workers $w -Run $Run
  $have = (Get-ChildItem (Join-Path $dir $Run) -Filter "pc_t_*.csv").Count
  Say "$have of $want tiles written"
  if ($have -ge $want) { break }
}
if ($have -ge $want) { Say "ALL DONE" } else { Say "FAILED: $($want - $have) tiles missing" }

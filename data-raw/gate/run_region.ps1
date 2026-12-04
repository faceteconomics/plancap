# Export one council's tiles from capacityengine, then run plancap on them in
# several worker processes, and summarise.
#   powershell -File data-raw/gate/run_region.ps1 -Council auckland -Workers 4 [-Run run2]
# Results and logs go to data-raw/cache/region/<council>/<run>/.
param([string]$Council = "auckland", [int]$Workers = 4, [string]$Run = "run", [int]$MinFreeGB = 8)
# Workers wait before each tile while free memory is below MinFreeGB.
$env:PLANCAP_RUN = $Run
$env:PLANCAP_MIN_FREE_GB = "$MinFreeGB"
$R = "C:\Program Files\R\R-4.4.2\bin\Rscript.exe"
$pc = "D:\Projects_cl\plancap"
$dir = Join-Path $pc "data-raw\cache\region\$Council"
New-Item -ItemType Directory -Force $dir | Out-Null
Set-Location D:\Projects_cl\capacityengine
& $R ../plancap/data-raw/gate/export_ce_region.R $Council *> (Join-Path $dir "log_export_$Run.txt")
Set-Location $pc
New-Item -ItemType Directory -Force (Join-Path $dir $Run) | Out-Null
$procs = @()
for ($w = 1; $w -le $Workers; $w++) {
  $procs += Start-Process -FilePath $R -ArgumentList "data-raw/gate/run_region.R", $Council, $w, $Workers `
    -WorkingDirectory $pc -NoNewWindow -PassThru `
    -RedirectStandardOutput (Join-Path $dir "$Run\log_run_$w.txt") -RedirectStandardError (Join-Path $dir "$Run\log_err_$w.txt")
}
$procs | Wait-Process
& $R data-raw/gate/summarise_region.R $Council *> (Join-Path $dir "log_summary_$Run.txt")
"finished $(Get-Date)" | Out-File (Join-Path $dir "done_$Run.txt")

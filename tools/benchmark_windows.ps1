param([Parameter(Mandatory)][string]$Package)
$ErrorActionPreference='Stop'
$packageDir=(Resolve-Path -LiteralPath $Package).Path
$manifest=Get-Content -Raw -Encoding utf8 -LiteralPath (Join-Path $packageDir 'manifest.json') | ConvertFrom-Json
foreach ($part in 'gonghui.exe','gonghui.pck') {
    $file=Join-Path $packageDir $part
    if ((Get-FileHash -LiteralPath $file).Hash -ne $manifest.files.$part.sha256) {throw "文件校验失败 $part"}
}
$out=Join-Path (Split-Path $packageDir) ('evidence-'+$manifest.commit.Substring(0,7))
[IO.Directory]::CreateDirectory($out) | Out-Null
$log=Join-Path $out 'benchmark.log'
$arguments=@('--resolution','1280x720','--disable-vsync','--max-fps','120','--log-file',('"'+$log+'"'),'--','--p8-benchmark')
$timer=[Diagnostics.Stopwatch]::StartNew()
$proc=Start-Process -FilePath (Join-Path $packageDir 'gonghui.exe') -WorkingDirectory $packageDir -WindowStyle Hidden -ArgumentList $arguments -PassThru
$sample=[Collections.Generic.List[object]]::new()
while (-not $proc.WaitForExit(1000)) {
    $proc.Refresh()
    $sample.Add([pscustomobject]@{seconds=[Math]::Round($timer.Elapsed.TotalSeconds,2);working_set=$proc.WorkingSet64;private_bytes=$proc.PrivateMemorySize64})
    if ($timer.Elapsed.TotalSeconds -gt 700) { $proc.Kill(); throw '性能测试超时' }
}
$sample | Export-Csv -Encoding utf8 -Path (Join-Path $out 'memory.csv')
$playerDir=Join-Path $env:APPDATA 'Godot/app_userdata/gonghui'
foreach ($file in 'p8_frames_us.csv','p8_benchmark.json') {Copy-Item -LiteralPath (Join-Path $playerDir $file) -Destination $out}
$report=Get-Content -Raw -LiteralPath (Join-Path $out 'p8_benchmark.json') | ConvertFrom-Json
$report | Format-List
if ($proc.ExitCode -ne 0 -or -not $report.release -or $report.duration_s -lt 600 -or -not $report.targets_met -or $report.units -lt 16 -or $report.wave -ne 3 -or $report.size -ne '(1280, 720)' -or (Select-String -Path $log -Pattern 'ERROR:')) { throw '性能验收未通过，检查原始日志' }

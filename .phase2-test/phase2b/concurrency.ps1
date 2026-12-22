param(
  [Parameter(Mandatory = $true)][ValidateSet('booking-same-slot','booking-partial-overlap','booking-vs-reschedule','trainer-last-seat','trainer-capacity-vs-booking')][string]$Scenario,
  [Parameter(Mandatory = $true)][string]$ComposeProject,
  [Parameter(Mandatory = $true)][string]$RunId,
  [Parameter(Mandatory = $true)][string]$DockerContext,
  [string]$ComposeOverrideFile
)

$ErrorActionPreference = 'Stop'
$scriptRoot = Split-Path -Parent $PSScriptRoot
$composeFile = Join-Path $scriptRoot 'docker-compose.yml'
$composeFileArguments = @('-f',$composeFile)
if ($ComposeOverrideFile) {
  $resolvedOverride = (Resolve-Path -LiteralPath $ComposeOverrideFile -ErrorAction Stop).Path
  $repoRoot = (Resolve-Path (Join-Path $scriptRoot '..')).Path
  if (-not $resolvedOverride.StartsWith($repoRoot, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Refusing a Compose override outside the checked-out repository.'
  }
  $composeFileArguments += @('-f',$resolvedOverride)
}

if ($ComposeProject -notmatch '^phase2-local-[a-f0-9]{12}$' -or
    $RunId -notmatch '^[a-f0-9]{12}$' -or
    [string]::IsNullOrWhiteSpace($DockerContext)) {
  throw 'Refusing concurrency test: disposable compose identity is invalid.'
}

$gateKey = "${Scenario}_${RunId}"
$dockerPrefix = @('--context',$DockerContext,'compose') + $composeFileArguments + @('-p',$ComposeProject,'exec','-T','db','psql','-X','-U','postgres','-d','phase2b_test','-v','ON_ERROR_STOP=1')
$raceDateSql = '(CURRENT_DATE + CASE WHEN EXTRACT(DOW FROM CURRENT_DATE)::integer = 1 THEN 7 ELSE (8 - EXTRACT(DOW FROM CURRENT_DATE)::integer) % 7 END)'

function Invoke-DbText([string]$Sql) {
  $result = & docker @dockerPrefix -At -c $Sql 2>&1
  if ($LASTEXITCODE -ne 0) { throw "Disposable DB coordinator failed: $($result -join "`n")" }
  return ($result -join '').Trim()
}

$trainerSessionId = ''
if ($Scenario -in @('trainer-last-seat','trainer-capacity-vs-booking')) {
  $trainerSessionId = Invoke-DbText "SELECT session_id::text FROM phase2_test.trainer_concurrency_target WHERE scenario='$Scenario'"
  if ($trainerSessionId -notmatch '^[0-9a-fA-F-]{36}$') {
    throw "Trainer concurrency target is missing or invalid for $Scenario."
  }
}

Invoke-DbText "INSERT INTO phase2_test.concurrency_gate(case_key,expected_workers) VALUES ('$gateKey',2)"
$applicationA = "phase2-${gateKey}-A"
$applicationB = "phase2-${gateKey}-B"

if ($Scenario -eq 'booking-same-slot') {
  $sqlA = "BEGIN; SET LOCAL ROLE booking_api; SELECT phase2_test.wait_for_release('$gateKey'); SELECT public.booking_create('fixture-business-a','b0000000-0000-4000-8000-000000000001'::uuid,$raceDateSql,TIME '14:30','SYNTHETIC RACE A','+972500000091',repeat('a',64)); COMMIT;"
  $sqlB = "BEGIN; SET LOCAL ROLE booking_api; SELECT phase2_test.wait_for_release('$gateKey'); SELECT public.booking_create('fixture-business-a','b0000000-0000-4000-8000-000000000001'::uuid,$raceDateSql,TIME '14:30','SYNTHETIC RACE B','+972500000092',repeat('b',64)); COMMIT;"
} elseif ($Scenario -eq 'booking-partial-overlap') {
  $sqlA = "BEGIN; SET LOCAL ROLE booking_api; SELECT phase2_test.wait_for_release('$gateKey'); SELECT public.booking_create('fixture-business-a','b0000000-0000-4000-8000-000000000001'::uuid,$raceDateSql,TIME '15:30','SYNTHETIC RACE A','+972500000093',repeat('c',64)); COMMIT;"
  $sqlB = "BEGIN; SET LOCAL ROLE booking_api; SELECT phase2_test.wait_for_release('$gateKey'); SELECT public.booking_create('fixture-business-a','b0000000-0000-4000-8000-000000000003'::uuid,$raceDateSql,TIME '15:15','SYNTHETIC RACE B','+972500000094',repeat('d',64)); COMMIT;"
} elseif ($Scenario -eq 'booking-vs-reschedule') {
  $sqlA = "BEGIN; SET LOCAL ROLE booking_api; SELECT phase2_test.wait_for_release('$gateKey'); SELECT public.booking_create('fixture-business-a','b0000000-0000-4000-8000-000000000001'::uuid,$raceDateSql,TIME '16:30','SYNTHETIC RACE BOOK','+972500000095',repeat('e',64)); COMMIT;"
  $sqlB = "BEGIN; SELECT set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000001',true); SET LOCAL ROLE authenticated; SELECT phase2_test.wait_for_release('$gateKey'); SELECT public.owner_reschedule_appointment('f2b20001-0000-4000-8000-000000000003'::uuid,'b0000000-0000-4000-8000-000000000001'::uuid,$raceDateSql,TIME '16:30'); COMMIT;"
} elseif ($Scenario -eq 'trainer-last-seat') {
  $sqlA = "BEGIN; SET LOCAL ROLE booking_api; SELECT phase2_test.wait_for_release('$gateKey'); SELECT public.trainer_book_session('fixture-business-b','$trainerSessionId'::uuid,'SYNTHETIC TRAINER RACE A','+972500000084',repeat('4',64)); COMMIT;"
  $sqlB = "BEGIN; SET LOCAL ROLE booking_api; SELECT phase2_test.wait_for_release('$gateKey'); SELECT public.trainer_book_session('fixture-business-b','$trainerSessionId'::uuid,'SYNTHETIC TRAINER RACE B','+972500000085',repeat('5',64)); COMMIT;"
} else {
  $sqlA = "BEGIN; SELECT set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000002',true); SET LOCAL ROLE authenticated; SELECT phase2_test.wait_for_release('$gateKey'); SELECT public.trainer_owner_set_capacity('$trainerSessionId'::uuid,2); COMMIT;"
  $sqlB = "BEGIN; SET LOCAL ROLE booking_api; SELECT phase2_test.wait_for_release('$gateKey'); SELECT public.trainer_book_session('fixture-business-b','$trainerSessionId'::uuid,'SYNTHETIC TRAINER CAPACITY RACE','+972500000086',repeat('6',64)); COMMIT;"
}

function Start-Worker([string]$Name, [string]$Sql) {
  $applicationName = if ($Name -eq 'A') { $applicationA } else { $applicationB }
  $sessionSql = "SET application_name='$applicationName'; $Sql"
  $args = @('--context',$DockerContext,'compose') + $composeFileArguments + @('-p',$ComposeProject,'exec','-T','db','psql','-X','-U','postgres','-d','phase2b_test','-v','ON_ERROR_STOP=1','-At','-c',$sessionSql)
  $quotedArgs = $args | ForEach-Object { '"' + $_.Replace('"','\"') + '"' }
  $startInfo = New-Object System.Diagnostics.ProcessStartInfo
  $startInfo.FileName = (Get-Command docker.exe -CommandType Application | Select-Object -First 1).Path
  $startInfo.Arguments = $quotedArgs -join ' '
  $startInfo.UseShellExecute = $false
  $startInfo.RedirectStandardOutput = $true
  $startInfo.RedirectStandardError = $true
  $startInfo.CreateNoWindow = $true
  $proc = New-Object System.Diagnostics.Process
  $proc.StartInfo = $startInfo
  if (-not $proc.Start()) { throw "Could not start worker $Name." }
  $stdoutTask = $proc.StandardOutput.ReadToEndAsync()
  $stderrTask = $proc.StandardError.ReadToEndAsync()
  return [pscustomobject]@{
    Name = $Name
    Process = $proc
    StdoutTask = $stdoutTask
    StderrTask = $stderrTask
  }
}

$workers = @()
try {
  $workers += Start-Worker 'A' $sqlA
  $workers += Start-Worker 'B' $sqlB
  $deadline = [DateTime]::UtcNow.AddSeconds(30)
  do {
    $waiting = [int](Invoke-DbText "SELECT count(*) FROM pg_stat_activity WHERE datname='phase2b_test' AND state='active' AND query LIKE '%wait_for_release%' AND application_name IN ('$applicationA','$applicationB')")
    if ($waiting -eq 2) { break }
    if ([DateTime]::UtcNow -ge $deadline) { throw 'Both independent sessions did not reach wait_for_release.' }
    Start-Sleep -Milliseconds 50
  } while ($true)

  Invoke-DbText "UPDATE phase2_test.concurrency_gate SET released=true WHERE case_key='$gateKey' AND NOT released"
  foreach ($worker in $workers) { $worker.Process.WaitForExit() }

  $workerReports = foreach ($worker in $workers) {
    $worker.Process.WaitForExit()
    $worker.Process.Refresh()
    [pscustomobject]@{
      Name = $worker.Name
      ExitCode = $worker.Process.ExitCode
      Stdout = $worker.StdoutTask.Result
      Stderr = $worker.StderrTask.Result
    }
  }
  $processFailures = @($workerReports | Where-Object { $_.ExitCode -ne 0 })
  if ($processFailures.Count -gt 0) {
    $details = @($workerReports | ForEach-Object {
      "Worker $($_.Name) exit=$($_.ExitCode); stdout=[$($_.Stdout.Trim())]; stderr=[$($_.Stderr.Trim())]"
    }) -join "`n"
    throw "Independent worker process failure(s):`n$details"
  }
  $outputs = @($workerReports | ForEach-Object { $_.Stdout.Trim() })

  if ($Scenario -in @('booking-same-slot','booking-partial-overlap','booking-vs-reschedule')) {
    $outputLines = @($outputs | ForEach-Object { $_ -split '\r?\n' } | ForEach-Object { $_.Trim() })
    $winners = @($outputLines | Where-Object { $_ -in @('BOOKED','RESCHEDULED') }).Count
    $conflicts = @($outputLines | Where-Object { $_ -eq 'SLOT_CONFLICT' }).Count
    if ($winners -ne 1 -or $conflicts -ne 1) {
      throw "Expected exactly one successful mutation and one SLOT_CONFLICT for ${Scenario}; got: $($outputLines -join ', ')"
    }
    $range = switch ($Scenario) {
      'booking-same-slot' { "($raceDateSql + TIME '14:30') AT TIME ZONE 'Asia/Jerusalem'" }
      'booking-partial-overlap' { "($raceDateSql + TIME '15:15') AT TIME ZONE 'Asia/Jerusalem'" }
      'booking-vs-reschedule' { "($raceDateSql + TIME '16:30') AT TIME ZONE 'Asia/Jerusalem'" }
    }
    $blockingCount = [int](Invoke-DbText "SELECT count(*) FROM public.appointments WHERE profile_id='a0000000-0000-4000-8000-000000000001' AND status<>'cancelled' AND start_time < (($range) + interval '45 minutes') AND end_time > ($range)")
    if ($blockingCount -ne 1) { throw "Expected exactly one blocking appointment after $Scenario; found $blockingCount." }
  } elseif ($Scenario -eq 'trainer-last-seat') {
    $outputLines = @($outputs | ForEach-Object { $_ -split '\r?\n' } | ForEach-Object { $_.Trim() })
    if (@($outputLines | Where-Object { $_ -eq 'BOOKED' }).Count -ne 1 -or
      @($outputLines | Where-Object { $_ -eq 'SESSION_FULL' }).Count -ne 1) {
      throw "Expected one trainer registration and one SESSION_FULL for $Scenario; got: $($outputLines -join ', ')"
    }
    $occupancy = [int](Invoke-DbText "SELECT count(*) FROM public.trainer_registrations WHERE session_id='$trainerSessionId'::uuid AND status IN ('reserved','attended')")
    $capacity = [int](Invoke-DbText "SELECT capacity FROM public.trainer_sessions WHERE id='$trainerSessionId'::uuid")
    if ($occupancy -ne $capacity) { throw "Trainer last-seat race violated capacity: occupied=$occupancy capacity=$capacity." }
  } else {
    $outputLines = @($outputs | ForEach-Object { $_ -split '\r?\n' } | ForEach-Object { $_.Trim() })
    $capacityResult = @($outputLines | Where-Object { $_ -in @('t','f') })
    $bookingResult = @($outputLines | Where-Object { $_ -in @('BOOKED','SESSION_FULL') })
    if ($capacityResult.Count -ne 1 -or $bookingResult.Count -ne 1 -or
      ($capacityResult[0] -eq 't' -and $bookingResult[0] -ne 'SESSION_FULL') -or
      ($capacityResult[0] -eq 'f' -and $bookingResult[0] -ne 'BOOKED')) {
      throw "Capacity race returned an inconsistent outcome for $Scenario; got: $($outputLines -join ', ')"
    }
    $valid = Invoke-DbText "SELECT (count(*) FILTER (WHERE r.status IN ('reserved','attended'))) <= s.capacity FROM public.trainer_sessions s LEFT JOIN public.trainer_registrations r ON r.session_id=s.id WHERE s.id='$trainerSessionId'::uuid GROUP BY s.id"
    if ($valid -ne 't') { throw "Trainer capacity invariant failed after $Scenario." }
  }

  Write-Output "PASS ${Scenario}: two independent PostgreSQL sessions; capacity/overlap invariant held."
} finally {
  foreach ($worker in $workers) {
    if (-not $worker.Process.HasExited) { $worker.Process.Kill() }
  }
  Invoke-DbText "DELETE FROM phase2_test.concurrency_gate WHERE case_key='$gateKey'" | Out-Null
}
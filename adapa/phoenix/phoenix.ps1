# PHOENIX / ADAPA preflight - Windows PowerShell 5.1+
[CmdletBinding()]
param(
 [ValidateSet('Audit','Adjust','Repair','Thermal','Rollback')][string]$Mode='Audit',
 [string]$OutputRoot=(Join-Path $env:LOCALAPPDATA 'MatVerse\ADAPA\Phoenix'),
 [ValidateRange(3,300)][int]$Samples=10,
 [ValidateSet('unknown','base-off','base-on')][string]$Cooling='unknown',
 [string]$RollbackReceipt,
 [switch]$ConfirmChanges,
 [switch]$BackupVerified
)
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$run=Join-Path $OutputRoot ((Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssfffZ')+'-'+[guid]::NewGuid().ToString('N').Substring(0,8))
New-Item -ItemType Directory -Path $run -Force | Out-Null
$report=[ordered]@{schema='adapa.phoenix.preflight/1';utc=(Get-Date).ToUniversalTime().ToString('o');mode=$Mode;cooling=$Cooling;sections=[ordered]@{};actions=@();readiness='UNKNOWN'}
function Save([string]$Name,$Data) {
 $p=Join-Path $run $Name
 ConvertTo-Json -InputObject $Data -Depth 10 | Set-Content -LiteralPath $p -Encoding UTF8
}
function Collect([string]$Name,[scriptblock]$Query) {
 try {$value=@(& $Query);$report.sections[$Name]=[ordered]@{status='OK';data=$value}}
 catch {$report.sections[$Name]=[ordered]@{status='UNKNOWN';reason=$_.Exception.Message;data=@()}}
}
function Record([string]$Name,[string]$Status,[string]$Detail) {
 $report.actions+=@([ordered]@{name=$Name;status=$Status;detail=$Detail})
 Save 'receipt.json' $report
}
function IsAdmin {
 ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
function Native([string]$Exe,[string[]]$Arguments,[string]$Log) {
 $exePath=(Get-Command $Exe -CommandType Application -ErrorAction Stop).Source
 $p=Start-Process -FilePath $exePath -ArgumentList $Arguments -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $run ($Log+'.out.txt')) -RedirectStandardError (Join-Path $run ($Log+'.err.txt'))
 $p.ExitCode
}
function GetPower {
 $t=(& powercfg.exe /getactivescheme 2>&1 | Out-String)
 if($LASTEXITCODE -ne 0){throw 'powercfg failed'}
 $m=[regex]::Match($t,'[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}')
 if(!$m.Success){throw 'active scheme unknown'}
 $m.Value.ToLowerInvariant()
}
function GetGate($r) {
 $hold=@();$warn=@()
 $disks=@($r.sections.physical_disks.data)
 if($r.sections.physical_disks.status -ne 'OK' -or !$disks.Count){$hold+='disk_health_unknown'}
 elseif(@($disks|Where-Object {$_.HealthStatus -ne 'Healthy' -or $_.OperationalStatus -ne 'OK'}).Count){$hold+='disk_health_alert'}
 $os=@($r.sections.os.data)
 $vol=@($r.sections.system_volume.data)
 if(!$vol.Count -or $null -eq $vol[0].FreeSpace){$hold+='system_free_space_unknown'}
 elseif([double]$vol[0].FreeSpace -lt 15GB){$hold+='system_free_space_below_15GiB'}
 if(!$os.Count){$hold+='os_unknown'}
 elseif([double]$os[0].TotalVisibleMemorySize -lt 8GB/1KB){$warn+='ram_below_8GiB_recommended'}
 $ev=@($r.sections.disk_events.data)
 if($ev.Count){$hold+='recent_storage_error_events'}
 if($r.sections.disk_events.status -ne 'OK'){$hold+='storage_events_unknown'}
 $sec=@($r.sections.security.data)
 if($r.sections.security.status -ne 'OK' -or !$sec.Count){$warn+='antivirus_status_unknown'}
 elseif(!$sec[0].AntivirusEnabled -or !$sec[0].RealTimeProtectionEnabled){$warn+='review_antivirus_status'}
 if($r.sections.firewall.status -ne 'OK' -or @($r.sections.firewall.data|Where-Object {!$_.Enabled}).Count){$warn+='review_firewall_status'}
 $pending=@($r.sections.update_pending.data)
 if(!$pending.Count -or $r.sections.update_pending.status -ne 'OK'){$hold+='update_state_unknown'}
 elseif($pending[0].CBS -or $pending[0].WU -or $pending[0].FileRename){$hold+='reboot_pending'}
 if($os.Count -and $os[0].Caption -match 'Windows 10'){$warn+='verify_supported_security_servicing_ESU'}
 [ordered]@{status=if($hold.Count){'HOLD'}elseif($warn.Count){'CONDITIONAL'}else{'PREFLIGHT_PASS'};blockers=$hold;warnings=$warn;runtime='NOT_TESTED';note='Healthy storage status is not proof of physical integrity; runtime and backups require independent validation.'}
}
try {
 Collect 'computer' {Get-CimInstance Win32_ComputerSystem | Select-Object Manufacturer,Model,TotalPhysicalMemory}
 Collect 'bios' {Get-CimInstance Win32_BIOS | Select-Object SMBIOSBIOSVersion,ReleaseDate}
 Collect 'cpu' {Get-CimInstance Win32_Processor | Select-Object Name,NumberOfCores,NumberOfLogicalProcessors,MaxClockSpeed,CurrentClockSpeed,LoadPercentage}
 Collect 'ram' {Get-CimInstance Win32_PhysicalMemory | Select-Object Capacity,Speed,ConfiguredClockSpeed,Manufacturer}
 Collect 'os' {Get-CimInstance Win32_OperatingSystem | Select-Object Caption,Version,BuildNumber,OSArchitecture,TotalVisibleMemorySize,FreePhysicalMemory,LastBootUpTime}
 Collect 'gpu' {Get-CimInstance Win32_VideoController | Select-Object Name,DriverVersion,DriverDate,Status,AdapterRAM}
 Collect 'disks' {Get-CimInstance Win32_DiskDrive | Select-Object Model,Size,InterfaceType,Status}
 Collect 'physical_disks' {Get-PhysicalDisk | ForEach-Object {[pscustomobject]@{Model=$_.FriendlyName;Size=$_.Size;HealthStatus=[string]$_.HealthStatus;OperationalStatus=($_.OperationalStatus -join ',');MediaType=[string]$_.MediaType}}}
 Collect 'reliability' {Get-PhysicalDisk | Get-StorageReliabilityCounter | Select-Object Temperature,Wear,PowerOnHours,ReadErrorsUncorrected,WriteErrorsUncorrected}
 Collect 'partitions' {Get-Partition | Select-Object DiskNumber,PartitionNumber,DriveLetter,Size,Type}
 Collect 'volumes' {Get-Volume | Select-Object DriveLetter,FileSystem,HealthStatus,Size,SizeRemaining}
 Collect 'system_volume' {Get-CimInstance Win32_LogicalDisk -Filter ("DeviceID='"+$env:SystemDrive+"'") | Select-Object DeviceID,Size,FreeSpace}
 Collect 'battery' {Get-CimInstance Win32_Battery | Select-Object BatteryStatus,EstimatedChargeRemaining,EstimatedRunTime,DesignCapacity,FullChargeCapacity}
 Collect 'power' {GetPower}
 Collect 'processes' {Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 30 ProcessName,Id,CPU,WorkingSet64}
 Collect 'startup' {Get-CimInstance Win32_StartupCommand | Select-Object Name,Location}
 Collect 'services' {Get-CimInstance Win32_Service | Select-Object Name,State,StartMode}
 Collect 'scheduled_tasks' {Get-ScheduledTask | Select-Object TaskName,TaskPath,State}
 Collect 'updates' {Get-HotFix | Sort-Object InstalledOn -Descending | Select-Object -First 30 HotFixID,InstalledOn}
 Collect 'update_pending' {
  [pscustomobject]@{CBS=(Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending');WU=(Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired');FileRename=($null -ne (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name PendingFileRenameOperations -ErrorAction SilentlyContinue))}
 }
 Collect 'disk_events' {
  try {Get-WinEvent -FilterHashtable @{LogName='System';ID=7,51,55,129,153,157;StartTime=(Get-Date).AddDays(-7)} -MaxEvents 100 | Where-Object {$_.ProviderName -match 'disk|ntfs|stor|iastor|volmgr'} | Select-Object TimeCreated,Id,ProviderName}
  catch {if($_.FullyQualifiedErrorId -notmatch 'NoMatchingEventsFound'){throw}}
 }
 Collect 'system_errors' {
  try {Get-WinEvent -FilterHashtable @{LogName='System';Level=1,2;StartTime=(Get-Date).AddDays(-7)} -MaxEvents 100 | Select-Object TimeCreated,Id,ProviderName}
  catch {if($_.FullyQualifiedErrorId -notmatch 'NoMatchingEventsFound'){throw}}
 }
 Collect 'security' {Get-MpComputerStatus | Select-Object AntivirusEnabled,RealTimeProtectionEnabled,AntivirusSignatureLastUpdated}
 Collect 'firewall' {Get-NetFirewallProfile | Select-Object Name,Enabled,DefaultInboundAction}
 Collect 'network' {Get-NetAdapter | Select-Object InterfaceDescription,Status,LinkSpeed}
 Collect 'smb' {Get-SmbShare | Select-Object Name,Special,EncryptData}
 Collect 'devices' {Get-CimInstance Win32_PnPEntity | Where-Object {$_.ConfigManagerErrorCode -ne 0} | Select-Object Name,PNPClass,ConfigManagerErrorCode}
 Collect 'tools' {foreach($n in 'git','python','node','docker','wsl','ollama','nvidia-smi','pwsh','winget'){[pscustomobject]@{name=$n;available=[bool](Get-Command $n -ErrorAction SilentlyContinue)}}}
 Collect 'installed_apps' {
  foreach($key in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*','HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'){
   Get-ItemProperty $key -ErrorAction SilentlyContinue | Where-Object DisplayName | Select-Object DisplayName,DisplayVersion
  }
 }
 Collect 'temp_preview' {
  $root=Join-Path $env:LOCALAPPDATA 'Temp'
  $d=Get-Item -LiteralPath $root
  if($d.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'reparse point'}
  $files=@(Get-ChildItem -LiteralPath $root -File -Filter '*.tmp' | Where-Object {$_.LastWriteTime -lt (Get-Date).AddDays(-30) -and -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint)} | Select-Object -First 500)
  [pscustomobject]@{count=$files.Count;logical_bytes=($files | Measure-Object Length -Sum).Sum;scope='direct old tmp files only; no deletion'}
 }
 $report.readiness=GetGate $report
 Save 'receipt.json' $report
 if($Mode -eq 'Thermal'){
  Collect 'thermal' {
   $nv=Get-Command nvidia-smi.exe -ErrorAction Stop
   for($i=0;$i -lt $Samples;$i++){
    $v=@(& $nv.Source '--query-gpu=temperature.gpu,utilization.gpu,clocks.gr,memory.used,power.draw' '--format=csv,noheader,nounits' 2>&1)
    if($LASTEXITCODE -ne 0){throw 'nvidia-smi unavailable or query unsupported'}
    [pscustomobject]@{utc=(Get-Date).ToUniversalTime().ToString('o');cooling=$Cooling;gpu_rows=@($v|ForEach-Object {[string]$_})}
    Start-Sleep -Seconds 2
   }
  }
 }
 if($Mode -in 'Adjust','Repair','Rollback'){
  if(!$ConfirmChanges){Record $Mode 'HOLD' 'Explicit -ConfirmChanges required'}
  elseif(!(IsAdmin)){Record $Mode 'HOLD' 'Administrator required'}
  elseif($Mode -eq 'Rollback'){
   if(!$RollbackReceipt){throw 'Specify prior receipt.json'}
   $old=Get-Content -LiteralPath $RollbackReceipt -Raw | ConvertFrom-Json
   $prior=[string]$old.power_before
   $target='381b4222-f694-41f0-9685-ff5bb260df2e'
   if($old.schema -ne 'adapa.phoenix.preflight/1' -or $old.mode -ne 'Adjust' -or $prior -notmatch '^[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$' -or (GetPower) -ne $target){throw 'Rollback receipt/current scheme mismatch'}
   $code=Native 'powercfg.exe' @('/setactive',$prior) 'rollback-power'
   if($code -eq 0 -and (GetPower) -eq $prior){Record 'power-rollback' 'PASS' $prior}else{Record 'power-rollback' 'FAIL' "exit=$code"}
  }
  elseif(!$BackupVerified){Record $Mode 'HOLD' 'Explicit -BackupVerified required after independently checking external backup'}
  elseif($report.readiness.status -eq 'HOLD'){Record $Mode 'HOLD' 'Resolve preflight blockers and verify external backup first'}
  elseif($Mode -eq 'Adjust'){
   $prior=GetPower
   $target='381b4222-f694-41f0-9685-ff5bb260df2e'
   $report['power_before']=$prior
   Save 'receipt.json' $report
   if($prior -eq $target){Record 'balanced-power' 'NO_CHANGE' $prior}
   else{
    $code=Native 'powercfg.exe' @('/setactive',$target) 'adjust-power'
    if($code -eq 0 -and (GetPower) -eq $target){Record 'balanced-power' 'PASS' $target}else{Record 'balanced-power' 'FAIL' "exit=$code"}
   }
  }
  else{
   Record 'repair-start' 'STARTED' 'DISM then SFC; no reboot; component repair is not fully reversible; verified backup required'
   $d=Native 'dism.exe' @('/Online','/Cleanup-Image','/RestoreHealth') 'dism'
   Record 'DISM' $(if($d -eq 0){'EXIT_0'}else{'REVIEW'}) "exit=$d"
   if($d -eq 0){$s=Native 'sfc.exe' @('/scannow') 'sfc';Record 'SFC' 'REVIEW_LOG' "exit=$s; inspect output; not a health certification"}
   else{Record 'SFC' 'HOLD' 'DISM did not return zero'}
   $report.readiness.runtime='NOT_TESTED'
  }
 }
}
catch {Record 'execution' 'FAIL' $_.Exception.Message;$report.readiness='UNKNOWN'}
finally {
 Save 'receipt.json' $report
 $hashes=@(Get-ChildItem -LiteralPath $run -File | Where-Object Name -ne 'SHA256.csv' | Get-FileHash -Algorithm SHA256 | ForEach-Object {[pscustomobject]@{File=[IO.Path]::GetFileName($_.Path);SHA256=$_.Hash}})
 $hashes | Export-Csv -LiteralPath (Join-Path $run 'SHA256.csv') -NoTypeInformation -Encoding UTF8
 Write-Host "PHOENIX: $run"
 $report.readiness | ConvertTo-Json -Depth 5 | Write-Host
}
if(@($report.actions|Where-Object {$_.status -in 'FAIL','HOLD','REVIEW','REVIEW_LOG'}).Count){exit 2}
if($report.readiness -eq 'UNKNOWN' -or $report.readiness.status -eq 'HOLD'){exit 3}
exit 0

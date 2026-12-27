$ErrorActionPreference='Stop'
$dir=Join-Path $env:TEMP ([guid]::NewGuid().ToString())
$lib="$dir\Presets"
$fixture=@{
 'local\videoconfig.txt'='"VideoConfig"' + "`r`n{`r`n" + '"setting.defaultres"' + "`t`t" + '"1920"' + "`r`n" + '"setting.defaultresheight" "1080"' + "`r`n}"
 'local\settings.cfg'='bind_US_standard "SPACE" "+jump" 0' + "`r`n" + 'mouse_sensitivity "1.2"' + "`r`n" + 'name "Test"'
 'profile\profile.cfg'='cl_fovScale "1.55"'
}
$sample=@{}
foreach($f in 'local\videoconfig.txt','local\settings.cfg','profile\profile.cfg'){
 $dest="$dir\$f"
 [void][IO.Directory]::CreateDirectory((Split-Path $dest))
 $raw=$fixture[$f] -replace '(?m)^name ".*?"','name "Test"'
 $sample[$f]=$raw
 [IO.File]::WriteAllText($dest,$raw)
}
$video="$dir\local\videoconfig.txt"
$mouse="$dir\local\settings.cfg"
$profile="$dir\profile\profile.cfg"
$steps=[Collections.Queue]::new()
'y','first','cancel','c','y','a','pickGold','0','unlock','second','stale','c','y','q' | ForEach-Object {$steps.Enqueue($_)}
function Start-Process {param($FilePath)}
function Read-Host {
 if(!$steps.Count){='unexpected';return 'q'}
 $step=$steps.Dequeue()
 switch($step){
 'first' {
   [IO.File]::WriteAllText($mouse,$sample['local\settings.cfg'].Replace('mouse_sensitivity "1.2"','mouse_sensitivity "2.5"').Replace('"SPACE" "+jump"','"TEST" "+jump"').Replace('name "Test"','name "Other"'))
   [IO.File]::WriteAllText($profile,$sample['profile\profile.cfg'].Replace('cl_fovScale "1.55"','cl_fovScale "1.1"'))
   [IO.File]::WriteAllText($video,$sample['local\videoconfig.txt'].Replace('"1920"','"1440"'))
   (Get-Item $video).IsReadOnly=$true
   return 'c'
 }
 'cancel' {return ''}
 'a' {
   if(!(Get-Item $video).IsReadOnly -or ![IO.File]::ReadAllText($video).Contains('1440') -or [IO.File]::ReadAllText($mouse) -cne $sample['local\settings.cfg'].Replace('name "Test"','name "Other"') -or [IO.File]::ReadAllText($profile) -cne $sample['profile\profile.cfg']){$global:failedTest='quick'}
   return 'a'
 }
 'pickGold' {for($t=0;$t -lt $list.Count;$t++){if($list[$t].Name -eq 'Golden Record.json'){return ($t+1)}}}
 'second' {
   if(!(Get-Item $video).IsReadOnly -or ![IO.File]::ReadAllText($video).Contains('defaultres"'+[char]9+[char]9+'"1920"')){$global:failedTest='unlock'}
   (Get-Item $video).IsReadOnly=$false
   [IO.File]::WriteAllText($video,$sample['local\videoconfig.txt'].Replace('"1920"','"1440"'))
   return 'c'
 }
 'stale' {[IO.File]::AppendAllText($video," ");return 'Y'}
 'q' {if([IO.File]::ReadAllText($video).Contains('1440')){$global:failedTest='write'};return 'q'}
 default {return $step}
 }
}
$global:failedTest=''
& "$PSScriptRoot\Apex.ps1" -Root $dir -Library $lib -Chinese
if($global:failedTest -or $steps.Count -or @(Get-ChildItem "$lib\Before*.json").Count -ne 3){throw "Failed $global:failedTest"}
'PASS'

$goldFile=Join-Path $lib 'Golden Record.json'
$before=[IO.File]::ReadAllText($goldFile)
[IO.File]::WriteAllText($mouse,[IO.File]::ReadAllText($mouse).Replace('mouse_sensitivity "1.2"','mouse_sensitivity "3.4"'))
'c','cancel','q' | ForEach-Object {$steps.Enqueue($_)}
& "$PSScriptRoot\Apex.ps1" -Root $dir -Library $lib -Chinese
if($global:failedTest -or $steps.Count -or $before -cne [IO.File]::ReadAllText($goldFile) -or @(Get-ChildItem "$lib\Auto\Auto-*.json").Count -ne 2 -or ![IO.File]::ReadAllText("$dir\设置对比.html").Contains('mouse_sensitivity</code></td><td>3.4</td><td>1.2</td>')){throw 'Restart failed'}
$empty="$dir\fresh\Presets"
'n','q' | ForEach-Object {$steps.Enqueue($_)}
& "$PSScriptRoot\Apex.ps1" -Root $dir -Library $empty -Chinese
if((Test-Path "$empty\Golden Record.json") -or @(Get-ChildItem "$empty\Auto\Auto-*.json").Count -ne 1){throw 'Decline failed'}
'n','s','sample','g','1','y','q' | ForEach-Object {$steps.Enqueue($_)}
& "$PSScriptRoot\Apex.ps1" -Root $dir -Library $empty -Chinese
if(!(Test-Path "$empty\Golden Record.json") -or $steps.Count -or $global:failedTest){throw 'Manual selection failed'}
'g','2','GOLD','q' | ForEach-Object {$steps.Enqueue($_)}
& "$PSScriptRoot\Apex.ps1" -Root $dir -Library $empty -Chinese
if(@(Get-ChildItem "$empty\Previous-Gold-*.json").Count -ne 1 -or $steps.Count -or $global:failedTest){throw 'Reference update failed'}
'GOLDEN PASS'


[IO.File]::Move($goldFile,"$lib\Golden Copy.json")
$old=Get-ChildItem "$lib\Auto\*.json" | Select-Object -First 1
[IO.File]::Move($old.FullName,"$lib\$($old.Name)")
$steps.Enqueue('q')
& "$PSScriptRoot\Apex.ps1" -Root $dir -Library $lib -Chinese
if($global:failedTest -or !(Test-Path $old.FullName) -or $before -cne [IO.File]::ReadAllText($goldFile)){throw 'Migration failed'}
'MIGRATION PASS'




param([ValidateSet('Menu','Save','Compare','Apply')][string]$Action='Menu',
      [string]$Name='Golden Record',[string]$Scope='All',
      [string]$Root="$env:USERPROFILE\Saved Games\Respawn\Apex",
      [string]$Library="$PSScriptRoot\Presets",[switch]$Chinese)
$ErrorActionPreference='Stop'
$files='local\videoconfig.txt','local\settings.cfg','profile\profile.cfg'
$groups='Graphics','Video','Mouse','Bindings','Gameplay','Controller','Audio','Other'
$report=Join-Path (Split-Path $Library -Parent) 'Settings.html'
$bin=Join-Path (Split-Path $Library -Parent) 'Deleted'
$cn=@{Graphics='画质与延迟';Video='显示与视野';Mouse='鼠标灵敏度';Bindings='按键绑定';Gameplay='游戏与界面';Controller='手柄';Audio='声音';Other='其他';All='全部'}
if($Chinese){$report=Join-Path (Split-Path $Library -Parent) '设置对比.html'}
function Localize($en,$zh){if($Chinese){return $zh};return $en}
$utf=New-Object Text.UTF8Encoding($false,$true)
function Get-Section($k){
    switch -Regex ($k){
        '^bind_' {return 'Bindings'}
        '^(mouse_|m_|lookspring|lookstrafe)' {return 'Mouse'}
        '^(sound_|voice|miles_|sv_voice|dialogue_|speechtotext_|noise_filter|setting.sound_)' {return 'Audio'}
        '^setting\.(defaultres|fullscreen|nowindowborder|gamma)' {return 'Video'}
        '^(setting\.|gfx_|func_break)' {return 'Graphics'}
        '^(cl_fovScale|fov_|gamma_|sprint_view_shake)' {return 'Video'}
        '^(joy_|gamepad_|gameCursor_|ps5_)' {return 'Controller'}
        '^(hud|player_|reticle_|laserSight|mantle_|weapon_|toggle_|ziprail_|party_color|damage_|colorblind_|cl_|cc_|closecaption|net_netGraph)' {return 'Gameplay'}
        default {return 'Other'}
    }
}
function Read-Config($base){
    $values=[ordered]@{}
    $docs=@{}
    foreach($f in $files){
        $path=Join-Path $base $f
        $raw=$utf.GetString([IO.File]::ReadAllBytes($path))
        $lines=[regex]::Split($raw,'(?<=\n)')
        $keys=@{}
        for($i=0;$i -lt $lines.Length;$i++){
            $line=$lines[$i].TrimStart([char]0xfeff).Trim()
            if(!$line -or $line -in '{','}','"VideoConfig"' -or $line.StartsWith('//')){continue}
            if($line -match '^(bind_(?:held_)?US_standard) "([^"]+)" ("[^"]+" \d+)$'){
                $k=$Matches[1]+' '+$Matches[2]
                $v=$Matches[3]
            }elseif($line -match '^"?([\w.]+)"?\s+"([^"]*)"$'){
                $k=$Matches[1]
                $v=$Matches[2]
                if($k -match '^(name|communicationBlock_|CrossPlay_|eula_|first_time_|intro_|localClient|menu_was_|mp_player_|pin_|xlog_|miles_dump|hdr_screenshot_|setting\.(configversion|last_display_)|rankedplay_)'){continue}
            }else{throw "Unexpected line in $f at $($i+1). No automatic edits."}
            if($values.Contains($k)){throw "Duplicate key $k in $f"}
            $values[$k]=$v
            $keys[$i]=$k
        }
        if(!$keys.Count){throw "Empty settings in $f"}
        $docs[$f]=@{raw=$raw;lines=$lines;keys=$keys;path=$path;locked=(Get-Item -LiteralPath $path).IsReadOnly}
    }
    return @{values=$values;docs=$docs}
}
function Test-Closed {
    if(Get-Process -Name 'r5apex*' -ErrorAction SilentlyContinue){throw (Localize 'Quit Apex first and wait for sync to finish.' '请先退出游戏，等云同步完成。')}
}
$autoDir=Join-Path $Library 'Auto'
$autoPattern='^Auto-\d{8}-\d{6}-\d{3}$'
function Move-LegacyPresets {
    [void][IO.Directory]::CreateDirectory($autoDir)
    foreach($entry in Get-ChildItem -LiteralPath $Library -Filter '*.json' -File){
        if($entry.BaseName -match $autoPattern){$target=Join-Path $autoDir $entry.Name}
        elseif($entry.BaseName -eq 'Golden Copy'){$target=Join-Path $Library 'Golden Record.json'}
        else{continue}
        if(!(Test-Path -LiteralPath $target)){[IO.File]::Move($entry.FullName,$target)}
        else{Write-Warning "Already exists: $target. Kept $($entry.Name)"}
    }
}
function Get-PresetPath($id){
    if($id -notmatch '^[\p{L}0-9][\p{L}0-9 _-]{0,59}$' -or $id -match '^(con|prn|aux|nul|com\d|lpt\d)$'){throw (Localize 'Invalid preset name.' '请用中文、字母或数字开头，最多 60 个字，可包含空格、下划线或短横线。')}
    if($id -match $autoPattern){return Join-Path $autoDir "$id.json"}
    Join-Path $Library "$id.json"
}
$gold='Golden Record'
function Save-Preset($id,$data,$reference=$false){
    if($id -eq $gold -and !$reference){throw (Localize 'Use G to set the Golden Record.' '参考存档名称已保留，请用 G 设置。')}
    $path=Get-PresetPath $id
    [void][IO.Directory]::CreateDirectory((Split-Path $path -Parent))
    $bytes=$utf.GetBytes(($data | ConvertTo-Json -Depth 4))
    if(Test-Path -LiteralPath $path){throw (Localize 'Preset already exists. Choose a new name.' '已有同名预设，请换个名字。')}
    $stream=[IO.File]::Open($path,'CreateNew','Write')
    try{$stream.Write($bytes,0,$bytes.Length)}finally{$stream.Dispose()}
    Write-Host (Localize "Saved $id" "已保存预设 $id")
}
function Get-Preset($id){
    $o=[IO.File]::ReadAllText((Get-PresetPath $id),$utf) | ConvertFrom-Json
    $data=[ordered]@{}
    foreach($p in $o.PSObject.Properties){
        if($p.Value -isnot [string]){throw "Invalid value for $($p.Name)"}
        $data[$p.Name]=$p.Value
    }
    if(!$data.Contains('mouse_sensitivity') -or !$data.Contains('setting.defaultres') -or !$data.Contains('cl_fovScale') -or !($data.Keys -match '^bind_')){throw 'Incomplete preset.'}
    return $data
}
function Set-Reference($source,$initial=$false){
    $data=Get-Preset $source
    $path=Get-PresetPath $gold
    $exists=Test-Path -LiteralPath $path
    if($initial -and $exists){return}
    Write-Host (Localize "Source: $source | Mouse sensitivity $($data.mouse_sensitivity) | $($data.'setting.defaultres') x $($data.'setting.defaultresheight')" "来源：$source　鼠标灵敏度 $($data.mouse_sensitivity)　分辨率 $($data.'setting.defaultres') x $($data.'setting.defaultresheight')") -ForegroundColor Cyan
    if($exists){
        $prompt=Localize "Replace Golden Record using $source? Type GOLD to confirm" "是否用「$source」更新参考存档？旧版将另存。输入 GOLD 确认，回车取消"
        if((Read-Host $prompt) -ne 'GOLD'){return}
        $previous=Get-PresetPath ('Previous-Gold-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
        $temp=$path+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
        try{
            [IO.File]::WriteAllText($temp,($data | ConvertTo-Json -Depth 4),$utf)
            [IO.File]::Replace($temp,$path,$previous)
        }finally{if([IO.File]::Exists($temp)){[IO.File]::Delete($temp)}}
    }else{
        $prompt=if($initial){Localize 'Save your current settings as the Golden Record for future comparisons? Y / N' '是否将当前设置保存为参考存档（Golden Record），供以后每次对比？输入 Y 确认，N 或回车跳过'}else{Localize "Use $source as Golden Record? Y / N" "是否将「$source」设为参考存档？输入 Y 确认，回车取消"}
        if((Read-Host $prompt) -ne 'Y'){return}
        Save-Preset $gold $data $true
    }
    Write-Host (Localize 'Golden Record saved. It will persist across restarts.' '参考存档已保存。以后按 C 都会和这份设置对比，重新启动不会覆盖它。') -ForegroundColor Green
}
function Get-Changes($live,$saved){
    foreach($k in (@($live.Keys)+@($saved.Keys) | Sort-Object -Unique)){
        $group=Get-Section $k
        $both=$live.Contains($k) -and $saved.Contains($k)
        [pscustomobject]@{key=$k;section=$group;now=$live[$k];target=$saved[$k]
            changed=(!$both -or $live[$k] -cne $saved[$k]);canApply=($both -or $group -eq 'Bindings')}
    }
}
function Set-ConfigText($path,$raw){
    $file=Get-Item -LiteralPath $path
    $locked=$file.IsReadOnly
    $tmp=$path+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
    try{
        [IO.File]::WriteAllText($tmp,$raw,$utf)
        if($locked){$file.IsReadOnly=$false}
        [IO.File]::Replace($tmp,$path,($tmp+'.old'))
        [IO.File]::Delete($tmp+'.old')
    }finally{
        if($locked){(Get-Item -LiteralPath $path).IsReadOnly=$true}
        if([IO.File]::Exists($tmp)){[IO.File]::Delete($tmp)}
    }
}
function Assert-Unchanged($doc){
    if((Get-Item -LiteralPath $doc.path).IsReadOnly -ne $doc.locked -or $utf.GetString([IO.File]::ReadAllBytes($doc.path)) -cne $doc.raw){
        throw (Localize "File changed. Compare again. $($doc.path)" "预览后文件内容或只读状态发生变化，请重新对比。$($doc.path)")
    }
}
function Install-Preset($current,$saved,$rows,$choice,$id,$quick=$false){
    Test-Closed
    if($choice -notin ($groups+'All')){throw 'Unknown section.'}
    $todo=@{}
    foreach($r in $rows){
        if($r.changed -and $r.canApply -and ($choice -eq 'All' -or $choice -eq $r.section)){$todo[$r.key]=$true}
    }
    if(!$todo.Count){Write-Host (Localize 'No applicable changes.' '所选分类没有可应用的差异。');return}
    $new=@{}
    $unlock=$false
    Write-Host (Localize "Preview for $id | current -> saved" "写入预览「$id」  本机当前值 -> 预设值") -ForegroundColor Cyan
    foreach($f in $files){
        $doc=$current.docs[$f]
        $changes=@($rows | Where-Object {$todo.ContainsKey($_.key) -and ($doc.keys.ContainsValue($_.key) -or ($f -eq 'local\settings.cfg' -and $_.section -eq 'Bindings'))})
        $state=if($doc.locked){Localize 'Read-only' '只读'}else{Localize 'Not read-only' '未设只读'}
        $skip=$quick -and $doc.locked
        $plan=if(!$changes.Count){Localize 'Unchanged' '无需写入'}elseif($skip){Localize 'Skipped' '跳过'}elseif($doc.locked){Localize 'Temporarily unlock, replace and relock' '临时取消只读，替换后恢复只读'}else{Localize 'Replace' '将替换'}
        Write-Host "[$state | $plan | $($changes.Count)] $($doc.path)" -ForegroundColor Yellow
        foreach($r in $changes){
            $old=if($null -eq $r.now){Localize '(absent)' '（无）'}else{'['+$r.now+']'}
            $value=if($null -eq $r.target){Localize '(remove)' '（移除）'}else{'['+$r.target+']'}
            Write-Host "  $($r.key)   $old -> $value"
            if($skip){$todo.Remove($r.key)}
        }
        if(!$changes.Count -or $skip){continue}
        if($doc.locked){$unlock=$true}
        $out=New-Object Text.StringBuilder
        $rebind=($f -eq 'local\settings.cfg' -and ($todo.Keys -match '^bind_'))
        $inserted=$false
        for($i=0;$i -lt $doc.lines.Length;$i++){
            $line=$doc.lines[$i]
            $k=$doc.keys[$i]
            if($rebind -and $k -match '^bind_'){
                if(!$inserted){
                    $nl=if($doc.raw.Contains("`r`n")){"`r`n"}else{"`n"}
                    if($line.StartsWith([string][char]0xfeff)){[void]$out.Append([char]0xfeff)}
                    foreach($b in $saved.Keys -match '^bind_'){
                        if($b -notmatch '^(bind_(?:held_)?US_standard) ([^";\r\n]+)$' -or $saved[$b] -notmatch '^"[^"\r\n]+" \d+$'){throw "Invalid binding $b"}
                        [void]$out.Append(($b -replace '^(\S+) (.+)$','$1 "$2"')+' '+$saved[$b]+$nl)
                    }
                    $inserted=$true
                }
                continue
            }
            if($k -and $todo.ContainsKey($k)){
                $v=$saved[$k]
                if($v -match '[";\r\n\x00]'){throw "Invalid value for $k"}
                $pos=$line.LastIndexOf('"')
                $line=$line.Substring(0,$line.LastIndexOf('"',$pos-1)+1)+$v+$line.Substring($pos)
            }
            [void]$out.Append($line)
        }
        if($out.ToString() -cne $doc.raw){$new[$f]=$out.ToString()}
    }
    if(!$new.Count){Write-Host (Localize 'Nothing to write.' '没有可写入的差异，未修改文件。');return}
    Write-Host (Localize "Replace $($new.Count) files after backup. Enter cancels." "将备份原文件，再替换上述 $($new.Count) 个文件。直接回车取消。")
    $token=if($unlock){'UNLOCK'}else{'Y'}
    if((Read-Host (Localize "Type $token to confirm" "输入 $token 确认")) -ne $token){Write-Host (Localize 'Cancelled.' '已取消。');return}
    Test-Closed
    foreach($f in $files){Assert-Unchanged $current.docs[$f]}
    $stamp=Get-Date -Format 'yyyyMMdd-HHmmss-fff'
    $backup=Join-Path (Split-Path $Library -Parent) "Backups\$stamp"
    foreach($f in $files){
        $dest=Join-Path $backup $f
        [void][IO.Directory]::CreateDirectory((Split-Path $dest))
        [IO.File]::Copy($current.docs[$f].path,$dest)
    }
    Save-Preset "Before-$stamp" $current.values
    $written=@()
    try{
        foreach($f in $new.Keys){
            Test-Closed
            $doc=$current.docs[$f]
            Assert-Unchanged $doc
            $written+=$f
            Set-ConfigText $doc.path $new[$f]
        }
        $after=Read-Config $Root
        foreach($k in $todo.Keys){if($after.values[$k] -cne $saved[$k]){throw "Verification failed for $k"}}
        Write-Host (Localize "Verified $($todo.Count) changes. Backup in $backup" "已应用并核对 $($todo.Count) 项。原文件备份在 $backup")
    }catch{
        $reason=$_.Exception.Message
        foreach($f in $written){
            try{
                $doc=$current.docs[$f]
                $actual=$utf.GetString([IO.File]::ReadAllBytes($doc.path))
                if($actual -ceq $new[$f]){Set-ConfigText $doc.path $doc.raw}
                elseif($actual -cne $doc.raw){throw 'External change'}
                if($doc.locked){(Get-Item -LiteralPath $doc.path).IsReadOnly=$true}
            }catch{Write-Warning "Restore $f manually from $backup"}
        }
        throw "$reason Backup in $backup"
    }
}

function Write-Report($id,$rows,$current){
    $labels=@{
        'setting.defaultres'='Resolution width';'setting.defaultresheight'='Resolution height'
        'setting.mat_forceaniso'='Anisotropic filtering';'setting.ssao_quality'='Ambient occlusion'
        'setting.mat_vsync_mode'='V-Sync mode';'setting.mat_antialias_mode'='Anti-aliasing mode'
        'setting.stream_memory'='Texture streaming budget';'setting.dvs_enable'='Adaptive resolution'
        'setting.r_lod_switch_scale'='Model detail scale';'setting.csm_coverage'='Sun shadow coverage'
        'setting.csm_cascade_res'='Sun shadow resolution';'setting.r_decals'='Impact marks'
        'setting.gamma'='Brightness / gamma';'setting.shadow_maxdynamic'='Dynamic shadow limit'
        'setting.volumetric_lighting'='Volumetric lighting';'setting.volumetric_fog'='Volumetric fog'
        'setting.dynamic_streaming_budget'='Dynamic texture streaming budget'
        'setting.mat_picmip'='Texture mip level';'setting.mat_mip_linear'='Linear mip filtering'
        'setting.shadow_enable'='Shadow enable flag';'setting.csm_enabled'='Cascaded sun shadows'
        'setting.shadow_depth_dimen_min'='Minimum shadow depth resolution'
        'setting.shadow_depth_upres_factor_max'='Maximum shadow resolution multiplier'
        'setting.new_shadow_settings'='New shadow settings flag'
        'setting.cl_particle_fallback_base'='Effects detail / particle fallback'
        'setting.cl_particle_fallback_multiplier'='Particle fallback multiplier'
        'setting.particle_cpu_level'='Effects detail / particle CPU level'
        'setting.cl_ragdoll_self_collision'='Ragdoll self-collision'
        'setting.cl_gib_allow'='Allow debris';'func_break_max_pieces'='Breakable object piece limit'
        'setting.map_detail_level'='Map detail';'setting.fadeDistScale'='Fade distance scale'
        'setting.dvs_gpuframetime_min'='Adaptive resolution / minimum GPU frame time'
        'setting.dvs_gpuframetime_max'='Adaptive resolution / maximum GPU frame time'
        'setting.mat_backbuffer_count'='Back buffer count'
        'gfx_amdUseLowLatency'='AMD low latency';'gfx_nvnUseLowLatency'='NVIDIA low latency'
        'gfx_nvnUseLowLatencyBoost'='NVIDIA low latency boost'
        'setting.r_createmodeldecals'='Model decals';'setting.cl_ragdoll_maxcount'='Ragdoll limit'
        'mouse_zoomed_sensitivity_scalar_0'='ADS multiplier / first optic'
        'mouse_use_per_scope_sensitivity_scalars'='Per-optic sensitivity'
        'm_acceleration'='Mouse acceleration';'m_invert_pitch'='Invert mouse'
        'cl_fovScale'='Field of view scale';'fov_disableAbilityScaling'='Disable ability FOV scaling'
        'net_netGraph2'='Performance display';'player_setting_damage_closes_deathbox_menu'='Damage closes death box'
    }
    $display=($current.docs[$files[0]].lines | Where-Object {$_ -match 'setting.last_display_(width|height)'} | ForEach-Object {($_ -split '"')[3]}) -join ' x '
    $diff=@($rows | Where-Object changed).Count
    $date=Get-Date -Format 'yyyy-MM-dd HH:mm'
    $html=@"
<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Apex | $id</title>
<style>
*{box-sizing:border-box}body{margin:auto;padding:0 4% 5em;max-width:1140px;background:#10151e;color:#eef3fa;font:16px/1.45 Segoe UI,sans-serif}
header{padding-top:38px}b,small{color:#8ce5d2;letter-spacing:2px}h1{font-size:36px;margin:6px 0}p,code{color:#a7b7cc}nav{position:sticky;top:0;background:#10151efa;padding:14px 0;display:flex;gap:12px;align-items:center;flex-wrap:wrap}
input,select{accent-color:#68e1bf;background:#202c3d;color:white;border:1px solid #44546b;padding:9px;border-radius:5px;font:inherit}
table{border-collapse:collapse;width:100%;table-layout:fixed}th,td{text-align:left;padding:10px 12px;border-bottom:1px solid #303b4c;overflow-wrap:anywhere}th{background:#223043}th:first-child{width:48%}td:last-child{color:#8ce5d2}code{font-size:12px;display:block}.changed{background:#392922}.changed td:nth-child(2),em{color:#ffb17b}h2{margin:24px 0 8px}em{display:block;font-size:13px}
@media print{body,td,code,td:last-child,p,b{background:white;color:black}nav{display:none}tr{break-inside:avoid}}
</style><header><b>APEX LEGENDS &nbsp; / &nbsp; LOCAL PRESETS</b><h1>$id &nbsp; &middot; &nbsp; $diff differences</h1>
<p>$date &nbsp; / &nbsp; $($rows.Count) entries &nbsp; / &nbsp; Last display recorded by Apex &nbsp; $([Net.WebUtility]::HtmlEncode($display))</p>
<p>Graphics covers rendering quality and latency. Video covers display, brightness and field of view. Raw game codes appear alongside known switches. A dash means the entry is absent. Run Compare again to refresh.</p></header>
<nav><input type="search" id="q" placeholder="Search settings or keys" aria-label="Search"><select id="group" aria-label="Section"><option value="">All sections</option>
"@
    foreach($g in $groups){$html+="<option>$g</option>"}
    $html+='<'+ '/select><label><input type="checkbox" id="diff"> Differences only</label><span id="count"></span></nav><p id="empty" hidden>No matching settings.</p>'
    foreach($g in $groups){
        $html+="<section><h2>$g</h2><table><thead><tr><th>Setting</th><th>On this PC</th><th>$id</th></tr></thead><tbody>"
        foreach($r in $rows | Where-Object section -eq $g | Sort-Object @{Expression='changed';Descending=$true},key){
            $k=$r.key
            $title=$labels[$k]
            if(!$title){$title=($k -replace '^(setting\.|player_setting_|hud_setting_|bind_US_standard )','' -replace '^bind_held_US_standard ','Hold ' -creplace '([a-z])([A-Z])','$1 $2').Replace('_',' ')}
            $class=if($r.changed){'changed'}else{'same'}
            $note=if(!$r.canApply){'<em>Review manually</em>'}else{''}
            $html+="<tr class='$class'><td>$([Net.WebUtility]::HtmlEncode($title))<code>$([Net.WebUtility]::HtmlEncode($k))</code>$note</td>"
            foreach($v in @($r.now,$r.target)){
                $cell=if($null -eq $v){'&mdash;'}elseif($v -eq ''){'(empty)'}else{[Net.WebUtility]::HtmlEncode($v)}
                if($k -match '^(gfx_.*Latency(Boost)?|setting\.(fullscreen|volumetric_lighting|volumetric_fog|dynamic_streaming_budget|shadow_enable|csm_enabled|dvs_enable|mat_mip_linear|cl_ragdoll_self_collision|cl_gib_allow|r_createmodeldecals))$' -and $v -in '0','1'){
                    $cell=if($v -eq '1'){'On (1)'}else{'Off (0)'}
                }elseif($k -in 'setting.mat_vsync_mode','setting.ssao_quality' -and $v -eq '0'){$cell='Off (0)'}
                elseif($k -eq 'setting.mat_forceaniso' -and $v -in '2','4','8','16'){$cell+='&times;'}
                $html+="<td>$cell</td>"
            }
            $html+='</tr>'
        }
        $html+='</tbody></table></section>'
    }
    $html+=@"
<script>
const el=id=>document.getElementById(id);
function filter(){
 let n=0;
 document.querySelectorAll('section').forEach(s=>{
 let before=n;
 for(let row of s.querySelectorAll('tbody tr')){
 row.hidden=(el('group').value && s.querySelector('h2').textContent!==el('group').value) || (el('diff').checked && !row.classList.contains('changed')) || !row.textContent.toLowerCase().includes(el('q').value.toLowerCase().trim());
 if(!row.hidden)n++;
 }
 s.hidden=n===before;
 });
 el('count').textContent=n+' shown';el('empty').hidden=n>0;
}
if(location.hash==='#graphics')el('group').value='Graphics';
document.addEventListener('input',filter);filter();
</script></html>
"@
    if($Chinese){
        $html=$html.Replace('lang="en"','lang="zh-CN"').Replace('LOCAL PRESETS','本地预设').Replace(' differences</h1>',' 项差异</h1>').Replace(' entries &nbsp;',' 项设置 &nbsp;').Replace('Last display recorded by Apex','上次记录的显示尺寸')
        $html=$html -replace '<p>Graphics covers.*?</p>','<p>中间是本机当前值，右边是预设值。橙色行表示有差异。部分数值为游戏内部代码，横线表示缺少这一项。重新运行对比即可刷新。</p>'
        $html=$html.Replace('Search settings or keys','搜索设置或按键').Replace('All sections','全部分类').Replace('Differences only','只看差异').Replace('No matching settings.','没有符合条件的设置。').Replace(' shown',' 项').Replace('<th>Setting</th><th>On this PC</th>','<th>设置</th><th>本机当前值</th>').Replace('Review manually','需手动核对').Replace('On (1)','开启 (1)').Replace('Off (0)','关闭 (0)').Replace('(empty)','（空）')
        foreach($g in $groups){
            $html=$html.Replace("<option>$g</option>","<option value='$g'>$($cn[$g])</option>").Replace("<h2>$g</h2>","<h2 data-id='$g'>$($cn[$g])</h2>")
        }
        $html=$html.Replace("s.querySelector('h2').textContent","s.querySelector('h2').dataset.id")
        $names=@{'Resolution width'='分辨率宽度';'Resolution height'='分辨率高度';'mouse sensitivity'='鼠标灵敏度';'ADS multiplier / first optic'='开镜灵敏度倍率';'Field of view scale'='视野缩放系数';'Per-optic sensitivity'='分倍镜灵敏度';'Mouse acceleration'='鼠标加速';'Invert mouse'='鼠标反转';'Anisotropic filtering'='各向异性过滤';'Ambient occlusion'='环境光遮蔽';'V-Sync mode'='垂直同步';'Anti-aliasing mode'='抗锯齿';'Texture streaming budget'='纹理串流预算';'Adaptive resolution'='自适应分辨率';'Model detail scale'='模型细节系数';'Sun shadow coverage'='阳光阴影覆盖';'Sun shadow resolution'='阳光阴影分辨率';'Impact marks'='弹痕';'Brightness / gamma'='亮度';'Volumetric lighting'='体积光';'Volumetric fog'='体积雾';'Map detail'='地图细节';'Dynamic shadow limit'='动态阴影上限';'Ragdoll limit'='布娃娃数量上限';'Performance display'='性能显示'}
        foreach($label in $names.Keys){$html=$html.Replace("<td>$label<code>","<td>$($names[$label])<code>")}
    }
    [IO.File]::WriteAllText($report,$html,$utf)
    Write-Host (Localize "$diff differences. Report saved to $report" "共 $diff 项差异。对比表已保存到 $report")
}
function Invoke-Choice($mode,$id,$choice,$interactive){
    if($mode -eq 'Save'){Test-Closed}
    $current=Read-Config $Root
    if($mode -eq 'Save'){Save-Preset $id $current.values}
    $saved=Get-Preset $id
    $rows=@(Get-Changes $current.values $saved)
    Write-Report $id $rows $current
    if($interactive -and $mode -in 'Compare','Quick'){
        try{Start-Process -FilePath $report}catch{Write-Warning $report}
    }
    if($mode -notin 'Apply','Quick'){return}
    if($mode -eq 'Quick'){
        Write-Host (Localize 'Read-only files are skipped. Use A for explicit unlocking.' '快速恢复会跳过只读文件。需要修改只读文件时，请用 A 选择预设。')
        foreach($r in $rows | Where-Object {$_.changed -and !$_.canApply}){Write-Host (Localize "Manual only: $($r.key)" "仅供手动核对，跳过 $($r.key)")}
    }else{
    if($Chinese){
        $rows | Where-Object changed | Format-Table @{n='分类';e={$cn[$_.section]}},@{n='项目';e={$_.key}},@{n='本机';e={$_.now}},@{n='预设';e={$_.target}} -AutoSize -Wrap | Out-Host
    }else{$rows | Where-Object changed | Format-Table section,key,now,target,canApply -AutoSize -Wrap | Out-Host}
    if(!($rows | Where-Object {$_.changed -and $_.canApply})){return}
    if($interactive -and $Chinese){
        $options=@('All')+$groups
        for($j=0;$j -lt $options.Count;$j++){Write-Host "  $j   $($cn[$options[$j]])"}
        $idx=Read-Host '请输入分类编号，0 表示全部，直接回车取消'
        if($idx -notmatch '^[0-8]$'){return}
        $choice=$options[[int]$idx]
    }elseif($interactive){
        Write-Host "Choose All or one section - $($groups -join ', ')"
        Write-Host 'Graphics covers quality and latency. Video covers display, brightness and FOV.'
        $choice=Read-Host 'Section'
    }
    if($choice -notin ($groups+'All')){throw 'Unknown section.'}
    }
    Install-Preset $current $saved $rows $choice $id ($mode -eq 'Quick')
    $current=Read-Config $Root
    Write-Report $id @(Get-Changes $current.values $saved) $current
}
Move-LegacyPresets
if($Action -ne 'Menu'){Invoke-Choice $Action $Name $Scope $false;return}
$goldPath=Get-PresetPath $gold
Write-Host (Localize 'Startup saves a separate Auto snapshot. C compares with Golden Record. H opens README.md.' '每次启动单独备份本机设置。C 对比固定参考存档，H 阅读使用说明。') -ForegroundColor Cyan
$autoName=$null
try{
    if(Get-Process -Name 'r5apex*' -ErrorAction SilentlyContinue){Write-Warning (Localize 'Apex is running. Snapshot includes only settings already on disk.' '游戏正在运行，本次备份仅包含已写入磁盘的设置，可能不包含刚做的更改。')}
    $snapshot=Read-Config $Root
    $autoName='Auto-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff')
    Save-Preset $autoName $snapshot.values
}catch{$autoName=$null;Write-Warning (Localize "No startup snapshot. $_" "本次启动未能自动保存，请先排查后重新打开。$_")}
if($autoName -and !(Test-Path -LiteralPath $goldPath)){
    try{Set-Reference $autoName $true}catch{Write-Warning $_.Exception.Message}
}
while($true){
    try{
        Write-Host ''
        Write-Host (Localize 'APEX PRESETS   /   Quit Apex and wait for sync before saving or applying.' 'Apex 预设管理器    保存或应用前，请退出游戏并等云同步完成。') -ForegroundColor Cyan
        $list=@(Get-ChildItem -LiteralPath $Library -Filter '*.json' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
        for($j=0;$j -lt $list.Count;$j++){Write-Host "  $($j+1)   $($list[$j].BaseName)"}
        if(Test-Path -LiteralPath $goldPath){Write-Host (Localize 'C uses Golden Record' 'C 对比固定参考存档 Golden Record') -ForegroundColor Green}
        else{Write-Host (Localize 'No Golden Record yet. Use G to select one.' '尚未设置参考存档。按 G 选择，或下次启动时再确认。')}
        $op=Read-Host (Localize '[C] Compare with Golden Record  [G] Set reference  [P] Pick comparison  [S] Save  [A] Apply  [D] Delete  [R] Recover  [H] Help  [Q] Quit' '[C] 参考对比  [G] 设置参考  [P] 自选对比  [S] 保存  [A] 应用  [D] 删除  [R] 找回  [H] 说明  [Q] 退出')
        if($null -eq $op){return}
        if($op -eq 'q'){return}
        if($op -eq 'h'){Start-Process -FilePath notepad.exe -ArgumentList ('"'+$PSScriptRoot+'\README.md"');continue}
        if($op -eq 'c'){
            if(!(Test-Path -LiteralPath $goldPath)){Write-Warning (Localize 'Use G to select a reference first.' '请先按 G 选择参考存档。');continue}
            Invoke-Choice Quick $gold All $true
            continue
        }
        if($op -eq 's'){Invoke-Choice Save (Read-Host (Localize 'New preset name' '新预设名称，例如 我的主号')) All $true;continue}
        if($op -notin 'p','a','d','r','g'){continue}
        if($op -eq 'r'){
            $list=@(Get-ChildItem -LiteralPath $bin -Directory -ErrorAction SilentlyContinue | Where-Object Name -Match '^\d{8}-\d{6}-\d{3}$' | Sort-Object Name -Descending | ForEach-Object {Get-ChildItem -LiteralPath $_.FullName -File -Filter '*.json'})
            Write-Host (Localize 'Deleted presets' '已删除的预设')
            for($j=0;$j -lt $list.Count;$j++){Write-Host "  $($j+1)   $($list[$j].BaseName)  $($list[$j].Directory.Name)"}
        }
        if(!$list.Count){Write-Host (Localize 'List is empty.' '列表为空。');continue}
        $num=[int](Read-Host (Localize 'Preset number' '输入预设前面的数字，回车取消'))
        if($num -lt 1 -or $num -gt $list.Count){continue}
        $item=$list[$num-1]
        if($op -eq 'g'){
            if($item.BaseName -ne $gold){Set-Reference $item.BaseName}
            continue
        }
        if($op -eq 'd'){
            if($item.BaseName -eq $gold){Write-Warning (Localize 'Protected. Use G to change the reference.' '参考存档受保护，请按 G 更换。');continue}
            $prompt=Localize "Move $($item.BaseName) to Deleted? Y to confirm" "将「$($item.BaseName)」移到已删除文件夹？输入 Y 确认，回车取消"
            if((Read-Host $prompt) -ne 'y'){continue}
            $dest=Join-Path $bin (Get-Date -Format 'yyyyMMdd-HHmmss-fff')
            [void][IO.Directory]::CreateDirectory($dest)
            [IO.File]::Move($item.FullName,(Join-Path $dest $item.Name))
            Write-Host (Localize 'Removed. Use R to recover.' '已删除。按 R 可以找回，游戏设置没有改变。')
            continue
        }
        if($op -eq 'r'){
            $dest=Get-PresetPath $item.BaseName
            if(Test-Path -LiteralPath $dest){$dest=Get-PresetPath (Read-Host (Localize 'Name exists. Enter a new name' '已有同名预设，请输入新名称'))}
            if($dest -eq $goldPath){throw (Localize 'Reserved name. Use G.' '参考存档名称已保留，请用 G 设置。')}
            [void][IO.Directory]::CreateDirectory($Library)
            [IO.File]::Move($item.FullName,$dest)
            Write-Host (Localize 'Recovered.' '已找回预设。')
            continue
        }
        $mode=if($op -eq 'a'){'Apply'}else{'Compare'}
        Invoke-Choice $mode $list[$num-1].BaseName All $true
    }catch{Write-Host $_.Exception.Message -ForegroundColor Yellow}
}



param(
 [string]$DriveRoot='E:\',
 [string]$Node='C:\Program Files\nodejs\node.exe',
 [string]$Tailscale='E:\Tailscale\tailscale.exe'
)
$ErrorActionPreference='Stop'
if($DriveRoot -notmatch '^[A-Za-z]:\\$'){throw 'fixed drive root required'}
$drive=[IO.DriveInfo]::new($DriveRoot)
if($drive.DriveType -ne 'Fixed' -or $drive.DriveFormat -ne 'NTFS'){throw 'fixed NTFS root required'}
$g=Join-Path $PSScriptRoot 'sl-bridge-win-guard.mjs'
$base=Join-Path $DriveRoot ('SL-ACL-OnlyTest-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $base -ErrorAction Stop|Out-Null
$child=Join-Path $base 'isolated';$fixture=Join-Path $child 'dummy.dat'
$me=[Security.Principal.WindowsIdentity]::GetCurrent().User
function Protect-Item($p,$folder){
 $a=Get-Acl -LiteralPath $p
 $a.SetAccessRuleProtection($true,$false)
 foreach($ace in @($a.Access)){$a.RemoveAccessRuleSpecific($ace)}
 $inherit=if($folder){[Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit'}else{[Security.AccessControl.InheritanceFlags]::None}
 foreach($sid in @($me,[Security.Principal.SecurityIdentifier]::new('S-1-5-18'),[Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'))){
  $a.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($sid,'FullControl',$inherit,'None','Allow'))
 }
 Set-Acl -LiteralPath $p -AclObject $a
}
$code=@'
const m=await import(process.env.SL_ACL_IMPORT);
try {
 const host=process.env.SL_ACL_HOST||null;
 if(host&&!m.onTailscaleAdapter(host))process.exit(20);
 await m.assertProtectedWindows([process.env.SL_ACL_PATH],host);
 console.log('SL_ACL_CHECK_OK');
}catch(e){process.stderr.write(String(e.stderr??e.message));process.exitCode=19;}
'@
$env:SL_ACL_IMPORT=([uri]::new($g)).AbsoluteUri
$env:SL_ACL_PATH=$fixture
$env:NODE_OPTIONS=$null
try{
 Protect-Item $base $true
 New-Item -ItemType Directory -Path $child|Out-Null
 Protect-Item $child $true
 [IO.File]::WriteAllText($fixture,'not a credential; ACL check only')
 Protect-Item $fixture $false
 $env:SL_ACL_HOST=(& $Tailscale ip -4).Trim()
 & $Node --input-type=module -e $code
 if($LASTEXITCODE -ne 0){throw 'actual scoped storage and adapter not approved'}
 $wrong='100.64.0.5'; if($wrong -eq $env:SL_ACL_HOST){$wrong='100.64.0.6'}
 $env:SL_ACL_HOST=$wrong
 & $Node --input-type=module -e $code 2>$null
 if($LASTEXITCODE -ne 20){throw 'adapter mismatch accepted'}
 'SL_ACL_REJECTS_WRONG_LOCAL_ADAPTER'
 $env:SL_ACL_HOST=$null
 $tool=Join-Path $env:SystemRoot 'System32\icacls.exe'
 & $tool $fixture /grant '*S-1-5-32-545:(R)' | Out-Null
 if($LASTEXITCODE){throw 'test-only broader ACL staging failed'}
 & $Node --input-type=module -e $code 2>$null
 if($LASTEXITCODE -ne 19){throw 'broader key read accepted'}
 'SL_ACL_REJECTS_BROAD_KEY_READ'
 & $tool $fixture /remove:g '*S-1-5-32-545' | Out-Null
 if($LASTEXITCODE){throw 'test-only ACL restore failed'}
 & $tool $base /grant '*S-1-5-32-545:(M)' | Out-Null
 if($LASTEXITCODE){throw 'test-only replaceable ancestor staging failed'}
 & $Node --input-type=module -e $code 2>$null
 if($LASTEXITCODE -ne 19){throw 'replaceable ancestor accepted'}
 'SL_ACL_REJECTS_WRITABLE_ANCESTOR'
}finally{
 foreach($q in @($fixture,$child,$base)){
  if(Test-Path -LiteralPath $q){
   $o=Get-Item -LiteralPath $q
   if($o.FullName -cne $q -or ($o.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'test-only cleanup boundary changed'}
   Remove-Item -LiteralPath $q -Force
  }
 }
}

import os from 'node:os';
import path from 'node:path';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';

export function onTailscaleAdapter(host, all=os.networkInterfaces()){
  return typeof host==='string' && (all.Tailscale??[]).some(i=>i.family==='IPv4'&&i.address===host&&i.internal===false);
}
export async function assertProtectedWindows(files, host=null){
  if(process.platform!=='win32'||!Array.isArray(files)||!files.length||files.length>12||files.some(f=>!path.isAbsolute(f)))throw new Error('Windows protected paths required');
  const system=process.env.SystemRoot;
  if(!system||!path.isAbsolute(system))throw new Error('Windows host missing');
  const encoded=Buffer.from(JSON.stringify({files:files.map(f=>path.resolve(f)),host})).toString('base64');
  const script=String.raw`
$ErrorActionPreference='Stop'
$plan=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('__PLAN__')) | ConvertFrom-Json
$approved=@(([Security.Principal.WindowsIdentity]::GetCurrent().User.Value),'S-1-5-18','S-1-5-32-544')
function Check-Access([string]$s,[bool]$strict,[bool]$root){
  $item=Get-Item -LiteralPath $s -Force
  if($item.FullName.TrimEnd('\') -ine $s.TrimEnd('\') -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'link or noncanonical path'}
  $rights=Get-Acl -LiteralPath $s
  $who=$rights.GetOwner([Security.Principal.SecurityIdentifier]).Value
  if($who -notin $approved){throw 'untrusted owner'}
  $writeControl=0x000C0040 -bor 0x10000000 -bor 0x40000000
  if(-not $root){$writeControl=$writeControl -bor 0x00010110}
  foreach($a in $rights.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])){
    if($a.AccessControlType -ne [Security.AccessControl.AccessControlType]::Allow -or ($a.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly)){continue}
    if($a.IdentityReference.Value -notin $approved -and ($strict -or ([int]$a.FileSystemRights -band $writeControl))){throw 'untrusted access'}
  }
}
foreach($leaf in $plan.files){
  $root=[IO.Path]::GetPathRoot($leaf)
  if(-not $root -or $root -notmatch '^[a-zA-Z]:\\$'){throw 'not a local drive-letter path'}
  $drive=[IO.DriveInfo]::new($root)
  if($drive.DriveType -ne [IO.DriveType]::Fixed -or $drive.DriveFormat -ne 'NTFS'){throw 'not fixed NTFS'}
  if(-not (Test-Path -LiteralPath $leaf -PathType Leaf)){throw 'file absent'}
  Check-Access $leaf $true $false
  $dir=[IO.Path]::GetDirectoryName($leaf)
  Check-Access $dir $true $false
  do {
    $dir=[IO.Path]::GetDirectoryName($dir)
    if(-not $dir){throw 'missing ancestor'}
    Check-Access $dir $false ($dir -eq $root)
  } until($dir -eq $root)
}
if($plan.host){
  $rows=@(Get-NetIPAddress -AddressFamily IPv4 -InterfaceAlias 'Tailscale' -IPAddress $plan.host |
      Where-Object { $_.AddressState -eq 'Preferred' -and $_.Type -eq 'Unicast'})
  $interfaces=@(Get-NetIPInterface -InterfaceAlias 'Tailscale' -AddressFamily IPv4 |
      Where-Object { $_.WeakHostReceive -eq 'Disabled' -and $_.ConnectionState -eq 'Connected' })
  if($rows.Count -ne 1 -or $interfaces.Count -ne 1 -or $rows[0].InterfaceIndex -ne $interfaces[0].InterfaceIndex){throw 'adapter or strong-host check failed'}
}
'PROTECTED_SL_BRIDGE_OK'
`.replace('__PLAN__',encoded);
  const args=Buffer.from(script,'utf16le').toString('base64');
  const shell=path.join(system,'System32','WindowsPowerShell','v1.0','powershell.exe');
  const {stdout}=await promisify(execFile)(shell,['-NoProfile','-NonInteractive','-EncodedCommand',args],{
    windowsHide:true,timeout:15000,encoding:'utf8',maxBuffer:12000,
    env:{SystemRoot:system,PSModulePath:path.join(system,'System32','WindowsPowerShell','v1.0','Modules')}
  });
  if(stdout.trim()!=='PROTECTED_SL_BRIDGE_OK')throw new Error('Protected staging could not be established');
}
export async function assertOfficialTailscale(executable){
  const system=process.env.SystemRoot;
  if(process.platform!=='win32'||!system||!path.isAbsolute(executable)||path.basename(executable).toLowerCase()!=='tailscale.exe')
    throw new Error('SL_TAILSCALE_BINARY_NOT_APPROVED');
  const input=Buffer.from(path.resolve(executable),'utf8').toString('base64');
  const script=String.raw`
$ErrorActionPreference='Stop'
$exe=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('__PATH__'))
$service=Get-CimInstance Win32_Service -Filter "Name='Tailscale'"
if($null -eq $service -or $service.State -ne 'Running' -or $service.StartName -notin @('LocalSystem','NT AUTHORITY\SYSTEM')){throw 'service identity'}
if($service.PathName -match '^"([^"]+)"(?:\s|$)'){$daemon=$Matches[1]}
elseif($service.PathName -match '^(\S+)(?:\s|$)'){$daemon=$Matches[1]}else{throw 'service path'}
if([IO.Path]::GetFileName($daemon) -ine 'tailscaled.exe' -or [IO.Path]::GetDirectoryName($exe) -ine [IO.Path]::GetDirectoryName($daemon)){throw 'not the installed client'}
$root=[IO.Path]::GetPathRoot($exe)
if($root -notmatch '^[a-zA-Z]:\\$'){throw 'not a fixed volume'}
$drive=[IO.DriveInfo]::new($root)
if($drive.DriveType -ne 'Fixed' -or $drive.DriveFormat -ne 'NTFS'){throw 'not a fixed NTFS volume'}
$ids=@(([Security.Principal.WindowsIdentity]::GetCurrent().User.Value),'S-1-5-18','S-1-5-32-544','S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464')
function Check-CodePath($x,$regular,$volumeRoot){
 $item=Get-Item -LiteralPath $x -Force
 if($item.FullName.TrimEnd('\') -ine $x.TrimEnd('\') -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'reparse path'}
 $a=Get-Acl -LiteralPath $x
 if($a.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin $ids){throw 'untrusted binary owner'}
 $mask=0x000C0040 -bor 0x10000000 -bor 0x40000000
 if(-not $volumeRoot){$mask=$mask -bor 0x00010110}
 if($regular){$mask=$mask -bor 0x00000006}
 foreach($p in $a.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])){
  if($p.AccessControlType -ne [Security.AccessControl.AccessControlType]::Allow -or ($p.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly)){continue}
  if($p.IdentityReference.Value -notin $ids -and ([int]$p.FileSystemRights -band $mask)){throw 'replaceable binary or parent'}
 }
}
foreach($binary in @($exe,$daemon)){
 if(-not (Test-Path -LiteralPath $binary -PathType Leaf)){throw 'not a binary file'}
 Check-CodePath $binary $true $false
 $dir=[IO.Path]::GetDirectoryName($binary)
 while($dir){
  Check-CodePath $dir $false ($dir -eq $root)
  if($dir -eq $root){break}
  $dir=[IO.Path]::GetDirectoryName($dir)
 }
 $sign=Get-AuthenticodeSignature -LiteralPath $binary
 if($sign.Status -ne 'Valid' -or $sign.SignerCertificate.GetNameInfo([Security.Cryptography.X509Certificates.X509NameType]::SimpleName,$false) -cne 'Tailscale Inc.'){throw 'official signature missing'}
}
'VERIFIED_INSTALLED_TAILSCALE'
`.replace('__PATH__',input);
  const shell=path.join(system,'System32','WindowsPowerShell','v1.0','powershell.exe');
  const {stdout}=await promisify(execFile)(shell,['-NoProfile','-NonInteractive','-EncodedCommand',Buffer.from(script,'utf16le').toString('base64')],{
    windowsHide:true,timeout:20000,encoding:'utf8',maxBuffer:12000,
    env:{SystemRoot:system,PSModulePath:path.join(system,'System32','WindowsPowerShell','v1.0','Modules')}
  });
  if(stdout.trim()!=='VERIFIED_INSTALLED_TAILSCALE')throw new Error('SL_TAILSCALE_BINARY_NOT_APPROVED');
}

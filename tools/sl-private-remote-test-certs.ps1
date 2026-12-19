param([Parameter(Mandatory = $true)][string]$Folder)
$ErrorActionPreference = 'Stop'
$folderItem=Get-Item -LiteralPath $Folder -Force
$homeTemp=(Get-Item -LiteralPath ([IO.Path]::GetTempPath()) -Force).FullName.TrimEnd('\')
if(!$folderItem.PSIsContainer -or $folderItem.Parent.FullName -ine $homeTemp -or
   $folderItem.Name -notlike 'SL-Wss-Loopback-*' -or ($folderItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
   @(Get-ChildItem -LiteralPath $Folder -Force).Count -ne 0) {
    throw 'Certificates are only generated in a fresh, isolated test folder'
}
$utf = [Text.UTF8Encoding]::new($false)
$pattern = [Security.Cryptography.ECCurve+NamedCurves]::nistP256
$sha = [Security.Cryptography.HashAlgorithmName]::SHA256
$begin = [DateTimeOffset]::UtcNow.AddMinutes(-2)
$caKey = [Security.Cryptography.ECDsa]::Create($pattern)
$ca = $null
try {
    $bootstrap = [Security.Cryptography.X509Certificates.CertificateRequest]::new(
        'CN=SL Loopback Test Only', $caKey, $sha)
    $bootstrap.CertificateExtensions.Add([Security.Cryptography.X509Certificates.X509BasicConstraintsExtension]::new($true,$true,0,$true))
    $bootstrap.CertificateExtensions.Add([Security.Cryptography.X509Certificates.X509KeyUsageExtension]::new('KeyCertSign,CrlSign',$true))
    $ca = $bootstrap.CreateSelfSigned($begin,$begin.AddHours(2))
    $caPem = $ca.ExportCertificatePem()
    [IO.File]::WriteAllText((Join-Path $Folder 'test-ca.pem'), $caPem, $utf)
    foreach($row in @(@('correct','127.0.0.1'), @('different-leaf','127.0.0.1'), @('wrong-name','127.0.0.2'))) {
        $leafKey = [Security.Cryptography.ECDsa]::Create($pattern)
        $leaf = $null
        try {
            $leafRequest = [Security.Cryptography.X509Certificates.CertificateRequest]::new(
                'CN=SL Synthetic WSS Test Only', $leafKey, $sha)
            $leafRequest.CertificateExtensions.Add([Security.Cryptography.X509Certificates.X509BasicConstraintsExtension]::new($false,$false,0,$true))
            $leafRequest.CertificateExtensions.Add([Security.Cryptography.X509Certificates.X509KeyUsageExtension]::new('DigitalSignature',$true))
            $san = [Security.Cryptography.X509Certificates.SubjectAlternativeNameBuilder]::new()
            $san.AddIpAddress([Net.IPAddress]::Parse($row[1]))
            $leafRequest.CertificateExtensions.Add($san.Build($false))
            $uses = [Security.Cryptography.OidCollection]::new()
            [void]$uses.Add([Security.Cryptography.Oid]::new('1.3.6.1.5.5.7.3.1'))
            $leafRequest.CertificateExtensions.Add([Security.Cryptography.X509Certificates.X509EnhancedKeyUsageExtension]::new($uses,$false))
            $serial = [Security.Cryptography.RandomNumberGenerator]::GetBytes(16)
            $serial[0] = $serial[0] -band 0x7F
            $leaf = $leafRequest.Create($ca,$begin,$begin.AddMinutes(30),$serial)
            [IO.File]::WriteAllText((Join-Path $Folder ($row[0]+'.pem')), $leaf.ExportCertificatePem()+"`n"+$caPem, $utf)
            [IO.File]::WriteAllText((Join-Path $Folder ($row[0]+'.key')), $leafKey.ExportPkcs8PrivateKeyPem(), $utf)
            [IO.File]::WriteAllBytes((Join-Path $Folder ($row[0]+'.der')), $leaf.RawData)
        } finally {
            if($leaf){$leaf.Dispose()}
            $leafKey.Dispose()
        }
    }
} finally {
    if($ca){$ca.Dispose()}
    $caKey.Dispose()
}

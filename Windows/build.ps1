$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
try {
    New-Item -Force -ItemType Directory -Path dist | Out-Null
    $options = @('/nologo','/target:winexe','/platform:anycpu','/optimize+','/deterministic','/codepage:65001','/win32icon:QingJie.ico','/r:System.Windows.Forms.dll','/r:System.Drawing.dll','/r:System.Core.dll')
    & csc.exe @options /out:dist/QingJie.exe QingJie.cs Preferences.cs
    if ($LASTEXITCODE) { throw 'App build failed' }
    $hash = (Get-FileHash dist/QingJie.exe -Algorithm SHA256).Hash
    "static class Payload { public const string Sha256 = `"$hash`"; }" | Set-Content dist/Payload.cs -Encoding ASCII
    & csc.exe @options /out:dist/QingJieSetup.exe /r:Microsoft.CSharp.dll '/resource:dist/QingJie.exe,QingJie.exe' Setup.cs dist/Payload.cs
    if ($LASTEXITCODE) { throw 'Installer build failed' }
    Get-FileHash dist/QingJie*.exe -Algorithm SHA256 | Format-List
} finally { Pop-Location }

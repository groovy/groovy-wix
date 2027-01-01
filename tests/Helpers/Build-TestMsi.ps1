param(
    [Parameter(Mandatory = $true)]
    [string]$Version,

    [Parameter(Mandatory = $true)]
    [string]$OutDir,

    [string]$MSBuildPath,

    [switch]$SingleCultureFast
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$wixProjPath = Join-Path $repoRoot "groovy-wix\groovy-wix.wixproj"
$slnxPath = Join-Path $repoRoot "groovy-wix.slnx"
$fixtureScript = Join-Path $PSScriptRoot "New-GroovyFixture.ps1"

if (-not $MSBuildPath) {
    $cmd = Get-Command msbuild.exe -ErrorAction SilentlyContinue
    if ($cmd) {
        $MSBuildPath = $cmd.Source
    }
    else {
        $vswhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
        if (Test-Path $vswhere) {
            $MSBuildPath = & $vswhere -latest -requires Microsoft.Component.MSBuild -find "MSBuild\**\Bin\MSBuild.exe" | Where-Object { Test-Path $_ } | Select-Object -First 1
            if (-not $MSBuildPath) {
                $MSBuildPath = & $vswhere -latest -products * -requires Microsoft.Component.MSBuild -find "MSBuild\**\Bin\MSBuild.exe" | Where-Object { Test-Path $_ } | Select-Object -First 1
            }
        }
    }
}

if (-not $MSBuildPath -or -not (Test-Path $MSBuildPath)) {
    throw "MSBuild.exe not found."
}

New-Item -Path $OutDir -ItemType Directory -Force | Out-Null
$originalWixProj = [System.IO.File]::ReadAllText($wixProjPath)

try {
    & $fixtureScript -TargetRoot $repoRoot -Version $Version

    $updatedWixProj = $originalWixProj -replace 'x\.y\.z', $Version
    [System.IO.File]::WriteAllText($wixProjPath, $updatedWixProj, [System.Text.UTF8Encoding]::new($false))

    $msbuildArgs = @($slnxPath, "/restore", "/t:Clean,Build", "/p:Configuration=Release", "/p:Platform=x86")
    if ($SingleCultureFast) {
        $msbuildArgs += @("/p:Cultures=en-US", "/p:SuppressValidation=true")
    }

    & $MSBuildPath @msbuildArgs
    if ($LASTEXITCODE -ne 0) {
        throw "MSBuild failed for version $Version with exit code $LASTEXITCODE"
    }

    $msiName = "groovy-$Version.msi"
    $builtMsi = Join-Path $repoRoot "groovy-wix\bin\x86\Release\$msiName"
    $builtBaseMsi = Join-Path $repoRoot "groovy-wix\bin\x86\Release\en-US\$msiName"

    if (-not (Test-Path $builtMsi)) {
        throw "Expected multi-language MSI not found: $builtMsi"
    }

    Copy-Item -Path $builtMsi -Destination (Join-Path $OutDir $msiName) -Force
    if (Test-Path $builtBaseMsi) {
        Copy-Item -Path $builtBaseMsi -Destination (Join-Path $OutDir "groovy-$Version-en-US.msi") -Force
    }
}
finally {
    [System.IO.File]::WriteAllText($wixProjPath, $originalWixProj, [System.Text.UTF8Encoding]::new($false))
}

Write-Output "Built test MSI: $(Join-Path $OutDir "groovy-$Version.msi")"

param(
    [Parameter(Mandatory = $true)]
    [string]$ZipVersion,

    [string]$InstallerVersion,

    [string]$WixVersion,

    [Parameter(Mandatory = $true)]
    [string]$OutDir,

    [string]$ZipsBaseUrl = 'https://groovy.jfrog.io/artifactory/dist-release-local/groovy-zips',

    [string]$MSBuildPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not $InstallerVersion) {
    $InstallerVersion = $ZipVersion.ToLowerInvariant()
}

if (-not $WixVersion) {
    if ($ZipVersion -match '^(\d+\.\d+\.\d+)') {
        $WixVersion = $Matches[1]
    }
    else {
        throw "Could not derive numeric WiX version from '$ZipVersion'."
    }
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$wixProjPath = Join-Path $repoRoot 'groovy-wix\groovy-wix.wixproj'
$slnxPath = Join-Path $repoRoot 'groovy-wix.slnx'
$binaryDir = Join-Path $repoRoot 'apache-groovy-binary'
$docsDir = Join-Path $repoRoot 'apache-groovy-docs'

if (-not $MSBuildPath) {
    $cmd = Get-Command msbuild.exe -ErrorAction SilentlyContinue
    if ($cmd) {
        $MSBuildPath = $cmd.Source
    }
    else {
        $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
        if (Test-Path $vswhere) {
            $MSBuildPath = & $vswhere -latest -requires Microsoft.Component.MSBuild -find 'MSBuild\**\Bin\MSBuild.exe' | Where-Object { Test-Path $_ } | Select-Object -First 1
            if (-not $MSBuildPath) {
                $MSBuildPath = & $vswhere -latest -products * -requires Microsoft.Component.MSBuild -find 'MSBuild\**\Bin\MSBuild.exe' | Where-Object { Test-Path $_ } | Select-Object -First 1
            }
        }
    }
}

if (-not $MSBuildPath -or -not (Test-Path $MSBuildPath)) {
    throw 'MSBuild.exe not found.'
}

function Expand-GroovyArchive {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ZipPath,

        [Parameter(Mandatory = $true)]
        [string]$StagingDir,

        [Parameter(Mandatory = $true)]
        [string]$DestinationDir
    )

    if (Test-Path $DestinationDir) {
        Remove-Item -Path $DestinationDir -Recurse -Force
    }
    New-Item -Path $DestinationDir -ItemType Directory -Force | Out-Null

    Expand-Archive -Path $ZipPath -DestinationPath $StagingDir -Force

    $extractedRoots = @(Get-ChildItem -Path $StagingDir -Directory -Filter 'groovy-*')
    if ($extractedRoots.Count -ne 1) {
        throw "Expected a single groovy-* root directory in '$ZipPath', found $($extractedRoots.Count)."
    }

    Get-ChildItem -Path $extractedRoots[0].FullName -Force | Move-Item -Destination $DestinationDir
}

New-Item -Path $OutDir -ItemType Directory -Force | Out-Null
$tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ('groovy-msi-build-' + [System.Guid]::NewGuid().ToString('N'))
New-Item -Path $tempDir -ItemType Directory -Force | Out-Null

$originalWixProj = [System.IO.File]::ReadAllText($wixProjPath)

try {
    $baseUrl = $ZipsBaseUrl.TrimEnd('/')
    $binaryZipUrl = "$baseUrl/apache-groovy-binary-$ZipVersion.zip"
    $docsZipUrl = "$baseUrl/apache-groovy-docs-$ZipVersion.zip"
    $binaryZipPath = Join-Path $tempDir "apache-groovy-binary-$ZipVersion.zip"
    $docsZipPath = Join-Path $tempDir "apache-groovy-docs-$ZipVersion.zip"

    Write-Output "Downloading $binaryZipUrl"
    Invoke-WebRequest -UseBasicParsing -Uri $binaryZipUrl -OutFile $binaryZipPath

    Write-Output "Downloading $docsZipUrl"
    Invoke-WebRequest -UseBasicParsing -Uri $docsZipUrl -OutFile $docsZipPath

    Expand-GroovyArchive -ZipPath $binaryZipPath -StagingDir (Join-Path $tempDir 'bin-stage') -DestinationDir $binaryDir
    Expand-GroovyArchive -ZipPath $docsZipPath -StagingDir (Join-Path $tempDir 'docs-stage') -DestinationDir $docsDir

    $updatedWixProj = $originalWixProj `
        -replace '<OutputName>groovy-x\.y\.z</OutputName>', "<OutputName>groovy-$InstallerVersion</OutputName>" `
        -replace 'groovyVersion=x\.y\.z', "groovyVersion=$WixVersion"
    [System.IO.File]::WriteAllText($wixProjPath, $updatedWixProj, [System.Text.UTF8Encoding]::new($false))

    & $MSBuildPath $slnxPath /restore /t:Clean,Build /p:Configuration=Release /p:Platform=x86
    if ($LASTEXITCODE -ne 0) {
        throw "MSBuild failed for Groovy $ZipVersion with exit code $LASTEXITCODE."
    }

    $msiName = "groovy-$InstallerVersion.msi"
    $builtMsi = Join-Path $repoRoot "groovy-wix\bin\x86\Release\$msiName"
    if (-not (Test-Path $builtMsi)) {
        throw "Expected multi-language MSI not found: $builtMsi"
    }

    $outMsi = Join-Path $OutDir $msiName
    Copy-Item -Path $builtMsi -Destination $outMsi -Force

    $hash = (Get-FileHash -Path $outMsi -Algorithm SHA256).Hash.ToLowerInvariant()
    Set-Content -Path "$outMsi.sha256" -Value "$hash  $msiName" -NoNewline

    Write-Output "Built MSI: $outMsi (SHA-256: $hash)"
}
finally {
    [System.IO.File]::WriteAllText($wixProjPath, $originalWixProj, [System.Text.UTF8Encoding]::new($false))
    if (Test-Path $tempDir) {
        Remove-Item -Path $tempDir -Recurse -Force
    }
}

param(
    [Parameter(Mandatory = $true)]
    [string]$OutputDir,

    [Parameter(Mandatory = $true)]
    [string]$MsiName,

    [Parameter(Mandatory = $true)]
    [string]$Cultures,

    [string]$BaseCulture = "en-US"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$msiOpenDatabaseModeReadOnly = 0
$msiOpenDatabaseModeTransact = 1
$pidTemplate = 7
$msiTransformErrorChangeCodePage = 0x0020
$msiTransformValidationLanguage = 0x0001
$msiTransformValidationProduct = 0x0002
$msiTransformValidationUpgradeCode = 0x0800
$validationFlags = $msiTransformValidationLanguage -bor $msiTransformValidationProduct -bor $msiTransformValidationUpgradeCode

function Get-ProductLanguage {
    param(
        [object]$Database
    )

    $view = $Database.OpenView("SELECT Value FROM Property WHERE Property = 'ProductLanguage'")
    $view.Execute() | Out-Null
    $record = $view.Fetch()
    $language = $record.StringData(1).Trim()
    $view.Close() | Out-Null
    [System.Runtime.InteropServices.Marshal]::ReleaseComObject($record) | Out-Null
    [System.Runtime.InteropServices.Marshal]::ReleaseComObject($view) | Out-Null
    return $language
}

$resolvedOutputDir = (Resolve-Path $OutputDir).Path
$baseMsi = Join-Path (Join-Path $resolvedOutputDir $BaseCulture) $MsiName
if (-not (Test-Path $baseMsi)) {
    throw "Base MSI not found: $baseMsi"
}

$finalMsi = Join-Path $resolvedOutputDir $MsiName
Copy-Item -Path $baseMsi -Destination $finalMsi -Force

$cultureList = $Cultures -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' }
$otherCultures = $cultureList | Where-Object { $_ -ne $BaseCulture }

$installer = New-Object -ComObject WindowsInstaller.Installer
$allLcids = [System.Collections.Generic.List[string]]::new()

$tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("groovy-wix-mst-" + [System.Guid]::NewGuid().ToString("N"))
New-Item -Path $tempDir -ItemType Directory -Force | Out-Null

try {
    $transforms = @()
    $baseDb = $installer.OpenDatabase($baseMsi, $msiOpenDatabaseModeReadOnly)
    try {
        $baseLcid = Get-ProductLanguage -Database $baseDb
        $allLcids.Add($baseLcid)

        foreach ($culture in $otherCultures) {
            $localizedMsi = Join-Path (Join-Path $resolvedOutputDir $culture) $MsiName
            if (-not (Test-Path $localizedMsi)) {
                throw "Localized MSI not found for culture '$culture': $localizedMsi"
            }

            $localizedDb = $installer.OpenDatabase($localizedMsi, $msiOpenDatabaseModeReadOnly)
            try {
                $lcid = Get-ProductLanguage -Database $localizedDb
                $mstPath = Join-Path $tempDir "$lcid.mst"

                $hasDifferences = $localizedDb.GenerateTransform($baseDb, $mstPath)
                if (-not $hasDifferences) {
                    throw "No differences found between '$BaseCulture' and '$culture'"
                }

                $localizedDb.CreateTransformSummaryInfo($baseDb, $mstPath, $msiTransformErrorChangeCodePage, $validationFlags)

                $allLcids.Add($lcid)
                $transforms += [PSCustomObject]@{
                    Culture = $culture
                    Lcid    = $lcid
                    MstPath = $mstPath
                }
            }
            finally {
                [System.Runtime.InteropServices.Marshal]::ReleaseComObject($localizedDb) | Out-Null
            }
        }
    }
    finally {
        [System.Runtime.InteropServices.Marshal]::ReleaseComObject($baseDb) | Out-Null
    }

    $db = $installer.OpenDatabase($finalMsi, $msiOpenDatabaseModeTransact)
    try {
        foreach ($transform in $transforms) {
            $view = $db.OpenView("INSERT INTO ``_Storages`` (``Name``, ``Data``) VALUES ('$($transform.Lcid)', ?)")
            $record = $installer.CreateRecord(1)
            $record.SetStream(1, $transform.MstPath)
            $view.Execute($record)
            $view.Close()
            [System.Runtime.InteropServices.Marshal]::ReleaseComObject($record) | Out-Null
            [System.Runtime.InteropServices.Marshal]::ReleaseComObject($view) | Out-Null
        }

        $summaryInfo = $db.SummaryInformation(1)
        $currentTemplate = $summaryInfo.Property($pidTemplate)
        $archPrefix = ($currentTemplate -split ';')[0]
        $summaryInfo.Property($pidTemplate) = "$archPrefix;$($allLcids -join ',')"
        $summaryInfo.Persist()
        [System.Runtime.InteropServices.Marshal]::ReleaseComObject($summaryInfo) | Out-Null

        $db.Commit()
    }
    finally {
        [System.Runtime.InteropServices.Marshal]::ReleaseComObject($db) | Out-Null
    }
}
finally {
    [System.Runtime.InteropServices.Marshal]::ReleaseComObject($installer) | Out-Null
    if (Test-Path $tempDir) {
        Remove-Item -Path $tempDir -Recurse -Force
    }
}

Write-Output "Created multi-language MSI: $finalMsi (LCIDs: $($allLcids -join ','))"

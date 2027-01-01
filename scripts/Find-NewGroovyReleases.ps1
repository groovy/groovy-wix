param(
    [string[]]$Tracks = @('4.', '5.1.', '6.', '7.'),

    [string]$ManualVersion,

    [switch]$IncludeExisting,

    [switch]$AsJson,

    [string]$ZipsUrl = 'https://groovy.jfrog.io/artifactory/dist-release-local/groovy-zips/',

    [string]$InstallersUrl = 'https://groovy.jfrog.io/artifactory/dist-release-local/groovy-windows-installer/',

    [string]$ZipsHtml,

    [string]$InstallersHtml
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$versionPattern = '^(\d+)\.(\d+)\.(\d+)(?:-(alpha|beta|rc)-?(\d+))?$'

function ConvertTo-ParsedVersion {
    param(
        [Parameter(Mandatory = $true)]
        [string]$VersionString
    )

    if ($VersionString -notmatch $versionPattern) {
        return $null
    }

    $major = [int]$Matches[1]
    $minor = [int]$Matches[2]
    $patch = [int]$Matches[3]
    $preTag = $Matches[4]
    $preNum = if ($Matches[5]) { [int]$Matches[5] } else { 0 }

    $preRank = switch ($preTag) {
        'alpha' { 1 }
        'beta'  { 2 }
        'rc'    { 3 }
        default { 4 }
    }

    return [PSCustomObject]@{
        Raw            = $VersionString
        Major          = $major
        Minor          = $minor
        Patch          = $patch
        PrereleaseRank = $preRank
        PrereleaseNum  = $preNum
        WixVersion     = "$major.$minor.$patch"
        InstallerVer   = $VersionString.ToLowerInvariant()
    }
}

function ConvertTo-ReleaseRecord {
    param(
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Parsed,

        [string]$Track = ''
    )

    return [ordered]@{
        track             = $Track
        zip_version       = $Parsed.Raw
        installer_version = $Parsed.InstallerVer
        wix_version       = $Parsed.WixVersion
    }
}

function Format-JsonArray {
    param(
        [object[]]$Items
    )

    if (-not $Items -or $Items.Count -eq 0) {
        return '[]'
    }
    if ($Items.Count -eq 1) {
        return '[' + ($Items[0] | ConvertTo-Json -Compress) + ']'
    }
    return ($Items | ConvertTo-Json -Compress)
}

if (-not $PSBoundParameters.ContainsKey('ZipsHtml')) {
    $ZipsHtml = (Invoke-WebRequest -UseBasicParsing -Uri $ZipsUrl).Content
}

$binaryVersions = [System.Collections.Generic.List[string]]::new()
foreach ($m in [regex]::Matches($ZipsHtml, 'href="apache-groovy-binary-([^"]+)\.zip"')) {
    $binaryVersions.Add($m.Groups[1].Value)
}

$docsVersionSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
foreach ($m in [regex]::Matches($ZipsHtml, 'href="apache-groovy-docs-([^"]+)\.zip"')) {
    [void]$docsVersionSet.Add($m.Groups[1].Value)
}

$availableByLower = @{}
$availableParsed = [System.Collections.Generic.List[object]]::new()
foreach ($ver in $binaryVersions) {
    if (-not $docsVersionSet.Contains($ver)) {
        continue
    }
    $parsed = ConvertTo-ParsedVersion -VersionString $ver
    if ($null -eq $parsed) {
        continue
    }
    $lower = $ver.ToLowerInvariant()
    if (-not $availableByLower.ContainsKey($lower)) {
        $availableByLower[$lower] = $parsed
        $availableParsed.Add($parsed)
    }
}

$results = [System.Collections.Generic.List[object]]::new()

if (-not [string]::IsNullOrWhiteSpace($ManualVersion)) {
    $trimmed = $ManualVersion.Trim()
    $manualParsed = ConvertTo-ParsedVersion -VersionString $trimmed
    if ($null -eq $manualParsed) {
        throw "Invalid Groovy version format: '$trimmed'."
    }

    $lookupKey = $trimmed.ToLowerInvariant()
    if (-not $availableByLower.ContainsKey($lookupKey)) {
        throw "Groovy version '$trimmed' was not found with both binary and docs zips at $ZipsUrl."
    }

    $resolved = $availableByLower[$lookupKey]
    $results.Add((ConvertTo-ReleaseRecord -Parsed $resolved -Track 'manual'))
}
else {
    if (-not $PSBoundParameters.ContainsKey('InstallersHtml')) {
        $InstallersHtml = (Invoke-WebRequest -UseBasicParsing -Uri $InstallersUrl).Content
    }

    $existingInstallers = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($m in [regex]::Matches($InstallersHtml, 'href="groovy-([^"]+)/"')) {
        [void]$existingInstallers.Add($m.Groups[1].Value)
    }

    foreach ($track in $Tracks) {
        $latestForTrack = $availableParsed |
            Where-Object { $_.Raw.StartsWith($track, [System.StringComparison]::OrdinalIgnoreCase) } |
            Sort-Object -Property Major, Minor, Patch, PrereleaseRank, PrereleaseNum -Descending |
            Select-Object -First 1

        if ($null -eq $latestForTrack) {
            continue
        }

        if (-not $IncludeExisting -and $existingInstallers.Contains($latestForTrack.InstallerVer)) {
            continue
        }

        $results.Add((ConvertTo-ReleaseRecord -Parsed $latestForTrack -Track $track.TrimEnd('.')))
    }
}

if ($AsJson) {
    Write-Output (Format-JsonArray -Items $results.ToArray())
}
else {
    $results.ToArray()
}

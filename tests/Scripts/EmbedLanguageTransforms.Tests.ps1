param(
    [string]$SampleBaseMsiPath
)

BeforeAll {
    $script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
    $script:ScriptPath = Join-Path $script:RepoRoot "groovy-wix\EmbedLanguageTransforms.ps1"
    $script:TempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("groovy-wix-embed-test-" + [System.Guid]::NewGuid().ToString("N"))
    New-Item -Path $script:TempRoot -ItemType Directory -Force | Out-Null

    function script:Invoke-EmbedScript {
        param(
            [string]$OutputDir,
            [string]$MsiName,
            [string]$Cultures
        )
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script:ScriptPath -OutputDir $OutputDir -MsiName $MsiName -Cultures $Cultures 2>&1
    }
}

AfterAll {
    if ($script:TempRoot -and (Test-Path $script:TempRoot)) {
        Remove-Item -Path $script:TempRoot -Recurse -Force
    }
}

Describe "EmbedLanguageTransforms.ps1" {
    It "fails when the base culture MSI does not exist" {
        $dir = Join-Path $script:TempRoot "missing-base"
        New-Item -Path $dir -ItemType Directory -Force | Out-Null

        $output = Invoke-EmbedScript -OutputDir $dir -MsiName "groovy-1.0.0.msi" -Cultures "en-US;de-DE"
        $LASTEXITCODE | Should -Not -Be 0
        ($output -join "`n") | Should -Match "Base MSI not found"
    }

    It "fails when a localized culture MSI is missing" {
        if (-not $SampleBaseMsiPath -or -not (Test-Path $SampleBaseMsiPath)) {
            Set-ItResult -Skipped -Because "No -SampleBaseMsiPath provided"
            return
        }

        $dir = Join-Path $script:TempRoot "missing-localized"
        $enDir = Join-Path $dir "en-US"
        New-Item -Path $enDir -ItemType Directory -Force | Out-Null
        Copy-Item -Path $SampleBaseMsiPath -Destination (Join-Path $enDir "groovy-test.msi") -Force

        $output = Invoke-EmbedScript -OutputDir $dir -MsiName "groovy-test.msi" -Cultures "en-US;de-DE"
        $LASTEXITCODE | Should -Not -Be 0
        ($output -join "`n") | Should -Match "Localized MSI not found for culture 'de-DE'"
    }

    It "fails when a localized MSI has no differences from the base MSI" {
        if (-not $SampleBaseMsiPath -or -not (Test-Path $SampleBaseMsiPath)) {
            Set-ItResult -Skipped -Because "No -SampleBaseMsiPath provided"
            return
        }

        $dir = Join-Path $script:TempRoot "identical-msi"
        $enDir = Join-Path $dir "en-US"
        $deDir = Join-Path $dir "de-DE"
        New-Item -Path $enDir, $deDir -ItemType Directory -Force | Out-Null
        Copy-Item -Path $SampleBaseMsiPath -Destination (Join-Path $enDir "groovy-test.msi") -Force
        Copy-Item -Path $SampleBaseMsiPath -Destination (Join-Path $deDir "groovy-test.msi") -Force

        $output = Invoke-EmbedScript -OutputDir $dir -MsiName "groovy-test.msi" -Cultures "en-US;de-DE"
        $LASTEXITCODE | Should -Not -Be 0
        ($output -join "`n") | Should -Match "No differences found"
    }
}

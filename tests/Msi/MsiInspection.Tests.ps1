param(
    [Parameter(Mandatory = $true)]
    [string]$MsiPath,

    [Parameter(Mandatory = $true)]
    [string]$ExpectedVersion
)

BeforeAll {
    $script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
    $script:ResolvedMsiPath = (Resolve-Path $MsiPath).Path

    $script:ExpectedLcids = @()
    foreach ($file in (Get-ChildItem -Path (Join-Path $script:RepoRoot "groovy-wix\Localization") -Filter "*.wxl" | Sort-Object Name)) {
        [xml]$doc = Get-Content -Path $file.FullName -Raw
        $lang = ($doc.WixLocalization.String | Where-Object { $_.Id -eq "Language" }).Value.Trim()
        $script:ExpectedLcids += $lang
    }

    function script:Invoke-MsiQuery {
        param(
            [string]$Query,
            [int]$ColumnCount = 2
        )

        $installer = New-Object -ComObject WindowsInstaller.Installer
        $db = $null
        $view = $null
        $rows = [System.Collections.Generic.List[object]]::new()
        try {
            $db = $installer.OpenDatabase($script:ResolvedMsiPath, 0)
            $view = $db.OpenView($Query)
            $view.Execute() | Out-Null
            while ($null -ne ($record = $view.Fetch())) {
                try {
                    $values = @()
                    for ($i = 1; $i -le $ColumnCount; $i++) {
                        $values += $record.StringData($i)
                    }
                    $rows.Add([PSCustomObject]@{ Columns = $values })
                }
                finally {
                    [System.Runtime.InteropServices.Marshal]::ReleaseComObject($record) | Out-Null
                }
            }
        }
        finally {
            if ($view) {
                $view.Close() | Out-Null
                [System.Runtime.InteropServices.Marshal]::ReleaseComObject($view) | Out-Null
            }
            if ($db) { [System.Runtime.InteropServices.Marshal]::ReleaseComObject($db) | Out-Null }
            [System.Runtime.InteropServices.Marshal]::ReleaseComObject($installer) | Out-Null
        }
        return $rows.ToArray()
    }

    function script:Get-MsiSummaryTemplate {
        $installer = New-Object -ComObject WindowsInstaller.Installer
        $db = $null
        $summaryInfo = $null
        try {
            $db = $installer.OpenDatabase($script:ResolvedMsiPath, 0)
            $summaryInfo = $db.SummaryInformation(0)
            return $summaryInfo.Property(7)
        }
        finally {
            if ($summaryInfo) { [System.Runtime.InteropServices.Marshal]::ReleaseComObject($summaryInfo) | Out-Null }
            if ($db) { [System.Runtime.InteropServices.Marshal]::ReleaseComObject($db) | Out-Null }
            [System.Runtime.InteropServices.Marshal]::ReleaseComObject($installer) | Out-Null
        }
    }

    $script:Properties = @{}
    foreach ($row in (Invoke-MsiQuery -Query "SELECT Property, Value FROM Property" -ColumnCount 2)) {
        $script:Properties[$row.Columns[0]] = $row.Columns[1]
    }
}

Describe "MSI database inspection" {
    It "sets expected core package properties" {
        $script:Properties["ProductName"] | Should -Be "Groovy"
        $script:Properties["Manufacturer"] | Should -Be "The Groovy Team"
        $script:Properties["ProductVersion"] | Should -Be $ExpectedVersion
        $script:Properties["UpgradeCode"] | Should -Be "{786BFBD0-0462-4AAD-B54E-70F1F3F58A9A}"
        $script:Properties["ARPPRODUCTICON"] | Should -Be "GroovyIcon"
        $script:Properties["ProductLanguage"] | Should -Be "1033"
        $script:Properties["ProductCode"] | Should -Match '^\{[0-9A-F-]{36}\}$'
    }

    It "defines expected features and install levels" {
        $features = @{}
        foreach ($row in (Invoke-MsiQuery -Query "SELECT Feature, Level FROM Feature" -ColumnCount 2)) {
            $features[$row.Columns[0]] = [int]$row.Columns[1]
        }

        $features["GroovyBinaries"] | Should -Be 1
        $features["GroovyEnvironmentVariables"] | Should -Be 1
        $features["GroovyBinariesShortcuts"] | Should -Be 1
        $features["GroovyBinariesStartMenuShortcuts"] | Should -Be 1
        $features["GroovyBinariesDesktopShortcuts"] | Should -Be 1
        $features["GroovyDocs"] | Should -Be 4
        $features["GroovyDocsShortcuts"] | Should -Be 4
    }

    It "defines GROOVY_HOME and PATH environment entries" {
        $envRows = Invoke-MsiQuery -Query "SELECT Name, Value FROM Environment" -ColumnCount 2
        $groovyHome = @($envRows | Where-Object { $_.Columns[0] -match 'GROOVY_HOME$' })
        $pathEntry = @($envRows | Where-Object { $_.Columns[0] -match 'PATH$' })

        $groovyHome.Count | Should -Be 1
        $groovyHome[0].Columns[1] | Should -Be "[APPLICATION_FOLDER]"
        $pathEntry.Count | Should -Be 1
        $pathEntry[0].Columns[1] | Should -Match '%GROOVY_HOME%bin'
    }

    It "defines all expected shortcuts" {
        $shortcuts = @{}
        foreach ($row in (Invoke-MsiQuery -Query "SELECT Shortcut, Target, Arguments FROM Shortcut" -ColumnCount 3)) {
            $shortcuts[$row.Columns[0]] = @{ Target = $row.Columns[1]; Arguments = $row.Columns[2] }
        }

        $expectedIds = @(
            "GroovyConsoleStartMenuShortcut",
            "GroovyShellStartMenuShortcut",
            "GroovyConsoleDesktopShortcut",
            "GroovyShellDesktopShortcut",
            "GroovyAPIShortcut",
            "GroovyDocumentationShortcut",
            "GroovyGAPIShortcut",
            "GroovyJDKShortcut"
        )
        foreach ($id in $expectedIds) {
            $shortcuts.ContainsKey($id) | Should -BeTrue -Because "Shortcut '$id' must exist"
        }

        $shortcuts["GroovyConsoleStartMenuShortcut"].Target | Should -Be "[APPLICATION_FOLDER]groovyConsole.exe"
        $shortcuts["GroovyShellStartMenuShortcut"].Target | Should -Be "[SystemFolder]cmd.exe"
        $shortcuts["GroovyShellStartMenuShortcut"].Arguments | Should -Match 'groovysh\.bat'
    }

    It "packages groovyConsole.exe and startGroovy.bat" {
        $files = @(Invoke-MsiQuery -Query "SELECT FileName FROM File" -ColumnCount 1 | ForEach-Object { $_.Columns[0] })
        @($files | Where-Object { $_ -match '(^|\|)groovyConsole\.exe$' }) | Should -Not -BeNullOrEmpty
        @($files | Where-Object { $_ -match '(^|\|)startGroovy\.bat$' }) | Should -Not -BeNullOrEmpty
    }

    It "lists all culture LCIDs in Summary Information and embeds non-base language transforms" {
        $template = Get-MsiSummaryTemplate
        $template | Should -Match '^[^;]+;[\d,]+$'
        $templateLcids = ($template -split ';')[1] -split ','

        ($templateLcids | Sort-Object) | Should -Be ($script:ExpectedLcids | Sort-Object)

        $storageNames = @(Invoke-MsiQuery -Query "SELECT Name FROM _Storages" -ColumnCount 1 | ForEach-Object { $_.Columns[0] })
        $expectedNonBase = @($script:ExpectedLcids | Where-Object { $_ -ne "1033" } | Sort-Object)
        ($storageNames | Sort-Object) | Should -Be $expectedNonBase
    }
}

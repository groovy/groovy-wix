param(
    [Parameter(Mandatory = $true)]
    [string]$MsiPath,

    [Parameter(Mandatory = $true)]
    [string]$UpgradeMsiPath,

    [Parameter(Mandatory = $true)]
    [string]$Version,

    [Parameter(Mandatory = $true)]
    [string]$UpgradeVersion,

    [string]$LogDir = (Join-Path ([System.IO.Path]::GetTempPath()) "groovy-wix-msi-logs")
)

BeforeAll {
    $script:ResolvedMsiPath = (Resolve-Path $MsiPath).Path
    $script:ResolvedUpgradeMsiPath = (Resolve-Path $UpgradeMsiPath).Path
    $script:ResolvedLogDir = $LogDir
    New-Item -Path $script:ResolvedLogDir -ItemType Directory -Force | Out-Null

    $script:DefaultInstallDir = Join-Path ${env:ProgramFiles(x86)} "Groovy"
    $script:CustomInstallDir = "C:\Groovy Test (x86)"
    $script:EnvRegPath = "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment"

    function script:Invoke-MsiExec {
        param(
            [string[]]$Arguments,
            [string]$LogName
        )

        $logPath = Join-Path $script:ResolvedLogDir $LogName
        $fullArgs = $Arguments + @("/qn", "/l*v", "`"$logPath`"")
        $proc = Start-Process -FilePath "msiexec.exe" -ArgumentList $fullArgs -Wait -PassThru -NoNewWindow
        return [PSCustomObject]@{
            ExitCode = $proc.ExitCode
            LogPath  = $logPath
        }
    }

    function script:Get-InstalledGroovyArpEntries {
        $paths = @(
            "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
            "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
        )
        Get-ItemProperty -Path $paths -ErrorAction SilentlyContinue |
            Where-Object { $_.PSObject.Properties["DisplayName"] -and $_.DisplayName -eq "Groovy" }
    }

    function script:Get-StartMenuGroovyDir {
        foreach ($root in @(
            [Environment]::GetFolderPath("CommonPrograms"),
            [Environment]::GetFolderPath("Programs")
        )) {
            if ($root) {
                $candidate = Join-Path $root "Groovy"
                if (Test-Path $candidate) {
                    return $candidate
                }
            }
        }
        return $null
    }

    function script:Get-DesktopShortcut {
        param([string]$Name)
        foreach ($root in @(
            [Environment]::GetFolderPath("CommonDesktopDirectory"),
            [Environment]::GetFolderPath("DesktopDirectory")
        )) {
            if ($root) {
                $candidate = Join-Path $root "$Name.lnk"
                if (Test-Path $candidate) {
                    return $candidate
                }
            }
        }
        return $null
    }

    function script:Get-ShortcutDetails {
        param([string]$LnkPath)
        $shell = New-Object -ComObject WScript.Shell
        try {
            $shortcut = $shell.CreateShortcut($LnkPath)
            return [PSCustomObject]@{
                TargetPath       = $shortcut.TargetPath
                Arguments        = $shortcut.Arguments
                WorkingDirectory = $shortcut.WorkingDirectory
            }
        }
        finally {
            [System.Runtime.InteropServices.Marshal]::ReleaseComObject($shell) | Out-Null
        }
    }

    function script:Uninstall-IfPresent {
        param(
            [string]$PathToMsi,
            [string]$LogName
        )
        Invoke-MsiExec -Arguments @("/x", "`"$PathToMsi`"") -LogName $LogName | Out-Null
    }
}

AfterAll {
    Uninstall-IfPresent -PathToMsi $script:ResolvedMsiPath -LogName "cleanup-base.log"
    Uninstall-IfPresent -PathToMsi $script:ResolvedUpgradeMsiPath -LogName "cleanup-upgrade.log"
    if (Test-Path $script:CustomInstallDir) {
        Remove-Item -Path $script:CustomInstallDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Describe "Headless MSI install, upgrade, and uninstall" {
    It "performs a clean default install and uninstall" {
        $install = Invoke-MsiExec -Arguments @("/i", "`"$script:ResolvedMsiPath`"") -LogName "default-install.log"
        $install.ExitCode | Should -Be 0 -Because "Default install should succeed (see $($install.LogPath))"

        Test-Path (Join-Path $script:DefaultInstallDir "groovyConsole.exe") | Should -BeTrue
        Test-Path (Join-Path $script:DefaultInstallDir "bin\groovy.bat") | Should -BeTrue
        Test-Path (Join-Path $script:DefaultInstallDir "bin\startGroovy.bat") | Should -BeTrue
        Test-Path (Join-Path $script:DefaultInstallDir "docs\html\api\index.html") | Should -BeFalse

        $startGroovy = Get-Content -Path (Join-Path $script:DefaultInstallDir "bin\startGroovy.bat") -Raw
        $startGroovy | Should -Match '!STARTER_CLASSPATH!'
        $startGroovy | Should -Match '!GROOVY_HOME!'

        $envProps = Get-ItemProperty -Path $script:EnvRegPath
        $envProps.GROOVY_HOME | Should -Be "$script:DefaultInstallDir\"
        $envProps.Path | Should -Match '%GROOVY_HOME%bin'

        $startMenuDir = Get-StartMenuGroovyDir
        $startMenuDir | Should -Not -BeNullOrEmpty
        $consoleStartLnk = Join-Path $startMenuDir "Groovy Console.lnk"
        $shellStartLnk = Join-Path $startMenuDir "Groovy Shell.lnk"
        Test-Path $consoleStartLnk | Should -BeTrue
        Test-Path $shellStartLnk | Should -BeTrue
        (Get-ShortcutDetails -LnkPath $consoleStartLnk).TargetPath | Should -Be (Join-Path $script:DefaultInstallDir "groovyConsole.exe")

        $consoleDesktopLnk = Get-DesktopShortcut -Name "Groovy Console"
        $consoleDesktopLnk | Should -Not -BeNullOrEmpty

        $groovyOut = & cmd.exe /c "`"$(Join-Path $script:DefaultInstallDir 'bin\groovy.bat')`" --version" 2>&1
        $LASTEXITCODE | Should -Be 0
        ($groovyOut -join "`n") | Should -Match ([regex]::Escape($Version))

        $consoleProc = Start-Process -FilePath (Join-Path $script:DefaultInstallDir "groovyConsole.exe") -Wait -PassThru -NoNewWindow
        $consoleProc.ExitCode | Should -Be 0

        $uninstall = Invoke-MsiExec -Arguments @("/x", "`"$script:ResolvedMsiPath`"") -LogName "default-uninstall.log"
        $uninstall.ExitCode | Should -Be 0

        Test-Path (Join-Path $script:DefaultInstallDir "groovyConsole.exe") | Should -BeFalse
        (Get-ItemProperty -Path $script:EnvRegPath).PSObject.Properties["GROOVY_HOME"] | Should -BeNullOrEmpty
        (Get-ItemProperty -Path $script:EnvRegPath).Path | Should -Not -Match '%GROOVY_HOME%bin'
        Get-DesktopShortcut -Name "Groovy Console" | Should -BeNullOrEmpty
    }

    It "installs all features to a custom path with spaces and parentheses" {
        $install = Invoke-MsiExec -Arguments @(
            "/i", "`"$script:ResolvedMsiPath`"",
            "ADDLOCAL=ALL",
            "APPLICATION_FOLDER=`"$script:CustomInstallDir\`""
        ) -LogName "custom-path-install.log"
        $install.ExitCode | Should -Be 0 -Because "Custom path install should succeed (see $($install.LogPath))"

        try {
            Test-Path (Join-Path $script:CustomInstallDir "groovyConsole.exe") | Should -BeTrue
            Test-Path (Join-Path $script:CustomInstallDir "docs\html\api\index.html") | Should -BeTrue
            Test-Path (Join-Path $script:CustomInstallDir "docs\html\documentation\index.html") | Should -BeTrue
            Test-Path (Join-Path $script:CustomInstallDir "docs\html\gapi\index.html") | Should -BeTrue
            Test-Path (Join-Path $script:CustomInstallDir "docs\html\groovy-jdk\index.html") | Should -BeTrue

            $envProps = Get-ItemProperty -Path $script:EnvRegPath
            $envProps.GROOVY_HOME | Should -Be "$script:CustomInstallDir\"

            $startMenuDir = Get-StartMenuGroovyDir
            $docsMenuDir = Join-Path $startMenuDir "Documentation"
            Test-Path $docsMenuDir | Should -BeTrue
            foreach ($shortcutName in @("Groovy API.lnk", "Groovy Documentation.lnk", "Groovy GroovyDocs.lnk", "Groovy JDK API.lnk")) {
                $lnk = Join-Path $docsMenuDir $shortcutName
                Test-Path $lnk | Should -BeTrue
                $target = (Get-ShortcutDetails -LnkPath $lnk).TargetPath
                Test-Path $target | Should -BeTrue -Because "Shortcut '$shortcutName' target '$target' must exist"
            }

            $groovyOut = & cmd.exe /c "`"$(Join-Path $script:CustomInstallDir 'bin\groovy.bat')`" --version" 2>&1
            $LASTEXITCODE | Should -Be 0
            ($groovyOut -join "`n") | Should -Match ([regex]::Escape($Version))

            $consoleProc = Start-Process -FilePath (Join-Path $script:CustomInstallDir "groovyConsole.exe") -Wait -PassThru -NoNewWindow
            $consoleProc.ExitCode | Should -Be 0
        }
        finally {
            $uninstall = Invoke-MsiExec -Arguments @("/x", "`"$script:ResolvedMsiPath`"") -LogName "custom-path-uninstall.log"
            $uninstall.ExitCode | Should -Be 0
        }
    }

    It "applies embedded language transforms during silent install" {
        $install = Invoke-MsiExec -Arguments @(
            "/i", "`"$script:ResolvedMsiPath`"",
            "ADDLOCAL=ALL",
            'TRANSFORMS=":1031"'
        ) -LogName "localized-de-install.log"
        $install.ExitCode | Should -Be 0 -Because "German transform install should succeed (see $($install.LogPath))"

        try {
            $startMenuDir = Get-StartMenuGroovyDir
            $startMenuDir | Should -Not -BeNullOrEmpty
            Test-Path (Join-Path $startMenuDir "Dokumentation") | Should -BeTrue
        }
        finally {
            $uninstall = Invoke-MsiExec -Arguments @("/x", "`"$script:ResolvedMsiPath`"") -LogName "localized-de-uninstall.log"
            $uninstall.ExitCode | Should -Be 0
        }
    }

    It "upgrades cleanly to a newer version and rejects downgrades" {
        $installV1 = Invoke-MsiExec -Arguments @("/i", "`"$script:ResolvedMsiPath`"") -LogName "upgrade-v1-install.log"
        $installV1.ExitCode | Should -Be 0

        try {
            $installV2 = Invoke-MsiExec -Arguments @("/i", "`"$script:ResolvedUpgradeMsiPath`"") -LogName "upgrade-v2-install.log"
            $installV2.ExitCode | Should -Be 0 -Because "Major upgrade should succeed (see $($installV2.LogPath))"

            $arpEntries = @(Get-InstalledGroovyArpEntries)
            $arpEntries.Count | Should -Be 1
            $arpEntries[0].DisplayVersion | Should -Be $UpgradeVersion

            $downgrade = Invoke-MsiExec -Arguments @("/i", "`"$script:ResolvedMsiPath`"") -LogName "downgrade-attempt.log"
            $downgrade.ExitCode | Should -Be 1603
            $downgradeLog = Get-Content -Path $downgrade.LogPath -Raw
            $downgradeLog | Should -Match "newer version"
        }
        finally {
            $uninstallV2 = Invoke-MsiExec -Arguments @("/x", "`"$script:ResolvedUpgradeMsiPath`"") -LogName "upgrade-v2-uninstall.log"
            $uninstallV2.ExitCode | Should -Be 0
        }
    }
}

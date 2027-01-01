BeforeAll {
    $script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
    $script:WixProjPath = Join-Path $script:RepoRoot "groovy-wix\groovy-wix.wixproj"

    function script:Find-MSBuild {
        $cmd = Get-Command msbuild.exe -ErrorAction SilentlyContinue
        if ($cmd) {
            return $cmd.Source
        }

        $vswhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
        if (Test-Path $vswhere) {
            $found = & $vswhere -latest -products * -requires Microsoft.Component.MSBuild -find "MSBuild\**\Bin\MSBuild.exe" | Select-Object -First 1
            if ($found -and (Test-Path $found)) {
                return $found
            }
        }

        throw "MSBuild.exe not found."
    }

    $script:MSBuild = Find-MSBuild

    [xml]$wixProj = Get-Content -Path $script:WixProjPath -Raw
    $usingTaskNode = $wixProj.SelectSingleNode("//UsingTask[@TaskName='PatchStartGroovyBat']")
    if (-not $usingTaskNode) {
        throw "PatchStartGroovyBat UsingTask not found in $script:WixProjPath"
    }

    $script:TempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("groovy-wix-patch-test-" + [System.Guid]::NewGuid().ToString("N"))
    New-Item -Path $script:TempRoot -ItemType Directory -Force | Out-Null

    $script:HarnessProj = Join-Path $script:TempRoot "PatchHarness.proj"
    $harnessXml = @"
<Project>
  $($usingTaskNode.OuterXml)
  <Target Name="RunPatch">
    <PatchStartGroovyBat FilePath="`$(TargetBat)" />
  </Target>
</Project>
"@
    Set-Content -Path $script:HarnessProj -Value $harnessXml -Encoding UTF8

    function script:Invoke-PatchTask {
        param([string]$BatPath)
        $output = & $script:MSBuild $script:HarnessProj /nologo /t:RunPatch "/p:TargetBat=$BatPath" 2>&1
        if ($LASTEXITCODE -ne 0) {
            throw "MSBuild PatchStartGroovyBat failed (exit $LASTEXITCODE):`n$($output -join "`n")"
        }
    }
}

AfterAll {
    if ($script:TempRoot -and (Test-Path $script:TempRoot)) {
        Remove-Item -Path $script:TempRoot -Recurse -Force
    }
}

Describe "PatchStartGroovyBat MSBuild task" {
    It "rewrites STARTER_CLASSPATH and GROOVY_HOME echo vars inside the if-not-exist block" {
        $batPath = Join-Path $script:TempRoot "startGroovy.bat"
        $original = @"
@echo off
setlocal enabledelayedexpansion
set STARTER_CLASSPATH=%GROOVY_HOME%\lib\groovy.jar
echo Using %GROOVY_HOME% and %STARTER_CLASSPATH%
if not exist "%STARTER_CLASSPATH%" (
    echo ERROR: %STARTER_CLASSPATH% does not exist
    echo Check GROOVY_HOME: %GROOVY_HOME%
    exit /b 1
)
echo Done %GROOVY_HOME%
"@
        [System.IO.File]::WriteAllText($batPath, $original, [System.Text.UTF8Encoding]::new($false))

        Invoke-PatchTask -BatPath $batPath
        $patched = [System.IO.File]::ReadAllText($batPath)

        $patched | Should -Match 'echo ERROR: !STARTER_CLASSPATH! does not exist'
        $patched | Should -Match 'echo Check GROOVY_HOME: !GROOVY_HOME!'
        $patched | Should -Match 'echo Using %GROOVY_HOME% and %STARTER_CLASSPATH%'
        $patched | Should -Match 'echo Done %GROOVY_HOME%'

        $bytes = [System.IO.File]::ReadAllBytes($batPath)
        ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) | Should -BeFalse
    }

    It "is idempotent when run multiple times" {
        $batPath = Join-Path $script:TempRoot "idempotent.bat"
        $original = @"
if not exist "%STARTER_CLASSPATH%" (
    echo %STARTER_CLASSPATH%
    echo %GROOVY_HOME%
)
"@
        [System.IO.File]::WriteAllText($batPath, $original, [System.Text.UTF8Encoding]::new($false))

        Invoke-PatchTask -BatPath $batPath
        $afterFirst = [System.IO.File]::ReadAllText($batPath)

        Invoke-PatchTask -BatPath $batPath
        $afterSecond = [System.IO.File]::ReadAllText($batPath)

        $afterSecond | Should -Be $afterFirst
    }

    It "succeeds without error when the target file does not exist" {
        $missing = Join-Path $script:TempRoot "does-not-exist.bat"
        { Invoke-PatchTask -BatPath $missing } | Should -Not -Throw
        Test-Path $missing | Should -BeFalse
    }
}

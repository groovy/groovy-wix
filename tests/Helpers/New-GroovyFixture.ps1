param(
    [Parameter(Mandatory = $true)]
    [string]$TargetRoot,

    [string]$Version = "5.0.0"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$binaryRoot = Join-Path $TargetRoot "apache-groovy-binary"
$docsRoot = Join-Path $TargetRoot "apache-groovy-docs"

foreach ($dir in @($binaryRoot, $docsRoot)) {
    if (Test-Path $dir) {
        Remove-Item -Path $dir -Recurse -Force
    }
}

$binDir = Join-Path $binaryRoot "bin"
$libDir = Join-Path $binaryRoot "lib"
New-Item -Path $binDir, $libDir -ItemType Directory -Force | Out-Null

Set-Content -Path (Join-Path $libDir "groovy-starter.jar") -Value "fixture-jar" -Encoding Ascii

$startGroovyBat = @'
@echo off
setlocal enabledelayedexpansion
set "DIRNAME=%~dp0"
for %%i in ("%DIRNAME%..") do set "GROOVY_HOME=%%~fi"
set "STARTER_CLASSPATH=%GROOVY_HOME%\lib\groovy-starter.jar"
if not exist "%STARTER_CLASSPATH%" (
    echo ERROR: %STARTER_CLASSPATH% does not exist
    echo Check GROOVY_HOME: %GROOVY_HOME%
    exit /b 1
)
exit /b 0
'@
[System.IO.File]::WriteAllText((Join-Path $binDir "startGroovy.bat"), $startGroovyBat, [System.Text.UTF8Encoding]::new($false))

$groovyBat = @"
@echo off
call "%~dp0startGroovy.bat"
if errorlevel 1 exit /b %errorlevel%
echo Groovy Version: $Version
exit /b 0
"@
[System.IO.File]::WriteAllText((Join-Path $binDir "groovy.bat"), $groovyBat, [System.Text.UTF8Encoding]::new($false))

$groovyConsoleBat = @'
@echo off
call "%~dp0startGroovy.bat"
if errorlevel 1 exit /b %errorlevel%
exit /b 0
'@
[System.IO.File]::WriteAllText((Join-Path $binDir "groovyConsole.bat"), $groovyConsoleBat, [System.Text.UTF8Encoding]::new($false))

$groovyshBat = @'
@echo off
call "%~dp0startGroovy.bat"
if errorlevel 1 exit /b %errorlevel%
exit /b 0
'@
[System.IO.File]::WriteAllText((Join-Path $binDir "groovysh.bat"), $groovyshBat, [System.Text.UTF8Encoding]::new($false))

foreach ($docSection in @("api", "documentation", "gapi", "groovy-jdk")) {
    $sectionDir = Join-Path $docsRoot "html\$docSection"
    New-Item -Path $sectionDir -ItemType Directory -Force | Out-Null
    Set-Content -Path (Join-Path $sectionDir "index.html") -Value "<html><body>Groovy $Version $docSection</body></html>" -Encoding UTF8
}

Write-Output "Created Groovy fixture ($Version) at $TargetRoot"

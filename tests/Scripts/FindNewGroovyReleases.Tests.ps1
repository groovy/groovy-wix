BeforeAll {
    $script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
    $script:ScriptPath = Join-Path $script:RepoRoot 'scripts\Find-NewGroovyReleases.ps1'

    $script:SampleZipsHtml = @'
<a href="apache-groovy-binary-3.0.25.zip">apache-groovy-binary-3.0.25.zip</a>
<a href="apache-groovy-docs-3.0.25.zip">apache-groovy-docs-3.0.25.zip</a>
<a href="apache-groovy-binary-4.0.9.zip">apache-groovy-binary-4.0.9.zip</a>
<a href="apache-groovy-docs-4.0.9.zip">apache-groovy-docs-4.0.9.zip</a>
<a href="apache-groovy-binary-4.0.34.zip">apache-groovy-binary-4.0.34.zip</a>
<a href="apache-groovy-docs-4.0.34.zip">apache-groovy-docs-4.0.34.zip</a>
<a href="apache-groovy-binary-4.0.35.zip">apache-groovy-binary-4.0.35.zip</a>
<a href="apache-groovy-binary-5.0.8.zip">apache-groovy-binary-5.0.8.zip</a>
<a href="apache-groovy-docs-5.0.8.zip">apache-groovy-docs-5.0.8.zip</a>
<a href="apache-groovy-binary-5.1.4.zip">apache-groovy-binary-5.1.4.zip</a>
<a href="apache-groovy-docs-5.1.4.zip">apache-groovy-docs-5.1.4.zip</a>
<a href="apache-groovy-binary-5.1.5.zip">apache-groovy-binary-5.1.5.zip</a>
<a href="apache-groovy-docs-5.1.5.zip">apache-groovy-docs-5.1.5.zip</a>
<a href="apache-groovy-binary-6.0.0-alpha-1.zip">apache-groovy-binary-6.0.0-alpha-1.zip</a>
<a href="apache-groovy-docs-6.0.0-alpha-1.zip">apache-groovy-docs-6.0.0-alpha-1.zip</a>
<a href="apache-groovy-binary-6.0.0-beta-2.zip">apache-groovy-binary-6.0.0-beta-2.zip</a>
<a href="apache-groovy-docs-6.0.0-beta-2.zip">apache-groovy-docs-6.0.0-beta-2.zip</a>
<a href="apache-groovy-binary-6.0.0-RC-1.zip">apache-groovy-binary-6.0.0-RC-1.zip</a>
<a href="apache-groovy-docs-6.0.0-RC-1.zip">apache-groovy-docs-6.0.0-RC-1.zip</a>
<a href="apache-groovy-binary-6.0.0.zip">apache-groovy-binary-6.0.0.zip</a>
<a href="apache-groovy-docs-6.0.0.zip">apache-groovy-docs-6.0.0.zip</a>
<a href="apache-groovy-binary-6.0.2.zip">apache-groovy-binary-6.0.2.zip</a>
<a href="apache-groovy-docs-6.0.2.zip">apache-groovy-docs-6.0.2.zip</a>
<a href="apache-groovy-binary-7.0.0-alpha-1.zip">apache-groovy-binary-7.0.0-alpha-1.zip</a>
<a href="apache-groovy-docs-7.0.0-alpha-1.zip">apache-groovy-docs-7.0.0-alpha-1.zip</a>
<a href="apache-groovy-binary-7.0.0-RC-1.zip">apache-groovy-binary-7.0.0-RC-1.zip</a>
<a href="apache-groovy-docs-7.0.0-RC-1.zip">apache-groovy-docs-7.0.0-RC-1.zip</a>
'@

    $script:SampleInstallersHtml = @'
<a href="groovy-4.0.34/">groovy-4.0.34/</a>
<a href="groovy-5.1.4/">groovy-5.1.4/</a>
<a href="groovy-6.0.2/">groovy-6.0.2/</a>
<a href="groovy-7.0.0-alpha-1/">groovy-7.0.0-alpha-1/</a>
'@
}

Describe 'Find-NewGroovyReleases.ps1' {
    It 'selects only unreleased latest versions for tracks 4, 5.1, 6, and 7 using semantic ordering' {
        $results = @(& $script:ScriptPath -ZipsHtml $script:SampleZipsHtml -InstallersHtml $script:SampleInstallersHtml)

        $results.Count | Should -Be 2
        $results[0].track | Should -Be '5.1'
        $results[0].zip_version | Should -Be '5.1.5'
        $results[0].installer_version | Should -Be '5.1.5'
        $results[0].wix_version | Should -Be '5.1.5'

        $results[1].track | Should -Be '7'
        $results[1].zip_version | Should -Be '7.0.0-RC-1'
        $results[1].installer_version | Should -Be '7.0.0-rc-1'
        $results[1].wix_version | Should -Be '7.0.0'
    }

    It 'ignores versions missing a docs zip and ignores untracked lines like 3.0 and 5.0' {
        $results = @(& $script:ScriptPath -ZipsHtml $script:SampleZipsHtml -InstallersHtml '' -IncludeExisting)
        $versions = $results | ForEach-Object { $_.zip_version }

        $versions | Should -Be @('4.0.34', '5.1.5', '6.0.2', '7.0.0-RC-1')
    }

    It 'matches existing installers case-insensitively (e.g. RC zip vs rc installer folder)' {
        $installersWithRc = $script:SampleInstallersHtml + "`n" + '<a href="groovy-5.1.5/">groovy-5.1.5/</a>' + "`n" + '<a href="groovy-7.0.0-rc-1/">groovy-7.0.0-rc-1/</a>'
        $json = & $script:ScriptPath -ZipsHtml $script:SampleZipsHtml -InstallersHtml $installersWithRc -AsJson

        $json | Should -Be '[]'
    }

    It 'orders GA releases ahead of pre-releases (alpha < beta < rc < GA)' {
        $zips = @'
<a href="apache-groovy-binary-6.0.0-alpha-2.zip"></a>
<a href="apache-groovy-docs-6.0.0-alpha-2.zip"></a>
<a href="apache-groovy-binary-6.0.0-beta-1.zip"></a>
<a href="apache-groovy-docs-6.0.0-beta-1.zip"></a>
<a href="apache-groovy-binary-6.0.0-RC-3.zip"></a>
<a href="apache-groovy-docs-6.0.0-RC-3.zip"></a>
<a href="apache-groovy-binary-6.0.0.zip"></a>
<a href="apache-groovy-docs-6.0.0.zip"></a>
'@
        $results = @(& $script:ScriptPath -Tracks @('6.') -ZipsHtml $zips -InstallersHtml '')

        $results.Count | Should -Be 1
        $results[0].zip_version | Should -Be '6.0.0'
    }

    It 'resolves ManualVersion casing from available zips and emits a valid single-element JSON array' {
        $json = & $script:ScriptPath -ManualVersion '6.0.0-rc-1' -ZipsHtml $script:SampleZipsHtml -AsJson
        $json | Should -Match '^\[.*\]$'

        $parsed = @($json | ConvertFrom-Json)
        $parsed.Count | Should -Be 1
        $parsed[0].track | Should -Be 'manual'
        $parsed[0].zip_version | Should -Be '6.0.0-RC-1'
        $parsed[0].installer_version | Should -Be '6.0.0-rc-1'
        $parsed[0].wix_version | Should -Be '6.0.0'
    }

    It 'throws on invalid or unavailable ManualVersion' {
        { & $script:ScriptPath -ManualVersion 'not-a-version' -ZipsHtml $script:SampleZipsHtml } | Should -Throw '*Invalid Groovy version format*'
        { & $script:ScriptPath -ManualVersion '4.0.35' -ZipsHtml $script:SampleZipsHtml } | Should -Throw '*not found*'
    }
}

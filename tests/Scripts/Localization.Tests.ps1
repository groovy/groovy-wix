BeforeAll {
    $script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
    $script:WixProjPath = Join-Path $script:RepoRoot "groovy-wix\groovy-wix.wixproj"
    $script:LocalizationDir = Join-Path $script:RepoRoot "groovy-wix\Localization"

    [xml]$wixProj = Get-Content -Path $script:WixProjPath -Raw
    $culturesNode = $wixProj.SelectSingleNode("//Cultures")
    $script:ConfiguredCultures = ($culturesNode.InnerText -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })

    $script:WxlFiles = Get-ChildItem -Path $script:LocalizationDir -Filter "*.wxl" | Sort-Object Name

    [xml]$baseXml = Get-Content -Path (Join-Path $script:LocalizationDir "en-US.wxl") -Raw
    $script:BaseStrings = @{}
    foreach ($node in $baseXml.WixLocalization.String) {
        $script:BaseStrings[$node.Id] = $node.Value
    }
}

Describe "Localization (.wxl) consistency" {
    It "defines every culture from groovy-wix.wixproj as a .wxl file and has no orphan .wxl files" {
        $fileCultures = $script:WxlFiles | ForEach-Object { $_.BaseName } | Sort-Object
        $expectedCultures = $script:ConfiguredCultures | Sort-Object

        $fileCultures | Should -Be $expectedCultures
    }

    It "assigns a unique positive integer LCID to each culture" {
        $lcids = @()
        foreach ($file in $script:WxlFiles) {
            [xml]$doc = Get-Content -Path $file.FullName -Raw
            $langNode = $doc.WixLocalization.String | Where-Object { $_.Id -eq "Language" }
            $langNode | Should -Not -BeNullOrEmpty -Because "$($file.Name) must define a Language LCID"

            $parsed = 0
            [int]::TryParse($langNode.Value, [ref]$parsed) | Should -BeTrue -Because "$($file.Name) Language '$($langNode.Value)' must be an integer"
            $parsed | Should -BeGreaterThan 0
            $lcids += $parsed
        }

        ($lcids | Select-Object -Unique).Count | Should -Be $lcids.Count
    }

    It "matches filename, codepage, string keys, and placeholders for every .wxl file" {
        $baseIds = $script:BaseStrings.Keys | Sort-Object

        foreach ($file in $script:WxlFiles) {
            [xml]$doc = Get-Content -Path $file.FullName -Raw
            $doc.WixLocalization.Culture | Should -Be $file.BaseName -Because "$($file.Name) Culture attribute must match filename"
            $doc.WixLocalization.Codepage | Should -Not -BeNullOrEmpty -Because "$($file.Name) must declare a Codepage"

            $strings = @{}
            foreach ($node in $doc.WixLocalization.String) {
                $strings.ContainsKey($node.Id) | Should -BeFalse -Because "$($file.Name) must not have duplicate String Id '$($node.Id)'"
                $node.Value | Should -Not -BeNullOrEmpty -Because "$($file.Name) String '$($node.Id)' must not be empty"
                $strings[$node.Id] = $node.Value
            }

            ($strings.Keys | Sort-Object) | Should -Be $baseIds -Because "$($file.Name) must define the exact same String Ids as en-US.wxl"

            foreach ($id in $baseIds) {
                if ($script:BaseStrings[$id] -match '\[ProductName\]') {
                    $strings[$id] | Should -Match '\[ProductName\]' -Because "$($file.Name) String '$id' must preserve [ProductName]"
                }
            }
        }
    }
}

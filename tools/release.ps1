param(
    [string]$Version = '0.38.0',
    [switch]$Prebuilt
)
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot)

function Run {
    $what = $args[0]
    $rest = @($args | Select-Object -Skip 1)
    Write-Host "> $args"
    & $what @rest
    if ($LASTEXITCODE) { throw "$what failed ($LASTEXITCODE)" }
}

function Write-Sha256([string]$file) {
    $hash = (Get-FileHash $file -Algorithm SHA256).Hash.ToLower()
    $name = Split-Path $file -Leaf
    [IO.File]::WriteAllText("$((Resolve-Path $file).Path).sha256", "$hash *$name`n")
    Write-Host "$name  sha256 $hash"
}

$zip = "ViceHook-$Version-windows-x64.zip"

try {
    if ($Prebuilt) {
        if (-not (Test-Path build\Release\ViceHook.dll)) {
            throw "-Prebuilt: build\Release has no ViceHook.dll: build it first"
        }
    } else {
        Run cmake -S . -B build -G "Visual Studio 17 2022" -A x64 -DVICEHOOK_RELEASE=ON
        Run cmake --build build --config Release
    }

    # Stage main release files
    if (Test-Path stage) { Remove-Item stage -Recurse -Force }
    Run cmake --install build --config Release --prefix stage

    # Register this custom build's hashes in stage/install.ps1 so the bundled installer trusts them
    if (Test-Path tools/add-official.ps1) {
        $vhHash = (Get-FileHash "stage\bin\ViceHook.dll" -Algorithm SHA256).Hash.ToLower()
        $vmHash = (Get-FileHash "stage\bin\ViceMenu.asi" -Algorithm SHA256).Hash.ToLower()
        & tools/add-official.ps1 stage/install.ps1 $Version $vhHash $vmHash
    }

    Compress-Archive -Path stage\* -DestinationPath $zip -Force
    Write-Sha256 $zip

    # Package loader zip (xinput1_4.dll, proxy DLLs, and Kelvaroq adapter)
    $loaderFiles = 'build\loader\Release\xinput1_4.dll', 'loader\LOADER.md'
    $loaderHave = @($loaderFiles | Where-Object { Test-Path $_ })
    if ($loaderHave.Count -eq $loaderFiles.Count) {
        $loaderZip = "ViceHook-loader-$Version-x64.zip"
        $lStage = 'build\loader-stage'
        if (Test-Path $lStage) { Remove-Item $lStage -Recurse -Force }
        New-Item -ItemType Directory -Force "$lStage\other-names" | Out-Null
        Copy-Item $loaderFiles $lStage
        Copy-Item (Get-ChildItem build\loader\Release\*.dll | Where-Object Name -ne 'xinput1_4.dll').FullName "$lStage\other-names"
        if (Test-Path build\Release\ViceHookKelvaroq.dll) {
            New-Item -ItemType Directory -Force "$lStage\kelvaroq" | Out-Null
            Copy-Item build\Release\ViceHookKelvaroq.dll "$lStage\kelvaroq"
        }
        Compress-Archive -Path "$lStage\*" -DestinationPath $loaderZip -Force
        Write-Sha256 $loaderZip
    }

    # Package conformance plugin zip
    if (Test-Path build\Release\ViceHookConformance.asi) {
        $confZip = "ViceHook-conformance-$Version-x64.zip"
        Compress-Archive -Path build\Release\ViceHookConformance.asi, sdk\conformance\README.md -DestinationPath $confZip -Force
        Write-Sha256 $confZip
    }

    # Package .NET plugin zip
    if (Test-Path build\Release\ViceHook.NET.asi) {
        $netZip = "ViceHook-dotnet-$Version-x64.zip"
        $nStage = 'build\dotnet-stage'
        if (Test-Path $nStage) { Remove-Item $nStage -Recurse -Force }
        New-Item -ItemType Directory -Force "$nStage\dotnet\scripts", "$nStage\examples" | Out-Null
        Copy-Item build\Release\ViceHook.NET.asi, docs\csharp.md $nStage
        Copy-Item build\Release\dotnet\* "$nStage\dotnet" -Exclude *.pdb
        Copy-Item examples\csharp\*.cs "$nStage\examples"
        Compress-Archive -Path "$nStage\*" -DestinationPath $netZip -Force
        Write-Sha256 $netZip
    }
} finally {
    Write-Host '> cmake -S . -B build -DVICEHOOK_RELEASE=OFF'
    try { cmake -S . -B build -DVICEHOOK_RELEASE=OFF | Out-Null } catch { }
}

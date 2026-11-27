# Windows release in three steps, so code signing (SignPath) can happen between them.
# Used by .github/workflows/release.yml; pwsh scripts\package-windows.ps1 stays the local,
# unsigned one-step build.
#
#   Prepare   cargo build --release; writes forgeterm.exe (to sign) into -OutDir
#             (default out\unsigned-binaries).
#   Bundle    takes the (signed) forgeterm.exe from -BinariesDir and builds from exactly that file
#             the portable zip (into -PackagesDir, default out\packages) and the NSIS installer
#             (into -OutDir, default out\unsigned-installers).
#   Finalize  collects the zip and the (signed) installer from -InstallersDir into -OutDir
#             (default out\release), each with a .sha256 file (LF, `sha256sum -c` compatible).
#
# -RequireSignature makes Bundle and Finalize fail unless forgeterm.exe / the installer carry a
# valid Authenticode signature (used in CI when SignPath is configured).
param(
    [Parameter(Mandatory)][ValidateSet('Prepare', 'Bundle', 'Finalize')][string]$Step,
    [string]$OutDir,
    [string]$BinariesDir = 'out/signed-binaries',
    [string]$PackagesDir = 'out/packages',
    [string]$InstallersDir = 'out/signed-installers',
    [string]$Makensis,
    [switch]$RequireSignature
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

$version = (Select-String -Path Cargo.toml -Pattern '^version\s*=\s*"([^"]+)"' |
    Select-Object -First 1).Matches[0].Groups[1].Value
$name = "ForgeTerm-$version-windows-x64"

function New-CleanDir([string]$Path) {
    Remove-Item -Recurse -Force $Path -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force $Path | Out-Null
}

function Assert-Metadata([string]$Path) {
    $vi = (Get-Item $Path).VersionInfo
    if ($vi.ProductName -ne 'ForgeTerm' -or $vi.ProductVersion -ne $version) {
        throw "$Path has ProductName '$($vi.ProductName)' / ProductVersion '$($vi.ProductVersion)'; expected ForgeTerm / $version"
    }
}

function Assert-Signed([string]$Path) {
    if (-not $RequireSignature) { return }
    $sig = Get-AuthenticodeSignature $Path
    if ($sig.Status -ne 'Valid') { throw "$Path is not validly signed: $($sig.Status) $($sig.StatusMessage)" }
    Write-Host "signed: $(Split-Path -Leaf $Path) - $($sig.SignerCertificate.Subject)"
}

function Write-Sha256([string]$Path) {
    $hash = (Get-FileHash -Algorithm SHA256 $Path).Hash.ToLower()
    # LF line ending, so `sha256sum -c` works on Linux and macOS too.
    Set-Content -Path "$Path.sha256" -Value "$hash  $(Split-Path -Leaf $Path)`n" -NoNewline -Encoding ascii
}

switch ($Step) {
    'Prepare' {
        if (-not $OutDir) { $OutDir = 'out/unsigned-binaries' }
        cargo build --locked --release -p forgeterm-app
        if ($LASTEXITCODE -ne 0) { throw 'cargo build failed' }
        New-CleanDir $OutDir
        Copy-Item target/release/forgeterm.exe $OutDir
        Assert-Metadata "$OutDir/forgeterm.exe"
        Get-ChildItem $OutDir | Format-Table Name, Length
    }
    'Bundle' {
        if (-not $OutDir) { $OutDir = 'out/unsigned-installers' }
        $exe = "$BinariesDir/forgeterm.exe"
        if (-not (Test-Path $exe)) { throw "missing $exe" }
        Assert-Metadata $exe
        Assert-Signed $exe
        New-CleanDir $OutDir
        New-CleanDir $PackagesDir
        $stage = Join-Path ([IO.Path]::GetTempPath()) "forgeterm-stage-$PID/$name"
        New-CleanDir $stage
        Copy-Item $exe $stage
        Copy-Item README.md, LICENSE-MIT, LICENSE-APACHE $stage
        Copy-Item assets/fonts/JetBrainsMono-OFL.txt (Join-Path $stage 'JetBrainsMono-OFL.txt')
        # Every crate compiled into forgeterm.exe (normal dependencies), with its license.
        $crates = cargo tree --locked -p forgeterm-app -e normal --prefix none --format "{p}|{l}" |
            Where-Object { $_ -and $_ -notmatch '^forgeterm' } |
            ForEach-Object { ($_ -replace ' \(\*\)$', '').Trim() } |
            Sort-Object -Unique
        $lines = @(
            "ForgeTerm $version - Created by Erik van de Blaak",
            '',
            'Third-party components compiled into forgeterm.exe (name version | license).',
            'Their source code is available unmodified on https://crates.io.',
            'Terminal font: JetBrains Mono, SIL Open Font License 1.1 (JetBrainsMono-OFL.txt).',
            ''
        ) + ($crates | ForEach-Object { $_ -replace '\|', '  |  ' })
        Set-Content -Path (Join-Path $stage 'THIRD-PARTY.txt') -Value $lines -Encoding utf8
        Compress-Archive -Path "$stage/*" -DestinationPath (Join-Path $PackagesDir "$name.zip")

        $makensis = @($Makensis, $env:MAKENSIS, (Get-Command makensis -ErrorAction SilentlyContinue).Source,
            "${env:ProgramFiles(x86)}\NSIS\makensis.exe", "$env:ProgramFiles\NSIS\makensis.exe") |
            Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
        if (-not $makensis) { throw 'NSIS 3 (makensis) not found' }
        $ico = Get-ChildItem target/release/build/forgeterm-app-*/out/forgeterm.ico |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if (-not $ico) { throw 'forgeterm.ico not found under target/release/build (run Prepare first)' }
        $sidebar = Join-Path ([IO.Path]::GetTempPath()) "forgeterm-sidebar-$PID.bmp"
        & (Join-Path $PSScriptRoot 'installer-art.ps1') -Out $sidebar
        $setup = Join-Path (Resolve-Path $OutDir) "ForgeTerm-$version-setup-x64.exe"
        & $makensis /V2 /INPUTCHARSET UTF8 "/DVERSION=$version" "/DSTAGE=$stage" "/DICON=$($ico.FullName)" `
            "/DSIDEBAR=$sidebar" "/DOUTFILE=$setup" packaging/windows/forgeterm.nsi
        if ($LASTEXITCODE -ne 0) { throw 'makensis failed' }
        Remove-Item -Recurse -Force (Split-Path -Parent $stage), $sidebar -ErrorAction SilentlyContinue
        Get-ChildItem $OutDir, $PackagesDir | Format-Table Name, Length
    }
    'Finalize' {
        if (-not $OutDir) { $OutDir = 'out/release' }
        New-CleanDir $OutDir
        $setup = @(Get-ChildItem "$InstallersDir/*-setup-x64.exe")
        $zip = @(Get-ChildItem "$PackagesDir/*.zip")
        if ($setup.Count -ne 1 -or $zip.Count -ne 1) { throw "expected one setup.exe in $InstallersDir and one zip in $PackagesDir" }
        Assert-Metadata $setup[0].FullName
        Assert-Signed $setup[0].FullName
        foreach ($f in $setup[0], $zip[0]) {
            Copy-Item $f.FullName $OutDir
            Write-Sha256 (Join-Path $OutDir $f.Name)
        }
        Get-ChildItem $OutDir | Format-Table Name, Length
        if (-not $RequireSignature) { Write-Warning 'Release files are NOT code-signed (SignPath not configured).' }
    }
}

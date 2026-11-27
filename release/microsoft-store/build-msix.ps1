# Build the Microsoft Store package: package\ODM-<version>-x64.msix
#
#   powershell -ExecutionPolicy Bypass -File release\microsoft-store\build-msix.ps1
#
# The package is left unsigned on purpose: Partner Center signs it.
# -SkipExe reuses the last PyInstaller output (after editing identity.json).
param([switch]$SkipExe)

$ErrorActionPreference = 'Stop'

$here = $PSScriptRoot
$root = (Resolve-Path (Join-Path $here '..\..')).Path
$work = Join-Path $root 'build\msstore'
$dist = Join-Path $work 'dist'
$layout = Join-Path $work 'layout'
$pristage = Join-Path $work 'pri'

function Assert-LastExit([string]$what) {
    if ($LASTEXITCODE -ne 0) { throw "$what failed (exit code $LASTEXITCODE)" }
}

function Find-SdkTool([string]$name) {
    $bin = "${env:ProgramFiles(x86)}\Windows Kits\10\bin"
    $found = Get-ChildItem "$bin\10.*\x64\$name" -ErrorAction SilentlyContinue |
        Sort-Object { [version]$_.Directory.Parent.Name } -Descending |
        Select-Object -First 1
    if (-not $found) { throw "$name not found. Install the Windows 10/11 SDK." }
    return $found.FullName
}

$makeappx = Find-SdkTool 'makeappx.exe'
$makepri = Find-SdkTool 'makepri.exe'

# Version comes from the app itself. The Store requires the fourth part to be 0.
$init = Get-Content (Join-Path $root 'odm\__init__.py') -Raw
if ($init -notmatch '__version__\s*=\s*"(\d+\.\d+\.\d+)"') { throw 'No version in odm\__init__.py' }
$short = $Matches[1]
$version = "$short.0"

$identity = Get-Content (Join-Path $here 'identity.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$placeholder = @($identity.Name, $identity.Publisher, $identity.PublisherDisplayName) -match 'REPLACE'

if (-not $SkipExe) {
    Write-Host '== 1/3  PyInstaller =='
    Push-Location $root
    try {
        python -m PyInstaller --clean --noconfirm --log-level WARN `
            --distpath $dist --workpath (Join-Path $work 'pyi') `
            (Join-Path $here 'tools\odm_store.spec')
        Assert-LastExit 'PyInstaller'
    } finally { Pop-Location }
}
if (-not (Test-Path (Join-Path $dist 'ODM\ODM.exe'))) { throw 'ODM.exe was not built. Run without -SkipExe.' }

Write-Host '== 2/3  Package layout =='
foreach ($dir in @($layout, $pristage)) {
    if (Test-Path $dir) { Remove-Item $dir -Recurse -Force }
    New-Item -ItemType Directory -Force $dir | Out-Null
}
Copy-Item (Join-Path $dist 'ODM\*') $layout -Recurse
Copy-Item (Join-Path $here 'assets') (Join-Path $layout 'Assets') -Recurse

$manifest = Get-Content (Join-Path $here 'tools\AppxManifest.template.xml') -Raw -Encoding UTF8
$values = @{
    Name = $identity.Name; Publisher = $identity.Publisher
    PublisherDisplayName = $identity.PublisherDisplayName
    DisplayName = $identity.DisplayName; Version = $version
}
foreach ($key in $values.Keys) {
    $manifest = $manifest.Replace("{{$key}}", [Security.SecurityElement]::Escape($values[$key]))
}
$utf8 = New-Object Text.UTF8Encoding($false)
[IO.File]::WriteAllText((Join-Path $layout 'AppxManifest.xml'), $manifest, $utf8)

# resources.pri tells Windows which icon size to use. Index only the assets and
# the manifest, not the thousands of Python files in the layout.
Copy-Item (Join-Path $here 'assets') (Join-Path $pristage 'Assets') -Recurse
Copy-Item (Join-Path $layout 'AppxManifest.xml') $pristage
$priconfig = Join-Path $work 'priconfig.xml'
& $makepri createconfig /cf $priconfig /dq en-US /o | Out-Null
Assert-LastExit 'makepri createconfig'
# The default config splits scales into separate resource packages; keep one.
[xml]$config = Get-Content $priconfig
$packaging = $config.resources.SelectSingleNode('packaging')
if ($packaging) { $config.resources.RemoveChild($packaging) | Out-Null; $config.Save($priconfig) }
& $makepri new /pr $pristage /cf $priconfig /mn (Join-Path $pristage 'AppxManifest.xml') `
    /of (Join-Path $layout 'resources.pri') /o | Out-Null
Assert-LastExit 'makepri new'

Write-Host '== 3/3  makeappx =='
$package = Join-Path $here "package\ODM-$short-x64.msix"
New-Item -ItemType Directory -Force (Split-Path $package) | Out-Null
$log = & $makeappx pack /d $layout /p $package /o
if ($LASTEXITCODE -ne 0) { $log | Select-Object -Last 20; Assert-LastExit 'makeappx' }

$size = [math]::Round((Get-Item $package).Length / 1MB, 1)
Write-Host "Built $package ($size MB, version $version)"
if ($placeholder) {
    Write-Warning 'identity.json still has REPLACE values. Partner Center will REJECT this package.'
    Write-Warning 'Fill them in from Product management > Product Identity, then run with -SkipExe.'
}

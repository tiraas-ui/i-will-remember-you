param([string]$OutputDirectory)

$ErrorActionPreference = 'Stop'
$source = [IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
if (!$OutputDirectory) { $OutputDirectory = Join-Path $source 'dist' }
$output = [IO.Path]::GetFullPath($OutputDirectory)
$toc = Get-Content -LiteralPath (Join-Path $source 'IWillRememberYou.toc')
$version = (($toc | Where-Object { $_ -match '^## Version: ' }) -replace '^## Version: ', '').Trim()
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw 'Invalid addon version.' }
$luaFiles = @($toc | Where-Object { $_.Trim() -and $_ -notmatch '^\s*#' } | ForEach-Object { $_.Trim() })
foreach ($relative in $luaFiles) {
    if ($relative -notmatch '^[A-Za-z0-9_]+\.lua$') { throw "Unsupported TOC entry: $relative" }
}
$manifest = @('IWillRememberYou.toc') + $luaFiles + @('Media/Header.tga', 'Media/Seal.tga', 'Media/CryingBear.tga', 'README.md')
if (@($manifest | Sort-Object -Unique).Count -ne $manifest.Count) { throw 'Duplicate runtime manifest entry.' }
foreach ($relative in $manifest) {
    if (!(Test-Path -LiteralPath (Join-Path $source $relative) -PathType Leaf)) { throw "Missing release file: $relative" }
}
New-Item -ItemType Directory -Path $output -Force | Out-Null
$zipPath = Join-Path $output "IWillRememberYou-$version.zip"
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$file = [IO.File]::Open($zipPath, [IO.FileMode]::Create, [IO.FileAccess]::ReadWrite)
try {
    $archive = New-Object IO.Compression.ZipArchive($file, [IO.Compression.ZipArchiveMode]::Create, $true)
    try {
        foreach ($relative in $manifest) {
            [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, (Join-Path $source $relative),
                ('IWillRememberYou/' + $relative), [IO.Compression.CompressionLevel]::Optimal) | Out-Null
        }
    } finally { $archive.Dispose() }
} finally { $file.Dispose() }

$archive = [IO.Compression.ZipFile]::OpenRead($zipPath)
try {
    if ($archive.Entries.Count -ne $manifest.Count) { throw 'Unexpected release file count.' }
    foreach ($relative in $manifest) {
        $entry = $archive.GetEntry('IWillRememberYou/' + $relative)
        if (!$entry) { throw "Missing archive entry: $relative" }
        $stream = $entry.Open()
        $sha = [Security.Cryptography.SHA256]::Create()
        try { $actual = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '') }
        finally { $sha.Dispose(); $stream.Dispose() }
        if ($actual -ne (Get-FileHash -LiteralPath (Join-Path $source $relative) -Algorithm SHA256).Hash) {
            throw "Archive content mismatch: $relative"
        }
    }
} finally { $archive.Dispose() }
Write-Output "Verified $($manifest.Count) files for version $version."
[PSCustomObject]@{
    Path = $zipPath
    Bytes = (Get-Item -LiteralPath $zipPath).Length
    SHA256 = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash
} | Format-List

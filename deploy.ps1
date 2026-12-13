param([switch]$ValidateOnly, [switch]$Preview, [string]$AdoptInstalledFingerprint)

$ErrorActionPreference = 'Stop'

function Get-BytesHash([byte[]]$Bytes) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace('-', '').ToLowerInvariant() }
    finally { $sha.Dispose() }
}

function Assert-RelativePath([string]$Name) {
    if (-not $Name -or $Name -match '[\\:\x00-\x1f<>|"?*]' -or $Name -match '(^|/)(\.{0,2})(/|$)' -or
        $Name -match '(^|/)[^/]*[ .](/|$)' -or $Name -match '(?i)(^|/)(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|/|$)') {
        throw "Unsafe relative path: $Name"
    }
}

function Assert-RealDirectoryChain([string]$Path) {
    $dir = [IO.Path]::GetFullPath($Path)
    while ($dir) {
        $entry = Get-Item -LiteralPath $dir -Force
        if (-not $entry.PSIsContainer -or ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Not a real directory: $dir"
        }
        $parent = [IO.Directory]::GetParent($dir)
        if ($null -eq $parent) { break }
        $dir = $parent.FullName
    }
}

function Get-TreeSnapshot([string]$Root) {
    Assert-RealDirectoryChain $Root
    $base = [IO.Path]::GetFullPath($Root).TrimEnd([char[]]@('/', '\'))
    $files = [Collections.Generic.Dictionary[string, object]]::new([StringComparer]::OrdinalIgnoreCase)
    $names = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $pending = [Collections.Generic.Stack[string]]::new()
    $pending.Push($base)
    while ($pending.Count) {
        foreach ($entry in @(Get-ChildItem -LiteralPath $pending.Pop() -Force)) {
            $name = $entry.FullName.Substring($base.Length + 1).Replace('\', '/')
            Assert-RelativePath $name
            if (-not $names.Add($name)) { throw "Case-colliding path: $name" }
            if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Linked path: $name" }
            if ($entry.PSIsContainer) { $pending.Push($entry.FullName); continue }
            $bytes = [IO.File]::ReadAllBytes($entry.FullName)
            $files.Add($name, @{ Bytes = $bytes; Hash = (Get-BytesHash $bytes); Attributes = $entry.Attributes; Time = $entry.LastWriteTimeUtc })
        }
    }
    return ,$files
}

function Get-ManifestBytes($Tree) {
    $names = [string[]]@($Tree.Keys)
    [Array]::Sort($names, [StringComparer]::Ordinal)
    $text = [Text.StringBuilder]::new()
    foreach ($name in $names) { [void]$text.Append($Tree[$name].Hash).Append('  ').Append($name).Append("`n") }
    return ,([Text.UTF8Encoding]::new($false).GetBytes($text.ToString()))
}

function Read-BaselineManifest([string]$Path) {
    $entry = Get-Item -LiteralPath $Path -Force
    if ($entry.PSIsContainer -or ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "Unsafe manifest: $Path" }
    $bytes = [IO.File]::ReadAllBytes($Path)
    $text = [Text.UTF8Encoding]::new($false, $true).GetString($bytes)
    $result = [Collections.Generic.Dictionary[string, object]]::new([StringComparer]::OrdinalIgnoreCase)
    if (-not $text -or -not $text.EndsWith("`n")) { throw "Malformed manifest: $Path" }
    foreach ($line in $text.Substring(0, $text.Length - 1).Split("`n")) {
        if ($line -cnotmatch '^([0-9a-f]{64})  (.+)$') { throw "Malformed manifest line: $line" }
        $hash = $Matches[1]; $name = $Matches[2]
        Assert-RelativePath $name
        if ($result.ContainsKey($name)) { throw "Duplicate manifest path: $name" }
        $result.Add($name, @{ Hash = $hash })
    }
    if ((Get-BytesHash (Get-ManifestBytes $result)) -ne (Get-BytesHash $bytes)) { throw "Noncanonical manifest: $Path" }
    return ,$result
}

function Assert-TreeMatches($Tree, $Expected) {
    $bad = [Collections.Generic.List[string]]::new()
    foreach ($name in $Expected.Keys) {
        if (-not $Tree.ContainsKey($name) -or $Tree[$name].Hash -cne $Expected[$name].Hash -or
            -not (@($Tree.Keys) -ccontains $name)) { $bad.Add($name) }
    }
    foreach ($name in $Tree.Keys) { if (-not $Expected.ContainsKey($name)) { $bad.Add($name) } }
    if ($bad.Count) { throw "Installed tree drift: $($bad -join ', ')" }
}

function Get-ModelusVersion($Tree) {
    $info = 'common/mod.info'; $screen = 'common/media/lua/client/ModelusMainScreen.lua'
    if (-not $Tree.ContainsKey($info) -or -not $Tree.ContainsKey($screen)) { throw 'Missing version files' }
    $encoding = [Text.UTF8Encoding]::new($false, $true)
    $infoText = $encoding.GetString($Tree[$info].Bytes)
    $screenText = $encoding.GetString($Tree[$screen].Bytes)
    $declarations = [regex]::Matches($infoText, '(?m)^modversion=.*\r?$')
    if ($declarations.Count -ne 1 -or $declarations[0].Value.TrimEnd("`r") -cnotmatch '^modversion=(\d+\.\d+\.\d+)$') { throw 'Invalid modversion declaration' }
    $version = $Matches[1]
    $display = [regex]::Matches($screenText, '(?m)^\s*local\s+versionText\b[^\r\n]*')
    if ($display.Count -ne 1 -or $display[0].Value.Trim() -cnotmatch '^local\s+versionText\s*=\s*"(\d+\.\d+\.\d+)"$' -or $Matches[1] -cne $version) {
        throw 'versionText does not match modversion'
    }
    return $version
}

function Assert-LuaPayload($Tree) {
    $version = Get-ModelusVersion $Tree
    $luaCount = 0
    foreach ($name in $Tree.Keys) {
        if ($name -match '(?i)\.(jar|class)$') { throw "Compiled artifact: $name" }
        if ($name -match '(?i)^common/media/lua/.+\.lua$') {
            $luaCount++
            if ([Text.Encoding]::UTF8.GetString($Tree[$name].Bytes) -match '(?i)luajava|bindClass|ModelusBridge|com\.modelus|gradlew|gradle') {
                throw "Java/Gradle integration in $name"
            }
        }
    }
    if (-not $luaCount) { throw 'No Lua content' }
    return $version
}

function Write-DeploymentFile([string]$Path, [byte[]]$Bytes, $ExpectedHash, [scriptblock]$BeforeWrite) {
    if ($null -eq $ExpectedHash) {
        $stream = [IO.File]::Open($Path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
    } else {
        $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
    }
    try {
        if ($null -ne $ExpectedHash) {
            $current = [byte[]]::new([int]$stream.Length)
            $offset = 0
            while ($offset -lt $current.Length) {
                $n = $stream.Read($current, $offset, $current.Length - $offset)
                if (-not $n) { throw "Cannot read $Path" }
                $offset += $n
            }
            if ((Get-BytesHash $current) -cne $ExpectedHash) { throw "Changed during deployment: $Path" }
        }
        & $BeforeWrite
        $stream.Position = 0
        $stream.Write($Bytes, 0, $Bytes.Length)
        $stream.SetLength($Bytes.Length)
    } finally { $stream.Dispose() }
}

$adoptionProvided = $PSBoundParameters.ContainsKey('AdoptInstalledFingerprint')
if ($args.Count -or ($ValidateOnly -and ($Preview -or $adoptionProvided)) -or ($Preview -and $adoptionProvided) -or
    ($adoptionProvided -and $AdoptInstalledFingerprint -cnotmatch '^[0-9a-f]{64}$')) { throw 'Invalid or incompatible arguments' }
$sourceDir = Join-Path $PSScriptRoot 'mods/modelus'
$source = Get-TreeSnapshot $sourceDir
$version = Assert-LuaPayload $source
if ($ValidateOnly) { Write-Host "Validated modversion $version"; return }
if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { throw 'Preview and deployment require Windows-native PowerShell' }
if (-not $env:USERPROFILE -or -not [IO.Path]::IsPathRooted($env:USERPROFILE)) { throw 'USERPROFILE must be rooted' }
$base = Join-Path $env:USERPROFILE 'Zomboid/mods'
Assert-RealDirectoryChain $base
$target = Join-Path $base 'modelus'
$state = Join-Path $base '.modelus-deploy-manifest'
$targetExists = Test-Path -LiteralPath $target
$stateExists = Test-Path -LiteralPath $state
if ($stateExists -and -not $targetExists) { throw "Manifest exists without target: $state" }
$empty = [Collections.Generic.Dictionary[string, object]]::new([StringComparer]::OrdinalIgnoreCase)
$original = if ($targetExists) { Get-TreeSnapshot $target } else { $empty }
$stateBytes = $null
if ($stateExists) {
    $baseline = Read-BaselineManifest $state
    $stateBytes = [IO.File]::ReadAllBytes($state)
    Assert-TreeMatches $original $baseline
    if ($AdoptInstalledFingerprint) { throw 'Adoption cannot override a managed installation' }
} elseif ($targetExists) {
    $fingerprint = Get-BytesHash (Get-ManifestBytes $original)
    Write-Host "Unmanaged installed fingerprint: $fingerprint"
    if (-not $Preview -and $AdoptInstalledFingerprint -cne $fingerprint) { throw 'Pass the approved installed fingerprint with -AdoptInstalledFingerprint' }
} elseif ($AdoptInstalledFingerprint) { throw 'Adoption requires an unmanaged installation' }
$adds = [Collections.Generic.List[string]]::new()
$updates = [Collections.Generic.List[string]]::new()
$deletes = [Collections.Generic.List[string]]::new()
foreach ($name in $source.Keys) {
    if (-not $original.ContainsKey($name)) { $adds.Add($name) }
    elseif (-not (@($original.Keys) -ccontains $name)) { throw "Path casing differs: $name" }
    elseif ($original[$name].Hash -cne $source[$name].Hash) { $updates.Add($name) }
}
foreach ($name in $original.Keys) { if (-not $source.ContainsKey($name)) { $deletes.Add($name) } }
foreach ($list in @($adds, $updates, $deletes)) { $list.Sort([StringComparer]::Ordinal) }
Write-Host "Source modversion: $version`nDestination: $target"
foreach ($name in $adds) { Write-Host "ADD $name" }
foreach ($name in $updates) { Write-Host "UPDATE $name" }
foreach ($name in $deletes) { Write-Host "DELETE $name" }
if ($Preview) { return }
if ($stateExists -and -not ($adds.Count + $updates.Count + $deletes.Count)) { Write-Host 'No changes'; return }

# Check all existing changed files and state before any mutation.
foreach ($name in $adds) {
    $path = Join-Path $target $name
    if (Test-Path -LiteralPath $path) { throw "Addition conflicts with existing path: $name" }
    $parent = Split-Path $path -Parent
    while (-not (Test-Path -LiteralPath $parent)) { $parent = Split-Path $parent -Parent }
    Assert-RealDirectoryChain $parent
}
foreach ($name in @($updates) + @($deletes)) {
    $path = Join-Path $target $name
    Assert-RealDirectoryChain (Split-Path $path -Parent)
    $s = [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
    $s.Dispose()
}
if ($stateExists) {
    $s = [IO.File]::Open($state, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
    $s.Dispose()
}
if ((Test-Path -LiteralPath $target) -ne $targetExists -or (Test-Path -LiteralPath $state) -ne $stateExists) { throw 'Target or state changed during preflight' }
if ($targetExists) { Assert-TreeMatches (Get-TreeSnapshot $target) $original }
if ($stateExists -and (Get-BytesHash ([IO.File]::ReadAllBytes($state))) -cne (Get-BytesHash $stateBytes)) { throw 'State changed during preflight' }

$changed = [Collections.Generic.List[string]]::new()
$createdDirs = [Collections.Generic.List[string]]::new()
$stateTouched = $false
try {
    foreach ($name in @($adds) + @($updates)) {
        $path = Join-Path $target $name
        $parent = Split-Path $path -Parent
        $missing = [Collections.Generic.Stack[string]]::new()
        while (-not (Test-Path -LiteralPath $parent)) { $missing.Push($parent); $parent = Split-Path $parent -Parent }
        Assert-RealDirectoryChain $parent
        while ($missing.Count) {
            $dir = $missing.Pop()
            [IO.Directory]::CreateDirectory($dir) | Out-Null
            $createdDirs.Add($dir)
        }
        Assert-RealDirectoryChain (Split-Path $path -Parent)
        $expected = if ($original.ContainsKey($name)) { $original[$name].Hash } else { $null }
        Write-DeploymentFile $path $source[$name].Bytes $expected { $changed.Add($name) }
    }
    foreach ($name in $deletes) {
        $path = Join-Path $target $name
        Assert-RealDirectoryChain (Split-Path $path -Parent)
        if ((Get-BytesHash ([IO.File]::ReadAllBytes($path))) -cne $original[$name].Hash) { throw "Changed during deployment: $name" }
        $changed.Add($name)
        [IO.File]::Delete($path)
    }
    $installed = Get-TreeSnapshot $target
    Assert-TreeMatches $installed $source
    if ((Assert-LuaPayload $installed) -cne $version) { throw 'Installed version mismatch' }
    $newState = Get-ManifestBytes $source
    $expectedState = if ($stateExists) { Get-BytesHash $stateBytes } else { $null }
    Write-DeploymentFile $state $newState $expectedState { $script:stateTouched = $true }
    $verified = Read-BaselineManifest $state
    Assert-TreeMatches $installed $verified
} catch {
    $failure = $_
    $errors = [Collections.Generic.List[string]]::new()
    if ($stateTouched) {
        try {
            if ($stateExists) { [IO.File]::WriteAllBytes($state, $stateBytes) }
            elseif (Test-Path -LiteralPath $state) { [IO.File]::Delete($state) }
        } catch { $errors.Add("State: $_") }
    }
    for ($i = $changed.Count - 1; $i -ge 0; $i--) {
        $name = $changed[$i]; $path = Join-Path $target $name
        try {
            Assert-RealDirectoryChain (Split-Path $path -Parent)
            if ($original.ContainsKey($name)) {
                [IO.File]::WriteAllBytes($path, $original[$name].Bytes)
                [IO.File]::SetLastWriteTimeUtc($path, $original[$name].Time)
                [IO.File]::SetAttributes($path, $original[$name].Attributes)
            } elseif (Test-Path -LiteralPath $path) { [IO.File]::Delete($path) }
        } catch { $errors.Add("${name}: $_") }
    }
    for ($i = $createdDirs.Count - 1; $i -ge 0; $i--) {
        try { [IO.Directory]::Delete($createdDirs[$i], $false) } catch { $errors.Add("$($createdDirs[$i]): $_") }
    }
    try {
        if ($targetExists) { Assert-TreeMatches (Get-TreeSnapshot $target) $original }
        elseif (Test-Path -LiteralPath $target) { throw 'Created target still exists' }
        if ($stateExists) {
            if ((Get-BytesHash ([IO.File]::ReadAllBytes($state))) -cne (Get-BytesHash $stateBytes)) { throw 'State mismatch' }
        } elseif (Test-Path -LiteralPath $state) { throw 'Created state still exists' }
    } catch { $errors.Add("Reversal verification: $_") }
    if ($errors.Count) { throw "Deployment failed: $failure. Reversal failed; inspect before use: $($errors -join '; ')" }
    throw "Deployment failed; in-memory reversal verified: $failure"
}
Write-Host "Installed modversion $version at $target; added $($adds.Count), updated $($updates.Count), deleted $($deletes.Count)."

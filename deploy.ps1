param([switch]$ValidateOnly, [string]$BaselineManifest)

$ErrorActionPreference = "Stop"

function Get-ModelusVersion([string]$ModRoot) {
    $modInfoPath = Join-Path $ModRoot "common/mod.info"
    $mainScreenPath = Join-Path $ModRoot "common/media/lua/client/ModelusMainScreen.lua"
    if (-not (Test-Path -LiteralPath $modInfoPath -PathType Leaf) -or
        -not (Test-Path -LiteralPath $mainScreenPath -PathType Leaf)) {
        throw "El paquete debe contener common/mod.info y ModelusMainScreen.lua."
    }
    $versionLines = @(Select-String -Path $modInfoPath -Pattern '^modversion=(\d+\.\d+\.\d+)$')
    if ($versionLines.Count -ne 1) {
        throw "common/mod.info debe contener exactamente una declaración modversion válida."
    }
    $version = $versionLines[0].Matches[0].Groups[1].Value
    $displayDeclarations = @(Select-String -LiteralPath $mainScreenPath -Pattern '^\s*local\s+versionText\b')
    if ($displayDeclarations.Count -ne 1) {
        throw "ModelusMainScreen.lua debe contener exactamente una declaración local versionText."
    }
    $displayMatch = [regex]::Match($displayDeclarations[0].Line,
        '^\s*local\s+versionText\s*=\s*"(\d+\.\d+\.\d+)"\s*$')
    if (-not $displayMatch.Success -or $displayMatch.Groups[1].Value -ne $version) {
        throw "La versión visible no coincide con mod.info ($version)."
    }
    return $version
}

function Assert-LuaPayload([string]$ModRoot, [string]$ExpectedVersion) {
    $version = Get-ModelusVersion $ModRoot
    if ($ExpectedVersion -and $version -ne $ExpectedVersion) {
        throw "La versión del paquete ($version) no coincide con $ExpectedVersion."
    }
    $luaRoot = Join-Path $ModRoot "common/media/lua"
    if (-not (Test-Path -LiteralPath $luaRoot -PathType Container) -or
        -not (Get-ChildItem -LiteralPath $luaRoot -Filter "*.lua" -File -Recurse | Select-Object -First 1)) {
        throw "El paquete no contiene archivos Lua."
    }
    $artifacts = @(Get-ChildItem -LiteralPath $ModRoot -Recurse -File -Force |
        Where-Object { $_.Extension -in '.jar', '.class' })
    if ($artifacts.Count -gt 0) {
        throw "Se encontraron artefactos compilados en el árbol del mod: $($artifacts.FullName -join ', ')"
    }
    $luaFiles = @(Get-ChildItem -LiteralPath $luaRoot -Filter "*.lua" -File -Recurse)
    foreach ($file in $luaFiles) {
        if (Select-String -LiteralPath $file.FullName -Pattern '(?i)luajava|bindClass|ModelusBridge|com\.modelus|gradlew|gradle' -Quiet) {
            throw "El archivo Lua conserva una dependencia Java/Gradle: $($file.FullName)"
        }
    }
    return $version
}

function Get-BytesHash([byte[]]$Bytes) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        return ([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace("-", "").ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

function Get-TreeSnapshot([string]$Root) {
    $rootItem = Get-Item -LiteralPath $Root -Force
    if (-not $rootItem.PSIsContainer -or ($rootItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "El árbol debe ser un directorio real, no un enlace: $Root"
    }
    $base = $rootItem.FullName.TrimEnd([char[]]@('/', '\'))
    $files = [Collections.Generic.Dictionary[string, object]]::new([StringComparer]::OrdinalIgnoreCase)
    $pending = [Collections.Generic.Stack[string]]::new()
    $pending.Push($base)
    while ($pending.Count -gt 0) {
        $directory = $pending.Pop()
        foreach ($entry in @(Get-ChildItem -LiteralPath $directory -Force)) {
            if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                throw "No se permiten enlaces en el árbol: $($entry.FullName)"
            }
            if ($entry.PSIsContainer) {
                $pending.Push($entry.FullName)
            } else {
                $relative = $entry.FullName.Substring($base.Length + 1).Replace('\', '/')
                if ($files.ContainsKey($relative)) { throw "Ruta duplicada: $relative" }
                $bytes = [IO.File]::ReadAllBytes($entry.FullName)
                $files.Add($relative, @{ Bytes = $bytes; Hash = (Get-BytesHash $bytes);
                    Attributes = $entry.Attributes; LastWriteTimeUtc = $entry.LastWriteTimeUtc })
            }
        }
    }
    return ,$files
}

function Read-BaselineManifest([string]$Path) {
    if (-not $Path) { throw "Se requiere -BaselineManifest con el manifiesto verificado de 0.19.2." }
    $manifest = [Collections.Generic.Dictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($line in [IO.File]::ReadAllLines((Resolve-Path -LiteralPath $Path).Path)) {
        if ($line -notmatch '^([0-9a-fA-F]{64})  ([^\\]+)$') {
            throw "Línea inválida en el manifiesto SHA-256: $line"
        }
        $relative = $Matches[2]
        if ($relative.StartsWith('/') -or $relative -match '(^|/)(\.|\.\.|)(/|$)' -or
            $relative.Contains(':') -or $manifest.ContainsKey($relative)) {
            throw "Ruta inválida o duplicada en el manifiesto: $relative"
        }
        $manifest.Add($relative, $Matches[1].ToLowerInvariant())
    }
    if ($manifest.Count -eq 0) { throw "El manifiesto está vacío." }
    return ,$manifest
}

function Assert-TreeMatches($Tree, $Expected) {
    if ($Tree.Count -ne $Expected.Count) { throw "El conjunto de archivos no coincide con el manifiesto." }
    foreach ($name in $Expected.Keys) {
        if (-not $Tree.ContainsKey($name) -or $Tree[$name].Hash -ne $Expected[$name]) {
            throw "Archivo ausente o modificado: $name"
        }
    }
}

function Assert-RealDirectoryChain([string]$Path) {
    $directory = [IO.Path]::GetFullPath($Path)
    while ($directory) {
        $entry = Get-Item -LiteralPath $directory -Force
        if (-not $entry.PSIsContainer -or ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Directorio de destino inválido o enlazado: $directory"
        }
        $parent = [IO.Directory]::GetParent($directory)
        if ($null -eq $parent) { break }
        $directory = $parent.FullName
    }
}

$sourceDir = Join-Path $PSScriptRoot 'mods/modelus'
$modVersion = Assert-LuaPayload $sourceDir $null
if ($ValidateOnly) {
    Write-Host "Validación completada sin desplegar. Versión $modVersion validada."
    exit 0
}

$baseline = Read-BaselineManifest $BaselineManifest
if ($modVersion -ne '0.19.3') { throw "Este procedimiento solo publica la versión 0.19.3." }
$isWsl = Test-Path "/proc/sys/fs/binfmt_misc/WSLInterop"
if (-not $isWsl -and (Test-Path "/proc/sys/kernel/osrelease")) {
    $isWsl = (Get-Content "/proc/sys/kernel/osrelease" -Raw) -match "(?i)microsoft|wsl"
}

if ($isWsl) {
    $windowsUserProfile = (& powershell.exe -NoProfile -NonInteractive -Command '[Console]::Write($env:USERPROFILE)' 2>$null).Trim()
    if ($LASTEXITCODE -ne 0 -or -not $windowsUserProfile) {
        throw "No se pudo resolver USERPROFILE desde Windows."
    }
    $targetUserProfile = (& wslpath -u $windowsUserProfile 2>$null).Trim()
    if ($LASTEXITCODE -ne 0 -or -not $targetUserProfile) {
        throw "No se pudo convertir USERPROFILE a una ruta WSL: $windowsUserProfile"
    }
} else {
    $targetUserProfile = $env:USERPROFILE
    if (-not $targetUserProfile) { throw "USERPROFILE no está definido." }
}

Write-Host "========================================="
Write-Host "   Modelus - Deploy Local"
Write-Host "========================================="
$targetBaseDir = Join-Path $targetUserProfile "Zomboid/mods"
$targetDir = Join-Path $targetBaseDir "modelus"
Assert-RealDirectoryChain $targetDir
$source = Get-TreeSnapshot $sourceDir
$original = Get-TreeSnapshot $targetDir
Assert-TreeMatches $original $baseline
if ((Get-ModelusVersion $targetDir) -ne '0.19.2') { throw "La instalación no es 0.19.2." }
$changed = [Collections.Generic.List[string]]::new()
$createdDirs = [Collections.Generic.List[string]]::new()
try {
    foreach ($name in $source.Keys) {
        if ($original.ContainsKey($name) -and $original[$name].Hash -eq $source[$name].Hash) { continue }
        $path = Join-Path $targetDir $name
        if ($original.ContainsKey($name)) {
            if ((Get-BytesHash ([IO.File]::ReadAllBytes($path))) -ne $original[$name].Hash) {
                throw "El destino cambió durante el despliegue: $name"
            }
        } elseif (Test-Path -LiteralPath $path) {
            throw "Apareció un archivo no autorizado: $name"
        }
        $parent = Split-Path $path -Parent
        $missing = [Collections.Generic.Stack[string]]::new()
        while (-not (Test-Path -LiteralPath $parent)) {
            $missing.Push($parent)
            $parent = Split-Path $parent -Parent
        }
        while ($missing.Count -gt 0) {
            $dir = $missing.Pop()
            Assert-RealDirectoryChain (Split-Path $dir -Parent)
            New-Item -ItemType Directory -Path $dir -ErrorAction Stop | Out-Null
            $createdDirs.Add($dir)
        }
        Assert-RealDirectoryChain (Split-Path $path -Parent)
        $changed.Add($name)
        [IO.File]::WriteAllBytes($path, $source[$name].Bytes)
    }
    foreach ($name in $original.Keys) {
        if (-not $source.ContainsKey($name)) {
            $path = Join-Path $targetDir $name
            Assert-RealDirectoryChain (Split-Path $path -Parent)
            if ((Get-BytesHash ([IO.File]::ReadAllBytes($path))) -ne $original[$name].Hash) {
                throw "El archivo obsoleto cambió durante el despliegue: $name"
            }
            $changed.Add($name)
            Remove-Item -LiteralPath $path -Force
        }
    }
    $expected = [Collections.Generic.Dictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($name in $source.Keys) { $expected.Add($name, $source[$name].Hash) }
    Assert-TreeMatches (Get-TreeSnapshot $targetDir) $expected
    Assert-LuaPayload $targetDir $modVersion | Out-Null
} catch {
    $failure = $_
    $rollbackErrors = [Collections.Generic.List[string]]::new()
    for ($index = $changed.Count - 1; $index -ge 0; $index--) {
        $name = $changed[$index]
        $path = Join-Path $targetDir $name
        try {
            Assert-RealDirectoryChain (Split-Path $path -Parent)
            if ($original.ContainsKey($name)) {
                [IO.File]::WriteAllBytes($path, $original[$name].Bytes)
                [IO.File]::SetLastWriteTimeUtc($path, $original[$name].LastWriteTimeUtc)
                [IO.File]::SetAttributes($path, $original[$name].Attributes)
            } elseif (Test-Path -LiteralPath $path) {
                Remove-Item -LiteralPath $path -Force
            }
        } catch { $rollbackErrors.Add("${name}: $_") }
    }
    for ($index = $createdDirs.Count - 1; $index -ge 0; $index--) {
        try { Remove-Item -LiteralPath $createdDirs[$index] -ErrorAction Stop }
        catch { $rollbackErrors.Add("$($createdDirs[$index]): $_") }
    }
    try { Assert-TreeMatches (Get-TreeSnapshot $targetDir) $baseline }
    catch { $rollbackErrors.Add("Verificación de reversión: $_") }
    if ($rollbackErrors.Count -gt 0) { throw "Falló el despliegue: $failure. Falló la reversión: $($rollbackErrors -join '; ')" }
    throw "Falló el despliegue; reversión en memoria completada: $failure"
}

Write-Host "  - Archivos Lua copiados correctamente."
Write-Host "  - Versión $modVersion instalada en: $targetDir"
Write-Host "========================================="
Write-Host " ¡Deploy finalizado con éxito! "
Write-Host "========================================="

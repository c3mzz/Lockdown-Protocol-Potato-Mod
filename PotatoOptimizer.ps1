#Requires -Version 5.1
<#
.SYNOPSIS
    LOCKDOWN Protocol Potato Optimizer (UE 5.5.4)
    Safely optimizes config files, creates a DX11 launcher shortcut, installs the optional
    UE4SS Lua Ultra-Potato mod, and supports full 1-click restore.
#>

param(
    [string]$ConfigDir = "",
    [string]$GameDir = "",
    [string]$DesktopDir = "",
    [ValidateSet("", "Balanced", "Extreme", "InstallMod", "CreateShortcut", "Restore")]
    [string]$Action = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$ShortcutName = "LOCKDOWN Protocol (Potato DX11).lnk"

if ([string]::IsNullOrWhiteSpace($ConfigDir)) {
    $ConfigDir = Join-Path $env:LOCALAPPDATA "LockdownProtocol\Saved\Config\Windows"
}
if ([string]::IsNullOrWhiteSpace($DesktopDir)) {
    $DesktopDir = [Environment]::GetFolderPath("Desktop")
}

function Write-Info([string]$Msg)  { Write-Host "[INFO]  $Msg" -ForegroundColor Cyan }
function Write-Ok([string]$Msg)    { Write-Host "[OK]    $Msg" -ForegroundColor Green }
function Write-Warn([string]$Msg)  { Write-Host "[WARN]  $Msg" -ForegroundColor Yellow }
function Write-Err([string]$Msg)   { Write-Host "[ERROR] $Msg" -ForegroundColor Red }

function Find-GameDir {
    param([string]$HintDir)

    if (-not [string]::IsNullOrWhiteSpace($HintDir)) {
        if (Test-Path (Join-Path $HintDir "LockdownProtocol.exe")) {
            return (Resolve-Path $HintDir).Path
        }
    }

    # 1. Check parent folder of this script (if PotatoOptimizer is inside the game folder)
    $parent = Split-Path -Parent $PSScriptRoot
    if ($parent -and (Test-Path (Join-Path $parent "LockdownProtocol.exe"))) {
        return $parent
    }

    # 2. Check common Steam library paths + Steam libraryfolders.vdf
    $candidates = New-Object System.Collections.Generic.List[string]
    $steamRoots = @(
        "C:\Program Files (x86)\Steam",
        "C:\Program Files\Steam"
    )
    try {
        $regSteam = (Get-ItemProperty -Path "HKCU:\Software\Valve\Steam" -Name "SteamPath" -ErrorAction SilentlyContinue).SteamPath
        if ($regSteam) {
            $steamRoots += ($regSteam -replace "/", "\")
        }
    } catch {}

    foreach ($root in ($steamRoots | Select-Object -Unique)) {
        if (-not (Test-Path $root)) { continue }
        $candidates.Add((Join-Path $root "steamapps\common\LOCKDOWN Protocol"))
        $vdf = Join-Path $root "steamapps\libraryfolders.vdf"
        if (Test-Path $vdf) {
            $lines = Get-Content -Path $vdf -ErrorAction SilentlyContinue
            foreach ($line in $lines) {
                if ($line -match '"path"\s+"([^"]+)"') {
                    $libPath = $Matches[1] -replace '\\\\', '\'
                    $candidates.Add((Join-Path $libPath "steamapps\common\LOCKDOWN Protocol"))
                }
            }
        }
    }

    foreach ($c in ($candidates | Select-Object -Unique)) {
        if (Test-Path (Join-Path $c "LockdownProtocol.exe")) {
            return $c
        }
    }
    return ""
}

function Test-GameRunning {
    $proc = Get-Process -Name "LockdownProtocol-Win64-Shipping" -ErrorAction SilentlyContinue
    if ($proc) {
        Write-Warn "LOCKDOWN Protocol is currently running! Close the game first so it doesn't overwrite your config."
        return $true
    }
    return $false
}

function Clear-ReadOnlyFlag([string]$Path) {
    if (Test-Path $Path) {
        $item = Get-Item -LiteralPath $Path -Force
        if ($item.Attributes -band [System.IO.FileAttributes]::ReadOnly) {
            $item.Attributes = $item.Attributes -bxor [System.IO.FileAttributes]::ReadOnly
        }
    }
}

function Set-ReadOnlyFlag([string]$Path) {
    if (Test-Path $Path) {
        $item = Get-Item -LiteralPath $Path -Force
        $item.Attributes = $item.Attributes -bor [System.IO.FileAttributes]::ReadOnly
    }
}

function Backup-OriginalConfigs {
    param([string]$TargetConfigDir)

    if (-not (Test-Path $TargetConfigDir)) {
        New-Item -ItemType Directory -Path $TargetConfigDir -Force | Out-Null
    }

    $backupDir = Join-Path $TargetConfigDir "PotatoBackup_Original"
    if (Test-Path $backupDir) {
        Write-Info "Original backup already exists at: $backupDir (preserving original backup)"
        return
    }

    New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    $tracked = @("Engine.ini", "GameUserSettings.ini", "Scalability.ini")
    $manifestLines = New-Object System.Collections.Generic.List[string]

    foreach ($file in $tracked) {
        $src = Join-Path $TargetConfigDir $file
        if (Test-Path $src) {
            Copy-Item -LiteralPath $src -Destination (Join-Path $backupDir $file) -Force
            $manifestLines.Add("EXISTED:$file")
        } else {
            $manifestLines.Add("CREATED:$file")
        }
    }

    [System.IO.File]::WriteAllLines((Join-Path $backupDir "manifest.txt"), $manifestLines, $Utf8NoBom)
    Write-Ok "Saved original config backup to: $backupDir"
}

function Get-EngineIniContent {
    param([ValidateSet("Balanced", "Extreme")][string]$Preset)

    if ($Preset -eq "Balanced") {
        return @"
; LOCKDOWN Protocol - Balanced Potato Preset (UE 5.5.4)
; Safe client-side rendering tweaks. Keeps UI/tablet text readable and rooms visible.

[SystemSettings]
; Disable heavy UE5 Lumen, Nanite, Virtual Shadow Maps, and all reflections (keeps glass transparent)
r.DynamicGlobalIlluminationMethod=0
r.ReflectionMethod=0
r.ReflectionEnvironment=0
r.AllowPlanarReflections=0
r.ReflectionCaptureResolution=16
r.Lumen.DiffuseIndirect.Allow=0
r.Lumen.Reflections.Allow=0
r.Lumen.TranslucencyReflections.FrontLayer.Allow=0
r.Lumen.TranslucencyReflections.FrontLayer.Enable=0
r.Lumen.HardwareRayTracing=0
r.SSR.Quality=0
r.SSR.MaxRoughness=0
r.Nanite=0
r.Shadow.Virtual.Enable=0

; Low-cost shadows (keeps basic depth without crushing GPU)
r.ShadowQuality=1
r.Shadow.MaxResolution=256
r.Shadow.MaxCSMResolution=256
r.Shadow.CSM.MaxCascades=1
r.Shadow.DistanceScale=0.4
r.ContactShadows=0
r.CapsuleShadows=0
r.AllowPointLightCubemapShadows=0

; Disable volumetric fog & clouds
r.VolumetricFog=0
r.VolumetricCloud=0

; Lightweight FXAA + disable expensive post-processing (keep exposure & tonemapper safe)
r.AntiAliasingMethod=1
r.DefaultFeature.AntiAliasing=1
r.TemporalAA.Upsampling=0
r.AmbientOcclusionLevels=0
r.AmbientOcclusionRadiusScale=0
r.DefaultFeature.AmbientOcclusion=False
r.DefaultFeature.AmbientOcclusionStaticFraction=False
r.DefaultFeature.Bloom=False
r.BloomQuality=0
r.MotionBlurQuality=0
r.DefaultFeature.MotionBlur=False
r.DepthOfFieldQuality=0
r.LensFlareQuality=0
r.DefaultFeature.LensFlare=False
r.SceneColorFringeQuality=0
r.SSR.Quality=0
r.SSS.Scale=0
r.SubsurfaceScattering=0
r.RefractionQuality=0
r.Tonemapper.GrainQuantization=0
r.Tonemapper.Quality=1
r.EyeAdaptationQuality=1

; Render resolution (65% = big FPS boost while keeping task screens readable)
r.ScreenPercentage=65
r.SecondaryScreenPercentage.GameViewport=100

; Textures, LODs, materials, and particles (MipBias=1 keeps terminals/tablets legible)
r.MaterialQualityLevel=0
r.DetailMode=0
r.MipMapLODBias=1
r.Streaming.MipBias=1
r.Streaming.PoolSize=512
r.MaxAnisotropy=0
r.SkeletalMeshLODBias=1
r.StaticMeshLODDistanceScale=2.0
r.ViewDistanceScale=0.6
r.LightMaxDrawDistanceScale=0.8
foliage.DensityScale=0
grass.DensityScale=0
fx.MaxCPUParticlesPerEmitter=20
r.EmitterSpawnRateScale=0.25
r.TranslucencyLightingVolumeDim=16
r.VSync=0
"@
    } else {
        return @"
; LOCKDOWN Protocol - Extreme Potato Preset (UE 5.5.4)
; Maximum FPS for very weak laptops / older integrated GPUs.

[SystemSettings]
; Disable heavy UE5 Lumen, Nanite, Virtual Shadow Maps, and all reflections (keeps glass transparent)
r.DynamicGlobalIlluminationMethod=0
r.ReflectionMethod=0
r.ReflectionEnvironment=0
r.AllowPlanarReflections=0
r.ReflectionCaptureResolution=16
r.Lumen.DiffuseIndirect.Allow=0
r.Lumen.Reflections.Allow=0
r.Lumen.TranslucencyReflections.FrontLayer.Allow=0
r.Lumen.TranslucencyReflections.FrontLayer.Enable=0
r.Lumen.HardwareRayTracing=0
r.SSR.Quality=0
r.SSR.MaxRoughness=0
r.Nanite=0
r.Shadow.Virtual.Enable=0

; Disable shadows completely for maximum FPS
r.ShadowQuality=0
r.Shadow.MaxResolution=128
r.Shadow.MaxCSMResolution=128
r.Shadow.CSM.MaxCascades=1
r.Shadow.DistanceScale=0.0
r.ContactShadows=0
r.CapsuleShadows=0
r.AllowPointLightCubemapShadows=0

; Disable all fog & clouds
r.VolumetricFog=0
r.VolumetricCloud=0
r.Fog=0

; Disable Anti-Aliasing and all expensive post-processing (keep exposure & tonemapper safe)
r.AntiAliasingMethod=0
r.DefaultFeature.AntiAliasing=0
r.TemporalAA.Upsampling=0
r.AmbientOcclusionLevels=0
r.AmbientOcclusionRadiusScale=0
r.DefaultFeature.AmbientOcclusion=False
r.DefaultFeature.AmbientOcclusionStaticFraction=False
r.DefaultFeature.Bloom=False
r.BloomQuality=0
r.MotionBlurQuality=0
r.DefaultFeature.MotionBlur=False
r.DepthOfFieldQuality=0
r.LensFlareQuality=0
r.DefaultFeature.LensFlare=False
r.SceneColorFringeQuality=0
r.SSR.Quality=0
r.SSS.Scale=0
r.SubsurfaceScattering=0
r.RefractionQuality=0
r.Tonemapper.GrainQuantization=0
r.Tonemapper.Quality=1
r.EyeAdaptationQuality=1

; Aggressive render resolution (50%)
r.ScreenPercentage=50
r.SecondaryScreenPercentage.GameViewport=100

; Low textures, aggressive LODs, minimal particles (MipBias=2 keeps text barely readable)
r.MaterialQualityLevel=0
r.DetailMode=0
r.MipMapLODBias=2
r.Streaming.MipBias=2
r.Streaming.PoolSize=256
r.MaxAnisotropy=0
r.SkeletalMeshLODBias=2
r.StaticMeshLODDistanceScale=4.0
r.ViewDistanceScale=0.4
r.LightMaxDrawDistanceScale=0.5
foliage.DensityScale=0
grass.DensityScale=0
fx.MaxCPUParticlesPerEmitter=5
r.EmitterSpawnRateScale=0.1
r.TranslucencyLightingVolumeDim=16
r.VSync=0
"@
    }
}

function Update-GameUserSettings {
    param(
        [string]$TargetConfigDir,
        [ValidateSet("Balanced", "Extreme")][string]$Preset
    )

    $gusPath = Join-Path $TargetConfigDir "GameUserSettings.ini"
    Clear-ReadOnlyFlag $gusPath

    $resQuality = if ($Preset -eq "Balanced") { "65.000000" } else { "50.000000" }
    $scalabilityBlock = @(
        "[ScalabilityGroups]",
        "sg.ResolutionQuality=$resQuality",
        "sg.ViewDistanceQuality=0",
        "sg.AntiAliasingQuality=0",
        "sg.ShadowQuality=0",
        "sg.GlobalIlluminationQuality=0",
        "sg.ReflectionQuality=0",
        "sg.PostProcessQuality=0",
        "sg.TextureQuality=0",
        "sg.EffectsQuality=0",
        "sg.FoliageQuality=0",
        "sg.ShadingQuality=0"
    )

    $preservedLines = New-Object System.Collections.Generic.List[string]
    if (Test-Path $gusPath) {
        $existing = [System.IO.File]::ReadAllLines($gusPath)
        $inScalability = $false
        foreach ($line in $existing) {
            if ($line -match '^\s*\[(.+)\]\s*$') {
                $sectionName = $Matches[1].Trim()
                $inScalability = ($sectionName -ieq "ScalabilityGroups")
                if (-not $inScalability) {
                    $preservedLines.Add($line)
                }
                continue
            }
            if (-not $inScalability) {
                if ($line -match '^\s*bUseVSync=') {
                    $preservedLines.Add("bUseVSync=False")
                } else {
                    $preservedLines.Add($line)
                }
            }
        }
    }

    $finalLines = New-Object System.Collections.Generic.List[string]
    foreach ($l in $scalabilityBlock) { $finalLines.Add($l) }
    if ($preservedLines.Count -gt 0) {
        $finalLines.Add("")
        foreach ($l in $preservedLines) { $finalLines.Add($l) }
    }

    [System.IO.File]::WriteAllLines($gusPath, $finalLines, $Utf8NoBom)
    Write-Ok "Updated GameUserSettings.ini (preserved existing resolution/user settings)."
}

function Get-ScalabilityIniContent {
    param([ValidateSet("Balanced", "Extreme")][string]$Preset)

    $screenPct = if ($Preset -eq "Balanced") { "65" } else { "50" }
    $viewDist  = if ($Preset -eq "Balanced") { "0.6" } else { "0.4" }
    $lodScale  = if ($Preset -eq "Balanced") { "2.0" } else { "4.0" }
    $mipBias   = if ($Preset -eq "Balanced") { "1" } else { "2" }
    $poolSize  = if ($Preset -eq "Balanced") { "512" } else { "256" }
    $shadowQ   = if ($Preset -eq "Balanced") { "1" } else { "0" }
    $shadowRes = if ($Preset -eq "Balanced") { "256" } else { "128" }
    $shadowDist = if ($Preset -eq "Balanced") { "0.4" } else { "0.0" }
    $aaMethod  = if ($Preset -eq "Balanced") { "1" } else { "0" }
    $fogLine   = if ($Preset -eq "Balanced") { "r.VolumetricFog=0" } else { "r.VolumetricFog=0`r`nr.Fog=0" }
    $emitRate  = if ($Preset -eq "Balanced") { "0.25" } else { "0.1" }

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("; LOCKDOWN Protocol - $Preset Potato Scalability Override (UE 5.5.4)")
    [void]$sb.AppendLine("; Overrides Low..Epic (@0..@3) so the game's GraphicSettings Blueprint cannot revert tweaks.")
    [void]$sb.AppendLine("")

    foreach ($lvl in 0..3) {
        [void]$sb.AppendLine("[AntiAliasingQuality@$lvl]")
        [void]$sb.AppendLine("r.AntiAliasingMethod=$aaMethod")
        [void]$sb.AppendLine("r.PostProcessAAQuality=0")
        [void]$sb.AppendLine("r.TemporalAA.Upsampling=0")
        [void]$sb.AppendLine("r.ScreenPercentage=$screenPct")
        [void]$sb.AppendLine("")

        [void]$sb.AppendLine("[ViewDistanceQuality@$lvl]")
        [void]$sb.AppendLine("r.SkeletalMeshLODBias=$mipBias")
        [void]$sb.AppendLine("r.ViewDistanceScale=$viewDist")
        [void]$sb.AppendLine("r.StaticMeshLODDistanceScale=$lodScale")
        [void]$sb.AppendLine("")

        [void]$sb.AppendLine("[ShadowQuality@$lvl]")
        [void]$sb.AppendLine("r.Shadow.Virtual.Enable=0")
        [void]$sb.AppendLine("r.ShadowQuality=$shadowQ")
        [void]$sb.AppendLine("r.Shadow.MaxResolution=$shadowRes")
        [void]$sb.AppendLine("r.Shadow.MaxCSMResolution=$shadowRes")
        [void]$sb.AppendLine("r.Shadow.CSM.MaxCascades=1")
        [void]$sb.AppendLine("r.Shadow.DistanceScale=$shadowDist")
        [void]$sb.AppendLine("r.ContactShadows=0")
        [void]$sb.AppendLine("r.CapsuleShadows=0")
        [void]$sb.AppendLine("")

        [void]$sb.AppendLine("[GlobalIlluminationQuality@$lvl]")
        [void]$sb.AppendLine("r.DynamicGlobalIlluminationMethod=0")
        [void]$sb.AppendLine("r.Lumen.DiffuseIndirect.Allow=0")
        [void]$sb.AppendLine("r.Lumen.HardwareRayTracing=0")
        [void]$sb.AppendLine("")

        [void]$sb.AppendLine("[ReflectionQuality@$lvl]")
        [void]$sb.AppendLine("r.ReflectionMethod=0")
        [void]$sb.AppendLine("r.ReflectionEnvironment=0")
        [void]$sb.AppendLine("r.AllowPlanarReflections=0")
        [void]$sb.AppendLine("r.ReflectionCaptureResolution=16")
        [void]$sb.AppendLine("r.Lumen.Reflections.Allow=0")
        [void]$sb.AppendLine("r.Lumen.TranslucencyReflections.FrontLayer.Allow=0")
        [void]$sb.AppendLine("r.Lumen.TranslucencyReflections.FrontLayer.Enable=0")
        [void]$sb.AppendLine("r.SSR.Quality=0")
        [void]$sb.AppendLine("r.SSR.MaxRoughness=0")
        [void]$sb.AppendLine("")

        [void]$sb.AppendLine("[PostProcessQuality@$lvl]")
        [void]$sb.AppendLine("r.AmbientOcclusionLevels=0")
        [void]$sb.AppendLine("r.AmbientOcclusionRadiusScale=0")
        [void]$sb.AppendLine("r.BloomQuality=0")
        [void]$sb.AppendLine("r.MotionBlurQuality=0")
        [void]$sb.AppendLine("r.DepthOfFieldQuality=0")
        [void]$sb.AppendLine("r.LensFlareQuality=0")
        [void]$sb.AppendLine("r.SceneColorFringeQuality=0")
        [void]$sb.AppendLine("r.Tonemapper.Quality=1")
        [void]$sb.AppendLine("r.EyeAdaptationQuality=1")
        [void]$sb.AppendLine("")

        [void]$sb.AppendLine("[TextureQuality@$lvl]")
        [void]$sb.AppendLine("r.Streaming.MipBias=$mipBias")
        [void]$sb.AppendLine("r.MipMapLODBias=$mipBias")
        [void]$sb.AppendLine("r.Streaming.PoolSize=$poolSize")
        [void]$sb.AppendLine("r.MaxAnisotropy=0")
        [void]$sb.AppendLine("")

        [void]$sb.AppendLine("[EffectsQuality@$lvl]")
        [void]$sb.AppendLine("r.TranslucencyLightingVolumeDim=16")
        [void]$sb.AppendLine("r.RefractionQuality=0")
        [void]$sb.AppendLine("r.SSR.Quality=0")
        [void]$sb.AppendLine("r.SubsurfaceScattering=0")
        [void]$sb.AppendLine("r.DetailMode=0")
        [void]$sb.AppendLine("r.EmitterSpawnRateScale=$emitRate")
        [void]$sb.AppendLine($fogLine)
        [void]$sb.AppendLine("r.VolumetricCloud=0")
        [void]$sb.AppendLine("")

        [void]$sb.AppendLine("[FoliageQuality@$lvl]")
        [void]$sb.AppendLine("foliage.DensityScale=0")
        [void]$sb.AppendLine("grass.DensityScale=0")
        [void]$sb.AppendLine("")

        [void]$sb.AppendLine("[ShadingQuality@$lvl]")
        [void]$sb.AppendLine("r.MaterialQualityLevel=0")
        [void]$sb.AppendLine("r.Nanite=0")
        [void]$sb.AppendLine("")
    }

    return $sb.ToString()
}

function Apply-PotatoConfig {
    param(
        [string]$TargetConfigDir,
        [ValidateSet("Balanced", "Extreme")][string]$Preset
    )

    if (Test-GameRunning) {
        Write-Warn "Proceeding anyway, but restart the game after closing it first if settings revert."
    }

    Backup-OriginalConfigs -TargetConfigDir $TargetConfigDir

    $enginePath = Join-Path $TargetConfigDir "Engine.ini"
    Clear-ReadOnlyFlag $enginePath

    $engineContent = Get-EngineIniContent -Preset $Preset
    [System.IO.File]::WriteAllText($enginePath, $engineContent, $Utf8NoBom)
    Set-ReadOnlyFlag $enginePath
    Write-Ok "Wrote $Preset preset to Engine.ini (Read-Only)."

    $scalabilityPath = Join-Path $TargetConfigDir "Scalability.ini"
    Clear-ReadOnlyFlag $scalabilityPath
    $scalabilityContent = Get-ScalabilityIniContent -Preset $Preset
    [System.IO.File]::WriteAllText($scalabilityPath, $scalabilityContent, $Utf8NoBom)
    Set-ReadOnlyFlag $scalabilityPath
    Write-Ok "Wrote $Preset override to Scalability.ini (prevents in-game settings from reverting tweaks)."

    Update-GameUserSettings -TargetConfigDir $TargetConfigDir -Preset $Preset

    Write-Host ""
    Write-Info "IMPORTANT: For the biggest FPS boost, also launch with DX11!"
    Write-Info "  In Steam: Right-click LOCKDOWN Protocol -> Properties -> Launch Options -> enter: -dx11"
    Write-Info "  Or use Option [4] in this script to create a DX11 Desktop Shortcut."
}

function New-DX11Shortcut {
    param(
        [string]$ResolvedGameDir,
        [string]$TargetDesktopDir
    )

    if ([string]::IsNullOrWhiteSpace($ResolvedGameDir) -or -not (Test-Path (Join-Path $ResolvedGameDir "LockdownProtocol.exe"))) {
        Write-Err "Could not locate LockdownProtocol.exe automatically."
        Write-Info "Place the PotatoOptimizer folder inside your LOCKDOWN Protocol game folder, or set -dx11 in Steam Launch Options."
        return $false
    }

    if (-not (Test-Path $TargetDesktopDir)) {
        New-Item -ItemType Directory -Path $TargetDesktopDir -Force | Out-Null
    }

    $exePath = Join-Path $ResolvedGameDir "LockdownProtocol.exe"
    $lnkPath = Join-Path $TargetDesktopDir $ShortcutName

    $wsh = New-Object -ComObject WScript.Shell
    $shortcut = $wsh.CreateShortcut($lnkPath)
    $shortcut.TargetPath = $exePath
    $shortcut.Arguments = "-dx11"
    $shortcut.WorkingDirectory = $ResolvedGameDir
    $shortcut.Description = "Launch LOCKDOWN Protocol in DirectX 11 Potato Mode"
    $shortcut.Save()

    Write-Ok "Created Desktop shortcut: $lnkPath"
    Write-Info "Note: Make sure Steam is running in the background when launching from this shortcut."
    return $true
}

function Install-UE4SS {
    param([string]$Win64Dir)

    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("LP_UE4SS_" + [System.Guid]::NewGuid().ToString("N"))
    $zipPath = Join-Path $tempRoot "UE4SS.zip"
    $extractDir = Join-Path $tempRoot "extracted"

    try {
        New-Item -ItemType Directory -Path $extractDir -Force | Out-Null

        # 1. Use local UE4SS*.zip in PotatoOptimizer folder if present, else download official latest from GitHub
        $localZip = Get-ChildItem -Path $PSScriptRoot -Filter "UE4SS*.zip" -File -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($localZip) {
            Write-Info "Found bundled UE4SS archive: $($localZip.Name)"
            Copy-Item -LiteralPath $localZip.FullName -Destination $zipPath -Force
        } else {
            Write-Info "Downloading latest official UE4SS from GitHub (UE4SS-RE/RE-UE4SS)..."
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $headers = @{ "User-Agent" = "LOCKDOWN-PotatoOptimizer" }
            $release = Invoke-RestMethod -Uri "https://api.github.com/repos/UE4SS-RE/RE-UE4SS/releases/latest" -Headers $headers -TimeoutSec 30

            # Pick standard user build (UE4SS_v*.zip, excluding zDEV builds)
            $asset = $release.assets | Where-Object { $_.name -match '^UE4SS_v.*\.zip$' } | Select-Object -First 1
            if (-not $asset) {
                $asset = $release.assets | Where-Object { $_.name -match '\.zip$' -and $_.name -notmatch '^zDEV' } | Select-Object -First 1
            }
            if (-not $asset) {
                Write-Err "Could not find a UE4SS .zip asset in the latest GitHub release."
                return $false
            }

            Write-Info "Fetching $($asset.name) ($($release.tag_name))..."
            Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zipPath -Headers $headers -UseBasicParsing -TimeoutSec 120
        }

        if (-not (Test-Path $zipPath) -or ((Get-Item -LiteralPath $zipPath).Length -lt 1024)) {
            Write-Err "Downloaded UE4SS archive is missing or empty."
            return $false
        }

        Write-Info "Extracting UE4SS..."
        Expand-Archive -LiteralPath $zipPath -DestinationPath $extractDir -Force

        # Locate the root inside the zip that contains ue4ss\Mods (handles both flat zips and nested folder zips)
        $payloadRoot = $extractDir
        if (-not (Test-Path (Join-Path $payloadRoot "ue4ss\Mods"))) {
            $foundMods = Get-ChildItem -Path $extractDir -Directory -Recurse -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -ieq "Mods" -and $_.Parent -and $_.Parent.Name -ieq "ue4ss" } |
                Select-Object -First 1
            if ($foundMods) {
                $payloadRoot = $foundMods.Parent.Parent.FullName
            }
        }

        if (-not (Test-Path (Join-Path $payloadRoot "ue4ss\Mods"))) {
            Write-Err "Extracted UE4SS archive does not contain ue4ss\Mods. Aborting to keep game folder clean."
            return $false
        }

        # Copy extracted UE4SS files into Win64 and record what we added so Restore can cleanly remove them
        $installedItems = New-Object System.Collections.Generic.List[string]
        $topItems = Get-ChildItem -LiteralPath $payloadRoot -Force
        foreach ($item in $topItems) {
            $dest = Join-Path $Win64Dir $item.Name
            $existedBefore = Test-Path -LiteralPath $dest
            Copy-Item -LiteralPath $item.FullName -Destination $dest -Recurse -Force
            if (-not $existedBefore) {
                $installedItems.Add($item.Name)
            }
        }

        # Disable UE4SS debug console window by default so it doesn't waste CPU/RAM on potato laptops
        $settingsIni = Join-Path $Win64Dir "ue4ss\UE4SS-settings.ini"
        if (Test-Path $settingsIni) {
            $iniText = [System.IO.File]::ReadAllText($settingsIni)
            $iniText = [regex]::Replace($iniText, '(?m)^\s*ConsoleEnabled\s*=\s*1', 'ConsoleEnabled = 0')
            $iniText = [regex]::Replace($iniText, '(?m)^\s*GuiConsoleEnabled\s*=\s*1', 'GuiConsoleEnabled = 0')
            [System.IO.File]::WriteAllText($settingsIni, $iniText, $Utf8NoBom)
        }

        if ($installedItems.Count -gt 0) {
            $manifestFile = Join-Path $Win64Dir "ue4ss_installed_by_potato.txt"
            [System.IO.File]::WriteAllLines($manifestFile, $installedItems, $Utf8NoBom)
        }

        # Remove all bundled extra UE4SS default mods so ONLY PotatoMod is installed
        $installedModsDir = Join-Path $Win64Dir "ue4ss\Mods"
        if (Test-Path $installedModsDir) {
            Get-ChildItem -LiteralPath $installedModsDir -Directory -Force | ForEach-Object {
                if ($_.Name -ine "shared" -and $_.Name -ine "PotatoMod") {
                    Remove-Item -LiteralPath $_.FullName -Recurse -Force
                }
            }
            $modsTxt = Join-Path $installedModsDir "mods.txt"
            [System.IO.File]::WriteAllText($modsTxt, "PotatoMod : 1`r`n", $Utf8NoBom)
            $modsJson = Join-Path $installedModsDir "mods.json"
            if (Test-Path $modsJson) {
                Remove-Item -LiteralPath $modsJson -Force
            }
        }

        Write-Ok "Installed minimal UE4SS (stripped extra default mods) into: $Win64Dir"
        return $true
    } catch {
        Write-Err "Failed to download or install UE4SS: $($_.Exception.Message)"
        Write-Info "You can manually download UE4SS from https://github.com/UE4SS-RE/RE-UE4SS/releases and drop the zip into the PotatoOptimizer folder."
        return $false
    } finally {
        if (Test-Path $tempRoot) {
            Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function Install-PotatoLuaMod {
    param([string]$ResolvedGameDir)

    if ([string]::IsNullOrWhiteSpace($ResolvedGameDir) -or -not (Test-Path (Join-Path $ResolvedGameDir "LockdownProtocol\Binaries\Win64"))) {
        Write-Err "Could not locate LockdownProtocol\Binaries\Win64."
        Write-Info "Move the PotatoOptimizer folder inside your LOCKDOWN Protocol game folder and try again."
        return $false
    }

    $srcMod = Join-Path $PSScriptRoot "PotatoMod"
    if (-not (Test-Path (Join-Path $srcMod "Scripts\main.lua"))) {
        Write-Err "Bundled PotatoMod files are missing from: $srcMod"
        return $false
    }

    $win64Dir = Join-Path $ResolvedGameDir "LockdownProtocol\Binaries\Win64"
    $ue4ssModsDir = Join-Path $win64Dir "ue4ss\Mods"

    if (-not (Test-Path $ue4ssModsDir)) {
        $ok = Install-UE4SS -Win64Dir $win64Dir
        if (-not $ok -or -not (Test-Path $ue4ssModsDir)) {
            return $false
        }
    } else {
        Write-Info "UE4SS is already installed in: $win64Dir"
        # If our script installed UE4SS previously, also strip any leftover default mods
        if (Test-Path (Join-Path $win64Dir "ue4ss_installed_by_potato.txt")) {
            Get-ChildItem -LiteralPath $ue4ssModsDir -Directory -Force | ForEach-Object {
                if ($_.Name -ine "shared" -and $_.Name -ine "PotatoMod") {
                    Remove-Item -LiteralPath $_.FullName -Recurse -Force
                }
            }
            [System.IO.File]::WriteAllText((Join-Path $ue4ssModsDir "mods.txt"), "PotatoMod : 1`r`n", $Utf8NoBom)
            $modsJson = Join-Path $ue4ssModsDir "mods.json"
            if (Test-Path $modsJson) { Remove-Item -LiteralPath $modsJson -Force }
            Write-Ok "Cleaned out extra default UE4SS mods (kept only PotatoMod)."
        }
    }

    $destMod = Join-Path $ue4ssModsDir "PotatoMod"
    if (Test-Path $destMod) {
        Remove-Item -LiteralPath $destMod -Recurse -Force
    }
    Copy-Item -LiteralPath $srcMod -Destination $destMod -Recurse -Force

    if ((Test-Path (Join-Path $destMod "Scripts\main.lua")) -and (Test-Path (Join-Path $destMod "enabled.txt"))) {
        Write-Ok "Installed PotatoMod to: $destMod"
        Write-Info "Tweaks run automatically on map load (or press F8 in-game to re-apply)."
        return $true
    } else {
        Write-Err "Mod verification failed after copying."
        return $false
    }
}

function Restore-AllChanges {
    param(
        [string]$TargetConfigDir,
        [string]$ResolvedGameDir,
        [string]$TargetDesktopDir
    )

    $backupDir = Join-Path $TargetConfigDir "PotatoBackup_Original"
    $manifestPath = Join-Path $backupDir "manifest.txt"

    # 1. Restore config files
    if (Test-Path $manifestPath) {
        $entries = [System.IO.File]::ReadAllLines($manifestPath)
        foreach ($entry in $entries) {
            if ($entry -match '^(EXISTED|CREATED):(.+)$') {
                $status = $Matches[1]
                $fileName = $Matches[2]
                $dest = Join-Path $TargetConfigDir $fileName
                Clear-ReadOnlyFlag $dest
                if ($status -eq "EXISTED") {
                    $bakFile = Join-Path $backupDir $fileName
                    if (Test-Path $bakFile) {
                        Copy-Item -LiteralPath $bakFile -Destination $dest -Force
                        Write-Ok "Restored original $fileName"
                    }
                } else {
                    if (Test-Path $dest) {
                        Remove-Item -LiteralPath $dest -Force
                        Write-Ok "Removed created $fileName"
                    }
                }
            }
        }
        Remove-Item -LiteralPath $backupDir -Recurse -Force
        Write-Ok "Removed backup folder after full restore."
    } else {
        # Fallback if no backup exists: just unlock and remove our Engine.ini if present
        $enginePath = Join-Path $TargetConfigDir "Engine.ini"
        if (Test-Path $enginePath) {
            Clear-ReadOnlyFlag $enginePath
            $firstLine = (Get-Content -LiteralPath $enginePath -TotalCount 1 -ErrorAction SilentlyContinue)
            if ($firstLine -match "LOCKDOWN Protocol - .*Potato Preset") {
                Remove-Item -LiteralPath $enginePath -Force
                Write-Ok "Removed Potato Engine.ini (no original backup was present)."
            } else {
                Write-Info "Engine.ini does not appear to be a Potato preset; left untouched."
            }
        } else {
            Write-Info "No Potato config backup found to restore."
        }
    }

    # 2. Remove Desktop shortcut if present
    $lnkPath = Join-Path $TargetDesktopDir $ShortcutName
    if (Test-Path $lnkPath) {
        Remove-Item -LiteralPath $lnkPath -Force
        Write-Ok "Removed Desktop shortcut: $lnkPath"
    }

    # 3. Remove PotatoMod (and UE4SS if it was installed by this script)
    if (-not [string]::IsNullOrWhiteSpace($ResolvedGameDir)) {
        $win64Dir = Join-Path $ResolvedGameDir "LockdownProtocol\Binaries\Win64"
        $modDir = Join-Path $win64Dir "ue4ss\Mods\PotatoMod"
        if (Test-Path $modDir) {
            Remove-Item -LiteralPath $modDir -Recurse -Force
            Write-Ok "Removed UE4SS PotatoMod: $modDir"
        }

        $ue4ssManifest = Join-Path $win64Dir "ue4ss_installed_by_potato.txt"
        if (Test-Path $ue4ssManifest) {
            $added = [System.IO.File]::ReadAllLines($ue4ssManifest)
            foreach ($name in $added) {
                if ([string]::IsNullOrWhiteSpace($name)) { continue }
                $target = Join-Path $win64Dir $name
                if (Test-Path -LiteralPath $target) {
                    Remove-Item -LiteralPath $target -Recurse -Force
                    Write-Ok "Removed UE4SS item: $name"
                }
            }
            Remove-Item -LiteralPath $ue4ssManifest -Force
            Write-Ok "Cleanly uninstalled UE4SS."
        }
    }

    Write-Ok "All Potato Optimizer changes have been cleanly reverted."
}

# --- Entry Point ---
$ResolvedGameDir = Find-GameDir -HintDir $GameDir

if (-not [string]::IsNullOrWhiteSpace($Action)) {
    switch ($Action) {
        "Balanced"       { Apply-PotatoConfig -TargetConfigDir $ConfigDir -Preset "Balanced" }
        "Extreme"        { Apply-PotatoConfig -TargetConfigDir $ConfigDir -Preset "Extreme" }
        "InstallMod"     { $null = Install-PotatoLuaMod -ResolvedGameDir $ResolvedGameDir }
        "CreateShortcut" { $null = New-DX11Shortcut -ResolvedGameDir $ResolvedGameDir -TargetDesktopDir $DesktopDir }
        "Restore"        { Restore-AllChanges -TargetConfigDir $ConfigDir -ResolvedGameDir $ResolvedGameDir -TargetDesktopDir $DesktopDir }
    }
    exit 0
}

while ($true) {
    Write-Host ""
    Write-Host "=====================================================" -ForegroundColor Magenta
    Write-Host "   LOCKDOWN Protocol - Potato Laptop Optimizer" -ForegroundColor Magenta
    Write-Host "=====================================================" -ForegroundColor Magenta
    Write-Host "Config Folder : $ConfigDir"
    Write-Host "Game Folder   : $(if ($ResolvedGameDir) { $ResolvedGameDir } else { '(Not auto-detected)' })"
    Write-Host ""
    Write-Host "  [1] Apply BALANCED Potato Config  (Recommended - 65% scale, readable UI)"
    Write-Host "  [2] Apply EXTREME Potato Config   (Max FPS - 50% scale, shadows & fog off)"
    Write-Host "  [3] Install Ultra-Potato Lua Mod  (Auto-downloads UE4SS + installs PotatoMod)"
    Write-Host "  [4] Create DX11 Desktop Shortcut  (Forces DirectX 11 SM5 for huge boost)"
    Write-Host "  [5] Restore Original Settings     (Undo everything cleanly)"
    Write-Host "  [0] Exit"
    Write-Host ""
    $choice = Read-Host "Choose an option (0-5)"

    switch ($choice.Trim()) {
        "1" { Apply-PotatoConfig -TargetConfigDir $ConfigDir -Preset "Balanced" }
        "2" { Apply-PotatoConfig -TargetConfigDir $ConfigDir -Preset "Extreme" }
        "3" { $null = Install-PotatoLuaMod -ResolvedGameDir $ResolvedGameDir }
        "4" { $null = New-DX11Shortcut -ResolvedGameDir $ResolvedGameDir -TargetDesktopDir $DesktopDir }
        "5" { Restore-AllChanges -TargetConfigDir $ConfigDir -ResolvedGameDir $ResolvedGameDir -TargetDesktopDir $DesktopDir }
        "0" { exit 0 }
        default { Write-Warn "Invalid selection. Enter a number from 0 to 5." }
    }
}

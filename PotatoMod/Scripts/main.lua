-- LOCKDOWN Protocol Ultra-Potato Runtime Mod (UE4SS)
-- Safe, client-side only. Runs AFTER the game's own GraphicSettings Blueprint
-- so in-game settings cannot overwrite your potato tweaks.
-- Controls:
--   F8 = Re-apply all potato tweaks manually
--   F9 = Toggle on-screen FPS counter (stat fps)

local MOD_NAME = "[PotatoMod]"

local function log(msg)
    print(MOD_NAME .. " " .. tostring(msg) .. "\n")
end

local function safeSet(obj, prop, value)
    if obj == nil or not obj:IsValid() then return false end
    local ok = pcall(function()
        if obj[prop] ~= nil then
            obj[prop] = value
        end
    end)
    return ok
end

local POTATO_CVARS = {
    "r.DynamicGlobalIlluminationMethod 0",
    "r.ReflectionMethod 0",
    "r.ReflectionEnvironment 0",
    "r.AllowPlanarReflections 0",
    "r.ReflectionCaptureResolution 16",
    "r.Lumen.DiffuseIndirect.Allow 0",
    "r.Lumen.Reflections.Allow 0",
    "r.Lumen.TranslucencyReflections.FrontLayer.Allow 0",
    "r.Lumen.TranslucencyReflections.FrontLayer.Enable 0",
    "r.Lumen.HardwareRayTracing 0",
    "r.Nanite 0",
    "r.Shadow.Virtual.Enable 0",
    "r.ShadowQuality 0",
    "r.Shadow.MaxResolution 128",
    "r.Shadow.DistanceScale 0",
    "r.ContactShadows 0",
    "r.CapsuleShadows 0",
    "r.VolumetricFog 0",
    "r.VolumetricCloud 0",
    "r.Fog 0",
    "r.AntiAliasingMethod 0",
    "r.AmbientOcclusionLevels 0",
    "r.BloomQuality 0",
    "r.MotionBlurQuality 0",
    "r.DepthOfFieldQuality 0",
    "r.LensFlareQuality 0",
    "r.SSR.Quality 0",
    "r.SSR.MaxRoughness 0",
    "r.RefractionQuality 0",
    "r.SubsurfaceScattering 0",
    "r.MaterialQualityLevel 0",
    "r.DetailMode 0",
    "r.ViewDistanceScale 0.4",
    "r.StaticMeshLODDistanceScale 4.0",
    "r.SkeletalMeshLODBias 2",
    "r.MipMapLODBias 2",
    "r.MaxAnisotropy 0",
    "r.EmitterSpawnRateScale 0.1",
    "r.ScreenPercentage 50",
    "r.VSync 0"
}

local function runConsoleCommand(cmd)
    pcall(function()
        local pc = FindFirstOf("PlayerController")
        if pc and pc:IsValid() then
            local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
            if ksl and ksl:IsValid() then
                ksl:ExecuteConsoleCommand(pc, cmd, pc)
                return
            end
            pc:ConsoleCommand(cmd, false)
        end
    end)
end

local function applyPotatoTweaks()
    log("Applying runtime potato CVars & scene tweaks...")

    -- 1. Force rendering CVars via console command (beats game Blueprint overrides)
    for _, cmd in ipairs(POTATO_CVARS) do
        runConsoleCommand(cmd)
    end

    -- 2. Disable dynamic shadow casting on all light components (keeps light, drops shadows)
    pcall(function()
        local lights = FindAllOf("LightComponent")
        if lights then
            local count = 0
            for _, comp in ipairs(lights) do
                if comp:IsValid() then
                    if safeSet(comp, "CastShadows", false) then
                        count = count + 1
                    end
                    safeSet(comp, "CastDynamicShadows", false)
                    safeSet(comp, "CastVolumetricShadow", false)
                    safeSet(comp, "bAffectTranslucentLighting", false)
                end
            end
            log("Disabled shadows on " .. tostring(count) .. " lights.")
        end
    end)

    -- 3. Disable height fog components
    pcall(function()
        local fogs = FindAllOf("ExponentialHeightFogComponent")
        if fogs then
            local count = 0
            for _, fog in ipairs(fogs) do
                if fog:IsValid() then
                    safeSet(fog, "bEnableVolumetricFog", false)
                    safeSet(fog, "FogDensity", 0.0)
                    count = count + 1
                end
            end
            log("Stripped " .. tostring(count) .. " fog components.")
        end
    end)

    -- 4. Hide heavy Niagara & Cascade particle components
    pcall(function()
        local count = 0
        local niagaraComps = FindAllOf("NiagaraComponent")
        if niagaraComps then
            for _, comp in ipairs(niagaraComps) do
                if comp:IsValid() then
                    pcall(function() comp:SetVisibility(false, false) end)
                    count = count + 1
                end
            end
        end
        local particleComps = FindAllOf("ParticleSystemComponent")
        if particleComps then
            for _, comp in ipairs(particleComps) do
                if comp:IsValid() then
                    pcall(function() comp:SetVisibility(false, false) end)
                    count = count + 1
                end
            end
        end
        log("Hid " .. tostring(count) .. " particle components.")
    end)

    -- 5. Disable planar mirror reflections & reflection capture probes (glass stays transparent)
    pcall(function()
        local count = 0
        local planars = FindAllOf("PlanarReflectionComponent")
        if planars then
            for _, comp in ipairs(planars) do
                if comp:IsValid() then
                    pcall(function() comp:SetVisibility(false, false) end)
                    safeSet(comp, "bCaptureEveryFrame", false)
                    count = count + 1
                end
            end
        end
        local captures = FindAllOf("ReflectionCaptureComponent")
        if captures then
            for _, comp in ipairs(captures) do
                if comp:IsValid() then
                    pcall(function() comp:SetVisibility(false, false) end)
                    safeSet(comp, "Brightness", 0.0)
                    count = count + 1
                end
            end
        end
        log("Disabled " .. tostring(count) .. " reflection capture/planar mirror components.")
    end)

    -- 6. Strip heavy PostProcessVolume settings while keeping exposure safe
    pcall(function()
        local ppvs = FindAllOf("PostProcessVolume")
        if ppvs then
            local count = 0
            for _, ppv in ipairs(ppvs) do
                if ppv:IsValid() then
                    local settings = ppv.Settings
                    if settings then
                        safeSet(settings, "bOverride_BloomIntensity", true)
                        safeSet(settings, "BloomIntensity", 0.0)
                        safeSet(settings, "bOverride_MotionBlurAmount", true)
                        safeSet(settings, "MotionBlurAmount", 0.0)
                        safeSet(settings, "bOverride_AmbientOcclusionIntensity", true)
                        safeSet(settings, "AmbientOcclusionIntensity", 0.0)
                        safeSet(settings, "bOverride_LensFlareIntensity", true)
                        safeSet(settings, "LensFlareIntensity", 0.0)
                        safeSet(settings, "bOverride_ScreenSpaceReflectionIntensity", true)
                        safeSet(settings, "ScreenSpaceReflectionIntensity", 0.0)
                        count = count + 1
                    end
                end
            end
            log("Optimized " .. tostring(count) .. " PostProcessVolumes.")
        end
    end)

    log("Done! (F8 = re-apply, F9 = toggle FPS counter)")
end

-- Apply automatically on map load / player spawn (delayed so it runs AFTER game Blueprints)
pcall(function()
    RegisterHook("/Script/Engine.PlayerController:ClientRestart", function()
        ExecuteWithDelay(2000, function()
            ExecuteInGameThread(function()
                applyPotatoTweaks()
            end)
        end)
    end)
end)

-- Also apply when a new PlayerController is created (catches main menu & lobby transitions)
pcall(function()
    NotifyOnNewObject("/Script/Engine.PlayerController", function()
        ExecuteWithDelay(2500, function()
            ExecuteInGameThread(function()
                applyPotatoTweaks()
            end)
        end)
    end)
end)

-- F8: Re-apply potato tweaks manually
pcall(function()
    RegisterKeyBind(Key.F8, function()
        ExecuteInGameThread(function()
            applyPotatoTweaks()
        end)
    end)
end)

-- F9: Toggle FPS counter
pcall(function()
    RegisterKeyBind(Key.F9, function()
        ExecuteInGameThread(function()
            runConsoleCommand("stat fps")
        end)
    end)
end)

log("Loaded! Tweaks apply automatically on map load (F8 = re-apply, F9 = toggle FPS).")

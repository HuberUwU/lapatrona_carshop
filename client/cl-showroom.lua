-- Showroom (Galeri) işlemleri için client-side fonksiyonları

-- Araç sınıfı tabanlı fallback fonksiyonu - istatistikler her zaman render edilsin
local function DealershipClassFallback(model)
    local hash = joaat(model or "adder")
    if not IsModelInCdimage(hash) then
        return { brake = 3, handling = 5, topSpeed = 120, power = 5, torque = 5 }
    end
    
    local class = GetVehicleClassFromName(hash)
    local presets = {
        [0]={h=5,b=3,p=5,t=5,s=120},[1]={h=5,b=3,p=5,t=5,s=120},[2]={h=6,b=4,p=6,t=6,s=130},
        [3]={h=7,b=5,p=6,t=6,s=140},[4]={h=7,b=5,p=6,t=6,s=140},[5]={h=8,b=6,p=7,t=7,s=160},
        [6]={h=9,b=7,p=8,t=8,s=190},[7]={h=9,b=7,p=8,t=8,s=200},[8]={h=4,b=4,p=4,t=4,s=110},
        [9]={h=4,b=4,p=4,t=4,s=90}, [10]={h=3,b=3,p=3,t=3,s=80}, [11]={h=4,b=4,p=4,t=4,s=85},
        [12]={h=3,b=3,p=3,t=3,s=75}, [13]={h=2,b=2,p=2,t=2,s=25}, [14]={h=1,b=1,p=1,t=1,s=40},
        [15]={h=1,b=1,p=1,t=1,s=160},[16]={h=1,b=1,p=1,s=350,t=1},[17]={h=3,b=3,p=3,t=3,s=60},
        [18]={h=3,b=3,p=3,t=3,s=80}, [19]={h=2,b=2,p=2,t=2,s=50}, [20]={h=3,b=3,p=3,t=3,s=65},
        [21]={h=1,b=1,p=1,t=1,s=10},
    }
    
    local preset = presets[class] or {h=5,b=5,p=5,t=5,s=120}
    if Config.SpeedUnit == "kph" then 
        preset.s = math.ceil(preset.s * 1.60934) 
    end
    
    return { brake = preset.b, handling = preset.h, topSpeed = preset.s, power = preset.p, torque = preset.t }
end

-- Global değişkenler
if not Globals then Globals = {} end

local showroomCamera = nil
local showroomVehicle = nil
local currentHeading = 120.0
local currentColor = 1
local switchingVehicle = false
local currentCameraPosition = 1

Globals.CurrentDealership = nil

-- Showroom erişim kontrolü
function IsShowroomAccessAllowed(dealershipId)
    local dealership = Config.DealershipLocations[dealershipId]
    if not dealership then
        return false
    end
    
    -- Job whitelist kontrolü
    if dealership.showroomJobWhitelist and next(dealership.showroomJobWhitelist) then
        local playerJob = Framework.Client.GetPlayerJob()
        if not playerJob then
            DebugPrint("Framework.Client.GetPlayerJob() returned nil", "warning")
            return false
        end
        
        DebugPrint("Got player job information", "debug", playerJob)
        
        local allowedGrades = dealership.showroomJobWhitelist[playerJob.name]
        if allowedGrades then
            local playerGrade = tonumber(playerJob.grade) or 0
            if IsItemInList(allowedGrades, playerGrade) then
                return true
            end
        end
    end
    
    -- Gang whitelist kontrolü (sadece QBCore/Qbox için)
    if Config.Framework == "QBCore" or Config.Framework == "Qbox" then
        if dealership.showroomGangWhitelist and next(dealership.showroomGangWhitelist) then
            local playerGang = Framework.Client.GetPlayerGang()
            if not playerGang then
                DebugPrint("Framework.Client.GetPlayerGang() returned nil", "warning")
                return false
            end
            
            DebugPrint("Got player gang information", "debug", playerGang)
            
            local allowedGrades = dealership.showroomGangWhitelist[playerGang.name]
            if allowedGrades then
                local playerGrade = tonumber(playerGang.grade) or 0
                if IsItemInList(allowedGrades, playerGrade) then
                    return true
                end
            end
        end
    end
    
    -- Eğer whitelist yok veya eşleşme yok ise, genel erişim var mı kontrol et
    if not (dealership.showroomJobWhitelist and next(dealership.showroomJobWhitelist)) and
       not (dealership.showroomGangWhitelist and next(dealership.showroomGangWhitelist)) then
        return true
    end
    
    return false
end

-- Society bilgilerini al
local function GetSocietyInfo(dealershipId)
    local societies = {}
    local dealership = Config.DealershipLocations[dealershipId]
    
    -- Job society kontrolü
    if dealership.societyPurchaseJobWhitelist then
        local playerJob = Framework.Client.GetPlayerJob()
        if not playerJob then
            DebugPrint("Framework.Client.GetPlayerJob() returned nil", "warning")
            return false
        end
        
        DebugPrint("Got player job information", "debug", playerJob)
        
        local allowedGrades = dealership.societyPurchaseJobWhitelist[playerJob.name]
        if allowedGrades then
            local playerGrade = tonumber(playerJob.grade) or 0
            if IsItemInList(allowedGrades, playerGrade) then
                local societyBalance = Framework.Client.GetSocietyBalance(playerJob.name, "job")
                societies[#societies + 1] = {
                    name = playerJob.name,
                    label = playerJob.label,
                    balance = societyBalance,
                    type = "job"
                }
            end
        end
    end
    
    -- Gang society kontrolü (sadece QBCore/Qbox için)
    if Config.Framework == "QBCore" or Config.Framework == "Qbox" then
        if dealership.societyPurchaseGangWhitelist then
            local playerGang = Framework.Client.GetPlayerGang()
            if not playerGang then
                DebugPrint("Framework.Client.GetPlayerGang() returned nil", "warning")
                return false
            end
            
            DebugPrint("Got player gang information", "debug", playerGang)
            
            local allowedGrades = dealership.societyPurchaseGangWhitelist[playerGang.name]
            if allowedGrades then
                local playerGrade = tonumber(playerGang.grade) or 0
                if IsItemInList(allowedGrades, playerGrade) then
                    local societyBalance = Framework.Client.GetSocietyBalance(playerGang.name, "gang")
                    societies[#societies + 1] = {
                        name = playerGang.name,
                        label = playerGang.label,
                        balance = societyBalance,
                        type = "gang"
                    }
                end
            end
        end
    end
    
    return societies
end

-- Showroom açma event'i
RegisterNetEvent("jg-dealerships:client:open-showroom", function(dealershipId, defaultVehicle, defaultColor)
    -- Eğer zaten showroom'da ise veya test sürüşte ise çıkış yap
    if Globals.CurrentDealership or Globals.IsTestDriving then
        return
    end
    
    Globals.CurrentDealership = dealershipId
    local playerPed = cache.ped
    local playerCoords = GetEntityCoords(playerPed)
    
    -- Araçta ise hata ver
    if IsPedInAnyVehicle(playerPed, true) then
        Globals.CurrentDealership = nil
        Framework.Client.Notify(Locale.errorExitVehicle, "error")
        return
    end
    
    -- Showroom ön kontrol
    if not ShowroomPreCheck(dealershipId) then
        DebugPrint("jg-dealerships:client:showroom-pre-check failed", "debug")
        Globals.CurrentDealership = nil
        return
    end
    
    local dealership = Config.DealershipLocations[dealershipId]
    
    -- Kamera koordinatları kontrolü
    if not dealership.camera or not dealership.camera.coords or dealership.camera.coords == "" then
        Globals.CurrentDealership = nil
        DebugPrint("You are missing camera coords in your config.lua for " .. dealershipId, "warning")
        Framework.Client.Notify("You are missing camera coords in your config.lua for " .. dealershipId, "error")
        return
    end
    
    CreateThread(function()
        -- Ekranı karart
        DoScreenFadeOut(500)
        Wait(500)
        
        -- Sunucuda showroom'a giriş yap
        local showroomData = lib.callback.await("jg-dealerships:server:enter-showroom", false, 
                                                 dealershipId, dealership, playerCoords)
        
        if not showroomData then
            Globals.CurrentDealership = nil
            DoScreenFadeIn(0)
            return
        end
        
        -- Araç verilerini hazırla
        local vehicles = {}
        for _, vehicleData in ipairs(showroomData.vehicles) do
            vehicles[#vehicles + 1] = {
                id = vehicleData.id,
                spawn_code = vehicleData.spawn_code,
                brand = vehicleData.brand,
                model = vehicleData.model,
                price = vehicleData.price,
                stock = vehicleData.stock,
                category = vehicleData.category
            }
        end
        
        local cameraCoords = dealership.camera.coords
        local cameraPositions = dealership.camera.positions
        local societyInfo = GetSocietyInfo(dealershipId)
        
        -- Çarpışma yüklenene kadar bekle
        lib.waitFor(function()
            return not IsEntityWaitingForWorldCollision(playerPed) and HasCollisionLoadedAroundEntity(playerPed) or nil
        end, nil, 5000)
        
        -- Kamera ayarları
        local radianHeading = math.rad(cameraCoords.w)
        local camDistance = cameraPositions[1] * math.sin(radianHeading)
        local camDistanceY = cameraPositions[1] * math.cos(radianHeading)
        
        currentHeading = cameraCoords.w + 215.0
        
        -- Showroom kamerası oluştur
        showroomCamera = CreateCamWithParams("DEFAULT_SCRIPTED_CAMERA", 
                                             cameraCoords.x + camDistance,
                                             cameraCoords.y - camDistanceY,
                                             cameraCoords.z + 1.5,
                                             0.0, 0.0, cameraCoords.w, 0.0, false, 0)
        
        SetCamActive(showroomCamera, true)
        SetCamFov(showroomCamera, 60.0)
        RenderScriptCams(true, true, 1, true, true)
        
        -- Oyuncuyu gizle ve HUD'ı kapat
        SetEntityVisible(playerPed, false, false)
        Framework.Client.ToggleHud(false)
        
        -- Ekranı aç
        DoScreenFadeIn(500)
        
        -- NUI Focus aç (cl-main.lua'daki fonksiyonu kullan)
        pcall(function() SetNuiFocus(true, true) end)
        pcall(function() SetNuiFocusKeepInput(false) end)
        
        -- Showroom arayüzünü göster
        SendNUIMessage({
            type = "showShowroom",
            shopType = dealership.type,
            vehicles = vehicles,
            defaultVehicle = defaultVehicle,
            defaultColor = defaultColor,
            categories = dealership.categories,
            dealershipId = dealershipId,
            playerBalances = GetPlayerBalances(dealershipId),
            societies = societyInfo,
            jgGaragesRunning = GetResourceState("jg-advancedgarages") == "started",
            enablePurchase = not dealership.disableShowroomPurchase,
            enableTestDrive = dealership.enableTestDrive,
            financeEnabled = dealership.enableFinance and showroomData.financeAllowed,
            locale = Locale,
            config = Config
        })
    end)
end)

-- Showroom'dan çıkış
function ExitShowroom()
    if not Globals.CurrentDealership then
        return
    end
    
    -- Sunucuda showroom'dan çıkış yap
    local success = lib.callback.await("jg-dealerships:server:exit-showroom", false, Globals.CurrentDealership)
    if not success then
        DebugPrint("jg-dealerships:server:exit-showroom failed", "warning")
        return
    end
    
    -- Oyuncuyu görünür yap ve HUD'ı aç
    SetEntityVisible(cache.ped, true, false)
    Framework.Client.ToggleHud(true)
    
    -- Showroom aracını sil
    if showroomVehicle then
        DeleteEntity(showroomVehicle)
        showroomVehicle = nil
    end
    
    -- Kamerayı kapat
    if showroomCamera and IsCamActive(showroomCamera) then
        RenderScriptCams(false, false, 0, true, false)
        DestroyCam(showroomCamera, true)
    end
    
    -- Değişkenleri sıfırla
    showroomCamera = nil
    currentHeading = 120.0
    currentCameraPosition = 1
    Globals.CurrentDealership = nil
end

-- Araç rengi değiştirme callback'i
RegisterNUICallback("change-color", function(data, callback)
    if showroomVehicle then
        currentColor = data.color
        SetVehicleColour(showroomVehicle, data.color)
    end
    callback(true)
end)

-- Araç değiştirme callback'i
RegisterNUICallback("switch-vehicle", function(data, callback)
    if not Globals.CurrentDealership or not showroomCamera then
        return callback({ error = true })
    end
    
    if switchingVehicle then
        return callback({ error = true })
    end
    
    local dealership = Config.DealershipLocations[Globals.CurrentDealership]
    
    CreateThread(function()
        switchingVehicle = true
        local cameraCoords = dealership.camera.coords
        local spawnCode = data.spawnCode
        
        -- Mevcut aracı sil
        if showroomVehicle then
            DeleteEntity(showroomVehicle)
        end
        
        local vehicleHash = ConvertModelToHash(spawnCode)
        
        -- Model geçerliliği kontrolü
        if not IsModelValid(vehicleHash) then
            DebugPrint("Vehicle does not exist. Please contact an admin! Vehicle: " .. vehicleHash .. 
                      " returned false with IsModelValid", "warning")
            Framework.Client.Notify("Vehicle does not exist. Please contact an admin!", "error")
            switchingVehicle = false
            return callback({ error = true })
        end
        
        -- Model'i yükle
        lib.requestModel(vehicleHash, 60000)
        
        -- Yeni aracı oluştur
        showroomVehicle = CreateVehicle(vehicleHash, cameraCoords.x, cameraCoords.y, cameraCoords.z, 
                                        currentHeading, false, false)
        
        SetModelAsNoLongerNeeded(vehicleHash)
        SetEntityHeading(showroomVehicle, currentHeading)
        FreezeEntityPosition(showroomVehicle, true)
        SetEntityCollision(showroomVehicle, false, true)
        SetVehicleColour(showroomVehicle, currentColor)
        
        -- Kamerayı araca odakla
        local vehicleCoords = GetEntityCoords(showroomVehicle)
        PointCamAtCoord(showroomCamera, vehicleCoords.x, vehicleCoords.y, vehicleCoords.z)
        RenderScriptCams(true, true, 1, true, true)
        
        switchingVehicle = false
        callback(true)
    end)
end)

-- Showroom'dan çıkış callback'i
RegisterNUICallback("exit-showroom", function(data, callback)
    DoScreenFadeOut(500)
    Wait(500)
    ExitShowroom()
    DoScreenFadeIn(500)
    callback(true)
end)

-- Aracı sola çevirme callback'i
RegisterNUICallback("veh-left", function(data, callback)
    if not showroomVehicle then
        return callback(false)
    end
    
    currentHeading = GetEntityHeading(showroomVehicle) - 10
    SetEntityHeading(showroomVehicle, currentHeading)
    callback(true)
end)

-- Aracı sağa çevirme callback'i
RegisterNUICallback("veh-right", function(data, callback)
    if not showroomVehicle then
        return callback(false)
    end
    
    currentHeading = GetEntityHeading(showroomVehicle) + 10
    SetEntityHeading(showroomVehicle, currentHeading)
    callback(true)
end)

-- Kamera görünüm değiştirme callback'i
RegisterNUICallback("change-cam-view", function(data, callback)
    if not Globals.CurrentDealership or not showroomCamera then
        return callback(false)
    end
    
    local dealership = Config.DealershipLocations[Globals.CurrentDealership]
    local cameraPositions = dealership.camera.positions
    local cameraCoords = dealership.camera.coords
    
    -- Sonraki kamera pozisyonuna geç
    currentCameraPosition = currentCameraPosition + 1
    if currentCameraPosition > 4 then
        currentCameraPosition = 1
    end
    
    local distance = cameraPositions[currentCameraPosition]
    local radianHeading = math.rad(cameraCoords.w)
    local camX = distance * math.sin(radianHeading)
    local camY = distance * math.cos(radianHeading)
    
    -- Kamera pozisyonunu güncelle
    SetCamCoord(showroomCamera, 
                cameraCoords.x + camX,
                cameraCoords.y - camY,
                cameraCoords.z + 1 + (cameraPositions[currentCameraPosition] / 10))
    
    callback(true)
end)

-- Araç istatistikleri alma callback'i
RegisterNUICallback("get-model-stats", function(data, callback)
    local vehicleModel = data and data.vehicle or nil
    
    if not vehicleModel or vehicleModel == "" or not IsModelInCdimage(joaat(vehicleModel)) then
        if Globals and Globals.__LastShowroomSpawnCode then
            vehicleModel = Globals.__LastShowroomSpawnCode
        end
    end
    
    local stats
    local success = pcall(function()
        stats = Framework.Client.GetVehicleStats(vehicleModel)
    end)
    
    -- Eğer istatistik alınamadı veya boş ise fallback kullan
    if not success or not stats or (
        (stats.brake or 0) == 0 and (stats.handling or 0) == 0 and
        (stats.topSpeed or 0) == 0 and (stats.power or 0) == 0 and (stats.torque or 0) == 0
    ) then
        stats = DealershipClassFallback(vehicleModel)
    end
    
    callback(stats)
end)

-- Resource stop temizliği
AddEventHandler("onResourceStop", function(resourceName)
    if GetCurrentResourceName() == resourceName then
        if Globals.CurrentDealership then
            local dealership = Config.DealershipLocations[Globals.CurrentDealership]
            
            -- Bucket'tan çık
            TriggerServerEvent("jg-dealerships:server:exit-bucket")
            
            -- Oyuncuyu görünür yap ve konumunu ayarla
            SetEntityVisible(cache.ped, true, false)
            SetEntityCoords(cache.ped, 
                           dealership.openShowroom.coords.x,
                           dealership.openShowroom.coords.y,
                           dealership.openShowroom.coords.z,
                           false, false, false, false)
            FreezeEntityPosition(cache.ped, false)
            
            -- Showroom aracını sil
            if showroomVehicle then
                DeleteEntity(showroomVehicle)
            end
            
            -- HUD'ı aç
            Framework.Client.ToggleHud(true)
        end
    end
end)

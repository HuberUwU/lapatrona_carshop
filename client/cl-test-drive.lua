-- Test sürüşü işlemleri için client-side fonksiyonları

local currentDealership = nil
local testDriveVehicle = nil

-- Test sürüşünü sonlandırır
local function FinishTestDrive()
    if not Globals.IsTestDriving or not testDriveVehicle or not currentDealership then
        return false
    end
    
    Globals.IsTestDriving = false
    
    -- Ekranı karart
    DoScreenFadeOut(500)
    Wait(500)
    
    -- Araç plakasını al ve anahtarları kaldır
    local vehiclePlate = Framework.Client.GetPlate(testDriveVehicle)
    if vehiclePlate then
        Framework.Client.VehicleRemoveKeys(vehiclePlate, testDriveVehicle, "testDrive")
    end
    
    testDriveVehicle = nil
    
    -- Sunucuda test sürüşünü sonlandır
    local testDriveData = lib.callback.await("jg-dealerships:server:finish-test-drive", false)
    
    -- Showroom'a geri dön
    TriggerEvent("jg-dealerships:client:open-showroom", 
                testDriveData.dealershipId, 
                testDriveData.vehicleModel, 
                testDriveData.vehicleColour)
end

-- Test sürüşü kontrol döngüsü
local function StartTestDriveLoop()
    CreateThread(function()
        while Globals.IsTestDriving do
            -- Araçtan çıkarsa test sürüşünü sonlandır
            if not cache.vehicle then
                FinishTestDrive()
                break
            end
            
            -- Test sürüşü sırasında silahları devre dışı bırak
            SetPlayerCanDoDriveBy(cache.ped, false)
            DisablePlayerFiring(cache.ped, true)
            DisableControlAction(0, 140, true) -- R key (melee light attack)
            
            Wait(0)
        end
    end)
end

-- Test sürüşünü başlatır
local function StartTestDrive(dealershipId, vehicleModel, vehicleColor)
    local dealership = Config.DealershipLocations[dealershipId]
    currentDealership = dealership
    
    local testDriveSpawn = dealership.testDriveSpawn
    
    -- Test sürüşü aktif değilse iptal et
    if not dealership.enableTestDrive then
        return false
    end
    
    -- Araç etiketini al
    local vehicleLabel = Framework.Client.GetVehicleLabel(vehicleModel)
    
    -- Test sürüşü plakası oluştur
    local testPlate = lib.callback.await("jg-dealerships:server:vehicle-generate-plate", false, 
                                        Config.TestDrivePlate, false)
    
    -- Spawn koordinatlarını bul
    local spawnCoords = FindVehicleSpawnCoords(dealership.testDriveSpawn)
    
    -- Showroom'dan çık
    ExitShowroom()
    
    local vehicle = nil
    local netId = nil
    local serverSpawned = false
    
    -- Client tarafında araç spawn et (eğer server spawning devre dışıysa)
    if not Config.SpawnVehiclesWithServerSetter then
        local properties = {
            plate = testPlate,
            colour = vehicleColor
        }
        
        vehicle = SpawnVehicleClient(0, vehicleModel, testPlate, spawnCoords, true, properties, "testDrive")
        
        if not vehicle then
            return false
        end
        
        netId = VehToNet(vehicle)
    end
    
    -- Sunucuda test sürüşünü başlat
    local success, serverNetId = lib.callback.await("jg-dealerships:server:start-test-drive", false,
                                                    dealershipId, spawnCoords, netId, vehicleModel, 
                                                    vehicleLabel, testPlate, vehicleColor)
    
    netId = serverNetId
    serverSpawned = success
    
    -- Server spawning kullanılıyorsa aracı al
    if serverNetId then
        local serverVehicle = NetToVeh(serverNetId)
        if serverVehicle then
            vehicle = serverVehicle
        end
    end
    
    -- Başarısızsa aracı sil ve çık
    if not serverSpawned then
        if vehicle then
            JGDeleteVehicle(vehicle)
        end
        return false
    end
    
    -- Server spawning kullanılıyor ama araç yok ise hata
    if Config.SpawnVehiclesWithServerSetter and not vehicle then
        print("^1[ERROR] There was a problem spawning in your vehicle")
        return false
    end
    
    -- Test sürüşü başlat
    Globals.IsTestDriving = true
    testDriveVehicle = vehicle
    
    -- NUI'yi kapat
    SetNuiFocus(false, false)
    
    -- Test sürüşü HUD'ını göster
    SendNUIMessage({
        type = "testDriveHud",
        time = Config.TestDriveTimeSeconds or 60,
        locale = Locale,
        config = Config
    })
    
    -- Config event'i tetikle
    TriggerEvent("jg-dealerships:client:start-test-drive:config", vehicle, Framework.Client.GetPlate(vehicle))
    
    -- Ekranı aç
    DoScreenFadeIn(500)
    
    -- Test sürüşü kontrol döngüsünü başlat
    CreateThread(function()
        Wait(2500)
        StartTestDriveLoop()
    end)
    
    return true
end

-- Test sürüşünü sonlandırma callback'i
RegisterNUICallback("finish-test-drive", function(data, callback)
    FinishTestDrive()
    callback(true)
end)

-- Test sürüşünü başlatma callback'i
RegisterNUICallback("test-drive", function(data, callback)
    -- Ekranı karart
    DoScreenFadeOut(500)
    Wait(500)
    
    -- Test sürüşünü başlat
    local success = StartTestDrive(data.dealershipId, data.vehicle, data.color)
    
    if not success then
        DoScreenFadeIn(0)
        return callback({ error = true })
    end
    
    callback(true)
end)

-- Resource stop temizliği
AddEventHandler("onResourceStop", function(resourceName)
    if GetCurrentResourceName() == resourceName then
        if Globals.IsTestDriving then
            -- Bucket'tan çık
            TriggerServerEvent("jg-dealerships:server:exit-bucket")
            
            -- Test sürüşü aracını sil
            if cache.vehicle then
                DeleteEntity(cache.vehicle)
            end
        end
    end
end)

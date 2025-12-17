-- Test sürüşü session verileri (oyuncu identifier -> session data)
local testDriveSessions = {}

-- Test sürüşü başlatma
lib.callback.register("jg-dealerships:server:start-test-drive", function(source, dealershipId, spawnCoords, existingNetworkId, vehicleModel, vehicleName, plateText, vehicleColour)
    local vehicle = existingNetworkId and NetworkGetEntityFromNetworkId(existingNetworkId) or nil
    local playerPed = GetPlayerPed(source)
    local playerIdentifier = Framework.Server.GetPlayerIdentifier(source)
    
    if not playerIdentifier then
        return false
    end
    
    -- Server-side spawn kullanılıyorsa araçı spawn et
    if Config.SpawnVehiclesWithServerSetter then
        local putPlayerInVehicle = not Config.DoNotSpawnInsideVehicle
        local vehicleProps = {
            plate = plateText,
            colour = vehicleColour
        }
        
        local networkId, spawnedVehicle = SpawnVehicleServer(
            source,
            0,
            vehicleModel,
            plateText,
            spawnCoords,
            putPlayerInVehicle,
            vehicleProps,
            "testDrive"
        )
        
        vehicle = spawnedVehicle
        existingNetworkId = networkId
    end
    
    -- Araç spawn edilemedi ise hata ver
    if not vehicle or vehicle == 0 or not existingNetworkId then
        Framework.Server.Notify(source, "Could not spawn vehicle", "error")
        return false
    end
    
    local originalBucket = 0
    local useRoutingBucket = not Config.TestDriveNotInBucket
    
    -- Routing bucket ayarları
    if useRoutingBucket then
        if Config.ReturnToPreviousRoutingBucket then
            originalBucket = GetPlayerRoutingBucket(source)
        end
        
        -- Rastgele bucket oluştur ve oyuncu ile aracı aynı bucket'a koy
        local randomBucket = math.random(100, 999)
        SetPlayerRoutingBucket(source, randomBucket)
        SetEntityRoutingBucket(vehicle, randomBucket)
    end
    
    -- Test sürüşü session verilerini kaydet
    testDriveSessions[playerIdentifier] = {
        dealershipId = dealershipId,
        originalBucket = originalBucket,
        originalCoords = GetEntityCoords(playerPed),
        vehicleNetId = existingNetworkId,
        vehicleModel = vehicleModel,
        vehicleColour = vehicleColour
    }
    
    -- Webhook bildirimini gönder
    SendWebhook(source, Webhooks.TestDrive, "New Test Drive", "success", {
        {key = "Vehicle", value = vehicleName},
        {key = "Dealership", value = dealershipId},
        {key = "Plate", value = plateText}
    })
    
    return true, existingNetworkId
end)

-- Test sürüşü bitirme
lib.callback.register("jg-dealerships:server:finish-test-drive", function(source)
    local playerIdentifier = Framework.Server.GetPlayerIdentifier(source)
    if not playerIdentifier then
        DebugPrint("jg-dealerships:server:finish-test-drive: no identifier found for player " .. source, "warning")
        return false
    end
    
    local sessionData = testDriveSessions[playerIdentifier]
    if not sessionData then
        DebugPrint("jg-dealerships:server:finish-test-drive: no test drive session found for player " .. source, "warning")
        return false
    end
    
    -- Aracı network ID'den al
    local vehicle = NetworkGetEntityFromNetworkId(sessionData.vehicleNetId)
    
    -- Aracın hızını sıfırla
    SetEntityVelocity(vehicle, 0, 0, 0)
    
    -- Araçtaki tüm oyuncuları çıkar
    for seatIndex = -1, 5 do
        local ped = GetPedInVehicleSeat(vehicle, seatIndex)
        if ped then
            TaskLeaveVehicle(ped, vehicle, 0)
        end
    end
    
    -- Aracı kilitle
    SetVehicleDoorsLocked(vehicle, 2)
    
    -- Oyuncuyu dealership girişine ışınla
    local playerPed = GetPlayerPed(source)
    local dealershipConfig = Config.DealershipLocations[sessionData.dealershipId]
    local showroomCoords = dealershipConfig.openShowroom.coords
    
    -- Aracı sil
    JGDeleteVehicle(vehicle)
    
    -- Oyuncuyu showroom girişine ışınla
    SetEntityCoords(
        playerPed,
        showroomCoords.x,
        showroomCoords.y,
        showroomCoords.z,
        false, false, false, false
    )
    
    -- Kısa bir bekleme süresi
    Wait(500)
    
    -- Routing bucket'ı geri yükle (eğer kullanılıyorsa)
    if not Config.TestDriveNotInBucket then
        SetPlayerRoutingBucket(source, sessionData.originalBucket)
    end
    
    -- Session verisini temizle
    testDriveSessions[playerIdentifier] = nil
    
    return sessionData
end)

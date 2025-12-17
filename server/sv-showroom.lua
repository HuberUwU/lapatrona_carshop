-- Showroom session verileri (oyuncu identifier -> session data)
local showroomSessions = {}

-- Showroom cache verileri (dealership -> vehicles)
local showroomCache = {}

-- Bayi showroom cache'ini güncelle
function UpdateDealershipShowroomCache(dealershipId)
    local dealershipConfig = Config.DealershipLocations[dealershipId]
    if not dealershipConfig then
        return false
    end
    
    -- Kategorileri kontrol et
    if not dealershipConfig.categories or #dealershipConfig.categories == 0 then
        showroomCache[dealershipId] = {}
        return
    end
    
    -- Bayi stokundaki araçları çek
    local query = [[
        SELECT vehicle.*, stock.stock as stock, stock.price as price 
        FROM dealership_vehicles vehicle 
        INNER JOIN dealership_stock stock ON vehicle.spawn_code = stock.vehicle 
        INNER JOIN dealership_data dealership ON stock.dealership = dealership.name 
        WHERE vehicle.category IN (?) AND (dealership.name = ?) 
        ORDER BY vehicle.spawn_code ASC
    ]]
    
    local vehicles = MySQL.query.await(query, {dealershipConfig.categories, dealershipId})
    showroomCache[dealershipId] = vehicles
end

-- Tüm bayilerin showroom cache'ini güncelle
function UpdateAllDealershipsShowroomCache()
    for dealershipId, _ in pairs(Config.DealershipLocations) do
        UpdateDealershipShowroomCache(dealershipId)
    end
end

-- Showroom'a giriş
lib.callback.register("jg-dealerships:server:enter-showroom", function(source, dealershipId, showroomConfig, originalCoords)
    local playerIdentifier = Framework.Server.GetPlayerIdentifier(source)
    if not playerIdentifier then
        DebugPrint("jg-dealerships:server:enter-showroom: no identifier found for player " .. source, "warning")
        return false
    end
    
    local playerPed = GetPlayerPed(source)
    local cameraCoords = showroomConfig.camera.coords
    
    -- Orijinal routing bucket'ı kaydet
    local originalBucket = 0
    if Config.ReturnToPreviousRoutingBucket then
        originalBucket = GetPlayerRoutingBucket(source)
    end
    
    -- Session verisini kaydet
    showroomSessions[playerIdentifier] = {
        dealership = dealershipId,
        originalBucket = originalBucket,
        originalCoords = originalCoords
    }
    
    -- Rastgele routing bucket oluştur
    local randomBucket = math.random(100, 999)
    SetPlayerRoutingBucket(source, randomBucket)
    
    -- Oyuncuyu showroom kamerasının konumuna ışınla
    SetEntityCoords(playerPed, cameraCoords.x, cameraCoords.y, cameraCoords.z, false, false, false, false)
    ClearPedTasksImmediately(playerPed)
    FreezeEntityPosition(playerPed, true)
    
    -- Showroom cache'ini güncelle (eğer yoksa)
    if not showroomCache[dealershipId] then
        UpdateDealershipShowroomCache(dealershipId)
    end
    
    -- Oyuncunun finansmanlı araç sayısını kontrol et
    local financeQuery = string.format(
        "SELECT COUNT(*) as total FROM %s WHERE financed = 1 AND %s = ?",
        Framework.VehiclesTable,
        Framework.PlayerId
    )
    
    local financedCount = MySQL.scalar.await(financeQuery, {playerIdentifier})
    local maxFinanced = Config.MaxFinancedVehiclesPerPlayer or 999999
    
    return {
        vehicles = showroomCache[dealershipId],
        financeAllowed = financedCount < maxFinanced
    }
end)

-- Showroom'dan çıkış
lib.callback.register("jg-dealerships:server:exit-showroom", function(source, dealershipId)
    local playerIdentifier = Framework.Server.GetPlayerIdentifier(source)
    if not playerIdentifier then
        DebugPrint("jg-dealerships:server:exit-showroom: no identifier found for player " .. source, "warning")
        return false
    end
    
    local playerPed = GetPlayerPed(source)
    local sessionData = showroomSessions[playerIdentifier]
    
    -- Session verisi varsa orijinal konuma döndür
    if sessionData then
        local originalCoords = sessionData.originalCoords
        
        -- Orijinal routing bucket'a döndür
        SetPlayerRoutingBucket(source, sessionData.originalBucket)
        
        -- Orijinal konuma ışınla
        SetEntityCoords(playerPed, originalCoords.x, originalCoords.y, originalCoords.z, false, false, false, false)
    elseif dealershipId then
        -- Session verisi yoksa ama dealership ID varsa, dealership girişine döndür
        SetPlayerRoutingBucket(source, 0)
        
        local dealershipConfig = Config.DealershipLocations[dealershipId]
        local showroomCoords = dealershipConfig.openShowroom.coords
        
        SetEntityCoords(playerPed, showroomCoords.x, showroomCoords.y, showroomCoords.z, false, false, false, false)
    end
    
    -- Oyuncuyu serbest bırak
    FreezeEntityPosition(playerPed, false)
    ClearPedTasksImmediately(playerPed)
    
    -- Session verisini temizle
    showroomSessions[playerIdentifier] = nil
    
    return true
end)

-- Showroom araç verisi al
lib.callback.register("jg-dealerships:server:get-showroom-vehicle-data", function(source, dealershipId, vehicleCode)
    return MySQL.single.await(
        "SELECT * FROM dealership_stock WHERE vehicle = ? AND dealership = ?",
        {vehicleCode, dealershipId}
    )
end)

-- Random seed başlatma
math.randomseed(os.time())

-- UUID oluşturma fonksiyonu
function GenerateUuid()
    local template = "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx"
    
    return string.gsub(template, "[xy]", function(c)
        local v
        if c == "x" then
            v = math.random(0, 15)
        else
            v = math.random(8, 11)
        end
        return string.format("%x", v)
    end)
end

-- Yakındaki oyuncuları bulma fonksiyonu
function GetNearbyPlayers(sourcePlayerId, coords, distance, includeSelf)
    local nearbyPlayers = lib.getNearbyPlayers(coords, distance)
    local result = {}
    
    for _, player in ipairs(nearbyPlayers) do
        -- Kendini dahil etme seçeneği
        if not includeSelf and sourcePlayerId == player.id then
            goto continue
        end
        
        local playerInfo = {
            id = player.id,
            identifier = Framework.Server.GetPlayerIdentifier(player.id),
            name = nil
        }
        
        -- Oyuncu bilgilerini al
        local playerData = Framework.Server.GetPlayerInfo(player.id)
        if playerData then
            playerInfo.name = playerData.name
        end
        
        table.insert(result, playerInfo)
        
        ::continue::
    end
    
    DebugPrint(string.format("Found %s nearby players", #result), "debug", result)
    return result
end

-- En yakın bayi lokasyonunu bulma fonksiyonu
function GetCurrentDealershipLocation(playerCoords)
    local closestDealership = nil
    local closestDistance = -1
    
    -- Tüm bayi lokasyonlarını kontrol et
    for dealershipName, dealershipConfig in pairs(Config.DealershipLocations) do
        local showroomCoords = dealershipConfig.openShowroom.coords
        local dealershipPosition = vector3(showroomCoords.x, showroomCoords.y, showroomCoords.z)
        local distance = #(playerCoords - dealershipPosition)
        
        -- En yakın olanı bul
        if closestDistance == -1 or distance < closestDistance then
            closestDealership = dealershipName
            closestDistance = distance
        end
    end
    
    return closestDealership, closestDistance
end

-- Routing bucket'tan acil çıkış (restart durumları için)
RegisterNetEvent("jg-dealerships:server:exit-bucket", function()
    local source = source
    SetPlayerRoutingBucket(source, 0)
    print(string.format("Restart: emergency player %s breakout to bucket 0", source))
end)

-- Diğer oyuncuya bildirim gönderme
RegisterNetEvent("jg-dealerships:server:notify-other-player", function(targetPlayerId, ...)
    TriggerClientEvent("jg-dealerships:client:notify", targetPlayerId, ...)
end)

-- Resource başlangıç işlemleri
AddEventHandler("onResourceStart", function(resourceName)
    -- Sadece bu resource için çalıştır
    if GetCurrentResourceName() ~= resourceName then
        return
    end
    
    -- SQL başlatma
    InitSQL()
    
    -- Config'deki tüm bayiler için veritabanı kayıtları oluştur
    for dealershipName, _ in pairs(Config.DealershipLocations) do
        MySQL.insert.await(
            "INSERT IGNORE INTO dealership_data (name, balance) VALUES(?, 0)",
            {dealershipName}
        )
    end
    
    -- Hashkey kolonu kontrolü ve ekleme (geriye uyumluluk için)
    local hashkeyColumnCheck = MySQL.query.await("SHOW COLUMNS FROM dealership_vehicles LIKE 'hashkey'")
    if #hashkeyColumnCheck == 0 then
        MySQL.query.await("ALTER TABLE dealership_vehicles ADD hashkey VARCHAR(100)")
    end
    
    -- Eksik hashkey'leri güncelle
    local vehiclesWithoutHashkey = MySQL.query.await(
        "SELECT spawn_code FROM dealership_vehicles WHERE hashkey IS NULL"
    )
    
    for _, vehicle in pairs(vehiclesWithoutHashkey) do
        local hashkey = GetHashKey(vehicle.spawn_code)
        MySQL.update.await(
            "UPDATE dealership_vehicles SET hashkey = ? WHERE spawn_code = ?",
            {hashkey, vehicle.spawn_code}
        )
    end
    
    -- Önemli thread'leri başlat
    InitFinanceThread()
    InitOrderProcessingThread()
end)

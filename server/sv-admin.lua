-- Admin data cache (5 dakika TTL)
local ADMIN_CACHE = { 
    data = nil, 
    timestamp = 0 
}
local ADMIN_CACHE_TTL = 300 -- saniye

-- Deep clone fonksiyonu
local function DeepClone(tbl)
    if type(tbl) ~= 'table' then 
        return tbl 
    end
    
    local result = {}
    for key, value in pairs(tbl) do
        if type(value) == 'table' then 
            result[key] = DeepClone(value) 
        else 
            result[key] = value 
        end
    end
    return result
end

-- Admin komut kaydı
local adminCommand = Config.DealerAdminCommand or "dealeradmin"

lib.addCommand(adminCommand, false, function(source)
    -- Admin yetkisi kontrolü
    if not Framework.Server.IsAdmin(source) then
        Framework.Server.Notify(source, "INSUFFICIENT_PERMISSIONS", "error")
        DebugPrint("Player " .. source .. " tried to access dealer admin panel without permission", "warning")
        return
    end
    
    TriggerClientEvent("jg-dealerships:client:open-admin", source)
end)

-- Admin verilerini getir
lib.callback.register("jg-dealerships:server:get-admin-data", function(source)
    -- Admin yetkisi kontrolü
    if not Framework.Server.IsAdmin(source) then
        Framework.Server.Notify(source, "INSUFFICIENT_PERMISSIONS", "error")
        DebugPrint("Player " .. source .. " tried to get admin data without permission", "warning")
        return { error = true }
    end
    
    -- Tüm bayi verilerini çek
    local dealerships = MySQL.query.await("SELECT * FROM dealership_data")
    local dealershipList = {}
    
    for _, dealership in pairs(dealerships) do
        local config = Config.DealershipLocations[dealership.name]
        local dealerType = "-"
        local isActive = false
        
        if config then
            dealerType = config.type
            isActive = true
        end
        
        table.insert(dealershipList, {
            name = dealership.name,
            type = dealerType,
            label = dealership.label,
            balance = dealership.balance,
            active = isActive,
            owner_id = dealership.owner_id,
            owner_name = dealership.owner_name,
            config = config
        })
    end
    
    -- Tüm araç verilerini çek
    local query = [[
        SELECT 
            vehicle.spawn_code, 
            MAX(vehicle.brand) AS brand, 
            MAX(vehicle.model) AS model, 
            MAX(vehicle.category) AS category, 
            MAX(vehicle.price) AS price, 
            MAX(vehicle.created_at) AS created_at, 
            IFNULL(CONCAT('[', GROUP_CONCAT(CONCAT('"', dealer.name, '"')), ']'), '[]') as dealers 
        FROM dealership_vehicles vehicle 
        LEFT JOIN dealership_stock stock ON vehicle.spawn_code = stock.vehicle 
        LEFT JOIN dealership_data dealer ON dealer.name = stock.dealership 
        GROUP BY vehicle.spawn_code 
        ORDER BY MAX(vehicle.created_at) DESC
    ]]
    
    local vehicleData = MySQL.query.await(query)
    local vehicleList = {}
    
    for _, vehicle in pairs(vehicleData) do
        table.insert(vehicleList, {
            spawn_code = vehicle.spawn_code,
            brand = vehicle.brand,
            model = vehicle.model,
            category = vehicle.category,
            price = vehicle.price,
            dealerships = json.decode(vehicle.dealers),
            created_at = vehicle.created_at
        })
    end
    
    -- Yakındaki oyuncuları getir
    local playerCoords = GetEntityCoords(GetPlayerPed(source))
    local nearbyPlayers = GetNearbyPlayers(source, playerCoords, 10.0, true)
    
    return {
        vehicles = vehicleList,
        dealerships = dealershipList,
        nearbyPlayers = nearbyPlayers
    }
end)

-- Araç ekle
lib.callback.register("jg-dealerships:server:add-vehicle", function(source, spawnCode, brand, model, category, price, dealerships)
    -- Admin yetkisi kontrolü
    if not Framework.Server.IsAdmin(source) then
        Framework.Server.Notify(source, "INSUFFICIENT_PERMISSIONS", "error")
        DebugPrint("Player " .. source .. " tried to add a vehicle without permission", "warning")
        return { error = true }
    end
    
    -- Spawn code'u temizle
    spawnCode = Trim(spawnCode)
    DebugPrint("Adding vehicle with spawn code: " .. spawnCode .. ", trimmed: " .. spawnCode, "debug")
    
    -- Araç verisini ekle
    MySQL.query.await(
        "INSERT INTO dealership_vehicles (spawn_code, hashkey, brand, model, category, price) VALUES(?, ?, ?, ?, ?, ?)",
        {spawnCode, joaat(spawnCode), brand, model, category, price}
    )
    
    -- Bayi stoklarına ekle
    for _, dealership in ipairs(dealerships) do
        MySQL.query.await(
            "INSERT IGNORE INTO dealership_stock (vehicle, dealership, price) VALUES (?, ?, ?)",
            {spawnCode, dealership, price}
        )
    end
    
    -- Webhook gönder
    SendWebhook(source, Webhooks.Admin, "Admin: Add Vehicle", "success", {
        {key = "Vehicle", value = spawnCode},
        {key = "Name", value = brand .. " " .. model},
        {key = "Category", value = category},
        {key = "Price", value = price},
        {key = "Dealerships", value = #dealerships .. " dealership(s)"}
    })
    
    -- Showroom cache'ini güncelle
    UpdateAllDealershipsShowroomCache()
    
    return true
end)

-- Araç güncelle
lib.callback.register("jg-dealerships:server:update-vehicle", function(source, spawnCode, brand, model, category, price, dealerships, updateStockPrices)
    -- Admin yetkisi kontrolü
    if not Framework.Server.IsAdmin(source) then
        Framework.Server.Notify(source, "INSUFFICIENT_PERMISSIONS", "error")
        DebugPrint("Player " .. source .. " tried to update a vehicle without permission", "warning")
        return { error = true }
    end
    
    spawnCode = Trim(spawnCode)
    DebugPrint("Updating vehicle with spawn code: " .. spawnCode, "debug")
    
    -- Araç bilgilerini güncelle
    MySQL.query.await(
        "UPDATE dealership_vehicles SET brand = ?, model = ?, category = ?, price = ? WHERE spawn_code = ?",
        {brand, model, category, price, spawnCode}
    )
    
    -- Stok bilgilerini güncelle
    if #dealerships > 0 then
        MySQL.query.await(
            "DELETE FROM dealership_stock WHERE vehicle = ? AND dealership NOT IN (?)",
            {spawnCode, dealerships}
        )
    else
        MySQL.query.await(
            "DELETE FROM dealership_stock WHERE vehicle = ?",
            {spawnCode}
        )
    end
    
    -- Yeni stokları ekle
    for _, dealership in ipairs(dealerships) do
        MySQL.query.await(
            "INSERT IGNORE INTO dealership_stock (vehicle, dealership, price) VALUES (?, ?, ?)",
            {spawnCode, dealership, price}
        )
    end
    
    -- Stok fiyatlarını güncelle (eğer istenirse)
    if updateStockPrices then
        MySQL.query.await(
            "UPDATE dealership_stock SET price = ? WHERE vehicle = ?",
            {price, spawnCode}
        )
    end
    
    -- Webhook gönder
    SendWebhook(source, Webhooks.Admin, "Admin: Vehicle Updated", nil, {
        {key = "Vehicle", value = spawnCode},
        {key = "Name", value = brand .. " " .. model},
        {key = "Category", value = category},
        {key = "Price", value = price},
        {key = "Dealerships", value = #dealerships .. " dealership(s)"}
    })
    
    -- Showroom cache'ini güncelle
    UpdateAllDealershipsShowroomCache()
    
    return true
end)

-- Araç sil
lib.callback.register("jg-dealerships:server:delete-vehicle", function(source, spawnCode)
    -- Admin yetkisi kontrolü
    if not Framework.Server.IsAdmin(source) then
        Framework.Server.Notify(source, "INSUFFICIENT_PERMISSIONS", "error")
        DebugPrint("Player " .. source .. " tried to delete a vehicle without permission", "warning")
        return { error = true }
    end
    
    -- İlişkili tüm verileri sil
    MySQL.query.await("DELETE FROM dealership_stock WHERE vehicle = ?", {spawnCode})
    MySQL.query.await("DELETE FROM dealership_sales WHERE vehicle = ?", {spawnCode})
    MySQL.query.await("DELETE FROM dealership_orders WHERE vehicle = ?", {spawnCode})
    MySQL.query.await("DELETE FROM dealership_dispveh WHERE vehicle = ?", {spawnCode})
    MySQL.query.await("DELETE FROM dealership_vehicles WHERE spawn_code = ?", {spawnCode})
    
    -- Webhook gönder
    SendWebhook(source, Webhooks.Admin, "Admin: Vehicle Deleted", "danger", {
        {key = "Vehicle", value = spawnCode}
    })
    
    -- Showroom cache'ini güncelle
    UpdateAllDealershipsShowroomCache()
    
    return true
end)

-- Bayi verisini sil
lib.callback.register("jg-dealerships:server:delete-dealership-data", function(source, dealershipName)
    -- Admin yetkisi kontrolü
    if not Framework.Server.IsAdmin(source) then
        Framework.Server.Notify(source, "INSUFFICIENT_PERMISSIONS", "error")
        DebugPrint("Player " .. source .. " tried to delete a dealership without permission", "warning")
        return { error = true }
    end
    
    -- İlişkili tüm verileri sil
    MySQL.query.await("DELETE FROM dealership_stock WHERE dealership = ?", {dealershipName})
    MySQL.query.await("DELETE FROM dealership_sales WHERE dealership = ?", {dealershipName})
    MySQL.query.await("DELETE FROM dealership_orders WHERE dealership = ?", {dealershipName})
    MySQL.query.await("DELETE FROM dealership_dispveh WHERE dealership = ?", {dealershipName})
    MySQL.query.await("DELETE FROM dealership_data WHERE name = ?", {dealershipName})
    
    -- Webhook gönder
    SendWebhook(source, Webhooks.Admin, "Admin: Dealership Data Deleted", "danger", {
        {key = "Dealership", value = dealershipName}
    })
    
    -- Showroom cache'ini güncelle
    UpdateAllDealershipsShowroomCache()
    
    return true
end)

-- Bayi sahibini değiştir
lib.callback.register("jg-dealerships:server:set-dealership-owner", function(source, dealershipName, playerId)
    -- Admin yetkisi kontrolü
    if not Framework.Server.IsAdmin(source) then
        Framework.Server.Notify(source, "INSUFFICIENT_PERMISSIONS", "error")
        DebugPrint("Player " .. source .. " tried to set a dealership owner without permission", "warning")
        return { error = true }
    end
    
    local targetPlayerId = tonumber(playerId) or 0
    local playerIdentifier = Framework.Server.GetPlayerIdentifier(targetPlayerId)
    
    DebugPrint("Setting dealership owner for " .. dealershipName .. " to " .. (playerIdentifier or "nil"), "debug")
    
    local playerInfo = Framework.Server.GetPlayerInfo(targetPlayerId)
    
    if not playerInfo or not playerIdentifier then
        Framework.Server.Notify(source, "PLAYER_NOT_ONLINE", "error")
        return { error = true }
    end
    
    -- Bayi sahibini güncelle
    MySQL.update.await(
        "UPDATE dealership_data SET owner_id = ?, owner_name = ? WHERE name = ?",
        {playerIdentifier, playerInfo.name, dealershipName}
    )
    
    -- Blip'leri ve UI'ları güncelle
    TriggerClientEvent("jg-dealerships:client:update-blips-text-uis", -1)
    
    -- Webhook gönder
    SendWebhook(source, Webhooks.Admin, "Admin: Dealership Owner Updated", nil, {
        {key = "Dealership", value = dealershipName},
        {key = "Owner", value = playerInfo.name}
    })
    
    return true
end)

-- Tüm tabloları temizle (import için yardımcı fonksiyon)
local function ClearAllTables()
    MySQL.query.await("DELETE FROM dealership_dispveh")
    MySQL.query.await("DELETE FROM dealership_orders")
    MySQL.query.await("DELETE FROM dealership_sales")
    MySQL.query.await("DELETE FROM dealership_stock")
    MySQL.query.await("DELETE FROM dealership_vehicles")
end

-- Araç verisini import et
lib.callback.register("jg-dealerships:server:import-vehicles-data", function(source, importType, mode)
    local framework = Config.Framework
    
    -- QBCore framework kontrolü
    if framework == "QBCore" and importType == "qbshared" then
        local vehicles = QBCore.Shared.Vehicles
        
        if mode == "Overwrite" then
            ClearAllTables()
        end
        
        -- QBCore araçlarını import et
        for spawnCode, vehicleData in pairs(vehicles) do
            spawnCode = Trim(spawnCode)
            
            -- Araç verisini ekle
            MySQL.query.await(
                "INSERT IGNORE INTO dealership_vehicles (spawn_code, hashkey, brand, model, category, price) VALUES(?, ?, ?, ?, ?, ?)",
                {spawnCode, joaat(spawnCode), vehicleData.brand, vehicleData.name, vehicleData.category, vehicleData.price}
            )
            
            -- Shop verilerini işle
            local shops = {}
            if type(vehicleData.shop) == "string" then
                shops[1] = vehicleData.shop
            elseif type(vehicleData.shop) == "table" then
                shops = vehicleData.shop
            end
            
            -- Her shop için stok ekle
            for _, shop in ipairs(shops) do
                if Config.DealershipLocations[shop] then
                    MySQL.query.await(
                        "INSERT IGNORE INTO dealership_stock (vehicle, dealership, stock, price) VALUES(?, ?, ?, ?)",
                        {spawnCode, shop, 0, vehicleData.price}
                    )
                end
            end
        end
        
        -- Sonuçları bildir
        local vehicleCount = MySQL.scalar.await("SELECT COUNT(*) as count FROM dealership_vehicles")
        Framework.Server.Notify(source, "Import successful! Vehicle count: " .. vehicleCount, "success")
        
        SendWebhook(source, Webhooks.Admin, "Admin: Vehicles Imported", "success", {
            {key = "Method", value = "QBCore Shared"},
            {key = "Rows Imported", value = vehicleCount}
        })
        
        UpdateAllDealershipsShowroomCache()
        return true
        
    -- Qbox framework kontrolü
    elseif framework == "Qbox" and importType == "qbx_shared" then
        local vehicles = exports.qbx_core:GetVehiclesByHash()
        
        if mode == "Overwrite" then
            ClearAllTables()
        end
        
        -- Qbox araçlarını import et
        for hash, vehicleData in pairs(vehicles) do
            local spawnCode = Trim(vehicleData.model)
            
            MySQL.query.await(
                "INSERT IGNORE INTO dealership_vehicles (spawn_code, hashkey, brand, model, category, price) VALUES(?, ?, ?, ?, ?, ?)",
                {spawnCode, hash, vehicleData.brand, vehicleData.name, vehicleData.category, vehicleData.price}
            )
            
            -- Shop kontrolü
            if vehicleData.shop then
                local shops = {}
                if type(vehicleData.shop) == "string" then
                    shops[1] = vehicleData.shop
                elseif type(vehicleData.shop) == "table" then
                    shops = vehicleData.shop
                end
                
                for _, shop in ipairs(shops) do
                    if Config.DealershipLocations[shop] then
                        MySQL.query.await(
                            "INSERT IGNORE INTO dealership_stock (vehicle, dealership, stock, price) VALUES(?, ?, ?, ?)",
                            {spawnCode, shop, 0, vehicleData.price}
                        )
                    end
                end
            else
                -- Shop belirtilmemişse kategoriye göre bayi ata
                for dealershipName, dealershipConfig in pairs(Config.DealershipLocations) do
                    if IsItemInList(dealershipConfig.categories, vehicleData.category) then
                        MySQL.query.await(
                            "INSERT IGNORE INTO dealership_stock (vehicle, dealership, stock, price) VALUES(?, ?, ?, ?)",
                            {spawnCode, dealershipName, 0, vehicleData.price}
                        )
                    end
                end
            end
        end
        
        local vehicleCount = MySQL.scalar.await("SELECT COUNT(*) as count FROM dealership_vehicles")
        Framework.Server.Notify(source, "Import successful! Vehicle count: " .. vehicleCount, "success")
        
        SendWebhook(source, Webhooks.Admin, "Admin: Vehicles Imported", "success", {
            {key = "Method", value = "QBox Shared"},
            {key = "Rows Imported", value = vehicleCount}
        })
        
        UpdateAllDealershipsShowroomCache()
        return true
        
    -- ESX framework kontrolü
    elseif framework == "ESX" and importType == "esxdb" then
        if mode == "Overwrite" then
            ClearAllTables()
        end
        
        local vehicles = MySQL.query.await("SELECT * FROM vehicles ORDER BY name DESC")
        
        for _, vehicleData in pairs(vehicles) do
            local spawnCode = Trim(vehicleData.model)
            
            MySQL.query.await(
                "INSERT IGNORE INTO dealership_vehicles (spawn_code, hashkey, brand, model, category, price) VALUES(?, ?, ?, ?, ?, ?)",
                {spawnCode, joaat(vehicleData.model), nil, vehicleData.name, vehicleData.category, vehicleData.price}
            )
            
            -- Kategoriye göre bayilere ata
            for dealershipName, dealershipConfig in pairs(Config.DealershipLocations) do
                if IsItemInList(dealershipConfig.categories, vehicleData.category) then
                    MySQL.query.await(
                        "INSERT IGNORE INTO dealership_stock (vehicle, dealership, stock, price) VALUES(?, ?, ?, ?)",
                        {spawnCode, dealershipName, 0, vehicleData.price}
                    )
                end
            end
        end
        
        local vehicleCount = MySQL.scalar.await("SELECT COUNT(*) as count FROM dealership_vehicles")
        Framework.Server.Notify(source, "Import successful! Vehicle count: " .. vehicleCount, "success")
        
        SendWebhook(source, Webhooks.Admin, "Admin: Vehicles Imported", "success", {
            {key = "Method", value = "ESX"},
            {key = "Rows Imported", value = vehicleCount}
        })
        
        UpdateAllDealershipsShowroomCache()
        return true
    end
    
    return { error = "UNSUPPORTED_SOURCE" }
end)

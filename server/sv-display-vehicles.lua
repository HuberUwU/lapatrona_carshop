-- Sergi araçlarını getir
lib.callback.register("jg-dealerships:server:get-display-vehicles", function(source, dealershipId)
    local playerIdentifier = Framework.Server.GetPlayerIdentifier(source)
    
    -- Bayi bilgilerini ve çalışan rolünü al
    local dealershipQuery = [[
        SELECT d.*, e.identifier, e.role 
        FROM dealership_data d 
        LEFT JOIN dealership_employees e ON d.name = e.dealership AND e.identifier = ? 
        WHERE d.name = ?
    ]]
    
    local dealershipData = MySQL.single.await(dealershipQuery, {playerIdentifier, dealershipId})
    if not dealershipData then
        return false
    end
    
    -- Manager yetkisi kontrolü (bayi sahibi ise manager sayılır)
    local isManager = dealershipData.owner_id == playerIdentifier
    
    -- Sergi araçlarını çek
    local displayVehiclesQuery = [[
        SELECT 
            dispveh.*, 
            vehicle.model, 
            vehicle.brand 
        FROM dealership_dispveh dispveh 
        INNER JOIN dealership_vehicles vehicle ON dispveh.vehicle = vehicle.spawn_code 
        WHERE dealership = ?
    ]]
    
    local displayVehicles = MySQL.query.await(displayVehiclesQuery, {dealershipId})
    
    return {
        isManager = isManager,
        vehicles = displayVehicles
    }
end)

-- Yeni sergi aracı oluştur
lib.callback.register("jg-dealerships:server:create-display-vehicle", function(source, dealershipId, vehicleModel, vehicleColor, coordinates)
    -- Veritabanına sergi aracını ekle
    MySQL.query.await(
        "INSERT INTO dealership_dispveh (dealership, vehicle, color, coords) VALUES(?, ?, ?, ?)",
        {dealershipId, vehicleModel, vehicleColor, json.encode(coordinates)}
    )
    
    -- Tüm oyunculara sergi araçlarını yeniden spawn et
    TriggerClientEvent("jg-dealerships:client:spawn-display-vehicles", -1, dealershipId)
    
    return true
end)

-- Sergi aracını düzenle
lib.callback.register("jg-dealerships:server:edit-display-vehicle", function(source, dealershipId, displayVehicleId, newVehicleModel, newVehicleColor)
    -- Sergi aracının bilgilerini güncelle
    MySQL.query.await(
        "UPDATE dealership_dispveh SET vehicle = ?, color = ? WHERE id = ?",
        {newVehicleModel, newVehicleColor, displayVehicleId}
    )
    
    -- Tüm oyunculara sergi araçlarını yeniden spawn et
    TriggerClientEvent("jg-dealerships:client:spawn-display-vehicles", -1, dealershipId)
    
    return true
end)

-- Sergi aracını sil
lib.callback.register("jg-dealerships:server:delete-display-vehicle", function(source, dealershipId, displayVehicleId)
    -- Sergi aracını veritabanından sil
    MySQL.query.await("DELETE FROM dealership_dispveh WHERE id = ?", {displayVehicleId})
    
    -- Tüm oyunculara sergi araçlarını yeniden spawn et
    TriggerClientEvent("jg-dealerships:client:spawn-display-vehicles", -1, dealershipId)
    
    return true
end)

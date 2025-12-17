-- Araç satış ön kontrol ve değer hesaplama fonksiyonu
local function GetVehicleSellValue(playerId, dealershipId, vehiclePlate, vehicleModel)
    local dealershipConfig = Config.DealershipLocations[dealershipId]
    
    -- Bayi araç satışı destekliyor mu?
    if not dealershipConfig.enableSellVehicle then
        return false
    end
    
    local playerIdentifier = Framework.Server.GetPlayerIdentifier(playerId)
    
    -- Oyuncu araç sahibi mi kontrol et
    local vehicleQuery = string.format(
        "SELECT * FROM %s WHERE plate = ? AND %s = ?",
        Framework.VehiclesTable,
        Framework.PlayerId
    )
    
    local vehicleData = MySQL.single.await(vehicleQuery, {vehiclePlate, playerIdentifier})
    if not vehicleData then
        DebugPrint(string.format(
            "The vehicle %s is not owned by player: %s (%d)",
            vehiclePlate, playerIdentifier, playerId
        ), "warning")
        
        Framework.Server.Notify(playerId, Locale.notYourVehicleError, "error")
        return false
    end
    
    -- Model doğrulama
    local dbModel = Framework.Server.GetModelColumn(vehicleData)
    if type(dbModel) == "string" then
        dbModel = dbModel:lower()
    end
    
    local inputModel = vehicleModel:lower()
    
    if dbModel ~= inputModel and dbModel ~= joaat(inputModel) then
        DebugPrint(string.format(
            "[sell-vehicle]: model does not match db: %s doesn't match %s or %d",
            tostring(dbModel), inputModel, joaat(inputModel)
        ), "warning")
        
        Framework.Server.Notify(playerId, "MODEL_DOES_NOT_MATCH_DB", "error")
        return false
    end
    
    -- Finansmanlı araç kontrolü
    if vehicleData.financed then
        Framework.Server.Notify(playerId, Locale.vehicleFinancedError, "error")
        return false
    end
    
    -- Bayi bu aracı satıyor mu kontrol et
    local stockQuery = [[
        SELECT *, stock.price as stock_price 
        FROM dealership_stock stock 
        INNER JOIN dealership_vehicles vehicle ON vehicle.spawn_code = stock.vehicle 
        WHERE stock.dealership = ? AND vehicle.spawn_code = ?
    ]]
    
    local stockData = MySQL.single.await(stockQuery, {dealershipId, inputModel})
    if not stockData then
        Framework.Server.Notify(playerId, Locale.dealershipDoesntSellVehicle, "error")
        return false
    end
    
    -- Satış değerini hesapla
    local sellPercent = dealershipConfig.sellVehiclePercent or 0.6
    local sellValue = Round(stockData.stock_price * sellPercent)
    
    return sellValue, dealershipConfig, stockData
end

-- Araç satış değeri sorgulama
lib.callback.register("jg-dealerships:server:sell-vehicle-get-value", function(source, dealershipId, vehiclePlate, vehicleModel)
    local sellValue = GetVehicleSellValue(source, dealershipId, vehiclePlate, vehicleModel)
    
    if not sellValue then
        return false
    end
    
    -- SellVehiclePreCheck fonksiyonu mevcut mu kontrol et
    if SellVehiclePreCheck then
        local preCheckResult = SellVehiclePreCheck(dealershipId, vehiclePlate, vehicleModel, sellValue)
        if not preCheckResult then
            return false
        end
    end
    
    return sellValue
end)

-- Araç satış işlemi
lib.callback.register("jg-dealerships:server:sell-vehicle", function(source, dealershipId, vehiclePlate, vehicleModel)
    local sellValue, dealershipConfig, stockData = GetVehicleSellValue(source, dealershipId, vehiclePlate, vehicleModel)
    
    if not sellValue or not dealershipConfig or not stockData then
        return false
    end
    
    -- Eğer bayi "owned" tipindeyse, bayi bakiyesinden düş
    if dealershipConfig.type == "owned" then
        local currentBalance = MySQL.scalar.await("SELECT balance FROM dealership_data WHERE name = ?", {dealershipId})
        local remainingBalance = currentBalance - sellValue
        
        if remainingBalance < 0 then
            Framework.Server.Notify(source, Locale.dealershipDoesntSellVehicle, "error")
            return false
        end
        
        -- Bayi bakiyesinden düş
        MySQL.update.await(
            "UPDATE dealership_data SET balance = balance - ? WHERE name = ?",
            {sellValue, dealershipId}
        )
        
        -- Stoku artır
        MySQL.update.await(
            "UPDATE dealership_stock SET stock = stock + 1 WHERE dealership = ? AND vehicle = ?",
            {dealershipId, stockData.spawn_code}
        )
        
        -- Showroom cache'ini güncelle
        UpdateDealershipShowroomCache(dealershipId)
    end
    
    -- Aracı veritabanından sil
    local deleteQuery = string.format("DELETE FROM %s WHERE plate = ?", Framework.VehiclesTable)
    MySQL.query.await(deleteQuery, {vehiclePlate})
    
    -- Oyuncuya parayı ver
    Framework.Server.PlayerAddMoney(source, sellValue, "bank")
    
    return true
end)

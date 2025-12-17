-- Bekleyen doğrudan satış talepleri
PendingDirectSales = {}

-- Yeni doğrudan satış talebi oluştur
local function CreateDirectSaleRequest(dealershipId, dealerPlayerId, playerId, model, colour, price, finance, noOfPayments, downPayment)
    local uuid = GenerateUuid()
    local attempts = 0
    
    -- Benzersiz UUID oluşturmak için deneme yap
    while PendingDirectSales[uuid] and attempts < 10 do
        attempts = attempts + 1
        uuid = GenerateUuid()
    end
    
    -- Satış talebini kaydet
    PendingDirectSales[uuid] = {
        dealershipId = dealershipId,
        dealerPlayerId = dealerPlayerId,
        playerId = playerId,
        model = model,
        colour = colour,
        price = price,
        finance = finance,
        noOfPayments = noOfPayments,
        downPayment = downPayment
    }
    
    return uuid
end

-- Doğrudan satış talebini temizle
local function ClearDirectSaleRequest(uuid)
    local request = PendingDirectSales[uuid]
    if not request then
        return
    end
    
    PendingDirectSales[uuid] = nil
end

-- Doğrudan satış verilerini getir
lib.callback.register("jg-dealerships:server:get-direct-sale-data", function(source, dealershipId)
    -- Çalışan yetkisi kontrolü
    local requiredRoles = {"supervisor", "manager", "sales"}
    if not IsEmployee(source, dealershipId, requiredRoles, true) then
        Framework.Server.Notify(source, Locale.employeePermissionsError, "error")
        return { error = true }
    end
    
    -- Bayi kategorilerini al
    local categories = Config.DealershipLocations[dealershipId].categories
    
    -- Bayi verilerini çek
    local dealershipData = MySQL.query.await("SELECT * FROM dealership_data WHERE name = ?", {dealershipId})
    
    -- Bayi stokundaki araçları çek
    local query = [[
        SELECT 
            vehicle.*, 
            stock.stock as stock, 
            stock.price as price 
        FROM dealership_vehicles vehicle 
        INNER JOIN dealership_stock stock ON vehicle.spawn_code = stock.vehicle 
        INNER JOIN dealership_data dealership ON stock.dealership = dealership.name 
        WHERE vehicle.category IN (?) AND (dealership.name = ?) 
        ORDER BY vehicle.spawn_code ASC
    ]]
    
    local vehicles = MySQL.query.await(query, {categories, dealershipId})
    
    -- Çalışan komisyonu
    local commission = (dealershipData[1].employee_commission or 10) / 100
    
    -- Yakındaki oyuncuları bul
    local playerCoords = GetEntityCoords(GetPlayerPed(source))
    local nearbyPlayers = GetNearbyPlayers(source, playerCoords, 10.0, false)
    
    return {
        vehicles = vehicles,
        commission = commission,
        nearbyPlayers = nearbyPlayers
    }
end)

-- Doğrudan satış talebi gönder
lib.callback.register("jg-dealerships:server:send-direct-sale-request", function(source, dealershipId, requestData)
    -- Çalışan yetkisi kontrolü
    local requiredRoles = {"supervisor", "manager", "sales"}
    if not IsEmployee(source, dealershipId, requiredRoles, true) then
        Framework.Server.Notify(source, Locale.employeePermissionsError, "error")
        return false
    end
    
    -- Satıcı bilgilerini al
    local dealerInfo = Framework.Server.GetPlayerInfo(source)
    local dealerName = dealerInfo and dealerInfo.name or nil
    
    -- Talep verilerini çıkar
    local targetPlayerId = requestData.playerId
    local playerIdentifier = Framework.Server.GetPlayerIdentifier(targetPlayerId)
    local vehicleModel = requestData.model
    local vehicleColour = requestData.colour
    local isFinanced = requestData.finance
    local financePayments = requestData.financePayments
    local financeDownPayment = requestData.financeDownPayment
    
    -- Finansman kontrolü
    if isFinanced then
        local financeQuery = string.format(
            "SELECT COUNT(*) as total FROM %s WHERE financed = 1 AND %s = ?",
            Framework.VehiclesTable,
            Framework.PlayerId
        )
        
        local financedVehicles = MySQL.query.await(financeQuery, {playerIdentifier})
        local currentFinancedCount = financedVehicles[1].total
        local maxFinanced = Config.MaxFinancedVehiclesPerPlayer or 999999
        
        if currentFinancedCount >= maxFinanced then
            Framework.Server.Notify(source, Locale.playerTooManyFinancedVehicles, "error")
            return false
        end
    end
    
    -- Bayi adını al
    local dealershipLabel = MySQL.scalar.await("SELECT label FROM dealership_data WHERE name = ?", {dealershipId})
    if not dealershipLabel or dealershipLabel == "" then
        dealershipLabel = dealershipId
    end
    
    -- Araç bilgilerini doğrula
    local vehicleQuery = [[
        SELECT 
            vehicle.*, 
            stock.stock as stock, 
            stock.price as price 
        FROM dealership_vehicles vehicle 
        INNER JOIN dealership_stock stock ON vehicle.spawn_code = stock.vehicle 
        INNER JOIN dealership_data dealership ON stock.dealership = dealership.name 
        WHERE vehicle.spawn_code = ? AND dealership.name = ?
    ]]
    
    local vehicleData = MySQL.single.await(vehicleQuery, {vehicleModel, dealershipId})
    if not vehicleData then
        return false
    end
    
    -- Satış talebini oluştur
    local requestUuid = CreateDirectSaleRequest(
        dealershipId,
        source,
        targetPlayerId,
        vehicleModel,
        vehicleColour,
        vehicleData.price,
        isFinanced,
        financePayments,
        financeDownPayment
    )
    
    -- Hedef oyuncuya talebi gönder
    TriggerClientEvent("jg-dealerships:client:show-direct-sale-request", targetPlayerId, {
        uuid = requestUuid,
        dealerPlayerId = source,
        dealerName = dealerName,
        dealershipId = dealershipId,
        dealershipLabel = dealershipLabel,
        vehicle = vehicleData,
        colour = vehicleColour,
        financed = isFinanced,
        downPayment = financeDownPayment,
        noOfPayments = financePayments
    })
    
    return true
end)

-- Doğrudan satış talebi kabul edildi
lib.callback.register("jg-dealerships:server:direct-sale-request-accepted", function(source, requestUuid)
    local request = PendingDirectSales[requestUuid]
    if not request then
        return false
    end
    
    -- Oyuncu kimlik kontrolü
    if source ~= request.playerId then
        return false
    end
    
    -- Toplam fiyatı hesapla (finansman faizi dahil)
    local totalPrice
    if request.finance then
        local interestRate = Config.FinanceInterest or 0
        totalPrice = request.price * (1 + interestRate)
    else
        totalPrice = request.price
    end
    
    local dealershipId = request.dealershipId
    local dealerPlayerId = request.dealerPlayerId
    
    -- Bayi komisyon bilgilerini al
    local dealershipData = MySQL.query.await("SELECT * FROM dealership_data WHERE name = ?", {dealershipId})
    local commissionRate = (dealershipData[1].employee_commission or 10) / 100
    local commissionAmount = Round(totalPrice * commissionRate)
    
    -- Bayi hesabından komisyonu düş
    MySQL.update.await(
        "UPDATE dealership_data SET balance = balance - ? WHERE name = ?",
        {commissionAmount, dealershipId}
    )
    
    -- Satıcıya komisyonu öde
    Framework.Server.PlayerAddMoney(dealerPlayerId, commissionAmount, "bank")
    
    -- Satıcıya bildirim gönder
    Framework.Server.Notify(dealerPlayerId, Locale.directSaleAccepted, "success")
    
    return true
end)

-- Doğrudan satış talebi reddedildi
lib.callback.register("jg-dealerships:server:direct-sale-request-denied", function(source, requestUuid)
    local request = PendingDirectSales[requestUuid]
    if not request then
        return false
    end
    
    -- Oyuncu kimlik kontrolü
    if source ~= request.playerId then
        return false
    end
    
    -- Talebi temizle
    ClearDirectSaleRequest(requestUuid)
    
    -- Satıcıya ret bildirimi gönder
    Framework.Server.Notify(request.dealerPlayerId, Locale.directSaleRejected, "error")
    
    return true
end)

-- Dealership yönetim paneli için client-side fonksiyonları

-- Yönetim panelini açar
RegisterNetEvent("jg-dealerships:client:open-management", function(dealershipId, fromAdmin)
    local dealership = Config.DealershipLocations[dealershipId]
    
    -- Sunucudan dealership verilerini al
    local dealershipData = lib.callback.await("jg-dealerships:server:get-dealership-data", false, dealershipId)
    
    -- NUI Focus aç (KeepInput'u kapat)
    pcall(function() SetNuiFocus(true, true) end)
    pcall(function() SetNuiFocusKeepInput(false) end)
    
    -- Oyuncu bakiyelerini al
    local playerBalance = {
        bank = Framework.Client.GetBalance("bank"),
        cash = Framework.Client.GetBalance("cash")
    }
    
    -- Mevcut roller
    local roles = {"CEO", "Owner", "Employee"}
    
    -- Yönetim paneli arayüzünü göster
    SendNUIMessage({
        type = "showAdmin",
        shopType = dealership.type,
        dealershipId = dealershipId,
        ownerId = dealershipData.ownerId,
        name = dealershipData.name,
        balance = dealershipData.balance or 0,
        commission = dealershipData.commission or 10,
        playerName = dealershipData.playerName,
        employeeRole = dealershipData.employeeRole,
        stats = dealershipData.stats,
        fromAdmin = fromAdmin or false,
        nearbyPlayers = dealershipData.nearbyPlayers,
        playerBalance = playerBalance,
        roles = roles,
        locale = Locale,
        config = Config
    })
end)

-- Yönetim paneli açma callback'i
RegisterNUICallback("open-dealership-management", function(data, callback)
    TriggerEvent("jg-dealerships:client:open-management", data.id, data.fromAdmin)
    callback(true)
end)

-- Dealership bakiyesi alma callback'i
RegisterNUICallback("get-dealership-balance", function(data, callback)
    local result = lib.callback.await("jg-dealerships:server:get-dealership-balance", false, data.dealership)
    callback(result)
end)

-- Dealership araçları alma callback'i
RegisterNUICallback("get-dealership-vehicles", function(data, callback)
    local result = lib.callback.await("jg-dealerships:server:get-dealership-vehicles", false, data)
    callback(result)
end)

-- Dealership sergi araçları alma callback'i
RegisterNUICallback("get-dealership-display-vehicles", function(data, callback)
    local result = lib.callback.await("jg-dealerships:server:get-dealership-display-vehicles", false, data)
    callback(result)
end)

-- Dealership siparişleri alma callback'i
RegisterNUICallback("get-dealership-orders", function(data, callback)
    local result = lib.callback.await("jg-dealerships:server:get-dealership-orders", false, data)
    callback(result)
end)

-- Dealership satışları alma callback'i
RegisterNUICallback("get-dealership-sales", function(data, callback)
    local result = lib.callback.await("jg-dealerships:server:get-dealership-sales", false, data)
    callback(result)
end)

-- Dealership çalışanları alma callback'i
RegisterNUICallback("get-dealership-employees", function(data, callback)
    local result = lib.callback.await("jg-dealerships:server:get-dealership-employees", false, data)
    callback(result)
end)

-- Araç sipariş etme callback'i
RegisterNUICallback("order-vehicle", function(data, callback)
    local dealership = data.dealership
    local spawnCode = data.spawnCode
    local quantity = data.quantity
    
    local result = lib.callback.await("jg-dealerships:server:order-vehicle", false, 
                                     dealership, spawnCode, quantity)
    callback(result)
end)

-- Araç siparişi iptal etme callback'i
RegisterNUICallback("cancel-vehicle-order", function(data, callback)
    local result = lib.callback.await("jg-dealerships:server:cancel-vehicle-order", false, data.orderId)
    callback(result)
end)

-- Dealership bakiye güncelleme callback'i
RegisterNUICallback("update-dealership-balance", function(data, callback)
    local action = data.action
    
    if action == "deposit" then
        local result = lib.callback.await("jg-dealerships:server:dealership-deposit", false,
                                          data.dealership, data.source, data.amount)
        return callback(result)
    elseif action == "withdraw" then
        local result = lib.callback.await("jg-dealerships:server:dealership-withdraw", false,
                                          data.dealership, data.amount)
        return callback(result)
    end
    
    -- Hata durumu
    return callback({ error = true })
end)

-- Araç fiyatı güncelleme callback'i
RegisterNUICallback("update-vehicle-price", function(data, callback)
    local vehicle = data.vehicle
    local dealership = data.dealership
    local newPrice = data.newPrice
    
    -- Sunucuya fiyat güncelleme isteği gönder
    TriggerServerEvent("jg-dealerships:server:update-vehicle-price", 
                      dealership, vehicle, newPrice)
    
    callback(true)
end)

-- Dealership ayarları güncelleme callback'i
RegisterNUICallback("update-dealership-settings", function(data, callback)
    local dealership = data.dealership
    
    -- Sunucuya ayar güncelleme isteği gönder
    TriggerServerEvent("jg-dealerships:server:update-dealership-settings", 
                      dealership, data)
    
    callback(true)
end)

-- Direct Sale işlemleri için client-side fonksiyonları

-- Direct sale arayüzünü açar
RegisterNetEvent("jg-dealerships:client:direct-sale", function()
    -- En yakın dealership bilgisini al
    local dealershipData = lib.callback.await("jg-dealerships:server:employee-nearest-dealership", false)
    
    if dealershipData and dealershipData.error then
        return
    end
    
    local dealership = Config.DealershipLocations[dealershipData]
    local categories = dealership.categories
    
    -- Direct sale verilerini al
    local directSaleData = lib.callback.await("jg-dealerships:server:get-direct-sale-data", false, dealershipData)
    
    -- Tablet animasyonu başlat
    PlayTabletAnim()
    
    -- NUI Focus aç
    SetNuiFocus(true, true)
    
    -- Direct sale arayüzünü göster
    SendNUIMessage({
        type = "showDSSellVehicle",
        vehicles = directSaleData.vehicles,
        nearbyPlayers = directSaleData.nearbyPlayers,
        categories = categories,
        commission = directSaleData.commission,
        enableFinance = dealership.enableFinance,
        config = Config,
        locale = Locale
    })
end)

-- Direct sale isteğini gösterir (müşteri tarafında)
RegisterNetEvent("jg-dealerships:client:show-direct-sale-request", function(requestData)
    -- Eğer oyuncu şu anda showroom'da ise hata ver
    if Globals.CurrentDealership then
        TriggerServerEvent("jg-dealerships:server:notify-other-player", 
            requestData.dealerPlayerId, 
            "Customer is in the showroom! Wait for them to come back, and try again", 
            "error")
        return
    end
    
    -- NUI Focus aç
    SetNuiFocus(true, true)
    
    -- Oyuncu bakiyelerini al
    local playerBalances = GetPlayerBalances(requestData.dealershipId)
    
    -- Araç label'ını oluştur (marka + model)
    local vehicleBrand = requestData.vehicle.brand or ""
    local vehicleModel = requestData.vehicle.model or ""
    local vehicleLabel = vehicleBrand .. " " .. vehicleModel
    
    -- Direct sale isteği arayüzünü göster
    SendNUIMessage({
        type = "show-direct-sale-request",
        uuid = requestData.uuid,
        dealerPlayerId = requestData.dealerPlayerId,
        dealerName = requestData.dealerName,
        dealershipId = requestData.dealershipId,
        dealershipLabel = requestData.dealershipLabel,
        playerBalances = playerBalances,
        vehicleLabel = vehicleLabel,
        vehicleSpawnCode = requestData.vehicle.spawn_code,
        vehiclePrice = requestData.vehicle.price,
        color = requestData.colour,
        financed = requestData.financed,
        downPayment = requestData.downPayment,
        noOfPayments = requestData.noOfPayments,
        config = Config,
        locale = Locale
    })
end)

-- Direct sale isteği gönder
RegisterNUICallback("send-direct-sale-request", function(data, callback)
    -- En yakın dealership bilgisini al
    local dealershipData = lib.callback.await("jg-dealerships:server:employee-nearest-dealership", false)
    
    if dealershipData and dealershipData.error then
        return callback({ error = true })
    end
    
    -- Direct sale isteğini sunucuya gönder
    local success = lib.callback.await("jg-dealerships:server:send-direct-sale-request", false, dealershipData, data)
    
    if not success then
        return callback({ error = true })
    end
    
    callback(true)
end)

-- Direct sale isteğini kabul et
RegisterNUICallback("accept-direct-sale-request", function(data, callback)
    -- NUI Focus kapat
    SetNuiFocus(false, false)
    
    -- İsteği sunucuda kabul et
    local success = lib.callback.await("jg-dealerships:server:direct-sale-request-accepted", false, data)
    
    if not success then
        return callback({ error = true })
    end
    
    callback(true)
end)

-- Direct sale isteğini reddet
RegisterNUICallback("deny-direct-sale-request", function(data, callback)
    -- NUI Focus kapat
    SetNuiFocus(false, false)
    
    -- İsteği sunucuda reddet
    local success = lib.callback.await("jg-dealerships:server:direct-sale-request-denied", false, data)
    
    if not success then
        return callback({ error = true })
    end
    
    callback(true)
end)

-- Direct sale komutunu kaydet
local directSaleCommand = Config.DirectSaleCommand or "directsale"

RegisterCommand(directSaleCommand, function()
    TriggerEvent("jg-dealerships:client:direct-sale")
end, false)

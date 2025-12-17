-- Admin paneli için client-side fonksiyonları

-- Admin panelini açar
RegisterNetEvent("jg-dealerships:client:open-admin", function()
    -- Admin verilerini sunucudan al
    local adminData = lib.callback.await("jg-dealerships:server:get-admin-data", false)
    
    -- NUI Focus aç
    SetNuiFocus(true, true)
    
    -- Admin arayüzünü göster
    SendNUIMessage({
        type = "vehiclesAdmin",
        dealers = adminData.dealerships,
        vehicles = adminData.vehicles,
        nearbyPlayers = adminData.nearbyPlayers,
        config = Config,
        locale = Locale
    })
end)

-- Admin paneli açma callback'i
RegisterNUICallback("open-admin", function()
    TriggerEvent("jg-dealerships:client:open-admin")
end)

-- Yeni araç ekleme callback'i
RegisterNUICallback("add-vehicle", function(data, callback)
    local spawnCode = data.spawn_code
    local brand = data.brand
    local model = data.model
    local category = data.category
    local price = data.price
    local dealerships = data.dealerships
    
    -- Aracı sunucuya ekle
    lib.callback.await("jg-dealerships:server:add-vehicle", false, 
        spawnCode, brand, model, category, price, dealerships)
    
    callback(true)
end)

-- Araç güncelleme callback'i
RegisterNUICallback("update-vehicle", function(data, callback)
    local spawnCode = data.spawn_code
    local brand = data.brand
    local model = data.model
    local category = data.category
    local price = data.price
    local dealerships = data.dealerships
    local updateDealerPrices = data.updateDealerPrices or false
    
    -- Aracı sunucuda güncelle
    lib.callback.await("jg-dealerships:server:update-vehicle", false,
        spawnCode, brand, model, category, price, dealerships, updateDealerPrices)
    
    callback(true)
end)

-- Araç silme callback'i
RegisterNUICallback("delete-vehicle", function(data, callback)
    local spawnCode = data.spawn_code
    
    -- Aracı sunucudan sil
    lib.callback.await("jg-dealerships:server:delete-vehicle", false, spawnCode)
    
    callback(true)
end)

-- Dealership verilerini silme callback'i
RegisterNUICallback("delete-dealership-data", function(data, callback)
    local dealershipId = data.dealershipId
    
    -- Dealership verilerini sunucudan sil
    local result = lib.callback.await("jg-dealerships:server:delete-dealership-data", false, dealershipId)
    
    -- Admin panelini yeniden aç
    TriggerEvent("jg-dealerships:client:open-admin")
    
    callback(result)
end)

-- Dealership sahibi belirleme callback'i
RegisterNUICallback("set-dealership-owner", function(data, callback)
    local dealershipId = data.dealershipId
    local player = data.player
    
    -- Dealership sahibini sunucuda belirle
    local result = lib.callback.await("jg-dealerships:server:set-dealership-owner", false, dealershipId, player)
    
    -- Admin panelini yeniden aç
    TriggerEvent("jg-dealerships:client:open-admin")
    
    callback(result)
end)

-- Araç verilerini import etme callback'i
RegisterNUICallback("import-vehicles-data", function(data, callback)
    local location = data.location
    local behaviour = data.behaviour
    
    -- Araç verilerini sunucuya import et
    local result = lib.callback.await("jg-dealerships:server:import-vehicles-data", false, location, behaviour)
    
    -- Admin panelini yeniden aç
    TriggerEvent("jg-dealerships:client:open-admin")
    
    callback(result)
end)

-- Spawn code doğrulama callback'i
RegisterNUICallback("verify-spawn-code", function(data, callback)
    local spawnCode = data.spawnCode
    
    if not spawnCode then
        return callback(false)
    end
    
    -- Spawn code'un hash'ini al
    local vehicleHash = GetHashKey(spawnCode)
    
    -- Model'in geçerliliğini kontrol et
    local isValid = IsModelValid(vehicleHash)
    
    callback({
        valid = isValid
    })
end)

-- Araç satma işlemleri için client-side fonksiyonları

-- Araç satma arayüzünü açar
RegisterNetEvent("jg-dealerships:client:sell-vehicle", function(dealershipId)
    local currentVehicle = cache.vehicle
    
    -- Araçta değilse hata ver
    if not currentVehicle then
        Framework.Client.Notify(Locale.notInVehicle, "error")
        return
    end
    
    -- Araç plakasını al
    local vehiclePlate = Framework.Client.GetPlate(currentVehicle)
    if not vehiclePlate then
        return
    end
    
    -- Araç modelini al
    local vehicleModel = GetEntityArchetypeName(currentVehicle)
    
    -- Debug bilgisi
    DebugPrint(string.format("Trying to sell vehicle with plate: %s and model: %s", 
                            vehiclePlate, vehicleModel), "debug")
    
    -- Sunucudan araç değerini al
    local vehicleValue = lib.callback.await("jg-dealerships:server:sell-vehicle-get-value", false, 
                                           dealershipId, vehiclePlate, vehicleModel)
    
    if not vehicleValue then
        return
    end
    
    -- NUI Focus aç
    SetNuiFocus(true, true)
    
    -- Araç satma arayüzünü göster
    SendNUIMessage({
        type = "sell-vehicle-to-dealer",
        dealershipId = dealershipId,
        plate = vehiclePlate,
        value = vehicleValue,
        config = Config,
        locale = Locale
    })
end)

-- Araç satış fiyatı kabul edildiğinde
RegisterNUICallback("sell-vehicle-price-accepted", function(data, callback)
    local currentVehicle = cache.vehicle
    
    -- Araçta değilse hata döndür
    if not currentVehicle then
        return callback(false)
    end
    
    -- Araç plakasını al
    local vehiclePlate = Framework.Client.GetPlate(currentVehicle)
    if not vehiclePlate then
        return callback(false)
    end
    
    -- Araç modelini al
    local vehicleModel = GetEntityArchetypeName(currentVehicle)
    
    -- Sunucuda araç satışını gerçekleştir
    local sellResult = lib.callback.await("jg-dealerships:server:sell-vehicle", 2500, 
                                         data.dealershipId, vehiclePlate, vehicleModel)
    
    if not sellResult then
        return callback(false)
    end
    
    -- Dealership koordinatlarını al
    local dealership = Config.DealershipLocations[data.dealershipId]
    local coords = dealership and dealership.openShowroom and dealership.openShowroom.coords
    
    -- Ekranı karart
    DoScreenFadeOut(500)
    Wait(500)
    
    -- Araçtaki tüm yolcuları araçtan çıkar
    for seatIndex = -1, 5 do
        local ped = GetPedInVehicleSeat(currentVehicle, seatIndex)
        if ped then
            TaskLeaveVehicle(ped, currentVehicle, 0)
            
            -- Eğer koordinat varsa oyuncuyu o konuma taşı
            if coords then
                SetEntityCoords(ped, coords.x, coords.y, coords.z, true, false, false, false)
            end
        end
    end
    
    -- Araç anahtarlarını kaldır
    Framework.Client.VehicleRemoveKeys(vehiclePlate, currentVehicle, "vehicleSale")
    
    -- Aracı kilitle
    SetVehicleDoorsLocked(currentVehicle, 2)
    
    -- Biraz bekle
    Wait(1500)
    
    -- Satış config event'i tetikle
    TriggerEvent("jg-dealerships:client:sell-vehicle:config", currentVehicle, vehiclePlate)
    
    -- Ekranı aç
    DoScreenFadeIn(500)
    
    callback(true)
end)

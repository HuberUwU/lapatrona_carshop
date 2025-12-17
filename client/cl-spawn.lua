-- Araç spawn etme işlemleri için client-side fonksiyonları

-- Araç hash'inden araç tipini belirler
local function GetVehicleTypeFromClass(vehicleHash)
    local vehicleType = nil
    local vehicleClass = GetVehicleClassFromName(vehicleHash)
    
    if IsThisModelACar(vehicleHash) then
        vehicleType = "automobile"
    elseif IsThisModelABicycle(vehicleHash) then
        vehicleType = "bike"
    elseif IsThisModelABike(vehicleHash) then
        vehicleType = "bike"
    elseif IsThisModelABoat(vehicleHash) then
        vehicleType = "boat"
    elseif IsThisModelAHeli(vehicleHash) then
        vehicleType = "heli"
    elseif IsThisModelAPlane(vehicleHash) then
        vehicleType = "plane"
    elseif IsThisModelAQuadbike(vehicleHash) then
        vehicleType = "automobile"
    elseif IsThisModelATrain(vehicleHash) then
        vehicleType = "train"
    elseif vehicleClass == 5 then -- Sport
        vehicleType = "automobile"
    elseif vehicleClass == 14 then -- Boat
        vehicleType = "submarine"
    elseif vehicleClass == 16 then -- Super
        vehicleType = "heli"
    else
        vehicleType = "trailer"
    end
    
    return vehicleType
end

-- Araç özelliklerini uygular (renk, plaka, yakıt)
local function ApplyVehicleProperties(vehicle, properties)
    if properties and type(properties) == "table" then
        SetVehicleColour(vehicle, properties.colour)
        SetVehicleNumberPlateText(vehicle, properties.plate)
    end
    
    -- Yakıtı %100 yap
    Framework.Client.VehicleSetFuel(vehicle, 100.0)
    
    -- Network durumunu döndür
    return not NetworkGetEntityIsNetworked(vehicle)
end

-- Spawn detaylarını alır ve kontrolleri yapar
local function GetSpawnDetails(model, plate)
    local vehicleHash = ConvertModelToHash(model)
    local vehicleType = GetVehicleTypeFromClass(vehicleHash)
    
    -- Model kontrolü
    if not IsModelInCdimage(vehicleHash) then
        Framework.Client.Notify("Vehicle model does not exist - contact an admin", "error")
        print(string.format("^1Vehicle model %s does not exist", model))
        return false
    end
    
    local hasSeats = GetVehicleModelNumberOfSeats(vehicleHash) > 0
    
    -- Plaka kontrolü
    if plate and plate ~= "" then
        if not IsValidGTAPlate(plate) then
            Framework.Client.Notify("This vehicle's plate is invalid (hit F8 for more details)", "error")
            print(string.format("^1This vehicle is trying to spawn with the plate '%s' which is invalid for a GTA vehicle plate", 
                               string.upper(plate)))
            print("^1Vehicle plates must be 8 characters long maximum, and can contain ONLY numbers, letters and spaces")
            return false
        end
    end
    
    -- Model'i yükle
    lib.requestModel(vehicleHash, 60000)
    
    -- Ragdoll kontrolü
    if IsPedRagdoll(cache.ped) then
        Framework.Client.Notify("You are currently in a ragdoll state", "error")
        SetModelAsNoLongerNeeded(vehicleHash)
        return false
    end
    
    return vehicleHash, vehicleType, hasSeats
end

-- Spawn sonrası araç ayarları yapar
local function PostSpawnVehicle(vehicle, vehicleId, vehicleHash, shouldWarp, plate, properties, reason)
    if not vehicle or vehicle == 0 then
        Framework.Client.Notify("Could not spawn vehicle - hit F8 for details", "error")
        print("^1Vehicle does not exist (vehicle = 0)")
        return false
    end
    
    -- Ragdoll kontrolü
    if IsPedRagdoll(cache.ped) then
        Framework.Client.Notify("You are currently in a ragdoll state", "error")
        SetModelAsNoLongerNeeded(vehicleHash)
        return false
    end
    
    -- Oyuncuyu araca bindirme
    if shouldWarp then
        ClearPedTasks(cache.ped)
        local success = pcall(function()
            lib.waitFor(function()
                local driver = GetPedInVehicleSeat(vehicle, -1)
                if driver == cache.ped then
                    return true
                end
                TaskWarpPedIntoVehicle(cache.ped, vehicle, -1)
            end, nil, 5000)
        end)
        
        if not success then
            print("^1[ERROR] Could not warp you into the vehicle^0")
            return false
        end
    end
    
    -- Plaka ayarlama
    if plate and plate ~= "" then
        SetVehicleNumberPlateText(vehicle, plate)
    end
    
    -- Araç özelliklerini uygula
    if properties and type(properties) == "table" then
        ApplyVehicleProperties(vehicle, properties)
    end
    
    -- Brazzers fake plates kontrolü
    if GetResourceState("brazzers-fakeplates") == "started" then
        local fakePlate = lib.callback.await("jg-dealerships:server:brazzers-get-fakeplate-from-plate", false, plate)
        if fakePlate then
            plate = fakePlate
            SetVehicleNumberPlateText(vehicle, fakePlate)
        end
    end
    
    -- Plaka kontrolü
    if not plate or plate == "" then
        plate = Framework.Client.GetPlate(vehicle)
    end
    
    if not plate or plate == "" then
        print("^1[ERROR] The game thinks the vehicle has no plate - absolutely no idea how you've managed this")
        return false
    end
    
    -- Entity state ayarla
    Entity(vehicle).state:set("vehicleid", vehicleId, true)
    
    -- Anahtarları ver
    Framework.Client.VehicleGiveKeys(plate, vehicle, reason)
    
    return true
end

-- Server tarafından oluşturulan araç için işlemler
local function OnServerVehicleCreated(netId, coords, plate, vehicleHash, vehicleId, properties, reason)
    SetModelAsNoLongerNeeded(vehicleHash)
    
    if not netId then
        Framework.Client.Notify("Could not spawn vehicle - hit F8 for details", "error")
        print("^1Server returned false for netId")
        return false
    end
    
    -- Network ID'nin var olmasını bekle
    lib.waitFor(function()
        return NetworkDoesNetworkIdExist(netId) and NetworkDoesEntityExistWithNetworkId(netId) or nil
    end, "Timed out while waiting for a server-setter netId to exist on client", 10000)
    
    local vehicle = NetToVeh(netId)
    
    -- Entity'nin var olmasını bekle
    lib.waitFor(function()
        return DoesEntityExist(vehicle) or nil
    end, "Timed out while waiting for a server-setter vehicle to exist on client", 10000)
    
    -- Oyuncuyu koordinata taşı
    if coords then
        SetEntityCoords(cache.ped, coords.x, coords.y, coords.z, false, false, false, false)
    end
    
    -- Spawn sonrası işlemleri yap
    local success = PostSpawnVehicle(vehicle, vehicleId, vehicleHash, true, plate, properties, reason)
    if not success then
        DeleteEntity(vehicle)
        return false
    end
    
    return true
end

-- Client tarafında araç oluşturur
local function CreateVehicleClient(vehicleHash, coords, plate, networked)
    lib.requestModel(vehicleHash, 60000)
    
    local vehicle = CreateVehicle(vehicleHash, coords.x, coords.y, coords.z, coords.w, 
                                  networked or false, networked or false)
    
    -- Entity'nin var olmasını bekle
    lib.waitFor(function()
        return DoesEntityExist(vehicle) or nil
    end, "Timed out while trying to spawn in vehicle (client)", 10000)
    
    SetModelAsNoLongerNeeded(vehicleHash)
    
    -- Plaka ayarla
    if plate and plate ~= "" then
        SetVehicleNumberPlateText(vehicle, plate)
    end
    
    return vehicle
end

-- Ana client spawn fonksiyonu
function SpawnVehicleClient(vehicleId, model, plate, coords, shouldWarp, properties, reason)
    if Config.SpawnVehiclesWithServerSetter then
        print("^1This function is disabled as client spawning is enabled")
        return false
    end
    
    -- Spawn detaylarını al
    local vehicleHash, vehicleType, hasSeats = GetSpawnDetails(model, plate)
    if not vehicleHash then
        return false
    end
    
    -- Aracı oluştur
    local vehicle = CreateVehicleClient(vehicleHash, coords, plate, true)
    if not vehicle then
        return false
    end
    
    -- Spawn sonrası işlemleri yap
    local success = PostSpawnVehicle(vehicle, vehicleId, vehicleHash, 
                                    hasSeats and shouldWarp, plate, properties, reason)
    if not success then
        DeleteEntity(vehicle)
        return false
    end
    
    return vehicle
end

-- Araç başlatma state bag handler'ı
AddStateBagChangeHandler("vehInit", "", function(bagName, key, value)
    if not value then return end
    
    local entity = GetEntityFromStateBagName(bagName)
    if entity == 0 then return end
    
    -- World collision'ın yüklenmesini bekle
    lib.waitFor(function()
        return not IsEntityWaitingForWorldCollision(entity)
    end)
    
    -- Entity sahibi kontrolü
    local owner = NetworkGetEntityOwner(entity)
    if owner ~= cache.playerId then return end
    
    local entityState = Entity(entity).state
    
    -- Aracı yere yerleştir
    SetVehicleOnGroundProperly(entity)
    
    -- State'i temizle
    SetTimeout(0, function()
        entityState:set("vehInit", nil, true)
    end)
end)

-- Dealership araç özellikleri uygulama handler'ı
AddStateBagChangeHandler("dealershipVehCreatedApplyProps", "", function(bagName, key, value)
    if not value then return end
    
    local entity = GetEntityFromStateBagName(bagName)
    if entity == 0 then return end
    
    SetTimeout(0, function()
        local entityState = Entity(entity).state
        
        -- 10 kez dene
        for i = 0, 9 do
            local owner = NetworkGetEntityOwner(entity)
            if owner == cache.playerId then
                local success = ApplyVehicleProperties(entity, value)
                if success then
                    entityState:set("dealershipVehCreatedApplyProps", nil, true)
                    break
                end
            end
            Wait(100)
        end
    end)
end)

-- Callback kayıtları
lib.callback.register("jg-dealerships:client:req-vehicle-and-get-spawn-details", GetSpawnDetails)
lib.callback.register("jg-dealerships:client:on-server-vehicle-created", OnServerVehicleCreated)

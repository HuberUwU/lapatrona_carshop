-- Araç spawn retry sayaçları (playerId -> retryCount)
local spawnRetries = {}

-- Konfigürasyon
local SPAWN_DISTANCE_THRESHOLD = 10.0
local MAX_SPAWN_RETRIES = 3

-- Server-side araç oluşturma (retry mekanizması ile)
function CreateVehicleServerSetter(playerId, vehicleHash, vehicleName, plateText, coords, putPlayerIn, vehicleProps)
    local currentRetries = spawnRetries[playerId]
    
    -- Max retry kontrolü
    if currentRetries and currentRetries == MAX_SPAWN_RETRIES then
        print("^3[WARNING] Vehicle props failed to set after trying several times. First check if the plate within the vehicle props JSON does not match the plate column. If they match, and you see this message regularly, try setting Config.SpawnVehiclesWithServerSetter = false")
        spawnRetries[playerId] = 0
        return false
    end
    
    -- Retry sayacını artır
    spawnRetries[playerId] = (spawnRetries[playerId] or 0) + 1
    
    -- Araç oluştur
    local vehicle = CreateVehicleServerSetter(vehicleHash, vehicleName, coords.x, coords.y, coords.z, coords.w)
    
    -- Araç varlığını bekle
    lib.waitFor(function()
        return DoesEntityExist(vehicle) or nil
    end, "Timed out while trying to spawn in vehicle (server)", 10000)
    
    -- Plaka metninin hazır olmasını bekle
    lib.waitFor(function()
        local plateText = GetVehicleNumberPlateText(vehicle)
        return plateText ~= "" or plateText
    end, "Vehicle number plate text is nil", 5000)
    
    -- Aracı oyuncunun routing bucket'ına taşı
    SetEntityRoutingBucket(vehicle, GetPlayerRoutingBucket(playerId))
    
    -- Entity orphan mode ayarla (eğer mevcut ise)
    if SetEntityOrphanMode then
        SetEntityOrphanMode(vehicle, 2)
    end
    
    -- Araçtaki tüm NPC'leri temizle
    for seatIndex = -1, 6 do
        local ped = GetPedInVehicleSeat(vehicle, seatIndex)
        if ped ~= 0 then
            DeleteEntity(ped)
        end
    end
    
    -- Oyuncuyu araca bindir (eğer istendiyse)
    if putPlayerIn then
        local playerPed = GetPlayerPed(playerId)
        pcall(function()
            lib.waitFor(function()
                local currentDriver = GetPedInVehicleSeat(vehicle, -1)
                if currentDriver == playerPed then
                    return true
                end
                SetPedIntoVehicle(playerPed, vehicle, -1)
            end, nil, 1000)
        end)
    end
    
    -- Network owner'ının hazır olmasını bekle
    lib.waitFor(function()
        local owner = NetworkGetEntityOwner(vehicle)
        return owner ~= -1 or owner
    end, "Timed out waiting for server-setter entity to have an owner (owner is -1)", 5000)
    
    -- Entity state ayarla
    Entity(vehicle).state:set("vehInit", true, true)
    
    -- Vehicle props ayarla (eğer varsa)
    if vehicleProps and type(vehicleProps) == "table" then
        Entity(vehicle).state:set("dealershipVehCreatedApplyProps", vehicleProps, true)
    end
    
    -- Props uygulanmasını veya plaka kontrolünü bekle
    local propsApplied = pcall(function()
        lib.waitFor(function()
            local entityState = Entity(vehicle).state.dealershipVehCreatedApplyProps
            if not entityState then
                if plateText and plateText ~= "" then
                    local currentPlate = Framework.Server.GetPlate(vehicle)
                    if currentPlate ~= plateText then
                        return
                    end
                end
                return true
            end
        end, nil, 2000)
    end)
    
    -- Props uygulanmadıysa araçı sil ve tekrar dene
    if not propsApplied then
        DeleteEntity(vehicle)
        JGDeleteVehicle(vehicle)
        return CreateVehicleServerSetter(playerId, vehicleHash, vehicleName, plateText, coords, putPlayerIn, vehicleProps)
    end
    
    -- Başarılı, retry sayacını sıfırla
    spawnRetries[playerId] = 0
    
    local networkId = NetworkGetNetworkIdFromEntity(vehicle)
    return networkId, vehicle
end

-- Ana araç spawn fonksiyonu
function SpawnVehicleServer(playerId, vehicleData, spawnLocation, plateText, coords, putPlayerIn, vehicleProps, webhookData)
    -- Client'tan spawn detayları al
    local vehicleHash, vehicleName, shouldPutPlayerIn = lib.callback.await(
        "jg-dealerships:client:req-vehicle-and-get-spawn-details", 
        playerId, 
        spawnLocation
    )
    
    if not vehicleHash then
        return false
    end
    
    local playerPed = GetPlayerPed(playerId)
    local playerCoords = GetEntityCoords(playerPed)
    local teleported = false
    
    -- Oyuncu çok uzaksa spawn noktasına ışınla
    local distanceToSpawn = #(playerCoords - coords.xyz)
    if distanceToSpawn > SPAWN_DISTANCE_THRESHOLD then
        SetEntityCoords(
            playerPed,
            coords.x + 3.0,
            coords.y + 3.0,
            coords.z,
            false, false, false, false
        )
        teleported = true
    end
    
    -- Araç oluştur
    local networkId, vehicle = CreateVehicleServerSetter(
        playerId,
        vehicleHash,
        vehicleName,
        plateText,
        coords,
        shouldPutPlayerIn and putPlayerIn,
        vehicleProps
    )
    
    if not vehicle or not networkId then
        return false
    end
    
    -- Client'a araç oluşturulduğunu bildir
    local success = lib.callback.await(
        "jg-dealerships:client:on-server-vehicle-created",
        playerId,
        networkId,
        teleported and playerCoords,
        shouldPutPlayerIn and putPlayerIn,
        vehicleHash,
        vehicleData,
        plateText,
        vehicleProps,
        webhookData
    )
    
    -- Client'ta başarısız olduysa araçı sil
    if not success then
        if DoesEntityExist(vehicle) then
            DeleteEntity(vehicle)
            DebugPrint("Failed to create vehicle, deleted entity.", "warning", networkId)
        end
        return false
    end
    
    return networkId, vehicle
end

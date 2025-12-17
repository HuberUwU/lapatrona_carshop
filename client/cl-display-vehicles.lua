-- Display Vehicles (Sergi Araçları) işlemleri için client-side fonksiyonları

local displayVehicles = {}
local loadingStates = {}
local inShowroom = true
local canPlaceVehicle = false
local isPlacingVehicle = false
local disabledControls = {30, 31, 44, 22, 200} -- Q, E, Z, Space, Enter

-- Araç çarpışma kontrolü yapar
function CheckVehicleCollision(vehicle)
    local vehicleCoords = GetEntityCoords(vehicle)
    local vehicleRotation = GetEntityRotation(vehicle, 2)
    local rotationZ = math.rad(vehicleRotation.z)
    
    -- Araç boyutlarını al
    local minDim, maxDim = GetModelDimensions(GetEntityModel(vehicle))
    local vehicleWidth = maxDim.x - minDim.x
    local vehicleLength = maxDim.y - minDim.y
    local vehicleHeight = (maxDim.z - minDim.z) / 2
    
    -- Araç köşe noktalarını hesapla
    local cornerPoints = {}
    local corners = {
        {vehicleWidth / 2, 0},
        {0, vehicleLength / 2},
        {-vehicleWidth / 2, 0},
        {0, -vehicleLength / 2}
    }
    
    -- Her köşe için çarpışma kontrolü
    for _, corner in ipairs(corners) do
        local x = corner[1] * math.cos(rotationZ) - corner[2] * math.sin(rotationZ)
        local y = corner[1] * math.sin(rotationZ) + corner[2] * math.cos(rotationZ)
        
        local startPoint = vector3(vehicleCoords.x, vehicleCoords.y, vehicleCoords.z + vehicleHeight)
        local endPoint = vector3(vehicleCoords.x + x, vehicleCoords.y + y, vehicleCoords.z + vehicleHeight)
        
        -- Raycast testi
        local raycast = StartShapeTestRay(
            startPoint.x, startPoint.y, startPoint.z,
            endPoint.x, endPoint.y, endPoint.z,
            -1, vehicle, 0
        )
        local _, hit, _, _, hitEntity = GetShapeTestResult(raycast)
        
        -- Debug çizgileri (eğer debug mode açıksa)
        if Config.Debug then
            DrawLine(startPoint.x, startPoint.y, startPoint.z,
                    endPoint.x, endPoint.y, endPoint.z,
                    255, 0, 0, 255)
        end
        
        -- Çarpışma tespit edildi ve oyuncu değil
        if hit == 1 and hitEntity ~= cache.ped then
            return true
        end
    end
    
    return false
end

-- Aracı döndürür
function RotateVehicle(vehicle, rotationAmount)
    local currentRotation = GetEntityRotation(vehicle, 2)
    local newRotationZ = currentRotation.z + rotationAmount
    
    SetEntityRotation(vehicle, currentRotation.x, currentRotation.y, newRotationZ, 2, true)
end

-- Açıdan yön vektörü oluşturur
function GetDirectionFromHeading(heading)
    local radians = math.rad(heading)
    return vector3(-math.sin(radians), math.cos(radians), 0)
end

-- Aracı belirtilen yönde hareket ettirir
function MoveVehicle(vehicle, direction, distance)
    local vehicleCoords = GetEntityCoords(vehicle)
    local playerCoords = GetEntityCoords(cache.ped)
    local vehicleHeading = GetEntityHeading(vehicle)
    local directionVector = GetDirectionFromHeading(vehicleHeading)
    
    local newPosition
    
    if direction == "forward" then
        newPosition = vehicleCoords + (directionVector * distance)
    elseif direction == "backward" then
        newPosition = vehicleCoords - (directionVector * distance)
    elseif direction == "left" then
        local leftVector = vector3(-directionVector.y, directionVector.x, 0)
        newPosition = vehicleCoords + (leftVector * distance)
    elseif direction == "right" then
        local rightVector = vector3(directionVector.y, -directionVector.x, 0)
        newPosition = vehicleCoords + (rightVector * distance)
    end
    
    -- Oyuncudan çok uzaklaşmasını engelle
    local distanceFromPlayer = #(playerCoords - newPosition)
    if distanceFromPlayer <= 10.0 then
        SetEntityCoordsNoOffset(vehicle, newPosition.x, newPosition.y, newPosition.z, false, false, false)
    end
end

-- Nokta oluşturur (lib.points kullanarak)
function CreatePointZone(coords, distance, onEnter, onExit, onNearby)
    local point = lib.points.new({
        coords = coords,
        distance = distance
    })
    
    point.onEnter = function()
        onEnter()
    end
    
    point.onExit = function()
        onExit()
    end
    
    if onNearby then
        point.nearby = function()
            onNearby()
        end
    end
    
    return point
end

-- Sergi araçlarını temizler
function ClearDisplayVehicles(dealershipId)
    -- Mevcut point'leri temizle
    if displayVehicles[dealershipId] and #displayVehicles[dealershipId] > 0 then
        for _, point in ipairs(displayVehicles[dealershipId]) do
            point:remove()
        end
    end
    
    -- LocalPlayer state'den araç verilerini al ve entity'leri sil
    local vehicleData = json.decode(LocalPlayer.state[string.format("displayVehicles:%s", dealershipId)] or "{}")
    
    if vehicleData and #vehicleData > 0 then
        for _, vehicle in ipairs(vehicleData) do
            DeleteEntity(vehicle.entity)
        end
    end
end

-- Sergi araçlarını spawn eder
function SpawnDisplayVehicles(dealershipId)
    -- Eğer zaten yükleniyorsa çık
    if loadingStates[dealershipId] then
        return
    end
    
    loadingStates[dealershipId] = true
    
    CreateThread(function()
        -- Mevcut araçları temizle
        ClearDisplayVehicles(dealershipId)
        
        -- Sunucudan display vehicle verilerini al
        local displayData = lib.callback.await("jg-dealerships:server:get-display-vehicles", false, dealershipId)
        
        if not displayData then
            loadingStates[dealershipId] = false
            return
        end
        
        local spawnedVehicles = {}
        local isManager = displayData.isManager
        local vehicles = displayData.vehicles
        local dealership = Config.DealershipLocations[dealershipId]
        
        -- Her araç için spawn işlemi
        for _, vehicleData in ipairs(vehicles) do
            local spawnCode = vehicleData.vehicle
            local coords = json.decode(vehicleData.coords)
            local vehicleHash = ConvertModelToHash(spawnCode)
            
            -- Model'i yükle
            lib.requestModel(vehicleHash, 60000)
            
            -- Aracı oluştur
            local vehicle = CreateVehicle(vehicleHash, coords.x, coords.y, coords.z, coords.w, false, false)
            
            -- Araç ayarları
            SetEntityHeading(vehicle, coords.w)
            SetVehicleColour(vehicle, vehicleData.color)
            SetVehicleDoorsLocked(vehicle, 2)
            SetVehicleNumberPlateText(vehicle, Config.DisplayVehiclesPlate)
            SetEntityInvincible(vehicle, true)
            SetModelAsNoLongerNeeded(vehicleHash)
            
            -- Araç var olana kadar bekle
            lib.waitFor(function()
                return DoesEntityExist(vehicle) or nil
            end, nil, 5000)
            
            -- Display vehicle olduğunu belirt
            Entity(vehicle).state:set("isDisplayVehicle", true, false)
            
            -- Araç boyutlarını hesapla
            local minDim, maxDim = GetModelDimensions(GetEntityModel(vehicle))
            local interactionDistance = (0 - minDim.x) + maxDim.x + 1.0
            
            -- Prompt text'ini hazırla
            local promptText = Config.ViewInShowroomPrompt
            local drawTextType = Config.DrawText
            
            if drawTextType == "auto" then
                drawTextType = GetResourceState("jg-textui") == "started" and "jg-textui" or drawTextType
            end
            
            if drawTextType == "jg-textui" then
                local brand = vehicleData.brand or ""
                local model = vehicleData.model or ""
                promptText = string.format(
                    "<h4 style='margin-bottom:5px'>%s %s</h4><p>%s</p>",
                    brand, model, Config.ViewInShowroomPrompt
                )
            end
            
            -- Etkileşim noktası oluştur (sadece gerekli durumlarda)
            if not Config.DisplayVehiclesHidePurchasePrompt then
                local canAccess = IsShowroomAccessAllowed(dealershipId) or 
                                (dealership.type == "owned" and isManager)
                
                if canAccess and not inShowroom then
                    local pointIndex = #displayVehicles + 1
                    displayVehicles[pointIndex] = CreatePointZone(
                        vector4(coords.x, coords.y, coords.z, coords.w),
                        interactionDistance,
                        function() -- onEnter
                            Framework.Client.ShowTextUI(promptText)
                        end,
                        function() -- onExit
                            Framework.Client.HideTextUI()
                        end,
                        function() -- onNearby
                            if IsControlJustPressed(0, Config.ViewInShowroomKeyBind) then
                                if not inShowroom then
                                    TriggerEvent("jg-dealerships:client:open-showroom", 
                                                dealershipId, vehicleData.vehicle, vehicleData.color)
                                end
                            end
                        end
                    )
                end
            end
            
            -- Spawn edilen araç listesine ekle
            local vehicleIndex = #spawnedVehicles + 1
            spawnedVehicles[vehicleIndex] = vehicleData
            spawnedVehicles[vehicleIndex].entity = vehicle
        end
        
        -- LocalPlayer state'e kaydet
        LocalPlayer.state:set(
            string.format("displayVehicles:%s", dealershipId),
            json.encode(spawnedVehicles)
        )
        
        displayVehicles[dealershipId] = displayVehicles
        loadingStates[dealershipId] = false
    end)
end

-- Tüm dealership display araçlarını spawn eder
function SpawnAllDealershipDisplayVehicles()
    for dealershipId in pairs(Config.DealershipLocations) do
        SpawnDisplayVehicles(dealershipId)
    end
end

-- Display vehicles spawn event'i
RegisterNetEvent("jg-dealerships:client:spawn-display-vehicles", function(dealershipId)
    SpawnDisplayVehicles(dealershipId)
end)

-- Yeni display vehicle oluşturma callback'i
RegisterNUICallback("create-display-vehicle", function(data, callback)
    if isPlacingVehicle then
        return callback(false)
    end
    
    Framework.Client.HideTextUI()
    inShowroom = true
    
    local dealershipId = data.dealershipId
    local color = data.color
    local spawnCode = data.spawnCode
    
    -- Kontrol tuşları
    local rotateLeft = 44    -- Q
    local rotateRight = 38   -- E
    local moveForward = 32   -- W
    local moveBackward = 33  -- S
    local moveLeft = 34      -- A
    local moveRight = 35     -- D
    local cancelKey = 73     -- X
    local confirmKey = 201   -- ENTER
    
    -- NUI'yi kapat
    SetNuiFocus(false, false)
    
    -- HUD göster
    SendNUIMessage({
        type = "displayVehicleHud",
        vehiclePlaced = false,
        locale = Locale,
        config = Config
    })
    
    -- ENTER tuşuna basılmasını bekle
    while true do
        if IsControlJustPressed(0, confirmKey) then
            break
        end
        Wait(0)
    end
    
    -- Yerleştirildi HUD'ını göster
    SendNUIMessage({
        type = "displayVehicleHud",
        vehiclePlaced = true,
        locale = Locale,
        config = Config
    })
    
    isPlacingVehicle = true
    
    -- Model'i yükle
    lib.requestModel(spawnCode)
    
    -- Oyuncunun önünde araç oluştur
    local playerHeading = GetEntityHeading(cache.ped)
    local playerPos = GetOffsetFromEntityInWorldCoords(cache.ped, 0.0, 3.0, 0.0)
    
    local vehicle = CreateVehicle(spawnCode, playerPos.x, playerPos.y, playerPos.z - 1.0, 0.0, false, false)
    
    -- Oyuncuyu dondur
    FreezeEntityPosition(cache.ped, true)
    
    -- Araç ayarları
    SetEntityRotation(vehicle, 0.0, 0.0, playerHeading, 2, true)
    SetEntityAlpha(vehicle, 200, false)
    SetEntityCollision(vehicle, false, false)
    SetVehicleColour(vehicle, color)
    SetEntityCanBeDamaged(vehicle, false)
    FreezeEntityPosition(vehicle, true)
    SetEntityInvincible(vehicle, true)
    SetVehicleGravity(vehicle, false)
    SetEntityDynamic(vehicle, false)
    DisableVehicleWorldCollision(vehicle)
    SetVehicleOnGroundProperly(vehicle)
    SetModelAsNoLongerNeeded(spawnCode)
    
    -- Yerleştirme döngüsü
    while true do
        if not isPlacingVehicle then
            break
        end
        
        Wait(0)
        
        -- Çarpışma kontrolü
        local hasCollision = false
        if canPlaceVehicle then
            hasCollision = CheckVehicleCollision(vehicle)
        end
        
        -- Kontrolleri devre dışı bırak
        for _, control in ipairs(disabledControls) do
            DisableControlAction(0, control, true)
        end
        
        -- Outline rengi (çarpışma varsa kırmızı, yoksa yeşil)
        if hasCollision then
            SetEntityDrawOutlineColor(254, 77, 77, 255) -- Kırmızı
        else
            SetEntityDrawOutlineColor(106, 226, 119, 255) -- Yeşil
        end
        
        SetEntityDrawOutlineShader(1)
        SetEntityDrawOutline(vehicle, true)
        
        -- Kontroller
        if IsDisabledControlPressed(0, rotateLeft) then
            RotateVehicle(vehicle, -0.5)
        elseif IsControlPressed(0, rotateRight) then
            RotateVehicle(vehicle, 0.5)
        end
        
        if IsControlPressed(0, moveForward) then
            MoveVehicle(vehicle, "forward", 0.025)
        elseif IsControlPressed(0, moveBackward) then
            MoveVehicle(vehicle, "backward", 0.025)
        elseif IsControlPressed(0, moveLeft) then
            MoveVehicle(vehicle, "left", 0.025)
        elseif IsControlPressed(0, moveRight) then
            MoveVehicle(vehicle, "right", 0.025)
        end
        
        -- İptal etme
        if IsControlJustPressed(0, cancelKey) then
            DeleteEntity(vehicle)
            isPlacingVehicle = false
            FreezeEntityPosition(cache.ped, false)
            SetEntityDrawOutline(vehicle, false)
            SendNUIMessage({ type = "hide" })
            ClearPedTasks(cache.ped)
            TriggerEvent("jg-dealerships:client:open-management", dealershipId)
            return callback(true)
        end
        
        -- Onaylama
        if IsDisabledControlJustPressed(0, confirmKey) then
            local collision = CheckVehicleCollision(vehicle)
            if not collision then
                local vehicleCoords = GetEntityCoords(vehicle)
                local finalPosition = vector4(vehicleCoords.x, vehicleCoords.y, vehicleCoords.z, GetEntityHeading(vehicle))
                
                DeleteEntity(vehicle)
                isPlacingVehicle = false
                FreezeEntityPosition(cache.ped, false)
                SetEntityDrawOutline(vehicle, false)
                SendNUIMessage({ type = "hide" })
                ClearPedTasks(cache.ped)
                
                -- Sunucuda display vehicle oluştur
                lib.callback.await("jg-dealerships:server:create-display-vehicle", false, 
                                  dealershipId, spawnCode, color, finalPosition)
                
                TriggerEvent("jg-dealerships:client:open-management", dealershipId)
                inShowroom = false
                return callback(true)
            else
                if IsDisabledControlJustPressed(0, confirmKey) then
                    if CheckVehicleCollision(vehicle) then
                        Framework.Client.Notify(
                            Locale.errorPlacementCollision or "You can't place the vehicle here",
                            "error"
                        )
                    end
                end
            end
        end
        
        -- Aracı yerde tut
        local currentCoords = GetEntityCoords(vehicle)
        SetEntityCoordsNoOffset(vehicle, currentCoords.x, currentCoords.y, currentCoords.z, false, false, false)
    end
end)

-- Display vehicle düzenleme callback'i
RegisterNUICallback("edit-display-vehicle", function(data, callback)
    local id = data.id
    local dealershipId = data.dealershipId
    local spawnCode = data.spawnCode
    local color = data.color
    
    lib.callback.await("jg-dealerships:server:edit-display-vehicle", false, 
                      dealershipId, id, spawnCode, color)
    
    callback(true)
end)

-- Display vehicle silme callback'i
RegisterNUICallback("delete-display-vehicle", function(data, callback)
    local id = data.id
    local dealershipId = data.dealershipId
    
    lib.callback.await("jg-dealerships:server:delete-display-vehicle", false, 
                      dealershipId, id)
    
    callback(true)
end)

-- Display vehicles sıfırlama callback'i
RegisterNUICallback("reset-display-vehicles", function(data, callback)
    local dealershipId = data.dealershipId
    
    SpawnDisplayVehicles(dealershipId)
    
    callback(true)
end)

-- Dealership çevresindeki araçları temizleme thread'i
CreateThread(function()
    if Config.RemoveGeneratorsAroundDealership and Config.RemoveGeneratorsAroundDealership > 0 then
        while true do
            for dealershipId, dealership in pairs(Config.DealershipLocations) do
                local coords = dealership.openShowroom and dealership.openShowroom.coords or dealership.openShowroom
                local radius = Config.RemoveGeneratorsAroundDealership or 60.0
                
                RemoveVehiclesFromGeneratorsInArea(
                    coords.x - radius, coords.y - radius, coords.z - radius,
                    coords.x + radius, coords.y + radius, coords.z + radius
                )
            end
            
            Wait(5000)
        end
    end
end)

-- Display vehicle güvenlik kontrolü
lib.onCache("vehicle", function(vehicle)
    if vehicle then
        local isDisplayVehicle = Entity(vehicle).state.isDisplayVehicle
        if isDisplayVehicle then
            Framework.Client.Notify("Vehicle security breach detected", "warning")
            FreezeEntityPosition(vehicle, true)
            SetVehicleAlarm(vehicle, true)
            StartVehicleAlarm(vehicle)
        end
    end
end)

-- Resource stop temizliği
AddEventHandler("onResourceStop", function(resourceName)
    if GetCurrentResourceName() == resourceName then
        for dealershipId in pairs(Config.DealershipLocations) do
            ClearDisplayVehicles(dealershipId)
        end
    end
end)

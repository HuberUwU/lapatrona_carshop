-- Çalışan kontrol fonksiyonu
function IsEmployee(playerId, dealershipId, requiredRole, allowAdmin)
    -- Admin kontrolü (eğer izin verilmişse)
    if allowAdmin and Framework.Server.IsAdmin(playerId) then
        DebugPrint(playerId .. " returned as server admin")
        return "server_admin"
    end
    
    local playerIdentifier = Framework.Server.GetPlayerIdentifier(playerId)
    
    -- Bayi sahibi kontrolü
    local ownerCheck = MySQL.single.await(
        "SELECT name FROM dealership_data WHERE name = ? AND owner_id = ?",
        {dealershipId, playerIdentifier}
    )
    
    if ownerCheck then
        return "owner"
    end
    
    -- Çalışan kontrolü
    local employeeData = MySQL.single.await(
        "SELECT * FROM dealership_employees WHERE identifier = ? AND dealership = ?",
        {playerIdentifier, dealershipId}
    )
    
    if not employeeData then
        DebugPrint(playerIdentifier .. " is not an employee at " .. dealershipId, "debug")
        return false
    end
    
    -- Rol kontrolü (eğer belirtilmişse)
    if requiredRole then
        if type(requiredRole) == "string" then
            -- Belirli bir rol gerekiyorsa
            if employeeData.role ~= requiredRole then
                return false
            end
        elseif type(requiredRole) == "table" then
            -- Birden fazla rol seçeneği varsa
            if not IsItemInList(requiredRole, employeeData.role) then
                return false
            end
        end
    end
    
    DebugPrint(playerIdentifier .. " is an employee at " .. dealershipId .. " with role " .. employeeData.role, "debug")
    return employeeData.role
end

-- En yakın bayi lokasyonunu kontrol et
lib.callback.register("jg-dealerships:server:employee-nearest-dealership", function(source)
    -- Oyuncu pozisyonunu al ve en yakın bayiyi bul
    local playerCoords = GetEntityCoords(GetPlayerPed(source))
    local nearestDealership, distance = GetCurrentDealershipLocation(playerCoords)
    
    -- Mesafe kontrolü
    local dealershipConfig = Config.DealershipLocations[nearestDealership]
    local maxDistance = dealershipConfig.directSaleDistance or 50
    
    if distance > maxDistance then
        Framework.Server.Notify(source, Locale.dealershipTooFarAway, "error")
        return { error = true }
    end
    
    -- Çalışan kontrolü
    if not IsEmployee(source, nearestDealership) then
        Framework.Server.Notify(source, Locale.employeePermissionsError, "error")
        return { error = true }
    end
    
    return nearestDealership
end)

-- Çalışanları listele
lib.callback.register("jg-dealerships:server:get-employees", function(source, dealershipId)
    -- Manager yetkisi kontrolü
    if not IsEmployee(source, dealershipId, "manager", true) then
        Framework.Server.Notify(source, Locale.employeePermissionsError, "error")
        return { error = true }
    end
    
    -- Çalışanları getir
    local employees = MySQL.query.await(
        "SELECT * FROM dealership_employees WHERE dealership = ? ORDER BY joined DESC",
        {dealershipId}
    )
    
    return employees
end)

-- İşe alma talebi gönder
RegisterNetEvent("jg-dealerships:server:request-hire-employee", function(requestData)
    local source = source
    requestData.requesterId = source
    
    -- Manager yetkisi kontrolü
    if not IsEmployee(source, requestData.dealershipId, "manager", true) then
        Framework.Server.Notify(source, Locale.employeePermissionsError, "error")
        return
    end
    
    -- Hedef oyuncuya işe alma talebini gönder
    TriggerClientEvent("jg-dealerships:client:show-confirm-employment", requestData.playerId, requestData)
end)

-- İşe alma talebi reddedildi
RegisterNetEvent("jg-dealerships:server:employee-hire-rejected", function(requesterId)
    Framework.Server.Notify(requesterId, Locale.employeeRejectedMsg, "error")
end)

-- Çalışan işe al
RegisterNetEvent("jg-dealerships:server:hire-employee", function(hireData)
    local source = source
    local dealershipConfig = Config.DealershipLocations[hireData.dealershipId]
    local playerIdentifier = Framework.Server.GetPlayerIdentifier(hireData.playerId)
    
    DebugPrint(string.format(
        "Hiring employee %s (%d) at %s with role %s", 
        playerIdentifier, hireData.playerId, hireData.dealershipId, hireData.role
    ), "debug")
    
    -- Çalışanı veritabanına ekle
    MySQL.insert.await(
        "INSERT INTO dealership_employees (identifier, dealership, role) VALUES (?, ?, ?)",
        {playerIdentifier, hireData.dealershipId, hireData.role}
    )
    
    -- Framework job sistemi varsa işi ata
    if dealershipConfig.job then
        DebugPrint(string.format(
            "Setting job for %s (%d) to %s with role %s",
            playerIdentifier, hireData.playerId, dealershipConfig.job, hireData.role
        ), "debug")
        
        Framework.Server.PlayerSetJob(hireData.playerId, dealershipConfig.job, hireData.role)
    end
    
    -- Oyuncu bilgilerini al
    local playerInfo = Framework.Server.GetPlayerInfo(hireData.playerId)
    
    -- Webhook gönder
    SendWebhook(source, Webhooks.Dealership, "Dealership: Employee Hired", "success", {
        {key = "Dealership", value = hireData.dealershipId},
        {key = "Employee", value = playerInfo and playerInfo.name or playerIdentifier},
        {key = "Role", value = hireData.role}
    })
    
    -- İşe alan kişiye bildirim
    Framework.Server.Notify(hireData.requesterId, Locale.employeeHiredMsg, "success")
    
    -- UI güncellemelerini tetikle
    TriggerClientEvent("jg-dealerships:client:update-blips-text-uis", source)
end)

-- Çalışanı işten çıkar
RegisterNetEvent("jg-dealerships:server:fire-employee", function(employeeIdentifier, dealershipId)
    local source = source
    
    -- Manager yetkisi kontrolü
    if not IsEmployee(source, dealershipId, "manager", true) then
        Framework.Server.Notify(source, Locale.employeePermissionsError, "error")
        return
    end
    
    -- Çalışanı veritabanından sil
    MySQL.insert.await(
        "DELETE FROM dealership_employees WHERE identifier = ? AND dealership = ?",
        {employeeIdentifier, dealershipId}
    )
    
    -- Eğer oyuncu online ise işini güncelle
    local targetPlayerId = Framework.Server.GetPlayerFromIdentifier(employeeIdentifier)
    if targetPlayerId then
        -- Job'ı unemployed yap
        Framework.Server.PlayerSetJob(targetPlayerId, "unemployed", 0)
        
        -- Oyuncuya bildirim gönder
        local firedMessage = string.gsub(Locale.firedNotification, "%%{value}", dealershipId)
        Framework.Server.Notify(targetPlayerId, firedMessage, "error")
        
        -- UI güncellemelerini tetikle
        TriggerClientEvent("jg-dealerships:client:update-blips-text-uis", targetPlayerId)
    else
        -- Offline oyuncu için job güncelle
        Framework.Server.PlayerSetJobOffline(employeeIdentifier, "unemployed", 0)
    end
    
    -- Oyuncu bilgilerini al
    local playerInfo = Framework.Server.GetPlayerInfoFromIdentifier(employeeIdentifier)
    
    -- Webhook gönder
    SendWebhook(source, Webhooks.Dealership, "Dealership: Employee Fired", "danger", {
        {key = "Dealership", value = dealershipId},
        {key = "Employee", value = playerInfo and playerInfo.name or employeeIdentifier}
    })
end)

-- Çalışan rolünü güncelle
RegisterNetEvent("jg-dealerships:server:update-employee-role", function(employeeIdentifier, dealershipId, newRole)
    local source = source
    
    -- Manager yetkisi kontrolü
    if not IsEmployee(source, dealershipId, "manager", true) then
        Framework.Server.Notify(source, Locale.employeePermissionsError, "error")
        return
    end
    
    local dealershipConfig = Config.DealershipLocations[dealershipId]
    
    -- Çalışan rolünü güncelle
    MySQL.insert.await(
        "UPDATE dealership_employees SET role = ? WHERE identifier = ? AND dealership = ?",
        {newRole, employeeIdentifier, dealershipId}
    )
    
    -- Eğer oyuncu online ise job'ını güncelle
    local targetPlayerId = Framework.Server.GetPlayerFromIdentifier(employeeIdentifier)
    if targetPlayerId then
        if dealershipConfig.job then
            Framework.Server.PlayerSetJob(targetPlayerId, dealershipConfig.job, newRole)
            TriggerClientEvent("jg-dealerships:client:update-blips-text-uis", targetPlayerId)
        end
    else
        -- Offline oyuncu için job güncelle
        Framework.Server.PlayerSetJobOffline(employeeIdentifier, dealershipConfig.job, newRole)
    end
    
    -- Oyuncu bilgilerini al
    local playerInfo = Framework.Server.GetPlayerInfoFromIdentifier(employeeIdentifier)
    
    -- Webhook gönder
    SendWebhook(source, Webhooks.Dealership, "Dealership: Employee Updated", nil, {
        {key = "Dealership", value = dealershipId},
        {key = "Employee", value = playerInfo and playerInfo.name or employeeIdentifier},
        {key = "New role", value = newRole}
    })
end)

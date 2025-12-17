-- Çalışan yönetimi için client-side fonksiyonları

-- İşe alım onay ekranını gösterir
RegisterNetEvent("jg-dealerships:client:show-confirm-employment", function(employmentData)
    -- NUI Focus aç
    SetNuiFocus(true, true)
    
    -- İşe alım onay arayüzünü göster
    SendNUIMessage({
        type = "showConfirmEmployment",
        data = employmentData,
        config = Config,
        locale = Locale
    })
end)

-- İşe alım isteğini kabul et
RegisterNUICallback("accept-hire-request", function(data, callback)
    -- Sunucuya çalışanı işe alma isteği gönder
    TriggerServerEvent("jg-dealerships:server:hire-employee", data)
    
    callback(true)
end)

-- İşe alım isteğini reddet
RegisterNUICallback("deny-hire-request", function(data, callback)
    -- Sunucuya işe alım reddedildi bilgisi gönder
    TriggerServerEvent("jg-dealerships:server:employee-hire-rejected", data.requesterId)
    
    callback(true)
end)

-- Çalışan işe alma isteği gönder
RegisterNUICallback("request-hire-employee", function(data, callback)
    -- Sunucuya çalışan işe alma isteği gönder
    TriggerServerEvent("jg-dealerships:server:request-hire-employee", data)
    
    callback(true)
end)

-- Çalışanı işten çıkar
RegisterNUICallback("fire-employee", function(data, callback)
    local employeeIdentifier = data.identifier
    local dealershipId = data.dealershipId
    
    -- Sunucuya çalışanı işten çıkarma isteği gönder
    TriggerServerEvent("jg-dealerships:server:fire-employee", employeeIdentifier, dealershipId)
    
    callback(true)
end)

-- Çalışan rolünü güncelle
RegisterNUICallback("update-employee-role", function(data, callback)
    local employeeIdentifier = data.identifier
    local dealershipId = data.dealershipId
    local newRole = data.newRole
    
    -- Sunucuya rol güncelleme isteği gönder
    TriggerServerEvent("jg-dealerships:server:update-employee-role", 
                      employeeIdentifier, dealershipId, newRole)
    
    callback(true)
end)

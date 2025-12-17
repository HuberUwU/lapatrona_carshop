-- Bayi lokasyon verilerini getir
lib.callback.register("jg-dealerships:server:get-locations-data", function(source)
    local playerIdentifier = Framework.Server.GetPlayerIdentifier(source)
    
    -- Oyuncunun bağlı olduğu bayileri getir (çalışan veya sahip olarak)
    local query = [[
        SELECT d.*, e.identifier, e.role 
        FROM dealership_data d 
        LEFT JOIN dealership_employees e ON d.name = e.dealership AND e.identifier = ?
    ]]
    
    local dealershipData = MySQL.query.await(query, {playerIdentifier})
    local locationData = {}
    
    if playerIdentifier then
        DebugPrint("Getting dealership data for player " .. playerIdentifier, "debug")
    end
    
    -- Her bayi için veri hazırla
    for _, dealership in pairs(dealershipData) do
        local dealershipConfig = Config.DealershipLocations[dealership.name]
        local dealershipType = "-"
        local isActive = false
        
        -- Config'de tanımlı mı kontrol et
        if dealershipConfig then
            dealershipType = dealershipConfig.type
            isActive = true
        end
        
        -- Label boş ise name'i kullan
        if dealership.label == "" then
            dealership.label = dealership.name
        end
        
        -- Yönetim erişimi kontrolü (bayi sahibi mi?)
        local hasManagementAccess = dealership.owner_id == playerIdentifier
        
        table.insert(locationData, {
            name = dealership.name,
            type = dealershipType,
            label = dealership.label,
            balance = dealership.balance,
            active = isActive,
            managementAccess = hasManagementAccess,
            config = dealershipConfig
        })
    end
    
    return locationData
end)

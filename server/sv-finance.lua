-- Oyuncunun finansmanlı araçlarını getir
lib.callback.register("jg-dealerships:server:get-financed-vehicles", function(source)
    local playerIdentifier = Framework.Server.GetPlayerIdentifier(source)
    DebugPrint("Getting financed vehicles for player " .. playerIdentifier, "debug")
    
    -- Finansmanlı araçları sorgula
    local query = string.format(
        "SELECT * FROM %s WHERE %s = ? AND financed = ?",
        Framework.VehiclesTable,
        Framework.PlayerId
    )
    
    local financedVehicles = MySQL.query.await(query, {playerIdentifier, 1})
    
    DebugPrint("Got " .. #financedVehicles .. " financed vehicles for player " .. playerIdentifier, "debug")
    return financedVehicles
end)

-- Finansman ödeme işlemi
lib.callback.register("jg-dealerships:server:finance-make-payment", function(source, vehiclePlate, paymentType)
    local playerIdentifier = Framework.Server.GetPlayerIdentifier(source)
    
    -- Araç verilerini getir
    local vehicleQuery = string.format(
        "SELECT * FROM %s WHERE %s = ? AND plate = ? AND financed = ?",
        Framework.VehiclesTable,
        Framework.PlayerId
    )
    
    local vehicleData = MySQL.single.await(vehicleQuery, {playerIdentifier, vehiclePlate, 1})
    
    -- Araç kontrolü
    if not vehicleData or not vehicleData.finance_data then
        DebugPrint(string.format(
            "Player %s (%d) tried to make a payment on vehicle %s that doesn't exist or isn't financed",
            playerIdentifier, source, vehiclePlate
        ), "debug")
        return { error = true }
    end
    
    local isFinanced = vehicleData.financed
    local financeData = json.decode(vehicleData.finance_data)
    
    -- Normal ödeme işlemi
    if paymentType == "payment" then
        local paymentAmount = financeData.recurring_payment
        local playerBalance = Framework.Server.GetPlayerBalance(source, "bank")
        
        -- Bakiye kontrolü
        if paymentAmount > playerBalance then
            Framework.Server.Notify(source, Locale.errorNotEnoughMoney, "error")
            DebugPrint(string.format(
                "Player %d tried to make a payment but didn't have enough money. Bank: %d, Required: %d",
                source, playerBalance, paymentAmount
            ), "debug")
            return { error = true }
        end
        
        -- Para çek ve bayi hesabına ekle
        Framework.Server.PlayerRemoveMoney(source, paymentAmount, "bank")
        MySQL.update.await(
            "UPDATE dealership_data SET balance = balance + ? WHERE name = ?",
            {paymentAmount, financeData.dealership_id}
        )
        
        -- Ödeme verilerini güncelle
        financeData.paid = financeData.paid + paymentAmount
        financeData.payment_failed = false
        financeData.payments_complete = financeData.payments_complete + 1
        financeData.seconds_to_next_payment = financeData.payment_interval * 3600
        
        DebugPrint(string.format(
            "Player %d made a payment of %d for vehicle %s. Completed payments: %d",
            source, paymentAmount, vehicleData.plate, financeData.payments_complete
        ), "debug")
        
        -- Satış tablosunu güncelle
        local owedAmount = Round(financeData.total - financeData.paid)
        MySQL.update.await(
            "UPDATE dealership_sales SET paid = ?, owed = ? WHERE plate = ?",
            {financeData.paid, owedAmount, vehicleData.plate}
        )
        
        -- Bildirim ve webhook
        local successMessage = string.gsub(Locale.vehicleFinancePaymentMade, "%%{value}", vehicleData.plate)
        Framework.Server.Notify(source, successMessage, "success")
        
        SendWebhook(source, Webhooks.Finance, "Finance: Payment Success", "success", {
            {key = "Plate", value = vehicleData.plate},
            {key = "Payment amount", value = paymentAmount}
        })
        
        -- Araç tamamen ödendi mi?
        if financeData.payments_complete == financeData.total_payments then
            isFinanced = false
            financeData = nil
            
            DebugPrint("Player " .. source .. " paid off their vehicle " .. vehicleData.plate, "debug")
            
            local paidOffMessage = string.gsub(Locale.vehicleFinancePaidOff, "%%{value}", vehicleData.plate)
            Framework.Server.Notify(source, paidOffMessage, "success")
            
            SendWebhook(source, Webhooks.Finance, "Finance: Vehicle paid off", "success", {
                {key = "Plate", value = vehicleData.plate}
            })
        end
    end
    
    -- Tam ödeme işlemi
    if paymentType == "pay-in-full" then
        local remainingAmount = financeData.total - financeData.paid
        local playerBalance = Framework.Server.GetPlayerBalance(source, "bank")
        
        -- Bakiye kontrolü
        if remainingAmount > playerBalance then
            DebugPrint(string.format(
                "Player %d tried to pay off vehicle %s but didn't have enough money. Bank: %d, Required: %d",
                source, vehicleData.plate, playerBalance, remainingAmount
            ), "debug")
            Framework.Server.Notify(source, Locale.errorNotEnoughMoney, "error")
            return { error = true }
        end
        
        DebugPrint(string.format(
            "Player %d paid off vehicle %s in full. Amount: %d",
            source, vehicleData.plate, remainingAmount
        ), "debug")
        
        -- Para çek ve bayi hesabına ekle
        Framework.Server.PlayerRemoveMoney(source, remainingAmount, "bank")
        MySQL.update.await(
            "UPDATE dealership_data SET balance = balance + ? WHERE name = ?",
            {remainingAmount, financeData.dealership_id}
        )
        
        -- Araç finansman bilgilerini temizle
        local updateVehicleQuery = string.format(
            "UPDATE %s SET financed = ?, finance_data = ? WHERE plate = ?",
            Framework.VehiclesTable
        )
        MySQL.update.await(updateVehicleQuery, {0, nil, vehicleData.plate})
        
        -- Satış tablosunu güncelle
        MySQL.update.await(
            "UPDATE dealership_sales SET paid = ?, owed = ? WHERE plate = ?",
            {financeData.total, 0, vehicleData.plate}
        )
        
        -- Bildirim ve webhook
        local paidOffMessage = string.gsub(Locale.vehicleFinancePaidOff, "%%{value}", vehicleData.plate)
        Framework.Server.Notify(source, paidOffMessage, "success")
        
        SendWebhook(source, Webhooks.Finance, "Finance: Vehicle paid off", "success", {
            {key = "Plate", value = vehicleData.plate}
        })
    end
    
    -- Araç finansman verilerini güncelle
    local encodedFinanceData = financeData and json.encode(financeData) or nil
    local updateQuery = string.format(
        "UPDATE %s SET financed = ?, finance_data = ? WHERE plate = ?",
        Framework.VehiclesTable
    )
    MySQL.update.await(updateQuery, {isFinanced and 1 or 0, encodedFinanceData, vehicleData.plate})
    
    return true
end)

-- Otomatik finansman thread'i
function InitFinanceThread()
    CreateThread(function()
        local checkInterval = 600000 -- 10 dakika
        
        while true do
            -- Tüm online oyuncuları kontrol et
            for _, player in pairs(Framework.Server.GetPlayers()) do
                local playerId = player.player_id
                local playerIdentifier = Framework.Server.GetPlayerIdentifier(playerId)
                
                if playerIdentifier then
                    -- Oyuncunun finansmanlı araçlarını getir
                    local vehicleQuery = string.format(
                        "SELECT * FROM %s WHERE %s = ? AND financed = ?",
                        Framework.VehiclesTable,
                        Framework.PlayerId
                    )
                    
                    local financedVehicles = MySQL.query.await(vehicleQuery, {playerIdentifier, 1})
                    
                    if #financedVehicles > 0 then
                        DebugPrint(string.format(
                            "Got %d financed vehicles for player %s which needs payment",
                            #financedVehicles, playerIdentifier
                        ), "debug")
                        
                        -- Her finansmanlı aracı kontrol et
                        for _, vehicle in ipairs(financedVehicles) do
                            if vehicle.financed and vehicle.finance_data then
                                local isFinanced = vehicle.financed
                                local financeData = json.decode(vehicle.finance_data)
                                
                                -- Ödeme başarısız olmuş mu?
                                if financeData.payment_failed then
                                    DebugPrint(string.format(
                                        "Finance payment failed for vehicle %s. Seconds until repo: %d",
                                        vehicle.plate, financeData.seconds_to_repo
                                    ), "debug")
                                    
                                    -- Haciz süresini azalt
                                    financeData.seconds_to_repo = financeData.seconds_to_repo - (checkInterval / 1000)
                                    
                                    -- Haciz uyarısı
                                    local repoMessage = string.gsub(Locale.vehicleFinanceRepossessedSoon, "%%{value}", vehicle.plate)
                                    Framework.Server.Notify(playerId, repoMessage, "error")
                                    
                                    -- Haciz zamanı geldi mi?
                                    if financeData.seconds_to_repo <= 0 then
                                        DebugPrint("Repossessing vehicle " .. vehicle.plate .. " due to payment failure", "debug")
                                        
                                        -- Aracı sil
                                        local deleteQuery = string.format("DELETE FROM %s WHERE plate = ?", Framework.VehiclesTable)
                                        MySQL.query.await(deleteQuery, {vehicle.plate})
                                        
                                        -- Stoku artır
                                        MySQL.update.await(
                                            "UPDATE dealership_stock SET stock = stock + 1 WHERE vehicle = ? AND dealership = ?",
                                            {financeData.vehicle, financeData.dealership_id}
                                        )
                                        
                                        -- Showroom cache'ini güncelle
                                        UpdateDealershipShowroomCache(financeData.dealership_id)
                                        
                                        -- Advanced garages entegrasyonu
                                        if GetResourceState("jg-advancedgarages") == "started" then
                                            TriggerEvent("jg-advancedgarages:server:DeleteOutsideVehicle", vehicle.plate)
                                        end
                                        
                                        -- Bildirim ve webhook
                                        local repoMessage = string.gsub(Locale.vehicleFinanceRepossessed, "%%{value}", vehicle.plate)
                                        Framework.Server.Notify(playerId, repoMessage, "error")
                                        
                                        SendWebhook(playerId, Webhooks.Finance, "Finance: Vehicle Repossessed!", "danger", {
                                            {key = "Plate", value = vehicle.plate},
                                            {key = "Balance owed", value = financeData.owed}
                                        })
                                        
                                        -- Event tetikle
                                        TriggerEvent("jg-dealerships:server:vehicle-finance-defaulted", playerId, vehicle.plate, financeData.owed)
                                    end
                                else
                                    -- Normal ödeme süresi kontrolü
                                    financeData.seconds_to_next_payment = financeData.seconds_to_next_payment - (checkInterval / 1000)
                                    
                                    -- Ödeme zamanı geldi mi?
                                    if financeData.seconds_to_next_payment <= 0 then
                                        local paymentAmount = financeData.recurring_payment
                                        local playerBalance = Framework.Server.GetPlayerBalance(playerId, "bank")
                                        
                                        -- Yeterli bakiye yok mu?
                                        if paymentAmount > playerBalance then
                                            DebugPrint(string.format(
                                                "Finance payment failed for vehicle %s. Player %d didn't have enough money. Bank: %d, Required: %d",
                                                vehicle.plate, playerId, playerBalance, paymentAmount
                                            ), "debug")
                                            
                                            -- Ödeme başarısız olarak işaretle
                                            financeData.payment_failed = true
                                            financeData.seconds_to_repo = Config.FinancePaymentFailedHoursUntilRepo * 3600
                                            
                                            -- Bildirim ve webhook
                                            local failMessage = string.gsub(Locale.vehicleFinancePaymentFailed, "%%{value}", vehicle.plate)
                                            Framework.Server.Notify(playerId, failMessage, "error")
                                            
                                            SendWebhook(playerId, Webhooks.Finance, "Finance: Payment Failed", "danger", {
                                                {key = "Plate", value = vehicle.plate},
                                                {key = "Payment amount", value = paymentAmount}
                                            })
                                        else
                                            -- Otomatik ödeme yap
                                            Framework.Server.PlayerRemoveMoney(playerId, paymentAmount, "bank")
                                            
                                            DebugPrint(string.format(
                                                "Player %d made a payment of %d for vehicle %s. Completed payments: %d",
                                                playerId, paymentAmount, vehicle.plate, financeData.payments_complete + 1
                                            ), "debug")
                                            
                                            -- Bayi hesabına ekle
                                            MySQL.update.await(
                                                "UPDATE dealership_data SET balance = balance + ? WHERE name = ?",
                                                {paymentAmount, financeData.dealership_id}
                                            )
                                            
                                            -- Ödeme verilerini güncelle
                                            financeData.paid = financeData.paid + paymentAmount
                                            financeData.payments_complete = financeData.payments_complete + 1
                                            financeData.seconds_to_next_payment = financeData.payment_interval * 3600
                                            
                                            -- Satış tablosunu güncelle
                                            local owedAmount = Round(financeData.total - financeData.paid)
                                            MySQL.update.await(
                                                "UPDATE dealership_sales SET paid = ?, owed = ? WHERE plate = ?",
                                                {financeData.paid, owedAmount, vehicle.plate}
                                            )
                                            
                                            -- Bildirim ve webhook
                                            local successMessage = string.gsub(Locale.vehicleFinancePaymentMade, "%%{value}", vehicle.plate)
                                            Framework.Server.Notify(playerId, successMessage, "success")
                                            
                                            SendWebhook(playerId, Webhooks.Finance, "Finance: Payment Success", "success", {
                                                {key = "Plate", value = vehicle.plate},
                                                {key = "Payment amount", value = paymentAmount}
                                            })
                                            
                                            -- Araç tamamen ödendi mi?
                                            if financeData.payments_complete == financeData.total_payments then
                                                DebugPrint("Player " .. playerId .. " paid off their vehicle " .. vehicle.plate, "debug")
                                                
                                                isFinanced = 0
                                                financeData = nil
                                                
                                                local paidOffMessage = string.gsub(Locale.vehicleFinancePaidOff, "%%{value}", vehicle.plate)
                                                Framework.Server.Notify(playerId, paidOffMessage, "success")
                                                
                                                SendWebhook(playerId, Webhooks.Finance, "Finance: Vehicle paid off", "success", {
                                                    {key = "Plate", value = vehicle.plate}
                                                })
                                                
                                                TriggerEvent("jg-dealerships:server:vehicle-finance-complete", playerId, vehicle.plate)
                                            end
                                        end
                                    end
                                end
                                
                                -- Güncellenmiş finansman verilerini kaydet
                                local encodedFinanceData = financeData and json.encode(financeData) or nil
                                DebugPrint("Updating finance data for vehicle " .. vehicle.plate, "debug", encodedFinanceData or "")
                                
                                local updateQuery = string.format(
                                    "UPDATE %s SET financed = ?, finance_data = ? WHERE plate = ?",
                                    Framework.VehiclesTable
                                )
                                MySQL.update.await(updateQuery, {isFinanced, encodedFinanceData, vehicle.plate})
                            end
                            
                            Wait(500) -- Her araç arasında kısa bekleme
                        end
                    end
                end
            end
            
            Wait(checkInterval) -- 10 dakika bekle
        end
    end)
end

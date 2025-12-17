-- Sipariş tamamlama fonksiyonu
local function FulfillOrder(orderData)
    -- Siparişi tamamlandı olarak işaretle
    MySQL.update.await(
        "UPDATE dealership_orders SET fulfilled = ? WHERE id = ?",
        {1, orderData.id}
    )
    
    -- Stoku artır
    MySQL.update.await(
        "UPDATE dealership_stock SET stock = stock + ? WHERE dealership = ? AND vehicle = ?",
        {orderData.quantity, orderData.dealership, orderData.vehicle}
    )
    
    -- Showroom cache'ini güncelle
    SetTimeout(1000, function()
        UpdateDealershipShowroomCache(orderData.dealership)
    end)
    
    DebugPrint("Order fulfilled: " .. orderData.id, "debug", orderData)
end

-- Bayi verilerini getir
lib.callback.register("jg-dealerships:server:get-dealership-data", function(source, dealershipId)
    local requiredRoles = {"supervisor", "manager"}
    if not IsEmployee(source, dealershipId, requiredRoles, true) then
        Framework.Server.Notify(source, Locale.employeePermissionsError, "error")
        return { error = true }
    end
    
    -- Bayi temel verileri
    local dealershipData = MySQL.prepare.await("SELECT * FROM dealership_data WHERE name = ?", {dealershipId})
    if not dealershipData then
        DebugPrint("Failed to get dealership data for dealer: " .. dealershipId, "warning")
        return false
    end
    
    -- İstatistik verileri
    local statsQuery = [[
        SELECT
          (SELECT COUNT(*) FROM dealership_stock WHERE dealership = ?) AS total_vehicle_count,
          (SELECT COUNT(*) FROM dealership_sales WHERE dealership = ?) AS total_sales_count,
          (SELECT COUNT(*) FROM dealership_dispveh WHERE dealership = ?) AS total_display_vehicles_count;
    ]]
    
    local stats = MySQL.prepare.await(statsQuery, {dealershipId, dealershipId, dealershipId})
    if not stats then
        return false
    end
    
    -- Oyuncu bilgileri
    local playerInfo = Framework.Server.GetPlayerInfo(source)
    local playerName = (playerInfo and playerInfo.name) or ""
    
    -- Yakındaki oyuncuları bul
    local playerCoords = GetEntityCoords(GetPlayerPed(source))
    local nearbyPlayers = GetNearbyPlayers(source, playerCoords, 10.0, false)
    
    return {
        name = dealershipData.label,
        balance = dealershipData.balance,
        ownerId = dealershipData.owner_id,
        playerName = playerName,
        commission = dealershipData.employee_commission,
        employeeRole = IsEmployee(source, dealershipId, requiredRoles, true),
        stats = {
            vehiclesCount = stats.total_vehicle_count,
            totalSales = stats.total_sales_count,
            vehiclesOnDisplay = stats.total_display_vehicles_count
        },
        nearbyPlayers = nearbyPlayers
    }
end)

-- Bayi bakiyesini getir
lib.callback.register("jg-dealerships:server:get-dealership-balance", function(source, dealershipId)
    local requiredRoles = {"supervisor", "manager"}
    if not IsEmployee(source, dealershipId, requiredRoles, true) then
        Framework.Server.Notify(source, Locale.employeePermissionsError, "error")
        return { error = true }
    end
    
    local balance = MySQL.scalar.await("SELECT balance FROM dealership_data WHERE name = ?", {dealershipId})
    if not balance then
        return { error = true }
    end
    
    return { balance = balance }
end)

-- Bayi araçlarını getir
lib.callback.register("jg-dealerships:server:get-dealership-vehicles", function(source, data)
    local dealershipId = data.dealershipId
    local requiredRoles = {"supervisor", "manager"}
    
    if not IsEmployee(source, dealershipId, requiredRoles, true) then
        Framework.Server.Notify(source, Locale.employeePermissionsError, "error")
        return { error = true }
    end
    
    local query = [[
        SELECT vehicle.*, stock.stock as stock, stock.price as list_price 
        FROM dealership_vehicles vehicle 
        INNER JOIN dealership_stock stock ON vehicle.spawn_code = stock.vehicle 
        INNER JOIN dealership_data dealership ON stock.dealership = dealership.name 
        WHERE dealership.name = ? 
        ORDER BY vehicle.spawn_code ASC
    ]]
    
    return MySQL.rawExecute.await(query, {dealershipId})
end)

-- Bayi sergi araçlarını getir
lib.callback.register("jg-dealerships:server:get-dealership-display-vehicles", function(source, data)
    local dealershipId = data.dealershipId
    local requiredRoles = {"supervisor", "manager"}
    
    if not IsEmployee(source, dealershipId, requiredRoles, true) then
        Framework.Server.Notify(source, Locale.employeePermissionsError, "error")
        return { error = true }
    end
    
    local query = [[
        SELECT dispveh.*, vehicle.brand, vehicle.model 
        FROM dealership_dispveh dispveh 
        INNER JOIN dealership_vehicles vehicle ON vehicle.spawn_code = dispveh.vehicle 
        WHERE dispveh.dealership = ?
    ]]
    
    return MySQL.query.await(query, {dealershipId})
end)

-- Bayi siparişlerini getir
lib.callback.register("jg-dealerships:server:get-dealership-orders", function(source, data)
    local dealershipId = data.dealershipId
    local requiredRoles = {"supervisor", "manager"}
    
    if not IsEmployee(source, dealershipId, requiredRoles, true) then
        Framework.Server.Notify(source, Locale.employeePermissionsError, "error")
        return { error = true }
    end
    
    local query = [[
        SELECT orders.*, vehicle.brand, vehicle.model 
        FROM dealership_orders orders 
        INNER JOIN dealership_vehicles vehicle ON orders.vehicle = vehicle.spawn_code 
        WHERE orders.dealership = ? 
        ORDER BY orders.order_created DESC
    ]]
    
    local orders = MySQL.query.await(query, {dealershipId})
    if not orders then
        return {}
    end
    
    -- Kalan süreyi hesapla
    for i, order in ipairs(orders) do
        orders[i].time_remaining = order.delivery_time - os.time()
    end
    
    return orders
end)

-- Bayi satışlarını getir (sayfalama ile)
lib.callback.register("jg-dealerships:server:get-dealership-sales", function(source, data)
    local dealershipId = data.dealershipId
    local pageIndex = data.pageIndex
    local pageSize = data.pageSize
    local requiredRoles = {"supervisor", "manager"}
    
    if not IsEmployee(source, dealershipId, requiredRoles, true) then
        Framework.Server.Notify(source, Locale.employeePermissionsError, "error")
        return { error = true }
    end
    
    -- Sayfalama ile satışları getir
    local query = [[
        SELECT sales.*, vehicle.brand, vehicle.model 
        FROM dealership_sales sales 
        INNER JOIN dealership_vehicles vehicle ON sales.vehicle = vehicle.spawn_code 
        WHERE sales.dealership = ? 
        ORDER BY sales.created_at DESC 
        LIMIT ? OFFSET ?
    ]]
    
    local sales = MySQL.query.await(query, {dealershipId, pageSize, pageIndex * pageSize})
    
    -- Oyuncu ve satıcı adlarını al
    for i, sale in ipairs(sales) do
        -- Alıcı adı
        local buyerInfo = Framework.Server.GetPlayerInfoFromIdentifier(sale.player)
        sales[i].player_name = (buyerInfo and buyerInfo.name) or "-"
        
        -- Satıcı adı
        local sellerInfo = Framework.Server.GetPlayerInfoFromIdentifier(sale.seller)
        sales[i].seller_name = (sellerInfo and sellerInfo.name) or "-"
    end
    
    -- Toplam sayfa sayısını hesapla
    local totalCount = MySQL.scalar.await("SELECT COUNT(*) FROM dealership_sales WHERE dealership = ?", {dealershipId})
    local pageCount = math.ceil(totalCount / pageSize)
    
    return {
        sales = sales,
        pageCount = pageCount
    }
end)

-- Bayi çalışanlarını getir
lib.callback.register("jg-dealerships:server:get-dealership-employees", function(source, data)
    local dealershipId = data.dealershipId
    local playerIdentifier = Framework.Server.GetPlayerIdentifier(source)
    
    if not IsEmployee(source, dealershipId, "manager", true) then
        Framework.Server.Notify(source, Locale.employeePermissionsError, "error")
        return { error = true }
    end
    
    local employees = MySQL.query.await("SELECT * FROM dealership_employees WHERE dealership = ?", {dealershipId})
    
    -- Çalışan bilgilerini düzenle
    for i, employee in ipairs(employees) do
        local employeeInfo = Framework.Server.GetPlayerInfoFromIdentifier(employee.identifier)
        
        employees[i] = {
            id = employee.player,
            identifier = employee.identifier,
            name = (employeeInfo and employeeInfo.name) or "-",
            role = employee.role,
            joined = employee.joined,
            me = employee.identifier == playerIdentifier
        }
    end
    
    return employees
end)

-- Araç sipariş et
lib.callback.register("jg-dealerships:server:order-vehicle", function(source, dealershipId, vehicleCode, quantity)
    local requiredRoles = {"supervisor", "manager"}
    if not IsEmployee(source, dealershipId, requiredRoles, true) then
        Framework.Server.Notify(source, Locale.employeePermissionsError, "error")
        return { error = true }
    end
    
    -- Araç fiyatını al
    local vehiclePrice = MySQL.scalar.await("SELECT price FROM dealership_vehicles WHERE spawn_code = ?", {vehicleCode})
    if not vehiclePrice then
        return { error = true }
    end
    
    -- Toplam maliyeti hesapla
    local totalCost = vehiclePrice * Config.DealerPurchasePrice * quantity
    
    -- Teslimat zamanını hesapla
    local deliveryTime = os.time() + (Config.VehicleOrderTime * 60)
    
    -- Bayi bakiyesini kontrol et
    local dealershipBalance = MySQL.scalar.await("SELECT balance FROM dealership_data WHERE name = ?", {dealershipId})
    
    if totalCost > dealershipBalance then
        Framework.Server.Notify(source, Locale.dealershipNotEnoughFunds, "error")
        return { error = true }
    end
    
    -- Siparişi oluştur
    local orderId = MySQL.insert.await(
        "INSERT INTO dealership_orders (vehicle, dealership, quantity, cost, delivery_time) VALUES(?, ?, ?, ?, ?)",
        {vehicleCode, dealershipId, quantity, totalCost, deliveryTime}
    )
    
    -- Bayi bakiyesinden düş
    MySQL.query.await(
        "UPDATE dealership_data SET balance = balance - ? WHERE name = ?",
        {totalCost, dealershipId}
    )
    
    -- Bildirim ve webhook
    Framework.Server.Notify(source, Locale.dealershipVehiclesOrdered, "success")
    
    SendWebhook(source, Webhooks.Dealership, "Dealership: Vehicle(s) Ordered", "success", {
        {key = "Dealership", value = dealershipId},
        {key = "Vehicle", value = vehicleCode},
        {key = "Quantity", value = quantity},
        {key = "Total Price", value = totalCost}
    })
    
    -- Anında teslimat varsa siparişi tamamla
    if Config.VehicleOrderTime == 0 then
        FulfillOrder({
            id = orderId,
            quantity = quantity,
            dealership = dealershipId,
            vehicle = vehicleCode
        })
    end
    
    -- Son siparişi döndür
    local lastOrder = MySQL.single.await(
        "SELECT orders.*, vehicle.brand, vehicle.model FROM dealership_orders orders INNER JOIN dealership_vehicles vehicle ON orders.vehicle = vehicle.spawn_code WHERE orders.dealership = ? ORDER BY id DESC LIMIT 1",
        {dealershipId}
    )
    
    return lastOrder
end)

-- Araç siparişini iptal et
lib.callback.register("jg-dealerships:server:cancel-vehicle-order", function(source, orderId)
    -- Sipariş bilgilerini al
    local order = MySQL.single.await("SELECT * FROM dealership_orders WHERE id = ?", {orderId})
    if not order then
        return { error = true }
    end
    
    local requiredRoles = {"supervisor", "manager"}
    if not IsEmployee(source, order.dealership, requiredRoles, true) then
        Framework.Server.Notify(source, Locale.employeePermissionsError, "error")
        return { error = true }
    end
    
    -- Siparişi sil
    MySQL.query.await("DELETE FROM dealership_orders WHERE id = ?", {orderId})
    
    -- Parayı iade et
    MySQL.query.await(
        "UPDATE dealership_data SET balance = balance + ? WHERE name = ?",
        {order.cost, order.dealership}
    )
    
    -- Bildirim ve webhook
    Framework.Server.Notify(source, Locale.dealershipOrderCancelled, "success")
    
    SendWebhook(source, Webhooks.Dealership, "Dealership: Order Cancelled", "danger", {
        {key = "Dealership", value = order.dealership},
        {key = "Vehicle", value = order.vehicle},
        {key = "Quantity", value = order.quantity},
        {key = "Amount Refunded", value = order.cost}
    })
    
    return true
end)

-- Bayiye para yatırma
lib.callback.register("jg-dealerships:server:dealership-deposit", function(source, dealershipId, paymentMethod, amount)
    if not IsEmployee(source, dealershipId, "manager", true) then
        Framework.Server.Notify(source, Locale.employeePermissionsError, "error")
        return { error = true }
    end
    
    -- Exploit kontrolü
    if amount < 0 then
        Framework.Server.Notify(source, "Stop trying to exploit the script", "error")
        return false
    end
    
    -- Oyuncu bakiye kontrolü
    local playerBalance = Framework.Server.GetPlayerBalance(source, paymentMethod)
    if amount > playerBalance then
        Framework.Server.Notify(source, Locale.errorNotEnoughMoney, "error")
        return { error = true }
    end
    
    -- Para transferi
    Framework.Server.PlayerRemoveMoney(source, amount, paymentMethod)
    MySQL.query.await(
        "UPDATE dealership_data SET balance = balance + ? WHERE name = ?",
        {amount, dealershipId}
    )
    
    -- Bildirim ve webhook
    Framework.Server.Notify(source, Locale.depositSuccess, "success")
    
    SendWebhook(source, Webhooks.Dealership, "Dealership: Money Deposited", nil, {
        {key = "Dealership", value = dealershipId},
        {key = "Amount", value = amount}
    })
    
    return true
end)

-- Bayiden para çekme
lib.callback.register("jg-dealerships:server:dealership-withdraw", function(source, dealershipId, amount)
    if not IsEmployee(source, dealershipId, "manager", true) then
        Framework.Server.Notify(source, Locale.employeePermissionsError, "error")
        return { error = true }
    end
    
    -- Exploit kontrolü
    if amount < 0 then
        Framework.Server.Notify(source, "Stop trying to exploit the script", "error")
        return false
    end
    
    -- Bayi bakiye kontrolü
    local dealershipBalance = MySQL.scalar.await("SELECT balance FROM dealership_data WHERE name = ?", {dealershipId})
    if amount > dealershipBalance then
        Framework.Server.Notify(source, Locale.dealershipNotEnoughFunds, "error")
        return { error = true }
    end
    
    -- Para transferi
    Framework.Server.PlayerAddMoney(source, amount, "bank")
    MySQL.update.await(
        "UPDATE dealership_data SET balance = balance - ? WHERE name = ?",
        {amount, dealershipId}
    )
    
    -- Bildirim ve webhook
    Framework.Server.Notify(source, Locale.withdrawSuccess, "success")
    
    SendWebhook(source, Webhooks.Dealership, "Dealership: Money Withdraw", nil, {
        {key = "Dealership", value = dealershipId},
        {key = "Amount", value = amount}
    })
    
    return true
end)

-- Araç fiyatını güncelle
RegisterNetEvent("jg-dealerships:server:update-vehicle-price", function(dealershipId, vehicleCode, newPrice)
    local source = source
    local requiredRole = Config.ManagerCanChangePriceOfVehicles and "manager" or nil
    
    if not IsEmployee(source, dealershipId, requiredRole, true) then
        Framework.Server.Notify(source, Locale.employeePermissionsError, "error")
        return
    end
    
    -- Fiyatı güncelle
    MySQL.update.await(
        "UPDATE dealership_stock SET price = ? WHERE vehicle = ? AND dealership = ?",
        {newPrice, vehicleCode, dealershipId}
    )
    
    -- Showroom cache'ini güncelle
    UpdateDealershipShowroomCache(dealershipId)
    
    -- Webhook gönder
    SendWebhook(source, Webhooks.Dealership, "Dealership: Vehicle Price Updated", nil, {
        {key = "Dealership", value = dealershipId},
        {key = "Vehicle", value = vehicleCode},
        {key = "New Price", value = newPrice}
    })
end)

-- Bayi ayarlarını güncelle
RegisterNetEvent("jg-dealerships:server:update-dealership-settings", function(dealershipId, settings)
    local source = source
    
    if not IsEmployee(source, dealershipId, "manager", true) then
        Framework.Server.Notify(source, Locale.employeePermissionsError, "error")
        return
    end
    
    -- Ayarları güncelle
    MySQL.update.await(
        "UPDATE dealership_data SET label = ?, employee_commission = ? WHERE name = ?",
        {settings.name, settings.commission, dealershipId}
    )
    
    -- UI güncellemelerini tetikle
    TriggerClientEvent("jg-dealerships:client:update-blips-text-uis", -1)
    
    -- Bildirim ve webhook
    Framework.Server.Notify(source, "Changes saved", "success")
    
    SendWebhook(source, Webhooks.Dealership, "Dealership: Name Updated", nil, {
        {key = "Dealership", value = dealershipId},
        {key = "New name", value = settings.name}
    })
end)

-- Sipariş işleme thread'i
function InitOrderProcessingThread()
    CreateThread(function()
        while true do
            -- Teslimat zamanı geçmiş siparişleri bul
            local completedOrders = MySQL.query.await(
                "SELECT * FROM dealership_orders WHERE delivery_time < UNIX_TIMESTAMP() AND fulfilled = 0"
            )
            
            -- Her siparişi tamamla
            for _, order in ipairs(completedOrders) do
                FulfillOrder(order)
                Wait(250)
            end
            
            Wait(60000) -- 1 dakika bekle
        end
    end)
end

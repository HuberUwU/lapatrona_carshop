-- Finansman (Kredi) yönetimi için client-side fonksiyonları

-- Finansman verilerini alır ve hazırlar
function GetFinanceData()
    -- Sunucudan finanse edilen araç verilerini al
    local financedVehicles = lib.callback.await("jg-dealerships:server:get-financed-vehicles", false)
    
    -- Her araç için gerekli veri işlemleri
    for vehicleId, vehicleData in pairs(financedVehicles) do
        if vehicleData.financed and vehicleData.finance_data then
            -- Araç model bilgisini al
            local modelColumn = Framework.Client.GetModelColumn(vehicleData)
            local vehicleLabel
            
            if modelColumn then
                vehicleLabel = Framework.Client.GetVehicleLabel(modelColumn)
            end
            
            financedVehicles[vehicleId].vehicleLabel = vehicleLabel or modelColumn
            financedVehicles[vehicleId].finance_data = json.decode(vehicleData.finance_data)
        end
    end
    
    return {
        type = "manageFinance",
        vehicles = financedVehicles,
        config = Config,
        locale = Locale
    }
end

-- Finansman yönetim komutunu kaydet
local financeCommand = Config.MyFinanceCommand or "myfinance"

RegisterCommand(financeCommand, function()
    -- NUI Focus aç
    SetNuiFocus(true, true)
    
    -- Finansman arayüzünü göster
    SendNUIMessage(GetFinanceData())
end, false)

-- Finansman ödemesi yapma callback'i
RegisterNUICallback("finance-make-payment", function(data, callback)
    local plate = data.plate
    local paymentType = data.type
    
    -- Sunucuda ödeme işlemi yap
    local result = lib.callback.await("jg-dealerships:server:finance-make-payment", false, 
                                     plate, paymentType)
    
    -- Eğer NUI güncellemesi gerekiyorsa
    if data.sendNUI then
        SetNuiFocus(true, true)
        SendNUIMessage(GetFinanceData())
    end
    
    callback(result)
end)

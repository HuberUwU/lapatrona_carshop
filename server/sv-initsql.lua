-- String'i belirtilen ayırıcıya göre bölen yardımcı fonksiyon
local function SplitString(inputString, separator)
    local result = {}
    local pattern = "([^" .. separator .. "]+)"
    
    for match in string.gmatch(inputString, pattern) do
        -- Başındaki ve sonundaki boşlukları temizle
        local trimmedMatch = string.gsub(match, "^%s*(.-)%s*$", "%1")
        table.insert(result, trimmedMatch)
    end
    
    return result
end

-- SQL başlatma fonksiyonu
function InitSQL()
    -- AutoRunSQL config'i açık mı kontrol et
    if Config.AutoRunSQL then
        local success = pcall(function()
            local sqlFileName
            
            -- Framework'e göre doğru SQL dosyasını seç
            if Config.Framework == "QBCore" or Config.Framework == "Qbox" then
                sqlFileName = "run-qb.sql"
            else
                sqlFileName = "run-esx.sql"
            end
            
            -- SQL dosyasının tam yolunu oluştur
            local resourcePath = GetResourcePath(GetCurrentResourceName())
            local sqlFilePath = resourcePath .. "/install/" .. sqlFileName
            
            -- SQL dosyasını oku
            local file = assert(io.open(sqlFilePath, "rb"))
            local sqlContent = file:read("*all")
            file:close()
            
            -- SQL içeriğini noktalı virgüle göre böl
            local sqlStatements = SplitString(sqlContent, ";")
            
            -- SQL komutlarını transaction olarak çalıştır
            MySQL.transaction.await(sqlStatements)
        end)
        
        -- Hata durumunda bilgilendirici mesaj göster
        if not success then
            print("^1[SQL ERROR] There was an error while automatically running the required SQL. Don't worry, you just need to run the SQL file for your framework, found in the 'install' folder manually. If you've already ran the SQL code previously, and this error is annoying you, set Config.AutoRunSQL = false^0")
        end
    end
end

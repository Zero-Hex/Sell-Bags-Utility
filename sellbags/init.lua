local mq = require('mq')

-- Load the logic module
local sell_bags = require('sellbags.sell_bags')

-- This function handles all /sellbags commands
local function SellBags_Handler(...)
    local args = {...}
    if #args == 0 then
        sell_bags.ToggleUI()
        return
    end

    local command = args[1]:lower()
    table.remove(args, 1)
    local param = table.concat(args, " ")

    if command == 'ignore' then
        if param and param:lower() == 'cursor' then
            if mq.TLO.Cursor.ID() then
                local itemName = mq.TLO.Cursor.Name()
                local sectionName = mq.TLO.Me.Name()
                mq.cmdf('/ini sellbags_ignore.ini "%s" "%s" active', sectionName, itemName)
                print(string.format('\agAdded "%s" (from cursor) to ignore list.', itemName))
            else
                print('\arError: Your cursor is empty.')
            end
        elseif param and #param > 0 then
            local sectionName = mq.TLO.Me.Name()
            mq.cmdf('/ini sellbags_ignore.ini "%s" "%s" active', sectionName, param)
            print(string.format('\agAdded "%s" to ignore list.', param))
        else
            print('\arUsage: /sellbags ignore [Item Name|cursor]')
        end
    elseif command == 'remove' then
        if param and param:lower() == 'cursor' then
             if mq.TLO.Cursor.ID() then
                local itemName = mq.TLO.Cursor.Name()
                local sectionName = mq.TLO.Me.Name()
                mq.cmdf('/ini sellbags_ignore.ini "%s" "%s" removed', sectionName, itemName)
                print(string.format('\ayMarked "%s" (from cursor) as removed from ignore list.', itemName))
            else
                print('\arError: Your cursor is empty.')
            end
        elseif param and #param > 0 then
            local sectionName = mq.TLO.Me.Name()
            mq.cmdf('/ini sellbags_ignore.ini "%s" "%s" removed', sectionName, param)
            print(string.format('\ayMarked "%s" as removed from ignore list.', param))
        else
            print('\arUsage: /sellbags remove [Item Name|cursor]')
        end
    elseif command == 'list' then
        local sectionName = mq.TLO.Me.Name()
        local section = mq.TLO.Ini('sellbags_ignore.ini', sectionName)()
        if section and #section > 0 then
            print(string.format('\ay--- Ignore List for %s ---', mq.TLO.Me.Name()))
            print(string.format('\aw(Only "active" items are ignored by the seller)'))
            local items = {}
            for item in section:gmatch("[^|]+") do
                table.insert(items, item)
            end
            table.sort(items)
            for _, item in ipairs(items) do
                local value = mq.TLO.Ini('sellbags_ignore.ini', sectionName, item)()
                print(string.format('\aw- %s (%s)', item, value))
            end
        else
            print(string.format('\ayYour ignore list for %s is empty.', mq.TLO.Me.Name()))
        end
    elseif command == 'help' then
        print('\ay--- SellBags Command List ---')
        print('\ag/sellbags \aw- Toggles the main sell window.')
        print('\ag/sellbags ignore [Item Name|cursor] \aw- Adds an item to the ignore list.')
        print('\ag/sellbags remove [Item Name|cursor] \aw- Deactivates an item on the ignore list.')
        print('\ag/sellbags list \aw- Shows the current ignore list.')
        print('\ag/sellbags help \aw- Displays this help message.')
    else
        sell_bags.ToggleUI()
    end
end

-- Main script entry point
local function Main()
    print('\agSellBags runner script started. Type /sellbags help for a list of commands.')
    mq.bind('/sellbags', SellBags_Handler)
    sell_bags.Init()
    local wasMerchantOpen = mq.TLO.Window('MerchantWnd').Open()
    while not terminate do
        local isMerchantOpen = mq.TLO.Window('MerchantWnd').Open()
        if isMerchantOpen and not wasMerchantOpen then
            sell_bags.OnMerchantOpen()
        end
        if not isMerchantOpen and wasMerchantOpen then
            sell_bags.OnMerchantClose()
        end
        wasMerchantOpen = isMerchantOpen
        sell_bags.Loop()
        mq.delay(100)
    end
    sell_bags.Cleanup()
    mq.unbind('/sellbags')
    print('\arSellBags runner script ended.')
end

Main()
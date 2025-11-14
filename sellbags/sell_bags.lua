local mq = require('mq')
local ImGui = require('ImGui')

-- The module table that we will return at the end
local SellBags = {}

-- ===================================================================
-- == USER CONFIGURATION ==
-- ===================================================================
local DELAYS = {
    select = 1, -- Ticks to wait after selecting an item.
    sell   = 2, -- Ticks to wait after clicking the 'Sell' button.
    accept = 2, -- Ticks to wait after accepting a quantity window.
}
-- ===================================================================

local State = {
    isWindowOpen = false, isSelling = false, selectedBags = {},
    itemsToSell = {}, sellQueue = {}, totalValue = 0,
    sellStep = 'idle', stepDelay = 0, currentItem = nil,
    userClosed = false,
    merchantWasOpen = false,
    forcePosition = false,
    leaveOne = false,
}

-- == HELPER FUNCTIONS ==
local function IsMerchantOpen()
    return mq.TLO.Window('MerchantWnd').Open()
end

local function GetInventoryBags()
    local bags = {}
    for slot = 23, 32 do
        local item = mq.TLO.Me.Inventory(slot)
        if item and item() and item.Container then
            bags[slot] = { name = item.Name(), slots = item.Container() }
        end
    end
    return bags
end

local function GetItemsInSelectedBags()
    local items = {}
    State.totalValue = 0
    local sectionName = mq.TLO.Me.Name()
    for slot, selected in pairs(State.selectedBags) do
        if selected then
            local bag = mq.TLO.Me.Inventory(slot)
            if bag and bag() and bag.Item then
                for i = 1, bag.Container() do
                    local item = bag.Item(i)
                    if item and item() and item.Value and item.NoDrop then
                        local itemName = item.Name()
                        if mq.TLO.Ini('sellbags_ignore.ini', sectionName, itemName)() ~= 'active' then
                            local itemValue = item.Value()
                            local isNoDrop = item.NoDrop()
                            if type(itemValue) == 'number' and not isNoDrop and itemValue > 0 then
                                local stackSize = (item.Stack and item.Stack()) or 1
                                -- If leaveOne is enabled, skip items with only 1, or reduce quantity for stacks
                                if State.leaveOne and stackSize == 1 then
                                    -- Skip this item entirely
                                else
                                    local quantityToSell = State.leaveOne and (stackSize - 1) or stackSize
                                    table.insert(items, {
                                        name = itemName,
                                        stack = stackSize,
                                        quantityToSell = quantityToSell,
                                        value = itemValue * quantityToSell
                                    })
                                    State.totalValue = State.totalValue + (itemValue * quantityToSell)
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return items
end

-- == SELLING STATE MACHINE ==
local function ManageSellState()
    if State.stepDelay > 0 then
        State.stepDelay = State.stepDelay - 1
        return
    end
    if State.sellStep == 'idle' then
        if #State.sellQueue == 0 then
            print('\agFinished selling all items.')
            State.isSelling = false
            State.itemsToSell = GetItemsInSelectedBags()
            return
        end
        State.currentItem = table.remove(State.sellQueue, 1)
        State.sellStep = 'select_item'
    end
    if State.sellStep == 'select_item' then
        local safeName = State.currentItem.name:gsub('"', '""')
        mq.cmdf('/nomodkey /itemnotify "${FindItem[%s]}" leftmouseup', safeName)
        State.stepDelay = DELAYS.select
        State.sellStep = 'click_sell'
    elseif State.sellStep == 'click_sell' then
        mq.cmd('/notify MerchantWnd MW_Sell_Button leftmouseup')
        State.stepDelay = DELAYS.sell
        State.sellStep = 'check_quantity'
    elseif State.sellStep == 'check_quantity' then
        local qtyWnd = mq.TLO.Window and mq.TLO.Window('QuantityWnd')
        if qtyWnd and qtyWnd.Open and qtyWnd.Open() then
            State.sellStep = 'set_quantity'
        else
            State.sellStep = 'idle'
        end
    elseif State.sellStep == 'set_quantity' then
        -- If we need to sell a specific quantity (not the full stack), set it
        if State.currentItem.quantityToSell and State.currentItem.quantityToSell < State.currentItem.stack then
            mq.cmdf('/notify QuantityWnd QTYW_Slider newvalue %d', State.currentItem.quantityToSell)
        end
        State.sellStep = 'click_accept'
    elseif State.sellStep == 'click_accept' then
        mq.cmd('/notify QuantityWnd QTYW_Accept_Button leftmouseup')
        State.stepDelay = DELAYS.accept
        State.sellStep = 'idle'
    end
end

-- == UI FUNCTION ==
local function RenderUI()
    if not State.isWindowOpen then return end
    if State.forcePosition then
        ImGui.SetNextWindowPos(100, 100)
        State.forcePosition = false
    end
    local flags = bit32.bor(ImGui.WindowFlags_AlwaysAutoResize)
    local visible, new_open_state = ImGui.Begin('Sell Bags Utility', State.isWindowOpen, flags)
    if State.isWindowOpen and not new_open_state then
        State.userClosed = true
    end
    State.isWindowOpen = new_open_state
    if visible then
        ImGui.Text("Sells items not on your ignore list.")
        ImGui.Separator()
        local leaveOneChanged = ImGui.Checkbox('Leave 1 of each item', State.leaveOne)
        if leaveOneChanged ~= State.leaveOne then
            State.leaveOne = leaveOneChanged
            State.itemsToSell = GetItemsInSelectedBags()
        end
        ImGui.Separator()
        ImGui.Text('Select bags to sell items from:')
        local bags = GetInventoryBags()
        local selectionChanged = false
        for slot, bag in pairs(bags) do
            local selected = State.selectedBags[slot] or false
            local newSelected = ImGui.Checkbox(bag.name .. '##' .. slot, selected)
            if newSelected ~= selected then
                State.selectedBags[slot] = newSelected
                selectionChanged = true
            end
        end
        if selectionChanged then
            State.itemsToSell = GetItemsInSelectedBags()
        end
        ImGui.Separator()
        if next(State.itemsToSell) then
            ImGui.Text('Items to sell:')
            for _, item in ipairs(State.itemsToSell) do
                if item.quantityToSell and item.quantityToSell < item.stack then
                    ImGui.Text(string.format('%s (%d of %d)', item.name, item.quantityToSell, item.stack))
                else
                    ImGui.Text(string.format('%s (x%d)', item.name, item.stack))
                end
            end
            ImGui.Separator()
            -- MODIFIED: Convert total copper value to platinum for display
            ImGui.Text(string.format('Total value: %.2f platinum', State.totalValue / 1000))
            if State.isSelling then
                ImGui.Button('Selling in Progress...')
            else
                if ImGui.Button('Sell All Items') then
                    local cursorId = mq.TLO.Cursor and mq.TLO.Cursor.ID and mq.TLO.Cursor.ID()
                    if type(cursorId) == 'number' and cursorId > 0 then
                        print('\arError: Your cursor is not empty! Please clear it first.')
                    elseif not IsMerchantOpen() then
                        print('\arError: Please open a merchant window first.')
                    elseif #State.itemsToSell > 0 then
                        State.sellQueue = State.itemsToSell
                        State.isSelling = true
                        State.sellStep = 'idle'
                        State.itemsToSell = {}
                    else
                        print('\ayNo valuable items found in selected bags.')
                    end
                end
            end
        else
            ImGui.Text('No valuable items to sell in selected bags.')
        end
    end
    ImGui.End()
end

-- == PUBLIC MODULE FUNCTIONS ==
function SellBags.ToggleUI()
    State.isWindowOpen = not State.isWindowOpen
    if State.isWindowOpen then
        State.userClosed = false
        State.forcePosition = true
        State.itemsToSell = GetItemsInSelectedBags()
    end
end
function SellBags.OnMerchantOpen()
    if not State.merchantWasOpen then
        State.userClosed = false
    end
    State.merchantWasOpen = true
    if not State.userClosed and not State.isWindowOpen then
        State.isWindowOpen = true
        State.forcePosition = true
        State.itemsToSell = GetItemsInSelectedBags()
    end
end
function SellBags.OnMerchantClose()
    if State.isWindowOpen then
        State.isWindowOpen = false
    end
    State.merchantWasOpen = false
end
function SellBags.Init()
    mq.imgui.init('SellBags', RenderUI)
end
function SellBags.Loop()
    if State.isSelling then
        ManageSellState()
    end
end
function SellBags.Cleanup()
    mq.imgui.shutdown('SellBags')
end

return SellBags


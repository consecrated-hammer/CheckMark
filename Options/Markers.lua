local addonName, ns = ...
local HC = ns.HammerCore
local O, T = HC.UI, HC.Theme

-- Who gets which marker: who goes first, the role markers and fill order
-- (all per profile), regulars and learning (shared by every profile).

local ICONS = {
    rules = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8",
    roles = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_3",
    fill = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1",
    regulars = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_6",
    learning = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_5",
}

local function markerName(marker) return ns.MARKER_NAMES[marker] or "None" end

local function changed()
    if ns.refreshPopup then ns.refreshPopup() end
    if ns.MarkWindow and ns.MarkWindow:IsShown() then ns.MarkWindow:Refresh() end
    if ns.Preview then ns.Preview:Refresh() end
end

-- Refreshes the visible list after regulars change, keeping its selected tab.
local function rebuild()
    changed()
    if HC.Settings:IsShown() and HC.Settings.selected == "Markers" then HC.Settings:Select("Markers") end
end

-- A marker select with icon: get() -> marker, set(marker), note(marker) ->
-- who else has it. none adds a "None" choice.
local function markerSelect(row, width, get, set, note, none)
    local button = O.SelectButton(row, width, 28)
    button:SetPoint("RIGHT", row, "RIGHT", -O.CELL_INSET, 0)
    button.Text:ClearAllPoints()
    button.Text:SetPoint("LEFT", 34, 0)
    button.Text:SetPoint("RIGHT", -26, 0)
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("LEFT", 8, 0)
    local markers = {}
    if none then markers[1] = 0 end
    for marker = 1, 8 do markers[#markers + 1] = marker end

    local function render()
        local marker = get() or 0
        button:SetText(markerName(marker))
        if marker > 0 then icon:SetTexture(ns.MARKER_TEXTURES[marker]); icon:Show() else icon:Hide() end
    end
    local menu
    local function ensureMenu()
        if menu then return end
        menu = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        menu:SetSize(188, #markers * 28 + 10)
        menu:SetFrameStrata("FULLSCREEN_DIALOG")
        menu:SetFrameLevel(200)
        menu:SetClampedToScreen(true)
        T.Surface(menu, "menu", "menuEdge")
        menu.items = {}
        for index, marker in ipairs(markers) do
            local item = CreateFrame("Button", nil, menu, "BackdropTemplate")
            item:SetSize(178, 26)
            item:SetPoint("TOPLEFT", 5, -5 - (index - 1) * 28)
            T.Surface(item, "rail")
            local itemIcon = item:CreateTexture(nil, "ARTWORK")
            itemIcon:SetSize(18, 18); itemIcon:SetPoint("LEFT", 8, 0)
            if marker > 0 then itemIcon:SetTexture(ns.MARKER_TEXTURES[marker]) else itemIcon:Hide() end
            local text = item:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
            text:SetPoint("LEFT", 34, 0); text:SetPoint("RIGHT", -70, 0); text:SetText(markerName(marker))
            text:SetJustifyH("LEFT")
            item.note = item:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
            item.note:SetPoint("RIGHT", -7, 0); item.note:SetWidth(62); item.note:SetJustifyH("RIGHT")
            local function paint(hovered)
                item:SetBackdropColor(T.Unpack(((get() or 0) == marker or hovered) and "menuActive" or "rail"))
            end
            item.paint = paint
            item:SetScript("OnClick", function() menu:Hide(); set(marker); render() end)
            item:HookScript("OnEnter", function() paint(true) end)
            item:HookScript("OnLeave", function() paint(false) end)
            item.marker = marker
            menu.items[index] = item
        end
        menu:SetScript("OnUpdate", function(self)
            if not self:IsMouseOver() and not button:IsMouseOver()
                and IsMouseButtonDown and IsMouseButtonDown("LeftButton") then
                self:Hide()
            end
        end)
        menu:Hide()
    end
    button:SetScript("OnClick", function(self)
        ensureMenu()
        if menu:IsShown() then menu:Hide(); return end
        for _, item in ipairs(menu.items) do
            item.note:SetText(note and note(item.marker) or "")
            item.paint(false)
        end
        menu:ClearAllPoints(); menu:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, -5); menu:Show()
    end)
    row:HookScript("OnHide", function() if menu then menu:Hide() end end)
    render()
    return button, render, function() if menu then menu:Hide() end end
end

-- Dragging changes only the saved plan, and commits once at a valid slot.
local function fillStrip(panel, y)
    local row = O.Row(panel, y, 40, "Fill order",
        "Drag a marker to a new slot. Drop inserts it there; the other markers move along.")
    local icons, drag = {}, nil
    -- One Escape target survives page reconstruction. Hiding it cancels any
    -- previous owner before the new strip installs its scripts.
    local monitor = ns.FillOrderDragMonitor
    if not monitor then
        monitor = CreateFrame("Frame", "CheckMarkFillOrderDrag", UIParent)
        ns.FillOrderDragMonitor = monitor
        UISpecialFrames = UISpecialFrames or {}
        table.insert(UISpecialFrames, "CheckMarkFillOrderDrag")
    end
    monitor:Hide()
    monitor.hcDragOwner = row
    monitor:SetSize(24, 24)
    monitor:SetFrameStrata("TOOLTIP")
    monitor:EnableMouse(false)
    if not monitor.icon then
        monitor.icon = monitor:CreateTexture(nil, "ARTWORK")
        monitor.icon:SetAllPoints()
    end
    local insertion = row:CreateTexture(nil, "OVERLAY")
    insertion:SetSize(2, 32)
    insertion:SetColorTexture(1, 0.82, 0.2, 1)
    insertion:Hide()
    local function render()
        local order = ns.Assign.FillOrder(ns.db.fill_order)
        for index, marker in ipairs(order) do
            icons[index].marker = marker
            icons[index].tex:SetTexture(ns.MARKER_TEXTURES[marker])
        end
    end
    -- The cursor selects a gap, before or after an icon's midpoint. Removing
    -- the source later adjusts that gap once, preserving insertion semantics.
    local function target()
        local x, y = GetCursorPosition()
        local scale = row:GetEffectiveScale()
        x, y = x / scale, y / scale
        if x < icons[1]:GetLeft() - 8 or x > icons[8]:GetRight() + 8
            or y < icons[1]:GetBottom() - 10 or y > icons[1]:GetTop() + 10 then return end
        for index, button in ipairs(icons) do
            if x < button:GetLeft() + button:GetWidth() / 2 then return index end
        end
        return 9
    end
    local function feedback()
        local x, y = GetCursorPosition()
        local scale = monitor:GetEffectiveScale()
        monitor:ClearAllPoints()
        monitor:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / scale, y / scale)
        local gap = target()
        insertion:Hide()
        if gap then
            insertion:ClearAllPoints()
            if gap <= 8 then insertion:SetPoint("CENTER", icons[gap], "LEFT", -2, 0)
            else insertion:SetPoint("CENTER", icons[8], "RIGHT", 2, 0) end
            insertion:Show()
        end
    end
    local function valid()
        return drag and ns.db == drag.db and ns.db.fill_order == drag.order
            and HC.Profiles:Active() == drag.profile and row:IsShown()
            and not InCombatLockdown()
    end
    local function cancel()
        drag = nil
        if monitor.hcDragOwner == row then monitor:Hide() end
        insertion:Hide()
        for _, button in ipairs(icons) do button:SetAlpha(1) end
    end
    local function finish()
        local gap = target()
        local slot = drag and gap and (gap > drag.index and gap - 1 or gap)
        if valid() and slot and slot ~= drag.index then
            local order = ns.Assign.FillOrder(drag.order)
            local marker = table.remove(order, drag.index)
            table.insert(order, slot, marker)
            ns.db.fill_order = order
            cancel(); render(); changed()
        else cancel() end
    end
    -- Each theme has its own strip and they share the monitor, so a strip takes
    -- it over when a drag starts on it.
    local function claim()
        monitor.hcDragOwner = row
        monitor:SetScript("OnHide", cancel)
        monitor:SetScript("OnUpdate", function()
            if not valid() then cancel(); return end
            feedback()
            if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then finish() end
        end)
    end
    claim()
    for index = 1, 8 do
        local button = CreateFrame("Button", nil, row)
        button:SetSize(24, 24)
        button:SetPoint("RIGHT", row, "RIGHT", -O.CELL_INSET - (8 - index) * 28, 0)
        button.tex = button:CreateTexture(nil, "ARTWORK")
        button.tex:SetAllPoints()
        button:RegisterForDrag("LeftButton")
        button:SetScript("OnDragStart", function()
            cancel()
            if InCombatLockdown() then return end
            claim()
            drag = { index = index, db = ns.db, order = ns.db.fill_order, profile = HC.Profiles:Active() }
            button:SetAlpha(0.3)
            GameTooltip:Hide()
            monitor:SetScale(row:GetEffectiveScale() / UIParent:GetEffectiveScale())
            monitor.icon:SetTexture(ns.MARKER_TEXTURES[button.marker])
            monitor:Show()
            feedback()
        end)
        button:SetScript("OnDragStop", finish)
        button:SetScript("OnEnter", function(self)
            if drag then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(index .. ". " .. markerName(self.marker))
            GameTooltip:AddLine("Drag to a new slot.", 0.85, 0.85, 0.85)
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", function() GameTooltip:Hide() end)
        icons[index] = button
    end
    row:HookScript("OnHide", cancel)
    row.dragIcons, row.dragMonitor, row.dragInsertion = icons, monitor, insertion
    O.OnRefresh(panel, function() cancel(); render() end)
    render()
    return row, row.hcNextY
end

local function regularRow(panel, y, item)
    local title = item.label
    if item.account and item.seen then title = title .. " (last seen as " .. item.seen .. ")" end
    local row = O.Row(panel, y, 34, title, item.account and "A Battle.net friend: matches all their characters."
        or "One character.")
    local remove = O.Button(row, 26, 24)
    remove:SetPoint("RIGHT", row, "RIGHT", -O.CELL_INSET, 0)
    remove:SetText("x")
    O.AttachHint(remove, "Remove", function() return "Forget " .. item.label .. "." end)
    remove:SetScript("OnClick", function() ns.Assign.Forget(item.key); rebuild() end)
    local select, render, closeSelect = markerSelect(row, 130, function() return item.marker end, function(marker)
        ns.Assign.SetMarker(item.key, marker)
        item.marker = marker
        changed()
    end)
    select:ClearAllPoints()
    select:SetPoint("RIGHT", remove, "LEFT", -8, 0)
    local kind = O.FontString(row, "GameFontHighlightSmall", item.pinned and "accent" or "muted")
    kind:SetPoint("RIGHT", select, "LEFT", -10, 0)
    kind:SetText(item.pinned and "Pinned" or "Learned")
    if row.Title then row.Title:SetPoint("RIGHT", kind, "LEFT", -10, 0) end
    row.remove = remove
    row.SetItem = function(self, value)
        local owner = panel.hcHeaderOwner or panel
        if self.searchLabel and owner.hcRows and owner.hcRows[self.searchLabel] == self then
            owner.hcRows[self.searchLabel] = nil
        end
        self.searchLabel = nil
        if not value or value.key ~= item.key then closeSelect() end
        self:SetShown(value ~= nil)
        if not value then return end
        item = value
        local label = item.label
        if item.account and item.seen then label = label .. " (last seen as " .. item.seen .. ")" end
        self.Title:SetText(label)
        self.hcHintTitle = label
        self.hcHint = item.account and "A Battle.net friend: matches all their characters." or "One character."
        O.RegisterRow(panel, self, label)
        self.searchLabel = label
        kind:SetText(item.pinned and "Pinned" or "Learned")
        render()
    end
    return row, row.hcNextY
end

-- The first marker no pinned regular has.
local function freeMarker()
    local taken = {}
    for _, item in ipairs(ns.Assign.List()) do if item.pinned then taken[item.marker] = true end end
    for _, marker in ipairs(ns.Assign.FillOrder(ns.db.fill_order)) do
        if not taken[marker] then return marker end
    end
    return 1
end

local function assignments(panel, y)
    local db = ns.db
    O.SetScope(panel, "shared")
    _, y = O.ScopeLegend(panel, y)

    _, y = O.ActionButton(panel, y, "Mark the party", function()
        if ns.isEligibleGroup() then ns.MarkWindow:Open() else ns.MarkWindow:Test() end
    end, "Open the marking window. Click each member to mark them; solo opens a sample party. Unavailable in combat.", "primary")
    O.SetScope(panel, "profile")
    _, y = O.Header(panel, "Who goes first", y, ICONS.rules)
    local values, labels = {}, {}
    for index, rule in ipairs(ns.Assign.RULES) do values[index], labels[index] = rule.value, rule.label end
    y = O.Columns(panel, 1, y)
    local ruleRow, ruleButton
    ruleRow, y, ruleButton = O.Dropdown(panel, "Who goes first", "Decides who gets their marker first when two choices clash.",
        y, values, labels, function() return db.marker_rules end,
        function(value) db.marker_rules = value; changed() end)
    -- Measure with the actual control font, preserving title and arrow room.
    local measure = ruleButton:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    local widest = 0
    for _, label in ipairs(labels) do measure:SetText(label); widest = math.max(widest, (measure:GetStringWidth() or 0) > 0 and measure:GetStringWidth() or #label * 8) end
    measure:Hide()
    ruleButton:SetWidth(math.min(widest + 48,
        ruleRow.hcWidth - ((ruleRow.Title:GetStringWidth() or 0) > 0 and ruleRow.Title:GetStringWidth() or 110) - O.CELL_INSET * 2 - 36))
    local where
    where, y = O.Text(panel, "", y)
    -- The sentence mirrors Assign.Plan; it describes the rule without
    -- changing the saved rule value or assignment decisions.
    local orders = {
        REGULARS_ROLES = "party picks, pinned people, tank and healer, learned people, fill order.",
        ROLES_REGULARS = "party picks, tank and healer, pinned people, learned people, fill order.",
        REGULARS = "party picks, pinned people, learned people, fill order.",
        ROLES = "party picks, tank and healer, fill order.",
        FILL = "party picks, fill order.",
    }
    if where.SetWordWrap then where:SetWordWrap(false) end
    panel.assignmentOrder = where
    O.AttachTitleHint(panel, where, "Assignment order", function()
        local order = orders[db.marker_rules] or orders.REGULARS_ROLES
        return "First, " .. order:gsub("party picks", "anyone you pick by hand in this party"):gsub(", ", ", then ")
    end)
    O.OnRefresh(panel, function()
        local order = orders[db.marker_rules] or orders.REGULARS_ROLES
        where:SetText(order:gsub("party picks", "Your picks"):gsub("tank and healer", "tank/healer")
            :gsub("learned people", "learned"):gsub(", ", " > "))
    end)

    y = O.Columns(panel, 2, y)
    _, y = O.Header(panel, "Role markers", y, ICONS.roles)
    for _, slot in ipairs(ns.ROLE_SLOTS) do
        local row = O.Row(panel, y, 34, ns.ROLE_SLOT_LABELS[slot], "The marker for the party's " .. ns.ROLE_SLOT_LABELS[slot]:lower() .. ".")
        local _, render = markerSelect(row, 140, function() return db.role_template[slot] or 0 end, function(marker)
            db.role_template[slot] = marker
            changed()
        end, function(marker)
            for _, other in ipairs(ns.ROLE_SLOTS) do
                if other ~= slot and marker > 0 and db.role_template[other] == marker then return ns.ROLE_SLOT_LABELS[other] end
            end
        end, true)
        O.OnRefresh(panel, render)
        y = row.hcNextY
    end

    _, y = O.Text(panel, "Each marker is used once. If two people want the same one, the earlier rule wins and the other takes the next free marker.", y)
    y = O.Columns(panel, 1, y)
    _, y = O.Header(panel, "Fill order", y, ICONS.fill)
    _, y = fillStrip(panel, y)
    _, y = O.Text(panel, "First to last. Drag a marker between icons; the line shows where it will drop.", y)

    _, y = O.PageReset(panel, y, function()
        db.role_template = { TANK = ns.Assign.ROLE_DEFAULT.TANK, HEALER = ns.Assign.ROLE_DEFAULT.HEALER }
        db.fill_order = ns.Assign.FillOrder(nil)
        db.marker_rules = ns.DEFAULT_DB.marker_rules
        changed()
    end, "Reset assignments")
    return y
end

local function regulars(panel, y)
    O.SetScope(panel, "shared")
    local db = ns.db
    _, y = O.Header(panel, "People", y, ICONS.regulars)
    _, y = O.Text(panel, "Pinned people always get the marker you chose. Learned people are ones CheckMark remembers from your clicks.", y)
    local list = CreateFrame("Frame", nil, panel)
    list:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, y)
    list:SetSize(O.CONTENT_WIDTH + O.PAD * 2, 1)
    list.hcColumns = 1
    list.hcHeaderOwner = panel.hcHeaderOwner or panel
    local rows, bottoms, listY = {}, {}, 0
    panel.regularRows = rows
    local note = O.FontString(list, "GameFontHighlightSmall", "muted")
    note:SetWidth(O.CONTENT_WIDTH)
    note:SetJustifyH("LEFT")
    local controls = CreateFrame("Frame", nil, panel)
    controls:SetSize(O.CONTENT_WIDTH + O.PAD * 2, 1)
    controls.hcColumns = 2
    controls.hcRefresh = panel.hcRefresh
    controls.hcRefreshAll = panel.hcRefreshAll
    controls.hcHeaderOwner = panel.hcHeaderOwner or panel
    local listTop = y
    controls:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, listTop)
    y = -4
    _, y = O.Header(controls, "Learning and party sharing", y, ICONS.learning)
    for _, spec in ipairs({
        { "Learn from my choices", "Remember your CheckMark choices. Learned markers come after pinned people and roles, and only apply when pinned people are included.", "learn_mine" },
        { "Share with the party", "Tell party members running CheckMark who you marked with what.", "share_party" },
        { "Learn from the party", "Learn from what party members running CheckMark mark.", "learn_party" },
    }) do
        _, y = O.Check(controls, spec[1], spec[2], y,
            function() return db[spec[3]] ~= false end,
            function(value) db[spec[3]] = value end)
    end

    -- Full width: half a row is too narrow for these labels.
    y = O.Columns(controls, 1, y)
    _, y = O.DynamicDropdown(controls, "Add a Battle.net friend", "Pin a friend's account: they keep the marker on every character.", y,
        function()
            ns.Identity:RefreshFriends()
            local vals, labs = { "" }, { "Choose a friend" }
            local list = ns.Assign.List()
            local known = {}
            for _, item in ipairs(list) do if item.pinned and item.account then known[item.label] = true end end
            for _, friend in ipairs(ns.Identity.friends) do
                if not known[friend.tag] then
                    vals[#vals + 1] = friend.tag
                    labs[#labs + 1] = friend.character and (friend.tag .. " (" .. friend.character .. ")") or friend.tag
                end
            end
            return vals, labs
        end,
        function() return "" end,
        function(tag)
            if tag == "" then return end
            local character
            for _, friend in ipairs(ns.Identity.friends) do if friend.tag == tag then character = friend.character end end
            ns.Assign.PinTag(tag, freeMarker(), character)
            rebuild()
        end)
    _, y = O.DynamicDropdown(controls, "Add a party member", "Pin someone in your party to the marker they have now.", y,
        function()
            local vals, labs = { "" }, { "Choose a member" }
            for _, slot in ipairs(ns.Assign.Plan(ns.Identity.Label(ns.getGroupMembers()))) do
                if slot.marker > 0 and not ns.Assign.IsPinned(slot.member) then
                    vals[#vals + 1] = slot.member.key
                    labs[#labs + 1] = slot.member.label .. " (" .. markerName(slot.marker) .. ")"
                end
            end
            return vals, labs
        end,
        function() return "" end,
        function(key)
            if key == "" then return end
            for _, slot in ipairs(ns.Assign.Plan(ns.getGroupMembers())) do
                if slot.member.key == key then ns.Assign.Pin(slot.member, slot.marker) end
            end
            rebuild()
        end)
    y = O.Columns(controls, 2, y)
    _, y = O.ActionButton(controls, y, "Forget learned", function()
        local count = ns.Assign.LearnedCount()
        if count == 0 then HC.Print("No learned people to forget."); return end
        HC.Dialog:Confirm({ title = "Forget learned", text = "Forget " .. count .. " learned "
            .. (count == 1 and "person" or "people") .. "? Pinned people stay.", accept = "Forget",
            onAccept = function() ns.Assign.ForgetLearned(); rebuild() end })
    end, "Remove all unpinned learned people from every profile. Pinned people and this party's current picks stay. Learning remains enabled and may learn them again.", "danger")


    local controlsBottom, pageBottom = O.Flush(controls, y)
    controls:SetHeight(-controlsBottom + 4)
    listTop = listTop + controlsBottom - 8
    list:ClearAllPoints()
    list:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, listTop)
    local function refreshRegulars()
        local items = ns.Assign.List()
        local count = #items
        -- Remove the old index before reusing rows, including reordered names.
        for _, row in ipairs(rows) do
            local owner = list.hcHeaderOwner
            if row.searchLabel and owner.hcRows[row.searchLabel] == row then owner.hcRows[row.searchLabel] = nil end
            row.searchLabel = nil
        end
        while #rows < count do
            local index = #rows + 1
            rows[index], listY = regularRow(list, listY, { label = "", marker = 1 })
            bottoms[index] = listY
        end
        local labels = {}
        for _, item in ipairs(items) do labels[item.label] = (labels[item.label] or 0) + 1 end
        for _, item in ipairs(items) do
            if labels[item.label] > 1 then item.label = item.label .. " (" .. item.key .. ")" end
        end
        for index, row in ipairs(rows) do row:SetItem(index <= count and items[index] or nil) end
        local bottom = count > 0 and bottoms[count] or 0
        local message = #items == 0 and "Nobody yet. Pin someone from the marking window, or add a friend above."
            or nil
        note:SetShown(message ~= nil)
        if message then
            note:SetText(message)
            note:ClearAllPoints()
            note:SetPoint("TOPLEFT", O.PAD, bottom - 4)
            bottom = bottom - note:GetStringHeight() - 12
        end
        list:SetHeight(math.max(1, -bottom))
        pageBottom = listTop + bottom - 8
        if panel.hcSetBottom then panel.hcSetBottom(pageBottom) end
    end
    -- A theme's own copy of this page takes over when it comes back.
    panel.hcRestore = function() ns.RefreshRegularsSearch = refreshRegulars end
    panel.hcRestore()
    O.OnRefresh(panel, refreshRegulars)
    refreshRegulars()
    return pageBottom
end

HC.Settings:NewPage({
    name = "Markers",
    title = "Markers",
    group = "main",
    description = "Who gets which marker.",
    headerAction = ns.LivePreviewAction,
    profileScope = function(tab) return tab == "Assignments" end,
    tabs = {
        { name = "Assignments", build = assignments },
        { name = "People", build = regulars, columns = 2 },
    },
})

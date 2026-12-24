local _, ns = ...
local N = ns.N
local M = N.Media
local L = N.L

local function uc(c) return c[1], c[2], c[3], c[4] or 1 end

-- Settings search: widgets note their label and page while a page is built.
local searchIndex, indexedMode = {}, nil
local searchCtx
local function noteLabel(label, widget, kind)
    if not searchCtx or type(label) ~= "string" or label == "" then return end
    local list = searchCtx.list
    list[#list + 1] = { label = label, widget = widget, kind = kind }
end
for _, spec in ipairs({ { "MakeCheckbox" }, { "MakeSlider" }, { "MakeDropdown" }, { "MakeColorPicker" },
    { "MakeLabeledPicker" }, { "MakeCard", "section" } }) do
    local orig = N[spec[1]]
    if orig then
        N[spec[1]] = function(...)
            local w = orig(...)
            noteLabel((select(2, ...)), w, spec[2])
            return w
        end
    end
end

local function ActionButton(parent, label, onClick)
    local b = CreateFrame("Button", nil, parent)
    b._rowHeight = 28
    N.SkinButton(b)
    local fs = N.FontString(b, 12)
    fs:SetPoint("CENTER")
    fs:SetText(label)
    b:SetScript("OnClick", onClick)
    noteLabel(label, b)
    return b
end

local HEADER  = 42
local TAB_H   = 32
local BODY_TOP = HEADER + TAB_H + 12
local MODEBAR = 44
local RAIL_W  = 200
local WIN_W   = 700
local WIN_H   = 660
local RAIL_CW = WIN_W - RAIL_W - 30
local FLOW_CW = WIN_W - 32
local CONTENT_W = FLOW_CW
N.CONTENT_WIDTH = FLOW_CW
local vHair

local window, scroll, scrollChild, subnavHost, railScroll, railChild, modeLabel
local topTabButtons = {}
local subNavPool = {}
local modeButtons = {}
local panelCache = {}
local activeTab, activeSub
local lastSubOf = {}
local statsText, statsTicker


local function NewPanel(twoCol)
    local p = CreateFrame("Frame", nil, scrollChild)
    p:SetPoint("TOPLEFT")
    p:SetPoint("TOPRIGHT")
    p:Hide()

    if twoCol then
        local colW = math.floor((N.CONTENT_WIDTH - 14) / 2)
        p._cardW = colW
        p._colY = { -4, -4 }
        function p:AddCard(card)
            local i = (self._colY[1] >= self._colY[2]) and 1 or 2
            card:SetParent(self)
            card:ClearAllPoints()
            card:SetPoint("TOPLEFT", self, "TOPLEFT", (i == 1) and 2 or (colW + 12), self._colY[i])
            self._colY[i] = self._colY[i] - card:GetHeight() - 14
            self:SetHeight(math.max(-self._colY[1], -self._colY[2]) + 10)
        end
        function p:AddSection(text)
            local y = math.min(self._colY[1], self._colY[2])
            if y < -8 then y = y - 6 end
            local fs = N.FontString(self, 13)
            fs:SetPoint("TOPLEFT", self, "TOPLEFT", 4, y)
            fs:SetTextColor(uc(M.color.accentBright))
            fs:SetText(text)
            local line = self:CreateTexture(nil, "ARTWORK")
            line:SetColorTexture(uc(M.color.line))
            line:SetHeight(1)
            line:SetPoint("TOPLEFT", self, "TOPLEFT", 2, y - 22)
            line:SetPoint("TOPRIGHT", self, "TOPRIGHT", -2, y - 22)
            self._colY[1], self._colY[2] = y - 32, y - 32
            self:SetHeight(-self._colY[1] + 10)
        end
    else
        p._cardW = N.CONTENT_WIDTH
        p._y = -4
        function p:AddCard(card)
            card:SetParent(self)
            card:ClearAllPoints()
            card:SetPoint("TOPLEFT", self, "TOPLEFT", 2, self._y)
            card:SetPoint("TOPRIGHT", self, "TOPRIGHT", -2, self._y)
            self._y = self._y - card:GetHeight() - 12
            self:SetHeight(-self._y + 10)
        end
        function p:AddSection(text)
            local y = self._y
            local fs = N.FontString(self, 13)
            fs:SetPoint("TOPLEFT", self, "TOPLEFT", 4, y)
            fs:SetTextColor(uc(M.color.accentBright))
            fs:SetText(text)
            local line = self:CreateTexture(nil, "ARTWORK")
            line:SetColorTexture(uc(M.color.line))
            line:SetHeight(1)
            line:SetPoint("TOPLEFT", self, "TOPLEFT", 2, y - 22)
            line:SetPoint("TOPRIGHT", self, "TOPRIGHT", -2, y - 22)
            self._y = y - 32
            self:SetHeight(-self._y + 10)
        end
    end
    return p
end

local MODE_TITLES = {
    party = "Party Frames", raid = "Raid Frames",
    ownPet = "Own Pet Frame", groupPets = "Group Pet Frames", npc = "NPC Companion Frames",
    partyTargets = "Party Target Frames",
    spotlight = "Spotlight Frame",
    playerFrame = "Player Frame",
    targetFrame = "Target Frame",
}

-- The Enabled ticks of the pet frames sit on several pages: drop the cached ones so they read the new value.
local function DropPages(modes)
    for _, m in ipairs(modes) do
        N.OptionsDropPanels("general/flow/" .. m)
        N.OptionsDropPanels("appearance/flow/" .. m)
    end
end

local function BuildGeneralOverview(p, key)
    if N.PET_KEYS[key] or key == "spotlight" or key == "playerFrame" or key == "targetFrame" then
        local pc = N.MakeCard(p, L[MODE_TITLES[key]])
        pc:AddRow(N.MakeCheckbox(pc, L["Enabled"],
            function() return N.db[key].enabled end,
            function(v)
                N:Set(key .. ".enabled", v)
                DropPages({ "party", "raid" })
                N.OptionsDropPanels("appearance/flow/" .. key)
            end))
        if key == "playerFrame" then
            pc:AddRow(N.MakeCheckbox(pc, L["Show when solo"],
                function() return N.db.playerFrame.showSolo end,
                function(v) N:Set("playerFrame.showSolo", v) end))
        end
        if key == "targetFrame" then
            local sy = N.MakeCheckbox(pc, L["Sync with Player settings"],
                function() return N.Profiles.IsTargetSynced() end,
                function(v) N.Profiles.SetTargetSync(v) end)
            N.SetTip(sy, L["Sync with Player settings"], L["SYNCPLAYER_TIP"])
            pc:AddRow(sy)
        end
        if key == "npc" then
            local mv = N.MakeCheckbox(pc, L["NPC_MOVE_COMPANIONS"],
                function() return N.db.npc.moveCompanions end,
                function(v) N:Set("npc.moveCompanions", v) end)
            N.SetTip(mv, L["NPC_MOVE_COMPANIONS"], L["NPC_MOVE_TIP"])
            pc:AddRow(mv)
        end
        local hint = N.FontString(pc, 11)
        hint:SetPoint("TOPLEFT", pc, "TOPLEFT", N.CARD_PAD, pc._y)
        hint:SetWidth(pc:GetWidth() - 2 * N.CARD_PAD)
        hint:SetJustifyH("LEFT")
        hint:SetTextColor(uc(M.color.textDim))
        hint:SetText(L["PET_HINT_" .. key])
        hint:SetHeight(hint:GetStringHeight() + 4)
        pc:SetHeight(-pc._y + hint:GetHeight() + N.CARD_PAD)
        p:AddCard(pc)
    end
    local frames = N.MakeCard(p, L[MODE_TITLES[key]])
    frames:AddRow(N.MakeCheckbox(frames, L["Hide Blizzard frames"],
        function() return N.db[key].hideBlizzard end,
        function(v) N:Set(key .. ".hideBlizzard", v) end))
    frames:AddRow(N.MakeCheckbox(frames, L["Show when solo"],
        function() return N.db[key].showSolo end,
        function(v) N:Set(key .. ".showSolo", v) end))
    if not (N.PET_KEYS[key] or key == "spotlight" or key == "playerFrame" or key == "targetFrame") then p:AddCard(frames) end

    if key == "party" or key == "raid" then
        local pets = N.MakeCard(p, L["Pet frames"])
        pets:AddRow(N.MakeCheckbox(pets, L["Show own pet frame"],
            function() return N.db.ownPet.enabled end,
            function(v) N:Set("ownPet.enabled", v); DropPages(N.PET_ORDER) end))
        pets:AddRow(N.MakeCheckbox(pets, L["Show group pet frames"],
            function() return N.db.groupPets.enabled end,
            function(v) N:Set("groupPets.enabled", v); DropPages(N.PET_ORDER) end))
        local ph = N.FontString(pets, 11)
        ph:SetPoint("TOPLEFT", pets, "TOPLEFT", N.CARD_PAD, pets._y)
        ph:SetWidth(pets:GetWidth() - 2 * N.CARD_PAD)
        ph:SetJustifyH("LEFT")
        ph:SetTextColor(uc(M.color.textDim))
        ph:SetText(L["PET_FRAMES_HINT"]:format(L["Pets / NPCs"]))
        ph:SetHeight(ph:GetStringHeight() + 4)
        pets:SetHeight(-pets._y + ph:GetHeight() + N.CARD_PAD)
        p:AddCard(pets)
    end
end

local function BuildInterface(p)
    local ui = N.MakeCard(p, L["Interface"])
    ui:AddRow(N.MakeCheckbox(ui, L["Minimap button"],
        function() return not N.db.minimap.hide end,
        function(v) N:Set("minimap.hide", not v) end))
    ui:AddRow(N.MakeDropdown(ui, L["Language"], {
        { value = "auto", text = L["Automatic (game language)"] },
        { value = "enUS", text = "English" },
        { value = "deDE", text = "Deutsch" },
        { value = "esES", text = "Español (España)" },
        { value = "esMX", text = "Español (México)" },
        { value = "frFR", text = "Français" },
        { value = "itIT", text = "Italiano" },
        { value = "ptBR", text = "Português (Brasil)" },
        { value = "ruRU", text = "Russian (ruRU)" },
        { value = "koKR", text = "Korean (koKR)" },
        { value = "zhCN", text = "Chinese, Simplified (zhCN)" },
        { value = "zhTW", text = "Chinese, Traditional (zhTW)" },
    }, function() return N.db.locale end,
       function(v)
           N:Set("locale", v)
           N.Dialog.Reload(L["LANG_RELOAD"])
       end))
    ui:AddRow(N.MakeCheckbox(ui, L["Transliterate Cyrillic names"],
        function() return N.db.translitNames end,
        function(v) N:Set("translitNames", v) end))
    ui:AddRow(N.MakeCheckbox(ui, L["Show welcome message"],
        function() return N.db.welcomeMessage ~= false end,
        function(v) N:Set("welcomeMessage", v) end))
    ui:AddRow(N.MakeCheckbox(ui, L["Show what's new after an update"],
        function() return N.db.showWhatsNew ~= false end,
        function(v) N:Set("showWhatsNew", v) end))
    ui:AddRow(ActionButton(ui, L["Debug console"], function() N.ShowDebugConsole() end))
    p:AddCard(ui)

    -- The highlight color is baked into built textures, so it needs a /reload to show everywhere.
    local winCard = N.MakeCard(p, L["Options Window"])
    winCard:AddRow(N.MakeSlider(winCard, L["Window Scale"], 0.7, 1.3, 0.05,
        function() return N.db.uiScale end,
        function(v)
            N:Set("uiScale", v)
            if window then window:SetScale(v) end
        end))
    winCard:AddRow(N.MakeSlider(winCard, L["Window Opacity"], 0.3, 1, 0.05,
        function() return N.db.optionsAlpha or 1 end,
        function(v)
            N:Set("optionsAlpha", v)
            if window then window:SetAlpha(v) end
        end))
    winCard:AddRow(N.MakeSlider(winCard, L["Font Size"], 0.9, 1.5, 0.05,
        function() return N.db.fontScale end,
        function(v)
            N:Set("fontScale", v)
            N.ApplyFontScale()
        end))
    winCard:AddRow(N.MakeColorPicker(winCard, L["Highlight Color"],
        function() return N.db.accentColor end,
        function(v)
            N:Set("accentColor", v)
            if N.Recolor then N.Recolor(v) end
        end))
    local accentHint = N.FontString(winCard, 11)
    accentHint:SetPoint("TOPLEFT", winCard, "TOPLEFT", N.CARD_PAD, winCard._y)
    accentHint:SetWidth(winCard:GetWidth() - 2 * N.CARD_PAD)
    accentHint:SetJustifyH("LEFT")
    accentHint:SetTextColor(uc(M.color.textDim))
    accentHint:SetText(L["ACCENT_HINT"])
    accentHint:SetHeight(accentHint:GetStringHeight() + 4)
    winCard:SetHeight(-winCard._y + accentHint:GetHeight() + N.CARD_PAD)
    p:AddCard(winCard)

    local fontOpts = {}
    for _, f in ipairs(M.FONTS) do
        fontOpts[#fontOpts + 1] = { value = f.key, text = f.key == "game" and L["Game default"] or f.text }
    end
    local fontCard = N.MakeCard(p, L["Fonts"])
    local sharedFonts = M.SharedList("font")
    local function fontRow(label, get, set)
        if #sharedFonts == 0 then return N.MakeDropdown(fontCard, label, fontOpts, get, set) end
        local function options()
            local out = {}
            for _, o in ipairs(fontOpts) do out[#out + 1] = { value = o.value, text = o.text } end
            for _, o in ipairs(M.SharedList("font")) do out[#out + 1] = { value = o.value, text = o.text } end
            return out
        end
        return N.MakeLabeledPicker(fontCard, label, options, get, set, function(v)
            for _, o in ipairs(options()) do
                if o.value == v then return o.text end
            end
            return M.SharedName(v) or v
        end, true)
    end
    fontCard:AddRow(fontRow(L["Options window font"],
        function() return N.db.fontUI or "nucleus" end,
        function(v)
            N:Set("fontUI", v)
            N.ApplyFontChoices()
            N.ApplyFontScale()
        end))
    fontCard:AddRow(fontRow(L["Frame font"],
        function() return N.db.fontFrame or "nucleus" end,
        function(v)
            N:Set("fontFrame", v)
            N.ApplyFontChoices()
            N.ApplyFontScale()
            for key in pairs(N.GROUP_KEYS) do
                N:Fire("NUCLEUS_SETTING_CHANGED", key, key .. ".appearance.font")
                N:Fire("NUCLEUS_SETTING_CHANGED", key, key .. ".auras.font")
            end
        end))
    local fontHint = N.FontString(fontCard, 11)
    fontHint:SetPoint("TOPLEFT", fontCard, "TOPLEFT", N.CARD_PAD, fontCard._y)
    fontHint:SetWidth(fontCard:GetWidth() - 2 * N.CARD_PAD)
    fontHint:SetJustifyH("LEFT")
    fontHint:SetTextColor(uc(M.color.textDim))
    fontHint:SetText(L["FONT_HINT"])
    fontHint:SetHeight(fontHint:GetStringHeight() + 4)
    fontCard:SetHeight(-fontCard._y + fontHint:GetHeight() + N.CARD_PAD)
    p:AddCard(fontCard)


    local ping = N.MakeCard(p, L["Ping"])
    ping:AddRow(ActionButton(ping, L["Ping Settings"], function() N.ShowPingPopup() end))
    p:AddCard(ping)
end

local function BuildTooltip(p)
    local c = N.MakeCard(p, L["Tooltip"])
    c:AddRow(N.MakeCheckbox(c, L["Show tooltips"],
        function() return N.db.tooltip.enabled end,
        function(v) N:Set("tooltip.enabled", v) end))
    c:AddRow(N.MakeCheckbox(c, L["Hide tooltips in combat"],
        function() return N.db.tooltip.hideInCombat end,
        function(v) N:Set("tooltip.hideInCombat", v) end))
    c:AddRow(N.MakeCheckbox(c, L["Show aura tooltips"],
        function() return N.db.tooltip.auras end,
        function(v) N:Set("tooltip.auras", v) end))
    c:AddRow(N.MakeCheckbox(c, L["Show click-casting bindings"],
        function() return N.db.tooltip.bindings == true end,
        function(v) N:Set("tooltip.bindings", v) end))
    c:AddRow(N.MakeCheckbox(c, L["Hide target and menu bindings"],
        function() return N.db.tooltip.bindingsSkipBasic == true end,
        function(v) N:Set("tooltip.bindingsSkipBasic", v) end))
    c:AddRow(N.MakeDropdown(c, L["TT_ANCHOR"], {
        { value = "frame", text = L["TT_FRAME"] },
        { value = "cursor", text = L["TT_CURSOR"] },
        { value = "default", text = L["TT_DEFAULT"] },
        { value = "icon", text = L["TT_ICON"] },
    }, function() return N.db.tooltip.anchor or "frame" end,
       function(v) N:Set("tooltip.anchor", v) end))
    c:AddRow(N.MakeSlider(c, L["Aura tooltip offset X"], -300, 300, 1,
        function() return N.db.tooltip.auraOffsetX or 0 end,
        function(v) N:Set("tooltip.auraOffsetX", v) end))
    c:AddRow(N.MakeSlider(c, L["Aura tooltip offset Y"], -300, 300, 1,
        function() return N.db.tooltip.auraOffsetY or 0 end,
        function(v) N:Set("tooltip.auraOffsetY", v) end))
    p:AddCard(c)
end

local function BuildPosition(p)
    local c = N.MakeCard(p, L["Move handles"])
    c:AddRow(N.MakeCheckbox(c, L["Lock frames"],
        function() return N.db.locked end,
        function(v) N:Set("locked", v) end))
    c:AddRow(N.MakeDropdown(c, L["Drag mode"], {
        { value = "always", text = L["MOVER_ALWAYS"] },
        { value = "alt", text = L["MOVER_ALT"] },
    }, function() return N.db.moverMode or "always" end,
       function(v) N:Set("moverMode", v) end))
    c:AddRow(N.MakeDropdown(c, L["Mover style"], {
        { value = "label", text = L["MOVER_STYLE_LABEL"] },
        { value = "bar", text = L["MOVER_STYLE_BAR"] },
    }, function() return N.db.moverStyle or "label" end,
       function(v) N:Set("moverStyle", v) end))
    c:AddRow(N.MakeCheckbox(c, L["Show only on mouseover"],
        function() return N.db.moverHover == true end,
        function(v) N:Set("moverHover", v and true or false) end))
    c:AddRow(N.MakeSlider(c, L["Mover bar width"], 20, 400, 5,
        function() return N.db.moverBarWidth or 100 end,
        function(v) N:Set("moverBarWidth", N.Round(v)) end))
    c:AddRow(N.MakeSlider(c, L["Mover X offset"], -300, 300, 1,
        function() return N.db.moverX or 0 end,
        function(v) N:Set("moverX", N.Round(v)) end))
    c:AddRow(N.MakeSlider(c, L["Mover Y offset"], -300, 300, 1,
        function() return N.db.moverY or 0 end,
        function(v) N:Set("moverY", N.Round(v)) end))
    c:AddRow(N.MakeSlider(c, L["Mover size"], 60, 250, 5,
        function() return N.db.moverSize or 100 end,
        function(v) N:Set("moverSize", N.Round(v)) end))
    local hint = N.FontString(c, 11)
    hint:SetPoint("TOPLEFT", N.CARD_PAD, c._y)
    hint:SetWidth(c:GetWidth() - 2 * N.CARD_PAD)
    hint:SetJustifyH("LEFT")
    hint:SetTextColor(uc(M.color.textDim))
    hint:SetText(L["POSITION_HINT"])
    hint:SetHeight(hint:GetStringHeight() + 4)
    c:SetHeight(-c._y + hint:GetHeight() + N.CARD_PAD)
    p:AddCard(c)
end

local function BuildProfileScope(p)
    local P = N.Profiles
    local c = N.MakeCard(p, L["PROFILE_SCOPE"])
    local names = {
        tooltip = L["Tooltip"], clickCasting = L["Click-Casting"],
        utilities = L["Utilities"], spotlight = L["Spotlight"],
    }
    local opts = {
        { value = "profile", text = L["SCOPE_PROFILE"] },
        { value = "global", text = L["SCOPE_GLOBAL"] },
    }
    for _, area in ipairs(P.SCOPE_AREAS) do
        c:AddRow(N.MakeDropdown(c, names[area.id], opts,
            function() return P.GetScope(area.id) end,
            function(v) P.SetScope(area.id, v) end))
    end
    local hint = N.FontString(c, 11)
    hint:SetPoint("TOPLEFT", c, "TOPLEFT", N.CARD_PAD, c._y)
    hint:SetWidth(c:GetWidth() - 2 * N.CARD_PAD)
    hint:SetJustifyH("LEFT")
    hint:SetTextColor(uc(M.color.textDim))
    hint:SetText(L["PROFILE_SCOPE_HINT"])
    hint:SetHeight(hint:GetStringHeight() + 4)
    c:SetHeight(-c._y + hint:GetHeight() + N.CARD_PAD)
    p:AddCard(c)
end

local function BuildPetSwitch(p, key)
    if key == "spotlight" then return end
    if not N.PET_KEYS[key] then return end -- the "Pets / NPCs" entry under Editing does the same
    local c = N.MakeCard(p, L["Pets / NPCs"])
    if N.PET_KEYS[key] then
        c:AddRow(N.MakeDropdown(c, L["Frame type"], {
            { value = "ownPet", text = L["Own pet"] },
            { value = "groupPets", text = L["Group pets"] },
            { value = "npc", text = L["NPC companions"] },
            { value = "partyTargets", text = L["Party targets"] },
        }, function() return N:Mode() end,
           function(v) N:SetMode(v); if N.RefreshMode then N.RefreshMode() end end))
        c:AddRow(ActionButton(c, L["Back to Group / Raid frames"], function()
            N:SetMode("party")
            if N.RefreshMode then N.RefreshMode() end
        end))
    end
    p:AddCard(c)
end

local function CheckGrid(card, items, cols)
    local inner = card:GetWidth() - 2 * N.CARD_PAD
    local colW = math.floor(inner / cols)
    local i = 1
    while i <= #items do
        local row = CreateFrame("Frame", nil, card)
        row._rowHeight = 26
        for c = 0, cols - 1 do
            local it = items[i]
            if not it then break end
            local cb = N.MakeCheckbox(row, it.label, it.get, it.set)
            cb:SetParent(row)
            cb:ClearAllPoints()
            cb:SetPoint("LEFT", row, "LEFT", c * colW, 0)
            cb:SetPoint("RIGHT", row, "LEFT", (c + 1) * colW - 6, 0)
            cb:SetHeight(24)
            i = i + 1
        end
        card:AddRow(row)
    end
end

local function BuildLayout(p, key)
    BuildPetSwitch(p, key)
    local layout = N.MakeCard(p, L["Layout"])
    layout:AddRow(N.MakeCheckbox(layout, L["Enabled"],
        function() return N.db[key].enabled end,
        function(v)
            N:Set(key .. ".enabled", v)
            DropPages({ "party", "raid" })
            N.OptionsDropPanels("general/flow/" .. key)
        end))
    if key ~= "ownPet" and key ~= "partyTargets" and key ~= "playerFrame" and key ~= "targetFrame" then
        layout:AddRow(N.MakeDropdown(layout, L["Orientation"], {
            { value = "vertical", text = L["Vertical"] },
            { value = "horizontal", text = L["Horizontal"] },
        }, function() return N.db[key].orientation end,
           function(v) N:Set(key .. ".orientation", v) end))
        layout:AddRow(N.MakeCheckbox(layout, L["Reverse growth"],
            function() return N.db[key].reverse end,
            function(v) N:Set(key .. ".reverse", v) end))
    end
    if key == "raid" then
        layout:AddRow(N.MakeDropdown(layout, L["Group by"], {
            { value = "GROUP", text = L["Raid group"] },
            { value = "CLASS", text = L["Class"] },
            { value = "ROLE", text = L["Role"] },
            { value = "NONE", text = L["None"] },
        }, function() return N.db.raid.groupBy end,
           function(v) N:Set("raid.groupBy", v) end))
        layout:AddRow(N.MakeDropdown(layout, L["Sort"], {
            { value = "INDEX", text = L["By index"] },
            { value = "NAME", text = L["By name"] },
        }, function() return N.db.raid.sortMethod end,
           function(v) N:Set("raid.sortMethod", v) end))
    elseif key == "party" then
        local sp = N.MakeCheckbox(layout, L["Show self"],
            function() return N.db.party.showPlayer end,
            function(v) N:Set("party.showPlayer", v) end)
        N.SetTip(sp, L["Show self"], L["SHOWSELF_PLAYER_TIP"])
        layout:AddRow(sp)
    end
    p:AddCard(layout)

    if key == "partyTargets" then
        local rc = N.MakeCard(p, L["Show targets of"])
        for _, r in ipairs({ { "TANK", "Tank" }, { "HEALER", "Healer" }, { "DAMAGER", "Damage dealer" } }) do
            rc:AddRow(N.MakeCheckbox(rc, L[r[2]],
                function() return N.db.partyTargets.roles[r[1]] == true end,
                function(v) N:Set("partyTargets.roles." .. r[1], v and true or false) end))
        end
        local rn = N.FontString(rc, 11)
        rn:SetPoint("TOPLEFT", rc, "TOPLEFT", N.CARD_PAD, rc._y)
        rn:SetWidth(rc:GetWidth() - 2 * N.CARD_PAD)
        rn:SetJustifyH("LEFT")
        rn:SetTextColor(uc(M.color.textDim))
        rn:SetText(L["PARTYTARGETS_ROLES_NOTE"])
        rn:SetHeight(rn:GetStringHeight() + 4)
        rc:SetHeight(-rc._y + rn:GetHeight() + N.CARD_PAD)
        p:AddCard(rc)
    end

    if key == "raid" then
        local gc = N.MakeCard(p, L["Raid groups"])
        local items = {}
        for g = 1, 8 do
            items[#items + 1] = {
                label = L["Group %d"]:format(g),
                get = function() return N.db.raid.groupFilter[g] ~= false end,
                set = function(v)
                    local t = {}
                    for i = 1, 8 do t[i] = N.db.raid.groupFilter[i] ~= false end
                    t[g] = v and true or false
                    N:Set("raid.groupFilter", t)
                end,
            }
        end
        gc:AddRow(N.MakeSlider(gc, L["Groups shown"], 1, 8, 1,
            function() return N.db.raid.maxGroups or 8 end,
            function(v) N:Set("raid.maxGroups", N.Round(v)) end))
        CheckGrid(gc, items, 2)
        local gnote = N.FontString(gc, 11)
        gnote:SetPoint("TOPLEFT", gc, "TOPLEFT", N.CARD_PAD, gc._y)
        gnote:SetWidth(gc:GetWidth() - 2 * N.CARD_PAD)
        gnote:SetJustifyH("LEFT")
        gnote:SetTextColor(uc(M.color.textDim))
        gnote:SetText(L["RAIDGROUPS_NOTE"])
        gnote:SetHeight(gnote:GetStringHeight() + 4)
        gc:SetHeight(-gc._y + gnote:GetHeight() + N.CARD_PAD)
        p:AddCard(gc)

        local nc = N.MakeCard(p, L["Group names"])
        local gn = N.db.raid.groupNames
        nc:AddRow(N.MakeCheckbox(nc, L["Show group names"],
            function() return gn.enabled end, function(v) N:Set("raid.groupNames.enabled", v) end))
        nc:AddRow(N.MakeDropdown(nc, L["Position"], {
            { value = "above", text = L["Above the first frame"] },
            { value = "inside", text = L["Inside the first frame"] },
        }, function() return gn.position end, function(v) N:Set("raid.groupNames.position", v) end))
        nc:AddRow(N.MakeSlider(nc, L["Size"], 6, 24, 1,
            function() return gn.size end, function(v) N:Set("raid.groupNames.size", N.Round(v)) end))
        nc:AddRow(N.MakeColorPicker(nc, L["Color"],
            function() return gn.color end, function(v) N:Set("raid.groupNames.color", v) end))
        nc:AddRow(N.MakeSlider(nc, L["X offset"], -100, 100, 1,
            function() return gn.x end, function(v) N:Set("raid.groupNames.x", N.Round(v)) end))
        nc:AddRow(N.MakeSlider(nc, L["Y offset"], -100, 100, 1,
            function() return gn.y end, function(v) N:Set("raid.groupNames.y", N.Round(v)) end))
        local note = N.FontString(nc, 11)
        note:SetPoint("TOPLEFT", nc, "TOPLEFT", N.CARD_PAD, nc._y)
        note:SetWidth(nc:GetWidth() - 2 * N.CARD_PAD)
        note:SetJustifyH("LEFT")
        note:SetTextColor(uc(M.color.textDim))
        note:SetText(L["GROUPNAMES_NOTE"])
        note:SetHeight(note:GetStringHeight() + 4)
        nc:SetHeight(-nc._y + note:GetHeight() + N.CARD_PAD)
        p:AddCard(nc)
    end

    if key == "party" or key == "raid" then
        local so = N.MakeCard(p, L["Sorting"])
        local ord = function() return N.db[key].ordering end
        local dim = {}
        local function refreshDim()
            for _, w in ipairs(dim) do w:SetAlpha(ord().enabled and 1 or 0.4) end
        end
        so:AddRow(N.MakeCheckbox(so, L["Custom sorting"],
            function() return ord().enabled end,
            function(v) N:Set(key .. ".ordering.enabled", v); refreshDim() end))

        -- Three role slots; picking a role another slot has swaps the two.
        local slots = { "first", "second", "third" }
        local slotLabels = { L["Comes first"], L["Comes second"], L["Comes third"] }
        local roleOpts = {
            { value = "TANK", text = L["Tank"] },
            { value = "HEALER", text = L["Healer"] },
            { value = "DAMAGER", text = L["Damage dealer"] },
        }
        local dropdowns = {}
        for i, slot in ipairs(slots) do
            local dd = N.MakeDropdown(so, slotLabels[i], roleOpts,
                function() return ord()[slot] end,
                function(v)
                    local o = ord()
                    local old = o[slot]
                    for _, other in ipairs(slots) do
                        if other ~= slot and o[other] == v then
                            N:Set(key .. ".ordering." .. other, old)
                        end
                    end
                    N:Set(key .. ".ordering." .. slot, v)
                    for _, d in ipairs(dropdowns) do d.Refresh() end
                end)
            dropdowns[#dropdowns + 1] = dd
            dim[#dim + 1] = dd
            so:AddRow(dd)
        end

        local names = N.MakeMultiEdit(so, L["Always on top (optional)"],
            function() return ord().pinned end,
            function(v) N:Set(key .. ".ordering.pinned", v) end)
        dim[#dim + 1] = names
        so:AddRow(names)
        local sh = N.FontString(so, 11)
        sh:SetPoint("TOPLEFT", so, "TOPLEFT", N.CARD_PAD, so._y)
        sh:SetWidth(so:GetWidth() - 2 * N.CARD_PAD)
        sh:SetJustifyH("LEFT")
        sh:SetTextColor(uc(M.color.textDim))
        sh:SetText(L["SORT_HINT"])
        sh:SetHeight(sh:GetStringHeight() + 4)
        so:SetHeight(-so._y + sh:GetHeight() + N.CARD_PAD)
        refreshDim()
        p:AddCard(so)
    end

    local size = N.MakeCard(p, L["Size"])
    size:AddRow(N.MakeSlider(size, L["Frame width"], 40, 260, 1,
        function() return N.db[key].width end,
        function(v) N:Set(key .. ".width", N.Round(v)) end))
    size:AddRow(N.MakeSlider(size, L["Frame height"], 20, 300, 1,
        function() return N.db[key].height end,
        function(v) N:Set(key .. ".height", N.Round(v)) end))
    if key ~= "ownPet" and key ~= "partyTargets" and key ~= "playerFrame" and key ~= "targetFrame" then
        size:AddRow(N.MakeSlider(size, L["Spacing"], 0, 20, 1,
            function() return N.db[key].spacing end,
            function(v) N:Set(key .. ".spacing", N.Round(v)) end))
    end
    if key == "raid" or key == "groupPets" then
        local cs = N.MakeSlider(size, L["Column spacing"], 0, 40, 1,
            function() return N.db[key].columnSpacing or N.db[key].spacing end,
            function(v) N:Set(key .. ".columnSpacing", N.Round(v)) end)
        N.SetTip(cs, L["Column spacing"], L["COLSPACING_TIP"])
        size:AddRow(cs)
        size:AddRow(N.MakeSlider(size, L["Units per column"], 1, 10, 1,
            function() return N.db[key].unitsPerColumn end,
            function(v) N:Set(key .. ".unitsPerColumn", N.Round(v)) end))
    end
    if key == "groupPets" then
        size:AddRow(N.MakeSlider(size, L["Columns"], 1, 8, 1,
            function() return N.db[key].maxColumns end,
            function(v) N:Set(key .. ".maxColumns", N.Round(v)) end))
    end
    if key == "raid" then
        local gpr = N.MakeSlider(size, L["Groups per row"], 0, 8, 1,
            function() return N.db.raid.groupsPerRow or 0 end,
            function(v) N:Set("raid.groupsPerRow", N.Round(v)) end)
        N.SetTip(gpr, L["Groups per row"], L["GROUPROW_TIP"])
        size:AddRow(gpr)
        size:AddRow(N.MakeSlider(size, L["Row spacing"], 0, 40, 1,
            function() return N.db.raid.rowSpacing or N.db.raid.columnSpacing or N.db.raid.spacing end,
            function(v) N:Set("raid.rowSpacing", N.Round(v)) end))
        local flowOpts = {}
        for _, f in ipairs(N.RaidGrid.FLOW_ORDER) do
            local first, second = f:match("^(%u+)_(%u+)$")
            flowOpts[#flowOpts + 1] = {
                value = f,
                text = L[first:sub(1, 1) .. first:sub(2):lower()] .. " > " .. L[second:sub(1, 1) .. second:sub(2):lower()],
            }
        end
        local flowRow = N.MakeDropdown(size, L["Group flow"], flowOpts,
            function() return N.db.raid.groupFlow or "RIGHT_DOWN" end,
            function(v) N:Set("raid.groupFlow", v) end)
        N.SetTip(flowRow, L["Group flow"], L["GROUPFLOW_TIP"])
        size:AddRow(flowRow)
        local upc = N.FontString(size, 11)
        upc:SetPoint("TOPLEFT", size, "TOPLEFT", N.CARD_PAD, size._y)
        upc:SetWidth(size:GetWidth() - 2 * N.CARD_PAD)
        upc:SetJustifyH("LEFT")
        upc:SetTextColor(uc(M.color.textDim))
        upc:SetText(L["UPC_NOTE"])
        upc:SetHeight(upc:GetStringHeight() + 4)
        size:SetHeight(-size._y + upc:GetHeight() + N.CARD_PAD)
    end
    p:AddCard(size)

    local ca = N.MakeCard(p, L["CDANIM_title"])
    ca:AddRow(N.MakeDropdown(ca, L["CDANIM_mode"], {
        { value = "row", text = L["CDANIM_row"] },
        { value = "global", text = L["CDANIM_global"] },
    }, function() return N.db[key].appearance.cdStyleMode or "row" end,
       function(v)
           N:Set(key .. ".appearance.cdStyleMode", v)
           N.OptionsDropPanels("indicators/")
       end))
    ca:AddRow(N.MakeDropdown(ca, L["Animation style"], {
        { value = "vertical", text = L["Top to bottom"] },
        { value = "spiral", text = L["Spiral"] },
    }, function() return N.db[key].appearance.cdStyleGlobal or "spiral" end,
       function(v) N:Set(key .. ".appearance.cdStyleGlobal", v) end))
    local ch = N.FontString(ca, 11)
    ch:SetPoint("TOPLEFT", ca, "TOPLEFT", N.CARD_PAD, ca._y)
    ch:SetWidth(ca:GetWidth() - 2 * N.CARD_PAD)
    ch:SetJustifyH("LEFT")
    ch:SetTextColor(uc(M.color.textDim))
    ch:SetText(L["CDANIM_hint"])
    ch:SetHeight(ch:GetStringHeight() + 4)
    ca:SetHeight(-ca._y + ch:GetHeight() + N.CARD_PAD)
    p:AddCard(ca)
end

local function BuildFramePosition(p, key)
    BuildPetSwitch(p, key)
    if key == "playerFrame" then
        local rel = N.MakeCard(p, L["Position relative to"])
        rel:AddRow(N.MakeDropdown(rel, L["Position relative to"], {
            { value = "group", text = L["REL_GROUP"] },
            { value = "screen", text = L["REL_SCREEN"] },
        }, function() return N.PlayerAttached() and "group" or "screen" end,
           function(v)
               N:Set("playerFrame.attachToGroup", v == "group")
               -- The page shows the matching position cards: rebuild it.
               N.OptionsDropPanels("position/flow/playerFrame")
           end))
        p:AddCard(rel)
    elseif key == "targetFrame" then
        local rel = N.MakeCard(p, L["Position relative to"])
        rel:AddRow(N.MakeDropdown(rel, L["Position relative to"], {
            { value = "screen", text = L["REL_SCREEN"] },
            { value = "player", text = L["REL_PLAYER"] },
        }, function() return N.db.targetFrame.attachToPlayer and "player" or "screen" end,
           function(v)
               N:Set("targetFrame.attachToPlayer", v == "player")
               N.OptionsDropPanels("position/flow/targetFrame")
           end))
        if N.db.targetFrame.attachToPlayer ~= true then
            local mi = N.MakeCheckbox(rel, L["Mirror Player frame position"],
                function() return N.db.targetFrame.mirrorPlayer end,
                function(v)
                    N:Set("targetFrame.mirrorPlayer", v)
                    -- Mirrored, the position controls are hidden: rebuild the page.
                    N.OptionsDropPanels("position/flow/targetFrame")
                end)
            N.SetTip(mi, L["Mirror Player frame position"], L["MIRROR_PLAYER_TIP"])
            rel:AddRow(mi)
        end
        p:AddCard(rel)
    end
    local attachedKey = (key == "playerFrame" and N.PlayerAttached())
        or (key == "targetFrame" and N.db.targetFrame.attachToPlayer == true)
    local mirroredKey = key == "targetFrame" and not attachedKey and N.db.targetFrame.mirrorPlayer == true
    if key ~= "partyTargets" and not attachedKey and not mirroredKey then
        local pos = N.MakeCard(p, L["Frame position"])
        local POINTS = {
            { "TOPLEFT", "Top Left" }, { "TOP", "Top" }, { "TOPRIGHT", "Top Right" },
            { "LEFT", "Left" }, { "CENTER", "Center" }, { "RIGHT", "Right" },
            { "BOTTOMLEFT", "Bottom Left" }, { "BOTTOM", "Bottom" }, { "BOTTOMRIGHT", "Bottom Right" },
        }
        local function frac(point)
            local fx = point:find("LEFT") and 0 or point:find("RIGHT") and 1 or 0.5
            local fy = point:find("BOTTOM") and 0 or point:find("TOP") and 1 or 0.5
            return fx, fy
        end
        local function blockSize()
            if key == "raid" and N.RaidGrid and N.RaidGrid.Active() then return N.RaidGrid.Size() end
            local w, h = 0, 0
            local header = N.headers and N.headers[key]
            if header and header:IsShown() then w, h = header:GetWidth() or 0, header:GetHeight() or 0 end
            if not (w > 10 and h > 10) and N.TestMode and N.TestMode.BlockSize then
                w, h = N.TestMode.BlockSize(key)
            end
            return w or 0, h or 0
        end
        local widgets = {}
        local function refresh()
            for _, w in ipairs(widgets) do w.Refresh() end
        end
        local function changePoint(new)
            local cfg = N.db[key]
            local old = cfg.point or "TOPLEFT"
            if new == old then return end
            local fx0, fy0 = frac(old)
            local fx1, fy1 = frac(new)
            local w, h = blockSize()
            local uw, uh = UIParent:GetWidth(), UIParent:GetHeight()
            N:Set(key .. ".x", N.Round((cfg.x or 0) + (fx1 - fx0) * (w - uw)))
            N:Set(key .. ".y", N.Round((cfg.y or 0) + (fy1 - fy0) * (h - uh)))
            N:Set(key .. ".point", new)
            refresh()
        end

        local opts = {}
        for _, e in ipairs(POINTS) do opts[#opts + 1] = { value = e[1], text = L[e[2]] } end
        local dd = N.MakeDropdown(pos, L["Anchor point"], opts,
            function() return N.db[key].point or "TOPLEFT" end, changePoint)
        pos:AddRow(dd)
        widgets[#widgets + 1] = dd
        -- The player / target frames stay within one screen size of their anchor point.
        local limX, limY = 3000, 3000
        if key == "playerFrame" or key == "targetFrame" then
            limX, limY = N.Round(UIParent:GetWidth()), N.Round(UIParent:GetHeight())
        end
        local xs = N.MakeSlider(pos, L["X offset"], -limX, limX, 1,
            function() return N.db[key].x or 0 end, function(v) N:Set(key .. ".x", N.Round(v)) end)
        pos:AddRow(xs)
        widgets[#widgets + 1] = xs
        local ys = N.MakeSlider(pos, L["Y offset"], -limY, limY, 1,
            function() return N.db[key].y or 0 end, function(v) N:Set(key .. ".y", N.Round(v)) end)
        pos:AddRow(ys)
        widgets[#widgets + 1] = ys

        local function centerButton(label, horizontal)
            local b = CreateFrame("Button", nil, pos)
            b._rowHeight = 28
            N.SkinButton(b)
            local t = N.FontString(b, 12)
            t:SetPoint("CENTER")
            t:SetText(label)
            b:SetScript("OnClick", function()
                local cur = N.db[key].point or "TOPLEFT"
                if horizontal then
                    local v = cur:find("TOP") and "TOP" or cur:find("BOTTOM") and "BOTTOM" or "CENTER"
                    N:Set(key .. ".point", v)
                    N:Set(key .. ".x", 0)
                else
                    local h = cur:find("LEFT") and "LEFT" or cur:find("RIGHT") and "RIGHT" or "CENTER"
                    N:Set(key .. ".point", h)
                    N:Set(key .. ".y", 0)
                end
                refresh()
            end)
            return b
        end
        pos:AddRow(centerButton(L["Center horizontally"], true))
        pos:AddRow(centerButton(L["Center vertically"], false))

        local hint = N.FontString(pos, 11)
        hint:SetPoint("TOPLEFT", pos, "TOPLEFT", N.CARD_PAD, pos._y)
        hint:SetWidth(pos:GetWidth() - 2 * N.CARD_PAD)
        hint:SetJustifyH("LEFT")
        hint:SetTextColor(uc(M.color.textDim))
        hint:SetText(L["FRAMEPOS_HINT"])
        hint:SetHeight(hint:GetStringHeight() + 4)
        pos:SetHeight(-pos._y + hint:GetHeight() + N.CARD_PAD)
        p:AddCard(pos)

        N:On("NUCLEUS_FRAME_MOVED", function(_, k)
            if k == key then refresh() end
        end)
    end

    if key == "ownPet" or key == "groupPets" or key == "npc" or key == "partyTargets" then
        local forGroup = key == "npc"
        local at = N.MakeCard(p, forGroup and L["Attach to group frames"] or L["Attach to owner"])
        if key ~= "partyTargets" then
            at:AddRow(N.MakeCheckbox(at, forGroup and L["Attach to the group frames"] or L["Attach to the owner's frame"],
                function() return N.db[key].attachEnabled end,
                function(v) N:Set(key .. ".attachEnabled", v) end))
        end
        -- First value along the chosen side's axis, the second across it.
        local gapSlider, shiftSlider
        local function relabelAttach()
            local side = N.db[key].attachSide
            local sideways = (side == "LEFT" or side == "RIGHT")
            if gapSlider then gapSlider.label:SetText(sideways and L["X offset"] or L["Y offset"]) end
            if shiftSlider then shiftSlider.label:SetText(sideways and L["Y offset"] or L["X offset"]) end
        end
        at:AddRow(N.MakeDropdown(at, forGroup and L["Side of the group frames"] or L["Side of the owner's frame"], {
            { value = "RIGHT", text = L["Right"] },
            { value = "LEFT", text = L["Left"] },
            { value = "TOP", text = L["Up"] },
            { value = "BOTTOM", text = L["Down"] },
        }, function() return N.db[key].attachSide end,
           function(v) N:Set(key .. ".attachSide", v); relabelAttach() end))
        local wide = key == "partyTargets"
        gapSlider = N.MakeSlider(at, L["X offset"], wide and -150 or -10, wide and 150 or 30, 1,
            function() return N.db[key].attachGap end,
            function(v) N:Set(key .. ".attachGap", N.Round(v)) end)
        at:AddRow(gapSlider)
        shiftSlider = N.MakeSlider(at, L["Y offset"], wide and -150 or -40, wide and 150 or 40, 1,
            function() return N.db[key].attachShift end,
            function(v) N:Set(key .. ".attachShift", N.Round(v)) end)
        at:AddRow(shiftSlider)
        relabelAttach()
        local ah = N.FontString(at, 11)
        ah:SetPoint("TOPLEFT", at, "TOPLEFT", N.CARD_PAD, at._y)
        ah:SetWidth(at:GetWidth() - 2 * N.CARD_PAD)
        ah:SetJustifyH("LEFT")
        ah:SetTextColor(uc(M.color.textDim))
        ah:SetText(forGroup and L["ATTACH_HINT_NPC"] or L["ATTACH_HINT"])
        ah:SetHeight(ah:GetStringHeight() + 4)
        at:SetHeight(-at._y + ah:GetHeight() + N.CARD_PAD)
        p:AddCard(at)
    end

    if attachedKey then
        -- Attached to the group frames (player) or the player frame (target): side, gap and sideways shift.
        local function placeCard(title, defSide, hint, sideLabel)
            local at = N.MakeCard(p, title)
            local gapSlider, shiftSlider
            local function relabel()
                local side = N.db[key].attachSide
                local sideways = (side == "LEFT" or side == "RIGHT")
                if gapSlider then gapSlider.label:SetText(sideways and L["X offset"] or L["Y offset"]) end
                if shiftSlider then shiftSlider.label:SetText(sideways and L["Y offset"] or L["X offset"]) end
            end
            -- The gap runs along the axis of the chosen side, the shift along the other one: each stays within
            -- one screen size of that axis.
            local sideNow = N.db[key].attachSide or defSide
            local sidewaysNow = (sideNow == "LEFT" or sideNow == "RIGHT")
            local function axisLimit(isGap)
                local horizontal = (sidewaysNow == isGap)
                return N.Round(horizontal and UIParent:GetWidth() or UIParent:GetHeight())
            end
            at:AddRow(N.MakeDropdown(at, sideLabel, {
                { value = "TOP", text = L["Up"] },
                { value = "BOTTOM", text = L["Down"] },
                { value = "LEFT", text = L["Left"] },
                { value = "RIGHT", text = L["Right"] },
            }, function() return N.db[key].attachSide or defSide end,
               function(v)
                   N:Set(key .. ".attachSide", v)
                   -- The slider limits depend on the side: rebuild the page.
                   N.OptionsDropPanels("position/flow/" .. key)
               end))
            gapSlider = N.MakeSlider(at, L["Y offset"], -axisLimit(true), axisLimit(true), 1,
                function() return N.db[key].attachGap or 3 end,
                function(v) N:Set(key .. ".attachGap", N.Round(v)) end)
            at:AddRow(gapSlider)
            shiftSlider = N.MakeSlider(at, L["X offset"], -axisLimit(false), axisLimit(false), 1,
                function() return N.db[key].attachShift or 0 end,
                function(v) N:Set(key .. ".attachShift", N.Round(v)) end)
            at:AddRow(shiftSlider)
            relabel()
            local ah = N.FontString(at, 11)
            ah:SetPoint("TOPLEFT", at, "TOPLEFT", N.CARD_PAD, at._y)
            ah:SetWidth(at:GetWidth() - 2 * N.CARD_PAD)
            ah:SetJustifyH("LEFT")
            ah:SetTextColor(uc(M.color.textDim))
            ah:SetText(hint)
            ah:SetHeight(ah:GetStringHeight() + 4)
            at:SetHeight(-at._y + ah:GetHeight() + N.CARD_PAD)
            p:AddCard(at)
        end
        if key == "playerFrame" then
            placeCard(L["Attach to group frames"], "TOP", L["PLAYERFRAME_ATTACH_HINT"], L["Side of the group frames"])
        else
            placeCard(L["Attach to player frame"], "BOTTOM", L["TARGETFRAME_ATTACH_HINT"], L["Side of the player frame"])
        end
    end

    if key == "ownPet" or key == "groupPets" or key == "spotlight" then
        for _, ctx in ipairs({ "party", "raid" }) do
            local pre = (ctx == "raid") and "raidHost" or "host"
            local hc = N.MakeCard(p, L[ctx == "raid" and "Attach to raid frames" or "Attach to group frames"])
            hc:AddRow(N.MakeCheckbox(hc, L[ctx == "raid" and "Attach to the raid frames" or "Attach to the group frames"],
                function() return N.db[key][pre .. "Enabled"] end,
                function(v) N:Set(key .. "." .. pre .. "Enabled", v) end))
            local gapSlider, shiftSlider
            local function relabelHost()
                local side = N.db[key][pre .. "Side"]
                local sideways = (side == "LEFT" or side == "RIGHT")
                if gapSlider then gapSlider.label:SetText(sideways and L["X offset"] or L["Y offset"]) end
                if shiftSlider then shiftSlider.label:SetText(sideways and L["Y offset"] or L["X offset"]) end
            end
            hc:AddRow(N.MakeDropdown(hc, L[ctx == "raid" and "Side of the raid frames" or "Side of the group frames"], {
                { value = "RIGHT", text = L["Right"] },
                { value = "LEFT", text = L["Left"] },
                { value = "TOP", text = L["Up"] },
                { value = "BOTTOM", text = L["Down"] },
            }, function() return N.db[key][pre .. "Side"] end,
               function(v) N:Set(key .. "." .. pre .. "Side", v); relabelHost() end))
            gapSlider = N.MakeSlider(hc, L["X offset"], -10, 60, 1,
                function() return N.db[key][pre .. "Gap"] end,
                function(v) N:Set(key .. "." .. pre .. "Gap", N.Round(v)) end)
            hc:AddRow(gapSlider)
            shiftSlider = N.MakeSlider(hc, L["Y offset"], -60, 60, 1,
                function() return N.db[key][pre .. "Shift"] end,
                function(v) N:Set(key .. "." .. pre .. "Shift", N.Round(v)) end)
            hc:AddRow(shiftSlider)
            relabelHost()
            if ctx == "raid" then
                local hh = N.FontString(hc, 11)
                hh:SetPoint("TOPLEFT", hc, "TOPLEFT", N.CARD_PAD, hc._y)
                hh:SetWidth(hc:GetWidth() - 2 * N.CARD_PAD)
                hh:SetJustifyH("LEFT")
                hh:SetTextColor(uc(M.color.textDim))
                hh:SetText(key == "spotlight" and L["HOST_HINT"] or L["HOST_HINT_PET"])
                hh:SetHeight(hh:GetStringHeight() + 4)
                hc:SetHeight(-hc._y + hh:GetHeight() + N.CARD_PAD)
            end
            p:AddCard(hc)
        end
    end

    if key == "party" or key == "raid" then
        local lk = N.MakeCard(p, L["LINK_TITLE"])
        local PP = N.Profiles
        for _, item in ipairs({
            { "appearance", L["LINK_APPEARANCE"] },
            { "indicators", L["LINK_INDICATORS"] },
            { "auras", L["LINK_AURAS"] },
            { "customIndicators", L["LINK_CUSTOM"] },
        }) do
            lk:AddRow(N.MakeCheckbox(lk, item[2],
                function() return PP.IsLinked(item[1]) end,
                function(v) PP.SetLink(item[1], v) end))
        end
        local lh = N.FontString(lk, 11)
        lh:SetPoint("TOPLEFT", lk, "TOPLEFT", N.CARD_PAD, lk._y)
        lh:SetWidth(lk:GetWidth() - 2 * N.CARD_PAD)
        lh:SetJustifyH("LEFT")
        lh:SetTextColor(uc(M.color.textDim))
        lh:SetText(L["LINK_HINT"])
        lh:SetHeight(lh:GetStringHeight() + 4)
        lk:SetHeight(-lk._y + lh:GetHeight() + N.CARD_PAD)
        p:AddCard(lk)
    end

    local cc = N.MakeCard(p, L["Copy settings between Party and Raid"])
    local cb = CreateFrame("Button", nil, cc)
    cb._rowHeight = 28
    N.SkinButton(cb)
    local ct = N.FontString(cb, 12)
    ct:SetPoint("CENTER")
    ct:SetText(L["Open copy window"])
    cb:SetScript("OnClick", function() N.ShowCopyPopup() end)
    cc:AddRow(cb)
    local ch = N.FontString(cc, 11)
    ch:SetPoint("TOPLEFT", cc, "TOPLEFT", N.CARD_PAD, cc._y)
    ch:SetWidth(cc:GetWidth() - 2 * N.CARD_PAD)
    ch:SetJustifyH("LEFT")
    ch:SetTextColor(uc(M.color.textDim))
    ch:SetText(L["COPY_HINT"])
    ch:SetHeight(ch:GetStringHeight() + 4)
    cc:SetHeight(-cc._y + ch:GetHeight() + N.CARD_PAD)
    p:AddCard(cc)
end

local function BuildRange(p, key)
    local c = N.MakeCard(p, L["Range"])
    c:AddRow(N.MakeSlider(c, L["Out-of-range opacity"], 0.1, 1, 0.05,
        function() return N.db[key].appearance.outOfRangeAlpha end,
        function(v) N:Set(key .. ".appearance.outOfRangeAlpha", v) end))
    c:AddRow(N.MakeSlider(c, L["Range check interval"], 0.05, 0.5, 0.05,
        function() return N.db.core.rangeUpdateInterval end,
        function(v) N:Set("core.rangeUpdateInterval", v) end))
    p:AddCard(c)

    -- Uses the out-of-range opacity as the fade amount.
    local fade = N.MakeCard(p, L["Fade at Full Health"])
    fade:AddRow(N.MakeCheckbox(fade, L["Fade at Full Health"],
        function() return N.db[key].appearance.healthFade.enabled end,
        function(v) N:Set(key .. ".appearance.healthFade.enabled", v) end))
    fade:AddRow(N.MakeSlider(fade, L["Health Fade Threshold"], 1, 100, 1,
        function() return (N.db[key].appearance.healthFade.threshold or 1) * 100 end,
        function(v) N:Set(key .. ".appearance.healthFade.threshold", v / 100) end))
    fade:AddRow(N.MakeCheckbox(fade, L["Not on my own frame"],
        function() return N.db[key].appearance.healthFade.excludeSelf == true end,
        function(v) N:Set(key .. ".appearance.healthFade.excludeSelf", v) end))
    p:AddCard(fade)
end

local function BuildColor(p, key)
    local a = N.db[key].appearance

    local tex = N.MakeCard(p, L["Texture"])
    local builtIn = {
        { value = "nucleus", text = "Nucleus" },
        { value = "nucleus2", text = "Nucleus 2" },
        { value = "nucleus3", text = "Nucleus Gloss" },
        { value = "flat", text = L["Flat"] },
        { value = "gradient", text = L["Gradient"] },
        { value = "modern", text = L["Modern"] },
    }
    local function textureOptions()
        local out = {}
        for _, o in ipairs(builtIn) do
            out[#out + 1] = { value = o.value, text = o.text, icon = M.barTextures[o.value] }
        end
        for _, o in ipairs(M.SharedList("statusbar")) do
            out[#out + 1] = { value = o.value, text = o.text, icon = o.path }
        end
        return out
    end
    tex:AddRow(N.MakeLabeledPicker(tex, L["Bar texture"], textureOptions,
        function() return a.barTexture end,
        function(v) N:Set(key .. ".appearance.barTexture", v) end,
        function(v)
            for _, o in ipairs(textureOptions()) do
                if o.value == v then return o.text, o.icon end
            end
            return M.SharedName(v) or v, M.BarTexturePath(v)
        end))
    tex:AddRow(N.MakeDropdown(tex, L["Fill direction"], {
        { value = "right", text = L["Left to right"] },
        { value = "down", text = L["Bottom to top"] },
        { value = "up", text = L["Top to bottom"] },
    }, function() return a.healthFill or "right" end,
       function(v) N:Set(key .. ".appearance.healthFill", v) end))
    if Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut then
        local anim = N.MakeDropdown(tex, L["Bar animation"], {
            { value = "none", text = L["None"] },
            { value = "smooth", text = L["Smooth"] },
        }, function() return a.barAnimation or "none" end,
           function(v) N:Set(key .. ".appearance.barAnimation", v) end)
        N.SetTip(anim, L["Bar animation"], L["BARANIM_TIP"])
        tex:AddRow(anim)
    end
    p:AddCard(tex)

    local col = N.MakeCard(p, L["Health Bar Color"])
    col:AddRow(N.MakeDropdown(col, L["Color mode"], {
        { value = "class", text = L["Class color"] },
        { value = "custom", text = L["Custom color"] },
        { value = "gradient", text = L["Health gradient"] },
    }, function() return a.healthColorMode end,
       function(v) N:Set(key .. ".appearance.healthColorMode", v) end))
    col:AddRow(N.MakeColorPicker(col, L["Custom color"],
        function() return a.healthCustomColor end,
        function(v) N:Set(key .. ".appearance.healthCustomColor", v) end))
    col:AddRow(N.MakeColorPicker(col, L["Health loss color"],
        function() return a.healthLossColor end,
        function(v) N:Set(key .. ".appearance.healthLossColor", v) end))
    col:AddRow(N.MakeCheckbox(col, L["Inverted colors"],
        function() return a.healthInverted end,
        function(v) N:Set(key .. ".appearance.healthInverted", v and true or false) end))
    col:AddRow(N.MakeSlider(col, L["Fill darkness"], 0.2, 0.95, 0.05,
        function() return a.healthInvertDarkness or 0.8 end,
        function(v) N:Set(key .. ".appearance.healthInvertDarkness", v) end))
    local invRow = CreateFrame("Frame", nil, col)
    local invText = N.FontString(invRow, 11)
    invText:SetPoint("TOPLEFT", invRow, "TOPLEFT", 0, 0)
    invText:SetWidth(col:GetWidth() - 2 * N.CARD_PAD)
    invText:SetJustifyH("LEFT")
    invText:SetTextColor(uc(M.color.textDim))
    invText:SetText(L["INVERTED_HINT"])
    invRow._rowHeight = invText:GetStringHeight() + 6
    col:AddRow(invRow)
    col:AddRow(N.MakeSlider(col, L["Bar opacity"], 0, 1, 0.05,
        function() return a.barOpacity or 1 end,
        function(v) N:Set(key .. ".appearance.barOpacity", v) end))
    col:AddRow(N.MakeSlider(col, L["Background opacity"], 0, 1, 0.05,
        function() return a.backgroundOpacity or 1 end,
        function(v) N:Set(key .. ".appearance.backgroundOpacity", v) end))
    col:AddRow(N.MakeCheckbox(col, L["Dead color"],
        function() return a.deadColorEnabled end,
        function(v) N:Set(key .. ".appearance.deadColorEnabled", v) end))
    col:AddRow(N.MakeColorPicker(col, L["Color"],
        function() return a.deadColor end,
        function(v) N:Set(key .. ".appearance.deadColor", v) end))
    col:AddRow(N.MakeCheckbox(col, L["Show Dead text"],
        function() return a.deadText ~= false end,
        function(v) N:Set(key .. ".appearance.deadText", v) end))
    p:AddCard(col)

    local STYLE_OPTS = {
        { value = "flat", text = L["Flat"] },
        { value = "striped", text = L["Striped"] },
    }
    local ap = key .. ".appearance."

    local shield = N.MakeCard(p, L["Shield"])
    shield:AddRow(N.MakeCheckbox(shield, L["Enabled"],
        function() return a.absorb.enabled end, function(v) N:Set(ap .. "absorb.enabled", v) end))
    shield:AddRow(N.MakeDropdown(shield, L["Texture Style"], STYLE_OPTS,
        function() return a.absorb.style end, function(v) N:Set(ap .. "absorb.style", v) end))
    shield:AddRow(N.MakeSlider(shield, L["Opacity"], 0.1, 1, 0.05,
        function() return a.absorb.opacity end, function(v) N:Set(ap .. "absorb.opacity", v) end))
    shield:AddRow(N.MakeColorPicker(shield, L["Color"],
        function() return a.absorb.color end, function(v) N:Set(ap .. "absorb.color", v) end))
    shield:AddRow(N.MakeCheckbox(shield, L["Inverted fill"],
        function() return a.absorb.invertFill end, function(v) N:Set(ap .. "absorb.invertFill", v) end))
    shield:AddRow(N.MakeCheckbox(shield, L["Show Overshield Spark"],
        function() return a.showOvershield end, function(v) N:Set(ap .. "showOvershield", v) end))
    shield:AddRow(N.MakeColorPicker(shield, L["Overshield color"],
        function() return a.overshieldColor end, function(v) N:Set(ap .. "overshieldColor", v) end))
    p:AddCard(shield)

    local healAbsorb = N.MakeCard(p, L["Heal Absorb"])
    healAbsorb:AddRow(N.MakeCheckbox(healAbsorb, L["Enabled"],
        function() return a.healAbsorb.enabled end, function(v) N:Set(ap .. "healAbsorb.enabled", v) end))
    healAbsorb:AddRow(N.MakeDropdown(healAbsorb, L["Texture Style"], STYLE_OPTS,
        function() return a.healAbsorb.style end, function(v) N:Set(ap .. "healAbsorb.style", v) end))
    healAbsorb:AddRow(N.MakeSlider(healAbsorb, L["Opacity"], 0.1, 1, 0.05,
        function() return a.healAbsorb.opacity end, function(v) N:Set(ap .. "healAbsorb.opacity", v) end))
    healAbsorb:AddRow(N.MakeColorPicker(healAbsorb, L["Color"],
        function() return a.healAbsorb.color end, function(v) N:Set(ap .. "healAbsorb.color", v) end))
    p:AddCard(healAbsorb)

    local healPredict = N.MakeCard(p, L["Heal Prediction"])
    healPredict:AddRow(N.MakeCheckbox(healPredict, L["Enabled"],
        function() return a.healPredict.enabled end, function(v) N:Set(ap .. "healPredict.enabled", v) end))
    healPredict:AddRow(N.MakeSlider(healPredict, L["Opacity"], 0.1, 1, 0.05,
        function() return a.healPredict.opacity end, function(v) N:Set(ap .. "healPredict.opacity", v) end))
    healPredict:AddRow(N.MakeColorPicker(healPredict, L["Color"],
        function() return a.healPredict.color end, function(v) N:Set(ap .. "healPredict.color", v) end))
    local hideOwn = N.MakeCheckbox(healPredict, L["Hide my own heals"],
        function() return a.healPredict.hideOwn == true end, function(v) N:Set(ap .. "healPredict.hideOwn", v) end)
    N.SetTip(hideOwn, L["Hide my own heals"], L["HIDEOWNHEAL_TIP"])
    healPredict:AddRow(hideOwn)
    healPredict:AddRow(N.MakeCheckbox(healPredict, L["Own heals in another color"],
        function() return a.healPredict.ownColorEnabled == true end,
        function(v) N:Set(ap .. "healPredict.ownColorEnabled", v) end))
    healPredict:AddRow(N.MakeColorPicker(healPredict, L["Own heal color"],
        function() return a.healPredict.ownColor end, function(v) N:Set(ap .. "healPredict.ownColor", v) end))
    p:AddCard(healPredict)

    local function oh() return a.healPredict.overheal end
    local overheal = N.MakeCard(p, L["Overheal"])
    local lengthRow, edgeRow
    local function ohDim()
        local edge = oh().mode == "edge"
        lengthRow:SetAlpha(edge and 0.45 or 1)
        edgeRow:SetAlpha(edge and 1 or 0.45)
    end
    overheal:AddRow(N.MakeCheckbox(overheal, L["Show overheal beyond the frame"],
        function() return oh().enabled end, function(v) N:Set(ap .. "healPredict.overheal.enabled", v) end))
    overheal:AddRow(N.MakeDropdown(overheal, L["Overheal style"], {
        { value = "extend", text = L["Extend beyond the frame"] },
        { value = "edge", text = L["Thin bar at the edge"] },
    }, function() return oh().mode end,
       function(v) N:Set(ap .. "healPredict.overheal.mode", v); ohDim() end))
    lengthRow = N.MakeSlider(overheal, L["Overheal length"], 10, 120, 1,
        function() return oh().length end, function(v) N:Set(ap .. "healPredict.overheal.length", N.Round(v)) end)
    overheal:AddRow(lengthRow)
    edgeRow = N.MakeSlider(overheal, L["Overheal bar width"], 1, 8, 1,
        function() return oh().edgeWidth end, function(v) N:Set(ap .. "healPredict.overheal.edgeWidth", N.Round(v)) end)
    overheal:AddRow(edgeRow)
    overheal:AddRow(N.MakeSlider(overheal, L["Opacity"], 0.1, 1, 0.05,
        function() return oh().opacity end, function(v) N:Set(ap .. "healPredict.overheal.opacity", v) end))
    overheal:AddRow(N.MakeColorPicker(overheal, L["Color"],
        function() return oh().color end, function(v) N:Set(ap .. "healPredict.overheal.color", v) end))
    local ohHint = N.FontString(overheal, 11)
    ohHint:SetPoint("TOPLEFT", overheal, "TOPLEFT", N.CARD_PAD, overheal._y)
    ohHint:SetWidth(overheal:GetWidth() - 2 * N.CARD_PAD)
    ohHint:SetJustifyH("LEFT")
    ohHint:SetTextColor(uc(M.color.textDim))
    ohHint:SetText(L["OVERHEAL_HINT"])
    ohHint:SetHeight(ohHint:GetStringHeight() + 4)
    overheal:SetHeight(-overheal._y + ohHint:GetHeight() + N.CARD_PAD)
    p:AddCard(overheal)
    ohDim()

    -- Class colors: one pick per class plus a darken slider, shared by Party and Raid.
    local cls = N.MakeCard(p, L["Class colors"])
    local darken = N.MakeSlider(cls, L["Darken class colors"], 0, 0.6, 0.05,
        function() return N.db.core.classDarken or 0 end,
        function(v) N:Set("core.classDarken", v) end)
    cls:AddRow(darken)
    local tokens
    if N.Classic and N.Classic.CLASSES then
        tokens = N.Classic.CLASSES
    else
        tokens = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "DEATHKNIGHT", "SHAMAN", "MAGE",
                   "WARLOCK", "MONK", "DRUID", "DEMONHUNTER", "EVOKER" }
    end
    local names = LOCALIZED_CLASS_NAMES_MALE or {}
    local sorted = {}
    for _, token in ipairs(tokens) do
        if RAID_CLASS_COLORS and RAID_CLASS_COLORS[token] then sorted[#sorted + 1] = token end
    end
    table.sort(sorted, function(a, b) return (names[a] or a) < (names[b] or b) end)
    local pickers = {}
    for _, token in ipairs(sorted) do
        local picker = N.MakeColorPicker(cls, names[token] or token,
            function() return { N.ClassBaseRGB(token) } end,
            function(v) N:Set("core.classColors." .. token, v) end)
        pickers[#pickers + 1] = picker
        cls:AddRow(picker)
    end
    cls:AddRow(ActionButton(cls, L["Reset class colors"], function()
        N:Set("core.classColors", { _list = true })
        N:Set("core.classDarken", 0)
        darken.Refresh()
        for _, picker in ipairs(pickers) do picker.Refresh() end
    end))
    local hint = N.FontString(cls, 11)
    hint:SetPoint("TOPLEFT", cls, "TOPLEFT", N.CARD_PAD, cls._y)
    hint:SetWidth(cls:GetWidth() - 2 * N.CARD_PAD)
    hint:SetJustifyH("LEFT")
    hint:SetTextColor(uc(M.color.textDim))
    hint:SetText(L["CLASSCOLORS_HINT"])
    hint:SetHeight(hint:GetStringHeight() + 4)
    cls:SetHeight(-cls._y + hint:GetHeight() + N.CARD_PAD)
    p:AddCard(cls)

    local tcc = N.MakeCard(p, L["Time text"])
    tcc:AddRow(N.MakeCheckbox(tcc, L["Change the colour when time is running out"],
        function() return a.timeColor.enabled end,
        function(v) N:Set(key .. ".appearance.timeColor.enabled", v) end))
    tcc:AddRow(N.MakeSlider(tcc, L["Below (seconds)"], 1, 30, 1,
        function() return a.timeColor.seconds end,
        function(v) N:Set(key .. ".appearance.timeColor.seconds", N.Round(v)) end))
    tcc:AddRow(N.MakeColorPicker(tcc, L["Color"],
        function() return a.timeColor.color end,
        function(v) N:Set(key .. ".appearance.timeColor.color", v) end))
    tcc:AddRow(N.MakeSlider(tcc, L["Count in tenths below (seconds)"], 0, 30, 1,
        function() return a.timeColor.decimals end,
        function(v) N:Set(key .. ".appearance.timeColor.decimals", N.Round(v)) end))
    local tch = N.FontString(tcc, 11)
    tch:SetPoint("TOPLEFT", tcc, "TOPLEFT", N.CARD_PAD, tcc._y)
    tch:SetWidth(tcc:GetWidth() - 2 * N.CARD_PAD)
    tch:SetJustifyH("LEFT")
    tch:SetTextColor(uc(M.color.textDim))
    tch:SetText(L["TIMECOLOR_HINT"])
    tch:SetHeight(tch:GetStringHeight() + 4)
    tcc:SetHeight(-tcc._y + tch:GetHeight() + N.CARD_PAD)
    p:AddCard(tcc)

    local fb = N.MakeCard(p, L["Frame border"])
    fb:AddRow(N.MakeCheckbox(fb, L["Enabled"],
        function() return a.frameBorder.enabled end,
        function(v) N:Set(key .. ".appearance.frameBorder.enabled", v) end))
    fb:AddRow(N.MakeColorPicker(fb, L["Color"],
        function() return a.frameBorder.color end,
        function(v) N:Set(key .. ".appearance.frameBorder.color", v) end))
    fb:AddRow(N.MakeSlider(fb, L["Thickness"], 1, 4, 1,
        function() return a.frameBorder.thickness end,
        function(v) N:Set(key .. ".appearance.frameBorder.thickness", N.Round(v)) end))
    p:AddCard(fb)

    local border = N.MakeCard(p, L["Border"])
    border:AddRow(N.MakeColorPicker(border, L["Target Border Color"],
        function() return a.targetBorder.color end,
        function(v) N:Set(key .. ".appearance.targetBorder.color", v) end))
    border:AddRow(N.MakeSlider(border, L["Target Border Thickness"], 1, 4, 1,
        function() return a.targetBorder.thickness end,
        function(v) N:Set(key .. ".appearance.targetBorder.thickness", N.Round(v)) end))
    border:AddRow(N.MakeSlider(border, L["Target Border Opacity"], 0, 1, 0.05,
        function() return a.targetBorder.opacity or 1 end,
        function(v) N:Set(key .. ".appearance.targetBorder.opacity", v) end))
    border:AddRow(N.MakeCheckbox(border, L["Show target border"],
        function() return a.targetBorder.enabled ~= false end,
        function(v) N:Set(key .. ".appearance.targetBorder.enabled", v) end))
    border:AddRow(N.MakeColorPicker(border, L["Mouseover Border Color"],
        function() return a.hoverBorder.color end,
        function(v) N:Set(key .. ".appearance.hoverBorder.color", v) end))
    border:AddRow(N.MakeSlider(border, L["Mouseover Border Thickness"], 1, 4, 1,
        function() return a.hoverBorder.thickness end,
        function(v) N:Set(key .. ".appearance.hoverBorder.thickness", N.Round(v)) end))
    border:AddRow(N.MakeSlider(border, L["Mouseover Border Opacity"], 0, 1, 0.05,
        function() return a.hoverBorder.opacity or 1 end,
        function(v) N:Set(key .. ".appearance.hoverBorder.opacity", v) end))
    border:AddRow(N.MakeCheckbox(border, L["Show mouseover border"],
        function() return a.hoverBorder.enabled ~= false end,
        function(v) N:Set(key .. ".appearance.hoverBorder.enabled", v) end))
    p:AddCard(border)
end

local function AddStatusIconKinds(card, o, pth)
    for _, kind in ipairs(N.Indicators.statusIconKinds) do
        local row = CreateFrame("Frame", nil, card)
        row._rowHeight = 34

        local right = 0
        for i = #kind.icons, 1, -1 do
            local ic = kind.icons[i]
            local t = row:CreateTexture(nil, "ARTWORK")
            t:SetSize(30, 30)
            t:SetPoint("RIGHT", row, "RIGHT", -right, 0)
            if ic.atlas then
                t:SetAtlas(ic.atlas)
            else
                t:SetTexture(ic.tex)
                if ic.coord then t:SetTexCoord(unpack(ic.coord)) end
            end
            if ic.color then t:SetVertexColor(ic.color[1], ic.color[2], ic.color[3]) end
            right = right + 34
        end

        local cb = N.MakeCheckbox(row, L[kind.label] or kind.label,
            function() return not (o.show and o.show[kind.key] == false) end,
            function(v) N:Set(pth("show." .. kind.key), v) end)
        cb:SetParent(row)
        cb:ClearAllPoints()
        cb:SetPoint("LEFT", row, "LEFT", 0, 0)
        cb:SetPoint("RIGHT", row, "RIGHT", -(right + 6), 0)
        cb:SetHeight(24)
        card:AddRow(row)
    end
end

local TEXT_POSITION_LABELS = {
    topleft = "Top Left", top = "Top", topright = "Top Right",
    left = "Left", center = "Center", right = "Right",
    bottomleft = "Bottom Left", bottom = "Bottom", bottomright = "Bottom Right",
}

local function BuildThresholds(p, key, meta)
    local o = N.db[key].indicators.healthThresholds
    local base = key .. ".indicators.healthThresholds"
    local function touch() N:Fire("NUCLEUS_SETTING_CHANGED", key, base .. ".thresholds") end
    if N.Preview then p.previewHost = N.Preview.Create(p, meta.name) end

    local body
    local function rebuild()
        body()
        if N.OptionsResize then N.OptionsResize(p) end
    end

    body = function()
        for _, child in ipairs({ p:GetChildren() }) do
            if child ~= p.previewHost then child:Hide(); child:SetParent(nil) end
        end
        p._y = -4

        local c = N.MakeCard(p, L[meta.label])
        c:AddRow(N.MakeCheckbox(c, L["Enabled"],
            function() return o.enabled end, function(v) N:Set(base .. ".enabled", v) end))
        c:AddRow(N.MakeSlider(c, L["Thickness"], 1, 6, 1,
            function() return o.thickness end, function(v) N:Set(base .. ".thickness", N.Round(v)) end))
        local hint = N.FontString(c, 11)
        hint:SetPoint("TOPLEFT", c, "TOPLEFT", N.CARD_PAD, c._y)
        hint:SetWidth(c:GetWidth() - 2 * N.CARD_PAD)
        hint:SetJustifyH("LEFT")
        hint:SetTextColor(uc(M.color.textDim))
        hint:SetText(L["THRESHOLD_HINT"])
        hint:SetHeight(hint:GetStringHeight() + 4)
        c:SetHeight(-c._y + hint:GetHeight() + N.CARD_PAD)
        p:AddCard(c)

        local list = N.MakeCard(p, L["Thresholds"])
        for i, t in ipairs(o.thresholds) do
            local row = CreateFrame("Frame", nil, list)
            row._rowHeight = 32

            local pct = N.MakeTextInput(row, nil,
                function() return tostring(t.pct or 0) end,
                function(v)
                    local n = tonumber(v)
                    if n then
                        t.pct = math.max(1, math.min(99, math.floor(n + 0.5)))
                        touch()
                    end
                end)
            pct:SetParent(row)
            pct:ClearAllPoints()
            pct:SetPoint("LEFT", row, "LEFT", 0, 0)
            pct:SetSize(64, 24)
            local sign = N.FontString(row, 12)
            sign:SetPoint("LEFT", pct, "RIGHT", 4, 0)
            sign:SetText("%")
            sign:SetTextColor(uc(M.color.textDim))

            local sw = CreateFrame("Button", nil, row)
            sw:SetSize(34, 20)
            sw:SetPoint("LEFT", pct, "RIGHT", 28, 0)
            N.SkinRound(sw, M.color.base, M.color.line, true)
            local fill = sw._nucFill
            local col = t.color or { 1, 0, 0 }
            fill:SetColorTexture(col[1], col[2], col[3])
            sw:SetScript("OnEnter", function() N.SetPanelBorder(sw, M.color.accent) end)
            sw:SetScript("OnLeave", function() N.SetPanelBorder(sw, M.color.line) end)
            sw:SetScript("OnClick", function()
                local cc = t.color or { 1, 0, 0 }
                N.ColorPicker:Open({
                    r = cc[1], g = cc[2], b = cc[3], title = L["Color"],
                    onChange = function(r, g, b) fill:SetColorTexture(r, g, b) end,
                    onAccept = function(r, g, b)
                        t.color = { r, g, b }
                        fill:SetColorTexture(r, g, b)
                        touch()
                    end,
                    onCancel = function()
                        local old = t.color or { 1, 0, 0 }
                        fill:SetColorTexture(old[1], old[2], old[3])
                    end,
                })
            end)

            local del = CreateFrame("Button", nil, row)
            del:SetSize(24, 22)
            del:SetPoint("RIGHT", row, "RIGHT", 0, 0)
            N.SkinRound(del, M.color.base, M.color.line, true)
            local tint = N.MakeCross(del, 9, 2)
            tint(uc(M.color.textDim))
            del:SetScript("OnEnter", function()
                del._nucFill:SetColorTexture(0.80, 0.22, 0.22, 1)
                tint(1, 1, 1, 1)
            end)
            del:SetScript("OnLeave", function()
                del._nucFill:SetColorTexture(uc(M.color.base))
                tint(uc(M.color.textDim))
            end)
            del:SetScript("OnClick", function()
                table.remove(o.thresholds, i)
                touch()
                rebuild()
            end)
            list:AddRow(row)
        end
        if #o.thresholds < N.Indicators.THRESHOLD_MAX then
            list:AddRow(ActionButton(list, "+  " .. L["Add threshold"], function()
                table.insert(o.thresholds, { pct = 50, color = { 1, 0.85, 0 } })
                touch()
                rebuild()
            end))
        end
        p:AddCard(list)
    end
    body()
end

local function BuildIndicator(p, key, meta)
    if meta.thresholds then return BuildThresholds(p, key, meta) end
    local base = key .. ".indicators." .. meta.name
    local o = N.db[key].indicators[meta.name]
    local function pth(f) return base .. "." .. f end

    if N.Preview then p.previewHost = N.Preview.Create(p, meta.name) end

    local c = N.MakeCard(p, L[meta.label])
    c:AddRow(N.MakeCheckbox(c, L["Enabled"],
        function() return o.enabled end,
        function(v) N:Set(pth("enabled"), v) end))

    if meta.name == "name" then
        -- Sample names have a surname so the Name indicator's format (full / first / last) can be tried.
        c:AddRow(N.MakeDropdown(c, L["Name format"], {
            { value = "full", text = L["First and last name"] },
            { value = "first", text = L["First name only"] },
            { value = "last", text = L["Last name only"] },
        }, function() return o.nameFormat or "full" end, function(v) N:Set(pth("nameFormat"), v) end))
    end

    if meta.name == "role" then
        local paintRoles
        local styleOpts = {
            { value = "square", text = L["Square"] },
            { value = "square2", text = L["Square 2"] },
            { value = "circle", text = L["Circle"] },
        }
        if N.Indicators.RoleTinyAvailable() then
            styleOpts[#styleOpts + 1] = { value = "tiny", text = L["ROLE_STYLE_tiny"] }
        end
        c:AddRow(N.MakeDropdown(c, L["Icon Style"], styleOpts,
            function() return o.shape end, function(v) N:Set(pth("shape"), v); if paintRoles then paintRoles() end end))
        local rolesRow = CreateFrame("Frame", nil, c)
        rolesRow._rowHeight = 30
        local roleTex, roleNames = {}, { "TANK", "HEALER", "DAMAGER" }
        for i = 1, 3 do
            local t = rolesRow:CreateTexture(nil, "ARTWORK")
            t:SetSize(24, 24)
            t:SetPoint("LEFT", rolesRow, "LEFT", (i - 1) * 32, 0)
            roleTex[i] = t
        end
        function paintRoles()
            for i, role in ipairs(roleNames) do
                if not N.Indicators.ApplyRoleArt(roleTex[i], o.shape, role) then roleTex[i]:SetTexture(nil) end
            end
        end
        paintRoles()
        c:AddRow(rolesRow)
        c:AddRow(N.MakeCheckbox(c, L["Show for tanks"],
            function() return o.showTank end, function(v) N:Set(pth("showTank"), v) end))
        c:AddRow(N.MakeCheckbox(c, L["Show for healers"],
            function() return o.showHealer end, function(v) N:Set(pth("showHealer"), v) end))
        c:AddRow(N.MakeCheckbox(c, L["Show for damage dealers"],
            function() return o.showDamager end, function(v) N:Set(pth("showDamager"), v) end))
        c:AddRow(N.MakeCheckbox(c, L["Hide in combat"],
            function() return o.hideInCombat end, function(v) N:Set(pth("hideInCombat"), v) end))
        c:AddRow(N.MakeCheckbox(c, L["Show when solo"],
            function() return o.showSolo ~= false end, function(v) N:Set(pth("showSolo"), v) end))
    end

    if meta.name == "leader" then
        c:AddRow(N.MakeCheckbox(c, L["Show raid assistants"],
            function() return o.showAssist ~= false end, function(v) N:Set(pth("showAssist"), v) end))
    end

    if meta.privateMarker then
        local modOpts = {}
        for _, m in ipairs({
            { "alt-ctrl", "Alt + Ctrl" }, { "alt", "Alt" }, { "ctrl", "Ctrl" }, { "shift", "Shift" },
            { "alt-shift", "Alt + Shift" }, { "ctrl-shift", "Ctrl + Shift" }, { "alt-ctrl-shift", "Alt + Ctrl + Shift" },
        }) do
            modOpts[#modOpts + 1] = { value = m[1], text = m[2] }
        end
        c:AddRow(N.MakeDropdown(c, L["PM_MODIFIER"], modOpts,
            function() return o.modifier or "alt-ctrl" end, function(v) N:Set(pth("modifier"), v) end))
        c:AddRow(N.MakeDropdown(c, L["PM_BUTTON"], {
            { value = "LeftButton", text = L["Left Click"] },
            { value = "RightButton", text = L["Right Click"] },
            { value = "MiddleButton", text = L["Middle Click"] },
        }, function() return o.button or "RightButton" end, function(v) N:Set(pth("button"), v) end))
        c:AddRow(ActionButton(c, L["PM_CLEAR"], function()
            if N.PrivateMarker then N.PrivateMarker.ClearAll() end
        end))
        local hint = CreateFrame("Frame", nil, c)
        local ht = N.FontString(hint, 11)
        ht:SetPoint("TOPLEFT", hint, "TOPLEFT", 0, 0)
        ht:SetWidth(c:GetWidth() - 2 * N.CARD_PAD)
        ht:SetJustifyH("LEFT")
        ht:SetTextColor(uc(M.color.textDim))
        ht:SetText(L["PM_HINT"])
        hint._rowHeight = ht:GetStringHeight() + 6
        c:AddRow(hint)
    end

    if meta.threat then
        local function note(row, text)
            local info = N.FontString(row, 11)
            info:SetPoint("RIGHT", row, "RIGHT", 0, 0)
            info:SetTextColor(uc(M.color.textDim))
            info:SetText(text)
            return row
        end
        c:AddRow(note(N.MakeCheckbox(c, L["Blink"],
            function() return o.blink end, function(v) N:Set(pth("blink"), v) end), L["THREAT_BLINK_INFO"]))
        c:AddRow(note(N.MakeCheckbox(c, L["Show low threat"],
            function() return o.showLow end, function(v) N:Set(pth("showLow"), v) end), L["THREAT_LOW_INFO"]))
        c:AddRow(note(N.MakeColorPicker(c, L["Yellow"],
            function() return o.lowColor end, function(v) N:Set(pth("lowColor"), v) end), L["THREAT_YELLOW_INFO"]))
        c:AddRow(note(N.MakeColorPicker(c, L["Orange"],
            function() return o.warnColor end, function(v) N:Set(pth("warnColor"), v) end), L["AGGRO_ORANGE_INFO"]))
        c:AddRow(note(N.MakeColorPicker(c, L["Red"],
            function() return o.tankColor end, function(v) N:Set(pth("tankColor"), v) end), L["AGGRO_RED_INFO"]))
    end

    if meta.name == "raidRole" then
        c:AddRow(N.MakeCheckbox(c, L["Show main tank"],
            function() return o.showTank ~= false end, function(v) N:Set(pth("showTank"), v) end))
        c:AddRow(N.MakeCheckbox(c, L["Show main assist"],
            function() return o.showAssist ~= false end, function(v) N:Set(pth("showAssist"), v) end))
    end

    if meta.format then
        c:AddRow(N.MakeDropdown(c, L["Format"], {
            { value = "percent", text = L["Percent"] },
            { value = "percentNoSign", text = L["Percent (no %)"] },
            { value = "value", text = L["Value"] },
            { value = "valuePercent", text = L["Value | Percent"] },
            { value = "percentValue", text = L["Percent | Value"] },
            { value = "deficit", text = L["Deficit"] },
            { value = "custom", text = L["Custom"] },
        }, function() return o.format end, function(v) N:Set(pth("format"), v) end))
        c:AddRow(N.MakeTextInput(c, L["CUSTOM_FORMAT_LABEL"],
            function() return o.customFormat end, function(v) N:Set(pth("customFormat"), v) end))
        c:AddRow(N.MakeCheckbox(c, L["Hide at full health"],
            function() return o.hideAtFull end, function(v) N:Set(pth("hideAtFull"), v) end))
        -- Shield / heal absorb text: format, color, prefix.
        local function extraRows(part, label, defColor, defPrefix)
            local function cur() return o[part] or {} end
            c:AddRow(N.MakeDropdown(c, L[label], {
                { value = "none", text = L["None"] },
                { value = "short", text = L["Short (12K)"] },
                { value = "full", text = L["Full (12,345)"] },
            }, function() return cur().format or "none" end, function(v) N:Set(pth(part .. ".format"), v) end))
            c:AddRow(N.MakeColorPicker(c, L[label .. " color"],
                function() return cur().color or defColor end, function(v) N:Set(pth(part .. ".color"), v) end))
            c:AddRow(N.MakeTextInput(c, L[label .. " prefix"],
                function() return cur().delimiter or defPrefix end, function(v) N:Set(pth(part .. ".delimiter"), v) end))
        end
        extraRows("shield", "Shield text", { 0, 1, 0 }, "+")
        extraRows("healAbsorb", "Heal absorb text", { 1, 0, 0 }, "-")
    end

    if meta.absorbFormat then
        c:AddRow(N.MakeDropdown(c, L["Format"], {
            { value = "short", text = L["Short (12K)"] },
            { value = "full", text = L["Full (12,345)"] },
            { value = "percent", text = L["Percent of max health"] },
        }, function() return o.format end, function(v) N:Set(pth("format"), v) end))
    end

    if meta.levelFormat then
        c:AddRow(N.MakeDropdown(c, L["Format"], {
            { value = "full", text = L["Level 80"] },
            { value = "short", text = L["Lvl 80"] },
            { value = "number", text = L["80"] },
        }, function() return o.format end, function(v) N:Set(pth("format"), v) end))
        c:AddRow(N.MakeCheckbox(c, L["Class color"],
            function() return o.classColor end, function(v) N:Set(pth("classColor"), v) end))
    end

    if meta.lowMana then
        c:AddRow(N.MakeSlider(c, L["Mana below (%)"], 5, 90, 5,
            function() return o.threshold or 20 end, function(v) N:Set(pth("threshold"), N.Round(v)) end))
        c:AddRow(N.MakeDropdown(c, L["Show for"], {
            { value = "healers", text = L["Healers only"] },
            { value = "guess", text = L["LOWMANA_GUESS"] },
            { value = "all", text = L["LOWMANA_ALL"] },
        }, function()
            if o.showFor and o.showFor ~= "auto" then return o.showFor end
            return o.healersOnly == false and "all" or "healers"
        end, function(v) N:Set(pth("showFor"), v) end))
        c:AddRow(N.MakeTextInput(c, L["Low mana text"],
            function() return o.text or "" end, function(v) N:Set(pth("text"), v) end))
        c:AddRow(N.MakeCheckbox(c, L["Blink"],
            function() return o.blink == true end, function(v) N:Set(pth("blink"), v) end))
    end

    if meta.shield then
        c:AddRow(N.MakeSlider(c, L["Height"], 1, 100, 1,
            function() return o.height end, function(v) N:Set(pth("height"), N.Round(v)) end))
        c:AddRow(N.MakeDropdown(c, L["Position"], {
            { value = "bottom", text = L["Bottom"] },
            { value = "top", text = L["Top"] },
        }, function() return o.position end, function(v) N:Set(pth("position"), v) end))
        c:AddRow(N.MakeSlider(c, L["X offset"], -100, 100, 1,
            function() return o.x end, function(v) N:Set(pth("x"), N.Round(v)) end))
        c:AddRow(N.MakeSlider(c, L["Y offset"], -100, 100, 1,
            function() return o.y end, function(v) N:Set(pth("y"), N.Round(v)) end))
        c:AddRow(N.MakeDropdown(c, L["Fill from"], {
            { value = "left", text = L["Left"] },
            { value = "right", text = L["Right"] },
        }, function() return o.growFrom end, function(v) N:Set(pth("growFrom"), v) end))
        c:AddRow(N.MakeColorPicker(c, L["Color"],
            function() return o.color end, function(v) N:Set(pth("color"), v) end))
        c:AddRow(N.MakeSlider(c, L["Opacity"], 0.1, 1, 0.05,
            function() return o.alpha end, function(v) N:Set(pth("alpha"), v) end))
        c:AddRow(N.MakeCheckbox(c, L["Only show overshields"],
            function() return o.onlyOvershield end, function(v) N:Set(pth("onlyOvershield"), v) end))
    elseif meta.cast then
        c:AddRow(N.MakeSlider(c, L["Height"], 3, 30, 1,
            function() return o.height end, function(v) N:Set(pth("height"), N.Round(v)) end))
        c:AddRow(N.MakeDropdown(c, L["Position"], {
            { value = "bottom", text = L["Bottom"] },
            { value = "top", text = L["Top"] },
            { value = "below", text = L["Below the frame"] },
            { value = "above", text = L["Above the frame"] },
        }, function() return o.position end, function(v) N:Set(pth("position"), v) end))
        c:AddRow(N.MakeSlider(c, L["Width (0 = frame width)"], 0, 300, 1,
            function() return o.width end, function(v) N:Set(pth("width"), N.Round(v)) end))
        c:AddRow(N.MakeSlider(c, L["X offset"], -100, 100, 1,
            function() return o.x end, function(v) N:Set(pth("x"), N.Round(v)) end))
        c:AddRow(N.MakeSlider(c, L["Y offset"], -100, 100, 1,
            function() return o.y end, function(v) N:Set(pth("y"), N.Round(v)) end))
        local builtIn = {
            { value = "nucleus", text = "Nucleus" },
            { value = "nucleus2", text = "Nucleus 2" },
            { value = "nucleus3", text = "Nucleus Gloss" },
            { value = "flat", text = L["Flat"] },
            { value = "gradient", text = L["Gradient"] },
            { value = "modern", text = L["Modern"] },
        }
        local function textureOptions()
            local out = { { value = "same", text = L["Same as health bar"] } }
            for _, t in ipairs(builtIn) do
                out[#out + 1] = { value = t.value, text = t.text, icon = M.barTextures[t.value] }
            end
            for _, t in ipairs(M.SharedList("statusbar")) do
                out[#out + 1] = { value = t.value, text = t.text, icon = t.path }
            end
            return out
        end
        c:AddRow(N.MakeLabeledPicker(c, L["Bar texture"], textureOptions,
            function() return o.texture or "same" end,
            function(v) N:Set(pth("texture"), v) end,
            function(v)
                for _, t in ipairs(textureOptions()) do
                    if t.value == v then return t.text, t.icon end
                end
                return M.SharedName(v) or v, M.BarTexturePath(v)
            end))
        c:AddRow(N.MakeSlider(c, L["Border size"], 0, 4, 1,
            function() return o.borderSize end, function(v) N:Set(pth("borderSize"), N.Round(v)) end))
        c:AddRow(N.MakeColorPicker(c, L["Border color"],
            function() return o.borderColor end, function(v) N:Set(pth("borderColor"), v) end))
        c:AddRow(N.MakeSlider(c, L["Background opacity"], 0, 1, 0.05,
            function() return o.bgAlpha end, function(v) N:Set(pth("bgAlpha"), v) end))
        c:AddRow(N.MakeCheckbox(c, L["Show icon"],
            function() return o.showIcon end, function(v) N:Set(pth("showIcon"), v) end))
        c:AddRow(N.MakeDropdown(c, L["Icon side"], {
            { value = "left", text = L["Left"] },
            { value = "right", text = L["Right"] },
        }, function() return o.iconSide or "left" end, function(v) N:Set(pth("iconSide"), v) end))
        c:AddRow(N.MakeCheckbox(c, L["Show spark"],
            function() return o.showSpark end, function(v) N:Set(pth("showSpark"), v) end))
    elseif meta.missing then
        c:AddRow(N.MakeSlider(c, L["Icon size"], 8, 32, 1,
            function() return o.size end, function(v) N:Set(pth("size"), N.Round(v)) end))
        c:AddRow(N.MakeSlider(c, L["Spacing"], 0, 10, 1,
            function() return o.spacing end, function(v) N:Set(pth("spacing"), N.Round(v)) end))
        local posOpts = {}
        for _, key in ipairs(N.UnitFrame.TEXT_POSITIONS) do
            posOpts[#posOpts + 1] = { value = key, text = L[TEXT_POSITION_LABELS[key]] }
        end
        c:AddRow(N.MakeDropdown(c, L["Position"], posOpts,
            function() return o.position end, function(v) N:Set(pth("position"), v) end))
        c:AddRow(N.MakeDropdown(c, L["Growth direction"], {
            { value = "RIGHT", text = L["Right"] },
            { value = "LEFT", text = L["Left"] },
            { value = "UP", text = L["Up"] },
            { value = "DOWN", text = L["Down"] },
        }, function() return o.growth end, function(v) N:Set(pth("growth"), v) end))
        c:AddRow(N.MakeSlider(c, L["X offset"], -60, 60, 1,
            function() return o.x end, function(v) N:Set(pth("x"), N.Round(v)) end))
        c:AddRow(N.MakeSlider(c, L["Y offset"], -60, 60, 1,
            function() return o.y end, function(v) N:Set(pth("y"), N.Round(v)) end))
        c:AddRow(N.MakeCheckbox(c, L["Hide in combat"],
            function() return o.hideInCombat end, function(v) N:Set(pth("hideInCombat"), v) end))
        local hlReflow
        local function section(text)
            local row = CreateFrame("Frame", nil, c)
            local fs = N.FontString(row, 12)
            fs:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
            fs:SetTextColor(uc(M.color.accentBright))
            fs:SetText(text)
            row._rowHeight = 22
            return row
        end
        local function modes()
            return {
                { value = "none", text = L["None"] },
                { value = "border", text = L["Border"] },
                { value = "pixel", text = L["GLOW_pixel"] },
                { value = "halo", text = L["GLOW_halo"] },
                { value = "pulse", text = L["GLOW_pulse"] },
                { value = "blink", text = L["Blink"] },
            }
        end
        c:AddRow(section(L["MB_SEC_MISSING"]))
        c:AddRow(N.MakeDropdown(c, L["Highlight"], modes(), function() return o.highlight or "none" end,
           function(v) N:Set(pth("highlight"), v); if hlReflow then hlReflow() end end))
        c:AddRow(N.MakeColorPicker(c, L["Color"],
            function() return o.highlightColor end, function(v) N:Set(pth("highlightColor"), v) end))
        local HL_USES = {
            color = { border = true, pixel = true, halo = true, pulse = true },
            thick = { border = true, pixel = true, halo = true, pulse = true },
            len = { pixel = true },
            speed = { pixel = true, halo = true, pulse = true },
            dist = { pixel = true, halo = true, pulse = true },
            hint = { border = true, pixel = true, halo = true, pulse = true },
        }
        local hlItems, hlY0, hlGap = {}, c._y, nil
        local function hlAdd(which, row, src)
            c:AddRow(row)
            if not hlGap then hlGap = (hlY0 - c._y) - (row._rowHeight or 0) end
            hlItems[#hlItems + 1] = { row = row, which = which, src = src or "highlight" }
        end
        hlAdd("thick", N.MakeSlider(c, L["Thickness"], 1, 6, 1,
            function() return o.highlightThickness or 1 end, function(v) N:Set(pth("highlightThickness"), N.Round(v)) end))
        hlAdd("len", N.MakeSlider(c, L["Line length"], 2, 20, 1,
            function() return o.highlightLength or 4 end, function(v) N:Set(pth("highlightLength"), N.Round(v)) end))
        hlAdd("speed", N.MakeSlider(c, L["Speed"], 0.05, 1.5, 0.05,
            function() return o.highlightSpeed or 0.3 end, function(v) N:Set(pth("highlightSpeed"), v) end))
        hlAdd("dist", N.MakeSlider(c, L["Distance"], -6, 12, 1,
            function() return o.highlightDistance or 0 end, function(v) N:Set(pth("highlightDistance"), N.Round(v)) end))
        local hlRow = CreateFrame("Frame", nil, c)
        local hlText = N.FontString(hlRow, 11)
        hlText:SetPoint("TOPLEFT", hlRow, "TOPLEFT", 0, 0)
        hlText:SetWidth(c:GetWidth() - 2 * N.CARD_PAD)
        hlText:SetJustifyH("LEFT")
        hlText:SetTextColor(uc(M.color.textDim))
        hlText:SetText(L["MB_HIGHLIGHT_HINT"])
        hlRow._rowHeight = hlText:GetStringHeight() + 6
        hlAdd("hint", hlRow)
        -- About-to-expire settings, shown while the warning time is above 0.
        hlAdd("always", section(L["MB_SEC_EXPIRING"]))
        local warn = N.MakeSlider(c, L["MB_WARN"], 0, 30, 1,
            function() return o.warnMinutes or 0 end,
            function(v) N:Set(pth("warnMinutes"), N.Round(v)); if hlReflow then hlReflow() end end)
        N.SetTip(warn, L["MB_WARN"], L["MB_WARN_TIP"])
        hlAdd("always", warn)
        hlAdd("warn", N.MakeDropdown(c, L["Highlight"], modes(), function() return o.warnHighlight or "border" end,
           function(v) N:Set(pth("warnHighlight"), v); if hlReflow then hlReflow() end end), "warnHighlight")
        hlAdd("color", N.MakeColorPicker(c, L["Color"],
            function() return o.warnColor end, function(v) N:Set(pth("warnColor"), v) end), "warnHighlight")
        hlAdd("thick", N.MakeSlider(c, L["Thickness"], 1, 6, 1,
            function() return o.warnThickness or 1 end, function(v) N:Set(pth("warnThickness"), N.Round(v)) end), "warnHighlight")
        hlAdd("len", N.MakeSlider(c, L["Line length"], 2, 20, 1,
            function() return o.warnLength or 4 end, function(v) N:Set(pth("warnLength"), N.Round(v)) end), "warnHighlight")
        hlAdd("speed", N.MakeSlider(c, L["Speed"], 0.05, 1.5, 0.05,
            function() return o.warnSpeed or 0.3 end, function(v) N:Set(pth("warnSpeed"), v) end), "warnHighlight")
        hlAdd("dist", N.MakeSlider(c, L["Distance"], -6, 12, 1,
            function() return o.warnDistance or 0 end, function(v) N:Set(pth("warnDistance"), N.Round(v)) end), "warnHighlight")
        local function wanted(it)
            if it.src == "warnHighlight" and (o.warnMinutes or 0) <= 0 then return false end
            if it.which == "warn" or it.which == "always" then return true end
            local mode = o[it.src] or (it.src == "warnHighlight" and "border" or "none")
            return HL_USES[it.which][mode] == true
        end
        -- Show only the settings that the chosen highlight uses and move the cards below along.
        function hlReflow()
            local oldY, y = c._y, hlY0
            for _, it in ipairs(hlItems) do
                local show = wanted(it)
                it.row:SetShown(show)
                if show then
                    it.row:ClearAllPoints()
                    it.row:SetPoint("TOPLEFT", c, "TOPLEFT", N.CARD_PAD, y)
                    it.row:SetPoint("RIGHT", c, "RIGHT", -N.CARD_PAD, 0)
                    y = y - (it.row._rowHeight or 0) - hlGap
                end
            end
            c._y = y
            c:SetHeight(-y + N.CARD_PAD - hlGap)
            local cTop = select(5, c:GetPoint(1))
            local dy = y - oldY
            for _, ch in ipairs({ p:GetChildren() }) do
                if ch ~= c and ch.GetPoint then
                    local pt, rel, rp, x, yo = ch:GetPoint(1)
                    if pt == "TOPLEFT" and rel == p and cTop and yo and yo < cTop then
                        ch:SetPoint("TOPLEFT", p, "TOPLEFT", x, yo + dy)
                        local p2, r2, rp2, x2, y2 = ch:GetPoint(2)
                        if p2 == "TOPRIGHT" then ch:SetPoint("TOPRIGHT", p, "TOPRIGHT", x2, y2 + dy) end
                    end
                end
            end
            -- Before the card is placed there is nothing below it to move.
            if cTop and p._y then p._y = p._y + dy; p:SetHeight(-p._y + 10) end
            if N.OptionsResize then N.OptionsResize(p) end
        end
        hlReflow()
    elseif meta.private then
        -- Blizzard draws these icons; we only choose the slots and what each shows.
        c:AddRow(N.MakeSlider(c, L["Max icons"], 1, 5, 1,
            function() return o.num end, function(v) N:Set(pth("num"), N.Round(v)) end))
        c:AddRow(N.MakeSlider(c, L["Icon size"], 8, 48, 1,
            function() return o.size end, function(v) N:Set(pth("size"), N.Round(v)) end))
        c:AddRow(N.MakeSlider(c, L["Spacing"], 0, 10, 1,
            function() return o.spacing end, function(v) N:Set(pth("spacing"), N.Round(v)) end))
        local posOpts = {}
        for _, key in ipairs(N.UnitFrame.TEXT_POSITIONS) do
            posOpts[#posOpts + 1] = { value = key, text = L[TEXT_POSITION_LABELS[key]] }
        end
        c:AddRow(N.MakeDropdown(c, L["Position"], posOpts,
            function() return o.position end, function(v) N:Set(pth("position"), v) end))
        c:AddRow(N.MakeDropdown(c, L["Growth direction"], {
            { value = "RIGHT", text = L["Right"] },
            { value = "LEFT", text = L["Left"] },
            { value = "UP", text = L["Up"] },
            { value = "DOWN", text = L["Down"] },
        }, function() return o.growth end, function(v) N:Set(pth("growth"), v) end))
        c:AddRow(N.MakeSlider(c, L["X offset"], -60, 60, 1,
            function() return o.x end, function(v) N:Set(pth("x"), N.Round(v)) end))
        c:AddRow(N.MakeSlider(c, L["Y offset"], -60, 60, 1,
            function() return o.y end, function(v) N:Set(pth("y"), N.Round(v)) end))
        c:AddRow(N.MakeSlider(c, L["Border scale"], 0.5, 2, 0.1,
            function() return o.borderScale end, function(v) N:Set(pth("borderScale"), v) end))
    elseif meta.aggro then
        c:AddRow(N.MakeSlider(c, L["Thickness"], 1, 10, 1,
            function() return o.thickness end, function(v) N:Set(pth("thickness"), N.Round(v)) end))
        c:AddRow(N.MakeCheckbox(c, L["Fade inward"],
            function() return o.gradient end, function(v) N:Set(pth("gradient"), v) end))
        local function colorRow(label, note, key)
            local row = N.MakeColorPicker(c, label,
                function() return o[key] end, function(v) N:Set(pth(key), v) end)
            local info = N.FontString(row, 11)
            info:SetPoint("RIGHT", row, "RIGHT", 0, 0)
            info:SetTextColor(uc(M.color.textDim))
            info:SetText(note)
            c:AddRow(row)
        end
        colorRow(L["Orange"], L["AGGRO_ORANGE_INFO"], "warnColor")
        colorRow(L["Red"], L["AGGRO_RED_INFO"], "tankColor")
    elseif meta.status then
        -- Nine spots map to the vertical anchor plus the horizontal alignment.
        local SPOTS = {
            topleft = { "top", "left" }, top = { "top", "center" }, topright = { "top", "right" },
            left = { "center", "left" }, center = { "center", "center" }, right = { "center", "right" },
            bottomleft = { "bottom", "left" }, bottom = { "bottom", "center" }, bottomright = { "bottom", "right" },
        }
        local spotOpts = {}
        for _, key in ipairs(N.UnitFrame.TEXT_POSITIONS) do
            spotOpts[#spotOpts + 1] = { value = key, text = L[TEXT_POSITION_LABELS[key]] }
        end
        c:AddRow(N.MakeDropdown(c, L["Position"], spotOpts, function()
            local v, h = o.anchor or "bottom", o.align or "center"
            if v == "center" then return h end
            if h == "center" then return v end
            return v .. h
        end, function(spot)
            local s = SPOTS[spot]
            if not s then return end
            N:Set(pth("anchor"), s[1])
            N:Set(pth("align"), s[2])
        end))
        c:AddRow(N.MakeCheckbox(c, L["Show timer"],
            function() return o.showTimer end, function(v) N:Set(pth("showTimer"), v) end))
        c:AddRow(N.MakeCheckbox(c, L["Show background"],
            function() return o.showBackground end, function(v) N:Set(pth("showBackground"), v) end))
        c:AddRow(N.MakeSlider(c, L["Size"], 6, 30, 1,
            function() return o.size end, function(v) N:Set(pth("size"), N.Round(v)) end))
        c:AddRow(N.MakeDropdown(c, L["Font outline"], {
            { value = "thin", text = L["Thin outline"] },
            { value = "thick", text = L["Thick outline"] },
            { value = "shadow", text = L["Shadow"] },
            { value = "none", text = L["None"] },
        }, function() return o.outline or "thin" end, function(v) N:Set(pth("outline"), v) end))
        c:AddRow(N.MakeSlider(c, L["X offset"], -40, 40, 1,
            function() return o.x or 0 end, function(v) N:Set(pth("x"), N.Round(v)) end))
        c:AddRow(N.MakeSlider(c, L["Y offset"], -40, 40, 1,
            function() return o.y end, function(v) N:Set(pth("y"), N.Round(v)) end))
    elseif meta.bar then
        c:AddRow(N.MakeDropdown(c, L["Position"], {
            { value = "bottom", text = L["Bottom"] },
            { value = "top", text = L["Top"] },
            { value = "left", text = L["Left"] },
            { value = "right", text = L["Right"] },
        }, function() return o.position or "bottom" end, function(v) N:Set(pth("position"), v) end))
        c:AddRow(N.MakeSlider(c, L["Thickness"], 2, 14, 1,
            function() return o.height end, function(v) N:Set(pth("height"), N.Round(v)) end))
        c:AddRow(N.MakeSlider(c, L["X offset"], -40, 40, 1,
            function() return o.x end, function(v) N:Set(pth("x"), N.Round(v)) end))
        c:AddRow(N.MakeSlider(c, L["Y offset"], -40, 40, 1,
            function() return o.y end, function(v) N:Set(pth("y"), N.Round(v)) end))
    else
        if meta.positioned or meta.iconPosition then
            local posOpts = {}
            for _, key in ipairs(N.UnitFrame.TEXT_POSITIONS) do
                posOpts[#posOpts + 1] = { value = key, text = L[TEXT_POSITION_LABELS[key]] }
            end
            c:AddRow(N.MakeDropdown(c, L["Position"], posOpts,
                function()
                    return o.position or (meta.iconPosition and N.Indicators.DefaultPosition(meta.name)) or "center"
                end,
                function(v) N:Set(pth("position"), v) end))
        end
        if meta.positioned then
            c:AddRow(N.MakeDropdown(c, L["Color mode"], {
                { value = "custom", text = L["Custom color"] },
                { value = "class", text = L["Class color"] },
            }, function() return o.colorMode end, function(v) N:Set(pth("colorMode"), v) end))
        end
        if meta.text then
            c:AddRow(N.MakeColorPicker(c, L["Color"],
                function() return o.color end, function(v) N:Set(pth("color"), v) end))
        end
        c:AddRow(N.MakeSlider(c, L["Size"], 6, meta.icon and 64 or 30, 1,
            function() return o.size end, function(v) N:Set(pth("size"), N.Round(v)) end))
        if meta.name == "name" or meta.name == "healthText" then
            c:AddRow(N.MakeDropdown(c, L["Font outline"], {
                { value = "thin", text = L["Thin outline"] },
                { value = "thick", text = L["Thick outline"] },
                { value = "shadow", text = L["Shadow"] },
                { value = "none", text = L["None"] },
            }, function() return o.outline or "thin" end, function(v) N:Set(pth("outline"), v) end))
        end
        if meta.name == "name" then
            c:AddRow(N.MakeSlider(c, L["Max characters (0 = no limit)"], 0, 20, 1,
                function() return o.maxChars or 0 end, function(v) N:Set(pth("maxChars"), N.Round(v)) end))
        end
        c:AddRow(N.MakeSlider(c, L["X offset"], -40, 40, 1,
            function() return o.x end, function(v) N:Set(pth("x"), N.Round(v)) end))
        c:AddRow(N.MakeSlider(c, L["Y offset"], -40, 40, 1,
            function() return o.y end, function(v) N:Set(pth("y"), N.Round(v)) end))
    end
    p:AddCard(c)

    if meta.cast then
        local cc = N.MakeCard(p, L["Colors"])
        cc:AddRow(N.MakeColorPicker(cc, L["Cast color"],
            function() return o.color end, function(v) N:Set(pth("color"), v) end))
        cc:AddRow(N.MakeColorPicker(cc, L["Channel color"],
            function() return o.channelColor end, function(v) N:Set(pth("channelColor"), v) end))
        cc:AddRow(N.MakeColorPicker(cc, L["Empower color"],
            function() return o.empowerColor end, function(v) N:Set(pth("empowerColor"), v) end))
        cc:AddRow(N.MakeCheckbox(cc, L["Class color"],
            function() return o.classColor end, function(v) N:Set(pth("classColor"), v) end))
        cc:AddRow(N.MakeCheckbox(cc, L["Show interrupted casts"],
            function() return o.showInterrupt ~= false end, function(v) N:Set(pth("showInterrupt"), v) end))
        cc:AddRow(N.MakeColorPicker(cc, L["Interrupted color"],
            function() return o.interruptColor end, function(v) N:Set(pth("interruptColor"), v) end))
        cc:AddRow(N.MakeCheckbox(cc, L["Mark non-interruptible casts"],
            function() return o.markUninterruptible end, function(v) N:Set(pth("markUninterruptible"), v) end))
        cc:AddRow(N.MakeColorPicker(cc, L["Non-interruptible color"],
            function() return o.uninterruptColor end, function(v) N:Set(pth("uninterruptColor"), v) end))
        p:AddCard(cc)

        local tc = N.MakeCard(p, L["Text"])
        tc:AddRow(N.MakeCheckbox(tc, L["Show spell name"],
            function() return o.showName ~= false end, function(v) N:Set(pth("showName"), v) end))
        tc:AddRow(N.MakeCheckbox(tc, L["Show spell target"],
            function() return o.showTarget end, function(v) N:Set(pth("showTarget"), v) end))
        tc:AddRow(N.MakeCheckbox(tc, L["Show timer"],
            function() return o.showTime ~= false end, function(v) N:Set(pth("showTime"), v) end))
        tc:AddRow(N.MakeDropdown(tc, L["Time format"], {
            { value = "remaining", text = L["Remaining"] },
            { value = "both", text = L["Remaining / total"] },
        }, function() return o.timeFormat or "remaining" end, function(v) N:Set(pth("timeFormat"), v) end))
        tc:AddRow(N.MakeSlider(tc, L["Text size"], 6, 16, 1,
            function() return o.textSize end, function(v) N:Set(pth("textSize"), N.Round(v)) end))
        p:AddCard(tc)

    end

    if meta.private then
        local cd = N.MakeCard(p, L["Countdown"])
        cd:AddRow(N.MakeCheckbox(cd, L["Show cooldown spiral"],
            function() return o.showCountdownFrame end, function(v) N:Set(pth("showCountdownFrame"), v) end))
        cd:AddRow(N.MakeCheckbox(cd, L["Show countdown numbers"],
            function() return o.showCountdownNumbers end, function(v) N:Set(pth("showCountdownNumbers"), v) end))
        p:AddCard(cd)
    end

    if meta.missing then
        -- Who gets the icons, and an own placement for the player's own frame.
        local oc = N.MakeCard(p, L["My frame"])
        oc:AddRow(N.MakeDropdown(oc, L["Show for"], {
            { value = "all", text = L["All frames"] },
            { value = "self", text = L["Only my frame"] },
            { value = "others", text = L["Only other players"] },
        }, function() return o.showFor or "all" end, function(v) N:Set(pth("showFor"), v) end))
        oc:AddRow(N.MakeCheckbox(oc, L["Own placement on my frame"],
            function() return o.own and o.own.enabled == true end,
            function(v) N:Set(pth("own.enabled"), v) end))
        local ownPos = {}
        for _, key in ipairs(N.UnitFrame.TEXT_POSITIONS) do
            ownPos[#ownPos + 1] = { value = key, text = L[TEXT_POSITION_LABELS[key]] }
        end
        oc:AddRow(N.MakeDropdown(oc, L["Position"], ownPos,
            function() return o.own and o.own.position or "topleft" end,
            function(v) N:Set(pth("own.position"), v) end))
        oc:AddRow(N.MakeDropdown(oc, L["Growth direction"], {
            { value = "RIGHT", text = L["Right"] },
            { value = "LEFT", text = L["Left"] },
            { value = "UP", text = L["Up"] },
            { value = "DOWN", text = L["Down"] },
        }, function() return o.own and o.own.growth or "RIGHT" end, function(v) N:Set(pth("own.growth"), v) end))
        oc:AddRow(N.MakeSlider(oc, L["Icon size"], 8, 32, 1,
            function() return o.own and o.own.size or 16 end, function(v) N:Set(pth("own.size"), N.Round(v)) end))
        oc:AddRow(N.MakeSlider(oc, L["X offset"], -60, 60, 1,
            function() return o.own and o.own.x or 0 end, function(v) N:Set(pth("own.x"), N.Round(v)) end))
        oc:AddRow(N.MakeSlider(oc, L["Y offset"], -60, 60, 1,
            function() return o.own and o.own.y or 0 end, function(v) N:Set(pth("own.y"), N.Round(v)) end))
        p:AddCard(oc)

        local bc = N.MakeCard(p, L["Buffs to check"])
        for _, buff in ipairs(N.Indicators.missingBuffs) do
            local cb = N.MakeCheckbox(bc, (buff.key ~= "blessing" and N.Classic.SpellName(buff.icon)) or L[buff.label] or buff.label,
                function() return not (o.buffs and o.buffs[buff.key] == false) end,
                function(v) N:Set(pth("buffs." .. buff.key), v) end)
            local pic = cb:CreateTexture(nil, "ARTWORK")
            pic:SetSize(20, 20)
            pic:SetPoint("RIGHT", cb, "RIGHT", 0, 0)
            pic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            pic:SetTexture((C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(buff.icon or buff.ids[1])) or 134400)
            cb._rowHeight = 24
            bc:AddRow(cb)
            if buff.key == "blessing" then
                -- the single blessings: "Blessings" is missing while none of the enabled ones is on them
                for _, sub in ipairs(N.Classic.BLESSINGS) do
                    local sc = N.MakeCheckbox(bc, "      " .. (N.Classic.SpellName(sub.icon) or sub.label),
                        function() return not (o.buffs and o.buffs[sub.key] == false) end,
                        function(v) N:Set(pth("buffs." .. sub.key), v) end)
                    local sp = sc:CreateTexture(nil, "ARTWORK")
                    sp:SetSize(18, 18)
                    sp:SetPoint("RIGHT", sc, "RIGHT", 0, 0)
                    sp:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                    sp:SetTexture(((_G.C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(sub.icon))
                        or (N.Compat and N.Compat.Spell and N.Compat.Spell.GetSpellTexture and N.Compat.Spell.GetSpellTexture(sub.icon)))
                        or 134400)
                    sc._rowHeight = 22
                    bc:AddRow(sc)
                end
            end
        end
        p:AddCard(bc)
    end

    -- Power bar by class: Forever has no roles, so one switch per class.
    if meta.bar then
        local pc = N.MakeCard(p, L["Power bar by class"])
        local items = {}
        for _, e in ipairs(N.CLASS_ROLES) do
            local class = e[1]
            items[#items + 1] = {
                label = (_G.LOCALIZED_CLASS_NAMES_MALE and _G.LOCALIZED_CLASS_NAMES_MALE[class]) or class,
                get = function() local f = o.filter and o.filter[class]; return not (f and f.ALL == false) end,
                set = function(v) N:Set(pth("filter." .. class .. ".ALL"), v and true or false) end,
            }
        end
        CheckGrid(pc, items, 3)
        p:AddCard(pc)
    end
    if meta.bar then
        local bc = N.MakeCard(p, L["Bar color"])
        local barDim
        bc:AddRow(N.MakeDropdown(bc, L["Color mode"], {
            { value = "power", text = L["Power color"] },
            { value = "class", text = L["Class color"] },
            { value = "custom", text = L["Custom color"] },
        }, function() return o.barColorMode end,
           function(v) N:Set(pth("barColorMode"), v); if barDim then barDim() end end))
        local resourcePickers = {}
        local allColor = N.MakeColorPicker(bc, L["Color for all resources"],
            function() return o.barColor end,
            function(v)
                N:Set(pth("barColor"), v)
                for _, w in ipairs(resourcePickers) do w.Refresh() end
            end)
        bc:AddRow(allColor)
        p:AddCard(bc)

        local rc = N.MakeCard(p, L["Colors by resource"])
        for _, tok in ipairs({ "MANA", "RAGE", "ENERGY", "FOCUS" }) do
            local w = N.MakeColorPicker(rc, L["RES_" .. tok],
                function() return (o.barColors and o.barColors[tok]) or o.barColor end,
                function(v) N:Set(pth("barColors." .. tok), v) end)
            resourcePickers[#resourcePickers + 1] = w
            rc:AddRow(w)
        end
        local rn = N.FontString(rc, 11)
        rn:SetPoint("TOPLEFT", rc, "TOPLEFT", N.CARD_PAD, rc._y)
        rn:SetWidth(rc:GetWidth() - 2 * N.CARD_PAD)
        rn:SetJustifyH("LEFT")
        rn:SetTextColor(uc(M.color.textDim))
        rn:SetText(L["RESOURCE_COLORS_NOTE"])
        rn:SetHeight(rn:GetStringHeight() + 4)
        rc:SetHeight(-rc._y + rn:GetHeight() + N.CARD_PAD)
        p:AddCard(rc)
        -- Only used in Custom color.
        barDim = function()
            local a = (o.barColorMode == "custom") and 1 or 0.45
            allColor:SetAlpha(a)
            for _, w in ipairs(resourcePickers) do w:SetAlpha(a) end
        end
        barDim()
    end

    if meta.bar then
        local t = N.MakeCard(p, L["Power Text"])
        t:AddRow(N.MakeCheckbox(t, L["Show text"],
            function() return o.text end, function(v) N:Set(pth("text"), v) end))
        t:AddRow(N.MakeDropdown(t, L["Text format"], {
            { value = "percent", text = L["Percent"] },
            { value = "percentNoSign", text = L["Percent (no %)"] },
            { value = "value", text = L["Value"] },
            { value = "valuePercent", text = L["Value | Percent"] },
            { value = "percentValue", text = L["Percent | Value"] },
            { value = "custom", text = L["Custom"] },
        }, function() return o.textFormat end, function(v) N:Set(pth("textFormat"), v) end))
        t:AddRow(N.MakeTextInput(t, L["CUSTOM_FORMAT_LABEL"],
            function() return o.customFormat end, function(v) N:Set(pth("customFormat"), v) end))
        local posOpts = {}
        for _, key in ipairs(N.UnitFrame.TEXT_POSITIONS) do
            posOpts[#posOpts + 1] = { value = key, text = L[TEXT_POSITION_LABELS[key]] }
        end
        t:AddRow(N.MakeDropdown(t, L["Position"], posOpts,
            function() return o.textPosition end, function(v) N:Set(pth("textPosition"), v) end))
        t:AddRow(N.MakeDropdown(t, L["Color mode"], {
            { value = "power", text = L["Power color"] },
            { value = "class", text = L["Class color"] },
            { value = "custom", text = L["Custom color"] },
        }, function() return o.textColorMode end, function(v) N:Set(pth("textColorMode"), v) end))
        t:AddRow(N.MakeColorPicker(t, L["Color"],
            function() return o.textColor end, function(v) N:Set(pth("textColor"), v) end))
        t:AddRow(N.MakeSlider(t, L["Size"], 6, 20, 1,
            function() return o.textSize end, function(v) N:Set(pth("textSize"), N.Round(v)) end))
        t:AddRow(N.MakeSlider(t, L["X offset"], -40, 40, 1,
            function() return o.textX end, function(v) N:Set(pth("textX"), N.Round(v)) end))
        t:AddRow(N.MakeSlider(t, L["Y offset"], -40, 40, 1,
            function() return o.textY end, function(v) N:Set(pth("textY"), N.Round(v)) end))
        p:AddCard(t)
    end

    if meta.name == "statusIcon" then
        local legend = N.MakeCard(p, L["Icons"])
        AddStatusIconKinds(legend, o, pth)
        p:AddCard(legend)
    elseif meta.status then
        local states = N.MakeCard(p, L["States"])
        for _, s in ipairs(N.Indicators.statusStates) do
            local row = CreateFrame("Frame", nil, states)
            row._rowHeight = 24
            local cb = N.MakeCheckbox(row, L[s.label] or s.label,
                function() return not (o.show and o.show[s.key] == false) end,
                function(v) N:Set(pth("show." .. s.key), v) end)
            cb:SetParent(row)
            cb:ClearAllPoints()
            cb:SetPoint("LEFT", row, "LEFT", 0, 0)
            cb:SetPoint("RIGHT", row, "RIGHT", -40, 0)
            cb:SetHeight(22)
            local sw = CreateFrame("Button", nil, row)
            sw:SetSize(30, 16)
            sw:SetPoint("RIGHT")
            N.SkinRound(sw, M.color.base, M.color.line, true)
            local tex = sw._nucFill
            local function refreshSwatch()
                local col = o.stateColors[s.key]
                tex:SetColorTexture(col[1], col[2], col[3])
            end
            refreshSwatch()
            sw:SetScript("OnEnter", function() N.SetPanelBorder(sw, M.color.accent) end)
            sw:SetScript("OnLeave", function() N.SetPanelBorder(sw, M.color.line) end)
            sw:SetScript("OnClick", function()
                N.ColorPicker:Open({
                    r = o.stateColors[s.key][1], g = o.stateColors[s.key][2], b = o.stateColors[s.key][3],
                    title = L[s.label] or s.label,
                    onChange = function(r, g, b) tex:SetColorTexture(r, g, b) end,
                    onAccept = function(r, g, b)
                        N:Set(pth("stateColors." .. s.key), { r, g, b })
                        refreshSwatch()
                    end,
                    onCancel = refreshSwatch,
                })
            end)
            states:AddRow(row)
        end
        p:AddCard(states)
    end
end

local AURA_TITLES = {
    buffs = "Buffs / Healers", debuffs = "Debuffs", debuffs2 = "Debuffs 2", debuffs3 = "Debuffs 3", debuffs4 = "Debuffs 4",
    dispels = "Dispellable Debuffs", defensives = "Defensive Cooldowns",
    externals = "External Cooldowns", offensives = "Offensive Cooldowns", defext = "Defensives & Externals",
    crowdControls = "Crowd Controls",
}

local function textAnchors()
    local out = {}
    for _, e in ipairs({
        { "TOPLEFT", "Top Left" }, { "TOP", "Top" }, { "TOPRIGHT", "Top Right" },
        { "LEFT", "Left" }, { "CENTER", "Center" }, { "RIGHT", "Right" },
        { "BOTTOMLEFT", "Bottom Left" }, { "BOTTOM", "Bottom" }, { "BOTTOMRIGHT", "Bottom Right" },
    }) do
        out[#out + 1] = { value = e[1], text = L[e[2]] }
    end
    return out
end

local function BuildAuras(p, key, kind)
    local o = N.db[key].auras[kind]
    local base = key .. ".auras." .. kind
    local function pth(f) return base .. "." .. f end

    if N.Preview then p.previewHost = N.Preview.Create(p, kind) end

    local c = N.MakeCard(p, L[AURA_TITLES[kind]])
    c:AddRow(N.MakeCheckbox(c, L["Enabled"],
        function() return o.enabled end, function(v) N:Set(pth("enabled"), v) end))
    c:AddRow(N.MakeSlider(c, L["Max icons"], 1, 8, 1,
        function() return o.max end, function(v) N:Set(pth("max"), N.Round(v)) end))
    c:AddRow(N.MakeSlider(c, L["Icon size"], 8, 48, 1,
        function() return o.size end, function(v) N:Set(pth("size"), N.Round(v)) end))
    c:AddRow(N.MakeSlider(c, L["Spacing"], 0, 200, 1,
        function() return o.spacing end, function(v) N:Set(pth("spacing"), N.Round(v)) end))
    if kind ~= "dispels" then
        c:AddRow(N.MakeSlider(c, L["Icons per row"], 1, 8, 1,
            function() return o.perRow or 8 end, function(v) N:Set(pth("perRow"), N.Round(v)) end))
        c:AddRow(N.MakeSlider(c, L["Row spacing"], 0, 200, 1,
            function() return o.lineSpacing or o.spacing end, function(v) N:Set(pth("lineSpacing"), N.Round(v)) end))
    end
    c:AddRow(N.MakeDropdown(c, L["Anchor"], {
        { value = "BOTTOMLEFT", text = L["Bottom left"] },
        { value = "BOTTOMRIGHT", text = L["Bottom right"] },
        { value = "TOPLEFT", text = L["Top left"] },
        { value = "TOPRIGHT", text = L["Top right"] },
        { value = "LEFT", text = L["Left"] },
        { value = "RIGHT", text = L["Right"] },
        { value = "TOP", text = L["Up"] },
        { value = "BOTTOM", text = L["Down"] },
        { value = "CENTER", text = L["Center"] },
    }, function() return o.point end, function(v) N:Set(pth("point"), v) end))
    c:AddRow(N.MakeDropdown(c, L["Growth direction"], {
        { value = "RIGHT", text = L["Right"] },
        { value = "LEFT", text = L["Left"] },
        { value = "UP", text = L["Up"] },
        { value = "DOWN", text = L["Down"] },
        { value = "CENTER", text = L["Centered"] },
    }, function() return o.growth end, function(v) N:Set(pth("growth"), v) end))
    c:AddRow(N.MakeSlider(c, L["X offset"], -40, 40, 1,
        function() return o.x end, function(v) N:Set(pth("x"), N.Round(v)) end))
    c:AddRow(N.MakeSlider(c, L["Y offset"], -40, 40, 1,
        function() return o.y end, function(v) N:Set(pth("y"), N.Round(v)) end))
    if kind == "buffs" then
        c:AddRow(N.MakeCheckbox(c, L["Only my auras"],
            function() return o.onlyMine end, function(v) N:Set(pth("onlyMine"), v) end))
        local mark = N.MakeCheckbox(c, L["HIGHLIGHT_MINE_CB"],
            function() return o.markMine end, function(v) N:Set(pth("markMine"), v) end)
        N.SetTip(mark, L["Highlight my auras"], L["MARKMINE_TIP"])
        c:AddRow(mark)
        c:AddRow(N.MakeColorPicker(c, L["Highlight Color"],
            function() return o.markColor end, function(v) N:Set(pth("markColor"), v) end))
        c:AddRow(N.MakeSlider(c, L["Thickness"], 1, 4, 1,
            function() return o.markThickness or 1 end, function(v) N:Set(pth("markThickness"), N.Round(v)) end))
    elseif kind == "dispels" then
        c:AddRow(N.MakeCheckbox(c, L["Only what I can dispel"],
            function() return o.dispellableOnly ~= false end, function(v) N:Set(pth("dispellableOnly"), v) end))
        c:AddRow(N.MakeCheckbox(c, L["Show spell icons"],
            function() return o.showIcons end, function(v) N:Set(pth("showIcons"), v) end))
    elseif kind == "debuffs" or kind == "debuffs2" or kind == "debuffs3" or kind == "debuffs4" then
        c:AddRow(N.MakeCheckbox(c, L["Dispel-type border"],
            function() return o.dispelBorder end, function(v) N:Set(pth("dispelBorder"), v) end))
        local by = N.MakeDropdown(c, L["Cast by"], {
            { value = "all", text = L["CAST_ALL"] },
            { value = "npc", text = L["CAST_NPC"] },
            { value = "me", text = L["CAST_ME"] },
            { value = "others", text = L["CAST_OTHERS"] },
        }, function() return o.castBy or (o.onlyNonPlayer ~= false and "npc" or "all") end,
           function(v) N:Set(pth("castBy"), v) end)
        N.SetTip(by, L["Cast by"], L["CAST_NPC_TIP"])
        c:AddRow(by)
        local hideSelf = N.MakeCheckbox(c, L["Hide own debuffs on my frame"],
            function() return o.hideSelf ~= false end, function(v) N:Set(pth("hideSelf"), v) end)
        N.SetTip(hideSelf, L["Hide own debuffs on my frame"], L["HIDESELF_TIP"])
        c:AddRow(hideSelf)
        c:AddRow(N.MakeCheckbox(c, L["Show Bloodlust exhaustion"],
            function() return o.showSated end, function(v) N:Set(pth("showSated"), v) end))
    elseif kind == "crowdControls" then
        c:AddRow(N.MakeCheckbox(c, L["Only what I can dispel"],
            function() return o.dispellableOnly end, function(v) N:Set(pth("dispellableOnly"), v) end))
    end
    if kind == "buffs" or kind == "crowdControls" or kind == "debuffs" or kind == "debuffs2"
        or kind == "debuffs3" or kind == "debuffs4" then
        local long = N.MakeDropdown(c, L["Duration filter"], {
            { value = 0, text = L["DURFILTER_OFF"] },
            { value = -1, text = L["DURFILTER_TIMED"] },
            { value = 300, text = L["DURFILTER_5"] },
            { value = 600, text = L["DURFILTER_10"] },
            { value = 1800, text = L["DURFILTER_30"] },
        }, function() return o.maxDuration or 0 end, function(v) N:Set(pth("maxDuration"), v) end)
        N.SetTip(long, L["Duration filter"], L["DURFILTER_TIP"])
        c:AddRow(long)
    end
    p:AddCard(c)

    if kind == "debuffs" or kind == "debuffs2" or kind == "debuffs3" or kind == "debuffs4" then
        local fc = N.MakeCard(p, L["Filter"])
        fc:AddRow(N.MakeCheckbox(fc, L["Show all debuffs"],
            function() return o.showAll end, function(v) N:Set(pth("showAll"), v) end))
        fc:AddRow(N.MakeDropdown(fc, L["Match"], {
            { value = "any", text = L["Any ticked filter"] },
            { value = "all", text = L["All ticked filters"] },
        }, function() return o.match end, function(v) N:Set(pth("match"), v) end))
        for _, flt in ipairs(N.Auras.DEBUFF_FILTERS) do
            local cb = N.MakeCheckbox(fc, L["DFILTER_" .. flt.key],
                function() return o.filters[flt.key] end,
                function(v) N:Set(pth("filters." .. flt.key), v) end)
            N.SetTip(cb, L["DFILTER_" .. flt.key], L["DFILTER_TIP_" .. flt.key])
            fc:AddRow(cb)
        end
        local note = N.FontString(fc, 11)
        note:SetPoint("TOPLEFT", fc, "TOPLEFT", N.CARD_PAD, fc._y)
        note:SetWidth(fc:GetWidth() - 2 * N.CARD_PAD)
        note:SetJustifyH("LEFT")
        note:SetTextColor(uc(M.color.textDim))
        note:SetText(L["DFILTER_NOTE"])
        note:SetHeight(note:GetStringHeight() + 4)
        fc:SetHeight(-fc._y + note:GetHeight() + N.CARD_PAD)
        p:AddCard(fc)
    end

    if kind == "dispels" then
        local hc = N.MakeCard(p, L["Highlight"])
        hc:AddRow(N.MakeDropdown(hc, L["Highlight type"], {
            { value = "none", text = L["None"] },
            { value = "edge-top", text = L["Gradient - top"] },
            { value = "edge-bottom", text = L["Gradient - bottom"] },
            { value = "fill", text = L["Current health"] },
            { value = "full", text = L["Entire frame"] },
        }, function() return o.highlightType end, function(v) N:Set(pth("highlightType"), v) end))
        hc:AddRow(N.MakeSlider(hc, L["Opacity"], 5, 100, 5,
            function() return o.highlightOpacity end, function(v) N:Set(pth("highlightOpacity"), N.Round(v)) end))
        p:AddCard(hc)

        local bc = N.MakeCard(p, L["Border"])
        bc:AddRow(N.MakeCheckbox(bc, L["Show border"],
            function() return o.frameBorder end, function(v) N:Set(pth("frameBorder"), v) end))
        bc:AddRow(N.MakeSlider(bc, L["Thickness"], 1, 8, 1,
            function() return o.frameBorderThickness end, function(v) N:Set(pth("frameBorderThickness"), N.Round(v)) end))
        p:AddCard(bc)

        local ic = N.MakeCard(p, L["Dispel type icons"])
        ic:AddRow(N.MakeCheckbox(ic, L["Enabled"],
            function() return o.typeIcons end, function(v) N:Set(pth("typeIcons"), v) end))
        ic:AddRow(N.MakeSlider(ic, L["Icon size"], 6, 32, 1,
            function() return o.typeIconSize end, function(v) N:Set(pth("typeIconSize"), N.Round(v)) end))
        ic:AddRow(N.MakeDropdown(ic, L["Anchor"], {
            { value = "BOTTOMLEFT", text = L["Bottom left"] },
            { value = "BOTTOMRIGHT", text = L["Bottom right"] },
            { value = "TOPLEFT", text = L["Top left"] },
            { value = "TOPRIGHT", text = L["Top right"] },
            { value = "CENTER", text = L["Center"] },
        }, function() return o.typeIconPoint end, function(v) N:Set(pth("typeIconPoint"), v) end))
        ic:AddRow(N.MakeDropdown(ic, L["Growth direction"], {
            { value = "RIGHT", text = L["Right"] },
            { value = "LEFT", text = L["Left"] },
            { value = "UP", text = L["Up"] },
            { value = "DOWN", text = L["Down"] },
        }, function() return o.typeIconGrowth end, function(v) N:Set(pth("typeIconGrowth"), v) end))
        ic:AddRow(N.MakeSlider(ic, L["X offset"], -40, 40, 1,
            function() return o.typeIconX end, function(v) N:Set(pth("typeIconX"), N.Round(v)) end))
        ic:AddRow(N.MakeSlider(ic, L["Y offset"], -40, 40, 1,
            function() return o.typeIconY end, function(v) N:Set(pth("typeIconY"), N.Round(v)) end))
        p:AddCard(ic)

        local cc = N.MakeCard(p, L["Dispel type colors"])
        local TYPE_DEFAULT = { Magic = { 0.2, 0.6, 1 }, Curse = { 0.6, 0, 1 }, Disease = { 0.6, 0.4, 0 },
                               Poison = { 0, 0.6, 0 }, Bleed = { 1, 0.2, 0.6 } }
        local rows = {}
        for _, token in ipairs({ "Magic", "Curse", "Disease", "Poison", "Bleed" }) do
            local row = N.MakeColorPicker(cc, L["DTYPE_" .. token],
                function() return (o.typeColors and o.typeColors[token]) or TYPE_DEFAULT[token] end,
                function(v) N:Set(pth("typeColors." .. token), v) end)
            local reset = CreateFrame("Button", nil, row)
            reset:SetSize(56, 18)
            reset:SetPoint("RIGHT", row, "RIGHT", 0, 0)
            N.SkinButton(reset)
            local rfs = N.FontString(reset, 11)
            rfs:SetPoint("CENTER")
            rfs:SetText(L["Reset"])
            reset:SetScript("OnClick", function()
                local d = TYPE_DEFAULT[token]
                N:Set(pth("typeColors." .. token), { d[1], d[2], d[3] })
                row.Refresh()
            end)
            rows[#rows + 1] = row
            cc:AddRow(row)
        end
        local SAFE = { Magic = { 0.00, 0.45, 0.70 }, Curse = { 0.80, 0.47, 0.65 }, Disease = { 0.90, 0.62, 0.00 },
                       Poison = { 0.00, 0.62, 0.45 }, Bleed = { 0.84, 0.37, 0.00 } }
        local function setAll(set)
            for token, c in pairs(set) do N:Set(pth("typeColors." .. token), { c[1], c[2], c[3] }) end
            for _, r in ipairs(rows) do r.Refresh() end
        end
        cc:AddRow(ActionButton(cc, L["Colorblind-friendly colors"], function() setAll(SAFE) end))
        cc:AddRow(ActionButton(cc, L["Default colors"], function() setAll(TYPE_DEFAULT) end))
        p:AddCard(cc)
    end

    if kind == "dispels" then return end
    local tc = N.MakeCard(p, L["Time"])
    tc:AddRow(N.MakeCheckbox(tc, L["Show cooldown animation"],
        function() return o.showCooldown end, function(v) N:Set(pth("showCooldown"), v) end))
    if N.db[key].appearance.cdStyleMode ~= "global" then
        tc:AddRow(N.MakeDropdown(tc, L["Animation style"], {
            { value = "vertical", text = L["Top to bottom"] },
            { value = "spiral", text = L["Spiral"] },
        }, function() return o.cdStyle or "spiral" end, function(v) N:Set(pth("cdStyle"), v) end))
    end
    tc:AddRow(N.MakeCheckbox(tc, L["Show time on icon"],
        function() return o.showTime end, function(v) N:Set(pth("showTime"), v) end))
    tc:AddRow(N.MakeSlider(tc, L["Size"], 6, 24, 1,
        function() return o.timeSize end, function(v) N:Set(pth("timeSize"), N.Round(v)) end))
    tc:AddRow(N.MakeDropdown(tc, L["Anchor point"], textAnchors(),
        function() return o.timePoint or "CENTER" end, function(v) N:Set(pth("timePoint"), v) end))
    tc:AddRow(N.MakeColorPicker(tc, L["Color"],
        function() return o.timeBaseColor or { 1, 1, 1 } end, function(v) N:Set(pth("timeBaseColor"), v) end))
    tc:AddRow(N.MakeSlider(tc, L["X offset"], -30, 30, 1,
        function() return o.timeX end, function(v) N:Set(pth("timeX"), N.Round(v)) end))
    tc:AddRow(N.MakeSlider(tc, L["Y offset"], -30, 30, 1,
        function() return o.timeY end, function(v) N:Set(pth("timeY"), N.Round(v)) end))
    p:AddCard(tc)

    local sc = N.MakeCard(p, L["Stacks"])
    sc:AddRow(N.MakeCheckbox(sc, L["Show stacks"],
        function() return o.showStacks end, function(v) N:Set(pth("showStacks"), v) end))
    sc:AddRow(N.MakeSlider(sc, L["Size"], 6, 24, 1,
        function() return o.stackSize end, function(v) N:Set(pth("stackSize"), N.Round(v)) end))
    sc:AddRow(N.MakeDropdown(sc, L["Anchor point"], textAnchors(),
        function() return o.stackPoint or "BOTTOMRIGHT" end, function(v) N:Set(pth("stackPoint"), v) end))
    sc:AddRow(N.MakeColorPicker(sc, L["Color"],
        function() return o.stackColor or { 1, 1, 1 } end, function(v) N:Set(pth("stackColor"), v) end))
    sc:AddRow(N.MakeSlider(sc, L["X offset"], -30, 30, 1,
        function() return o.stackX end, function(v) N:Set(pth("stackX"), N.Round(v)) end))
    sc:AddRow(N.MakeSlider(sc, L["Y offset"], -30, 30, 1,
        function() return o.stackY end, function(v) N:Set(pth("stackY"), N.Round(v)) end))
    p:AddCard(sc)

    if N.AuraEngine and N.AuraEngine.Supported and N.AuraEngine.Supported() and o.glow then
        local gc = N.MakeCard(p, L["ROWGLOW_title"])
        gc:AddRow(N.MakeDropdown(gc, L["ROWGLOW_mode"], {
            { value = "off", text = L["ROWGLOW_off"] },
            { value = "icon", text = L["ROWGLOW_icon"] },
            { value = "frame", text = L["ROWGLOW_frame"] },
        }, function() return o.glow or "off" end, function(v) N:Set(pth("glow"), v) end))
        gc:AddRow(N.MakeDropdown(gc, L["ROWGLOW_style"], {
            { value = "pixel", text = L["GLOW_pixel"] },
            { value = "halo", text = L["GLOW_halo"] },
            { value = "pulse", text = L["GLOW_pulse"] },
        }, function() return o.glowStyle or "pixel" end, function(v) N:Set(pth("glowStyle"), v) end))
        gc:AddRow(N.MakeColorPicker(gc, L["Color"],
            function() return o.glowColor or { 1, 0.85, 0.2 } end, function(v) N:Set(pth("glowColor"), v) end))
        gc:AddRow(N.MakeSlider(gc, L["Line length"], 2, 30, 1,
            function() return o.glowLength or 6 end, function(v) N:Set(pth("glowLength"), N.Round(v)) end))
        gc:AddRow(N.MakeSlider(gc, L["Thickness"], 1, 8, 1,
            function() return o.glowThickness or 2 end, function(v) N:Set(pth("glowThickness"), N.Round(v)) end))
        gc:AddRow(N.MakeSlider(gc, L["Speed"], 0.05, 1.5, 0.05,
            function() return o.glowSpeed or 0.15 end, function(v) N:Set(pth("glowSpeed"), v) end))
        gc:AddRow(N.MakeSlider(gc, L["Distance"], -6, 12, 1,
            function() return o.glowOffset or 0 end, function(v) N:Set(pth("glowOffset"), N.Round(v)) end))
        p:AddCard(gc)
    end

    if kind == "defensives" or kind == "externals" or kind == "defext" or kind == "offensives" or kind == "buffs" then
        local lc = N.MakeCard(p, L["Spell list"])
        local relayout
        if kind == "buffs" then
            lc:AddRow(N.MakeCheckbox(lc, L["Only the spells below"],
                function() return o.useList end, function(v) N:Set(pth("useList"), v) end))
            lc:AddRow(N.MakeCheckbox(lc, L["Show all classes"],
                function() return o.pickAll end,
                function(v) N:Set(pth("pickAll"), v); if relayout then relayout() end end))
        elseif kind ~= "offensives" then
            lc:AddRow(N.MakeCheckbox(lc, L["Use Blizzard classification when the spell is hidden"],
                function() return o.useFilter end, function(v) N:Set(pth("useFilter"), v) end))
        end
        local note = N.FontString(lc, 11)
        note:SetPoint("TOPLEFT", lc, "TOPLEFT", N.CARD_PAD, lc._y)
        note:SetWidth(lc:GetWidth() - 2 * N.CARD_PAD)
        note:SetJustifyH("LEFT")
        note:SetTextColor(uc(M.color.textDim))
        note:SetText(kind == "offensives" and L["SPELLLIST_NOTE_OFFENSIVE"]
            or kind == "buffs" and L["SPELLLIST_NOTE_BUFFS"] or L["SPELLLIST_NOTE"])
        note:SetHeight(note:GetStringHeight() + 4)
        lc._y = lc._y - note:GetHeight() - 8
        lc:SetHeight(-lc._y + N.CARD_PAD)

        local function parse(str)
            local out = {}
            for tok in (str or ""):gmatch("%d+") do out[#out + 1] = tonumber(tok) end
            return out
        end
        local function baseIDs()
            local pool = N.SpellPool and N.SpellPool[kind]
            return pool or parse(N.Defaults.party.auras[kind].list)
        end
        local items, known = {}, {}
        for _, id in ipairs(baseIDs()) do
            if not known[id] then known[id] = true; items[#items + 1] = id end
        end
        local function addCustoms()
            for _, id in ipairs(parse(o.list)) do
                if not known[id] then known[id] = true; items[#items + 1] = id end
            end
        end
        addCustoms()
        local on = {}
        local function loadOn()
            on = {}
            for _, id in ipairs(parse(o.list)) do on[id] = true end
        end
        loadOn()
        local function save()
            local ids = {}
            for _, id in ipairs(items) do if on[id] then ids[#ids + 1] = id end end
            N:Set(pth("list"), table.concat(ids, ","))
        end

        local CELL, GAP, HEAD = 30, 4, 18
        local grid = CreateFrame("Frame", nil, lc)
        local cells, heads = {}, {}
        local function paint(btn)
            local state = false
            for _, id in ipairs(btn.ids) do if on[id] then state = true end end
            btn.tex:SetDesaturated(not state)
            btn.tex:SetAlpha(state and 1 or 0.35)
            N.SetPanelBorder(btn, state and M.color.accent or M.color.line)
        end
        local function cell(i)
            local btn = cells[i]
            if btn then return btn end
            btn = CreateFrame("Button", nil, grid)
            btn:SetSize(CELL, CELL)
            N.SkinPanel(btn, M.color.base, M.color.line, true)
            btn.tex = btn:CreateTexture(nil, "ARTWORK")
            btn.tex:SetPoint("TOPLEFT", 2, -2)
            btn.tex:SetPoint("BOTTOMRIGHT", -2, 2)
            btn.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            btn:SetScript("OnClick", function(s)
                local any = false
                for _, id in ipairs(s.ids) do if on[id] then any = true end end
                for _, id in ipairs(s.ids) do on[id] = (not any) or nil end
                paint(s)
                save()
            end)
            btn:SetScript("OnEnter", function(s)
                GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
                local ok = pcall(GameTooltip.SetSpellByID, GameTooltip, s.ids[1])
                if not ok then GameTooltip:SetText(tostring(s.ids[1])) end
                GameTooltip:AddLine("ID " .. table.concat(s.ids, ", "), 0.6, 0.6, 0.6)
                GameTooltip:Show()
            end)
            btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
            cells[i] = btn
            return btn
        end
        local function head(i)
            local fs = heads[i]
            if not fs then
                fs = N.FontString(grid, 11)
                heads[i] = fs
            end
            return fs
        end
        local classNames = LOCALIZED_CLASS_NAMES_MALE or {}
        local function layoutGrid()
            local w = lc:GetWidth() - 2 * N.CARD_PAD
            local cols = math.max(1, math.floor((w + GAP) / (CELL + GAP)))
            local byClass, order = {}, {}
            for _, id in ipairs(items) do
                local cls = N.SpellClass and N.SpellClass[id] or "GENERAL"
                local hide = kind == "buffs" and not o.pickAll and cls ~= "GENERAL" and cls ~= select(2, UnitClass("player"))
                -- Forever: a rank this client does not know has no icon - leave it out.
                local known = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)
                if not hide and known and known ~= 134400 then
                local tex = known
                local bucket = byClass[cls]
                if not bucket then
                    bucket = { list = {}, byTex = {} }
                    byClass[cls] = bucket
                    order[#order + 1] = cls
                end
                local g = bucket.byTex[tex]
                if not g then
                    g = { ids = {}, tex = tex }
                    bucket.byTex[tex] = g
                    bucket.list[#bucket.list + 1] = g
                end
                g.ids[#g.ids + 1] = id
                end
            end
            table.sort(order, function(a, b)
                if a == "GENERAL" then return false end
                if b == "GENERAL" then return true end
                return (classNames[a] or a) < (classNames[b] or b)
            end)
            local y, ci, hi = 0, 0, 0
            for _, cls in ipairs(order) do
                hi = hi + 1
                local fs = head(hi)
                fs:ClearAllPoints()
                fs:SetPoint("TOPLEFT", grid, "TOPLEFT", 0, -y)
                local name = (cls == "GENERAL") and L["General"] or (classNames[cls] or cls)
                local cc = RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
                fs:SetText(name)
                if cc then fs:SetTextColor(cc.r, cc.g, cc.b) else fs:SetTextColor(uc(M.color.textDim)) end
                fs:Show()
                y = y + HEAD
                local list = byClass[cls].list
                for i, g in ipairs(list) do
                    ci = ci + 1
                    local btn = cell(ci)
                    btn.ids = g.ids
                    btn.tex:SetTexture(type(g.tex) == "number" and g.tex or 134400)
                    btn:ClearAllPoints()
                    btn:SetPoint("TOPLEFT", grid, "TOPLEFT",
                        ((i - 1) % cols) * (CELL + GAP), -(y + math.floor((i - 1) / cols) * (CELL + GAP)))
                    paint(btn)
                    btn:Show()
                end
                y = y + math.ceil(#list / cols) * (CELL + GAP) + 4
            end
            for i = ci + 1, #cells do cells[i]:Hide() end
            for i = hi + 1, #heads do heads[i]:Hide() end
            local h = math.max(1, y - 4)
            local delta = h - (grid._h or 0)
            grid._h = h
            grid:SetHeight(h)
            if grid._added then
                lc:SetHeight(lc:GetHeight() + delta)
                p:SetHeight(p:GetHeight() + delta)
                if N.OptionsResize then N.OptionsResize(p) end
            end
        end

        local addBox = N.MakeTextInput(lc, L["Add spell ID"], function() return "" end, function(v)
            local id = tonumber(v)
            if not id or id <= 0 then return end
            if not known[id] then known[id] = true; items[#items + 1] = id end
            on[id] = true
            save()
            layoutGrid()
        end)
        lc:AddRow(addBox)
        local function setShown(value)
            for _, id in ipairs(items) do
                local cls = N.SpellClass and N.SpellClass[id] or "GENERAL"
                local hide = kind == "buffs" and not o.pickAll and cls ~= "GENERAL" and cls ~= select(2, UnitClass("player"))
                if not hide then on[id] = value or nil end
            end
            save()
            layoutGrid()
        end
        lc:AddRow(ActionButton(lc, L["Select all"], function() setShown(true) end))
        lc:AddRow(ActionButton(lc, L["Select none"], function() setShown(false) end))
        lc:AddRow(ActionButton(lc, L["Reset to default list"], function()
            N:Set(pth("list"), N.Defaults.party.auras[kind].list)
            items, known = {}, {}
            for _, id in ipairs(baseIDs()) do
                known[id] = true
                items[#items + 1] = id
            end
            loadOn()
            layoutGrid()
        end))

        relayout = layoutGrid
        layoutGrid()
        grid._rowHeight = grid._h
        lc:AddRow(grid)
        grid._added = true
        p:AddCard(lc)
    end
end

local function BuildActions(p)
    if N.Preview and not p.previewHost then p.previewHost = N.Preview.Create(p, "actions") end
    for _, child in ipairs({ p:GetChildren() }) do
        if child ~= p.previewHost then
            child:Hide()
            child:SetParent(nil)
        end
    end
    p._y = -4

    local cfg = N.db.actions
    local function touch()
        N:Fire("NUCLEUS_SETTING_CHANGED", "actions", "actions.list")
    end
    local function rebuild()
        BuildActions(p)
        if scrollChild then scrollChild:SetHeight(math.max(p:GetHeight(), 10) + 8) end
    end

    local c = N.MakeCard(p, L["Actions"])
    c:AddRow(N.MakeCheckbox(c, L["Enabled"],
        function() return cfg.enabled end, function(v) N:Set("actions.enabled", v) end))
    c:AddRow(N.MakeSlider(c, L["Animation speed"], 0.5, 3, 0.1,
        function() return cfg.speed end, function(v) N:Set("actions.speed", v) end))
    local hint = N.FontString(c, 11)
    hint:SetPoint("TOPLEFT", c, "TOPLEFT", N.CARD_PAD, c._y)
    hint:SetWidth(c:GetWidth() - 2 * N.CARD_PAD)
    hint:SetJustifyH("LEFT")
    hint:SetTextColor(uc(M.color.textDim))
    hint:SetText(L["ACTIONS_HINT"] .. "\n\n|cffffaa33" .. L["ACTIONS_SECRET_WARN"] .. "|r")
    hint:SetHeight(hint:GetStringHeight() + 4)
    c:SetHeight(-c._y + hint:GetHeight() + N.CARD_PAD)
    p:AddCard(c)

    local list = N.MakeCard(p, L["Spells"])
    local animOpts = {
        { value = "sweep", text = L["Sweep up"] },
        { value = "wipe",  text = L["Wipe across"] },
        { value = "rise",  text = L["Rising icon"] },
    }
    for i, entry in ipairs(cfg.list) do
        local row = CreateFrame("Frame", nil, list)
        row._rowHeight = 42

        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(22, 22)
        icon:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -2)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local tex = entry.spell and C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(entry.spell)
        icon:SetTexture(tex or 134400)

        local idBox = N.MakeTextInput(row, nil,
            function() return entry.spell and tostring(entry.spell) or "" end,
            function(v)
                local n = tonumber(v)
                if n and n ~= entry.spell then
                    entry.spell = n
                    touch()
                    rebuild()
                end
            end)
        idBox:SetParent(row)
        idBox:ClearAllPoints()
        idBox:SetPoint("LEFT", icon, "RIGHT", 6, 0)
        idBox:SetSize(84, 24)

        local anim = N.MakeDropdown(row, nil, animOpts,
            function() return entry.anim end,
            function(v) entry.anim = v; touch() end)
        anim:SetParent(row)
        anim:ClearAllPoints()
        anim:SetPoint("LEFT", idBox, "RIGHT", 6, 0)
        anim:SetSize(130, 24)

        local sw = CreateFrame("Button", nil, row)
        sw:SetSize(34, 20)
        sw:SetPoint("LEFT", anim, "RIGHT", 6, 0)
        N.SkinRound(sw, M.color.base, M.color.line, true)
        local fill = sw._nucFill
        local col = entry.color or { 1, 1, 1 }
        fill:SetColorTexture(col[1], col[2], col[3])
        sw:SetScript("OnEnter", function() N.SetPanelBorder(sw, M.color.accent) end)
        sw:SetScript("OnLeave", function() N.SetPanelBorder(sw, M.color.line) end)
        sw:SetScript("OnClick", function()
            local cc = entry.color or { 1, 1, 1 }
            N.ColorPicker:Open({
                r = cc[1], g = cc[2], b = cc[3], title = L["Color"],
                onChange = function(r, g, b) fill:SetColorTexture(r, g, b) end,
                onAccept = function(r, g, b)
                    entry.color = { r, g, b }
                    fill:SetColorTexture(r, g, b)
                    touch()
                end,
                onCancel = function()
                    local o = entry.color or { 1, 1, 1 }
                    fill:SetColorTexture(o[1], o[2], o[3])
                end,
            })
        end)

        local test = CreateFrame("Button", nil, row)
        test:SetSize(46, 22)
        test:SetPoint("LEFT", sw, "RIGHT", 6, 0)
        N.SkinButton(test)
        local tfs = N.FontString(test, 11)
        tfs:SetPoint("CENTER")
        tfs:SetText(L["Test"])
        test:SetScript("OnClick", function() N.Actions.Test(entry) end)

        local del = CreateFrame("Button", nil, row)
        del:SetSize(24, 22)
        del:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, -2)
        N.SkinRound(del, M.color.base, M.color.line, true)
        local tint = N.MakeCross(del, 9, 2)
        tint(uc(M.color.textDim))
        del:SetScript("OnEnter", function()
            del._nucFill:SetColorTexture(0.80, 0.22, 0.22, 1)
            tint(1, 1, 1, 1)
        end)
        del:SetScript("OnLeave", function()
            del._nucFill:SetColorTexture(uc(M.color.base))
            tint(uc(M.color.textDim))
        end)
        del:SetScript("OnClick", function()
            table.remove(cfg.list, i)
            touch()
            rebuild()
        end)

        local nameFS = N.FontString(row, 11)
        nameFS:SetPoint("TOPLEFT", row, "TOPLEFT", 28, -28)
        nameFS:SetPoint("RIGHT", row, "RIGHT", 0, 0)
        nameFS:SetJustifyH("LEFT")
        nameFS:SetWordWrap(false)
        local sname = entry.spell and C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(entry.spell)
        nameFS:SetTextColor(uc(sname and M.color.textDim or { 0.85, 0.45, 0.45, 1 }))
        nameFS:SetText(sname or L["Unknown spell"])

        list:AddRow(row)
    end
    list:AddRow(ActionButton(list, "+  " .. L["Add action"], function()
        table.insert(cfg.list, { spell = 6262, anim = "sweep", color = { 1, 1, 1 } })
        touch()
        rebuild()
    end))
    p:AddCard(list)
end

local function BuildAuraSounds(p)
    for _, child in ipairs({ p:GetChildren() }) do
        child:Hide()
        child:SetParent(nil)
    end
    p._y = -4

    local cfg = N.db.auraSounds
    local function touch()
        N:Fire("NUCLEUS_SETTING_CHANGED", "auraSounds", "auraSounds.list")
    end
    local function rebuild()
        BuildAuraSounds(p)
        if scrollChild then scrollChild:SetHeight(math.max(p:GetHeight(), 10) + 8) end
    end

    local c = N.MakeCard(p, L["Aura sounds"])
    c:AddRow(N.MakeCheckbox(c, L["Enabled"],
        function() return cfg.enabled end,
        function(v) N:Set("auraSounds.enabled", v) end))
    local hint = N.FontString(c, 11)
    hint:SetPoint("TOPLEFT", c, "TOPLEFT", N.CARD_PAD, c._y)
    hint:SetWidth(c:GetWidth() - 2 * N.CARD_PAD)
    hint:SetJustifyH("LEFT")
    hint:SetTextColor(uc(M.color.textDim))
    local hintText = L["AURASOUND_HINT"]
    if not (N.AuraSounds and N.AuraSounds.Available()) then
        hintText = hintText .. "\n\n|cffffaa33" .. L["AURASOUND_UNAVAILABLE"] .. "|r"
    end
    hint:SetText(hintText)
    hint:SetHeight(hint:GetStringHeight() + 4)
    c:SetHeight(-c._y + hint:GetHeight() + N.CARD_PAD)
    p:AddCard(c)

    local function soundOptions()
        local out = { { value = "none", text = L["None"] } }
        for _, b in ipairs(N.AuraSounds.BUILTIN) do out[#out + 1] = { value = b.key, text = L[b.name] } end
        for _, s in ipairs(cfg.custom) do
            if N.AuraSounds.CustomPath(s.file) then
                out[#out + 1] = { value = "file:" .. s.file, text = (s.name and s.name ~= "") and s.name or s.file }
            end
        end
        for _, o in ipairs(M.SharedList("sound")) do
            if o.text ~= "None" then out[#out + 1] = { value = o.value, text = o.text } end
        end
        return out
    end
    local function soundText(v)
        for _, o in ipairs(soundOptions()) do
            if o.value == v then return o.text end
        end
        if type(v) == "string" and v:sub(1, 5) == "file:" then return v:sub(6) end
        return M.SharedName(v) or L["None"]
    end
    local triggerOpts = {
        { value = "added", text = L["Aura added"] },
        { value = "removed", text = L["Aura removed"] },
        { value = "stacks", text = L["Stacks increased"] },
    }
    local whoOpts = {
        { value = "all", text = L["Everyone in the group"] },
        { value = "me", text = L["Only me"] },
    }

    cfg.custom = cfg.custom or {}
    local own = N.MakeCard(p, L["Your own sounds"])
    local ownHead
    if #cfg.custom > 0 then
        ownHead = CreateFrame("Frame", nil, own)
        ownHead._rowHeight = 18
        local h1 = N.FontString(ownHead, 11)
        h1:SetPoint("TOPLEFT", ownHead, "TOPLEFT", 0, 0)
        h1:SetTextColor(uc(M.color.textDim))
        h1:SetText(L["Name"])
        local h2 = N.FontString(ownHead, 11)
        h2:SetPoint("TOPLEFT", ownHead, "TOPLEFT", 126, 0)
        h2:SetTextColor(uc(M.color.textDim))
        h2:SetText(L["File name or path"])
        own:AddRow(ownHead)
    end
    for i, s in ipairs(cfg.custom) do
        local row = CreateFrame("Frame", nil, own)
        row._rowHeight = 30

        local nameBox = N.MakeTextInput(row, nil,
            function() return s.name or "" end,
            function(v) s.name = strtrim(v or ""); touch() end)
        nameBox:SetParent(row)
        nameBox:ClearAllPoints()
        nameBox:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -2)
        nameBox:SetSize(120, 24)

        local fileBox = N.MakeTextInput(row, nil,
            function() return s.file or "" end,
            function(v) s.file = strtrim(v or ""); touch() end)
        fileBox:SetParent(row)
        fileBox:ClearAllPoints()
        fileBox:SetPoint("LEFT", nameBox, "RIGHT", 6, 0)
        fileBox:SetSize(200, 24)

        local test = CreateFrame("Button", nil, row)
        test:SetSize(46, 22)
        test:SetPoint("LEFT", fileBox, "RIGHT", 6, 0)
        N.SkinButton(test)
        local tfs = N.FontString(test, 11)
        tfs:SetPoint("CENTER")
        tfs:SetText(L["Test"])
        test:SetScript("OnClick", function()
            -- The box only saves when it loses focus, so read what is typed right now.
            local typed = fileBox.edit and strtrim(fileBox.edit:GetText() or "") or s.file
            if typed ~= s.file then
                s.file = typed
                touch()
            end
            N.AuraSounds.Test({ sound = "file:" .. (typed or "") })
        end)

        local del = CreateFrame("Button", nil, row)
        del:SetSize(24, 22)
        del:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, -2)
        N.SkinRound(del, M.color.base, M.color.line, true)
        local tint = N.MakeCross(del, 9, 2)
        tint(uc(M.color.textDim))
        del:SetScript("OnEnter", function()
            del._nucFill:SetColorTexture(0.80, 0.22, 0.22, 1)
            tint(1, 1, 1, 1)
        end)
        del:SetScript("OnLeave", function()
            del._nucFill:SetColorTexture(uc(M.color.base))
            tint(uc(M.color.textDim))
        end)
        del:SetScript("OnClick", function()
            table.remove(cfg.custom, i)
            touch()
            rebuild()
        end)

        own:AddRow(row)
    end
    own:AddRow(ActionButton(own, "+  " .. L["Add sound"], function()
        table.insert(cfg.custom, { name = "", file = "" })
        touch()
        rebuild()
    end))
    local ownHint = N.FontString(own, 11)
    ownHint:SetPoint("TOPLEFT", own, "TOPLEFT", N.CARD_PAD, own._y)
    ownHint:SetWidth(own:GetWidth() - 2 * N.CARD_PAD)
    ownHint:SetJustifyH("LEFT")
    ownHint:SetTextColor(uc(M.color.textDim))
    ownHint:SetText(L["AURASOUND_OWN_HINT"])
    ownHint:SetHeight(ownHint:GetStringHeight() + 4)
    own:SetHeight(-own._y + ownHint:GetHeight() + N.CARD_PAD)
    p:AddCard(own)

    local function spellOptions()
        local byName, order, seenID = {}, {}, {}
        local playerClass = select(2, UnitClass("player"))
        local function add(id)
            if seenID[id] then return end
            local cls = N.SpellClass and N.SpellClass[id]
            if cls and cls ~= playerClass then return end
            local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
            local tex = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)
            if not name or not tex or tex == 134400 then return end
            seenID[id] = true
            local e = byName[name]
            if not e then
                e = { name = name, icon = tex, ids = {} }
                byName[name] = e
                order[#order + 1] = e
            end
            e.ids[#e.ids + 1] = id
        end
        for _, id in ipairs(N.CustomIndicators.Suggestions("buff")) do add(id) end
        local out = {}
        for _, e in ipairs(order) do
            -- Use the highest rank you know, otherwise the highest listed.
            local best, bestKnown
            for _, id in ipairs(e.ids) do
                if not best or id > best then best = id end
                if IsPlayerSpell and IsPlayerSpell(id) and (not bestKnown or id > bestKnown) then bestKnown = id end
            end
            out[#out + 1] = { value = tostring(bestKnown or best), text = e.name, icon = e.icon }
        end
        table.sort(out, function(x, y) return x.text < y.text end)
        return out
    end
    local function spellText(v)
        local id = tonumber(v)
        local name = id and C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
        local tex = id and C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)
        return name or L["Unknown spell"], tex
    end

    local list = N.MakeCard(p, L["Spells"])
    if #cfg.list > 0 then
        local head = CreateFrame("Frame", nil, list)
        head._rowHeight = 18
        local h1 = N.FontString(head, 11)
        h1:SetPoint("TOPLEFT", head, "TOPLEFT", 0, 0)
        h1:SetTextColor(uc(M.color.textDim))
        h1:SetText(L["Spell"])
        local h2 = N.FontString(head, 11)
        h2:SetPoint("TOPLEFT", head, "TOPLEFT", 234, 0)
        h2:SetTextColor(uc(M.color.textDim))
        h2:SetText(L["Spell ID"])
        list:AddRow(head)
    end
    for i, entry in ipairs(cfg.list) do
        local row = CreateFrame("Frame", nil, list)
        row._rowHeight = 92

        local spellPicker = N.MakeIconPicker(row, spellOptions,
            function() return entry.spell and tostring(entry.spell) or nil end,
            function(v)
                entry.spell = tonumber(v)
                touch()
                rebuild()
            end,
            spellText)
        spellPicker:SetParent(row)
        spellPicker:ClearAllPoints()
        spellPicker:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -2)
        spellPicker:SetSize(228, 24)

        local idBox = N.MakeTextInput(row, nil,
            function() return entry.spell and tostring(entry.spell) or "" end,
            function(v)
                local n = tonumber(v)
                if n and n > 0 and n ~= entry.spell then
                    entry.spell = math.floor(n)
                    touch()
                    rebuild()
                end
            end)
        idBox:SetParent(row)
        idBox:ClearAllPoints()
        idBox:SetPoint("LEFT", spellPicker, "RIGHT", 6, 0)
        idBox:SetSize(84, 24)

        local picker = N.MakeIconPicker(row, soundOptions,
            function() return entry.sound or "none" end,
            function(v) entry.sound = v; touch() end,
            soundText, true)
        picker:SetParent(row)
        picker:ClearAllPoints()
        picker:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -32)
        picker:SetSize(228, 24)

        local test = CreateFrame("Button", nil, row)
        test:SetSize(46, 22)
        test:SetPoint("LEFT", picker, "RIGHT", 6, 0)
        N.SkinButton(test)
        local tfs = N.FontString(test, 11)
        tfs:SetPoint("CENTER")
        tfs:SetText(L["Test"])
        test:SetScript("OnClick", function() N.AuraSounds.Test(entry) end)

        local del = CreateFrame("Button", nil, row)
        del:SetSize(24, 22)
        del:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, -2)
        N.SkinRound(del, M.color.base, M.color.line, true)
        local tint = N.MakeCross(del, 9, 2)
        tint(uc(M.color.textDim))
        del:SetScript("OnEnter", function()
            del._nucFill:SetColorTexture(0.80, 0.22, 0.22, 1)
            tint(1, 1, 1, 1)
        end)
        del:SetScript("OnLeave", function()
            del._nucFill:SetColorTexture(uc(M.color.base))
            tint(uc(M.color.textDim))
        end)
        del:SetScript("OnClick", function()
            table.remove(cfg.list, i)
            touch()
            rebuild()
        end)

        local trigger = N.MakeDropdown(row, nil, triggerOpts,
            function() return entry.trigger or "added" end,
            function(v) entry.trigger = v; touch() end)
        trigger:SetParent(row)
        trigger:ClearAllPoints()
        trigger:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -62)
        trigger:SetSize(150, 24)

        local who = N.MakeDropdown(row, nil, whoOpts,
            function() return entry.who or "all" end,
            function(v) entry.who = v; touch() end)
        who:SetParent(row)
        who:ClearAllPoints()
        who:SetPoint("LEFT", trigger, "RIGHT", 6, 0)
        who:SetSize(170, 24)

        list:AddRow(row)
    end
    list:AddRow(ActionButton(list, "+  " .. L["Add aura sound"], function()
        table.insert(cfg.list, { sound = "game:raidwarning", trigger = "added", who = "all" })
        touch()
        rebuild()
    end))
    p:AddCard(list)
end

local function BuildToolsPosition(p)
    local pos = N.MakeCard(p, p._inToolGroup and L["Move tools"] or L["Position"])
    local mv = CreateFrame("Button", nil, pos)
    mv._rowHeight = 28
    N.SkinButton(mv)
    local mvText = N.FontString(mv, 12)
    mvText:SetPoint("CENTER")
    local function mvPaint()
        local on = N.Tools and N.Tools.moving
        mvText:SetText(on and L["Lock tools"] or L["Move tools"])
        mv:SetActiveState(on and true or false)
    end
    mv:SetScript("OnClick", function()
        N.Tools.SetMoving(not N.Tools.moving)
        mvPaint()
    end)
    mvPaint()
    pos:AddRow(mv)
    local hint = N.FontString(pos, 11)
    hint:SetPoint("TOPLEFT", pos, "TOPLEFT", N.CARD_PAD, pos._y)
    hint:SetWidth(pos:GetWidth() - 2 * N.CARD_PAD)
    hint:SetJustifyH("LEFT")
    hint:SetTextColor(uc(M.color.textDim))
    hint:SetText(L["TOOLS_HINT"])
    hint:SetHeight(hint:GetStringHeight() + 4)
    pos:SetHeight(-pos._y + hint:GetHeight() + N.CARD_PAD)
    p:AddCard(pos)
end

local function BuildTools(p, kind)
    local o = N.db.tools[kind]
    local function pth(f) return "tools." .. kind .. "." .. f end
    local titles = { readyPull = "Ready & Pull", battleRes = "Battle Res", marks = "Marks", deathReport = "Death Report", buffTracker = "Buff Tracker", buffReminder = "Buff Reminder" }

    local c = N.MakeCard(p, p._inToolGroup and L["Settings"] or L[titles[kind]])
    c:AddRow(N.MakeCheckbox(c, L["Enabled"],
        function() return o.enabled end, function(v) N:Set(pth("enabled"), v) end))
    if kind ~= "deathReport" then
        local fade = N.MakeCheckbox(c, L["Show only on mouseover"],
            function() return o.fadeOut end, function(v) N:Set(pth("fadeOut"), v and true or false) end)
        N.SetTip(fade, L["Show only on mouseover"], L["TOOLFADE_TIP"])
        c:AddRow(fade)
    end

    local function addHint()
        local hint = N.FontString(c, 11)
        hint:SetPoint("TOPLEFT", c, "TOPLEFT", N.CARD_PAD, c._y)
        hint:SetWidth(c:GetWidth() - 2 * N.CARD_PAD)
        hint:SetJustifyH("LEFT")
        hint:SetTextColor(uc(M.color.textDim))
        hint:SetText(L["TOOLS_HINT"])
        hint:SetHeight(hint:GetStringHeight() + 4)
        c:SetHeight(-c._y + hint:GetHeight() + N.CARD_PAD)
    end

    local function addLook()
        local lc = N.MakeCard(p, L["Appearance"])
        lc:AddRow(N.MakeCheckbox(lc, L["Show background"],
            function() return o.backdrop end, function(v) N:Set(pth("backdrop"), v and true or false) end))
        lc:AddRow(N.MakeColorPicker(lc, L["Background color"],
            function() return o.background end, function(v) N:Set(pth("background"), v) end))
        lc:AddRow(N.MakeSlider(lc, L["Border width"], 0, 8, 1,
            function() return o.border end, function(v) N:Set(pth("border"), N.Round(v)) end))
        lc:AddRow(N.MakeColorPicker(lc, L["Border color"],
            function() return o.borderColor end, function(v) N:Set(pth("borderColor"), v) end))
        lc:AddRow(N.MakeSlider(lc, L["Opacity"], 0.1, 1, 0.05,
            function() return o.alpha end, function(v) N:Set(pth("alpha"), v) end))
        lc:AddRow(N.MakeDropdown(lc, L["Strata"], {
            { value = "BACKGROUND", text = "BACKGROUND" }, { value = "LOW", text = "LOW" },
            { value = "MEDIUM", text = "MEDIUM" }, { value = "HIGH", text = "HIGH" },
            { value = "DIALOG", text = "DIALOG" },
        }, function() return o.strata end, function(v) N:Set(pth("strata"), v) end))
        p:AddCard(lc)
    end

    local orient = {
        { value = "horizontal", text = L["Horizontal"] },
        { value = "vertical", text = L["Vertical"] },
    }
    if kind == "readyPull" then
        c:AddRow(N.MakeCheckbox(c, L["Show Ready button"],
            function() return o.showReady end, function(v) N:Set(pth("showReady"), v) end))
        c:AddRow(N.MakeCheckbox(c, L["Show Pull button"],
            function() return o.showPull end, function(v) N:Set(pth("showPull"), v) end))
        c:AddRow(N.MakeCheckbox(c, L["Only for leader / assistants"],
            function() return o.onlyLeader end, function(v) N:Set(pth("onlyLeader"), v) end))
        c:AddRow(N.MakeDropdown(c, L["Orientation"], orient,
            function() return o.orientation end, function(v) N:Set(pth("orientation"), v) end))
        c:AddRow(N.MakeSlider(c, L["Button width"], 40, 140, 1,
            function() return o.width end, function(v) N:Set(pth("width"), N.Round(v)) end))
        c:AddRow(N.MakeSlider(c, L["Button height"], 16, 40, 1,
            function() return o.height end, function(v) N:Set(pth("height"), N.Round(v)) end))
        c:AddRow(N.MakeSlider(c, L["Spacing"], 0, 20, 1,
            function() return o.gap end, function(v) N:Set(pth("gap"), N.Round(v)) end))
        addHint()
        p:AddCard(c)

        local pc = N.MakeCard(p, L["Pull Timer"])
        pc:AddRow(N.MakeSlider(pc, L["Pull time (seconds)"], 3, 30, 1,
            function() return o.pullTime end, function(v) N:Set(pth("pullTime"), N.Round(v)) end))
        pc:AddRow(N.MakeDropdown(pc, L["Pull method"], {
            { value = "default", text = L["Blizzard countdown"] },
            { value = "dbm", text = "DBM" },
            { value = "bw", text = "BigWigs" },
            { value = "mrt", text = "MRT" },
        }, function() return o.pullMethod end, function(v) N:Set(pth("pullMethod"), v) end))
        pc:AddRow(N.MakeDropdown(pc, L["Timer value"], {
            { value = "remaining", text = L["Remaining"] },
            { value = "elapsed", text = L["Elapsed"] },
            { value = "elapsedTotal", text = L["Elapsed / total"] },
            { value = "remainingTotal", text = L["Remaining / total"] },
        }, function() return o.pullTimerMode or "remaining" end, function(v) N:Set(pth("pullTimerMode"), v) end))
        pc:AddRow(N.MakeDropdown(pc, L["On completion"], {
            { value = "none", text = L["None"] },
            { value = "go", text = L["Go!"] },
            { value = "zero", text = L["Show zero"] },
        }, function() return o.pullFinishText or "none" end, function(v) N:Set(pth("pullFinishText"), v) end))
        p:AddCard(pc)
    elseif kind == "battleRes" then
        c:AddRow(N.MakeSlider(c, L["Icon size"], 16, 64, 1,
            function() return o.iconSize end, function(v) N:Set(pth("iconSize"), N.Round(v)) end))
        c:AddRow(N.MakeCheckbox(c, L["Show recharge timer"],
            function() return o.showTimer end, function(v) N:Set(pth("showTimer"), v) end))
        addHint()
        p:AddCard(c)
    elseif kind == "buffTracker" then
        c:AddRow(N.MakeCheckbox(c, L["BT_TRACKALL"],
            function() return o.trackAll end, function(v) N:Set(pth("trackAll"), v) end))
        local tRow = CreateFrame("Frame", nil, c)
        local tText = N.FontString(tRow, 11)
        tText:SetPoint("TOPLEFT", tRow, "TOPLEFT", 0, 0)
        tText:SetWidth(c:GetWidth() - 2 * N.CARD_PAD)
        tText:SetJustifyH("LEFT")
        tText:SetTextColor(uc(M.color.textDim))
        tText:SetText(L["BT_TRACKALL_HINT"])
        tRow._rowHeight = tText:GetStringHeight() + 6
        c:AddRow(tRow)
        c:AddRow(N.MakeDropdown(c, L["When nothing is missing"], {
            { value = "hide", text = L["Hide the tracker"] },
            { value = "text", text = L["Show a text"] },
            { value = "icons", text = L["Show dimmed icons"] },
        }, function() return o.idle or "hide" end, function(v) N:Set(pth("idle"), v) end))
        c:AddRow(N.MakeCheckbox(c, L["Hide in combat"],
            function() return o.hideInCombat ~= false end, function(v) N:Set(pth("hideInCombat"), v) end))
        c:AddRow(N.MakeCheckbox(c, L["Show counts"],
            function() return o.showCount ~= false end, function(v) N:Set(pth("showCount"), v) end))
        c:AddRow(N.MakeDropdown(c, L["Orientation"], orient,
            function() return o.orientation end, function(v) N:Set(pth("orientation"), v) end))
        c:AddRow(N.MakeSlider(c, L["Icon size"], 16, 64, 1,
            function() return o.iconSize end, function(v) N:Set(pth("iconSize"), N.Round(v)) end))
        c:AddRow(N.MakeSlider(c, L["Spacing"], 0, 20, 1,
            function() return o.spacing end, function(v) N:Set(pth("spacing"), N.Round(v)) end))
        local function hintRow(card, text)
            local row = CreateFrame("Frame", nil, card)
            local fs = N.FontString(row, 11)
            fs:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
            fs:SetWidth(card:GetWidth() - 2 * N.CARD_PAD)
            fs:SetJustifyH("LEFT")
            fs:SetTextColor(uc(M.color.textDim))
            fs:SetText(text)
            row._rowHeight = fs:GetStringHeight() + 6
            card:AddRow(row)
            return row
        end

        -- Highlight of the icons: only the settings the chosen style uses are shown.
        local hlReflow, hlAdded
        c:AddRow(N.MakeDropdown(c, L["Highlight"], {
            { value = "none", text = L["None"] },
            { value = "border", text = L["Border"] },
            { value = "pixel", text = L["GLOW_pixel"] },
            { value = "halo", text = L["GLOW_halo"] },
            { value = "pulse", text = L["GLOW_pulse"] },
            { value = "blink", text = L["Blink"] },
        }, function() return o.highlight or "none" end,
           function(v) N:Set(pth("highlight"), v); if hlReflow then hlReflow() end end))
        local HL_USES = {
            color = { border = true, pixel = true, halo = true, pulse = true },
            thick = { border = true, pixel = true, halo = true, pulse = true },
            len = { pixel = true },
            speed = { pixel = true, halo = true, pulse = true },
            dist = { pixel = true, halo = true, pulse = true },
            hlhint = { border = true, pixel = true, halo = true, pulse = true },
        }
        local hlItems, hlY0, hlGap = {}, c._y, nil
        local function hlRow(which, row, added)
            if not added then c:AddRow(row) end
            if not hlGap then hlGap = (hlY0 - c._y) - (row._rowHeight or 0) end
            hlItems[#hlItems + 1] = { row = row, which = which }
        end
        hlRow("color", N.MakeColorPicker(c, L["Color"],
            function() return o.highlightColor end, function(v) N:Set(pth("highlightColor"), v) end))
        hlRow("thick", N.MakeSlider(c, L["Thickness"], 1, 6, 1,
            function() return o.highlightThickness or 1 end, function(v) N:Set(pth("highlightThickness"), N.Round(v)) end))
        hlRow("len", N.MakeSlider(c, L["Line length"], 2, 20, 1,
            function() return o.highlightLength or 4 end, function(v) N:Set(pth("highlightLength"), N.Round(v)) end))
        hlRow("speed", N.MakeSlider(c, L["Speed"], 0.05, 1.5, 0.05,
            function() return o.highlightSpeed or 0.3 end, function(v) N:Set(pth("highlightSpeed"), v) end))
        hlRow("dist", N.MakeSlider(c, L["Distance"], -6, 12, 1,
            function() return o.highlightDistance or 0 end, function(v) N:Set(pth("highlightDistance"), N.Round(v)) end))
        hlRow("hlhint", hintRow(c, L["MB_HIGHLIGHT_HINT"]), true)
        hlRow("always", hintRow(c, L["BUFFTRACKER_HINT"]), true)
        function hlReflow()
            local mode = o.highlight or "none"
            local y = hlY0
            for _, it in ipairs(hlItems) do
                local show = it.which == "always" or (HL_USES[it.which] and HL_USES[it.which][mode]) == true
                it.row:SetShown(show)
                if show then
                    it.row:ClearAllPoints()
                    it.row:SetPoint("TOPLEFT", c, "TOPLEFT", N.CARD_PAD, y)
                    it.row:SetPoint("RIGHT", c, "RIGHT", -N.CARD_PAD, 0)
                    y = y - (it.row._rowHeight or 0) - hlGap
                end
            end
            c._y = y
            c:SetHeight(-y + N.CARD_PAD - hlGap)
            if hlAdded and p.Relayout then p.Relayout() end
        end
        hlReflow()
        p:AddCard(c)
        hlAdded = true

        local mc = N.MakeCard(p, L["Chat message"])
        local explainRow = CreateFrame("Frame", nil, mc)
        local explain = N.FontString(explainRow, 11)
        explain:SetPoint("TOPLEFT", explainRow, "TOPLEFT", 0, 0)
        explain:SetWidth(mc:GetWidth() - 2 * N.CARD_PAD)
        explain:SetJustifyH("LEFT")
        explain:SetTextColor(uc(M.color.textDim))
        explain:SetText(L["BUFFTRACKER_EXPLAIN"])
        explainRow._rowHeight = explain:GetStringHeight() + 8
        mc:AddRow(explainRow)
        mc:AddRow(N.MakeDropdown(mc, L["Messages sent"], {
            { value = "one", text = L["One message for all buffs"] },
            { value = "perBuff", text = L["One message per buff"] },
        }, function() return o.msgMode or "one" end, function(v) N:Set(pth("msgMode"), v) end))
        mc:AddRow(N.MakeSlider(mc, L["Names in the message"], 1, 10, 1,
            function() return o.maxNames or 3 end, function(v) N:Set(pth("maxNames"), N.Round(v)) end))
        mc:AddRow(N.MakeTextInput(mc, L["Message for a few players"],
            function() return o.msgFew or "" end, function(v) N:Set(pth("msgFew"), v or "") end))
        mc:AddRow(N.MakeTextInput(mc, L["Message for many players"],
            function() return o.msgMany or "" end, function(v) N:Set(pth("msgMany"), v or "") end))
        p:AddCard(mc)

        local bc = N.MakeCard(p, L["Buffs to check"])
        for _, buff in ipairs(N.Indicators.missingBuffs) do
            local cb = N.MakeCheckbox(bc, N.Indicators.BuffLabel(buff),
                function() return not (o.buffs and o.buffs[buff.key] == false) end,
                function(v) N:Set(pth("buffs." .. buff.key), v) end)
            local pic = cb:CreateTexture(nil, "ARTWORK")
            pic:SetSize(20, 20)
            pic:SetPoint("RIGHT", cb, "RIGHT", 0, 0)
            pic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            pic:SetTexture(N.Indicators.BuffTexture(buff) or 134400)
            cb._rowHeight = 24
            bc:AddRow(cb)
            if buff.key == "blessing" then
                -- the single blessings: "Blessings" is missing while none of the enabled ones is on them
                for _, sub in ipairs(N.Classic.BLESSINGS) do
                    local sc = N.MakeCheckbox(bc, "      " .. (N.Classic.SpellName(sub.icon) or sub.label),
                        function() return not (o.buffs and o.buffs[sub.key] == false) end,
                        function(v) N:Set(pth("buffs." .. sub.key), v) end)
                    local sp = sc:CreateTexture(nil, "ARTWORK")
                    sp:SetSize(18, 18)
                    sp:SetPoint("RIGHT", sc, "RIGHT", 0, 0)
                    sp:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                    sp:SetTexture(N.Indicators.BuffTexture(sub) or 134400)
                    sc._rowHeight = 22
                    bc:AddRow(sc)
                end
            end
        end
        p:AddCard(bc)
    elseif kind == "buffReminder" then
        c:AddRow(N.MakeDropdown(c, L["BR_WHERE"], {
            { value = "all", text = L["BR_WHERE_all"] },
            { value = "world", text = L["BR_WHERE_world"] },
            { value = "instance", text = L["BR_WHERE_instance"] },
        }, function() return o.where or "all" end, function(v) N:Set(pth("where"), v) end))
        c:AddRow(N.MakeDropdown(c, L["Orientation"], orient,
            function() return o.orientation end, function(v) N:Set(pth("orientation"), v) end))
        c:AddRow(N.MakeSlider(c, L["Icon size"], 16, 64, 1,
            function() return o.iconSize end, function(v) N:Set(pth("iconSize"), N.Round(v)) end))
        c:AddRow(N.MakeSlider(c, L["Spacing"], 0, 20, 1,
            function() return o.spacing end, function(v) N:Set(pth("spacing"), N.Round(v)) end))
        local function hintRow(card, text)
            local row = CreateFrame("Frame", nil, card)
            local fs = N.FontString(row, 11)
            fs:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
            fs:SetWidth(card:GetWidth() - 2 * N.CARD_PAD)
            fs:SetJustifyH("LEFT")
            fs:SetTextColor(uc(M.color.textDim))
            fs:SetText(text)
            row._rowHeight = fs:GetStringHeight() + 6
            card:AddRow(row)
            return row
        end

        -- Highlight of the icons: only the settings the chosen style uses are shown.
        local hlReflow, hlAdded
        c:AddRow(N.MakeDropdown(c, L["Highlight"], {
            { value = "none", text = L["None"] },
            { value = "border", text = L["Border"] },
            { value = "pixel", text = L["GLOW_pixel"] },
            { value = "halo", text = L["GLOW_halo"] },
            { value = "pulse", text = L["GLOW_pulse"] },
            { value = "blink", text = L["Blink"] },
        }, function() return o.highlight or "none" end,
           function(v) N:Set(pth("highlight"), v); if hlReflow then hlReflow() end end))
        local HL_USES = {
            color = { border = true, pixel = true, halo = true, pulse = true },
            thick = { border = true, pixel = true, halo = true, pulse = true },
            len = { pixel = true },
            speed = { pixel = true, halo = true, pulse = true },
            dist = { pixel = true, halo = true, pulse = true },
            hlhint = { border = true, pixel = true, halo = true, pulse = true },
        }
        local hlItems, hlY0, hlGap = {}, c._y, nil
        local function hlAdd(which, row)
            if not row then
                row = which
                which = "always"
            end
            hlItems[#hlItems + 1] = { row = row, which = which }
        end
        local function hlRow(which, row)
            c:AddRow(row)
            if not hlGap then hlGap = (hlY0 - c._y) - (row._rowHeight or 0) end
            hlAdd(which, row)
        end
        hlRow("color", N.MakeColorPicker(c, L["Color"],
            function() return o.highlightColor end, function(v) N:Set(pth("highlightColor"), v) end))
        hlRow("thick", N.MakeSlider(c, L["Thickness"], 1, 6, 1,
            function() return o.highlightThickness or 1 end, function(v) N:Set(pth("highlightThickness"), N.Round(v)) end))
        hlRow("len", N.MakeSlider(c, L["Line length"], 2, 20, 1,
            function() return o.highlightLength or 4 end, function(v) N:Set(pth("highlightLength"), N.Round(v)) end))
        hlRow("speed", N.MakeSlider(c, L["Speed"], 0.05, 1.5, 0.05,
            function() return o.highlightSpeed or 0.3 end, function(v) N:Set(pth("highlightSpeed"), v) end))
        hlRow("dist", N.MakeSlider(c, L["Distance"], -6, 12, 1,
            function() return o.highlightDistance or 0 end, function(v) N:Set(pth("highlightDistance"), N.Round(v)) end))
        local hlHint = hintRow(c, L["MB_HIGHLIGHT_HINT"])
        hlAdd("hlhint", hlHint)
        local mainHint = hintRow(c, L["BR_HINT"])
        hlAdd("always", mainHint)
        function hlReflow()
            local mode = o.highlight or "none"
            local y = hlY0
            for _, it in ipairs(hlItems) do
                local show = it.which == "always" or (HL_USES[it.which] and HL_USES[it.which][mode]) == true
                it.row:SetShown(show)
                if show then
                    it.row:ClearAllPoints()
                    it.row:SetPoint("TOPLEFT", c, "TOPLEFT", N.CARD_PAD, y)
                    it.row:SetPoint("RIGHT", c, "RIGHT", -N.CARD_PAD, 0)
                    y = y - (it.row._rowHeight or 0) - hlGap
                end
            end
            c._y = y
            c:SetHeight(-y + N.CARD_PAD - hlGap)
            if hlAdded and p.Relayout then p.Relayout() end
        end
        hlReflow()
        p:AddCard(c)
        hlAdded = true

        -- One block per reminder: on or off, where it shows and what is special to it.
        local rem = o.reminders
        local function reminderCard(title, key, extra)
            local r = rem[key]
            local rpath = "reminders." .. key .. "."
            local rc = N.MakeCard(p, title)
            rc:AddRow(N.MakeCheckbox(rc, L["Enabled"],
                function() return r.enabled end, function(v) N:Set(pth(rpath .. "enabled"), v and true or false) end))
            rc:AddRow(N.MakeDropdown(rc, L["BR_WHERE"], {
                { value = "inherit", text = L["BR_WHERE_inherit"] },
                { value = "all", text = L["BR_WHERE_all"] },
                { value = "world", text = L["BR_WHERE_world"] },
                { value = "instance", text = L["BR_WHERE_instance"] },
            }, function() return r.where or "inherit" end, function(v) N:Set(pth(rpath .. "where"), v) end))
            if extra then extra(rc, r, rpath) end
            p:AddCard(rc)
        end
        local function timerRows(rc, r, rpath, maxMinutes)
            rc:AddRow(N.MakeSlider(rc, L["BR_SHOW_BELOW"], 0, maxMinutes, 1,
                function() return r.showBelow or 0 end, function(v) N:Set(pth(rpath .. "showBelow"), N.Round(v)) end))
            rc:AddRow(N.MakeCheckbox(rc, L["BR_TIMER"],
                function() return r.timer ~= false end, function(v) N:Set(pth(rpath .. "timer"), v and true or false) end))
        end

        reminderCard(L["Camp Benefits"], "camp", function(rc) hintRow(rc, L["BR_CAMP_HINT"]) end)
        reminderCard(L["Sleeping Bag"], "sleepingBag", function(rc, r, rpath)
            timerRows(rc, r, rpath, 120)
            hintRow(rc, L["BR_SLEEP_HINT"])
        end)
        reminderCard(L["Well Fed"], "wellFed", function(rc, r, rpath)
            timerRows(rc, r, rpath, 60)
            hintRow(rc, L["BR_WELLFED_HINT"])
        end)
        reminderCard(L["Find Treasure"], "treasure", function(rc) hintRow(rc, L["BR_TREASURE_HINT"]) end)
        if select(2, UnitClass("player")) == "MAGE" then
            reminderCard(L["Mage armors"], "mageArmor", function(rc) hintRow(rc, L["BR_MAGE_HINT"]) end)
        end
        local list = N.Tools.ReminderClassBuffs and N.Tools.ReminderClassBuffs() or {}
        if #list > 0 then
            reminderCard(L["Class buffs"], "classBuffs", function(rc, r, rpath)
                for _, b in ipairs(list) do
                    local sc = N.MakeCheckbox(rc, b.name,
                        function()
                            local v = r.list and r.list[b.key]
                            if v == nil then return b.on end
                            return v
                        end,
                        function(v) N:Set(pth(rpath .. "list." .. b.key), v and true or false) end)
                    local sp = sc:CreateTexture(nil, "ARTWORK")
                    sp:SetSize(18, 18)
                    sp:SetPoint("RIGHT", sc, "RIGHT", 0, 0)
                    sp:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                    sp:SetTexture(b.icon)
                    sc._rowHeight = 22
                    rc:AddRow(sc)
                end
                hintRow(rc, L["BR_CLASSBUFFS_HINT"])
            end)
        end
        reminderCard(L["Weapon buffs"], "weapon", function(rc, r, rpath)
            timerRows(rc, r, rpath, 30)
            rc:AddRow(N.MakeCheckbox(rc, L["BR_HIDE_NOITEM"],
                function() return r.hideNoItem ~= false end, function(v) N:Set(pth(rpath .. "hideNoItem"), v and true or false) end))
            local function choices(imbue)
                local out = { { value = "auto", text = L["BR_AUTO"] }, { value = "off", text = L["BR_OFF"] } }
                local list = N.Tools.ReminderWeaponBuffs and N.Tools.ReminderWeaponBuffs(imbue) or {}
                for _, b in ipairs(list) do out[#out + 1] = { value = b.key, text = b.name } end
                return out
            end
            for _, hand in ipairs({ { "mh", L["BR_MAINHAND"] }, { "oh", L["BR_OFFHAND"] } }) do
                if N.Tools.ReminderWeaponBuffs and #N.Tools.ReminderWeaponBuffs(true) > 0 then
                    rc:AddRow(N.MakeDropdown(rc, hand[2] .. ": " .. L["BR_IMBUE"], choices(true),
                        function() return r[hand[1]] and r[hand[1]].imbue or "auto" end,
                        function(v) N:Set(pth(rpath .. hand[1] .. ".imbue"), v) end))
                end
                rc:AddRow(N.MakeDropdown(rc, hand[2] .. ": " .. L["BR_TEMP"], choices(false),
                    function() return r[hand[1]] and r[hand[1]].temp or "auto" end,
                    function(v) N:Set(pth(rpath .. hand[1] .. ".temp"), v) end))
            end
            hintRow(rc, L["BR_WEAPON_HINT"])
        end)
    elseif kind == "deathReport" then
        c:AddRow(N.MakeDropdown(c, L["Output"], {
            { value = "local", text = L["Only me"] },
            { value = "group", text = L["Group chat"] },
        }, function() return o.output end, function(v) N:Set(pth("output"), v) end))
        c:AddRow(N.MakeCheckbox(c, L["Only during encounters"],
            function() return o.encounterOnly end, function(v) N:Set(pth("encounterOnly"), v) end))
        c:AddRow(N.MakeCheckbox(c, L["Only tanks and healers"],
            function() return o.rolesOnly end, function(v) N:Set(pth("rolesOnly"), v) end))
        c:AddRow(N.MakeCheckbox(c, L["Only for leader / assistants"],
            function() return o.leaderOnly end, function(v) N:Set(pth("leaderOnly"), v) end))
        local hint = N.FontString(c, 11)
        hint:SetPoint("TOPLEFT", c, "TOPLEFT", N.CARD_PAD, c._y)
        hint:SetWidth(c:GetWidth() - 2 * N.CARD_PAD)
        hint:SetJustifyH("LEFT")
        hint:SetTextColor(uc(M.color.textDim))
        hint:SetText(L["DEATHREPORT_HINT"])
        hint:SetHeight(hint:GetStringHeight() + 4)
        c:SetHeight(-c._y + hint:GetHeight() + N.CARD_PAD)
        p:AddCard(c)
    else
        c:AddRow(N.MakeDropdown(c, L["Markers"], {
            { value = "target", text = L["Target markers"] },
            { value = "world", text = L["World markers"] },
            { value = "both", text = L["Both"] },
        }, function() return o.mode end, function(v) N:Set(pth("mode"), v) end))
        c:AddRow(N.MakeCheckbox(c, L["Only for leader / assistants"],
            function() return o.onlyLeader end, function(v) N:Set(pth("onlyLeader"), v) end))
        c:AddRow(N.MakeCheckbox(c, L["Show clear button"],
            function() return o.showClear end, function(v) N:Set(pth("showClear"), v) end))
        c:AddRow(N.MakeDropdown(c, L["Orientation"], orient,
            function() return o.orientation end, function(v) N:Set(pth("orientation"), v) end))
        c:AddRow(N.MakeSlider(c, L["Size"], 14, 40, 1,
            function() return o.size end, function(v) N:Set(pth("size"), N.Round(v)) end))
        c:AddRow(N.MakeSlider(c, L["Spacing"], 0, 10, 1,
            function() return o.spacing end, function(v) N:Set(pth("spacing"), N.Round(v)) end))
        addHint()
        p:AddCard(c)
    end

    if kind ~= "deathReport" then addLook() end
end

-- Utilities: one foldable block per tool, its cards sit inside.
local TOOL_HEAD = 34
local function ToolGroup(p, kind, title, build)
    local groups = p._groups
    if not groups then
        groups = {}
        p._groups = groups
        p._yTop = p._y -- the blocks start below what is already on the page (the Position card)
        function p.Relayout()
            local y = p._yTop or -4
            for _, g in ipairs(groups) do
                local inner = 0
                if g.open then
                    for _, card in ipairs(g.cards) do inner = inner + card:GetHeight() + 10 end
                    inner = inner + 2
                end
                g.box:SetHeight(TOOL_HEAD + inner)
                g.box:ClearAllPoints()
                g.box:SetPoint("TOPLEFT", p, "TOPLEFT", 2, y)
                g.box:SetPoint("TOPRIGHT", p, "TOPRIGHT", -2, y)
                local cy = -TOOL_HEAD
                for _, card in ipairs(g.cards) do
                    card:SetShown(g.open)
                    if g.open then
                        card:ClearAllPoints()
                        card:SetPoint("TOPLEFT", g.box, "TOPLEFT", 10, cy)
                        card:SetPoint("TOPRIGHT", g.box, "TOPRIGHT", -10, cy)
                        cy = cy - card:GetHeight() - 10
                    end
                end
                y = y - g.box:GetHeight() - 12
            end
            p:SetHeight(-y + 10)
            if N.OptionsResize then N.OptionsResize(p) end
        end
    end

    local g = { kind = kind, cards = {} }
    g.open = not (N.db.utilityFolded and N.db.utilityFolded[kind])
    local box = CreateFrame("Frame", nil, p)
    N.SkinRound(box, M.color.base, M.color.line)
    box._toolGroup = g
    g.box = box

    local tab = box:CreateTexture(nil, "ARTWORK")
    tab:SetTexture(M.flat)
    tab:SetPoint("TOPLEFT", 12, -11)
    tab:SetSize(3, 12)
    local function tint() tab:SetColorTexture(M.color.accent[1], M.color.accent[2], M.color.accent[3], 1) end
    tint()
    N.OnRecolor(tint)
    local head = N.FontString(box, 13)
    head:SetPoint("LEFT", tab, "RIGHT", 7, 0)
    head:SetTextColor(uc(M.color.text))
    head:SetText(title)
    local mark = N.FontString(box, 15)
    mark:SetPoint("TOPRIGHT", box, "TOPRIGHT", -14, -9)
    mark:SetTextColor(uc(M.color.textDim))
    local state = N.FontString(box, 11)
    state:SetPoint("TOPRIGHT", box, "TOPRIGHT", -36, -12)
    local function paint()
        mark:SetText(g.open and "-" or "+")
        local tool = N.db.tools and N.db.tools[kind]
        if tool and tool.enabled ~= nil then
            local on = tool.enabled and true or false
            state:SetText(L[on and "NAV_ON" or "NAV_OFF"])
            if on then state:SetTextColor(0.25, 0.85, 0.35) else state:SetTextColor(uc(M.color.textDim)) end
        else
            state:SetText("")
        end
    end
    function g.setOpen(open)
        g.open = open and true or false
        if type(N.db.utilityFolded) ~= "table" then N.db.utilityFolded = { _list = true } end
        N.db.utilityFolded[kind] = (not g.open) or nil
        paint()
        p.Relayout()
    end
    local fold = CreateFrame("Button", nil, box)
    fold:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
    fold:SetPoint("TOPRIGHT", box, "TOPRIGHT", 0, 0)
    fold:SetHeight(TOOL_HEAD)
    fold:SetScript("OnClick", function() g.setOpen(not g.open) end)
    fold:HookScript("OnEnter", function() N.SetPanelBorder(box, M.color.accent) end)
    fold:HookScript("OnLeave", function() N.SetPanelBorder(box, M.color.line) end)
    N:On("NUCLEUS_SETTING_CHANGED", function(_, _, path)
        if path and path:find("^tools%." .. kind .. "%.enabled") then paint() end
    end)
    paint()

    -- The cards of the tool are collected here and placed inside the block by Relayout. They are a little
    -- narrower than usual, so their hints fit.
    local normal, fullW = p.AddCard, p._cardW
    p._cardW = fullW - 20
    p._inToolGroup = true
    function p:AddCard(card)
        card:SetParent(box)
        card._toolGroup = g
        g.cards[#g.cards + 1] = card
    end
    local ok, err = pcall(build)
    p.AddCard = normal
    p._cardW = fullW
    p._inToolGroup = nil
    if not ok then
        box:Hide()
        error(err, 0)
    end
    groups[#groups + 1] = g
    p.Relayout()
end

local CUSTOM_ANCHORS = {
    { value = "BOTTOMLEFT", text = "Bottom left" }, { value = "BOTTOMRIGHT", text = "Bottom right" },
    { value = "TOPLEFT", text = "Top left" }, { value = "TOPRIGHT", text = "Top right" },
    { value = "LEFT", text = "Left" }, { value = "RIGHT", text = "Right" },
    { value = "TOP", text = "Up" }, { value = "BOTTOM", text = "Down" }, { value = "CENTER", text = "Center" },
}

local function customAnchorOptions()
    local out = {}
    for _, a in ipairs(CUSTOM_ANCHORS) do out[#out + 1] = { value = a.value, text = L[a.text] } end
    return out
end

local function customEntryIndex(mode, id)
    for i, e in ipairs(N.db[mode].customIndicators or {}) do
        if e.id == id then return i, e end
    end
end

local function BuildCustom(p, mode, id)
    local _, entry = customEntryIndex(mode, id)
    if not entry then return end
    if N.Preview then p.previewHost = N.Preview.Create(p, "custom", id) end

    local function set(f, v)
        entry[f] = v
        N:Fire("NUCLEUS_SETTING_CHANGED", mode, mode .. ".customIndicators." .. id .. "." .. f, v)
    end
    local function checkbox(card, label, f)
        card:AddRow(N.MakeCheckbox(card, label, function() return entry[f] end, function(v) set(f, v) end))
    end
    local function slider(card, label, f, lo, hi, step)
        card:AddRow(N.MakeSlider(card, label, lo, hi, step or 1,
            function() return entry[f] end, function(v) set(f, step and v or N.Round(v)) end))
    end
    local function color(card, label)
        card:AddRow(N.MakeColorPicker(card, label,
            function() return entry.color end, function(v) set("color", v) end))
    end
    local function position(card)
        card:AddRow(N.MakeDropdown(card, L["Anchor"], customAnchorOptions(),
            function() return entry.point end, function(v) set("point", v) end))
        slider(card, L["X offset"], "x", -60, 60)
        slider(card, L["Y offset"], "y", -60, 60)
    end

    local function body()
        for _, child in ipairs({ p:GetChildren() }) do
            if child ~= p.previewHost then child:Hide(); child:SetParent(nil) end
        end
        p._y = -4

        local head = N.MakeCard(p, entry.name)
        checkbox(head, L["Enabled"], "enabled")
        head:AddRow(N.MakeTextInput(head, L["Name"], function() return entry.name end, function(v)
            v = strtrim(v or "")
            if v ~= "" and v ~= entry.name then
                set("name", v)
                if N.RefreshCustomRail then N.RefreshCustomRail() end
            end
        end))

        head:AddRow(ActionButton(head, L["Delete indicator"], function()
            N.Dialog.Confirm(L["CI_DELETE_CONFIRM"]:format(entry.name), function()
                if N.DeleteCustomIndicator then N.DeleteCustomIndicator(mode, id) end
            end)
        end))
        p:AddCard(head)

        local track = N.MakeCard(p, L["Tracking"])
        if entry.aura == "debuff" then
            local note = CreateFrame("Frame", nil, track)
            local nt = N.FontString(note, 11)
            nt:SetPoint("TOPLEFT", note, "TOPLEFT", 0, 0)
            nt:SetWidth(track:GetWidth() - 2 * N.CARD_PAD)
            nt:SetJustifyH("LEFT")
            nt:SetTextColor(1, 0.78, 0.25)
            nt:SetText(L["CI_DEBUFF_GONE"])
            note._rowHeight = nt:GetStringHeight() + 8
            track:AddRow(note)
        end
        track:AddRow(N.MakeDropdown(track, L["Watch for"], {
            { value = "buff", text = L["Buffs"] },
        }, function() return entry.aura end, function(v) set("aura", v) end))
        track:AddRow(N.MakeDropdown(track, L["Cast by"], {
            { value = "me", text = L["CAST_ME"] },
            { value = "all", text = L["CAST_ALL"] },
            { value = "others", text = L["CAST_OTHERS"] },
        }, function() return entry.castBy or (entry.mine and "me" or "all") end,
           function(v) set("castBy", v); set("mine", v == "me") end))
        if entry.aura == "buff" then
            checkbox(track, L["Remove from Buffs"], "hideFromBuffs")
        end

        local items, known, on = {}, {}, {}
        local function add(sid) if not known[sid] then known[sid] = true; items[#items + 1] = sid end end
        for _, sid in ipairs(N.CustomIndicators.Suggestions(entry.aura)) do add(sid) end
        for tok in (entry.spells or ""):gmatch("%d+") do
            local sid = tonumber(tok)
            on[sid] = true
            add(sid)
        end
        local function save()
            local out = {}
            for _, sid in ipairs(items) do if on[sid] then out[#out + 1] = sid end end
            set("spells", table.concat(out, ","))
        end

        if #items > 0 then
            track:AddRow(N.MakeCheckbox(track, L["Show all classes"], function() return entry.pickAll end,
                function(v) set("pickAll", v); body(); if N.OptionsResize then N.OptionsResize(p) end end))
        end

        local CELL, GAP, HEAD = 30, 4, 18
        local grid = CreateFrame("Frame", nil, track)
        local playerClass = select(2, UnitClass("player"))
        local classNames = LOCALIZED_CLASS_NAMES_MALE or {}
        local w = track:GetWidth() - 2 * N.CARD_PAD
        local cols = math.max(1, math.floor((w + GAP) / (CELL + GAP)))
        local byClass, order = {}, {}
        for _, sid in ipairs(items) do
            local cls = N.SpellClass and N.SpellClass[sid] or playerClass
            local real = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(sid)
            -- Forever: an ID this client does not know shows a "?" - leave it out unless ticked.
            local unknown = (not real) or real == 134400
            if (entry.pickAll or on[sid] or cls == playerClass) and (on[sid] or not unknown) then
                local tex = real or ("id" .. sid)
                local bucket = byClass[cls]
                if not bucket then bucket = { list = {}, byTex = {} }; byClass[cls] = bucket; order[#order + 1] = cls end
                local g = bucket.byTex[tex]
                if not g then g = { ids = {}, tex = tex }; bucket.byTex[tex] = g; bucket.list[#bucket.list + 1] = g end
                g.ids[#g.ids + 1] = sid
            end
        end
        table.sort(order, function(x, y)
            if x == playerClass then return y ~= playerClass end
            if y == playerClass then return false end
            return (classNames[x] or x) < (classNames[y] or y)
        end)
        local y = 0
        for _, cls in ipairs(order) do
            local hd = N.FontString(grid, 11)
            hd:SetPoint("TOPLEFT", grid, "TOPLEFT", 0, -y)
            local cc = RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
            hd:SetText(classNames[cls] or cls)
            if cc then hd:SetTextColor(cc.r, cc.g, cc.b) else hd:SetTextColor(uc(M.color.textDim)) end
            y = y + HEAD
            local list = byClass[cls].list
            for i, g in ipairs(list) do
                local btn = CreateFrame("Button", nil, grid)
                btn:SetSize(CELL, CELL)
                btn:SetPoint("TOPLEFT", grid, "TOPLEFT",
                    ((i - 1) % cols) * (CELL + GAP), -(y + math.floor((i - 1) / cols) * (CELL + GAP)))
                N.SkinPanel(btn, M.color.base, M.color.line, true)
                local tx = btn:CreateTexture(nil, "ARTWORK")
                tx:SetPoint("TOPLEFT", 2, -2)
                tx:SetPoint("BOTTOMRIGHT", -2, 2)
                tx:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                tx:SetTexture(type(g.tex) == "number" and g.tex or 134400)
                local function paint()
                    local state = false
                    for _, sid in ipairs(g.ids) do if on[sid] then state = true end end
                    tx:SetDesaturated(not state)
                    tx:SetAlpha(state and 1 or 0.35)
                    N.SetPanelBorder(btn, state and M.color.accent or M.color.line)
                end
                paint()
                btn:SetScript("OnClick", function()
                    local any = false
                    for _, sid in ipairs(g.ids) do if on[sid] then any = true end end
                    for _, sid in ipairs(g.ids) do on[sid] = (not any) or nil end
                    paint()
                    save()
                end)
                btn:SetScript("OnEnter", function(self)
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    local ok = pcall(GameTooltip.SetSpellByID, GameTooltip, g.ids[1])
                    if not ok then GameTooltip:SetText(tostring(g.ids[1])) end
                    GameTooltip:AddLine("ID " .. table.concat(g.ids, ", "), 0.6, 0.6, 0.6)
                    GameTooltip:Show()
                end)
                btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
            end
            y = y + math.ceil(#list / cols) * (CELL + GAP) + 4
        end
        if #order > 0 then
            grid._rowHeight = math.max(1, y - 4)
            track:AddRow(grid)
        end

        track:AddRow(N.MakeTextInput(track, L["Add spell (ID or name)"], function() return "" end, function(v)
            v = strtrim(v or "")
            if v == "" then return end
            local sid = tonumber(v)
            if not sid then
                local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(v)
                sid = info and info.spellID
            end
            if not sid then N:Print(L["CI_SPELL_NOT_FOUND"]:format(v)); return end
            on[sid] = true
            add(sid)
            save()
            body()
            if N.OptionsResize then N.OptionsResize(p) end
        end))        local note = N.FontString(track, 11)
        note:SetPoint("TOPLEFT", track, "TOPLEFT", N.CARD_PAD, track._y)
        note:SetWidth(track:GetWidth() - 2 * N.CARD_PAD)
        note:SetJustifyH("LEFT")
        note:SetTextColor(uc(M.color.textDim))
        note:SetText(L["CI_TRACK_NOTE"])
        note:SetHeight(note:GetStringHeight() + 4)
        track:SetHeight(-track._y + note:GetHeight() + N.CARD_PAD)
        p:AddCard(track)

        local kind = entry.type
        local look = N.MakeCard(p, L["Appearance"])
        if kind == "icon" or kind == "icons" then
            slider(look, L["Icon size"], "size", 8, 48)
            if kind == "icons" then
                slider(look, L["Max icons"], "max", 1, 8)
                slider(look, L["Spacing"], "spacing", 0, 200)
                slider(look, L["Icons per row"], "perRow", 1, 8)
                slider(look, L["Row spacing"], "lineSpacing", 0, 200)
                look:AddRow(N.MakeDropdown(look, L["Growth direction"], {
                    { value = "RIGHT", text = L["Right"] }, { value = "LEFT", text = L["Left"] },
                    { value = "UP", text = L["Up"] }, { value = "DOWN", text = L["Down"] },
                    { value = "CENTER", text = L["Centered"] },
                }, function() return entry.growth end, function(v) set("growth", v) end))
            end
            position(look)
        elseif kind == "text" then
            if entry.textKind == "stacks" then entry.textKind = "fixed"; entry.text = "{stacks}" end
            look:AddRow(N.MakeDropdown(look, L["Text shows"], {
                { value = "fixed", text = L["Own text"] },
                { value = "duration", text = L["Remaining time"] },
            }, function() return entry.textKind end,
               function(v) set("textKind", v); body(); if N.OptionsResize then N.OptionsResize(p) end end))
            if entry.textKind ~= "duration" then
                look:AddRow(N.MakeTextInput(look, L["Text"], function() return entry.text end,
                    function(v) set("text", v) end))
                local hint = N.FontString(look, 11)
                hint:SetPoint("TOPLEFT", look, "TOPLEFT", N.CARD_PAD, look._y)
                hint:SetWidth(look:GetWidth() - 2 * N.CARD_PAD)
                hint:SetJustifyH("LEFT")
                hint:SetTextColor(uc(M.color.textDim))
                hint:SetText(L["CI_TEXT_HINT"])
                hint:SetHeight(hint:GetStringHeight() + 4)
                look._y = look._y - hint:GetHeight() - 8
                look:SetHeight(-look._y + N.CARD_PAD)
            end
            slider(look, L["Size"], "fontSize", 6, 32)
            color(look, L["Color"])
            position(look)
        elseif kind == "rect" or kind == "bar" then
            if kind == "bar" then
                look:AddRow(N.MakeDropdown(look, L["Bar runs"], {
                    { value = "left", text = L["Right to left"] },
                    { value = "right", text = L["Left to right"] },
                    { value = "down", text = L["Top to bottom"] },
                    { value = "up", text = L["Bottom to top"] },
                }, function() return entry.fill or "left" end, function(v) set("fill", v) end))
            end
            slider(look, L["Width"], "width", 2, 120)
            slider(look, L["Height"], "height", 2, 60)
            color(look, L["Color"])
            position(look)
        elseif kind == "color" or kind == "overlay" then
            look:AddRow(N.MakeDropdown(look, L["Fill"], {
                { value = "solid", text = L["Solid"] },
                { value = "class", text = L["Class color"] },
                { value = "gradient-v", text = L["Gradient top to bottom"] },
                { value = "gradient-h", text = L["Gradient left to right"] },
            }, function() return entry.colorMode or "solid" end,
               function(v) set("colorMode", v); body(); if N.OptionsResize then N.OptionsResize(p) end end))
            local areas = {}
            if kind == "color" then areas[#areas + 1] = { value = "free", text = L["Own size and position"] } end
            for _, a in ipairs({
                { value = "frame", text = L["The whole frame"] },
                { value = "health", text = L["Health bar"] },
                { value = "health-current", text = L["Filled part of the health bar"] },
                { value = "health-loss", text = L["Empty part of the health bar"] },
            }) do areas[#areas + 1] = a end
            look:AddRow(N.MakeDropdown(look, L["Area"], areas, function() return entry.colorArea or (kind == "overlay" and "health" or "free") end,
               function(v) set("colorArea", v); body(); if N.OptionsResize then N.OptionsResize(p) end end))
            local mode = entry.colorMode or "solid"
            if mode ~= "class" then color(look, L["Color"]) end
            if mode == "gradient-v" or mode == "gradient-h" then
                look:AddRow(N.MakeColorPicker(look, L["Second color"],
                    function() return entry.color2 end, function(v) set("color2", v) end))
            end
            slider(look, L["Opacity"], "opacity", 0.05, 1, 0.05)
            if kind == "color" and (entry.colorArea or "free") == "free" then
                slider(look, L["Width"], "width", 2, 200)
                slider(look, L["Height"], "height", 2, 120)
                position(look)
            end
        elseif kind == "glow" then
            local style = entry.glow or "pixel"
            look:AddRow(N.MakeDropdown(look, L["Glow style"], {
                { value = "pixel", text = L["GLOW_pixel"] },
                { value = "halo", text = L["GLOW_halo"] },
                { value = "pulse", text = L["GLOW_pulse"] },
            }, function() local v = entry.glow or "pixel"; if v == "autocast" then return "pixel" elseif v == "proc" then return "pulse" end return v end,
               function(v) set("glow", v); body(); if N.OptionsResize then N.OptionsResize(p) end end))
            color(look, L["Color"])
            if style == "autocast" then style = "pixel" elseif style == "proc" then style = "pulse" end
            if style == "pixel" then slider(look, L["Line length"], "length", 2, 30) end
            if style == "pixel" or style == "pulse" or style == "halo" then
                slider(look, L["Thickness"], "thickness", 1, 8)
            end
            slider(look, L["Speed"], "speed", 0.05, 1.5, 0.05)
            slider(look, L["Distance"], "offset", -6, 12)
        elseif kind == "border" then
            look:AddRow(N.MakeDropdown(look, L["Border around"], {
                { value = "frame", text = L["The whole frame"] },
                { value = "health", text = L["Health bar only"] },
            }, function() return entry.around or "frame" end, function(v) set("around", v) end))
            slider(look, L["Thickness"], "thickness", 1, 8)
            color(look, L["Color"])
        end
        p:AddCard(look)

        if kind == "icon" or kind == "icons" or kind == "rect" then
            local tc = N.MakeCard(p, L["Time"])
            checkbox(tc, L["Show cooldown animation"], "showCooldown")
            if N.db[mode].appearance.cdStyleMode ~= "global" then
                tc:AddRow(N.MakeDropdown(tc, L["Animation style"], {
                    { value = "vertical", text = L["Top to bottom"] },
                    { value = "spiral", text = L["Spiral"] },
                }, function() return entry.cdStyle or "spiral" end, function(v) set("cdStyle", v) end))
            end
            checkbox(tc, L["Show time on icon"], "showTime")
            slider(tc, L["Size"], "timeSize", 6, 24)
            tc:AddRow(N.MakeDropdown(tc, L["Anchor point"], textAnchors(),
                function() return entry.timePoint or "CENTER" end, function(v) set("timePoint", v) end))
            tc:AddRow(N.MakeColorPicker(tc, L["Color"],
                function() return entry.timeBaseColor or { 1, 1, 1 } end, function(v) set("timeBaseColor", v) end))
            slider(tc, L["X offset"], "timeX", -30, 30)
            slider(tc, L["Y offset"], "timeY", -30, 30)
            p:AddCard(tc)

            local sc = N.MakeCard(p, L["Stacks"])
            checkbox(sc, L["Show stacks"], "showStacks")
            slider(sc, L["Size"], "stackSize", 6, 24)
            sc:AddRow(N.MakeDropdown(sc, L["Anchor point"], textAnchors(),
                function() return entry.stackPoint or "BOTTOMRIGHT" end, function(v) set("stackPoint", v) end))
            sc:AddRow(N.MakeColorPicker(sc, L["Color"],
                function() return entry.stackColor or { 1, 1, 1 } end, function(v) set("stackColor", v) end))
            slider(sc, L["X offset"], "stackX", -30, 30)
            slider(sc, L["Y offset"], "stackY", -30, 30)
            p:AddCard(sc)
        end
    end
    body()
end

local function BuildTargetedSpellBars(p)
    local o = N.db.targetedSpellBars
    local function pth(f) return "targetedSpellBars." .. f end

    local c = N.MakeCard(p, L["Targeted Spell Bars"])
    c:AddRow(N.MakeCheckbox(c, L["Enabled"],
        function() return o.enabled end, function(v) N:Set(pth("enabled"), v) end))
    c:AddRow(N.MakeDropdown(c, L["Where to show"], {
        { value = "both", text = L["Everywhere"] },
        { value = "party", text = L["Party only"] },
        { value = "raid", text = L["Raid only"] },
    }, function() return o.where end, function(v) N:Set(pth("where"), v) end))
    c:AddRow(N.MakeSlider(c, L["Max bars"], 1, 10, 1,
        function() return o.num end, function(v) N:Set(pth("num"), N.Round(v)) end))
    c:AddRow(N.MakeDropdown(c, L["Orientation"], {
        { value = "top-to-bottom", text = L["Top to bottom"] },
        { value = "bottom-to-top", text = L["Bottom to top"] },
        { value = "left-to-right", text = L["Left to right"] },
        { value = "right-to-left", text = L["Right to left"] },
    }, function() return o.orientation end, function(v) N:Set(pth("orientation"), v) end))
    c:AddRow(N.MakeSlider(c, L["Bar width"], 120, 400, 1,
        function() return o.width end, function(v) N:Set(pth("width"), N.Round(v)) end))
    c:AddRow(N.MakeSlider(c, L["Bar height"], 14, 40, 1,
        function() return o.height end, function(v) N:Set(pth("height"), N.Round(v)) end))
    p:AddCard(c)

    local d = N.MakeCard(p, L["Display"])
    d:AddRow(N.MakeCheckbox(d, L["Show spell icon"],
        function() return o.showIcon end, function(v) N:Set(pth("showIcon"), v) end))
    d:AddRow(N.MakeCheckbox(d, L["Show spell name"],
        function() return o.showSpellName end, function(v) N:Set(pth("showSpellName"), v) end))
    d:AddRow(N.MakeCheckbox(d, L["Show target name"],
        function() return o.showTargetText end, function(v) N:Set(pth("showTargetText"), v) end))
    d:AddRow(N.MakeColorPicker(d, L["Cast color"],
        function() return o.color end, function(v) N:Set(pth("color"), v) end))
    d:AddRow(N.MakeColorPicker(d, L["Important cast color"],
        function() return o.importantColor end, function(v) N:Set(pth("importantColor"), v) end))
    p:AddCard(d)

    local pv = N.MakeCard(p, L["Preview"])
    pv:AddRow(ActionButton(pv, L["Toggle Preview"], function()
        N.TargetedSpellBars.SetPreview(not N.TargetedSpellBars.IsPreviewing())
    end))
    local hint = N.FontString(pv, 11)
    hint:SetPoint("TOPLEFT", pv, "TOPLEFT", N.CARD_PAD, pv._y)
    hint:SetWidth(pv:GetWidth() - 2 * N.CARD_PAD)
    hint:SetJustifyH("LEFT")
    hint:SetTextColor(uc(M.color.textDim))
    hint:SetText(L["TSB_HINT"])
    hint:SetHeight(hint:GetStringHeight() + 4)
    pv:SetHeight(-pv._y + hint:GetHeight() + N.CARD_PAD)
    p:AddCard(pv)
end

local KIND_OPTS = {
    { value = "none", text = L["None"] },
    { value = "spell", text = L["Spell"] },
    { value = "item", text = L["Item"] },
    { value = "macro", text = L["Macro"] },
    { value = "general", text = L["General"] },
}

local GENERAL_OPTS = {
    { value = "target", text = L["Target"] },
    { value = "focus", text = L["Focus"] },
    { value = "menu", text = L["Menu"] },
    { value = "assist", text = L["Assist"] },
}
local PLAIN_KINDS = { target = true, focus = true, menu = true, assist = true }

local QUESTION_ICON = 134400

-- Picker data, rebuilt each time a list opens; pcall-guarded so a failure gives an empty list.

-- Classic: each rank is a spellbook entry; the secure "spell" attribute needs Name(Rank N).
local function spellBookEntries(fn)
    pcall(function()
        local bank = Enum.SpellBookSpellBank.Player
        for i = 1, C_SpellBook.GetNumSpellBookSkillLines() do
            local skill = C_SpellBook.GetSpellBookSkillLineInfo(i)
            if skill and skill.numSpellBookItems then
                for j = (skill.itemIndexOffset or 0) + 1, (skill.itemIndexOffset or 0) + skill.numSpellBookItems do
                    local okItem, item = pcall(C_SpellBook.GetSpellBookItemInfo, j, bank)
                    local okName, name, sub = pcall(C_SpellBook.GetSpellBookItemName, j, bank)
                    if okItem and item and okName and type(name) == "string" and not N.IsSecret(name) then
                        if type(sub) ~= "string" or N.IsSecret(sub) or sub == "" then sub = nil end
                        local isSpell = (not (Enum.SpellBookItemType and item.itemType))
                            or item.itemType == Enum.SpellBookItemType.Spell
                        local passive = item.isPassive
                            or (item.spellID and C_Spell.IsSpellPassive and C_Spell.IsSpellPassive(item.spellID))
                        if isSpell and not passive then fn(item, name, sub) end
                    end
                end
            end
        end
    end)
end

-- Highest known rank text of each spell name ("Rank 7"), for bindings saved without one.
local function highestRanks()
    local best = {}
    spellBookEntries(function(_, name, sub)
        local n = sub and tonumber(sub:match("(%d+)")) or 0
        if not best[name] or n > best[name].n then best[name] = { n = n, sub = sub } end
    end)
    return best
end

-- Dispels hit hostile targets as well and are not "helpful" to the game, but belong in the list.
local DISPEL_SPELLS = {
    [527] = true, [528] = true, [988] = true, [32375] = true, [552] = true, [2870] = true,
    [4987] = true, [88423] = true, [77130] = true, [115450] = true, [51886] = true,
    [475] = true, [2782] = true, [1152] = true, [8946] = true, [526] = true,
}

-- Resurrections are often not "helpful" to the game either; all ranks on Classic clients.
local RES_SPELLS = {
    [2006] = true, [2010] = true, [10880] = true, [10881] = true, [20770] = true, [25435] = true,
    [7328] = true, [10322] = true, [10324] = true, [20772] = true, [20773] = true, [48949] = true, [391054] = true,
    [2008] = true, [20609] = true, [20610] = true, [20776] = true, [20777] = true, [25590] = true,
    [50769] = true, [50768] = true, [50767] = true, [50766] = true, [50765] = true, [50764] = true, [50763] = true,
    [20484] = true, [20739] = true, [20742] = true, [20747] = true, [20748] = true, [26994] = true,
    [115178] = true, [61999] = true, [361227] = true,
    [20707] = true, [20762] = true, [20763] = true, [20764] = true, [20765] = true, [27239] = true,
}

-- Spells that heal friends and hurt enemies (Penance, Holy Shock, Holy Prism) read as harmful but belong in the list.
local DUAL_IDS = { 1328548, 1240720, 1240721, 1240723, 1240724, 1240727, 1240730, 1316991, 1316993, 1316995, 402284, 402289, 47540, 53005, 53006, 53007, 47757, 47758,
    20473, 20929, 20930, 27174, 33072, 48824, 48825, 114165 }
local dualNames
local function isDualSpell(name)
    if not dualNames then
        dualNames = {}
        for _, id in ipairs(DUAL_IDS) do
            local ok, info = pcall(C_Spell.GetSpellInfo, id)
            if ok and type(info) == "table" and info.name then dualNames[info.name] = true end
        end
    end
    return dualNames[name]
end

local function getSpellOptions()
    local out, seen = {}, {}
    local helpful = C_Spell and C_Spell.IsSpellHelpful
    spellBookEntries(function(item, name, sub)
        local ok = true
        if helpful and item.spellID then
            local okCall, isHelpful = pcall(helpful, item.spellID)
            if okCall and isHelpful == false and not DISPEL_SPELLS[item.spellID] and not RES_SPELLS[item.spellID]
                and not isDualSpell(name) then ok = false end
        end
        local value = sub and (name .. "(" .. sub .. ")") or name
        if ok and not seen[value] then
            seen[value] = true
            out[#out + 1] = {
                value = value, text = sub and (name .. " (" .. sub .. ")") or name,
                icon = item.iconID, name = name, rank = sub and tonumber(sub:match("(%d+)")) or 0,
            }
        end
    end)
    -- A plain name casts the highest known rank.
    local top = {}
    for _, e in ipairs(out) do
        if e.rank > 0 and (not top[e.name] or e.rank > top[e.name].rank) then top[e.name] = e end
    end
    for name, e in pairs(top) do
        if not seen[name] then
            out[#out + 1] = { value = name, text = name .. " (" .. L["Highest rank"] .. ")", icon = e.icon, name = name, rank = 1000 }
        end
    end
    table.sort(out, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.rank > b.rank
    end)
    return out
end

local function getMacroOptions()
    local out = {}
    pcall(function()
        local numGlobal, numChar = GetNumMacros()
        local function add(index, suffix)
            local name, icon = GetMacroInfo(index)
            if name then
                out[#out + 1] = { value = name, text = name, icon = icon, sort = suffix }
            end
        end
        for i = 1, numGlobal do add(i, "a") end
        for i = 1, numChar do add(120 + i, "b") end
    end)
    return out
end

-- Usable equipped items, picked by slot (value "slot:13") so the binding follows swaps.
local EQUIP_SLOTS = {
    { slot = 13, global = "INVTYPE_TRINKET", number = 1 },
    { slot = 14, global = "INVTYPE_TRINKET", number = 2 },
    { slot = 1,  global = "INVTYPE_HEAD" },
    { slot = 2,  global = "INVTYPE_NECK" },
    { slot = 15, global = "INVTYPE_CLOAK" },
    { slot = 10, global = "INVTYPE_HAND" },
    { slot = 6,  global = "INVTYPE_WAIST" },
    { slot = 16, global = "INVTYPE_WEAPONMAINHAND" },
    { slot = 17, global = "INVTYPE_WEAPONOFFHAND" },
}

local function slotLabel(e)
    local text = _G[e.global] or e.global
    if e.number then text = text .. " " .. e.number end
    return text
end

local function itemApi()
    local spell = (C_Item and C_Item.GetItemSpell) or (N.Compat and N.Compat.Item and N.Compat.Item.GetItemSpell)
    local info = (C_Item and C_Item.GetItemInfo) or (N.Compat and N.Compat.Item and N.Compat.Item.GetItemInfo)
    return spell, info
end

local function slotItem(slot)
    local id = GetInventoryItemID("player", slot)
    if not id then return nil end
    local _, info = itemApi()
    local name, icon
    if info then
        local n, _, _, _, _, _, _, _, _, tex = info(id)
        name, icon = n, tex
    end
    if not name then
        local link = GetInventoryItemLink and GetInventoryItemLink("player", slot)
        name = link and link:match("%[(.-)%]")
    end
    return id, name, icon or (GetInventoryItemTexture and GetInventoryItemTexture("player", slot))
end

local function getItemOptions()
    local out = {}
    pcall(function()
        local seen = {}
        local itemSpell = itemApi()
        local function consider(itemID, name, icon, value, text, rank)
            if not itemID or seen[itemID] or not name then return end
            if itemSpell and itemSpell(itemID) then
                seen[itemID] = true
                out[#out + 1] = { value = value or name, text = text or name, icon = icon, rank = rank or 1 }
            end
        end
        for _, e in ipairs(EQUIP_SLOTS) do
            local id, name, icon = slotItem(e.slot)
            if id and name then
                consider(id, name, icon, "slot:" .. e.slot, slotLabel(e) .. ": " .. name, 0)
            end
        end
        local C = C_Container
        if C and C.GetContainerNumSlots then
            local last = (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4)
            for bag = 0, last do
                for slot = 1, C.GetContainerNumSlots(bag) do
                    local info = C.GetContainerItemInfo(bag, slot)
                    if info then consider(info.itemID, info.itemName, info.iconFileID) end
                end
            end
        end
    end)
    table.sort(out, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.text < b.text
    end)
    return out
end

-- Text and icon for a saved value that may not be in the list (off-spec spell, sold item, deleted macro).
local function resolveSpell(value)
    local text, base = value, value
    if type(value) == "string" and value ~= "" then
        local name, rank = value:match("^(.-)%((.-)%)$")
        if name then
            base, text = name, name .. " (" .. rank .. ")"
        else
            local hi = highestRanks()[value]
            if hi and hi.sub then text = value .. " (" .. L["Highest rank"] .. ")" end
        end
    end
    local icon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(base)
    return text, icon
end

local function resolveMacro(value)
    if value:match("^[/#]") then
        return value:gsub("\n", " "), QUESTION_ICON
    end
    local name, icon = GetMacroInfo(value)
    return value, name and icon or QUESTION_ICON
end

local function resolveItem(value)
    local slot = tonumber(tostring(value):match("^slot:(%d+)$"))
    if slot then
        for _, e in ipairs(EQUIP_SLOTS) do
            if e.slot == slot then
                local _, name, icon = slotItem(slot)
                return slotLabel(e) .. (name and (": " .. name) or ""), icon or QUESTION_ICON
            end
        end
    end
    local icon
    if C_Item and C_Item.GetItemInfoInstant then
        local _, _, _, _, tex = C_Item.GetItemInfoInstant(value)
        icon = tex
    elseif N.Compat and N.Compat.Item and N.Compat.Item.GetItemInfoInstant then
        local _, _, _, _, tex = N.Compat.Item.GetItemInfoInstant(value)
        icon = tex
    end
    return value, icon
end

local PICKERS = {
    spell = { options = getSpellOptions, resolve = resolveSpell },
    macro = { options = getMacroOptions, resolve = resolveMacro },
    item  = { options = getItemOptions,  resolve = resolveItem },
}

local function fireClickCastingChanged()
    N:Fire("NUCLEUS_SETTING_CHANGED", "clickCasting", "clickCasting.bindings")
end

-- Click-Casting tab, rebuilt in place: one row per binding.

local CC_KEY_W, CC_KIND_W, CC_DEL_W, CC_GAP, CC_MOVE_W = 150, 84, 24, 6, 18

local function BuildBindingRow(card, cc, binding, i, rebuild)
    if PLAIN_KINDS[binding.kind] then
        binding.value, binding.kind = binding.kind, "general"
    end
    if binding.kind == "trinket1" or binding.kind == "trinket2" then
        binding.value = (binding.kind == "trinket1") and "slot:13" or "slot:14"
        binding.kind = "item"
    end
    local row = CreateFrame("Frame", nil, card)
    row._rowHeight = 24

    local function put(widget, x, w)
        widget:SetParent(row)
        widget:ClearAllPoints()
        widget:SetPoint("TOPLEFT", row, "TOPLEFT", x, 0)
        if w then widget:SetWidth(w) end
        widget:SetHeight(24)
        return widget
    end

    local x = 0
    put(N.MakeKeyCapture(row,
        function() return N.ClickCasting.BindingText(binding) end,
        function(mod, btn)
            binding.modifier, binding.button = mod, btn
            fireClickCastingChanged()
        end), x, CC_KEY_W)
    x = x + CC_KEY_W + CC_GAP

    put(N.MakeDropdown(row, nil, KIND_OPTS,
        function() return binding.kind end,
        function(v)
            if binding.kind ~= v then
                binding.value = (v == "general") and "target" or ""
            end
            binding.kind = v
            fireClickCastingChanged()
            rebuild()
        end), x, CC_KIND_W)
    x = x + CC_KIND_W + CC_GAP

    if binding.kind == "general" then
        local value = N.MakeDropdown(row, nil, GENERAL_OPTS,
            function() return binding.value end,
            function(v) binding.value = v; fireClickCastingChanged() end)
        put(value, x)
        value:SetPoint("TOPRIGHT", row, "TOPRIGHT", -(CC_DEL_W + 2 * CC_MOVE_W + 2 * CC_GAP + 2), 0)
    end

    local picker = PICKERS[binding.kind]
    if picker then
        local value = N.MakeIconPicker(row, picker.options,
            function() return binding.value end,
            function(v) binding.value = v; fireClickCastingChanged() end,
            picker.resolve)
        put(value, x)
        value:SetPoint("TOPRIGHT", row, "TOPRIGHT", -(CC_DEL_W + 2 * CC_MOVE_W + 2 * CC_GAP + 2), 0)
    end

    local function moveButton(dir, x)
        local btn = CreateFrame("Button", nil, row)
        btn:SetSize(CC_MOVE_W, 22)
        btn:SetPoint("TOPRIGHT", row, "TOPRIGHT", -x, -1)
        N.SkinRound(btn, M.color.base, M.color.line, true)
        local caret = btn:CreateTexture(nil, "OVERLAY")
        caret:SetColorTexture(1, 1, 1, 1)
        caret:SetSize(8, 4)
        caret:SetPoint("CENTER")
        N.ShapeCaret(caret, dir)
        local function paint(hover)
            if hover then caret:SetVertexColor(1, 1, 1, 1) else caret:SetVertexColor(uc(M.color.textDim)) end
        end
        paint(false)
        btn:SetScript("OnEnter", function() paint(true) end)
        btn:SetScript("OnLeave", function() paint(false) end)
        btn:SetScript("OnClick", function()
            local list = cc.bindings
            local j = (dir == "up") and (i - 1) or (i + 1)
            if not (list and list[j]) then return end
            list[i], list[j] = list[j], list[i]
            fireClickCastingChanged()
            rebuild()
        end)
        return btn
    end
    local total = cc.bindings and #cc.bindings or 0
    local upBtn = moveButton("up", CC_DEL_W + CC_GAP + CC_MOVE_W + 2)
    local downBtn = moveButton("down", CC_DEL_W + CC_GAP)
    upBtn:SetShown(i > 1)
    downBtn:SetShown(i < total)

    local del = CreateFrame("Button", nil, row)
    del:SetSize(CC_DEL_W, 22)
    del:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, -1)
    N.SkinRound(del, M.color.base, M.color.line, true)
    local tint = N.MakeCross(del, 9, 2)
    tint(uc(M.color.textDim))
    del:SetScript("OnEnter", function()
        del._nucFill:SetColorTexture(0.80, 0.22, 0.22, 1)
        tint(1, 1, 1, 1)
    end)
    del:SetScript("OnLeave", function()
        del._nucFill:SetColorTexture(uc(M.color.base))
        tint(uc(M.color.textDim))
    end)
    del:SetScript("OnClick", function()
        table.remove(cc.bindings, i)
        fireClickCastingChanged()
        rebuild()
    end)
    return row
end

local function PlayerSpecs()
    local out = {}
    local _, _, classID = UnitClass("player")
    if not classID then return out end
    local info = _G.C_SpecializationInfo
    local getNum = _G.GetNumSpecializationsForClassID or (info and info.GetNumSpecializationsForClassID)
    local getInfo = _G.GetSpecializationInfoForClassID or (info and info.GetSpecializationInfoForClassID)
    if not (getNum and getInfo) then return out end
    for i = 1, getNum(classID) or 0 do
        local id, name = getInfo(classID, i)
        if id then out[#out + 1] = { id = id, name = name or tostring(id) } end
    end
    return out
end

local ccScope = "class"
local ccScopeSet = false
local ccPreset = ""
local ccPresetsOpen = false

local function BuildClickCasting(p)
    for _, child in ipairs({ p:GetChildren() }) do
        child:Hide()
        child:SetParent(nil)
    end
    p._y = -4

    local function rebuild()
        BuildClickCasting(p)
        if scrollChild then scrollChild:SetHeight(math.max(p:GetHeight(), 10)) end
    end

    local cc = N.db.clickCasting
    local _, class = UnitClass("player")
    if type(cc.bySpec) ~= "table" then cc.bySpec = { _list = true } end

    -- First visit: open on the list that is in use (the specialization's own one, if it has one).
    if not ccScopeSet then
        ccScopeSet = true
        local inUse = N.Profiles and N.Profiles.GetSpec and N.Profiles.GetSpec()
        if inUse and type(cc.bySpec[inUse]) == "table" then ccScope = inUse end
    end

    if N.ClickCasting.CliqueLoaded() then
        local cq = N.MakeCard(p, L["CLIQUE_CARD"])
        local warn = CreateFrame("Frame", nil, cq)
        local wt = N.FontString(warn, 11)
        wt:SetPoint("TOPLEFT", warn, "TOPLEFT", 0, 0)
        wt:SetWidth(cq:GetWidth() - 2 * N.CARD_PAD)
        wt:SetJustifyH("LEFT")
        wt:SetTextColor(1, 0.78, 0.25)
        wt:SetText(L["CLIQUE_WARN"])
        warn._rowHeight = wt:GetStringHeight() + 8
        cq:AddRow(warn)
        local useCq = N.MakeCheckbox(cq, L["Use Clique for click-casting"],
            function() return cc.useClique == true end,
            function(v)
                N:Set("clickCasting.useClique", v)
                N.Dialog.Reload(L["CLIQUE_RELOAD"])
            end)
        N.SetTip(useCq, L["Use Clique for click-casting"], L["CLIQUE_TIP"])
        cq:AddRow(useCq)
        p:AddCard(cq)
    end

    local specs = PlayerSpecs()
    local scopeOpts = { { value = "class", text = L["All specializations"] } }
    local valid = ccScope == "class"
    for _, s in ipairs(specs) do
        scopeOpts[#scopeOpts + 1] = { value = s.id, text = s.name }
        if s.id == ccScope then valid = true end
    end
    if not valid then ccScope = "class" end

    local scope = N.MakeCard(p, L["Specialization"])
    scope:AddRow(N.MakeDropdown(scope, L["Bindings for"], scopeOpts,
        function() return ccScope end,
        function(v) ccScope = v; rebuild() end))
    local active = N.Profiles and N.Profiles.GetSpec and N.Profiles.GetSpec()
    if ccScope == "class" and active and type(cc.bySpec[active]) == "table" then
        local warn = CreateFrame("Frame", nil, scope)
        local wt = N.FontString(warn, 11)
        wt:SetPoint("TOPLEFT", warn, "TOPLEFT", 0, 0)
        wt:SetWidth(scope:GetWidth() - 2 * N.CARD_PAD)
        wt:SetJustifyH("LEFT")
        wt:SetTextColor(uc(M.color.textDim))
        wt:SetText(L["CC_CLASS_OVERRIDDEN"])
        warn._rowHeight = wt:GetStringHeight() + 8
        scope:AddRow(warn)
        scope:AddRow(ActionButton(scope, L["CC_EDIT_OWN"], function() ccScope = active; rebuild() end))
    end
    local bindings = cc.byClass[class]
    if ccScope ~= "class" then
        local own = cc.bySpec[ccScope]
        scope:AddRow(N.MakeCheckbox(scope, L["Own bindings for this specialization"],
            function() return type(cc.bySpec[ccScope]) == "table" end,
            function(v)
                if v then
                    cc.bySpec[ccScope] = N.DeepCopy(cc.byClass[class])
                else
                    cc.bySpec[ccScope] = nil
                end
                fireClickCastingChanged()
                rebuild()
            end))
        bindings = own
    end
    scope:AddRow(N.MakeCheckbox(scope, L["Always cast the highest known rank"],
        function() return cc.highestRank end, function(v) N:Set("clickCasting.highestRank", v) end))
    p:AddCard(scope)

    local sr = N.MakeCard(p, L["Smart resurrection"])
    local hasCombatRes = N.ClickCasting.HasCombatRes()
    local srOpts = { { value = "off", text = L["SMARTRES_off"] } }
    if hasCombatRes then
        srOpts[#srOpts + 1] = { value = "normal", text = L["SMARTRES_normal"] }
        srOpts[#srOpts + 1] = { value = "combat", text = L["SMARTRES_combat"] }
    else
        srOpts[#srOpts + 1] = { value = "normal", text = L["Enabled"] }
    end
    sr:AddRow(N.MakeDropdown(sr, L["Smart resurrection"], srOpts,
        function()
            local v = cc.smartRes or "off"
            if v == "combat" and not hasCombatRes then v = "normal" end
            return v
        end,
        function(v) N:Set("clickCasting.smartRes", v) end))
    local srHint = N.FontString(sr, 11)
    srHint:SetPoint("TOPLEFT", sr, "TOPLEFT", N.CARD_PAD, sr._y)
    srHint:SetWidth(sr:GetWidth() - 2 * N.CARD_PAD)
    srHint:SetJustifyH("LEFT")
    srHint:SetTextColor(uc(M.color.textDim))
    srHint:SetText(L["SMARTRES_HINT_CLASSIC"])
    srHint:SetHeight(srHint:GetStringHeight() + 4)
    sr:SetHeight(-sr._y + srHint:GetHeight() + N.CARD_PAD)
    p:AddCard(sr)

    if not bindings then
        local note = N.MakeCard(p, L["Bindings"])
        local fs = N.FontString(note, 11)
        fs:SetPoint("TOPLEFT", note, "TOPLEFT", N.CARD_PAD, note._y)
        fs:SetWidth(note:GetWidth() - 2 * N.CARD_PAD)
        fs:SetJustifyH("LEFT")
        fs:SetTextColor(uc(M.color.textDim))
        fs:SetText(L["CC_SPEC_USES_CLASS"])
        fs:SetHeight(fs:GetStringHeight() + 4)
        note:SetHeight(-note._y + fs:GetHeight() + N.CARD_PAD)
        p:AddCard(note)
        return
    end

    local store = N.db.bindingPresets
    if type(store) ~= "table" then
        store = { _list = true }
        N.db.bindingPresets = store
    end
    local mine = store[class]
    if type(mine) ~= "table" then
        mine = {}
        store[class] = mine
    end
    local presetNames = {}
    for name in pairs(mine) do presetNames[#presetNames + 1] = name end
    table.sort(presetNames)
    local presetOpts = {}
    for _, name in ipairs(presetNames) do presetOpts[#presetOpts + 1] = { value = name, text = name } end
    if #presetOpts == 0 then presetOpts[1] = { value = "", text = L["None"] } end
    if not mine[ccPreset] then ccPreset = presetNames[1] or "" end

    -- Folds on a click on the header; closed to begin with.
    local pre = N.MakeCard(p, L["Presets"])
    local fold = CreateFrame("Button", nil, pre)
    fold:SetPoint("TOPLEFT", pre, "TOPLEFT", 0, 0)
    fold:SetPoint("TOPRIGHT", pre, "TOPRIGHT", 0, 0)
    fold:SetHeight(28)
    local mark = N.FontString(pre, 14)
    mark:SetPoint("RIGHT", pre, "TOPRIGHT", -14, -14)
    mark:SetTextColor(uc(M.color.textDim))
    mark:SetText(ccPresetsOpen and "-" or "+")
    fold:SetScript("OnClick", function()
        ccPresetsOpen = not ccPresetsOpen
        rebuild()
    end)
    if ccPresetsOpen then
    pre:AddRow(N.MakeDropdown(pre, L["Preset"], presetOpts,
        function() return ccPreset end, function(v) ccPreset = v end))
    pre:AddRow(ActionButton(pre, L["Save as preset..."], function()
        N.Dialog.Prompt(L["PRESET_NAME"], ccPreset, function(name)
            name = strtrim(name or "")
            if name == "" then return end
            mine[name] = N.DeepCopy(bindings)
            ccPreset = name
            rebuild()
        end)
    end))
    pre:AddRow(ActionButton(pre, L["Load preset"], function()
        local preset = mine[ccPreset]
        if not preset then return end
        N.Dialog.Confirm(L["PRESET_LOAD_CONFIRM"]:format(ccPreset), function()
            for i = #bindings, 1, -1 do bindings[i] = nil end
            for i, entry in ipairs(N.DeepCopy(preset)) do bindings[i] = entry end
            fireClickCastingChanged()
            rebuild()
        end)
    end))
    pre:AddRow(ActionButton(pre, L["Delete preset"], function()
        if not mine[ccPreset] then return end
        N.Dialog.Confirm(L["PRESET_DELETE_CONFIRM"]:format(ccPreset), function()
            mine[ccPreset] = nil
            rebuild()
        end)
    end))
    end
    p:AddCard(pre)

    local list = N.MakeCard(p, L["Bindings"])
    local head = CreateFrame("Frame", nil, list)
    head._rowHeight = 14
    local function caption(text, x, w)
        local fs = N.FontString(head, 10)
        fs:SetPoint("TOPLEFT", head, "TOPLEFT", x + 2, 0)
        if w then fs:SetWidth(w) end
        fs:SetJustifyH("LEFT")
        fs:SetTextColor(uc(M.color.textDim))
        fs:SetText(text)
    end
    local x = 0
    caption(L["Key"], x, CC_KEY_W); x = x + CC_KEY_W + CC_GAP
    caption(L["Kind"], x, CC_KIND_W); x = x + CC_KIND_W + CC_GAP
    caption(L["Value"], x)
    list:AddRow(head)

    for i, binding in ipairs(bindings) do
        list:AddRow(BuildBindingRow(list, { bindings = bindings }, binding, i, rebuild))
    end

    list:AddRow(ActionButton(list, "+  " .. L["Add Binding"], function()
        table.insert(bindings, { modifier = "none", button = "LeftButton", kind = "none", value = "" })
        fireClickCastingChanged()
        rebuild()
    end))
    p:AddCard(list)
end

local function BuildAbout(p)
    local c = N.MakeCard(p, L["About"])
    local body = N.FontString(c, 12)
    body:SetPoint("TOPLEFT", N.CARD_PAD, -N.CARD_TOP)
    body:SetWidth(c:GetWidth() - 2 * N.CARD_PAD)
    body:SetJustifyH("LEFT")
    body:SetJustifyV("TOP")
    body:SetText(L["ABOUT_BODY"] .. "\n\n" .. L["ABOUT_TRANSLATION"])
    body:SetHeight(body:GetStringHeight() + 4)
    local author = N.FontString(c, 12)
    author:SetPoint("TOPLEFT", body, "BOTTOMLEFT", 0, -12)
    author:SetText(L["Author"] .. ":  |cffffffff" .. N.About.author .. "|r")
    c:SetHeight(N.CARD_TOP + body:GetHeight() + 12 + 16 + N.CARD_PAD)
    p:AddCard(c)

    local links = N.MakeCard(p, L["Links"])
    for _, link in ipairs(N.About.links) do
        local row = CreateFrame("Button", nil, links)
        row._rowHeight = 22
        local dot = links:CreateTexture(nil, "ARTWORK")
        local lc = link.color or M.color.accent
        dot:SetColorTexture(lc[1], lc[2], lc[3], 1)
        local nm = N.FontString(row, 12)
        nm:SetText(link.label)
        local url = N.FontString(row, 11)
        url:SetTextColor(uc(M.color.textDim))
        url:SetText(link.url)
        links:AddRow(row)
        dot:SetPoint("LEFT", row, "LEFT", 0, 0)
        dot:SetSize(8, 8)
        nm:SetPoint("LEFT", dot, "RIGHT", 8, 0)
        url:SetPoint("LEFT", nm, "RIGHT", 12, 0)
        row:SetScript("OnEnter", function() nm:SetTextColor(uc(M.color.accentBright)) end)
        row:SetScript("OnLeave", function() nm:SetTextColor(uc(M.color.text)) end)
        row:SetScript("OnClick", function() N.ShowLinkPopup(link.label, link.url) end)
        if not link.color then
            N.OnRecolor(function() dot:SetColorTexture(M.color.accent[1], M.color.accent[2], M.color.accent[3], 1) end)
        end
    end
    p:AddCard(links)

    local sup = N.MakeCard(p, L["Supporters"])
    sup:AddRow(N.Supporters.MakeButton(sup))
    p:AddCard(sup)
end

-- Entries from 2.0.0 on can be tables { text = "...", go = { tab, sub, card } }: a click opens that setting.
local GoToSetting

local function FillChangelog(c, entries, onGo)
    local HEAD_COLOR = { New = "ff7bd88f", Performance = "ffe6b450", Fixes = "ffe06c75" }
    local width = c:GetWidth() - 2 * N.CARD_PAD
    local y = -N.CARD_TOP
    -- One text per entry and no line spacing: the measured height is then exact, long lists do not drift.
    local function add(size, text, gap)
        y = y - (gap or 0)
        local top = y
        local fs = N.FontString(c, size)
        fs:SetPoint("TOPLEFT", N.CARD_PAD, y)
        fs:SetWidth(width)
        fs:SetJustifyH("LEFT")
        fs:SetSpacing(0)
        fs:SetText(text)
        y = y - fs:GetStringHeight()
        return fs, top
    end
    for _, entry in ipairs(entries) do
        add(15, string.format("|cff61aef7%s|r  |cff8a8a8a%s|r", entry.version, entry.date), 10)
        for _, note in ipairs(entry.notes) do
            local text, target = note, nil
            if type(note) == "table" then text, target = note.text, note.go end
            if text:sub(1, 3) == "## " then
                local name = text:sub(4)
                add(14, "|c" .. (HEAD_COLOR[name] or "ffc8cdd6") .. name .. "|r", 10)
            elseif target then
                local fs, top = add(12, "   \194\183 " .. text .. "  |cff61aef7>|r", 5)
                local r, g, b = fs:GetTextColor()
                local btn = CreateFrame("Button", nil, c)
                btn:SetPoint("TOPLEFT", c, "TOPLEFT", N.CARD_PAD, top)
                btn:SetSize(width, math.max(fs:GetStringHeight(), 12))
                btn:SetScript("OnEnter", function() fs:SetTextColor(uc(M.color.accentBright)) end)
                btn:SetScript("OnLeave", function() fs:SetTextColor(r, g, b) end)
                btn:SetScript("OnClick", function()
                    if onGo then onGo() end
                    if GoToSetting then GoToSetting(target) end
                end)
            else
                add(12, "   \194\183 " .. text, 5)
            end
        end
    end
    c:SetHeight(-y + N.CARD_PAD)
end

local function BuildChangelog(p)
    local c = N.MakeCard(p, L["Changelog"])
    FillChangelog(c, N.Changelog)
    p:AddCard(c)
end

local function BuildStub(p, name)
    local c = N.MakeCard(p, name)
    local t = N.FontString(c, 12)
    t:SetPoint("TOPLEFT", N.CARD_PAD, -N.CARD_TOP)
    t:SetWidth(c:GetWidth() - 2 * N.CARD_PAD)
    t:SetJustifyH("LEFT")
    t:SetTextColor(uc(M.color.textDim))
    t:SetText(L["STUB_BODY"])
    t:SetHeight(t:GetStringHeight() + 4)
    c:SetHeight(N.CARD_TOP + t:GetHeight() + N.CARD_PAD)
    p:AddCard(c)
end

local SP_TEXT = { target = "SP_target", targettarget = "SP_targettarget", focus = "SP_focus" }
local function SpotlightText(e)
    if e.type == "role" then return L[e.value == "HEALER" and "SP_healers" or "SP_tanks"] end
    if e.type == "name" then return L["SP_name"] .. ": " .. tostring(e.value) end
    return L[SP_TEXT[e.type] or "SP_target"]
end

local function BuildSpotlight(p)
    for _, child in ipairs({ p:GetChildren() }) do
        child:Hide()
        child:SetParent(nil)
    end
    p._y = -4

    local cfg = N.db.spotlight
    local function rebuild()
        BuildSpotlight(p)
        if scrollChild then scrollChild:SetHeight(math.max(p:GetHeight(), 10) + 8) end
    end
    local function copyList()
        local t = {}
        for i, e in ipairs(cfg.units or {}) do t[i] = N.DeepCopy(e) end
        return t
    end
    local function save(list)
        list._list = true
        N:Set("spotlight.units", list)
        rebuild()
    end
    local function add(entry)
        local list = copyList()
        if #list >= N.SPOTLIGHT_MAX then return end
        list[#list + 1] = entry
        save(list)
    end

    local c = N.MakeCard(p, L["Spotlight Frame"])
    c:AddRow(N.MakeCheckbox(c, L["Enabled"],
        function() return cfg.enabled end, function(v) N:Set("spotlight.enabled", v) end))
    local hint = N.FontString(c, 11)
    hint:SetPoint("TOPLEFT", c, "TOPLEFT", N.CARD_PAD, c._y)
    hint:SetWidth(c:GetWidth() - 2 * N.CARD_PAD)
    hint:SetJustifyH("LEFT")
    hint:SetTextColor(uc(M.color.textDim))
    hint:SetText(L["SPOTLIGHT_HINT"])
    hint:SetHeight(hint:GetStringHeight() + 4)
    c:SetHeight(-c._y + hint:GetHeight() + N.CARD_PAD)
    p:AddCard(c)

    local lc = N.MakeCard(p, L["Spotlight units"])
    for i, e in ipairs(cfg.units or {}) do
        local row = CreateFrame("Frame", nil, lc)
        row._rowHeight = 26
        local fs = N.FontString(row, 12)
        fs:SetPoint("LEFT", row, "LEFT", 0, 0)
        fs:SetText(i .. ".  " .. SpotlightText(e))
        local del = CreateFrame("Button", nil, row)
        del:SetSize(24, 22)
        del:SetPoint("RIGHT", row, "RIGHT", 0, 0)
        N.SkinRound(del, M.color.base, M.color.line, true)
        local tint = N.MakeCross(del, 9, 2)
        tint(uc(M.color.textDim))
        del:SetScript("OnEnter", function()
            del._nucFill:SetColorTexture(0.80, 0.22, 0.22, 1)
            tint(1, 1, 1, 1)
        end)
        del:SetScript("OnLeave", function()
            del._nucFill:SetColorTexture(uc(M.color.base))
            tint(uc(M.color.textDim))
        end)
        del:SetScript("OnClick", function()
            local list = copyList()
            table.remove(list, i)
            save(list)
        end)
        local count = #(cfg.units or {})
        for step, dir in ipairs({ 1, -1 }) do
            local mv = CreateFrame("Button", nil, row)
            mv:SetSize(22, 22)
            mv:SetPoint("RIGHT", row, "RIGHT", -(24 + 4) - (step - 1) * 24, 0)
            local to = i + (dir == 1 and 1 or -1)
            local ok = to >= 1 and to <= count
            local tex = mv:CreateTexture(nil, "ARTWORK")
            tex:SetAllPoints()
            tex:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
            if dir == -1 then tex:SetTexture("Interface\\Buttons\\Arrow-Up-Up") end
            tex:SetDesaturated(not ok)
            mv:SetAlpha(ok and 1 or 0.35)
            mv:SetScript("OnClick", function()
                if not ok then return end
                local list = copyList()
                list[i], list[to] = list[to], list[i]
                save(list)
            end)
        end
        lc:AddRow(row)
    end
    if #(cfg.units or {}) == 0 then
        local none = N.FontString(lc, 11)
        none:SetPoint("TOPLEFT", lc, "TOPLEFT", N.CARD_PAD, lc._y)
        none:SetTextColor(uc(M.color.textDim))
        none:SetText(L["SP_none"])
        lc:SetHeight(-lc._y + none:GetStringHeight() + N.CARD_PAD)
    end
    p:AddCard(lc)

    local ac = N.MakeCard(p, L["Add to spotlight"])
    ac:AddRow(ActionButton(ac, "+  " .. L["SP_tanks"], function() add({ type = "role", value = "TANK" }) end))
    ac:AddRow(ActionButton(ac, "+  " .. L["SP_healers"], function() add({ type = "role", value = "HEALER" }) end))
    ac:AddRow(ActionButton(ac, "+  " .. L["SP_target"], function() add({ type = "target" }) end))
    ac:AddRow(ActionButton(ac, "+  " .. L["SP_target_name"], function()
        local name, realm = UnitName("target")
        if not name or N.IsSecret(name) then return end
        if realm and realm ~= "" then name = name .. "-" .. realm end
        add({ type = "name", value = name })
    end))
    ac:AddRow(ActionButton(ac, "+  " .. L["SP_targettarget"], function() add({ type = "targettarget" }) end))
    ac:AddRow(ActionButton(ac, "+  " .. L["SP_focus"], function() add({ type = "focus" }) end))
    ac:AddRow(N.MakeTextInput(ac, L["SP_name_add"],
        function() return "" end,
        function(v)
            v = strtrim(v or "")
            if v ~= "" then add({ type = "name", value = v }) end
        end))
    p:AddCard(ac)
end


local TABS

local function BuildTabModel()
    local indicatorSubs = {}
    for _, meta in ipairs(N.Indicators.builtins) do
        indicatorSubs[#indicatorSubs + 1] = {
            id = meta.name, label = L[meta.label], perMode = true,
            build = function(p, mode) BuildIndicator(p, mode, meta) end,
            enabledCheck = function() return N.db[N:Mode()].indicators[meta.name].enabled end,
        }
    end
    for _, kind in ipairs({ "buffs", "debuffs", "debuffs2", "debuffs3", "debuffs4", "dispels", "defensives", "externals", "defext", "offensives", "crowdControls" }) do
        indicatorSubs[#indicatorSubs + 1] = {
            id = kind, label = L[AURA_TITLES[kind]], perMode = true,
            build = function(p, mode) BuildAuras(p, mode, kind) end,
            enabledCheck = function() return N.db[N:Mode()].auras[kind].enabled end,
        }
    end
    indicatorSubs[#indicatorSubs + 1] = {
        id = "targetedSpellBars", label = L["Targeted Spell Bars"],
        build = function(p) BuildTargetedSpellBars(p) end,
        enabledCheck = function() return N.db.targetedSpellBars.enabled end,
    }
    indicatorSubs[#indicatorSubs + 1] = {
        id = "actions", label = L["Actions"],
        build = function(p) BuildActions(p) end,
        enabledCheck = function() return N.db.actions.enabled end,
    }
    indicatorSubs[#indicatorSubs + 1] = {
        id = "auraSounds", label = L["Aura sounds"],
        build = function(p) BuildAuraSounds(p) end,
        enabledCheck = function() return N.db.auraSounds.enabled end,
    }

    local function stub(name)
        return { { id = "overview", label = L["Overview"],
                  build = function(p) BuildStub(p, name) end } }
    end

    TABS = {
        { id = "general", label = L["General"], flow = true, subs = {
            { id = "allprofiles", label = L["General"],
              build = function(p)
                  p:AddSection(L["SECTION_ALL_PROFILES"])
                  BuildInterface(p)
                  BuildProfileScope(p)
              end },
            { id = "overview", label = L["Overview"], perMode = true,
              build = function(p, mode)
                  p:AddSection(L["SECTION_PER_PROFILE"])
                  BuildGeneralOverview(p, mode)
                  BuildTooltip(p)
              end },
        } },
        { id = "appearance", label = L["Appearance"], flow = true, subs = {
            { id = "layout", label = L["Layout"], perMode = true,
              build = function(p, mode) BuildLayout(p, mode) end },
            { id = "range", label = L["Range"], perMode = true,
              build = function(p, mode) BuildRange(p, mode) end },
            { id = "color", label = L["Color"], perMode = true,
              build = function(p, mode) BuildColor(p, mode) end },
        } },
        { id = "position", label = L["Position"], flow = true, subs = {
            { id = "position", label = L["Position"], perMode = true,
              build = function(p, mode) BuildFramePosition(p, mode) end },
            { id = "handles", label = L["Move handles"], build = function(p) BuildPosition(p) end },
        } },
        { id = "indicators", label = L["Indicators"], subs = indicatorSubs },
        { id = "clickcasting", label = L["Click-Casting"], flow = "single", subs = {
            { id = "bindings", label = L["Click-Casting"], build = BuildClickCasting },
        } },
        { id = "spotlight", label = L["Spotlight"], flow = "single", subs = {
            { id = "units", label = L["Spotlight"], build = function(p) BuildSpotlight(p) end,
              enabledCheck = function() return N.db.spotlight.enabled end },
        } },
        { id = "utilities", label = L["Utilities"], flow = "single", subs = {
            { id = "position", label = L["Position"], build = BuildToolsPosition },
            { id = "readyPull", label = L["Ready & Pull"], build = function(p) ToolGroup(p, "readyPull", L["Ready & Pull"], function() BuildTools(p, "readyPull") end) end,
              enabledCheck = function() return N.db.tools.readyPull.enabled end },
            { id = "battleRes", label = L["Battle Res"], build = function(p) ToolGroup(p, "battleRes", L["Battle Res"], function() BuildTools(p, "battleRes") end) end,
              enabledCheck = function() return N.db.tools.battleRes.enabled end },
            { id = "marks", label = L["Marks"], build = function(p) ToolGroup(p, "marks", L["Marks"], function() BuildTools(p, "marks") end) end,
              enabledCheck = function() return N.db.tools.marks.enabled end },
            { id = "buffTracker", label = L["Buff Tracker"], build = function(p) ToolGroup(p, "buffTracker", L["Buff Tracker"], function() BuildTools(p, "buffTracker") end) end,
              enabledCheck = function() return N.db.tools.buffTracker.enabled end },
            { id = "buffReminder", label = L["Buff Reminder"], build = function(p) ToolGroup(p, "buffReminder", L["Buff Reminder"], function() BuildTools(p, "buffReminder") end) end,
              enabledCheck = function() return N.db.tools.buffReminder.enabled end },
            { id = "deathReport", label = L["Death Report"], build = function(p) ToolGroup(p, "deathReport", L["Death Report"], function() BuildTools(p, "deathReport") end) end,
              enabledCheck = function() return N.db.tools.deathReport.enabled end },
        } },
        { id = "profile", label = L["Profile"], flow = "single", subs = {
            { id = "profile", label = L["Profile"], build = function(p) N.BuildProfilePanel(p) end },
        } },
        { id = "about", label = L["About"], flow = "single", subs = {
            { id = "about", label = L["About"], build = BuildAbout },
            { id = "changelog", label = L["Changelog"], build = BuildChangelog },
        } },
    }
end

local function FindTab(id)
    for _, t in ipairs(TABS) do if t.id == id then return t end end
end

local function SyncCustomSubs()
    local tab = FindTab("indicators")
    local subs = tab.subs
    for i = #subs, 1, -1 do
        if subs[i].custom or subs[i].action then table.remove(subs, i) end
    end
    local mode = N:Mode()
    local live = {}
    for _, e in ipairs(N.db[mode].customIndicators or {}) do
        local id = e.id
        live["custom:" .. id] = true
        subs[#subs + 1] = {
            id = "custom:" .. id, label = e.name, custom = true, perMode = true, glyph = e.type, customId = id,
            build = function(p, m) BuildCustom(p, m, id) end,
            enabledCheck = function()
                local _, en = customEntryIndex(mode, id)
                return en and en.enabled
            end,
        }
    end
    subs[#subs + 1] = {
        id = "__new", label = "+  " .. L["New indicator"], action = true,
        onClick = function() N.ShowNewCustomIndicator() end,
    }
    for key, panel in pairs(panelCache) do
        local cid = key:match("^indicators/(custom:[^/]+)")
        if cid and not live[cid] then
            if panel.previewHost then panel.previewHost:Hide(); panel.previewHost:SetParent(nil) end
            panel:Hide()
            panel:SetParent(nil)
            panelCache[key] = nil
            searchIndex[key] = nil
        end
    end
end

local function HasSub(tab, id)
    for _, s in ipairs(tab.subs) do if s.id == id and not s.action then return true end end
end

-- Frames are never freed: built pages are cached per profile (cacheStash).
local cacheStash, cachedProfile, cachedGen = {}, nil, nil
local function noteCacheOwner()
    if not cachedProfile then
        cachedProfile = N.Profiles.Current()
        cachedGen = N.Profiles.Generation(cachedProfile)
    end
end

local function GetPanel(tabId, sub)
    noteCacheOwner()
    local key = tabId .. "/" .. sub.id .. (sub.perMode and ("/" .. N:Mode()) or "")
    local p = panelCache[key]
    if not p then
        p = NewPanel()
        local ctx = { key = key, tab = tabId, sub = sub.id, mode = sub.perMode and N:Mode() or nil, list = {} }
        searchIndex[key] = ctx
        searchCtx = ctx
        local ok, err = pcall(sub.build, p, N:Mode())
        searchCtx = nil
        if not ok then error(err, 0) end
        panelCache[key] = p
    end
    return p
end

local function GetFlowPanel(tab)
    noteCacheOwner()
    local perMode = false
    for _, s in ipairs(tab.subs) do if s.perMode then perMode = true break end end
    local key = tab.id .. "/flow" .. (perMode and ("/" .. N:Mode()) or "")
    local p = panelCache[key]
    if not p then
        p = NewPanel(tab.flow == true)
        for _, s in ipairs(tab.subs) do
            local ctx = { key = key .. "#" .. s.id, tab = tab.id, sub = s.id, mode = s.perMode and N:Mode() or nil, list = {} }
            searchIndex[ctx.key] = ctx
            searchCtx = ctx
            local ok, err = pcall(s.build, p, N:Mode())
            searchCtx = nil
            if not ok then
                N:Print(("Options: the block %s failed to build: %s"):format(tostring(s.id), tostring(err)))
                if geterrorhandler then geterrorhandler()(err) end
            end
        end
        panelCache[key] = p
    end
    return p
end


local sideHost

-- Appearance tab: example frames beside the window.
local function ShowSidePreview(tabId)
    if sideHost then sideHost:Hide() end
    if tabId ~= "appearance" or not (N.Preview and N.Preview.CreateSide) then return end
    sideHost = sideHost or N.Preview.CreateSide(window)
    sideHost:ClearAllPoints()
    sideHost:Show()
    local wScale = window:GetScale() or 1
    local right, uiRight = window:GetRight(), UIParent:GetRight()
    local spare = right and uiRight and (uiRight * UIParent:GetEffectiveScale()
        - right * window:GetEffectiveScale()) or 0
    if spare < sideHost:GetWidth() * sideHost:GetEffectiveScale() + 12 then
        sideHost:SetPoint("TOPRIGHT", window, "TOPLEFT", -6 * wScale, -BODY_TOP * wScale)
    else
        sideHost:SetPoint("TOPLEFT", window, "TOPRIGHT", 6 * wScale, -BODY_TOP * wScale)
    end
end

local function HidePreviews()
    for _, p in pairs(panelCache) do
        if p.previewHost then p.previewHost:Hide() end
    end
    if sideHost then sideHost:Hide() end
end

local function SelectSub(tabId, subId)
    local tab = FindTab(tabId)
    for _, p in pairs(panelCache) do p:Hide() end
    HidePreviews()

    local shown
    for _, sub in ipairs(tab.subs) do
        if not sub.action then
            local p = GetPanel(tabId, sub)
            local on = sub.id == subId
            p:SetShown(on)
            if on then shown = p end
        end
    end
    if not shown then return end
    for _, b in ipairs(subNavPool) do
        if b:IsShown() then b:SetActiveState(b.subId == subId) end
    end
    activeSub = subId
    lastSubOf[tabId] = subId

    local top = BODY_TOP
    local host = shown.previewHost
    if host then
        host:SetParent(window)
        host:ClearAllPoints()
        host:SetPoint("TOPLEFT", window, "TOPLEFT", RAIL_W + 16 + 2, -BODY_TOP)
        host:SetPoint("TOPRIGHT", window, "TOPRIGHT", -16 - 2, -BODY_TOP)
        host:Show()
        top = BODY_TOP + host:GetHeight() + 10
    end
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", window, "TOPLEFT", RAIL_W + 16, -top)
    scroll:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -16, MODEBAR + 10)

    scrollChild:SetHeight(math.max(shown:GetHeight(), 10) + 8)
    if scroll.SetOffset then scroll.SetOffset(0) end
end

-- Type glyphs: {x, y, w, h, alpha} in screen pixels on a 20x20 grid, y from the top.
local GLYPHS = {
    icon    = { {2,2,16,2}, {2,16,16,2}, {2,4,2,12}, {16,4,2,12}, {7,7,6,6} },
    icons   = { {0,7,6,6}, {7,7,6,6}, {14,7,6,6} },
    text    = { {3,3,14,3}, {8,6,4,11} },
    rect    = { {3,3,14,14} },
    color   = { {3,3,14,14, 0.35}, {3,3,9,14, 0.6}, {3,3,4,14} },
    bar     = { {1,5,18,2}, {1,13,18,2}, {1,7,2,6}, {17,7,2,6}, {4,8,9,4} },
    border  = { {2,2,16,3}, {2,15,16,3}, {2,5,3,10}, {15,5,3,10} },
    overlay = { {3,3,14,14, 0.35}, {3,10,14,7} },
    glow    = { {7,7,6,6}, {9,1,2,4}, {9,15,2,4}, {1,9,4,2}, {15,9,4,2},
                {3,3,2,2, 0.6}, {15,3,2,2, 0.6}, {3,15,2,2, 0.6}, {15,15,2,2, 0.6} },
}

-- One screen pixel in the units of this frame.
local function pixelUnit(frame)
    local PU = _G.PixelUtil
    local scale = frame:GetEffectiveScale()
    if PU and PU.GetPixelToUIUnitFactor and scale and scale > 0 then
        return PU.GetPixelToUIUnitFactor() / scale
    end
    return 1
end

local function SetNavGlyph(b, kind, rowHeight)
    local shape = kind and GLYPHS[kind]
    local glyph = b.glyph
    if not shape then
        glyph:Hide()
        return false
    end
    local px = pixelUnit(glyph)
    glyph:SetSize(20 * px, 20 * px)
    glyph:ClearAllPoints()
    glyph:SetPoint("TOPRIGHT", b, "TOPRIGHT", -8, -math.floor(((rowHeight or 26) / px - 20) / 2) * px)
    for i, r in ipairs(shape) do
        local t = glyph.parts[i]
        if not t then
            t = glyph:CreateTexture(nil, "ARTWORK")
            t:SetTexture(M.flat)
            glyph.parts[i] = t
        end
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", glyph, "TOPLEFT", r[1] * px, -r[2] * px)
        t:SetSize(r[3] * px, r[4] * px)
        t._alpha = r[5] or 1
        t:Show()
    end
    for i = #shape + 1, #glyph.parts do glyph.parts[i]:Hide() end
    glyph:Show()
    b.Repaint()
    return true
end

local function MakeNavItem(parent)
    local b = CreateFrame("Button", nil, parent)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    local function pill(color)
        local t = b:CreateTexture(nil, "BACKGROUND")
        t:SetTexture(M.tex.roundSm)
        if t.SetTextureSliceMargins then t:SetTextureSliceMargins(5, 5, 5, 5) end
        t:SetPoint("TOPLEFT", 0, -1)
        t:SetPoint("BOTTOMRIGHT", 0, 1)
        t:SetVertexColor(uc(color))
        t:Hide()
        return t
    end
    local wash = pill(M.color.itemHover)
    local tint = pill(M.color.tabTint)
    local accentBg = pill(M.color.accentDim)
    b.accentBg = accentBg

    local glyph = CreateFrame("Frame", nil, b)
    glyph:SetSize(20, 20)
    glyph:SetPoint("RIGHT", b, "RIGHT", -8, 0)
    glyph.parts = {}
    glyph:Hide()
    b.glyph = glyph

    -- Pins the entry to the top of the list; shown on hover and while pinned.
    local star = CreateFrame("Button", nil, b)
    star:SetSize(18, 18)
    star:SetPoint("RIGHT", b, "RIGHT", -6, 0)
    local mark = star:CreateTexture(nil, "OVERLAY")
    mark:SetTexture(M.tex.star)
    mark:SetSize(14, 14)
    mark:SetPoint("CENTER")
    b.star = star
    function b.starColor()
        local c = b._fav and { 1, 0.82, 0.25 } or M.color.textDim
        mark:SetVertexColor(c[1], c[2], c[3], 1)
    end
    N.SetTip(star, function() return L[b._fav and "NAV_UNPIN" or "NAV_PIN"] end, nil)
    star:HookScript("OnEnter", function() b._hover = true; b.Repaint() end)
    star:HookScript("OnLeave", function() b._hover = b:IsMouseOver() and true or false; b.Repaint() end)

    b.label = N.FontString(b, 12)
    b.label:SetPoint("LEFT", 12, 0)
    b.label:SetPoint("RIGHT", -6, 0)
    b.label:SetJustifyH("LEFT")
    b.label:SetWordWrap(false)
    b.label:SetTextColor(uc(M.color.textDim))

    b.typeText = N.FontString(b, 10)
    b.typeText:SetJustifyH("LEFT")
    b.typeText:SetWordWrap(false)
    b.typeText:SetTextColor(uc(M.color.textDim))
    b.typeText:Hide()

    b._active = false
    local function paint()
        tint:SetShown(b._active)
        wash:SetShown(b._hover and not b._active)
        accentBg:SetShown(b.isAction and true or false)
        -- Stays shown but transparent: a hidden star could not take the mouse that just left the row.
        star:SetShown(not b.isAction)
        star:SetAlpha(((b._hover or b._fav) and 1) or 0)
        local c = (b.isAction or b._active) and M.color.accentBright
            or (b._hover and M.color.text or M.color.textDim)
        b.label:SetTextColor(uc(c))
        for _, t in ipairs(glyph.parts) do
            local col = b._active and M.color.accentBright or (b._hover and M.color.text or M.color.textDim)
            t:SetVertexColor(col[1], col[2], col[3], t._alpha or 1)
        end
    end
    b.Repaint = paint
    b:HookScript("OnEnter", function() b._hover = true; paint() end)
    b:HookScript("OnLeave", function() b._hover = false; paint() end)
    function b:SetActiveState(on) b._active = on and true or false; paint() end
    paint()

    N.OnRecolor(function()
        tint:SetVertexColor(uc(M.color.tabTint))
        paint()
    end)

    return b
end

local function refreshNavDim(b)
    b:SetAlpha((not b.enabledCheck or b.enabledCheck()) and 1 or 0.45)
end

-- Custom indicators get two lines: the name and, below it, the kind of indicator.
local ROW_H, CUSTOM_ROW_H = 26, 34

-- The side list of a tab: the Indicators tab can be filtered, searched and have entries pinned to the top.
local navQuery = ""
local navKeep = false -- keeps the open entry in the list while it is switched on or off
local function NavView(tab)
    if tab.id ~= "indicators" then return tab.subs end
    local fav = N.db.indicatorFav or {}
    local mode = N.db.indicatorFilter or "all"
    local pinned, rest, actions = {}, {}, {}
    for _, sub in ipairs(tab.subs) do
        if sub.action then
            actions[#actions + 1] = sub
        else
            local on = (not sub.enabledCheck) or sub.enabledCheck()
            local show = mode == "all" or (mode == "on" and on) or (mode == "off" and not on) or (navKeep and sub.id == activeSub)
            if show and navQuery ~= "" then
                show = (tostring(sub.label):lower():find(navQuery, 1, true)) ~= nil
            end
            if show then
                local into = fav[sub.id] and pinned or rest
                into[#into + 1] = sub
            end
        end
    end
    for _, sub in ipairs(rest) do pinned[#pinned + 1] = sub end
    for _, sub in ipairs(actions) do pinned[#pinned + 1] = sub end
    return pinned
end

local navBuiltFor
local function BuildSubNav(tab)
    for _, b in ipairs(subNavPool) do b:Hide() end
    local y = -8
    local keep = (navBuiltFor == tab.id) and railScroll:GetVerticalScroll() or 0
    navBuiltFor = tab.id
    local total = 16
    local view = NavView(tab)
    for _, sub in ipairs(view) do total = total + (sub.custom and CUSTOM_ROW_H or ROW_H) end
    railChild:SetHeight(total)
    railScroll.SetOffset(keep)
    for i, sub in ipairs(view) do
        local b = subNavPool[i]
        if not b then
            b = MakeNavItem(railChild)
            subNavPool[i] = b
        end
        local h = sub.custom and CUSTOM_ROW_H or ROW_H
        b:SetHeight(h)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 6, y)
        b:SetPoint("TOPRIGHT", -6, y)
        b.subId = sub.id
        b.label:SetText(sub.label)
        b.isAction = sub.action and true or false
        local hasGlyph = SetNavGlyph(b, sub.glyph, h)
        local right = hasGlyph and -56 or -26
        b.label:ClearAllPoints()
        b.typeText:ClearAllPoints()
        if sub.custom then
            b.label:SetPoint("TOPLEFT", b, "TOPLEFT", 12, -5)
            b.label:SetPoint("TOPRIGHT", b, "TOPRIGHT", right, -5)
            b.typeText:SetPoint("TOPLEFT", b, "TOPLEFT", 12, -19)
            b.typeText:SetPoint("TOPRIGHT", b, "TOPRIGHT", right, -19)
            b.typeText:SetText(L["CI_TYPE_" .. tostring(sub.glyph)] or "")
            b.typeText:Show()
        else
            b.label:SetPoint("LEFT", b, "LEFT", 12, 0)
            b.label:SetPoint("RIGHT", b, "RIGHT", right, 0)
            b.typeText:Hide()
        end
        b.Repaint()
        b.enabledCheck = sub.enabledCheck
        b._fav = (N.db.indicatorFav or {})[sub.id] == true
        b.starColor()
        b.star:ClearAllPoints()
        b.star:SetPoint("RIGHT", b, "RIGHT", hasGlyph and -34 or -6, 0)
        b.star:SetScript("OnClick", function()
            local favs = N.db.indicatorFav
            if type(favs) ~= "table" then favs = { _list = true }; N.db.indicatorFav = favs end
            favs[sub.id] = (not favs[sub.id]) or nil
            BuildSubNav(tab)
        end)
        b.Repaint()
        b:SetScript("OnClick", function(_, button)
            if button == "RightButton" then
                if sub.custom then
                    N.Dialog.Confirm(L["CI_DELETE_CONFIRM"]:format(sub.label), function()
                        N.DeleteCustomIndicator(N:Mode(), sub.customId)
                    end)
                end
            elseif sub.action then
                sub.onClick()
            else
                SelectSub(tab.id, sub.id)
            end
        end)
        b:Show()
        refreshNavDim(b)
        y = y - h
    end
end

local function RefreshSubNavDim()
    for _, b in ipairs(subNavPool) do
        if b:IsShown() then refreshNavDim(b) end
    end
end
N:On("NUCLEUS_SETTING_CHANGED", function(_, _, path)
    if path and (path:find("%.indicators%.") or path:find("%.auras%.") or path:find("%.customIndicators") or path:find("^targetedSpellBars%.enabled") or path:find("^actions%.enabled") or path:find("^auraSounds%.enabled")) then
        RefreshSubNavDim()
        if path:find("%.enabled$") and (N.db.indicatorFilter or "all") ~= "all"
            and activeTab == "indicators" and window and window:IsShown() then
            navKeep = true
            BuildSubNav(FindTab("indicators"))
            navKeep = false
        end
    end
end)
N:On("NUCLEUS_EDIT_MODE", RefreshSubNavDim)

local function SelectTab(tabId)
    local tab = FindTab(tabId)
    HidePreviews()
    if tabId ~= "about" and N.Supporters then N.Supporters.Hide() end
    activeTab = tabId
    ShowSidePreview(tabId)
    for _, b in ipairs(topTabButtons) do
        b:SetActiveState(b.tabId == tabId)
    end

    local railed = not tab.flow
    N.CONTENT_WIDTH = railed and RAIL_CW or FLOW_CW
    CONTENT_W = N.CONTENT_WIDTH
    if subnavHost then subnavHost:SetShown(railed) end
    if vHair then vHair:SetShown(railed) end
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", window, "TOPLEFT", (railed and RAIL_W or 0) + 16, -BODY_TOP)
    scroll:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -16, MODEBAR + 10)
    scrollChild:SetWidth(N.CONTENT_WIDTH)

    if railed then
        if tabId == "indicators" then SyncCustomSubs() end
        BuildSubNav(tab)
        local want = lastSubOf[tabId]
        if not (want and HasSub(tab, want)) then want = tab.subs[1].id end
        SelectSub(tabId, want)
    else
        for _, b in ipairs(subNavPool) do b:Hide() end
        for _, p in pairs(panelCache) do p:Hide() end
        local p = GetFlowPanel(tab)
        p:Show()
        scrollChild:SetHeight(math.max(p:GetHeight(), 10) + 8)
        if scroll.SetOffset then scroll.SetOffset(0) end
        activeSub = nil
    end
end

function N.RefreshCustomRail()
    local tab = FindTab("indicators")
    SyncCustomSubs()
    if window and window:IsShown() and activeTab == "indicators" then BuildSubNav(tab) end
end

function N.OpenCustomIndicator(id)
    SyncCustomSubs()
    lastSubOf["indicators"] = "custom:" .. id
    SelectTab("indicators")
end

function N.DeleteCustomIndicator(mode, id)
    local list = N.db[mode].customIndicators
    local idx = customEntryIndex(mode, id)
    if not idx then return end
    table.remove(list, idx)
    N:Fire("NUCLEUS_SETTING_CHANGED", mode, mode .. ".customIndicators")
    lastSubOf["indicators"] = nil
    SyncCustomSubs()
    if window and window:IsShown() then SelectTab("indicators") end
end

function N.OptionsResize(p)
    if scrollChild and p:IsShown() then
        scrollChild:SetHeight(math.max(p:GetHeight(), 10) + 8)
    end
end

local function disposePanels(panels)
    for key, p in pairs(panels) do
        if not key:find("^profile/") then
            if p.previewHost then p.previewHost:Hide(); p.previewHost:SetParent(nil) end
            p:Hide()
            p:SetParent(nil)
        end
    end
end

-- Drops the built pages whose cache key starts with prefix (they are rebuilt when visited again).
function N.OptionsDropPanels(prefix)
    local droppedShown
    for key, p in pairs(panelCache) do
        if key:sub(1, #prefix) == prefix then
            if p:IsShown() then droppedShown = true end
            if p.previewHost then p.previewHost:Hide(); p.previewHost:SetParent(nil) end
            p:Hide()
            p:SetParent(nil)
            panelCache[key] = nil
        end
    end
    for key in pairs(searchIndex) do
        if key:sub(1, #prefix) == prefix then searchIndex[key] = nil end
    end
    indexedMode = nil
    -- If the open page was dropped, rebuild it right away or the window goes blank.
    if droppedShown and window and window:IsShown() and activeTab then SelectTab(activeTab) end
end

-- Pages keep the tables they were built from; replaced tables (new generation) drop the set.
N:On("NUCLEUS_PROFILE_CHANGED", function()
    local P = N.Profiles
    local cur = P.Current()
    local gen = P.Generation(cur)
    local sharedPanels, sharedIndex = {}, {}
    for key, p in pairs(panelCache) do
        if key:find("^profile/") then sharedPanels[key] = p end
    end
    for key, ctx in pairs(searchIndex) do
        if key:find("^profile/") then sharedIndex[key] = ctx end
    end
    if cachedProfile and cachedProfile ~= cur then
        for _, p in pairs(panelCache) do p:Hide() end
        for key in pairs(sharedPanels) do panelCache[key] = nil end
        for key in pairs(sharedIndex) do searchIndex[key] = nil end
        cacheStash[cachedProfile] = { panels = panelCache, index = searchIndex, gen = cachedGen, mode = indexedMode }
        local saved = cacheStash[cur]
        cacheStash[cur] = nil
        if saved and saved.gen == gen then
            panelCache, searchIndex, indexedMode = saved.panels, saved.index, saved.mode
        else
            if saved then disposePanels(saved.panels) end
            panelCache, searchIndex, indexedMode = {}, {}, nil
        end
    elseif cachedProfile and cachedGen ~= gen then
        disposePanels(panelCache)
        panelCache, searchIndex, indexedMode = {}, {}, nil
    end
    for key, p in pairs(sharedPanels) do panelCache[key] = p end
    for key, ctx in pairs(sharedIndex) do searchIndex[key] = ctx end
    cachedProfile, cachedGen = cur, gen
    for id in pairs(cacheStash) do
        if not P.Exists(id) then
            disposePanels(cacheStash[id].panels)
            cacheStash[id] = nil
        end
    end
    if window and window:IsShown() and activeTab then SelectTab(activeTab) end
end)

local RefreshMode
RefreshMode = function()
    local mode = N:Mode()
    for _, b in ipairs(modeButtons) do
        b:SetActiveState(b.mode == mode or (b.mode == "pets" and N.PET_KEYS[mode] == true))
    end
    if modeLabel then
        modeLabel:SetText(L[MODE_TITLES[mode] or "Party Frames"])
    end
    if activeTab then SelectTab(activeTab) end
end
N.RefreshMode = RefreshMode


local function MakeTabButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", function() window:StartMoving() end)
    b:SetScript("OnDragStop", function() window:StopMovingOrSizing() end)

    local pill = b:CreateTexture(nil, "ARTWORK")
    pill:SetTexture(M.tex.roundSm)
    if pill.SetTextureSliceMargins then pill:SetTextureSliceMargins(5, 5, 5, 5) end
    pill:SetAllPoints()
    pill:Hide()

    b.label = N.FontString(b, 11)
    b.label:SetPoint("CENTER", 0, 0)
    b.label:SetWordWrap(false)

    local function paint()
        if b._active then
            pill:SetVertexColor(uc(M.color.navActive))
        else
            pill:SetVertexColor(uc(M.color.itemHover))
        end
        pill:SetShown(b._active or b._hover)
        b.label:SetTextColor(uc(b._active and { 1, 1, 1, 1 }
            or (b._hover and M.color.text or M.color.textDim)))
    end
    b:HookScript("OnEnter", function() b._hover = true; paint() end)
    b:HookScript("OnLeave", function() b._hover = false; paint() end)
    function b:SetActiveState(on) b._active = on and true or false; paint() end
    paint()

    N.OnRecolor(paint)
    return b
end

local function BuildTopTabs()
    local strip = CreateFrame("Frame", nil, window)
    strip:SetPoint("TOPLEFT", window, "TOPLEFT", 12, -HEADER)
    strip:SetPoint("TOPRIGHT", window, "TOPRIGHT", -12, -HEADER)
    strip:SetHeight(TAB_H)
    N.SkinRound(strip, M.color.segment, M.color.line, true)

    local inset, gap = 3, 2
    local n = #TABS
    local avail = WIN_W - 24 - inset * 2 - gap * (n - 1)
    local bw = math.floor(avail / n)
    local probe = N.FontString(strip, 11)
    local widths, total, longest = {}, 0, 0
    for i, tab in ipairs(TABS) do
        probe:SetText(tab.label)
        widths[i] = math.ceil(probe:GetStringWidth()) + 12
        total = total + widths[i]
        if widths[i] > longest then longest = widths[i] end
    end
    probe:Hide()
    if longest <= bw then
        for i = 1, n do widths[i] = bw end
    elseif total > avail then
        for i = 1, n do widths[i] = math.floor(widths[i] * avail / total) end
    else
        local extra = math.floor((avail - total) / n)
        for i = 1, n do widths[i] = widths[i] + extra end
    end
    local prev
    for i, tab in ipairs(TABS) do
        local b = MakeTabButton(strip)
        b.tabId = tab.id
        b.label:SetText(tab.label)
        b.label:SetWidth(widths[i] - 4)
        b:SetSize(widths[i], TAB_H - inset * 2)
        if prev then
            b:SetPoint("LEFT", prev, "RIGHT", gap, 0)
        else
            b:SetPoint("LEFT", strip, "LEFT", inset, 0)
        end
        b:SetScript("OnClick", function() SelectTab(tab.id) end)
        topTabButtons[#topTabButtons + 1] = b
        prev = b
    end
end

local function BuildModeBar()
    local prefix = N.FontString(window, 11)
    prefix:SetPoint("BOTTOMLEFT", 16, MODEBAR / 2 - 5)
    prefix:SetText(L["Editing"])
    prefix:SetTextColor(uc(M.color.textDim))

    local track = CreateFrame("Frame", nil, window)
    track:SetHeight(26)
    track:SetPoint("LEFT", prefix, "RIGHT", 10, 0)
    N.SkinRound(track, M.color.segment, M.color.line, true)

    local defs = { { "party", L["Group"] }, { "raid", L["Raid"] }, { "playerFrame", L["MODE_playerFrame"] },
        { "targetFrame", L["MODE_targetFrame"] },
        { "pets", L["Pets / NPCs"] }, { "spotlight", L["Spotlight"] } }
    local probe = N.FontString(window, 12)
    local bws, total = {}, 0
    for i, d in ipairs(defs) do
        probe:SetText(d[2])
        bws[i] = math.max(76, math.ceil(probe:GetStringWidth()) + 18)
        total = total + bws[i]
    end
    probe:Hide()
    local room = WIN_W - 16 - prefix:GetStringWidth() - 10 - 12 - 104 - 2 - 22 - 130 - 8 - 2 * (#defs - 1)
    if total > room then
        for i = 1, #defs do bws[i] = math.floor(bws[i] * room / total) end
        total = room
    end
    track:SetWidth(total + 2 * (#defs - 1) + 8)
    local prev
    for i, d in ipairs(defs) do
        local b = CreateFrame("Button", nil, track)
        b.mode = d[1]
        b:SetSize(bws[i], 20)
        if prev then b:SetPoint("LEFT", prev, "RIGHT", 2, 0)
        else b:SetPoint("LEFT", track, "LEFT", 3, 0) end
        local pill = b:CreateTexture(nil, "ARTWORK")
        pill:SetTexture(M.tex.roundSm)
        if pill.SetTextureSliceMargins then pill:SetTextureSliceMargins(5, 5, 5, 5) end
        pill:SetAllPoints()
        pill:Hide()
        local label = N.FontString(b, 12)
        label:SetPoint("CENTER")
        label:SetText(d[2])
        label:SetWidth(bws[i] - 4)
        local function paint()
            pill:SetVertexColor(uc(M.color.navActive))
            pill:SetShown(b._active)
            label:SetTextColor(uc(b._active and { 1, 1, 1, 1 }
                or (b._hover and M.color.text or M.color.textDim)))
        end
        function b:SetActiveState(on) b._active = on and true or false; paint() end
        b:HookScript("OnEnter", function() b._hover = true; paint() end)
        b:HookScript("OnLeave", function() b._hover = false; paint() end)
        N.OnRecolor(paint)
        b:SetScript("OnClick", function()
            local target = b.mode
            if target == "pets" then
                if N.PET_KEYS[N:Mode()] then return end
                target = N.db.lastPetMode or "ownPet"
            end
            if N:Mode() ~= target then
                N:SetMode(target)
                RefreshMode()
            end
        end)
        paint()
        modeButtons[#modeButtons + 1] = b
        prev = b
    end

    local test = CreateFrame("Button", nil, window)
    test:SetSize(104, 26)
    test:SetPoint("LEFT", track, "RIGHT", 12, 0)
    N.SkinButton(test)
    local tl = N.FontString(test, 12)
    tl:SetPoint("CENTER")
    tl:SetText(L["Test Mode"])
    test:SetScript("OnClick", function()
        if N.TestMode then N.TestMode.Toggle() end
    end)
    local more = CreateFrame("Button", nil, window)
    more:SetSize(22, 26)
    more:SetPoint("LEFT", test, "RIGHT", 2, 0)
    N.SkinButton(more)
    local caret = more:CreateTexture(nil, "ARTWORK")
    caret:SetColorTexture(1, 1, 1, 1)
    caret:SetVertexColor(uc(M.color.textDim))
    caret:SetSize(7, 4)
    caret:SetPoint("CENTER")
    caret:SetVertexOffset(2, 3.5, 0)
    caret:SetVertexOffset(4, -3.5, 0)
    N.SetTip(more, L["TEST_SECTIONS"], L["TEST_SECTIONS_TIP"])

    local blocker = CreateFrame("Button", nil, UIParent)
    blocker:SetFrameStrata("FULLSCREEN_DIALOG")
    blocker:SetAllPoints(UIParent)
    blocker:EnableMouse(true)
    blocker:Hide()
    local menu = CreateFrame("Frame", nil, UIParent)
    menu._nucUI = true
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetFrameLevel(blocker:GetFrameLevel() + 5)
    menu:SetPoint("BOTTOMLEFT", more, "TOPLEFT", 0, 4)
    menu:SetWidth(210)
    N.SkinRound(menu, { 0.095, 0.103, 0.125, 1 }, M.color.line, true)
    N.AddShadow(menu, 14, 0.5, -3)
    menu:Hide()
    blocker:SetScript("OnClick", function() menu:Hide() end)
    menu:SetScript("OnShow", function() blocker:Show() end)
    menu:SetScript("OnHide", function() blocker:Hide() end)

    local title = N.FontString(menu, 11)
    title:SetPoint("TOPLEFT", 10, -8)
    title:SetTextColor(uc(M.color.textDim))
    title:SetText(L["TEST_SECTIONS"])
    local boxes = {}
    local sections = { "party", "raid", "ownPet", "groupPets", "npc", "spotlight", "playerFrame", "targetFrame" }
    for i, key in ipairs(sections) do
        local cb = N.MakeCheckbox(menu, L["MODE_" .. key],
            function()
                return key == N:Mode() or (N.db.testSections and N.db.testSections[key]) == true
            end,
            function(v)
                if key == N:Mode() then return end -- the group being edited is always shown
                N:Set("testSections." .. key, v and true or false)
                if v and N.TestMode and not N.TestMode.IsActive() then N.TestMode.Set(true) end
            end)
        cb:SetPoint("TOPLEFT", menu, "TOPLEFT", 10, -26 - (i - 1) * 24)
        cb:SetPoint("RIGHT", menu, "RIGHT", -10, 0)
        cb:SetHeight(22)
        boxes[i] = cb
    end
    menu:SetHeight(26 + #sections * 24 + 6)
    local function refreshBoxes() for _, cb in ipairs(boxes) do cb.Refresh() end end
    menu:HookScript("OnShow", refreshBoxes)
    N:On("NUCLEUS_EDIT_MODE", refreshBoxes)
    more:SetScript("OnClick", function() menu:SetShown(not menu:IsShown()) end)

    -- Which indicators and aura rows the Test Mode frames show.
    local gear = CreateFrame("Button", nil, window)
    gear:SetSize(26, 26)
    gear:SetPoint("LEFT", more, "RIGHT", 2, 0)
    N.SkinButton(gear)
    local gearTex = gear:CreateTexture(nil, "OVERLAY")
    gearTex:SetSize(14, 14)
    gearTex:SetPoint("CENTER")
    gearTex:SetTexture(M.tex.gear)
    gearTex:SetVertexColor(uc(M.color.textDim))
    gear:HookScript("OnEnter", function() gearTex:SetVertexColor(1, 1, 1, 1) end)
    gear:HookScript("OnLeave", function() gearTex:SetVertexColor(uc(M.color.textDim)) end)
    N.SetTip(gear, L["TEST_INDICATORS"], L["TEST_INDICATORS_TIP"])

    local fblock = CreateFrame("Button", nil, UIParent)
    fblock:SetFrameStrata("FULLSCREEN_DIALOG")
    fblock:SetAllPoints(UIParent)
    fblock:EnableMouse(true)
    fblock:Hide()
    local fmenu = CreateFrame("Frame", nil, UIParent)
    fmenu._nucUI = true
    fmenu:SetFrameStrata("FULLSCREEN_DIALOG")
    fmenu:SetFrameLevel(fblock:GetFrameLevel() + 5)
    fmenu:SetPoint("BOTTOMLEFT", gear, "TOPLEFT", 0, 4)
    N.SkinRound(fmenu, { 0.095, 0.103, 0.125, 1 }, M.color.line, true)
    N.AddShadow(fmenu, 14, 0.5, -3)
    fmenu:Hide()
    fblock:SetScript("OnClick", function() fmenu:Hide() end)
    fmenu:SetScript("OnShow", function() fblock:Show() end)
    fmenu:SetScript("OnHide", function() fblock:Hide() end)

    local indList, auraList = {}, {}
    for _, meta in ipairs(N.Indicators.builtins) do indList[#indList + 1] = { name = meta.name, label = L[meta.label] } end
    indList[#indList + 1] = { name = "custom", label = L["TEST_CUSTOM"] }
    for _, kind in ipairs({ "buffs", "debuffs", "debuffs2", "debuffs3", "debuffs4", "dispels", "defensives",
                            "externals", "defext", "offensives", "crowdControls" }) do
        if AURA_TITLES[kind] and N.db.party.auras and N.db.party.auras[kind] then
            auraList[#auraList + 1] = { name = kind, label = L[AURA_TITLES[kind]], aura = true }
        end
    end

    local ftitle = N.FontString(fmenu, 11)
    ftitle:SetPoint("TOPLEFT", 10, -8)
    ftitle:SetTextColor(uc(M.color.textDim))
    ftitle:SetText(L["TEST_INDICATORS"])
    local fhint = N.FontString(fmenu, 11)
    fhint:SetPoint("TOPLEFT", 10, -26)
    fhint:SetWidth(430)
    fhint:SetJustifyH("LEFT")
    fhint:SetWordWrap(true)
    fhint:SetTextColor(uc(M.color.textDim))
    fhint:SetText(L["TEST_ONLY_ENABLED"])
    local COL_W = 210
    local columns = {}
    local function column(list, x, header)
        local hf = N.FontString(fmenu, 12)
        hf:SetPoint("TOPLEFT", x, -60)
        hf:SetText(header)
        local col = { x = x, items = {} }
        for _, it in ipairs(list) do
            local cb = N.MakeCheckbox(fmenu, it.label,
                function() return not (N.db.testHidden and N.db.testHidden[it.name]) end,
                function(v) N:Set("testHidden." .. it.name, (not v) or nil) end)
            cb:SetWidth(COL_W)
            cb:SetHeight(22)
            cb:Hide()
            col.items[#col.items + 1] = { name = it.name, aura = it.aura, box = cb }
        end
        columns[#columns + 1] = col
    end
    column(indList, 10, L["Indicators"])
    column(auraList, 10 + COL_W + 10, L["Auras"])

    local selAll, selNone
    -- Only what is switched on in the settings of the mode being edited gets a checkbox.
    local function isOn(item)
        local d = N.db[N:Mode()]
        if not d then return false end
        if item.name == "custom" then return #(d.customIndicators or {}) > 0 end
        local o = (item.aura and d.auras or d.indicators)[item.name]
        return o ~= nil and o.enabled == true
    end
    local function relayout()
        ftitle:SetText(L["TEST_INDICATORS"] .. " - " .. (L["MODE_" .. N:Mode()] or N:Mode()))
        local rows = 0
        for _, col in ipairs(columns) do
            local n = 0
            for _, item in ipairs(col.items) do
                if isOn(item) then
                    n = n + 1
                    item.box:ClearAllPoints()
                    item.box:SetPoint("TOPLEFT", fmenu, "TOPLEFT", col.x, -80 - (n - 1) * 22)
                    item.box:Show()
                    item.box.Refresh()
                else
                    item.box:Hide()
                end
            end
            rows = math.max(rows, n)
        end
        selAll:ClearAllPoints()
        selAll:SetPoint("TOPLEFT", fmenu, "TOPLEFT", 10, -80 - rows * 22 - 8)
        selNone:ClearAllPoints()
        selNone:SetPoint("TOPLEFT", fmenu, "TOPLEFT", 10 + COL_W + 10, -80 - rows * 22 - 8)
        fmenu:SetHeight(80 + rows * 22 + 8 + 24 + 10)
    end

    local function bulkButton(label, hideAll)
        local b = ActionButton(fmenu, label, function()
            local t = { _list = true }
            if hideAll then
                for _, col in ipairs(columns) do
                    for _, item in ipairs(col.items) do t[item.name] = true end
                end
            end
            N:Set("testHidden", t)
            relayout()
        end)
        b:SetSize(COL_W, 24)
        return b
    end
    selAll = bulkButton(L["Select all"], false)
    selNone = bulkButton(L["Select none"], true)

    fmenu:SetWidth(COL_W * 2 + 30)
    fmenu:HookScript("OnShow", relayout)
    N:On("NUCLEUS_EDIT_MODE", function() if fmenu:IsShown() then relayout() end end)
    gear:SetScript("OnClick", function() fmenu:SetShown(not fmenu:IsShown()) end)

    local function syncTest()
        test:SetActiveState(N.TestMode and N.TestMode.IsActive())
    end
    syncTest()
    N:On("NUCLEUS_TEST_MODE", syncTest)
end


local Prof      = _G.C_AddOnProfiler
local CPU_METRIC = Enum and Enum.AddOnProfilerMetric and Enum.AddOnProfilerMetric.RecentAverageTime
local GetMem    = _G.GetAddOnMemoryUsage    or (C_AddOns and C_AddOns.GetAddOnMemoryUsage)
local UpdMem    = _G.UpdateAddOnMemoryUsage or (C_AddOns and C_AddOns.UpdateAddOnMemoryUsage)

local memTick = 0

local function UpdateStats()
    if not statsText then return end
    local parts = {}

    if Prof and Prof.GetAddOnMetric and CPU_METRIC then
        local ms = Prof.GetAddOnMetric(ns.ADDON, CPU_METRIC) or 0
        local fps = GetFramerate and GetFramerate() or 0
        local pct = fps > 0 and (ms / (1000 / fps) * 100) or 0
        parts[#parts + 1] = string.format("%.3f ms (%.2f%%)", ms, pct)
    end

    if UpdMem and GetMem then
        memTick = memTick + 1
        if memTick % 5 == 1 then UpdMem() end
        local kb = GetMem(ns.ADDON) or 0
        parts[#parts + 1] = kb >= 1024 and string.format("%.1f MB", kb / 1024)
            or string.format("%.0f KB", kb)
    end

    statsText:SetText(table.concat(parts, "\n"))
end

local function BuildStats()
    statsText = N.FontString(window, 10)
    statsText:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -16, MODEBAR / 2 - 12)
    statsText:SetJustifyH("RIGHT")
    statsText:SetSpacing(2)
    statsText:SetTextColor(uc(M.color.textDim))
end

local function MakeCloseButton(parent, target)
    local close = CreateFrame("Button", nil, parent)
    close:SetSize(24, 24)
    N.SkinRound(close, M.color.base, M.color.line, true)
    local tint = N.MakeCross(close, 11, 2)
    tint(uc(M.color.textDim))
    close:HookScript("OnEnter", function()
        close._nucFill:SetColorTexture(0.80, 0.22, 0.22, 1)
        tint(1, 1, 1, 1)
    end)
    close:HookScript("OnLeave", function()
        close._nucFill:SetColorTexture(uc(M.color.base))
        tint(uc(M.color.textDim))
    end)
    close:SetScript("OnClick", function() target:Hide() end)
    return close
end

local function BuildHeader(win, titleText)
    local header = CreateFrame("Frame", nil, win)
    header:SetPoint("TOPLEFT", 0, 0)
    header:SetPoint("TOPRIGHT", 0, 0)
    header:SetHeight(HEADER)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() win:StartMoving() end)
    header:SetScript("OnDragStop", function() win:StopMovingOrSizing() end)

    local title = N.FontString(header, 15)
    title:SetPoint("LEFT", header, "LEFT", 16, 0)
    title:SetText(titleText)

    local close = MakeCloseButton(header, win)
    close:SetPoint("RIGHT", header, "RIGHT", -12, 0)
    return header, title, close
end


local FOLD = {
    ["ä"] = "a", ["ö"] = "o", ["ü"] = "u", ["ß"] = "ss", ["á"] = "a", ["à"] = "a", ["â"] = "a", ["ã"] = "a",
    ["å"] = "a", ["é"] = "e", ["è"] = "e", ["ê"] = "e", ["ë"] = "e", ["í"] = "i", ["ì"] = "i", ["î"] = "i",
    ["ï"] = "i", ["ó"] = "o", ["ò"] = "o", ["ô"] = "o", ["õ"] = "o", ["ú"] = "u", ["ù"] = "u", ["û"] = "u",
    ["ñ"] = "n", ["ç"] = "c", ["ý"] = "y", ["Ä"] = "a", ["Ö"] = "o", ["Ü"] = "u", ["É"] = "e", ["Á"] = "a",
}
-- Lower case without accents; text in other scripts is compared as it is.
local function foldText(s)
    s = s:lower()
    return (s:gsub("[\195][\128-\191]", function(c) return FOLD[c] or c end))
end

local function pathOf(tabId, subId)
    local tab = FindTab(tabId)
    if not tab then return "" end
    local text = tab.label
    for _, s in ipairs(tab.subs) do
        if s.id == subId and s.label ~= tab.label then text = text .. " > " .. s.label break end
    end
    return text
end

local function entryMatches(e, words)
    local hay = e.hay
    if not hay then
        hay = foldText(e.label)
        local en = N.EnglishOf and N.EnglishOf(e.label)
        if en and en ~= e.label then hay = hay .. "\n" .. foldText(en) end
        e.hay = hay
    end
    for _, w in ipairs(words) do
        if not hay:find(w, 1, true) then return false end
    end
    return true
end

-- Pet-side frames are always found, whichever group is being edited.
local MODE_HITS = {
    { mode = "ownPet", title = "Own Pet Frame" },
    { mode = "groupPets", title = "Group Pet Frames" },
    { mode = "npc", title = "NPC Companion Frames" },
    { mode = "partyTargets", title = "Party Target Frames" },
    { mode = "playerFrame", title = "Player Frame", path = "MODE_playerFrame", keywords = "player self own me" },
    { mode = "targetFrame", title = "Target Frame", path = "MODE_targetFrame", keywords = "target enemy focus" },
}
local modeHitList
local function modeHits()
    if modeHitList then return modeHitList end
    modeHitList = {}
    for _, h in ipairs(MODE_HITS) do
        local label = L[h.title]
        local en = N.EnglishOf and N.EnglishOf(label) or h.title
        local e = {
            label = label, kind = "mode",
            hay = foldText(label) .. "\n" .. foldText(en) .. "\n" .. foldText(L["Pets / NPCs"]) .. "\npet pets npc"
                .. (h.keywords and ("\n" .. h.keywords) or ""),
        }
        modeHitList[#modeHitList + 1] = {
            e = e, ctx = { key = "mode/" .. h.mode, tab = "general", sub = "overview" }, path = L[h.path or "Pets / NPCs"],
            go = function()
                N:SetMode(h.mode)
                RefreshMode()
                SelectTab("general")
            end,
        }
    end
    return modeHitList
end

local function searchResults(text)
    local words = {}
    for w in foldText(text):gmatch("%S+") do words[#words + 1] = w end
    if #words == 0 then return {} end
    local out, seen, mode = {}, {}, N:Mode()
    for pass = 1, 2 do
        for _, ctx in pairs(searchIndex) do
            local mine = not ctx.mode or ctx.mode == mode
            local theirs = ctx.mode and ctx.mode ~= mode and (ctx.mode == "party" or ctx.mode == "raid")
                and (mode == "party" or mode == "raid")
            if (pass == 1 and mine) or (pass == 2 and theirs) then
                for _, e in ipairs(ctx.list) do
                    if entryMatches(e, words) then
                        local id = ctx.tab .. "|" .. tostring(ctx.sub) .. "|" .. e.label
                        if not seen[id] then
                            seen[id] = true
                            out[#out + 1] = { e = e, ctx = ctx, other = pass == 2,
                                prefix = e.hay:sub(1, #words[1]) == words[1] }
                        end
                    end
                end
            end
        end
    end
    for _, hit in ipairs(modeHits()) do
        if entryMatches(hit.e, words) then
            out[#out + 1] = { e = hit.e, ctx = hit.ctx, path = hit.path, go = hit.go,
                prefix = hit.e.hay:sub(1, #words[1]) == words[1] }
        end
    end
    table.sort(out, function(a, b)
        if (a.other or false) ~= (b.other or false) then return not a.other end
        if a.prefix ~= b.prefix then return a.prefix end
        if a.e.label ~= b.e.label then return a.e.label < b.e.label end
        return a.ctx.key < b.ctx.key
    end)
    return out
end

-- Builds every page once for the mode being edited, one per frame, so the index is complete.
local indexJobs, indexing, refreshResults

local function runJob(job)
    local tab = job.tab
    local railed = not tab.flow
    local oldW, oldC = N.CONTENT_WIDTH, CONTENT_W
    N.CONTENT_WIDTH = railed and RAIL_CW or FLOW_CW
    CONTENT_W = N.CONTENT_WIDTH
    -- Builds the other mode's pages by briefly switching the edited mode (no event).
    local realMode = N.db.editMode
    if job.mode then N.db.editMode = job.mode end
    pcall(function()
        if job.sub then GetPanel(tab.id, job.sub) else GetFlowPanel(tab) end
    end)
    N.db.editMode = realMode
    N.CONTENT_WIDTH, CONTENT_W = oldW, oldC
end

local function startIndex()
    local mode = N:Mode()
    if not indexing and indexedMode == mode then return end
    indexedMode = mode
    indexJobs = {}
    SyncCustomSubs()
    for _, tab in ipairs(TABS) do
        if tab.id ~= "about" then
            if tab.flow then
                indexJobs[#indexJobs + 1] = { tab = tab }
            else
                for _, sub in ipairs(tab.subs) do
                    if not sub.action then indexJobs[#indexJobs + 1] = { tab = tab, sub = sub } end
                end
            end
        end
    end
    -- Index the other mode too so its settings are found.
    local other = (mode == "party" and "raid") or (mode == "raid" and "party") or nil
    if other then
        for _, tab in ipairs(TABS) do
            if tab.id ~= "about" then
                if tab.flow then
                    local perMode
                    for _, sub in ipairs(tab.subs) do if sub.perMode then perMode = true end end
                    if perMode then indexJobs[#indexJobs + 1] = { tab = tab, mode = other } end
                else
                    for _, sub in ipairs(tab.subs) do
                        if sub.perMode and not sub.action and not sub.custom then
                            indexJobs[#indexJobs + 1] = { tab = tab, sub = sub, mode = other }
                        end
                    end
                end
            end
        end
    end
    if indexing then return end
    indexing = true
    local function pump()
        local job = table.remove(indexJobs, 1)
        if not job then
            indexing = false
            if refreshResults then refreshResults() end
            return
        end
        runJob(job)
        if refreshResults then refreshResults() end
        C_Timer.After(0, pump)
    end
    pump()
end

local flash
local function flashWidget(w)
    if not (w and w.GetTop and scrollChild) then return end
    if not flash then
        flash = CreateFrame("Frame", nil, scrollChild)
        flash:SetFrameLevel(scrollChild:GetFrameLevel() + 40)
        flash.tex = flash:CreateTexture(nil, "OVERLAY")
        flash.tex:SetAllPoints()
        flash:Hide()
        flash:SetScript("OnUpdate", function(self, dt)
            self.t = self.t + dt
            local a = 0.45 * (1 - self.t / 1.6)
            if a <= 0 then self:Hide() return end
            self.tex:SetColorTexture(M.color.accent[1], M.color.accent[2], M.color.accent[3], a)
        end)
    end
    flash:SetParent(scrollChild)
    flash:ClearAllPoints()
    flash:SetPoint("TOPLEFT", w, "TOPLEFT", -4, 3)
    flash:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT", 4, -3)
    flash.t = 0
    flash:Show()
end

local function scrollToWidget(w)
    -- A widget inside a folded Utilities block: open the block first and come back once it is laid out.
    local f, opened = w, false
    while f do
        local g = f._toolGroup
        if g and not g.open then g.setOpen(true); opened = true end
        f = f.GetParent and f:GetParent() or nil
    end
    if opened then
        C_Timer.After(0.05, function() scrollToWidget(w) end)
        return
    end
    local top, base = w and w.GetTop and w:GetTop(), scrollChild:GetTop()
    if not (top and base) then return end
    local limit = math.max(0, scrollChild:GetHeight() - scroll:GetHeight())
    if scroll.SetOffset then scroll.SetOffset(math.min(limit, math.max(0, base - top - 24))) end
end

local function goToResult(item)
    if item.go then item.go() return end
    local ctx, e = item.ctx, item.e
    local tab = FindTab(ctx.tab)
    if not tab then return end
    if ctx.mode and ctx.mode ~= N:Mode() then
        N:SetMode(ctx.mode)
        RefreshMode()
    end
    if not tab.flow and ctx.sub then lastSubOf[ctx.tab] = ctx.sub end
    SelectTab(ctx.tab)
    -- the page may have been rebuilt meanwhile: find the widget again by its label
    local target = e.widget
    local fresh = searchIndex[ctx.key]
    if fresh then
        for _, x in ipairs(fresh.list) do
            if x.label == e.label and x.kind == e.kind then target = x.widget break end
        end
    end
    C_Timer.After(0.05, function()
        scrollToWidget(target)
        flashWidget(target)
    end)
end

local SEARCH_ROWS, SEARCH_ROW_H, SEARCH_W = 12, 22, 400

local function BuildSearch(header)
    local box = CreateFrame("EditBox", nil, header)
    box:SetSize(200, 22)
    box:SetPoint("RIGHT", header, "RIGHT", -46, 0)
    box:SetAutoFocus(false)
    box:SetFont(M.fontUI, 12, "")
    N.RegisterFont(box, 12, "")
    box:SetTextInsets(8, 8, 0, 0)
    box:SetTextColor(uc(M.color.text))
    N.SkinRound(box, M.color.base, M.color.line, true)
    local ph = N.FontString(box, 12)
    ph:SetPoint("LEFT", 8, 0)
    ph:SetTextColor(uc(M.color.textDim))
    ph:SetText(L["Search..."])

    local list = CreateFrame("Frame", nil, window)
    list:SetFrameStrata("FULLSCREEN_DIALOG")
    list:SetWidth(SEARCH_W)
    list:SetPoint("TOPRIGHT", box, "BOTTOMRIGHT", 0, -3)
    N.SkinRound(list, { 0.095, 0.103, 0.125, 1 }, M.color.line, true)
    N.AddShadow(list, 14, 0.5, -3)
    list:Hide()

    local status = N.FontString(list, 12)
    status:SetPoint("TOPLEFT", 10, -8)
    status:SetTextColor(uc(M.color.textDim))

    local rows = {}
    local function row(i)
        local r = rows[i]
        if r then return r end
        r = CreateFrame("Button", nil, list)
        r:SetHeight(SEARCH_ROW_H)
        r:SetPoint("TOPLEFT", 4, -4 - (i - 1) * SEARCH_ROW_H)
        r:SetPoint("TOPRIGHT", -4, -4 - (i - 1) * SEARCH_ROW_H)
        r:RegisterForClicks("LeftButtonDown")
        local hl = r:CreateTexture(nil, "HIGHLIGHT")
        hl:SetColorTexture(uc(M.color.accent))
        hl:SetAlpha(0.35)
        hl:SetAllPoints()
        r.path = N.FontString(r, 11)
        r.path:SetPoint("RIGHT", -6, 0)
        r.path:SetTextColor(uc(M.color.textDim))
        r.path:SetJustifyH("RIGHT")
        r.path:SetWidth(170)
        r.path:SetWordWrap(false)
        r.text = N.FontString(r, 12)
        r.text:SetPoint("LEFT", 8, 0)
        r.text:SetPoint("RIGHT", r.path, "LEFT", -8, 0)
        r.text:SetJustifyH("LEFT")
        r.text:SetWordWrap(false)
        r:SetScript("OnClick", function(self)
            if self.item then goToResult(self.item) end
            box:ClearFocus()
            list:Hide()
        end)
        rows[i] = r
        return r
    end

    local current = {}
    refreshResults = function()
        local text = box:GetText()
        if text == "" then list:Hide() return end
        -- The indexer calls this while it runs: keep a closed list closed.
        if not (list:IsShown() or box:HasFocus()) then return end
        current = searchResults(text)
        local n = math.min(#current, SEARCH_ROWS)
        for i = 1, #rows do rows[i]:Hide() end
        for i = 1, n do
            local r = row(i)
            local item = current[i]
            r.item = item
            r.text:SetText(item.e.label)
            local where = item.path or pathOf(item.ctx.tab, item.ctx.sub)
            if item.other then where = where .. " (" .. L[item.ctx.mode == "raid" and "Raid" or "Party"] .. ")" end
            r.path:SetText(where)
            r:Show()
        end
        if n == 0 then
            status:SetText(indexing and L["Indexing settings..."] or L["Nothing found"])
            status:Show()
        else
            status:Hide()
        end
        list:SetHeight(8 + math.max(1, n) * SEARCH_ROW_H + (n == 0 and 10 or 0))
        list:Show()
    end

    box:SetScript("OnTextChanged", function(self)
        ph:SetShown(self:GetText() == "")
        if self:GetText() ~= "" then startIndex() end
        refreshResults()
    end)
    box:SetScript("OnEditFocusGained", function()
        N.SetPanelBorder(box, M.color.accent)
        if box:GetText() ~= "" then startIndex(); refreshResults() end
    end)
    box:SetScript("OnEditFocusLost", function()
        N.SetPanelBorder(box, M.color.line)
        C_Timer.After(0.2, function()
            if not list:IsMouseOver() and not box:HasFocus() then list:Hide() end
        end)
    end)
    box:SetScript("OnEscapePressed", function(self)
        self:SetText("")
        self:ClearFocus()
        list:Hide()
    end)
    box:SetScript("OnEnterPressed", function(self)
        if current[1] then goToResult(current[1]) end
        self:ClearFocus()
        list:Hide()
    end)

    window:HookScript("OnHide", function()
        list:Hide()
        box:ClearFocus()
    end)
    window:EnableKeyboard(true)
    N.Propagate(window, true)
    window:SetScript("OnKeyDown", function(self, key)
        if key == "F" and IsControlKeyDown() then
            N.Propagate(self, false)
            box:SetFocus()
        else
            N.Propagate(self, true)
        end
    end)
end

local function BuildWindow()
    window = CreateFrame("Frame", "NucleusOptionsFrame", UIParent)
    window._nucUI = true
    window:SetSize(WIN_W, WIN_H)
    window:SetPoint("CENTER")
    window:SetScale(N.db.uiScale or 1.0)
    window:SetAlpha(N.db.optionsAlpha or 1)
    window:SetFrameStrata("HIGH")
    window:EnableMouse(true)
    window:SetMovable(true)
    window:SetClampedToScreen(true)
    window:SetScript("OnShow", function()
        UpdateStats()
        statsTicker = C_Timer.NewTicker(2, UpdateStats)
        if activeTab then SelectTab(activeTab) end
        N.RefreshLock()
    end)
    window:SetScript("OnHide", function()
        if statsTicker then statsTicker:Cancel(); statsTicker = nil end
        N.RefreshLock()
    end)
    window:Hide()
    tinsert(UISpecialFrames, "NucleusOptionsFrame")
    N.SkinRound(window, M.color.windowBg, M.color.line)
    N.AddShadow(window, 14, 0.7, -5)

    local header, titleName = BuildHeader(window, "Nucleus")

    local logo = header:CreateTexture(nil, "ARTWORK")
    logo:SetSize(30, 30)
    logo:SetPoint("LEFT", header, "LEFT", 12, 0)
    logo:SetTexture(M.tex.logo)
    titleName:ClearAllPoints()
    titleName:SetPoint("LEFT", logo, "RIGHT", 8, 0)

    local badge = CreateFrame("Frame", nil, header)
    badge:SetPoint("LEFT", titleName, "RIGHT", 8, 0)
    N.SkinRound(badge, M.color.segment, M.color.line, true)
    local titleVer = N.FontString(badge, 10)
    titleVer:SetPoint("CENTER")
    titleVer:SetTextColor(uc(M.color.textDim))
    titleVer:SetText("v" .. ns.VERSION)
    badge:SetSize(titleVer:GetStringWidth() + 14, 16)

    modeLabel = N.FontString(header, 11)
    modeLabel:SetPoint("LEFT", badge, "RIGHT", 8, 0)
    modeLabel:SetTextColor(uc(M.color.accentBright))
    N.OnRecolor(function() modeLabel:SetTextColor(uc(M.color.accentBright)) end)    BuildSearch(header)

    -- Opens the help window (Help / FAQ).
    local helpBtn = CreateFrame("Button", nil, header)
    helpBtn:SetSize(26, 24)
    helpBtn:SetPoint("RIGHT", header, "RIGHT", -(46 + 200 + 10), 0)
    N.SkinButton(helpBtn)
    local helpMark = N.FontString(helpBtn, 14)
    helpMark:SetPoint("CENTER")
    helpMark:SetText("?")
    helpBtn:SetScript("OnClick", function() N.ShowHelp() end)
    N.SetTip(helpBtn, L["Help / FAQ"], L["FAQ_TIP"])

    N.Hairline(window, "hb", MODEBAR, M.color.line, 12, 12)

    subnavHost = CreateFrame("Frame", nil, window)
    subnavHost:SetPoint("TOPLEFT", window, "TOPLEFT", 12, -BODY_TOP)
    subnavHost:SetPoint("BOTTOMRIGHT", window, "BOTTOMLEFT", RAIL_W, MODEBAR + 10)
    N.SkinRound(subnavHost, M.color.card, M.color.line)

    railScroll, railChild = N.MakeScroll(subnavHost, -3)
    railScroll:SetPoint("TOPLEFT", subnavHost, "TOPLEFT", 4, -60)
    railScroll:SetPoint("BOTTOMRIGHT", subnavHost, "BOTTOMRIGHT", -9, 4)
    railChild:SetWidth(RAIL_W - 12 - 4 - 9)

    -- Search and filter above the list of the Indicators tab.
    local nbox = CreateFrame("EditBox", nil, subnavHost)
    nbox:SetPoint("TOPLEFT", subnavHost, "TOPLEFT", 6, -6)
    nbox:SetPoint("TOPRIGHT", subnavHost, "TOPRIGHT", -6, -6)
    nbox:SetHeight(22)
    nbox:SetAutoFocus(false)
    nbox:SetFont(M.fontUI, 12, "")
    N.RegisterFont(nbox, 12, "")
    nbox:SetTextInsets(8, 8, 0, 0)
    nbox:SetTextColor(uc(M.color.text))
    N.SkinRound(nbox, M.color.base, M.color.line, true)
    local nph = N.FontString(nbox, 12)
    nph:SetPoint("LEFT", 8, 0)
    nph:SetTextColor(uc(M.color.textDim))
    nph:SetText(L["Filter..."])
    local function rebuildNav()
        local t = FindTab("indicators")
        if t and activeTab == "indicators" then BuildSubNav(t) end
    end
    nbox:SetScript("OnTextChanged", function(self)
        navQuery = strtrim(self:GetText() or ""):lower()
        nph:SetShown(self:GetText() == "")
        rebuildNav()
    end)
    nbox:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
    nbox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    nbox:SetScript("OnEditFocusGained", function() N.SetPanelBorder(nbox, M.color.accent) end)
    nbox:SetScript("OnEditFocusLost", function() N.SetPanelBorder(nbox, M.color.line) end)

    local filterButtons = {}
    local function paintFilter()
        for _, fb in ipairs(filterButtons) do fb:SetActiveState((N.db.indicatorFilter or "all") == fb.mode) end
    end
    local bw = math.floor((RAIL_W - 12 - 12 - 8) / 3)
    for i, m in ipairs({ { "all", "NAV_ALL" }, { "on", "NAV_ON" }, { "off", "NAV_OFF" } }) do
        local fb = CreateFrame("Button", nil, subnavHost)
        fb:SetSize(bw, 20)
        fb:SetPoint("TOPLEFT", subnavHost, "TOPLEFT", 6 + (i - 1) * (bw + 4), -32)
        fb.mode = m[1]
        N.SkinButton(fb)
        local ft = N.FontString(fb, 11)
        ft:SetPoint("CENTER")
        ft:SetText(L[m[2]])
        fb:SetScript("OnClick", function()
            N.db.indicatorFilter = m[1]
            paintFilter()
            rebuildNav()
        end)
        N.SetTip(fb, L[m[2]], L[m[2] .. "_TIP"])
        filterButtons[i] = fb
    end
    paintFilter()

    scroll, scrollChild = N.MakeScroll(window)
    scroll:SetPoint("TOPLEFT", window, "TOPLEFT", RAIL_W + 14, -BODY_TOP)
    scroll:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -16, MODEBAR + 10)
    scrollChild:SetWidth(CONTENT_W)

    BuildTabModel()
    BuildTopTabs()
    BuildModeBar()
    BuildStats()
    SelectTab("general")
    RefreshMode()
end


local POPUP_W = 340

local function BuildPopupShell(frameName, titleText, width, height)
    local win = CreateFrame("Frame", frameName, UIParent)
    win._nucUI = true
    win:SetSize(width, height)
    win:SetPoint("CENTER")
    win:SetFrameStrata("DIALOG")
    win:EnableMouse(true)
    win:SetMovable(true)
    win:SetClampedToScreen(true)
    win:Hide()
    tinsert(UISpecialFrames, frameName)
    N.SkinRound(win, M.color.windowBg, M.color.line)
    N.AddShadow(win, 14, 0.7, -5)

    local _, title = BuildHeader(win, titleText)

    local scroll, child = N.MakeScroll(win)
    scroll:SetPoint("TOPLEFT", win, "TOPLEFT", 14, -(HEADER + 4))
    scroll:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -16, 14)
    local cardW = width - 14 - 16
    child:SetWidth(cardW)
    child._cardW = cardW
    child._y = -4
    function child:AddCard(card)
        card:SetParent(self)
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", self, "TOPLEFT", 2, self._y)
        card:SetPoint("TOPRIGHT", self, "TOPRIGHT", -2, self._y)
        self._y = self._y - card:GetHeight() - 12
        self:SetHeight(-self._y + 4)
    end

    return win, child, title
end
N.BuildPopupShell = BuildPopupShell

-- The newest changelog entry in a window of its own, shown once after an update (Bootstrap.lua).
local whatsNewWin
function N.ShowWhatsNew()
    local entry = N.Changelog and N.Changelog[1]
    if not entry then return end
    if not whatsNewWin then
        local win, child = BuildPopupShell("NucleusWhatsNew", L["What's new"], 480, 460)
        local c = N.MakeCard(child, L["Changelog"])
        FillChangelog(c, { entry }, function() if whatsNewWin then whatsNewWin:Hide() end end)
        child:AddCard(c)
        local o = N.MakeCard(child, L["General"])
        o:AddRow(N.MakeCheckbox(o, L["Show what's new after an update"],
            function() return N.db.showWhatsNew ~= false end,
            function(v) N:Set("showWhatsNew", v) end))
        child:AddCard(o)
        whatsNewWin = win
    end
    whatsNewWin:Show()
end

local function AddPopupHint(child, cardW, text)
    local hint = N.FontString(child, 11)
    hint:SetPoint("TOPLEFT", child, "TOPLEFT", 2, child._y)
    hint:SetWidth(cardW - 4)
    hint:SetJustifyH("LEFT")
    hint:SetTextColor(uc(M.color.textDim))
    hint:SetText(text)
    hint:SetHeight(hint:GetStringHeight() + 4)
    child._y = child._y - hint:GetHeight() - 8
    child:SetHeight(-child._y + 4)
end

-- Help / FAQ: questions that fold open on a click. Entries for features a build does not have are left out.
-- Where each FAQ answer lives: tab, sub page (for pages with a side list) and the card to scroll to.
local FAQ_GOTO = {
    MOVE     = { tab = "position", card = "Move handles" },
    COPY     = { tab = "position", card = "Copy settings between Party and Raid" },
    CELL     = { tab = "profile", card = "Export / Import" },
    PETS     = { tab = "general", card = "Pet frames" },
    AURAS    = { tab = "indicators", sub = "buffs" },
    CLASSCOL = { tab = "appearance", card = "Health Bar Color" },
    LOWMANA  = { tab = "indicators", sub = "lowMana" },
    BUG      = { tab = "about", card = "Links" },
}

function GoToSetting(t)
    if not window then BuildWindow() end
    window:Show()
    local tab = FindTab(t.tab)
    if not tab then return end
    if t.sub and not tab.flow then lastSubOf[t.tab] = t.sub end
    SelectTab(t.tab)
    if not t.card then return end
    local panel
    if tab.flow then
        panel = GetFlowPanel(tab)
    else
        for _, sub in ipairs(tab.subs) do
            if sub.id == (t.sub or lastSubOf[t.tab]) then panel = GetPanel(t.tab, sub) end
        end
    end
    if not panel then return end
    local title = L[t.card]
    for _, card in ipairs({ panel:GetChildren() }) do
        if card._title == title then
            C_Timer.After(0.05, function()
                scrollToWidget(card)
                flashWidget(card)
            end)
            return
        end
    end
end

local helpWin
function N.ShowHelp()
    if not helpWin then
        local win, child = BuildPopupShell("NucleusHelp", L["Help / FAQ"], 560, 640)
        local cardW = child._cardW
        local pad = N.CARD_PAD
        local textW = cardW - 4 - 2 * pad

        local intro = N.FontString(child, 12)
        intro:SetPoint("TOPLEFT", child, "TOPLEFT", 4, -6)
        intro:SetWidth(cardW - 8)
        intro:SetJustifyH("LEFT")
        intro:SetTextColor(uc(M.color.textDim))
        intro:SetText(L["FAQ_INTRO"])
        intro:SetHeight(intro:GetStringHeight() + 4)

        local party = N.db.party
        local keys = { "MOVE", "NOEFFECT", "COPY", "CELL" }
        keys[#keys + 1] = "PETS"
        keys[#keys + 1] = "AURAS"
        if N.ClassBaseRGB then keys[#keys + 1] = "CLASSCOL" end
        if party.indicators and party.indicators.lowMana then keys[#keys + 1] = "LOWMANA" end
        keys[#keys + 1] = "BUG"

        local foot = N.FontString(child, 12)
        foot:SetWidth(cardW - 8)
        foot:SetJustifyH("LEFT")
        foot:SetTextColor(uc(M.color.textDim))
        foot:SetText(L["FAQ_MORE"])

        local items = {}
        local function layout()
            local y = -6 - intro:GetHeight() - 10
            for _, f in ipairs(items) do
                f:ClearAllPoints()
                f:SetPoint("TOPLEFT", child, "TOPLEFT", 2, y)
                f:SetPoint("TOPRIGHT", child, "TOPRIGHT", -2, y)
                y = y - f:GetHeight() - 8
            end
            foot:ClearAllPoints()
            foot:SetPoint("TOPLEFT", child, "TOPLEFT", 4, y - 6)
            child:SetHeight(-y + foot:GetStringHeight() + 20)
        end

        for _, key in ipairs(keys) do
            local f = CreateFrame("Button", nil, child)
            N.SkinRound(f, M.color.card, M.color.line)
            local q = N.FontString(f, 13)
            q:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -10)
            q:SetWidth(textW - 22)
            q:SetJustifyH("LEFT")
            q:SetTextColor(uc(M.color.text))
            q:SetText(L["FAQ_Q_" .. key])
            local mark = N.FontString(f, 15)
            mark:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, -9)
            mark:SetTextColor(uc(M.color.textDim))
            local a = N.FontString(f, 12)
            a:SetPoint("TOPLEFT", q, "BOTTOMLEFT", 0, -8)
            a:SetWidth(textW)
            a:SetJustifyH("LEFT")
            a:SetWordWrap(true)
            a:SetTextColor(uc(M.color.textDim))
            a:SetText(L["FAQ_A_" .. key])
            local target = FAQ_GOTO[key]
            local go
            if target then
                go = ActionButton(f, L["FAQ_GO"], function()
                    helpWin:Hide()
                    GoToSetting(target)
                end)
                go:SetSize(170, 24)
                go:SetPoint("TOPLEFT", a, "BOTTOMLEFT", 0, -10)
                go:Hide()
            end
            local function setOpen(open)
                f._open = open
                mark:SetText(open and "-" or "+")
                a:SetShown(open)
                if go then go:SetShown(open) end
                local qh = q:GetStringHeight()
                f:SetHeight(open and (qh + a:GetStringHeight() + 34 + (go and 34 or 0)) or (qh + 22))
            end
            f:SetScript("OnClick", function() setOpen(not f._open); layout() end)
            f:HookScript("OnEnter", function() N.SetPanelBorder(f, M.color.accent) end)
            f:HookScript("OnLeave", function() N.SetPanelBorder(f, M.color.line) end)
            setOpen(false)
            items[#items + 1] = f
        end
        layout()
        helpWin = win
    end
    helpWin:SetShown(not helpWin:IsShown())
end

local newCustomPopup
local newCustom = { name = "", type = "icon" }

local function BuildNewCustomPopup()
    local win, child = BuildPopupShell("NucleusNewIndicator", L["New indicator"], POPUP_W, 380)
    local card = N.MakeCard(child, L["New indicator"])
    local nameInput = N.MakeTextInput(card, L["Name"], function() return newCustom.name end,
        function(v) newCustom.name = v or "" end)
    card:AddRow(nameInput)
    local opts = {}
    for _, t in ipairs(N.CustomIndicators.TYPES) do
        opts[#opts + 1] = { value = t, text = L["CI_TYPE_" .. t] }
    end
    local desc
    card:AddRow(N.MakeDropdown(card, L["Indicator type"], opts, function() return newCustom.type end,
        function(v) newCustom.type = v; if desc then desc:SetText(L["CI_DESC_" .. v]) end end))
    desc = N.FontString(card, 11)
    desc:SetPoint("TOPLEFT", card, "TOPLEFT", N.CARD_PAD, card._y)
    desc:SetWidth(card:GetWidth() - 2 * N.CARD_PAD)
    desc:SetHeight(48)
    desc:SetJustifyH("LEFT")
    desc:SetJustifyV("TOP")
    desc:SetTextColor(uc(M.color.textDim))
    desc:SetText(L["CI_DESC_" .. newCustom.type])
    card._y = card._y - 56
    card:SetHeight(-card._y + N.CARD_PAD)
    card:AddRow(ActionButton(card, L["Create"], function()
        local mode = N:Mode()
        local name = strtrim(newCustom.name or "")
        if name == "" then name = L["CI_TYPE_" .. newCustom.type] end
        local e = N.CustomIndicators.NewEntry(newCustom.type, name)
        table.insert(N.db[mode].customIndicators, e)
        N:Fire("NUCLEUS_SETTING_CHANGED", mode, mode .. ".customIndicators")
        newCustom.name = ""
        nameInput.Refresh()
        win:Hide()
        N.OpenCustomIndicator(e.id)
    end))
    child:AddCard(card)
    win.nameInput = nameInput
    return win
end

function N.ShowNewCustomIndicator()
    if not newCustomPopup then newCustomPopup = BuildNewCustomPopup() end
    newCustomPopup:SetShown(not newCustomPopup:IsShown())
end

local pingPopup

local function BuildPingPopup()
    local win, child = BuildPopupShell("NucleusPingPopup", L["Ping"], POPUP_W, 260)
    win:SetScript("OnShow", function() if N.Ping then N.Ping.PreviewOn() end end)
    win:SetScript("OnHide", function() if N.Ping then N.Ping.PreviewOff() end end)
    local cardW = POPUP_W - 14 - 16

    local show = N.MakeCard(child, L["Ping"])
    show:AddRow(N.MakeCheckbox(show, L["Show pings on frames"],
        function() return N.db.ping.enabled end,
        function(v) N:Set("ping.enabled", v) end))
    show:AddRow(N.MakeSlider(show, L["Duration"], 1, 8, 0.5,
        function() return N.db.ping.duration end,
        function(v) N:Set("ping.duration", v) end))
    child:AddCard(show)

    local layout = N.MakeCard(child, L["Size & Position"])
    layout:AddRow(N.MakeSlider(layout, L["Size"], 0.5, 2.5, 0.05,
        function() return N.db.ping.scale end,
        function(v) N:Set("ping.scale", v) end))
    layout:AddRow(N.MakeSlider(layout, L["X offset"], -40, 40, 1,
        function() return N.db.ping.x end,
        function(v) N:Set("ping.x", N.Round(v)) end))
    layout:AddRow(N.MakeSlider(layout, L["Y offset"], -40, 40, 1,
        function() return N.db.ping.y end,
        function(v) N:Set("ping.y", N.Round(v)) end))
    child:AddCard(layout)

    AddPopupHint(child, cardW, L["PING_HINT"])
    return win
end

function N.ShowPingPopup()
    if not pingPopup then pingPopup = BuildPingPopup() end
    pingPopup:SetShown(not pingPopup:IsShown())
end

local previewSettingsPopup

local function BuildPreviewSettingsPopup()
    local win, child = BuildPopupShell("NucleusPreviewSettingsPopup", L["Preview"], POPUP_W, 300)
    local cardW = POPUP_W - 14 - 16

    local c = N.MakeCard(child, L["Preview"])
    c:AddRow(N.MakeCheckbox(c, L["Cycle health"],
        function() return N.db.previewSettings.cycleHealth end,
        function(v) N:Set("previewSettings.cycleHealth", v) end))
    c:AddRow(N.MakeSlider(c, L["Preview Health %"], 0, 100, 1,
        function() return N.db.previewSettings.healthPercent end,
        function(v) N:Set("previewSettings.healthPercent", N.Round(v)) end))
    c:AddRow(N.MakeCheckbox(c, L["Show all enabled indicators"],
        function() return N.db.previewSettings.showAllEnabled end,
        function(v) N:Set("previewSettings.showAllEnabled", v) end))
    child:AddCard(c)

    AddPopupHint(child, cardW, L["PREVIEW_SETTINGS_HINT"])
    return win
end

function N.ShowPreviewSettingsPopup()
    if not previewSettingsPopup then previewSettingsPopup = BuildPreviewSettingsPopup() end
    previewSettingsPopup:SetShown(not previewSettingsPopup:IsShown())
end

local debugConsole

local function BuildDebugConsole()
    local W, H = 460, 470
    local win, child = BuildPopupShell("NucleusDebugConsole", L["Debug console"], W, H)
    child:GetParent():Hide()

    local enable = N.MakeCheckbox(win, L["Enable debug logging"],
        function() return N.db.debugMode end,
        function(v) N:Set("debugMode", v and true or false) end)
    enable:SetPoint("TOPLEFT", win, "TOPLEFT", 16, -(HEADER + 8))
    enable:SetPoint("TOPRIGHT", win, "TOPRIGHT", -16, -(HEADER + 8))
    enable:SetHeight(22)

    local hint = N.FontString(win, 11)
    hint:SetPoint("TOPLEFT", win, "TOPLEFT", 16, -(HEADER + 70))
    hint:SetWidth(W - 32)
    hint:SetJustifyH("LEFT")
    hint:SetTextColor(uc(M.color.textDim))
    hint:SetText(L["DEBUG_HINT"])

    local scroll, content = N.MakeScroll(win, -3)
    scroll:SetPoint("TOPLEFT", win, "TOPLEFT", 14, -(HEADER + 118))
    scroll:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -16, 14)
    content:SetWidth(W - 14 - 16 - 10)

    local eb = CreateFrame("EditBox", nil, content)
    eb:SetMultiLine(true)
    eb:SetAutoFocus(false)
    eb:SetFont(M.fontUI, 11, "")
    N.RegisterFont(eb, 11, "")
    eb:SetTextColor(uc(M.color.text))
    eb:SetPoint("TOPLEFT", content, "TOPLEFT", 0, 0)
    eb:SetWidth(W - 14 - 16 - 14)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

    local shownText = ""
    eb:SetScript("OnTextChanged", function(self, byUser)
        if byUser then self:SetText(shownText) end
    end)

    local function refresh()
        local log = N.DebugLog
        local first = math.max(1, #log - 199)
        shownText = table.concat(log, "\n", first, #log)
        eb:SetText(shownText)
        C_Timer.After(0, function()
            local h = math.max(eb:GetHeight() or 0, 20) + 8
            content:SetHeight(h)
            if scroll.SetOffset then scroll.SetOffset(math.max(0, h - scroll:GetHeight())) end
        end)
    end

    local clear = ActionButton(win, L["Clear log"], function()
        wipe(N.DebugLog)
        refresh()
    end)
    clear:SetSize(130, 24)
    clear:SetPoint("TOPLEFT", win, "TOPLEFT", 16, -(HEADER + 38))
    local all = ActionButton(win, L["Select all"], function()
        eb:SetFocus()
        eb:HighlightText()
    end)
    all:SetSize(130, 24)
    all:SetPoint("LEFT", clear, "RIGHT", 8, 0)

    N.OnDebugLog = function()
        if win:IsShown() then refresh() end
    end
    win:SetScript("OnShow", refresh)
    return win
end

function N.ShowDebugConsole()
    if not debugConsole then debugConsole = BuildDebugConsole() end
    debugConsole:SetShown(not debugConsole:IsShown())
end

function N.OptionsOpen() return window ~= nil and window:IsShown() end

function N.ToggleOptions()
    if not window then BuildWindow() end
    window:SetShown(not window:IsShown())
end

N:On("NUCLEUS_DB_READY", function()
    SLASH_NUCLEUS1 = "/nucleus"
    SLASH_NUCLEUS2 = "/nuc"
    SlashCmdList.NUCLEUS = function() N.ToggleOptions() end
    SLASH_NUCLEUSCONSOLE1 = "/nucconsole"
    SlashCmdList.NUCLEUSCONSOLE = function() N.ShowDebugConsole() end
end)

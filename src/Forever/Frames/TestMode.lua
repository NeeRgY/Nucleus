local _, ns = ...
local N = ns.N
local UF = N.UnitFrame


local TM = {}
N.TestMode = TM

local active = false
local containers = {}   -- key -> Frame
local pools = {}        -- key -> { buttons }

-- Sample names have a surname so the Name indicator's format (full / first / last) can be tried.
local NAMES = {
    "Ashvane Stormrider", "Brill Oakheart", "Cindra Ashfall", "Dorn Ironbrow", "Eyala Moonwhisper",
    "Fenn Brightwater", "Gwyn Duskwood", "Harlow Stonefist", "Isolde Frostmere", "Joro Blackthorn",
    "Kessa Dawnbringer", "Lyle Greycloak", "Mira Silverbrook", "Nils Wolfsbane", "Orin Highmountain",
    "Perah Sunstrider", "Quill Marshwalker", "Roan Emberstone", "Sable Nightshade", "Tavin Redwater",
    "Ula Windrunner", "Vex Shadowmend", "Wren Goldleaf", "Xander Ravenhill",
}
local CLASSES = N.Classic.CLASSES

-- Power each class runs on in Classic (a Druid changes with form; the mock shows caster form).
local CLASS_POWER = {
    WARRIOR = "RAGE", PALADIN = "MANA", HUNTER = "MANA", ROGUE = "ENERGY", PRIEST = "MANA",
    SHAMAN = "MANA", MAGE = "MANA", WARLOCK = "MANA", DRUID = "MANA",
}
local function mockPower(class)
    return CLASS_POWER[class] or "MANA"
end
local MOCK_BUFF_ICONS = { 135953, 136041, 135987, 136052 }
local MOCK_DEBUFFS = {
    { icon = 136207, dispelName = "Magic" },
    { icon = 132090, dispelName = "Poison" },
    { icon = 136182, dispelName = "Curse" },
    { icon = 132155, dispelName = "Disease" },
    { icon = 135812, dispelName = nil },
}

-- /nuctest cyr swaps the sample names for Cyrillic ones, to try the font and the transliteration.
local CYR_NAMES = {
    "Иван Петров", "Светлана Волкова", "Дмитрий Орлов", "Ёжик Лесной", "Щука Речная",
    "Юлия Зайцева", "Фёдор Громов", "Эльвира Жукова",
}
local cyrillic = false
local function sampleName(i)
    if cyrillic then return CYR_NAMES[(i - 1) % #CYR_NAMES + 1] end
    return NAMES[(i - 1) % #NAMES + 1]
end

local function mockAuras(i)
    local now = GetTime()
    local buffs, debuffs, dispels = {}, {}, {}
    local defensives, externals, offensives, crowd = {}, {}, {}, {}
    for k = 1, (i % 4) do
        buffs[k] = {
            icon = MOCK_BUFF_ICONS[(k - 1) % #MOCK_BUFF_ICONS + 1],
            applications = (k == 1) and 5 or 2,
            duration = 30, expirationTime = now + 30 - k * 5,
        }
    end
    for k = 1, (i % 3) do
        local d = MOCK_DEBUFFS[(i + k) % #MOCK_DEBUFFS + 1]
        debuffs[k] = {
            icon = d.icon, dispelName = d.dispelName,
            applications = (k == 2) and 3 or 2,
            duration = 18, expirationTime = now + 18 - k * 4,
        }
    end
    if i % 2 == 0 then
        local d = MOCK_DEBUFFS[i % 4 + 1]
        dispels[1] = { icon = d.icon, dispelName = d.dispelName, applications = 3,
                       duration = 12, expirationTime = now + 9 }
    end
    if i % 3 == 1 then
        defensives[1] = { icon = 135841, applications = 3, duration = 10, expirationTime = now + 7 }
    end
    if i % 4 == 2 then
        externals[1] = { icon = 135936, applications = 3, duration = 8, expirationTime = now + 5, sourceUnit = "player" }
    end
    if i % 5 == 0 then
        offensives[1] = { icon = 136048, applications = 3, duration = 20, expirationTime = now + 12 }
    end
    if i % 6 == 1 then
        crowd[1] = { icon = 136071, dispelName = "Magic", applications = 3, duration = 8, expirationTime = now + 5 }
    end
    return buffs, debuffs, dispels, defensives, externals, offensives, crowd
end

local ROLE_CYCLE = { "TANK", "HEALER", "DAMAGER" }
local PARTY_ROLES = { "TANK", "HEALER", "DAMAGER", "DAMAGER", "DAMAGER" }
local function roleOf(i, key)
    if key == "party" then return PARTY_ROLES[(i - 1) % #PARTY_ROLES + 1] end
    return ROLE_CYCLE[(i - 1) % 3 + 1]
end

local function mockFor(i, key)
    local buffs, debuffs, dispels, defensives, externals, offensives, crowd = mockAuras(i)
    return {
        buffs = buffs,
        debuffs = debuffs,
        dispels = dispels,
        defensives = defensives,
        externals = externals,
        offensives = offensives,
        crowd = crowd,
        outOfRange = (i == 3) or (i % 7 == 4),
        raidMarker = (i <= 8) and i or nil,
        privateMarker = (i % 3 == 0) and (i % 8 + 1) or nil,
        targetedBy = i % 3,
        combat = (i % 2 == 0),
        phased = (i == 4),
        summon = (i == 7),
        otherParty = (i == 10),
        name = sampleName(i),
        class = CLASSES[(i - 1) % #CLASSES + 1],
        hpMax = 100,
        hp = (i % 11 == 0) and 0 or ((i * 37) % 83) + 18,
        ppMax = 100,
        pp = (i * 53) % 101,
        ppType = mockPower(CLASSES[(i - 1) % #CLASSES + 1], roleOf(i, key)),
        dead = (i % 11 == 0),
        aggro = (i == 1),
        role = roleOf(i, key),
        isLeader = (i == 1),
        isSelf = (i == 1),
        raidRole = (i == 2 and "MAINTANK") or (i == 3 and "MAINASSIST") or nil,
        incHeal = (i % 4 == 0) and 30 or 0,
        absorb = (i % 5 == 0) and 35 or 0,
        healAbsorb = (i % 7 == 0) and 22 or 0,
        isTarget = (i == 2),
        readyCheck = ({ "ready", "notready", "waiting" })[(i - 1) % 3 + 1],
        statusRez = (i % 6 == 0),
        feignDeath = (i % 9 == 0),
        ghost = (i % 13 == 0),
        drinking = (i % 8 == 5),
        eating = (i % 8 == 6),
        summonStatus = (i % 6 == 3) and "pending" or (i % 6 == 4) and "accepted" or (i % 6 == 5) and "declined" or nil,
    }
end

local function cfgOf(key)
    return N.db[key]
end

local function count(key)
    local cfg = cfgOf(key)
    if key == "party" then
        local sp = cfg.showPlayer
        if N.PartyShowPlayer then sp = N.PartyShowPlayer() end
        return sp and 5 or 4
    end
    if key == "ownPet" or key == "npc" or key == "playerFrame" or key == "targetFrame" then return 1 end
    if key == "groupPets" or key == "partyTargets" then return 4 end
    if key == "spotlight" then return 3 end
    if key == "raid" then
        local groups = 0
        for g = 1, 8 do
            if not N.RaidGroupAllowed or N.RaidGroupAllowed(g) then groups = groups + 1 end
        end
        return math.max(1, groups) * 5
    end
    return math.min(cfg.maxColumns, 8) * cfg.unitsPerColumn
end

local function blockLayout(key, n)
    local cfg = cfgOf(key)
    local w, h, sp = cfg.width, cfg.height, cfg.spacing
    local colSp = cfg.columnSpacing or sp
    local horizontal = cfg.orientation == "horizontal"
    if key == "raid" and N.RaidGrid and N.RaidGrid.Active() then
        local l = N.RaidGrid.Layout()
        return 5, horizontal, l.w, l.h, colSp
    end
    local perCol = (key == "raid") and (cfg.groupBy == "GROUP" and 5 or cfg.unitsPerColumn) or n
    perCol = math.max(1, perCol)
    local cols = math.max(1, math.ceil(n / perCol))
    local rows = math.max(1, math.min(n, perCol))
    local totalW, totalH
    if horizontal then
        totalW, totalH = rows * w + (rows - 1) * sp, cols * h + (cols - 1) * colSp
    else
        totalW, totalH = cols * w + (cols - 1) * colSp, rows * h + (rows - 1) * sp
    end
    return perCol, horizontal, totalW, totalH, colSp
end

function TM.BlockSize(key)
    if not (N.db and N.db[key]) then return 0, 0 end
    local _, _, w, h = blockLayout(key, count(key))
    return w, h
end

local function place(container, key, pool, n)
    local cfg = cfgOf(key)
    local w, h, sp = cfg.width, cfg.height, cfg.spacing
    local perCol, horizontal, totalW, totalH, colSp = blockLayout(key, n)
    local rev = cfg.reverse

    local anchor = "TOPLEFT"
    if rev then anchor = horizontal and "TOPRIGHT" or "BOTTOMLEFT" end
    local sx = anchor:find("RIGHT") and -1 or 1
    local sy = anchor:find("BOTTOM") and 1 or -1

    container:SetSize(totalW, totalH)

    local grid = key == "raid" and N.RaidGrid and N.RaidGrid.Active() and N.RaidGrid.Layout() or nil
    for i = 1, n do
        local b = pool[i]
        b:SetSize(w, h)
        local idx = i - 1
        b:ClearAllPoints()
        if grid then
            local slot = grid.slots[math.floor(idx / 5) + 1]
            local pos = idx % 5
            local ux, uy = 0, 0
            if slot then
                if horizontal then
                    ux = slot.x + (rev and (grid.gw - w - pos * (w + sp)) or pos * (w + sp))
                    uy = slot.y
                else
                    ux = slot.x
                    uy = slot.y - (rev and (grid.gh - h - pos * (h + sp)) or pos * (h + sp))
                end
            end
            b:SetPoint("TOPLEFT", container, "TOPLEFT", ux, uy)
        else
            local col = math.floor(idx / perCol)
            local pos = idx % perCol
            local x, y
            if horizontal then
                x, y = pos * (w + sp), col * (h + colSp)
            else
                x, y = col * (w + colSp), pos * (h + sp)
            end
            b:SetPoint(anchor, container, anchor, sx * x, sy * y)
        end
    end
end

-- Corner the container hangs from, flipped for reversed growth like the live header (not for the raid grid).
local function anchorCorner(cfg, key)
    local corner = cfg.point
    if cfg.reverse and not (key == "raid" and N.RaidGrid and N.RaidGrid.Active()) then
        if cfg.orientation == "horizontal" then
            corner = corner:find("LEFT") and (corner:gsub("LEFT", "RIGHT")) or (corner:gsub("RIGHT", "LEFT"))
        else
            corner = corner:find("TOP") and (corner:gsub("TOP", "BOTTOM")) or (corner:gsub("BOTTOM", "TOP"))
        end
    end
    return corner
end

local function makeHandle(container, key)
    local M = N.Media
    container:SetMovable(true)
    container:SetClampedToScreen(true)
    local a = CreateFrame("Button", nil, container)
    a:SetFrameStrata("HIGH")
    a:EnableMouse(true)
    N.SkinPanel(a, { 0.10, 0.10, 0.10, 0.95 }, M.color.accent)
    local label = N.FontString(a, 10)
    label:SetPoint("CENTER")
    label:SetTextColor(M.color.accentBright[1], M.color.accentBright[2], M.color.accentBright[3])
    local title = N.L[({ party = "Party Frames", raid = "Raid Frames", ownPet = "Own Pet Frame",
        groupPets = "Group Pet Frames", npc = "NPC Companion Frames", partyTargets = "Party Target Frames",
        spotlight = "Spotlight Frame", playerFrame = "Player Frame", targetFrame = "Target Frame" })[key]]
    local function restyleHandle()
        local cfg = cfgOf(key)
        local flip = cfg.reverse and cfg.orientation ~= "horizontal" and true or false
        N.StyleMover(a, label, title, container, flip)
    end
    restyleHandle()
    a._restyle = restyleHandle
    a:RegisterForDrag("LeftButton")
    a:SetScript("OnDragStart", function()
        if N.MoverMayDrag() then container:StartMoving(); a._moving = true end
    end)
    a:SetScript("OnDragStop", function()
        if not a._moving then return end
        a._moving = nil
        container:StopMovingOrSizing()
        -- Measure the corner the container hangs from.
        local corner = anchorCorner(N.db[key], key)
        local mx, my = N.PointXY(container, corner)
        local ux, uy = N.PointXY(UIParent, N.db[key].point)
        N:Set(key .. ".x", N.Round(mx - ux))
        N:Set(key .. ".y", N.Round(my - uy))
        N:Fire("NUCLEUS_FRAME_MOVED", key)
    end)
    container.handle = a
end

local function syncHandles()
    for key, c in pairs(containers) do
        if c.handle then
            c.handle:SetShown(active and not N.db.locked and not c.attachPreview and N.MoverWanted(key))
            if c.handle._restyle then c.handle._restyle() end
        end
    end
end

-- Mock players in the header's order; slot i shows order[i].
local ROLE_RANK = { TANK = 1, HEALER = 2, DAMAGER = 3 }
local function testOrder(key, n)
    local order = {}
    for i = 1, n do order[i] = i end
    local cfg = N.db[key]
    if not cfg then return order end
    local isRaid = key == "raid"
    local o = cfg.ordering
    local custom = o and o.enabled
    local rank = ROLE_RANK
    local pins = {}
    if custom then
        rank = { [o.first or "TANK"] = 1, [o.second or "HEALER"] = 2, [o.third or "DAMAGER"] = 3 }
        for tok in (o.pinned or ""):gmatch("[^,;\n]+") do
            tok = strtrim(tok):lower()
            if tok ~= "" then pins[#pins + 1] = tok end
        end
    end
    local function nameOf(i) return NAMES[(i - 1) % #NAMES + 1]:lower() end
    local function classOf(i) return CLASSES[(i - 1) % #CLASSES + 1] end
    local function pinIndex(i)
        local name = nameOf(i)
        for k, pin in ipairs(pins) do
            if pin == name then return k end
        end
        return 1000
    end
    local groupBy = isRaid and cfg.groupBy or nil
    local byName = isRaid and cfg.sortMethod == "NAME" and #pins == 0
    local function primary(i)
        if custom then return rank[roleOf(i, key)] or 4 end
        if groupBy == "GROUP" then return math.floor((i - 1) / 5) end
        if groupBy == "CLASS" then return classOf(i) end
        if groupBy == "ROLE" then return ROLE_RANK[roleOf(i, key)] or 4 end
        return 0
    end
    table.sort(order, function(a, b)
        if #pins > 0 then
            local pa, pb = pinIndex(a), pinIndex(b)
            if pa ~= pb then return pa < pb end
        end
        local ra, rb = primary(a), primary(b)
        if ra ~= rb then return ra < rb end
        if byName then
            local na, nb = nameOf(a), nameOf(b)
            if na ~= nb then return na < nb end
        end
        return a < b
    end)
    return order
end

local PET_NAMES = { ownPet = { "Fenrir" }, groupPets = { "Spirit Wolf", "Imp", "Ghoul", "Water Elemental" }, npc = { "Brann" },
    partyTargets = { "Defias Thug", "Kobold", "Murloc", "Boar" } }

local function buildKey(key, force)
    if not force and not cfgOf(key).enabled and not N.PET_KEYS[key]
        and key ~= "spotlight" and key ~= "playerFrame" and key ~= "targetFrame" then return end

    local container = containers[key]
    if not container then
        container = CreateFrame("Frame", nil, UIParent)
        containers[key] = container
        pools[key] = {}
        makeHandle(container, key)
    end
    local cfg = cfgOf(key)
    container:ClearAllPoints()
    container:SetPoint(anchorCorner(cfg, key), UIParent, cfg.point, cfg.x, cfg.y)
    container:SetSize(cfg.width, cfg.height)

    local pool = pools[key]
    local n = count(key)
    local order = (key == "party" or key == "raid") and testOrder(key, n) or nil
    for i = 1, n do
        local b = pool[i]
        if not b then
            b = CreateFrame("Button", nil, container)
            b:RegisterForClicks("AnyUp")
            UF.CreateVisual(b, key)
            b._testMode = true
            pool[i] = b
        end
        UF.LayoutBars(b)
        b:Show()
        local mock = mockFor(order and order[i] or (key == "targetFrame" and 2 or i), key)
        if key == "playerFrame" then
            -- The player frame previews the actual player.
            mock.name = N.WithSurname(UnitName("player")) or mock.name
            mock.class = select(2, UnitClass("player")) or mock.class
            mock.isSelf = true
        elseif key == "targetFrame" then
            mock.name = L["Target Frame"]
            mock.isSelf = false
        end
        if N.PET_KEYS[key] then
            mock.name = PET_NAMES[key][(i - 1) % #PET_NAMES[key] + 1]
            mock.role, mock.isLeader, mock.readyCheck, mock.raidMarker, mock.raidRole = nil, false, nil, nil, nil; mock.privateMarker = nil
        end
        UF.ApplyMock(b, mock)
        b:SetAlpha(mock.outOfRange and (cfg.appearance.outOfRangeAlpha or 0.45) or 1)
    end
    for i = n + 1, #pool do pool[i]:Hide() end

    place(container, key, pool, n)
    if key == "raid" and N.GroupLabels then N.GroupLabels.UpdateMock(pool, n) end
    container:Show()
    syncHandles()

    C_Timer.After(0, function()
        if not active then return end
        for i = 1, n do
            if pool[i]:IsShown() then UF.ApplyMock(pool[i], pool[i]._mock) end
        end
    end)
    return true
end

local function attachPreview(key)
    local c = containers[key]
    local pool, owners = pools[key], pools.party
    if not (c and pool and owners) then return end
    local cfg = N.db[key]
    local which = (key == "ownPet") and { 1 } or (key == "partyTargets") and { 1, 2, 3, 4 } or { 3, 5 }
    for i = 1, #pool do pool[i]:Hide() end
    for i, oi in ipairs(which) do
        local b, ob = pool[i], owners[oi]
        if b and ob and ob:IsShown() then
            N.HeaderGroup.AttachTo(b, ob, cfg)
            b:SetAlpha(1)
            b:Show()
        end
    end
end

local NPC_SIDES = {
    RIGHT = { "TOPLEFT", "TOPRIGHT" }, LEFT = { "TOPRIGHT", "TOPLEFT" },
    TOP = { "BOTTOMLEFT", "TOPLEFT" }, BOTTOM = { "TOPLEFT", "BOTTOMLEFT" },
}
local SECTION_KEYS = { "party", "raid", "ownPet", "groupPets", "npc", "partyTargets", "spotlight", "playerFrame", "targetFrame" }
local function rebuild()
    if not active then return end
    local edited = N:Mode()
    local extra = N.db.testSections or {}
    for _, key in ipairs(SECTION_KEYS) do
        -- The player / target frames also preview beside the group frames while they are switched on.
        local groupCtx = edited == "party" or edited == "playerFrame" or edited == "targetFrame"
            or extra.party == true or extra.playerFrame == true or extra.targetFrame == true
        local want = key == edited or extra[key] == true
            or (key == "playerFrame" and N.db.playerFrame.enabled and groupCtx)
            or (key == "targetFrame" and N.db.targetFrame.enabled and groupCtx)
        if want then
            local attached = (key == "ownPet" or key == "groupPets" or key == "partyTargets") and N.db[key].attachEnabled
            if attached then
                buildKey("party", true)
                if containers.party then containers.party:Show() end
            end
            local kc = cfgOf(key)
            local hostKey = (key == "npc" and kc.attachEnabled) and (edited == "raid" and "raid" or "party") or nil
            if key == "playerFrame" and N.PlayerAttached() then hostKey = "party" end
            if key == "targetFrame" and N.TargetAttached() then hostKey = "playerFrame" end
            local mirrored = key == "targetFrame" and N.TargetMirrored()
            local hosted = (key == "ownPet" or key == "groupPets" or key == "spotlight")
                and not (key ~= "spotlight" and kc.attachEnabled)
            if hosted then
                -- the raid frames when the raid is tested, else the group frames; the other one when only that is on
                local ctx = (edited == "raid" or extra.raid == true) and "raid" or "party"
                local on = { party = kc.hostEnabled, raid = kc.raidHostEnabled }
                if not on[ctx] then ctx = (ctx == "raid") and "party" or "raid" end
                if on[ctx] then hostKey, hosted = ctx, ctx else hosted = nil end
            end
            if hostKey then
                -- The player frame is built (and placed on its own host) in its own turn of this loop.
                if hostKey ~= "playerFrame" then buildKey(hostKey, true) end
                if containers[hostKey] then containers[hostKey]:Show() end
            end
            local built = buildKey(key)
            if containers[key] then
                containers[key].attachPreview = (attached or hostKey) and true or false
                if not built then containers[key]:Hide() end
            end
            if attached and built then attachPreview(key) end
            if hostKey and built and containers[hostKey] then
                local cfg = cfgOf(key)
                local side, gap, shift = cfg.attachSide, cfg.attachGap or 2, cfg.attachShift or 0
                if hosted == "raid" then
                    side, gap, shift = cfg.raidHostSide, cfg.raidHostGap or 4, cfg.raidHostShift or 0
                elseif hosted then
                    side, gap, shift = cfg.hostSide, cfg.hostGap or 4, cfg.hostShift or 0
                end
                local s = NPC_SIDES[side] or NPC_SIDES.RIGHT
                local x, y = gap, shift
                if side == "LEFT" then x, y = -gap, shift
                elseif side == "TOP" then x, y = shift, gap
                elseif side == "BOTTOM" then x, y = shift, -gap end
                containers[key]:ClearAllPoints()
                containers[key]:SetPoint(s[1], containers[hostKey], s[2], x, y)
            end
            if mirrored and built and containers.playerFrame then
                -- The preview of the target copies the preview of the player frame, flipped on the X axis.
                local pl, pt = containers.playerFrame:GetLeft(), containers.playerFrame:GetTop()
                if pl and pt then
                    containers[key]:ClearAllPoints()
                    containers[key]:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -pl, pt - UIParent:GetHeight())
                end
            end
        elseif containers[key] then
            containers[key]:Hide()
        end
    end
    syncHandles()
end
TM.Rebuild = rebuild

local function setRealHeadersShown(shown)
    for _, header in pairs(N.headers or {}) do
        header:SetAlpha(shown and 1 or 0)
    end
end

function TM.Set(on)
    on = on and true or false
    if on == active then return end
    active = on
    if on then
        setRealHeadersShown(false)
        rebuild()
    else
        setRealHeadersShown(true)
        for _, c in pairs(containers) do c:Hide() end
    end
    N:Fire("NUCLEUS_TEST_MODE", active)
end

function TM.Toggle() TM.Set(not active) end

function TM.ToggleCyrillic()
    cyrillic = not cyrillic
    if active then rebuild() else TM.Set(true) end
    N:Print(cyrillic and "Test Mode: Cyrillic sample names on (/nuctest cyr again to switch back)" or "Test Mode: normal sample names")
end
function TM.IsActive() return active end

function TM.Init()
    N:On("NUCLEUS_SETTING_CHANGED", function(_, section)
        if active and (N.GROUP_KEYS[section] or section == "testSections" or section == "testHidden") then
            rebuild()
        end
    end)
    N:On("NUCLEUS_SETTING_CHANGED", function(_, _, path)
        if path == "locked" or path == "moverMode" or path == "moverSize" or path == "moverStyle" or path == "moverHover"
            or path == "moverBarWidth" or path == "moverX" or path == "moverY" then
            syncHandles()
        end
    end)
    N:On("NUCLEUS_EDIT_MODE", function()
        if active then rebuild() end
    end)
end

local _, ns = ...
local N = ns.N
local M = N.Media
local L = N.L
local UnitExists, UnitIsUnit, UnitIsConnected, UnitIsDeadOrGhost = UnitExists, UnitIsUnit, UnitIsConnected, UnitIsDeadOrGhost

-- Unit frame visual layer shared by the group frames (real units) and test mode (mock data).

local UF = {}
N.UnitFrame = UF

local Abbrev = _G.AbbreviateNumbers or function(v)
    if v >= 1e6 then return string.format("%.1fM", v / 1e6) end
    if v >= 1e3 then return string.format("%.0fK", v / 1e3) end
    return tostring(v)
end

-- Text templates: {p} percent, {v} value, {m} max, {d} deficit; one gsub pass keeps arguments in order.
local function applyCustomFormat(fs, tmpl, val, valMax, pct)
    local args = {}
    local spec = (tmpl or ""):gsub("%%", "%%%%")
    spec = spec:gsub("{(%a)}", function(tok)
        -- A token with a nil value is dropped: a "%d" without an argument would make SetFormattedText throw.
        if tok == "p" then
            if pct == nil then return "" end
            args[#args + 1] = pct
            return "%d%%"
        elseif tok == "v" then
            if val == nil then return "" end
            args[#args + 1] = val
            return "%d"
        elseif tok == "m" then
            if valMax == nil then return "" end
            args[#args + 1] = valMax
            return "%d"
        elseif tok == "d" then
            if N.IsSecret(val) or N.IsSecret(valMax) or not valMax then return "" end
            args[#args + 1] = valMax - val
            return "%d"
        end
        return "{" .. tok .. "}"
    end)
    fs:SetFormattedText(spec, unpack(args))
end

-- The first n characters of a UTF-8 string (a name), whole characters only.
local function limitChars(str, n)
    local i, count, len = 1, 0, #str
    while i <= len do
        local ch = str:byte(i)
        count = count + 1
        if count > n then return str:sub(1, i - 1) end
        i = i + ((ch >= 240 and 4) or (ch >= 224 and 3) or (ch >= 192 and 2) or 1)
    end
    return str
end

local UNIT_EVENTS = {
    "UNIT_HEALTH", "UNIT_MAXHEALTH",
    "UNIT_NAME_UPDATE", "UNIT_CONNECTION", "UNIT_FLAGS",
    "UNIT_THREAT_SITUATION_UPDATE",
    "UNIT_HEAL_PREDICTION", "UNIT_ABSORB_AMOUNT_CHANGED",
    "UNIT_HEAL_ABSORB_AMOUNT_CHANGED",
}
-- Power events are registered only while the power bar or its text is shown.
local POWER_EVENTS = { "UNIT_POWER_UPDATE", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER" }


local function snap(frame, v)
    local PU = _G.PixelUtil
    if PU and PU.GetNearestPixelSize and frame and frame.GetEffectiveScale then
        local s = frame:GetEffectiveScale()
        if s and s > 0 then
            local r = PU.GetNearestPixelSize(math.abs(v), s, 1)
            return v < 0 and -r or r
        end
    end
    return v
end

-- Health fill direction: right (default), up or down.
local function fillMode(b)
    local g = b.groupKey and N.db[b.groupKey]
    local m = g and g.appearance and g.appearance.healthFill
    if m == "up" or m == "down" then return m end
    return "right"
end
UF.FillMode = fillMode

-- Anchors a texture over the filled part of the health bar, or over the empty part with loss = true.
function UF.AnchorFill(tex, b, loss)
    local hb = b.health
    local ft = hb:GetStatusBarTexture()
    tex:ClearAllPoints()
    if not loss then
        tex:SetAllPoints(ft)
        return
    end
    local m = fillMode(b)
    if m == "up" then
        tex:SetPoint("TOPLEFT", hb, "TOPLEFT")
        tex:SetPoint("BOTTOMRIGHT", ft, "TOPRIGHT")
    elseif m == "down" then
        tex:SetPoint("TOPLEFT", ft, "BOTTOMLEFT")
        tex:SetPoint("BOTTOMRIGHT", hb, "BOTTOMRIGHT")
    else
        tex:SetPoint("TOPLEFT", ft, "TOPRIGHT")
        tex:SetPoint("BOTTOMRIGHT", hb, "BOTTOMRIGHT")
    end
end

function UF.CreateVisual(b, key)
    if b._nucVisual then return end
    b._nucVisual = true
    b.groupKey = key

    N.SkinPanel(b, M.color.frameBg)

    local health = CreateFrame("StatusBar", nil, b)
    health:SetPoint("TOPLEFT", snap(b, 1), snap(b, -1))
    N.SkinBar(health)
    b.health = health

    -- Heal / absorb bars: StatusBars on health's scale, so SetValue needs no arithmetic on secrets.
    local overlayClip = CreateFrame("Frame", nil, b)
    overlayClip:SetAllPoints(health)
    overlayClip:SetClipsChildren(true)
    overlayClip:SetFrameLevel(health:GetFrameLevel() + 1)
    b.overlayClip = overlayClip

    local fillTex = health:GetStatusBarTexture()

    local function overlayBar()
        local bar = CreateFrame("StatusBar", nil, overlayClip)
        bar:SetStatusBarTexture(M.flat)
        bar:SetPoint("TOPLEFT", fillTex, "TOPRIGHT", 0, 0)
        bar:SetPoint("BOTTOMLEFT", fillTex, "BOTTOMRIGHT", 0, 0)
        return bar
    end

    b.healPredict = overlayBar()
    -- Your own share, drawn over the total.
    b.healPredictOwn = overlayBar()
    b.healPredictOwn:SetFrameLevel(b.healPredict:GetFrameLevel() + 1)

    -- Shield: the raw absorb amount is fine, overlayClip cuts off whatever passes the bar's right edge.
    b.absorb = overlayBar()

    -- Second bar for the shield part beyond the missing health, from the right edge.
    local fillClip = CreateFrame("Frame", nil, b)
    fillClip:SetPoint("TOPLEFT", health, "TOPLEFT")
    fillClip:SetPoint("BOTTOMRIGHT", fillTex, "BOTTOMRIGHT")
    fillClip:SetClipsChildren(true)
    fillClip:SetFrameLevel(health:GetFrameLevel() + 2)
    b.absorbFillClip = fillClip
    local absorbOver = CreateFrame("StatusBar", nil, fillClip)
    absorbOver:SetStatusBarTexture(M.flat)
    absorbOver:SetReverseFill(true)
    absorbOver:SetPoint("TOPRIGHT", health, "TOPRIGHT", 0, 0)
    absorbOver:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT", 0, 0)
    b.absorbOver = absorbOver

    -- Heal-absorb eats into the filled health, so it fills backwards from the same edge.
    local healAbsorb = CreateFrame("StatusBar", nil, overlayClip)
    healAbsorb:SetStatusBarTexture(M.flat)
    healAbsorb:SetReverseFill(true)
    healAbsorb:SetPoint("TOPRIGHT", fillTex, "TOPRIGHT", 0, 0)
    healAbsorb:SetPoint("BOTTOMRIGHT", fillTex, "BOTTOMRIGHT", 0, 0)
    b.healAbsorb = healAbsorb

    -- Overshield spark: shown when the calculator reports an overflow (see render()).
    local overAbsorb = overlayClip:CreateTexture(nil, "OVERLAY")
    overAbsorb:SetTexture(M.flat)
    overAbsorb:SetColorTexture(0.75, 0.90, 1.00, 0.9)
    overAbsorb:SetWidth(2)
    overAbsorb:SetPoint("TOP", health)
    overAbsorb:SetPoint("BOTTOM", health)
    overAbsorb:SetPoint("RIGHT", health, "RIGHT", 0, 0)
    overAbsorb:Hide()
    b.overAbsorb = overAbsorb

    -- The clamp mode is re-applied before every call in render() because it doesn't reliably stick.
    if _G.CreateUnitHealPredictionCalculator then
        b.healCalc = CreateUnitHealPredictionCalculator()
    end

    local power = CreateFrame("StatusBar", nil, b)
    power:SetPoint("BOTTOMLEFT", 1, 1)
    power:SetPoint("BOTTOMRIGHT", -1, 1)
    power:SetHeight(4)
    N.SkinBar(power)
    b.power = power

    local overlay = CreateFrame("Frame", nil, b)
    overlay:SetAllPoints(b)
    overlay:SetFrameLevel(math.max(health:GetFrameLevel(), power:GetFrameLevel()) + 4)
    b.overlay = overlay

    local top = CreateFrame("Frame", nil, b)
    top:SetAllPoints(b)
    top:SetFrameLevel(overlay:GetFrameLevel() + 50)
    b.topOverlay = top

    -- Target / mouseover outline textures; points and size are set in applyOutlineStyle / LayoutBars.
    local function makeOutline()
        local edges = {}
        for _ = 1, 4 do
            local t = overlay:CreateTexture(nil, "OVERLAY", nil, 1)
            t:SetTexture(M.flat)
            t:Hide()
            edges[#edges + 1] = t
        end
        return edges
    end
    b.targetEdges = makeOutline()
    b.hoverEdges = makeOutline()
    b.frameEdges = {}
    for i = 1, 4 do
        local t = overlay:CreateTexture(nil, "OVERLAY", nil, 0)
        t:SetTexture(M.flat)
        t:Hide()
        b.frameEdges[i] = t
    end

    local nameText = N.FontString(overlay, 11)
    nameText:SetJustifyH("CENTER")
    nameText:SetWordWrap(false)
    b.nameText = nameText

    local hpText = N.FontString(overlay, 10)
    hpText:SetJustifyH("CENTER")
    hpText:SetTextColor(0.85, 0.85, 0.87)
    b.hpText = hpText

    local deadText = N.FontString(overlay, 10)
    deadText:SetJustifyH("CENTER")
    deadText:Hide()
    b.deadText = deadText

    local powerText = N.FontString(overlay, 9)
    powerText:SetJustifyH("CENTER")
    powerText:Hide()
    b.powerText = powerText

    if N.Indicators then N.Indicators.Build(b) end
    if N.Auras then N.Auras.Create(b) end
    if N.Tooltip then N.Tooltip.Attach(b) end

    UF.LayoutBars(b)
end

-- Preview mask: button._previewOnly = <element name> hides everything else.
local function pShow(b, name)
    if b._testMode and (N.db.testHidden or {})[name] then return false end
    return (not b._previewOnly) or b._previewOnly == name
        or (b._previewOnly == "actions" and name == "name")
end

local function pOn(b, name, enabled)
    if b._testMode and (N.db.testHidden or {})[name] then return false end
    return enabled or b._previewOnly == name or (b._previewOnly == "actions" and name == "name")
end

local OUTLINES = { thin = "OUTLINE", thick = "THICKOUTLINE", none = "", shadow = "" }
function UF.Outline(o)
    return OUTLINES[o and o.outline or "thin"] or "OUTLINE"
end

-- "shadow": a drop shadow instead of an outline.
function UF.Shadow(fs, o)
    if o and o.outline == "shadow" then
        fs:SetShadowColor(0, 0, 0, 1)
        fs:SetShadowOffset(1, -1)
    else
        fs:SetShadowOffset(0, 0)
    end
end

local function styleText(fs, o, dim)
    fs:SetFont(M.font, o.size or 11, UF.Outline(o))
    UF.Shadow(fs, o)
    local c = (dim and M.color.textDim) or o.color or M.color.text
    fs:SetTextColor(c[1], c[2], c[3])
end

-- The bundled font lacks Cyrillic and CJK glyphs: such names use a Blizzard font.
local function glyphFont(text)
    if type(text) ~= "string" or N.IsSecret(text) then return false end
    if text:find("[\208-\212]") then return "Fonts/FRIZQT___CYR.TTF" end
    if text:find("[\234-\237]") then return "Fonts/2002.TTF" end
    if text:find("[\227-\233]") then return "Fonts/ARKai_T.ttf" end
    return false
end

local function setNameFont(b, o, text)
    local gf = glyphFont(text)
    if gf == b._nameGlyph then return end
    b._nameGlyph = gf
    local fs = b.nameText
    if not (gf and fs:SetFont(gf, o.size or 11, UF.Outline(o))) then
        b._nameGlyph = false
        fs:SetFont(M.font, o.size or 11, UF.Outline(o))
    end
    UF.Shadow(fs, o)
end

-- 9-point text placement: { point, justifyH, justifyV, inset x, inset y }.
local ANCHORS = {
    topleft     = { "TOPLEFT",     "LEFT",   "TOP",     2, -2 },
    top         = { "TOP",         "CENTER", "TOP",     0, -2 },
    topright    = { "TOPRIGHT",    "RIGHT",  "TOP",    -2, -2 },
    left        = { "LEFT",        "LEFT",   "MIDDLE",  2,  0 },
    center      = { "CENTER",      "CENTER", "MIDDLE",  0,  0 },
    right       = { "RIGHT",       "RIGHT",  "MIDDLE", -2,  0 },
    bottomleft  = { "BOTTOMLEFT",  "LEFT",   "BOTTOM",  2,  2 },
    bottom      = { "BOTTOM",      "CENTER", "BOTTOM",  0,  2 },
    bottomright = { "BOTTOMRIGHT", "RIGHT",  "BOTTOM", -2,  2 },
}
UF.TEXT_POSITIONS = { "topleft", "top", "topright", "left", "center", "right",
                      "bottomleft", "bottom", "bottomright" }

-- o = the indicator's settings; dy = shift when name and health text share the middle.
local function placeText(fs, host, o, dy)
    local a = ANCHORS[o.position or "center"] or ANCHORS.center
    fs:ClearAllPoints()
    fs:SetPoint(a[1], host, a[1], a[4] + (o.x or 0), a[5] + (o.y or 0) + (dy or 0))
    fs:SetJustifyH(a[2])
    fs:SetJustifyV(a[3])
    -- A new justification only shows once the text is laid out again, and an unchanged text is not.
    local just = a[2] .. a[3]
    if fs._nucJust ~= just then
        fs._nucJust = just
        local ok, text = pcall(fs.GetText, fs)
        fs:SetText("")
        if ok and text ~= nil then pcall(fs.SetText, fs, text) end
    end
end

UF.PlaceText = placeText

local function applyShieldStyle(bar, cfg)
    local tex = M.shieldTextures[cfg.style] or M.flat
    bar:SetStatusBarTexture(tex)
    local fill = bar:GetStatusBarTexture()
    if fill then
        fill:SetDrawLayer("ARTWORK")
        if fill.SetHorizTile then fill:SetHorizTile(cfg.style == "striped") end
    end
    local c = cfg.color or { 1, 1, 1 }
    bar:SetStatusBarColor(c[1], c[2], c[3], cfg.opacity or 1)
end

-- Outline edges in TOP / BOTTOM / LEFT / RIGHT order, growing outward; TOP / BOTTOM take the corners.
local MARGIN = 0
local function applyOutlineStyle(edges, cfg)
    local c = cfg.color or { 1, 1, 1 }
    local th = snap(edges[1]:GetParent(), cfg.thickness or 1)
    local top, bottom, left, right = edges[1], edges[2], edges[3], edges[4]
    local reach = MARGIN + th

    local alpha = cfg.enabled == false and 0 or (cfg.opacity or 1)
    for i = 1, 4 do edges[i]:SetColorTexture(c[1], c[2], c[3], alpha) end

    top:ClearAllPoints()
    top:SetPoint("TOPLEFT", top:GetParent(), "TOPLEFT", -reach, reach)
    top:SetPoint("TOPRIGHT", top:GetParent(), "TOPRIGHT", reach, reach)
    top:SetHeight(th)

    bottom:ClearAllPoints()
    bottom:SetPoint("BOTTOMLEFT", bottom:GetParent(), "BOTTOMLEFT", -reach, -reach)
    bottom:SetPoint("BOTTOMRIGHT", bottom:GetParent(), "BOTTOMRIGHT", reach, -reach)
    bottom:SetHeight(th)

    left:ClearAllPoints()
    left:SetPoint("TOPLEFT", left:GetParent(), "TOPLEFT", -reach, MARGIN)
    left:SetPoint("BOTTOMLEFT", left:GetParent(), "BOTTOMLEFT", -reach, -MARGIN)
    left:SetWidth(th)

    right:ClearAllPoints()
    right:SetPoint("TOPRIGHT", right:GetParent(), "TOPRIGHT", reach, MARGIN)
    right:SetPoint("BOTTOMRIGHT", right:GetParent(), "BOTTOMRIGHT", reach, -MARGIN)
    right:SetWidth(th)
end

local function applyFrameBorder(b, cfg)
    cfg = cfg or { enabled = true, thickness = 1, color = { 0, 0, 0 } }
    local on = cfg.enabled ~= false
    local c = cfg.color or { 0, 0, 0 }
    local th = snap(b, cfg.thickness or 1)
    local top, bottom, left, right = b.frameEdges[1], b.frameEdges[2], b.frameEdges[3], b.frameEdges[4]
    for i = 1, 4 do
        b.frameEdges[i]:SetColorTexture(c[1], c[2], c[3], 1)
        b.frameEdges[i]:SetShown(on)
    end
    top:ClearAllPoints()
    top:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
    top:SetPoint("TOPRIGHT", b, "TOPRIGHT", 0, 0)
    top:SetHeight(th)
    bottom:ClearAllPoints()
    bottom:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
    bottom:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0)
    bottom:SetHeight(th)
    left:ClearAllPoints()
    left:SetPoint("TOPLEFT", b, "TOPLEFT", 0, -th)
    left:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, th)
    left:SetWidth(th)
    right:ClearAllPoints()
    right:SetPoint("TOPRIGHT", b, "TOPRIGHT", 0, -th)
    right:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, th)
    right:SetWidth(th)
    N.SetPanelBorder(b, { 0, 0, 0, 0 })
end

-- Whether this unit's role may show a power bar; unknown / secret roles are allowed.
function UF.PowerAllowed(b)
    local pb = N.db[b.groupKey].indicators.powerBar
    local role
    if b._mock then role = b._mock.role
    elseif b.unit then role = UnitGroupRolesAssigned(b.unit) end
    -- No role assigned (solo, or none picked): your own role comes from the specialization.
    if b.unit and not b._mock and (role == nil or (not N.IsSecret(role) and role == "NONE")) then
        local me = UnitIsUnit(b.unit, "player")
        if me ~= nil and not N.IsSecret(me) and me then
            local _, specRole = N.Profiles.GetSpec()
            if specRole then role = specRole end
        end
    end
    if role == nil or N.IsSecret(role) then return true end
    local class = b.class
    if class == nil or N.IsSecret(class) then return true end
    local byClass = pb.filter and pb.filter[class]
    return not (byClass and byClass[role] == false)
end

-- Height the shown power bar takes at the bottom: icons on a bottom point sit above it.
function N.PowerInset(b)
    local pb = b.power
    if not (pb and pb:IsShown()) then return 0 end
    local o = N.db[b.groupKey].indicators.powerBar
    if o.position == "top" or o.position == "left" or o.position == "right" then return 0 end
    return (o.height or 4) + (o.y or 0)
end

-- Registers or drops the power events as the power bar / power text appears and disappears.
local function syncPowerEvents(b)
    local unit = b.unit
    if not unit then return end
    local pb = N.db[b.groupKey].indicators.powerBar
    local want = (pb.enabled and b._powerShown) and true or false
    if b._powerEvents == want then return end
    b._powerEvents = want
    for _, ev in ipairs(POWER_EVENTS) do
        if want then b:RegisterUnitEvent(ev, unit) else b:UnregisterEvent(ev) end
    end
end

-- Orients the health bar and re-anchors every overlay bar to the edge of its fill.
local function layoutFill(b, appearance)
    local hb = b.health
    local mode = fillMode(b)
    local vert, rev = mode ~= "right", mode == "down"
    local orient = vert and "VERTICAL" or "HORIZONTAL"
    hb:SetOrientation(orient)
    hb:SetReverseFill(rev)

    local ft = hb:GetStatusBarTexture()
    local hw, hh = hb:GetWidth() or 0, hb:GetHeight() or 0

    -- Only one edge is anchored to the fill, so the length along the fill needs an explicit size.
    local function prepare(bar)
        bar:ClearAllPoints()
        bar:SetOrientation(orient)
        if vert then
            bar:SetWidth(0)
            bar:SetHeight(hh)
        else
            bar:SetHeight(0)
            bar:SetWidth(hw)
        end
    end
    -- Continues the fill past its leading edge.
    local function forward(bar)
        prepare(bar)
        bar:SetReverseFill(rev)
        if not vert then
            bar:SetPoint("TOPLEFT", ft, "TOPRIGHT", 0, 0)
            bar:SetPoint("BOTTOMLEFT", ft, "BOTTOMRIGHT", 0, 0)
        elseif rev then
            bar:SetPoint("TOPLEFT", ft, "BOTTOMLEFT", 0, 0)
            bar:SetPoint("TOPRIGHT", ft, "BOTTOMRIGHT", 0, 0)
        else
            bar:SetPoint("BOTTOMLEFT", ft, "TOPLEFT", 0, 0)
            bar:SetPoint("BOTTOMRIGHT", ft, "TOPRIGHT", 0, 0)
        end
    end
    -- Grows back from the leading edge of `to` (the fill or the whole bar).
    local function backward(bar, to)
        prepare(bar)
        bar:SetReverseFill(not rev)
        if not vert then
            bar:SetPoint("TOPRIGHT", to, "TOPRIGHT", 0, 0)
            bar:SetPoint("BOTTOMRIGHT", to, "BOTTOMRIGHT", 0, 0)
        elseif rev then
            bar:SetPoint("BOTTOMLEFT", to, "BOTTOMLEFT", 0, 0)
            bar:SetPoint("BOTTOMRIGHT", to, "BOTTOMRIGHT", 0, 0)
        else
            bar:SetPoint("TOPLEFT", to, "TOPLEFT", 0, 0)
            bar:SetPoint("TOPRIGHT", to, "TOPRIGHT", 0, 0)
        end
    end

    forward(b.healPredict)
    forward(b.healPredictOwn)
    if b.overheal then forward(b.overheal) end
    if appearance.absorb.invertFill then backward(b.absorb, hb) else forward(b.absorb) end
    backward(b.absorbOver, hb)
    backward(b.healAbsorb, ft)

    local clip = b.absorbFillClip
    clip:ClearAllPoints()
    if mode == "up" then
        clip:SetPoint("BOTTOMLEFT", hb, "BOTTOMLEFT")
        clip:SetPoint("TOPRIGHT", ft, "TOPRIGHT")
    else
        clip:SetPoint("TOPLEFT", hb, "TOPLEFT")
        clip:SetPoint("BOTTOMRIGHT", ft, "BOTTOMRIGHT")
    end

    local spark = b.overAbsorb
    spark:ClearAllPoints()
    if vert then
        spark:SetWidth(0)
        spark:SetHeight(2)
        local edge = rev and "BOTTOM" or "TOP"
        spark:SetPoint(edge .. "LEFT", hb, edge .. "LEFT", 0, 0)
        spark:SetPoint(edge .. "RIGHT", hb, edge .. "RIGHT", 0, 0)
    else
        spark:SetHeight(0)
        spark:SetWidth(2)
        spark:SetPoint("TOP", hb)
        spark:SetPoint("BOTTOM", hb)
        spark:SetPoint("RIGHT", hb, "RIGHT", 0, 0)
    end

    local strip = b.overhealClip
    if strip then
        local oh = appearance.healPredict.overheal or {}
        local size = oh.mode == "edge" and (oh.edgeWidth or 3) or (oh.length or 40)
        strip:ClearAllPoints()
        if not vert then
            strip:SetPoint("TOPLEFT", b, "TOPRIGHT", 0, 0)
            strip:SetPoint("BOTTOMLEFT", b, "BOTTOMRIGHT", 0, 0)
            strip:SetHeight(0)
            strip:SetWidth(size)
        elseif rev then
            strip:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, 0)
            strip:SetPoint("TOPRIGHT", b, "BOTTOMRIGHT", 0, 0)
            strip:SetWidth(0)
            strip:SetHeight(size)
        else
            strip:SetPoint("BOTTOMLEFT", b, "TOPLEFT", 0, 0)
            strip:SetPoint("BOTTOMRIGHT", b, "TOPRIGHT", 0, 0)
            strip:SetWidth(0)
            strip:SetHeight(size)
        end
    end
end

function UF.LayoutBars(b)
    local ind = N.db[b.groupKey].indicators
    local appearance = N.db[b.groupKey].appearance
    local pb = ind.powerBar
    b._powerShown = UF.PowerAllowed(b)
    local ph = (pOn(b, "powerBar", pb.enabled) and b._powerShown and (pb.height or 4)) or 0

    -- Changing the texture resets the tint, so SetStatusBarColor is re-applied by the next render().
    N.SetBarTexture(b.health, appearance.barTexture)
    N.SetBarTexture(b.power, appearance.barTexture)
    -- Background opacity: empty part of the bars and the frame fill.
    local bgOpacity = appearance.backgroundOpacity or 1
    if appearance.healthInverted then
        N.SetBarLossColor(b.health, { 1, 1, 1, 1 }, bgOpacity) -- tinted per render with the health color
    else
        N.SetBarLossColor(b.health, appearance.healthLossColor, bgOpacity)
        b.health._nucLoss:SetVertexColor(1, 1, 1, 1)
    end
    N.SetBarLossColor(b.power, appearance.healthLossColor, bgOpacity)
    local fc = M.color.frameBg
    b._nucFill:SetColorTexture(fc[1], fc[2], fc[3], (fc[4] or 1) * bgOpacity)

    applyShieldStyle(b.absorb, appearance.absorb)
    applyShieldStyle(b.absorbOver, appearance.absorb)
    applyShieldStyle(b.healAbsorb, appearance.healAbsorb)
    applyOutlineStyle(b.targetEdges, appearance.targetBorder)
    applyOutlineStyle(b.hoverEdges, appearance.hoverBorder)
    applyFrameBorder(b, appearance.frameBorder)
    applyShieldStyle(b.healPredict, { style = "flat", color = appearance.healPredict.color,
        opacity = appearance.healPredict.opacity })
    applyShieldStyle(b.healPredictOwn, { style = "flat", color = appearance.healPredict.ownColor or { 0.35, 1.00, 0.45 },
        opacity = appearance.healPredict.opacity })

    b.power:SetShown(pOn(b, "powerBar", pb.enabled) and b._powerShown and pShow(b, "powerBar"))
    -- The bar sits along one edge; left and right make it vertical. Health gives up the strip it takes.
    local pos = pb.position
    if pos ~= "top" and pos ~= "left" and pos ~= "right" then pos = "bottom" end
    local thick, ox, oy = pb.height or 4, pb.x or 0, pb.y or 0
    b.power:ClearAllPoints()
    if pos == "left" or pos == "right" then
        local side = (pos == "left") and "LEFT" or "RIGHT"
        local sx = (pos == "left") and snap(b, 1) or snap(b, -1)
        b.power:SetOrientation("VERTICAL")
        b.power:SetHeight(0)
        b.power:SetWidth(thick)
        b.power:SetPoint("TOP" .. side, b, "TOP" .. side, sx + ox, snap(b, -1) + oy)
        b.power:SetPoint("BOTTOM" .. side, b, "BOTTOM" .. side, sx + ox, snap(b, 1) + oy)
    else
        local edge = (pos == "top") and "TOP" or "BOTTOM"
        local sy = (pos == "top") and snap(b, -1) or snap(b, 1)
        b.power:SetOrientation("HORIZONTAL")
        b.power:SetWidth(0)
        b.power:SetHeight(thick)
        b.power:SetPoint(edge .. "LEFT", b, edge .. "LEFT", snap(b, 1) + ox, sy + oy)
        b.power:SetPoint(edge .. "RIGHT", b, edge .. "RIGHT", snap(b, -1) + ox, sy + oy)
    end
    local gap = (ph > 0) and (ph + 1) or 0
    b.health:SetPoint("TOPLEFT", b, "TOPLEFT",
        snap(b, pos == "left" and 1 + gap or 1), snap(b, pos == "top" and -(1 + gap) or -1))
    b.health:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT",
        snap(b, pos == "right" and -(1 + gap) or -1), snap(b, pos == "bottom" and 1 + gap or 1))

    -- Explicit width from the frame width so long names truncate; one anchor lets X / Y move the text.
    local textW = N.db[b.groupKey].width - 6
    local name, hp = ind.name, ind.healthText
    styleText(b.nameText, name)
    b._nameGlyph = nil
    setNameFont(b, name, b.nameText:GetText())
    styleText(b.hpText, hp)
    styleText(b.deadText, hp, true)
    b.nameText:SetWidth(textW)
    b.hpText:SetWidth(textW)
    local stacked = pOn(b, "name", name.enabled) and pOn(b, "healthText", hp.enabled)
        and (name.position or "center") == "center" and (hp.position or "center") == "center"
    placeText(b.nameText, b.health, name, stacked and 6 or 0)
    placeText(b.hpText, b.health, hp, stacked and -6 or 0)

    b.powerText:SetFont(M.font, pb.textSize or 9, "OUTLINE")
    b.powerText:SetWidth(0)
    placeText(b.powerText, b.health, { position = pb.textPosition, x = pb.textX, y = pb.textY })
    b.powerText:SetShown(pOn(b, "powerBar", pb.enabled) and b._powerShown and pb.text and pShow(b, "powerBar"))
    syncPowerEvents(b)

    layoutFill(b, appearance)

    local oc = appearance.overshieldColor or { 0.75, 0.90, 1.00 }
    b.overAbsorb:SetColorTexture(oc[1], oc[2], oc[3], 0.9)

    if N.Auras then N.Auras.Layout(b) end
end


local IsSecret, AnySecret = N.IsSecret, N.AnySecret

local function desecret(v, fallback)
    if IsSecret(v) then return fallback end
    if v == nil then return fallback end
    return v
end

-- Every styled button, and the buttons by the unit they show: the indicator events look them up here.
local allButtons, byUnit = {}, {}
local unitWatchers = {}
local function mapUnit(b, old, new)
    local set = old and byUnit[old]
    if set then
        set[b] = nil
        if not next(set) then
            byUnit[old] = nil
            for i = 1, #unitWatchers do unitWatchers[i][2](old) end
        end
    end
    if new then
        set = byUnit[new]
        if not set then
            set = {}
            byUnit[new] = set
            for i = 1, #unitWatchers do unitWatchers[i][1](new) end
        end
        set[b] = true
    end
end

-- onNew(unit) on a unit's first frame (also existing ones), onGone(unit) on its last; events only for these.
function UF.WatchUnits(onNew, onGone)
    unitWatchers[#unitWatchers + 1] = { onNew, onGone }
    for unit in pairs(byUnit) do onNew(unit) end
end
function UF.AllButtons() return allButtons end
function UF.ButtonsOfUnit(unit) return byUnit[unit] end

local function incomingHeals(b)
    return UnitGetIncomingHeals and UnitGetIncomingHeals(b.unit) or 0
end

local function readUnit(b)
    local u = b.unit
    b.connected = desecret(UnitIsConnected(u), true)
    b.dead = desecret(UnitIsDeadOrGhost(u), false)
    b.hp, b.hpMax = UnitHealth(u) or 0, UnitHealthMax(u) or 1
    b.class = select(2, UnitClass(u))
    b.pName = desecret(UnitName(u), "")
    b.pp, b.ppMax = UnitPower(u), UnitPowerMax(u)
    b.ppEnum, b.ppType = UnitPowerType(u) -- numeric type (for UnitPowerPercent), token (for colours)
    b.aggroStatus = desecret(UnitThreatSituation(u), 0)
    b.incHeal = incomingHeals(b)
    b.absorbAmt = UnitGetTotalAbsorbs and UnitGetTotalAbsorbs(u) or 0
    b.healAbsorbAmt = UnitGetTotalHealAbsorbs and UnitGetTotalHealAbsorbs(u) or 0
    local tgt = UnitExists("target") and UnitIsUnit(u, "target")
    b.isTarget = (not IsSecret(tgt)) and tgt == true
end


-- The gradient does arithmetic only on N.HealthFraction (nil when unknown).
local gradientCurve
local function healthGradientCurve()
    if gradientCurve ~= nil then return gradientCurve or nil end
    gradientCurve = false
    if C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor then
        local curve = C_CurveUtil.CreateColorCurve()
        curve:AddPoint(0, CreateColor(1, 0, 0, 1))
        curve:AddPoint(0.5, CreateColor(1, 1, 0, 1))
        curve:AddPoint(1, CreateColor(0, 1, 0, 1))
        gradientCurve = curve
    end
    return gradientCurve or nil
end

local function baseHealthColor(b, appearance)
    if b.dead and appearance.deadColorEnabled then
        local d = appearance.deadColor
        if d then return d[1], d[2], d[3] end
    end
    local mode = appearance.healthColorMode
    if mode == "custom" then
        local c = appearance.healthCustomColor
        return c[1], c[2], c[3]
    elseif mode == "gradient" then
        local frac = b.unit and N.HealthFraction(b.unit)
        if not frac and not AnySecret(b.hp, b.hpMax) and b.hpMax and b.hpMax > 0 then
            frac = b.hp / b.hpMax
        end
        if frac then
            frac = math.max(0, math.min(1, frac))
            if frac < 0.5 then
                return 1, frac * 2, 0
            else
                return 1 - (frac - 0.5) * 2, 1, 0
            end
        end
        -- Hidden health: the game evaluates the curve, the colour goes straight to the bar.
        local curve = healthGradientCurve()
        if curve and b.unit and b.healCalc and _G.UnitGetDetailedHealPrediction then
            local ok, r, g, bl = pcall(function()
                UnitGetDetailedHealPrediction(b.unit, nil, b.healCalc)
                return b.healCalc:EvaluateCurrentHealthPercent(curve):GetRGB()
            end)
            if ok and r ~= nil then return r, g, bl end
        end
    end
    return N.ClassRGB(b.class)
end

-- Hidden health: the game evaluates a curve.
local fullColorCurves = {}
local function fullColorCurve(b, appearance, full)
    if not (C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor) then return end
    local points
    if appearance.healthColorMode == "gradient" then
        points = { { 0, 1, 0, 0 }, { 0.5, 1, 1, 0 }, { 0.999, 0, 1, 0 } }
    else
        local r, g, bl = baseHealthColor(b, appearance)
        if AnySecret(r, g, bl) then return end
        points = { { 0, r, g, bl }, { 0.999, r, g, bl } }
    end
    local p = points[1]
    local key = table.concat({ appearance.healthColorMode or "", p[2], p[3], p[4], full[1], full[2], full[3] }, "|")
    local curve = fullColorCurves[key]
    if not curve then
        curve = C_CurveUtil.CreateColorCurve()
        for _, pt in ipairs(points) do curve:AddPoint(pt[1], CreateColor(pt[2], pt[3], pt[4], 1)) end
        curve:AddPoint(1, CreateColor(full[1], full[2], full[3], 1))
        fullColorCurves[key] = curve
    end
    return curve
end

local function healthColor(b, appearance)
    local full = appearance.fullColorEnabled and appearance.fullColor
    if not full or b.dead or b.connected == false then return baseHealthColor(b, appearance) end
    local frac = b.unit and N.HealthFraction(b.unit)
    if not frac and not AnySecret(b.hp, b.hpMax) and b.hpMax and b.hpMax > 0 then
        frac = b.hp / b.hpMax
    end
    if frac then
        if frac >= 1 then return full[1], full[2], full[3] end
        return baseHealthColor(b, appearance)
    end
    local curve = fullColorCurve(b, appearance, full)
    if curve and b.unit and b.healCalc and _G.UnitGetDetailedHealPrediction then
        local ok, r, g, bl = pcall(function()
            UnitGetDetailedHealPrediction(b.unit, nil, b.healCalc)
            return b.healCalc:EvaluateCurrentHealthPercent(curve):GetRGB()
        end)
        if ok and r ~= nil then return r, g, bl end
    end
    return baseHealthColor(b, appearance)
end

local function textRGB(b, o, fallback)
    if o.colorMode == "class" then return N.ClassRGB(b.class) end
    local c = o.color or fallback
    return c[1], c[2], c[3]
end

-- AbbreviateNumbers takes secrets; the result only goes into a FontString.
local function shortNum(v)
    if v == nil then return nil end
    local ok, s = pcall(Abbrev, v)
    if ok then return s end
    return nil
end

local function hpPercent(b)
    local pct
    if b.unit then pct = N.HealthPercent(b.unit) end
    if pct == nil and not AnySecret(b.hp, b.hpMax) and b.hp and b.hpMax and b.hpMax > 0 then
        pct = b.hp / b.hpMax * 100
    end
    return pct
end

-- Missing health as "-12.3K"; TruncateWhenZero blanks zero even when secret.
local function setDeficitText(b, fs)
    local missing
    if _G.UnitHealthMissing and b.unit then missing = UnitHealthMissing(b.unit, true) end
    if missing == nil and not AnySecret(b.hp, b.hpMax) and b.hp and b.hpMax then
        missing = b.hpMax - b.hp
    end
    if missing == nil then fs:SetText(""); return end
    if not IsSecret(missing) then
        local s = missing > 0 and shortNum(missing) or nil
        fs:SetText(s and ("-" .. s) or "")
        return
    end
    local trunc = _G.C_StringUtil and C_StringUtil.TruncateWhenZero
    if trunc then
        fs:SetText(trunc(missing))
        local t = fs:GetText()
        if not t or (not IsSecret(t) and t == "") then return end
    end
    local s = shortNum(missing)
    if s then fs:SetFormattedText("-%s", s) else fs:SetText("") end
end

-- Blank the text at 100%; with hidden health a curve the game evaluates drives the text alpha instead.
local fullCurve
local function fullHealthCurve()
    if fullCurve == nil then
        fullCurve = false
        if C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor then
            local cv = C_CurveUtil.CreateColorCurve()
            cv:AddPoint(0, CreateColor(1, 1, 1, 1))
            cv:AddPoint(0.999, CreateColor(1, 1, 1, 1))
            cv:AddPoint(1, CreateColor(1, 1, 1, 0))
            fullCurve = cv
        end
    end
    return fullCurve or nil
end

local function hideWhenFull(b, fs, o)
    if not o.hideAtFull then
        fs:SetAlpha(1)
        return false
    end
    local frac = b.unit and N.HealthFraction(b.unit)
    if frac then
        fs:SetAlpha(1)
        if frac >= 1 then fs:SetText(""); return true end
        return false
    end
    local curve = fullHealthCurve()
    if curve and b.unit and b.healCalc and _G.UnitGetDetailedHealPrediction then
        local ok, a = pcall(function()
            UnitGetDetailedHealPrediction(b.unit, nil, b.healCalc)
            local _, _, _, al = b.healCalc:EvaluateCurrentHealthPercent(curve):GetRGBA()
            return al
        end)
        if ok and a ~= nil then
            fs:SetAlpha(a)
            return false
        end
    end
    fs:SetAlpha(1)
    return false
end

local function fullNum(v)
    if v == nil then return nil end
    if IsSecret(v) then return shortNum(v) end
    if type(v) ~= "number" then return nil end
    v = math.floor(v + 0.5)
    return _G.BreakUpLargeNumbers and BreakUpLargeNumbers(v) or tostring(v)
end

-- Main text part as (format, args...); no format when the values are missing.
local function mainText(b, mode)
    local pct = hpPercent(b)
    local cur = shortNum(b.hp)
    if mode == "value" then
        if cur ~= nil then return "%s", cur end
    elseif mode == "valuePercent" then
        if cur ~= nil and pct ~= nil then return "%s | %d%%", cur, pct end
    elseif mode == "percentValue" then
        if cur ~= nil and pct ~= nil then return "%d%% | %s", pct, cur end
    elseif mode == "percentNoSign" then
        if pct ~= nil then return "%d", pct end
    elseif pct ~= nil then
        return "%d%%", pct
    end
end

-- Shield / heal absorb part as (format, arg): colored prefix + amount; nil when off or zero.
local function extraText(b, fs, cfg, amt)
    if type(cfg) ~= "table" or cfg.format == nil or cfg.format == "none" or amt == nil then return nil end
    local c = cfg.color or { 1, 1, 1 }
    local open = string.format(" |cff%02x%02x%02x", c[1] * 255 + 0.5, c[2] * 255 + 0.5, c[3] * 255 + 0.5)
    local prefix = tostring(cfg.delimiter or ""):gsub("|", "||")
    if IsSecret(amt) then
        -- Secret amount: TruncateWhenZero blanks zero, and GetText is only truthy when non-zero.
        local su = _G.C_StringUtil
        if su and su.TruncateWhenZero then
            fs:SetText(su.TruncateWhenZero(amt))
            if not fs:GetText() then return nil end
            local s = (cfg.format == "full") and fs:GetText() or shortNum(amt)
            if s ~= nil then return open .. prefix:gsub("%%", "%%%%") .. "%s|r", s end
        end
        if su and su.TruncateWhenZero and su.WrapString then
            local ok, ws = pcall(function() return su.WrapString(su.TruncateWhenZero(amt), open .. prefix, "|r") end)
            if ok and ws ~= nil then return "%s", ws end
        end
        local s = shortNum(amt)
        if s == nil then return nil end
        return open .. prefix:gsub("%%", "%%%%") .. "%s|r", s
    end
    if type(amt) ~= "number" or amt <= 0 then return nil end
    local s
    if cfg.format == "full" then
        s = fullNum(amt)
    else
        s = shortNum(amt)
    end
    if s == nil then return nil end
    return open .. prefix:gsub("%%", "%%%%") .. "%s|r", s
end

-- All health-text formats; secret numbers can't be read but can be formatted into a FontString.
local function setHealthText(b, fs, o)
    if hideWhenFull(b, fs, o) then return end
    local mode = o.format or "percent"
    if mode == "custom" then
        applyCustomFormat(fs, o.customFormat, b.hp, b.hpMax, hpPercent(b))
        return
    end
    if mode == "deficit" then
        setDeficitText(b, fs)
        return
    end
    local args, n = {}, 0
    local fmt, a1, a2 = mainText(b, mode)
    if fmt then
        args[1], args[2] = a1, a2
        n = (a2 ~= nil) and 2 or 1
    else
        fmt = ""
    end
    local sf, sa = extraText(b, fs, o.shield, b.absorbAmt)
    if sf then
        fmt = fmt .. sf
        n = n + 1; args[n] = sa
    end
    local hf, ha = extraText(b, fs, o.healAbsorb, b.healAbsorbAmt)
    if hf then
        fmt = fmt .. hf
        n = n + 1; args[n] = ha
    end
    if fmt == "" then fs:SetText("") else fs:SetFormattedText(fmt, unpack(args, 1, n)) end
end

local function powerPercent(b)
    if b.unit and b.ppEnum and _G.UnitPowerPercent then
        local scale = _G.CurveConstants and CurveConstants.ScaleTo100
        local ok, pct = pcall(UnitPowerPercent, b.unit, b.ppEnum, true, scale)
        if ok and pct ~= nil then return pct end
    end
    if not AnySecret(b.pp, b.ppMax) and b.pp and b.ppMax and b.ppMax > 0 then
        return b.pp / b.ppMax * 100
    end
    return nil
end

-- Power type color: Blizzard's PowerBarColor, with fallbacks so no class ends up on the wrong color.
local POWER_FALLBACK = {
    MANA = { 0.00, 0.00, 1.00 }, RAGE = { 1.00, 0.00, 0.00 }, FOCUS = { 0.867, 0.573, 0.216 },
    ENERGY = { 1.00, 0.96, 0.41 }, COMBO_POINTS = { 1.00, 0.96, 0.41 }, RUNES = { 0.50, 0.50, 0.50 },
    RUNIC_POWER = { 0.00, 0.82, 1.00 }, SOUL_SHARDS = { 0.50, 0.32, 0.55 },
    LUNAR_POWER = { 0.30, 0.52, 0.90 }, HOLY_POWER = { 0.95, 0.90, 0.60 },
    MAELSTROM = { 0.00, 0.50, 1.00 }, INSANITY = { 0.40, 0.00, 0.80 }, CHI = { 0.71, 1.00, 0.92 },
    ARCANE_CHARGES = { 0.10, 0.10, 0.98 }, FURY = { 0.788, 0.259, 0.992 }, PAIN = { 1.00, 0.61, 0.00 },
    ESSENCE = { 0.20, 0.58, 0.50 },
}
local function powerRGB(b)
    if not N.IsSecret(b.class) and b.class == "HUNTER" and not (type(b.unit) == "string" and b.unit:find("pet")) then
        local fb = POWER_FALLBACK.FOCUS
        return fb[1], fb[2], fb[3]
    end
    local t = b.ppType
    if type(t) == "string" and not N.IsSecret(t) then
        local fb = POWER_FALLBACK[t]
        if fb then return fb[1], fb[2], fb[3] end
        local pc = PowerBarColor[t]
        if pc then return pc.r, pc.g, pc.b end
    end
    local e = b.ppEnum
    if e == 2 then return 0.867, 0.573, 0.216 end -- Enum.PowerType.Focus
    if type(e) == "number" and not N.IsSecret(e) then
        local pc = PowerBarColor[e]
        if pc then return pc.r, pc.g, pc.b end
    end
    local pc = PowerBarColor[t or 0] or PowerBarColor[0]
    if pc then return pc.r, pc.g, pc.b end
    return 0, 0, 1
end

local function powerTextRGB(b, o)
    local mode = o.textColorMode or "power"
    if mode == "class" then return N.ClassRGB(b.class) end
    if mode == "custom" then
        local c = o.textColor or { 1, 1, 1 }
        return c[1], c[2], c[3]
    end
    return powerRGB(b)
end

local function setPowerText(b, fs, o)
    if not b.connected or b.dead then fs:SetText(""); return end
    local mode = o.textFormat or "percent"
    local pct = powerPercent(b)
    if mode == "custom" then
        applyCustomFormat(fs, o.customFormat, b.pp, b.ppMax, pct)
    else
        local cur = shortNum(b.pp)
        if mode == "value" and cur ~= nil then
            fs:SetText(cur)
        elseif mode == "valuePercent" and cur ~= nil and pct ~= nil then
            fs:SetFormattedText("%s | %d%%", cur, pct)
        elseif mode == "percentValue" and cur ~= nil and pct ~= nil then
            fs:SetFormattedText("%d%% | %s", pct, cur)
        elseif mode == "percentNoSign" and pct ~= nil then
            fs:SetFormattedText("%d", pct)
        elseif pct ~= nil then
            fs:SetFormattedText("%d%%", pct)
        else
            fs:SetText("")
        end
    end
    fs:SetTextColor(powerTextRGB(b, o))
end

local function powerBarRGB(b, o)
    local mode = o and o.barColorMode or "power"
    if mode == "class" then return N.ClassRGB(b.class) end
    if mode == "custom" then
        local tok = b.ppType
        local own = o.barColors and type(tok) == "string" and not N.IsSecret(tok) and o.barColors[tok]
        local c = own or o.barColor or { 0.2, 0.4, 1 }
        return c[1], c[2], c[3]
    end
    return powerRGB(b)
end

-- Smooth bars: the game glides a status bar to a new value, also with hidden values.
local BAR_SMOOTH = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut
local function setBar(bar, value, appearance)
    if BAR_SMOOTH and appearance.barAnimation == "smooth" then
        bar:SetValue(value, BAR_SMOOTH)
    else
        bar:SetValue(value)
    end
end

local function renderPower(b, ind)
    if b.power:IsShown() then
        -- A unit that does not exist (Spotlight target without a target) reports no power at all.
        b.power:SetMinMaxValues(0, type(b.ppMax) == "number" and b.ppMax or 1)
        local pa = N.db[b.groupKey].appearance
        if b.connected and type(b.pp) == "number" then setBar(b.power, b.pp, pa) else setBar(b.power, 0, pa) end
        local pr, pg, pbl = powerBarRGB(b, ind.powerBar)
        b.power:SetStatusBarColor(pr, pg, pbl, N.db[b.groupKey].appearance.barOpacity or 1)
    end

    if b.powerText:IsShown() then
        setPowerText(b, b.powerText, ind.powerBar)
    end
end

local function renderShields(b, appearance)
    if (b._previewOnly and b._previewOnly ~= "appearance") or not b.connected then
        b.healPredict:Hide()
        b.healPredictOwn:Hide()
        b.absorb:Hide()
        b.absorbOver:Hide()
        b.healAbsorb:Hide()
        b.overAbsorb:Hide()
    else
        b.healPredict:SetMinMaxValues(0, b.hpMax)
        b.healPredictOwn:SetMinMaxValues(0, b.hpMax)
        b.absorb:SetMinMaxValues(0, b.hpMax)
        b.absorbOver:SetMinMaxValues(0, b.hpMax)
        b.healAbsorb:SetMinMaxValues(0, b.hpMax)

        -- b.absorb takes the raw amount; the calculator below only supplies the overflow flag.
        local absorbAmt, overshield = b.absorbAmt, false
        if b.healCalc and b.unit and _G.UnitGetDetailedHealPrediction then
            local ok, _, over = pcall(function()
                if b.healCalc.SetDamageAbsorbClampMode and Enum.UnitDamageAbsorbClampMode then
                    b.healCalc:SetDamageAbsorbClampMode(Enum.UnitDamageAbsorbClampMode.MissingHealth)
                end
                UnitGetDetailedHealPrediction(b.unit, nil, b.healCalc)
                return b.healCalc:GetDamageAbsorbs()
            end)
            if ok then overshield = over end
        elseif b._mock then
            local missing = (b.hpMax or 0) - (b.hp or 0)
            overshield = (absorbAmt or 0) > missing and missing >= 0
        end

        b._overshield = overshield -- read by the Shield Bar indicator

        local absorbShown = appearance.absorb.enabled ~= false

        -- Hide my own heals: the calculator splits the prediction by healer.
        local inc = b.incHeal or 0
        if appearance.healPredict.hideOwn and b.healCalc and b.unit and _G.UnitGetDetailedHealPrediction then
            local ok, others = pcall(function()
                UnitGetDetailedHealPrediction(b.unit, "player", b.healCalc)
                local _, _, fromOthers = b.healCalc:GetIncomingHeals()
                return fromOthers
            end)
            if ok and others ~= nil then inc = others end
        end
        b.healPredict:SetValue(inc)
        b.healPredict:SetShown(appearance.healPredict.enabled ~= false)
        -- The calculator's second value is the player's share.
        local ownValue
        local hpCfg = appearance.healPredict
        if hpCfg.ownColorEnabled and not hpCfg.hideOwn then
            if b._mock then
                ownValue = (b.incHeal or 0) * 0.5
            elseif b.healCalc and b.unit and _G.UnitGetDetailedHealPrediction then
                local ok, own = pcall(function()
                    UnitGetDetailedHealPrediction(b.unit, "player", b.healCalc)
                    local _, fromHealer = b.healCalc:GetIncomingHeals()
                    return fromHealer
                end)
                if ok then ownValue = own end
            end
        end
        if ownValue ~= nil then b.healPredictOwn:SetValue(ownValue) end
        b.healPredictOwn:SetShown(ownValue ~= nil and appearance.healPredict.enabled ~= false)
        b.absorb:SetValue(absorbAmt or 0)
        b.absorb:SetShown(absorbShown)
        b.absorbOver:SetValue(absorbAmt or 0)
        b.absorbOver:SetShown(absorbShown and not appearance.absorb.invertFill)
        b.healAbsorb:SetValue(b.healAbsorbAmt or 0)
        b.healAbsorb:SetShown(appearance.healAbsorb.enabled ~= false)

        b.overAbsorb:SetShown(absorbShown and appearance.showOvershield ~= false
            and not IsSecret(overshield) and overshield == true)
    end
end

local function paintHealth(b, appearance)
    b.hpMax = b.hpMax or 1; b.hp = b.hp or 0
    b.health:SetMinMaxValues(0, b.hpMax)
    -- Dead color: fill the bar fully so the color shows.
    if b.connected and b.dead and appearance.deadColorEnabled and appearance.deadColor then
        setBar(b.health, b.hpMax, appearance)
    elseif b.connected and not b.dead then
        setBar(b.health, b.hp, appearance)
    else
        setBar(b.health, 0, appearance)
    end
    local hr, hg, hbl = healthColor(b, appearance)
    if appearance.healthInverted then
        -- Inverted colors: the color sits behind the whole bar and the fill is a dark layer on top of it.
        b.health._nucLoss:SetVertexColor(hr, hg, hbl, 1)
        b.health:SetStatusBarColor(0, 0, 0, (appearance.healthInvertDarkness or 0.8) * (appearance.barOpacity or 1))
    else
        b.health:SetStatusBarColor(hr, hg, hbl, appearance.barOpacity or 1)
    end
end

local function render(b)
    local appearance = N.db[b.groupKey].appearance

    paintHealth(b, appearance)

    local ind = N.db[b.groupKey].indicators

    -- The power bar's visibility is re-checked on every paint instead of waiting for the next layout pass.
    local wantPower = pOn(b, "powerBar", ind.powerBar.enabled) and b._powerShown and pShow(b, "powerBar")
    if (wantPower and true or false) ~= (b.power:IsShown() and true or false) then UF.LayoutBars(b) end

    local statusMsg = nil

    b.nameText:SetShown(pOn(b, "name", ind.name.enabled) and not statusMsg and pShow(b, "name"))
    if pOn(b, "name", ind.name.enabled) and not statusMsg then
        local shown = N.Translit(b.pName) or ""
        local maxChars = ind.name.maxChars
        if type(shown) == "string" and type(maxChars) == "number" and maxChars > 0 then
            shown = limitChars(shown, maxChars)
        end
        b.nameText:SetText(shown)
        setNameFont(b, ind.name, shown)
        if (not b.connected) or (b.dead and not ind.name.keepColorDead) then
            b.nameText:SetTextColor(M.color.textDim[1], M.color.textDim[2], M.color.textDim[3])
        else
            b.nameText:SetTextColor(textRGB(b, ind.name, { 0.92, 0.92, 0.94 }))
        end
    end

    -- Gray "Dead" text replaces the health text.
    local deadShown = b.connected and b.dead and appearance.deadText ~= false
        and (not b._previewOnly or b._previewOnly == "appearance")
    if deadShown then
        local nm = ind.name
        local nameUp = pOn(b, "name", nm.enabled) and (nm.position or "center") == "center"
        placeText(b.deadText, b.health, { position = "center" }, nameUp and -6 or 0)
        b.deadText:SetText(L["Dead"])
        b.deadText:Show()
    else
        b.deadText:Hide()
    end

    b.hpText:SetShown(pOn(b, "healthText", ind.healthText.enabled) and not statusMsg and not deadShown
        and pShow(b, "healthText"))
    if pOn(b, "healthText", ind.healthText.enabled) and not statusMsg then
        setHealthText(b, b.hpText, ind.healthText)
        b.hpText:SetTextColor(textRGB(b, ind.healthText, { 0.85, 0.85, 0.87 }))
    end

    renderPower(b, ind)

    renderShields(b, appearance)

    for i = 1, #b.targetEdges do b.targetEdges[i]:SetShown(b.isTarget and not b._previewOnly) end

    if N.Indicators then N.Indicators.UpdateAll(b) end
    if N.Auras then N.Auras.Update(b) end
end
UF.Render = render

local function fullUpdate(b)
    if not b.unit or not UnitExists(b.unit) then return end
    readUnit(b)
    -- The power bar can be limited to roles, and a role can change or become known after layout.
    if b._powerShown ~= UF.PowerAllowed(b) then UF.LayoutBars(b) end
    render(b)
end
UF.FullUpdate = fullUpdate

function UF.ApplyMock(b, m)
    b._mock = m
    mapUnit(b, b.unit, nil)
    b.unit = nil
    b.connected = m.connected ~= false
    b.dead = m.dead or false
    b.hpMax = m.hpMax or 100
    b.hp = m.hp or b.hpMax
    b.class = m.class
    b.pName = m.name
    b.ppMax = m.ppMax or 100
    b.pp = m.pp or 0
    b.ppType = m.ppType or 0
    b.aggroStatus = m.aggro and 3 or 0
    b.incHeal = m.incHeal or 0
    b.absorbAmt = m.absorb or 0
    b.healAbsorbAmt = m.healAbsorb or 0
    b.isTarget = m.isTarget or false
    if b._powerShown ~= UF.PowerAllowed(b) then UF.LayoutBars(b) end
    render(b)
end


local function bindUnit(b)
    local unit = (b._secure or b):GetAttribute("unit")
    if unit == b.unit then return end
    mapUnit(b, b.unit, unit)
    b.unit = unit
    b:UnregisterAllEvents()
    b._powerEvents = nil
    if unit then
        for _, ev in ipairs(UNIT_EVENTS) do
            b:RegisterUnitEvent(ev, unit)
        end
        fullUpdate(b)
        syncPowerEvents(b)
        -- Bar widths resolve a frame after anchoring: lay out again or absorb / heal-predict stay at 0.
        C_Timer.After(0, function()
            if b.unit == unit then
                UF.LayoutBars(b)
                render(b)
            end
        end)
    end
    if N.Auras and N.Auras.BindPrivate then N.Auras.BindPrivate(b) end
end

-- Unit events are collected per button and handled once next frame.
local function refreshPower(b)
    local u = b.unit
    b.pp, b.ppMax = UnitPower(u), UnitPowerMax(u)
    renderPower(b, N.db[b.groupKey].indicators)
end

local function refreshHealPredict(b)
    b.incHeal = incomingHeals(b)
    renderShields(b, N.db[b.groupKey].appearance)
end

local function refreshAbsorbs(b)
    local u = b.unit
    b.absorbAmt = UnitGetTotalAbsorbs and UnitGetTotalAbsorbs(u) or 0
    b.healAbsorbAmt = UnitGetTotalHealAbsorbs and UnitGetTotalHealAbsorbs(u) or 0
    renderShields(b, N.db[b.groupKey].appearance)
    if b.hpText:IsShown() then setHealthText(b, b.hpText, N.db[b.groupKey].indicators.healthText) end
    if N.Indicators then N.Indicators.UpdateOne(b, "shieldBar") end
end

-- Death and resurrection change flags, not always health: read the state again when it differs.
local function refreshFlags(b)
    if desecret(UnitIsDeadOrGhost(b.unit), false) ~= b.dead then fullUpdate(b) end
end

local function refreshHealth(b)
    local u = b.unit
    local connected = desecret(UnitIsConnected(u), true)
    local dead = desecret(UnitIsDeadOrGhost(u), false)
    if connected ~= b.connected or dead ~= b.dead then
        fullUpdate(b)
        return
    end
    b.hp, b.hpMax = UnitHealth(u) or 0, UnitHealthMax(u) or 1
    local appearance = N.db[b.groupKey].appearance
    paintHealth(b, appearance)
    if b.hpText:IsShown() then setHealthText(b, b.hpText, N.db[b.groupKey].indicators.healthText) end
    renderShields(b, appearance)
    if N.Indicators then
        N.Indicators.UpdateOne(b, "healthThresholds")
        N.Indicators.UpdateOne(b, "shieldBar")
    end
end

-- Max and current health can arrive apart, so read again next frame.
local function refreshMaxHealth(b)
    refreshHealth(b)
    if b._resettle then return end
    b._resettle = true
    C_Timer.After(0, function()
        b._resettle = nil
        if b.unit and UnitExists(b.unit) then xpcall(refreshHealth, geterrorhandler(), b) end
    end)
end

local FAST_EVENTS = {
    UNIT_HEALTH = { "health", refreshHealth },
    UNIT_MAXHEALTH = { "maxhealth", refreshMaxHealth },
    UNIT_FLAGS = { "flags", refreshFlags },
    UNIT_POWER_UPDATE = { "power", refreshPower },
    UNIT_HEAL_PREDICTION = { "heal", refreshHealPredict },
    UNIT_ABSORB_AMOUNT_CHANGED = { "absorb", refreshAbsorbs },
    UNIT_HEAL_ABSORB_AMOUNT_CHANGED = { "absorb", refreshAbsorbs },
}
local dirty, flushQueued = {}, false

local function flushDirty()
    flushQueued = false
    for b, d in pairs(dirty) do
        dirty[b] = nil
        if b.unit and UnitExists(b.unit) then
            -- One failing frame must not stop the others.
            if d.full then
                xpcall(fullUpdate, geterrorhandler(), b)
            else
                for _, fn in pairs(d) do xpcall(fn, geterrorhandler(), b) end
            end
        end
    end
end

local function onEvent(b, event)
    local d = dirty[b]
    if not d then d = {}; dirty[b] = d end
    local fast = FAST_EVENTS[event]
    if fast then
        if not d.full then d[fast[1]] = fast[2] end
    else
        d.full = true
    end
    if not flushQueued then
        flushQueued = true
        C_Timer.After(0, flushDirty)
    end
end

-- Alpha by health: a curve the game evaluates, so it works with hidden health.
local fadeCurve, fadeKey
local function healthFadeCurve(threshold, dim)
    local key = threshold .. "|" .. dim
    if fadeKey == key then return fadeCurve end
    fadeKey, fadeCurve = key, nil
    if C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor then
        local curve = C_CurveUtil.CreateColorCurve()
        curve:AddPoint(0, CreateColor(1, 1, 1, 1))
        curve:AddPoint(math.max(threshold - 0.001, 0.001), CreateColor(1, 1, 1, 1))
        curve:AddPoint(math.max(threshold, 0.002), CreateColor(1, 1, 1, dim))
        curve:AddPoint(1, CreateColor(1, 1, 1, dim))
        fadeCurve = curve
    end
    return fadeCurve
end

-- Friendly spell per class for "Range by spell"; classes without an entry use the standard check.
local RANGE_SPELLS = {
    PRIEST = { 2061, 17, 139 }, DRUID = { 8936, 774 }, PALADIN = { 19750, 85673 }, SHAMAN = { 8004, 77472 },
    MONK = { 116670 }, EVOKER = { 361469, 355913 }, MAGE = { 1459 }, WARLOCK = { 20707 },
}
local rangeSpell
local function pickRangeSpell()
    rangeSpell = nil
    local _, class = UnitClass("player")
    for _, id in ipairs(RANGE_SPELLS[class] or {}) do
        if IsPlayerSpell and IsPlayerSpell(id) then rangeSpell = id; break end
    end
end

local function petOwner(unit)
    local n = unit:match("^partypet(%d+)$")
    if n then return "party" .. n end
    n = unit:match("^raidpet(%d+)$")
    if n then return "raid" .. n end
end

local function updateRange(b)
    if not b.unit or not UnitExists(b.unit) then return end

    local appearance = N.db[b.groupKey].appearance

    -- UnitInRange can return a secret boolean; SetAlphaFromBoolean takes it directly.
    local alpha = 1
    -- Only the first return is used; the second can be missing and would keep every frame at full alpha.
    local inRange
    local me = UnitIsUnit(b.unit, "player")
    if me ~= nil and not N.IsSecret(me) and not me then me = UnitIsUnit(b.unit, "pet") end
    if me == nil or N.IsSecret(me) or not me then
        local checked
        if rangeSpell and N.db[b.groupKey].appearance.rangeBySpell then
            -- The answer may be a secret boolean; type() is safe on it. nil: the spell cannot judge this unit.
            local sr = C_Spell.IsSpellInRange(rangeSpell, b.unit)
            if type(sr) ~= "nil" then inRange, checked = sr, true end
        end
        if type(inRange) == "nil" then inRange, checked = UnitInRange(b.unit) end
        -- Pets and units outside the group (target, focus): UnitInRange says false for an unchecked range, so
        -- fade only after a real check.
        local u = b.unit
        local outside = u:find("pet") or not (u:find("^party%d") or u:find("^raid%d"))
        if outside and not (checked ~= nil and not N.IsSecret(checked) and checked) then
            inRange = nil
            -- A group pet is judged by its owner.
            local owner = petOwner(u)
            if owner and UnitExists(owner) then inRange = UnitInRange(owner) end
        end
    end
    -- UnitInRange skips the own pet: the follow distance (about 28 yards) stands in.
    if b.unit == "pet" and inRange == nil and not InCombatLockdown() then
        local ok, near = pcall(CheckInteractDistance, "pet", 4)
        if ok and type(near) == "boolean" then inRange = near end
    end
    if inRange ~= nil and N.IsSecret(inRange) and b.SetAlphaFromBoolean then
        b.curAlpha = nil
        b:SetAlphaFromBoolean(inRange, 1, appearance.outOfRangeAlpha)
        return
    end
    if inRange == false then
        alpha = appearance.outOfRangeAlpha
    elseif appearance.healthFade.enabled
        and not (appearance.healthFade.excludeSelf and UnitIsUnit(b.unit, "player") == true) then
        -- HealthFraction is nil when the value isn't safely known: the fade then just stays off.
        local threshold = appearance.healthFade.threshold or 1
        local frac = N.HealthFraction(b.unit)
        if frac then
            if frac >= threshold then alpha = appearance.outOfRangeAlpha end
        else
            -- hidden health: let the game pick the alpha from a curve
            local curve = healthFadeCurve(threshold, appearance.outOfRangeAlpha)
            if curve and b.healCalc and _G.UnitGetDetailedHealPrediction then
                local ok, a = pcall(function()
                    UnitGetDetailedHealPrediction(b.unit, nil, b.healCalc)
                    local _, _, _, al = b.healCalc:EvaluateCurrentHealthPercent(curve):GetRGBA()
                    return al
                end)
                if ok and a ~= nil then
                    b.curAlpha = nil
                    b:SetAlpha(a)
                    return
                end
            end
        end
    end
    b.curAlpha = alpha
    b:SetAlpha(alpha)
end

-- UNIT_IN_RANGE_UPDATE names the unit; one slow timer covers the rest (fade, dead units, pets, new frames).
local rangeFrame = CreateFrame("Frame")
rangeFrame:RegisterEvent("UNIT_IN_RANGE_UPDATE")
rangeFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
rangeFrame:RegisterEvent("SPELLS_CHANGED")
rangeFrame:SetScript("OnEvent", function(_, event, unit)
    if event ~= "UNIT_IN_RANGE_UPDATE" then
        pickRangeSpell()
        return
    end
    local set = unit and UF.ButtonsOfUnit(unit)
    if not set then return end
    for b in pairs(set) do
        if b:IsShown() then updateRange(b) end
    end
end)
local rangeElapsed = 0
rangeFrame:SetScript("OnUpdate", function(_, dt)
    rangeElapsed = rangeElapsed + dt
    local bySpell = rangeSpell and (N.db.party.appearance.rangeBySpell or N.db.raid.appearance.rangeBySpell)
    if rangeElapsed < math.max(N.db.core.rangeUpdateInterval or 0.5, bySpell and 0.2 or 0.5) then return end
    rangeElapsed = 0
    local all = UF.AllButtons()
    for n = 1, #all do
        local b = all[n]
        if b:IsShown() then updateRange(b) end
    end
end)

-- Run inside the header's secure update: our reaction is queued, so none of our code runs there.
local pendingBind, bindScheduled = {}, false
local function flushBinds()
    bindScheduled = false
    for b, w in pairs(pendingBind) do
        pendingBind[b] = nil
        if w.bind then bindUnit(b) end
        if w.full and b:IsShown() then fullUpdate(b); updateRange(b) end
    end
end
local function queueBind(b, what)
    local w = pendingBind[b]
    if not w then w = {}; pendingBind[b] = w end
    w[what] = true
    if not bindScheduled then
        bindScheduled = true
        C_Timer.After(0, flushBinds)
    end
end

-- Header children are Blizzard's: nothing of ours goes into their tables; we draw on a "visual" frame inside.
local visualOf = setmetatable({}, { __mode = "k" })
local plainStyled = setmetatable({}, { __mode = "k" })

function UF.VisualOf(child) return visualOf[child] end
-- The Nucleus button (visual) behind a secure button, nil if it is not styled yet.
function UF.ButtonOf(child) return visualOf[child] or (plainStyled[child] and child) or nil end
function UF.BindChild(child)
    local v = UF.ButtonOf(child)
    if v then bindUnit(v) end
end

local function isHeaderChild(child)
    local p = child:GetParent()
    return p ~= nil and N.headers ~= nil
        and (p == N.headers.party or p == N.headers.raid or p == N.headers.groupPets or N.HeaderHolder(p) ~= nil)
end

function N.StyleUnitButton(name)
    local child = _G[name]
    if not child or visualOf[child] or plainStyled[child] then return end

    local parent = child:GetParent()
    local key = (parent and N.HeaderKey(parent)) or "party"
    local b = child
    if isHeaderChild(child) then
        b = CreateFrame("Frame", nil, child)
        b:SetAllPoints(child)
        b:EnableMouse(false)
        b._secure = child
        visualOf[child] = b
        b:SetShown(child:IsShown())
    else
        plainStyled[child] = true
    end
    UF.CreateVisual(b, key)
    allButtons[#allButtons + 1] = b

    -- A plain Button only knows the left button; without this right / middle clicks never fire.
    child:RegisterForClicks("AnyUp")

    -- With the mixin the ping key pings this frame's unit; it reads the "unit" attribute.
    if _G.PingableType_UnitFrameMixin then
        Mixin(child, _G.PingableType_UnitFrameMixin)
        N.RunWhenSafe(function() child:SetAttribute("ping-receiver", true) end)
    end

    child:HookScript("OnAttributeChanged", function(_, attr)
        if attr == "unit" then queueBind(b, "bind") end
    end)
    child:HookScript("OnShow", function()
        if b ~= child then b:Show() end
        queueBind(b, "full")
    end)
    if b ~= child then child:HookScript("OnHide", function() b:Hide() end) end
    child:HookScript("OnEnter", function()
        if not b.isTarget then
            for i = 1, #b.hoverEdges do b.hoverEdges[i]:Show() end
        end
    end)
    child:HookScript("OnLeave", function()
        for i = 1, #b.hoverEdges do b.hoverEdges[i]:Hide() end
    end)
    child:HookScript("OnClick", function(_, button)
        if N.PrivateMarker then N.PrivateMarker.Click(b, button) end
    end)
    b:SetScript("OnEvent", onEvent)

    bindUnit(b)
end

local function forEachButton(fn)
    for _, header in pairs(N.headers or {}) do
        local i, child = 1, _G[header:GetName() .. "UnitButton1"]
        while child do
            local b = UF.ButtonOf(child)
            if b and b._nucVisual then fn(b, header) end
            i = i + 1
            child = _G[header:GetName() .. "UnitButton" .. i]
        end
    end
end
UF.ForEachButton = forEachButton

-- MiniAuras (MiniCC) anchors its icons to the frames a provider hands over.
local miniRefresh
local miniRegistered
local function registerMiniAuras()
    if miniRegistered then return end
    local api = _G.MiniAurasApi or _G.MiniCCApi
    local v1 = api and api.v1
    if not (v1 and v1.RegisterFrameProvider) then return end
    miniRegistered = true
    v1:RegisterFrameProvider({
        Name = "Nucleus",
        GetFrames = function()
            local frames = {}
            forEachButton(function(b) frames[#frames + 1] = b._secure or b end)
            return frames
        end,
        RegisterRefreshFrames = function(cb) miniRefresh = cb end,
    })
end

local miniWatch = CreateFrame("Frame")
miniWatch:RegisterEvent("ADDON_LOADED")
miniWatch:RegisterEvent("PLAYER_LOGIN")
miniWatch:RegisterEvent("GROUP_ROSTER_UPDATE")
local miniPending
miniWatch:SetScript("OnEvent", function(_, event)
    registerMiniAuras()
    if event == "GROUP_ROSTER_UPDATE" and miniRefresh and not miniPending then
        miniPending = true
        C_Timer.After(0.5, function()
            miniPending = nil
            if miniRefresh then miniRefresh() end
        end)
    end
end)
registerMiniAuras()

-- A button keeps its token when the person behind it changes: compare the GUID, outside the header update.
local rosterWatch = CreateFrame("Frame")
rosterWatch:RegisterEvent("GROUP_ROSTER_UPDATE")
local function checkGuids()
    forEachButton(function(b)
        if b.unit and b:IsShown() then
            local guid = UnitGUID(b.unit)
            if N.IsSecret(guid) or N.IsSecret(b._drawnGuid) or guid ~= b._drawnGuid then
                b._drawnGuid = guid
                fullUpdate(b)
            end
        end
    end)
end
rosterWatch:SetScript("OnEvent", function()
    C_Timer.After(0, checkGuids)
    C_Timer.After(0.5, checkGuids)
end)

local relayoutPending
function N.RefreshAllButtons()
    forEachButton(function(child)
        UF.LayoutBars(child)
        if child:IsShown() then fullUpdate(child) end
    end)
    -- A size change reaches the bars a frame later, so the overlay widths are measured again.
    if not relayoutPending then
        relayoutPending = true
        C_Timer.After(0, function()
            relayoutPending = false
            forEachButton(function(child)
                UF.LayoutBars(child)
                if child:IsShown() then render(child) end
            end)
        end)
    end
end

N:On("NUCLEUS_SETTING_CHANGED", function(_, section, path)
    if N.GROUP_KEYS[section] and path and path:find("%.appearance%.") then
        N.RefreshAllButtons()
    elseif path == "translitNames" then
        N.RefreshAllButtons()
    elseif section == "core" and path and path:find("^core%.class") then
        N.RefreshAllButtons()
    end
end)

local watcher = CreateFrame("Frame")
watcher:RegisterEvent("PLAYER_TARGET_CHANGED")
watcher:RegisterEvent("PLAYER_FOCUS_CHANGED")
watcher:RegisterEvent("UNIT_TARGET")
watcher:SetScript("OnEvent", function(_, event, unit)
    if event ~= "UNIT_TARGET" or unit == "target" or unit == "player" then
        forEachButton(function(child)
            local u = child.unit
            if (u == "target" or u == "focus" or u == "targettarget") and child:IsShown() then fullUpdate(child) end
        end)
    end
    if event == "PLAYER_FOCUS_CHANGED" or event == "UNIT_TARGET" then return end
    forEachButton(function(child)
        if child.unit then
            local tgt = UnitExists("target") and UnitIsUnit(child.unit, "target")
            child.isTarget = (not IsSecret(tgt)) and tgt == true
            for i = 1, #child.targetEdges do child.targetEdges[i]:SetShown(child.isTarget) end
        end
    end)
end)

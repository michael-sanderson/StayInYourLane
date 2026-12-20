local addonName, ns = ...
ns.Minimap = {}

local button

local function GetRimRadius()
    local width = (Minimap and Minimap:GetWidth()) or 140
    return (width / 2) + 6
end

function ns.Minimap.UpdatePosition()
    if not button or not Minimap then return end
    local angle = math.rad(StayInYourLaneDB.angle or 220)
    local radius = GetRimRadius()
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

function ns.Minimap.UpdateVisuals()
    if not button then return end
    local enabled = StayInYourLaneDB.enabled
    local shade = enabled and 1 or 0.6
    button.icon:SetDesaturated(not enabled)
    button.icon:SetVertexColor(shade, shade, shade)
end

local function UpdateDragPosition()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    cx, cy = cx / scale, cy / scale
    StayInYourLaneDB.angle = math.deg(math.atan2(cy - my, cx - mx))
    ns.Minimap.UpdatePosition()
end

local about
local GITHUB_URL = "https://github.com/michael-sanderson/StayInYourLane"
local PAYPAL_URL = "https://paypal.me/icikle"

function ns.Minimap.ShowAbout()
    if not about then
        about = CreateFrame("Frame", "StayInYourLaneAboutFrame", UIParent, "BackdropTemplate")
        about:SetSize(720, 620)
        about:SetPoint("CENTER")
        about:SetFrameStrata("DIALOG")
        about:EnableMouse(true)
        about:SetMovable(true)
        about:RegisterForDrag("LeftButton")
        about:SetScript("OnDragStart", about.StartMoving)
        about:SetScript("OnDragStop", about.StopMovingOrSizing)
        about:SetClampedToScreen(true)
        about:SetBackdrop({bgFile="Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile="Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize=24, insets={left=6,right=6,top=6,bottom=6}})
        local title = about:CreateFontString(nil,"OVERLAY","GameFontNormalLarge")
        title:SetPoint("TOP",0,-20)
        title:SetText("StayInYourLane")
        local subtitle = about:CreateFontString(nil,"OVERLAY","GameFontHighlight")
        subtitle:SetPoint("TOP",title,"BOTTOM",0,-7)
        local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
        local version = getMetadata and getMetadata(addonName,"Version") or ""
        subtitle:SetText("Quest where you are. Not where you've been.  |  v" .. (version or ""))
        local close = CreateFrame("Button",nil,about,"UIPanelCloseButton")
        close:SetPoint("TOPRIGHT",-4,-4)
        local footer = about:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
        footer:SetPoint("BOTTOM",0,18)
        footer:SetText("Michael Matthews  |  Independent developer  |  MIT License")
        local scroll = CreateFrame("ScrollFrame",nil,about,"UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT",28,-76)
        scroll:SetPoint("BOTTOMRIGHT",-44,42)
        local child = CreateFrame("Frame",nil,scroll)
        local width = 648
        child:SetWidth(width)
        child:SetHeight(1)
        scroll:SetScrollChild(child)
        local y = 0
        local function Text(value, font, x, w)
            local line = child:CreateFontString(nil,"ARTWORK",font)
            line:SetPoint("TOPLEFT",child,"TOPLEFT",x or 0,-y)
            line:SetWidth(w or width)
            line:SetJustifyH("LEFT")
            line:SetWordWrap(true)
            line:SetSpacing(3)
            line:SetText(value)
            return line
        end
        local function Section(name)
            local heading = Text(name,"GameFontNormalLarge")
            y = y + heading:GetStringHeight() + 7
            local rule = child:CreateTexture(nil,"ARTWORK")
            rule:SetColorTexture(0.8,0.65,0.25,0.35)
            rule:SetPoint("TOPLEFT",child,"TOPLEFT",0,-y)
            rule:SetSize(width,1)
            y = y + 10
        end
        local function Paragraph(value)
            local line = Text(value,"GameFontHighlight")
            y = y + line:GetStringHeight() + 12
        end
        local function Row(command, description)
            local left = Text(command,"GameFontNormal",0,220)
            local right = Text(description,"GameFontHighlight",232,width-232)
            y = y + math.max(left:GetStringHeight(),right:GetStringHeight()) + 7
        end
        Section("About the addon")
        Paragraph("StayInYourLane is an opinionated, lightweight, region-focused quest tracker. It automatically shows quests relevant to your current region, lowest level first, and deliberately abstracts away most customisation.")
        Section("How tracking works")
        Paragraph("Tracking follows current objective waypoints and map information, not simply where a quest was accepted. A Tanaris quest sending you to Felwood should appear in Felwood. If its hand-in is back in Tanaris, tracking follows it there. Accuracy depends on the quest data supplied by WoW.")
        Paragraph("Nearby dungeon quests appear in a separate collapsible panel. Outdoor entrance caves remain part of the surrounding region; entering an actual instance switches the main tracker to dungeon quests.")
        Section("Questing tools")
        Paragraph("Click the focus circle to set or clear a TomTom waypoint. TomTom is optional; if unavailable or disabled, clicking focus explains why in chat.")
        Paragraph("Click a quest item icon to use its associated item, or hover for its tooltip. Cooldowns and timed quest countdowns appear automatically. Secure item bindings and layout updates refresh after combat.")
        Paragraph("Headers show active and ready quests. Regional completion, cross-region hand-ins and toggle confirmations appear in chat.")
        Section("Known limitations")
        Paragraph("Quest locations depend on WoW's own quest and map data, not a separate quest database. Missing, inaccurate or changing map data can cause a quest to be missed or shown in the wrong region. For quests with objectives in multiple regions, the client may recommend a different location as you travel; not every valid location is necessarily shown.")
        Paragraph("Dungeon tracking uses map information, dungeon names and quest objective text. Unusual quest headers, class quests and quests with incomplete location data may not always be recognised. Dungeon name matching is primarily English; other locales are not verified. Completed dungeon quests are tracked for outdoor hand-ins rather than displayed inside the instance.")
        Paragraph("TomTom waypoints require usable coordinates. Some tracked quests have no specific marker or only a broad objective area, so setting focus may not produce an arrow. Quest item bindings and tracker layout changes may be deferred during combat by WoW's secure UI restrictions.")
        Paragraph("Regional completion and cross-region hand-in notices are session-only and rely on the same quest data. The addon is deliberately opinionated and does not offer extensive filtering or customisation.")
        Paragraph("If tracking looks wrong, try /siyl resync. For a useful bug report, enable /siyl debug on, run /siyl check or /siyl checkq <quest>, and copy the diagnostic output with Ctrl+C. Run /siyl debug off when finished.")
        Section("Controls")
        Row("Minimap left-click","Enable or disable the addon")
        Row("Shift + left-click","Resynchronise quests")
        Row("Minimap right-click","Open this window")
        Row("Right-click + drag","Move the minimap icon")
        Row("Tracker header","Click to collapse; drag to move; right-click to lock")
        y = y + 8
        Section("Slash commands")
        Paragraph("Use /siyl or /stayinyourlane.")
        Row("/siyl [toggle]","Enable or disable")
        Row("/siyl about","Open this window")
        Row("/siyl lock","Toggle position lock")
        Row("/siyl dungeons","Toggle dungeon column")
        Row("/siyl resync","Refresh tracking")
        Row("/siyl complete","List quests ready for hand-in")
        Row("/siyl check [zone]","Preview a region")
        Row("/siyl checkq <quest> @ [zone]","Inspect quest routing")
        Row("/siyl debug on|off","Capture command output for copying")
        Row("/siyl compare A @ B","Compare regional routing")
        Row("/siyl tomtom","Toggle TomTom integration")
        Row("/siyl focus","Clear focus")
        Row("/siyl status","Show current status")
        Row("/siyl reset","Reset layout")
        Row("/siyl help","Show commands")
        y = y + 8
        Section("Support and development")
        Paragraph("Copyright (c) 2026 Michael Matthews. Released under the MIT License.")
        local function LinkField(label, value)
            local name = Text(label,"GameFontNormal",0,150)
            local field = CreateFrame("EditBox",nil,child,"InputBoxTemplate")
            field:SetSize(width-166,24)
            field:SetPoint("TOPLEFT",child,"TOPLEFT",166,-y)
            field:SetAutoFocus(false)
            field:SetText(value)
            field:SetCursorPosition(0)
            field:SetScript("OnEditFocusGained",function(self) self:HighlightText() end)
            field:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
            field:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
            field:SetScript("OnTextChanged",function(self,userInput) if userInput then self:SetText(value); self:HighlightText() end end)
            y = y + math.max(24,name:GetStringHeight()) + 10
        end
        Paragraph("If you would like to support development, donations are entirely optional. Select a link, press Ctrl+C and paste it into your browser.")
        LinkField("GitHub",GITHUB_URL)
        LinkField("PayPal donations",PAYPAL_URL)
        child:SetHeight(y+8)
        about.scroll = scroll
        if UISpecialFrames then table.insert(UISpecialFrames,"StayInYourLaneAboutFrame") end
    end
    local scale = math.min(1,(UIParent:GetWidth()-24)/720,(UIParent:GetHeight()-24)/620)
    about:SetScale(scale)
    about:Show()
    about.scroll:SetVerticalScroll(0)
end

function ns.Minimap.Create(onToggle, onResync)
    if button then return button end

    button = CreateFrame("Button", "StayInYourLaneMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("RightButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local overlay = button:CreateTexture(nil, "OVERLAY")
    overlay:SetSize(53, 53)
    overlay:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    overlay:SetPoint("TOPLEFT")

    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetPoint("TOPLEFT", 7, -5)

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(21, 21)
    icon:SetTexture("Interface\\AddOns\\StayInYourLane\\Media\\Icon.tga")
    icon:SetPoint("CENTER", button, "CENTER", 1, -1)
    button.icon = icon

    button:SetScript("OnMouseDown", function(self, mouseButton)
        if mouseButton == "RightButton" then self.didDrag = false end
    end)
    button:SetScript("OnClick", function(self, mouseButton)
        if mouseButton == "RightButton" then
            if not self.didDrag then GameTooltip:Hide(); ns.Minimap.ShowAbout() end
            return
        end
        if IsShiftKeyDown() then
            if onResync then
                onResync()
            end
            return
        end
        StayInYourLaneDB.enabled = not StayInYourLaneDB.enabled
        ns.Minimap.UpdateVisuals()
        if onToggle then
            onToggle(StayInYourLaneDB.enabled)
        end
    end)

    button:SetScript("OnDragStart", function(self)
        self.didDrag = true
        self:SetScript("OnUpdate", UpdateDragPosition)
    end)

    button:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)

    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("StayInYourLane")
        GameTooltip:AddLine("Status: " .. (StayInYourLaneDB.enabled and "|cff00ff00Enabled|r" or "|cffff5555Off (Blizzard Default)|r"), 1, 1, 1)
        GameTooltip:AddLine("Left-click: Toggle on/off", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Shift + Left-click: Resync zone quests", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Right-click: Open About", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Right-click + drag: Move around rim", 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)

    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    ns.Minimap.UpdatePosition()
    ns.Minimap.UpdateVisuals()
    return button
end
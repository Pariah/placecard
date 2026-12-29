-- Placecard's widgets: Xlibris's shared kit (Button, Switch, Segmented, Scroll, Confirm, Card, RowRule, Brand, Tip,
-- Window) plus its own.
--   W.Input(parent, width, hint)           one-line field; .box is the EditBox; :GetText/:SetText
--   W.TextArea(parent, hint)               multi-line field (size it with points); .box is the EditBox
--   W.Heading(parent, n, text)             "01  TITLE ------"; place .num, the rest follows
local _, P = ...
local T = P.Theme
local C = T.C

local W = Xlibris.Widgets(T, "Placecard")
P.W = W

W.PAD_L, W.PAD_R = 32, 34

--------------------------------------------------------------------------------
-- Text fields
--------------------------------------------------------------------------------
local function Focusable(frame, box, edge)
    box:HookScript("OnEditFocusGained", function() edge:SetBorder(C.accentLine) end)
    box:HookScript("OnEditFocusLost", function() edge:SetBorder(C.border) end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    frame:EnableMouse(true)
    frame:SetScript("OnMouseDown", function() box:SetFocus() end)
end

function W.Input(parent, width, hint)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width or 200, 30)
    local edge = T.Box(f, 6, C.field, C.border)
    local box = CreateFrame("EditBox", nil, f)
    box:SetPoint("TOPLEFT", 10, 0)
    box:SetPoint("BOTTOMRIGHT", -10, 0)
    box:SetAutoFocus(false)
    box:SetFont(T.UI.medium, 12.5, "")
    box:SetTextColor(T.RGBA(C.text))
    box:SetMaxLetters(80)
    f.box = box
    f.hint = T.Text(f, "medium", 12.5, C.disabled)
    f.hint:SetPoint("LEFT", 10, 0)
    f.hint:SetText(hint or "")
    box:HookScript("OnTextChanged", function(self) f.hint:SetShown(self:GetText() == "") end)
    Focusable(f, box, edge)
    function f:GetText() return box:GetText() end
    function f:SetText(t) box:SetText(t or ""); f.hint:SetShown((t or "") == "") end
    return f
end

function W.TextArea(parent, hint)
    local f = CreateFrame("Frame", nil, parent)
    local edge = T.Box(f, 6, C.field, C.border)
    local sc = CreateFrame("ScrollFrame", nil, f)
    sc:SetPoint("TOPLEFT", 10, -8)
    sc:SetPoint("BOTTOMRIGHT", -10, 8)
    local box = CreateFrame("EditBox", nil, sc)
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:SetMaxLetters(0)
    box:SetFont(T.UI.mono, 11.5, "")
    box:SetTextColor(T.RGBA(C.text))
    box:SetWidth(400)
    sc:SetScrollChild(box)
    sc:SetScript("OnSizeChanged", function(_, w) box:SetWidth(math.max(100, w or 0)) end)
    sc:EnableMouseWheel(true)
    sc:SetScript("OnMouseWheel", function(self, d)
        local range = self:GetVerticalScrollRange() or 0
        self:SetVerticalScroll(math.max(0, math.min(range, self:GetVerticalScroll() - d * 40)))
    end)
    box:SetScript("OnCursorChanged", function(_, _, y, _, h)
        -- keep the caret in view while typing
        local top, view = sc:GetVerticalScroll(), sc:GetHeight()
        y = -(y or 0)
        if y < top then sc:SetVerticalScroll(y) elseif y + (h or 0) > top + view then sc:SetVerticalScroll(y + (h or 0) - view) end
    end)
    f.box = box
    f.hint = T.Text(f, "medium", 12, C.disabled)
    f.hint:SetPoint("TOPLEFT", 10, -9)
    f.hint:SetText(hint or "")
    box:HookScript("OnTextChanged", function(self) f.hint:SetShown(self:GetText() == "") end)
    Focusable(f, box, edge)
    function f:GetText() return box:GetText() end
    function f:SetText(t) box:SetText(t or ""); f.hint:SetShown((t or "") == "") end
    return f
end

-- "01  TITLE ------". Anchor .num (TOPLEFT); .right is a frame at the rule's right end for buttons.
function W.Heading(parent, n, text)
    local h = {}
    h.num = T.Text(parent, "mono", 11, C.accent)
    h.num:SetText(("%02d"):format(n))
    h.title = T.Text(parent, "caps", 11, C.quiet)
    h.title:SetPoint("LEFT", h.num, "RIGHT", 10, 0)
    h.title:SetText(text:upper())
    h.rule = parent:CreateTexture(nil, "ARTWORK")
    h.rule:SetColorTexture(T.RGBA(C.line))
    T.Hairline(h.rule)
    h.rule:SetPoint("LEFT", h.title, "RIGHT", 10, 0)
    h.rule:SetPoint("RIGHT", parent, "RIGHT", -W.PAD_R, 0)
    -- buttons on the heading line sit at its right end; the rule stops short of them
    function h:Place(y)
        self.num:ClearAllPoints()
        self.num:SetPoint("TOPLEFT", parent, "TOPLEFT", W.PAD_L, y)
    end
    function h:Reserve(width)
        self.rule:SetPoint("RIGHT", parent, "RIGHT", -W.PAD_R - (width > 0 and width + 12 or 0), 0)
    end
    return h
end

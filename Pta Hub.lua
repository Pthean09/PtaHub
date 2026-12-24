--[[
================================================================
  PTA HUB v2
----------------------------------------------------------------
  THAY ĐỔI:
    - Giao diện mới: cửa sổ dạng tab (Di chuyển / AimBot / Tự động /
      Hình ảnh / Cài đặt), toggle/slider/dropdown mới, thanh trạng thái,
      tự co giãn theo màn hình (mobile), thông báo dạng toast,
      nút "Gỡ script" tắt sạch mọi tính năng
    - AimBot: khoá camera vào mục tiêu gần tâm màn hình nhất trong
      vòng FOV; người chơi/quái, đầu/thân, độ mượt, bỏ qua đồng đội,
      kiểm tra tường, giữ chuột phải hoặc luôn bật (mobile)
    - Tối ưu:
        * 1 bộ xử lý kéo-thả chung thay cho N kết nối input toàn cục
        * Noclip cache part nhân vật, không GetDescendants mỗi frame
        * Speed/Jump giữ giá trị theo sự kiện, không chạy mỗi frame
        * Auto Loot bỏ quét toàn workspace ở mỗi waypoint
        * ItemFinder kiểm tra rẻ trước, quét ban đầu chia lô,
          tự tắt khi không còn ESP vật phẩm / Auto Loot dùng tới
        * Farm/Loot chạy Heartbeat thay vì RenderStepped
        * ESP + nhãn khoảng cách dùng chung 1 vòng lặp cập nhật
        * Sửa: ESP mất khi người chơi có sẵn hồi sinh; toggle Farm
          không tắt được hiển thị toggle Loot
    - Fix Lag (siêu mạnh): giữ nguyên
================================================================
--]]

local LOOT_NAME_FILTER = { "rương", "ruong", "chest", "treasure" }
local function nameMatchesLootFilter(name)
    local n = string.lower(name)
    for _, k in ipairs(LOOT_NAME_FILTER) do
        if n:find(k, 1, true) then return true end
    end
    return false
end

local Players           = game:GetService("Players")
local RunService        = game:GetService("RunService")
local TweenService      = game:GetService("TweenService")
local UserInputService  = game:GetService("UserInputService")
local CollectionService = game:GetService("CollectionService")
local Lighting          = game:GetService("Lighting")
local MaterialService   = game:GetService("MaterialService")
local LocalPlayer       = Players.LocalPlayer
local PlayerGui         = LocalPlayer:WaitForChild("PlayerGui")

local ItemFinder -- forward declare

local CONFIG = {
    GuiName         = "UtilityMenuGui",
    ToggleKey       = Enum.KeyCode.RightShift,
    WalkSpeed       = { Min = 1, Max = 500, Default = 16 },
    Jump            = { Min = 1, Max = 500, Default = 50 },
    FarmHeight      = { Min = 3, Max = 30, Default = 8 },
    FarmDistance    = { Min = 3, Max = 25, Default = 8 },
    AttackDistance  = 12,
    AttackSettle    = 0.25,
    MoveMode        = "Align",
    StopDistanceLoot = 2,
    RetargetInterval = 0.2,
    TeleportThreshold = 60,
    EnemyTag            = "FarmableEnemy",
    FallbackEnemyFolder = "Enemies",
    ESP = {
        Color = Color3.fromRGB(0, 200, 255),
        ShowName = true, ShowHealth = true, ShowDistance = true,
        SameTeamOnly = false,
    },
    ItemESP = {
        FillColor = Color3.fromRGB(255, 200, 0),
        OutlineColor = Color3.fromRGB(255, 255, 255),
    },
    Aim = {
        Fov = { Min = 30, Max = 500, Default = 150 },
        Smooth = 0.5,          -- 0 = khoá tức thì, 0.95 = rất mượt
        MaxDistance = 1500,    -- studs
        CandidateRefresh = 0.25, -- giây làm mới danh sách mục tiêu
    },
    RefreshInterval = 0.25, -- vòng cập nhật chung: trạng thái + nhãn ESP
    NotifyDuration = 2.5,
}

local THEME = {
    Bg        = Color3.fromRGB(21, 24, 28),
    Side      = Color3.fromRGB(16, 19, 22),
    Card      = Color3.fromRGB(34, 39, 44),
    CardHover = Color3.fromRGB(45, 54, 58),
    Stroke    = Color3.fromRGB(61, 68, 74),
    Accent    = Color3.fromRGB(139, 232, 199),
    Text      = Color3.fromRGB(235, 238, 245),
    SubText   = Color3.fromRGB(172, 187, 193),
    Off       = Color3.fromRGB(52, 57, 72),
    Danger    = Color3.fromRGB(225, 80, 80),
}
local UI_MOTION = true
local TWEEN_FAST = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local function tween(inst, props, info)
    if not UI_MOTION then
        for property, value in pairs(props) do inst[property] = value end
        return
    end
    TweenService:Create(inst, info or TWEEN_FAST, props):Play()
end
-- Tạo instance, gán Parent sau cùng (nhanh hơn gán Parent trước)
local function new(class, props)
    local inst = Instance.new(class)
    if inst:IsA("GuiObject") then inst.BorderSizePixel = 0 end
    local parent = props.Parent
    props.Parent = nil
    for k, v in pairs(props) do inst[k] = v end
    inst.Parent = parent
    return inst
end
local function corner(parent, radius)
    return new("UICorner", { CornerRadius = UDim.new(0, radius or 6), Parent = parent })
end
local function stroke(parent, color, thickness, transparency)
    return new("UIStroke", {
        Color = color or THEME.Stroke, Thickness = thickness or 1,
        Transparency = transparency or 0,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = parent,
    })
end
local function padding(parent, top, right, bottom, left)
    return new("UIPadding", {
        PaddingTop = UDim.new(0, top), PaddingRight = UDim.new(0, right),
        PaddingBottom = UDim.new(0, bottom), PaddingLeft = UDim.new(0, left),
        Parent = parent,
    })
end

do
    local old = PlayerGui:FindFirstChild(CONFIG.GuiName)
    if old then old:Destroy() end
end

local function getCharacter() return LocalPlayer.Character end
local function getHumanoid()
    local c = getCharacter()
    return c and c:FindFirstChildOfClass("Humanoid") or nil
end
local function getHRP()
    local c = getCharacter()
    return c and c:FindFirstChild("HumanoidRootPart") or nil
end
local function isAlive()
    local h = getHumanoid()
    return h ~= nil and h.Health > 0
end
local function normalizeName(n) return (n:gsub("%s*%(%d+%)%s*$", "")) end
local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

-- ============================================================
-- NOTIFY
-- ============================================================
local NotifyContainer
local notifyOrder = 0
-- Toast xếp chồng bằng UIListLayout (không phải tween lại từng cái)
local function notify(message, isError)
    if not NotifyContainer or not NotifyContainer.Parent then return end
    notifyOrder += 1
    local toast = new("Frame", {
        BackgroundColor3 = THEME.Card, Size = UDim2.fromOffset(0, 32),
        AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = notifyOrder,
    })
    corner(toast, 8)
    local edge = stroke(toast, isError and THEME.Danger or THEME.Accent, 1, 0.3)
    padding(toast, 0, 14, 0, 14)
    local label = new("TextLabel", {
        BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.X,
        Size = UDim2.fromScale(0, 1), Font = Enum.Font.GothamMedium, TextSize = 12,
        TextColor3 = THEME.Text, Text = message, Parent = toast,
    })
    toast.Parent = NotifyContainer
    task.delay(CONFIG.NotifyDuration, function()
        if not toast.Parent then return end
        local fade = TweenInfo.new(0.3)
        tween(toast, { BackgroundTransparency = 1 }, fade)
        tween(label, { TextTransparency = 1 }, fade)
        tween(edge, { Transparency = 1 }, fade)
        task.wait(0.3)
        toast:Destroy()
    end)
end

-- ============================================================
-- NOCLIP
-- ============================================================
local NoclipManager = { _refCount=0, _active=false, _saved={}, _parts={}, _conns={}, _charConn=nil }
function NoclipManager:_track(part)
    if not part:IsA("BasePart") or self._saved[part] then return end
    self._saved[part] = { collide=part.CanCollide, massless=part.Massless }
    table.insert(self._parts, part)
    part.CanCollide = false; part.Massless = true
end
-- Cache part của nhân vật 1 lần + theo dõi part mới, thay vì GetDescendants mỗi frame
function NoclipManager:_bindChar(char)
    if self._charConn then self._charConn:Disconnect(); self._charConn = nil end
    self._parts = {}
    if not char then return end
    for _, d in ipairs(char:GetDescendants()) do self:_track(d) end
    self._charConn = char.DescendantAdded:Connect(function(d) self:_track(d) end)
end
function NoclipManager:_start()
    if self._active then return end
    self._active = true
    self:_bindChar(getCharacter())
    table.insert(self._conns, RunService.PreSimulation:Connect(function()
        for _, p in ipairs(self._parts) do
            if p.CanCollide then p.CanCollide = false end
        end
    end))
    table.insert(self._conns, LocalPlayer.CharacterAdded:Connect(function(char)
        self._saved = {}
        self:_bindChar(char)
    end))
end
function NoclipManager:_stop()
    if not self._active then return end
    self._active = false
    for _, c in ipairs(self._conns) do c:Disconnect() end
    self._conns = {}
    if self._charConn then self._charConn:Disconnect(); self._charConn = nil end
    for part, s in pairs(self._saved) do
        part.CanCollide = s.collide; part.Massless = s.massless
    end
    self._saved = {}; self._parts = {}
end
function NoclipManager:acquire()
    self._refCount += 1
    if self._refCount == 1 then self:_start() end
end
function NoclipManager:release()
    self._refCount = math.max(0, self._refCount-1)
    if self._refCount == 0 then self:_stop() end
end

-- ============================================================
-- BẢO VỆ CHUNG
-- ============================================================
local PROTECT_KEYWORDS = {
    "rương","ruong","chest","treasure","fruit","devil",
    "loot","drop","item","spawn","baseplate",
}
local function isProtectedFromFixLag(inst)
    if not inst or not inst.Parent then return true end
    if inst.Name == "UtilityESP" then return true end
    local myChar = LocalPlayer.Character
    if myChar and (inst == myChar or inst:IsDescendantOf(myChar)) then return true end
    if ItemFinder then
        if ItemFinder.espObjects and ItemFinder.espObjects[inst] then return true end
        local parent = inst.Parent
        for _ = 1, 3 do
            if not parent then break end
            if ItemFinder.espObjects and ItemFinder.espObjects[parent] then return true end
            if ItemFinder.Discovered and ItemFinder.Discovered[parent] then return true end
            parent = parent.Parent
        end
    end
    local n = string.lower(inst.Name)
    for _, k in ipairs(PROTECT_KEYWORDS) do
        if n:find(k, 1, true) then return true end
    end
    if inst:FindFirstChildWhichIsA("ProximityPrompt", false) then return true end
    if inst:FindFirstChildWhichIsA("ClickDetector", false) then return true end
    return false
end

-- ============================================================
-- FIX LAG (SIÊU MẠNH) — kiểu CHẾ ĐỘ NHANH
--  - Bề mặt công trình: SmoothPlastic phẳng, GIỮ màu gốc, xoá mọi texture
--    (Decal/Texture/SurfaceAppearance/MaterialVariant/MeshPart.TextureID/
--    SpecialMesh.TextureId/quần áo), không bóng đổ, không phản chiếu
--  - Xoá bầu trời: ẩn Sky/Clouds/Atmosphere, thay bằng Sky trống
--  - Xoá MỌI hiệu ứng: particle (kể cả hiệu ứng skill bắn bằng :Emit),
--    trail/beam/smoke/fire/sparkles/explosion, đèn, post-effect, highlight,
--    selection, billboard/surfacegui, part hiệu ứng Neon/ForceField
--  - Tắt bóng + ánh sáng môi trường, hạ chất lượng đồ hoạ, nước phẳng
--  - Lọc theo ClassName, quét lại theo lô, dọn instance đã bị huỷ
-- ============================================================
local SKY_BLUE = Color3.fromRGB(70, 130, 180)
local FIXLAG_BATCH  = 1500 -- số instance xử lý mỗi frame khi quét
local FIXLAG_RESCAN = 5    -- giây nghỉ giữa 2 lượt quét lại

-- Gỡ khỏi cây (trả lại khi tắt)
local FIXLAG_HIDE = {
    Sky = true, Clouds = true, Atmosphere = true,
    SurfaceAppearance = true, MaterialVariant = true,
}
local OFF = { Enabled = false }
-- ClassName -> { thuộc tính = giá trị }
local FIXLAG_RULES = {
    -- Lifetime 0 + trong suốt: chặn cả hạt bắn bằng :Emit() (Enabled=false không chặn được)
    ParticleEmitter = { Enabled = false, Lifetime = NumberRange.new(0),
        Transparency = NumberSequence.new(1) },
    Trail = OFF, Beam = OFF, Smoke = OFF, Fire = OFF, Sparkles = OFF,
    PointLight = OFF, SpotLight = OFF, SurfaceLight = OFF,
    BloomEffect = OFF, BlurEffect = OFF, SunRaysEffect = OFF,
    ColorCorrectionEffect = OFF, DepthOfFieldEffect = OFF,
    Highlight = OFF, BillboardGui = OFF, SurfaceGui = OFF,
    Explosion = { Visible = false },
    SelectionBox = { Visible = false }, SelectionSphere = { Visible = false },
    Decal = { Transparency = 1 }, Texture = { Transparency = 1 },
    SpecialMesh = { TextureId = "" },
    Shirt = { ShirtTemplate = "" }, Pants = { PantsTemplate = "" },
    ShirtGraphic = { Graphic = "" },
    Sound = { Volume = 0 },
    Humanoid = { DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None },
}
-- Part không va chạm làm bằng các vật liệu này gần như luôn là hiệu ứng
local FIXLAG_VFX_MATERIAL = {
    [Enum.Material.Neon] = true, [Enum.Material.ForceField] = true,
}
local FIXLAG_LIGHTING = {
    FogColor = SKY_BLUE, FogStart = 5000, FogEnd = 8000,
    GlobalShadows = false, ShadowSoftness = 0,
    EnvironmentDiffuseScale = 0, EnvironmentSpecularScale = 0,
    Brightness = 2, ClockTime = 14, GeographicLatitude = 0,
    ExposureCompensation = 0,
}
local FIXLAG_TERRAIN = {
    WaterColor = SKY_BLUE, WaterWaveSize = 0, WaterTransparency = 0,
    WaterReflectance = 0, Decoration = false,
}

local FixLag = { enabled=false, gen=0, saved={}, env={}, hidden={}, conns={}, blankSky=nil }

local function getProp(inst, prop) return inst[prop] end
local function setProp(inst, prop, val) inst[prop] = val end
-- Executor: thuộc tính bị khoá (Technology, QualityLevel...) đi qua get/sethiddenproperty
local function tryGet(inst, prop)
    local ok, val = pcall(getProp, inst, prop)
    if not ok and gethiddenproperty then ok, val = pcall(gethiddenproperty, inst, prop) end
    return ok, val
end
local function trySet(inst, prop, val)
    if not pcall(setProp, inst, prop, val) and sethiddenproperty then
        pcall(sethiddenproperty, inst, prop, val)
    end
end
local function remember(store, inst, prop, newVal)
    local ok, cur = tryGet(inst, prop)
    if not ok or cur == newVal then return end
    local e = store[inst]
    if not e then e = {}; store[inst] = e end
    if e[prop] == nil then e[prop] = cur end
    trySet(inst, prop, newVal)
end
local function restoreStore(store)
    for inst, props in pairs(store) do
        for prop, val in pairs(props) do trySet(inst, prop, val) end
    end
end
local function makeBlankSky()
    local sky = Instance.new("Sky")
    sky.Name = "FixLagSky"
    for _, face in ipairs({ "Bk", "Dn", "Ft", "Lf", "Rt", "Up" }) do
        sky["Skybox" .. face] = ""
    end
    sky.SunTextureId = ""; sky.MoonTextureId = ""
    sky.CelestialBodiesShown = false; sky.StarCount = 0
    return sky
end

function FixLag:_hide(inst)
    if self.hidden[inst] then return end
    local parent = inst.Parent
    if pcall(setProp, inst, "Parent", nil) then self.hidden[inst] = parent end
end
function FixLag:_simplifyPart(part)
    local e = self.saved[part]
    local mat = (e and e.Material) or part.Material
    if FIXLAG_VFX_MATERIAL[mat] and not part.CanCollide then
        remember(self.saved, part, "LocalTransparencyModifier", 1)
    end
    remember(self.saved, part, "Material", Enum.Material.SmoothPlastic)
    remember(self.saved, part, "MaterialVariant", "")
    remember(self.saved, part, "CastShadow", false)
    remember(self.saved, part, "Reflectance", 0)
    if part:IsA("MeshPart") then remember(self.saved, part, "TextureID", "") end
end
function FixLag:_process(inst)
    local cls = inst.ClassName
    local rule = FIXLAG_RULES[cls]
    local isPart = not rule and cls ~= "Terrain" and inst:IsA("BasePart")
    if not (rule or isPart or FIXLAG_HIDE[cls] or cls == "Accessory"
        or cls == "Hat" or cls == "AnimationController") then return end
    if inst == self.blankSky or isProtectedFromFixLag(inst) then return end
    if isPart then
        self:_simplifyPart(inst)
    elseif rule then
        for prop, val in pairs(rule) do remember(self.saved, inst, prop, val) end
        if cls == "ParticleEmitter" or cls == "Trail" then pcall(inst.Clear, inst) end
    elseif FIXLAG_HIDE[cls] then
        self:_hide(inst)
    elseif cls == "AnimationController" then
        local animator = inst:FindFirstChildOfClass("Animator")
        if animator then
            for _, a in ipairs(animator:GetPlayingAnimationTracks()) do
                pcall(function() a:Stop(0) end)
            end
        end
    else
        local h = inst:FindFirstChild("Handle")
        if h then remember(self.saved, h, "Transparency", 1) end
    end
end
function FixLag:_applyTo(container)
    for _, d in ipairs(container:GetDescendants()) do
        self:_process(d)
    end
end
-- Bỏ instance đã bị game huỷ (hiệu ứng skill...) để bộ nhớ không phình
function FixLag:_prune()
    for inst in pairs(self.saved) do
        if inst.Parent == nil then self.saved[inst] = nil end
    end
    for inst, parent in pairs(self.hidden) do
        if parent.Parent == nil then self.hidden[inst] = nil end
    end
end
function FixLag:_rescanLoop(gen)
    while self.enabled and self.gen == gen do
        for i, d in ipairs(workspace:GetDescendants()) do
            if not self.enabled or self.gen ~= gen then return end
            self:_process(d)
            if i % FIXLAG_BATCH == 0 then task.wait() end
        end
        self:_prune()
        task.wait(FIXLAG_RESCAN)
    end
end
function FixLag:start()
    if self.enabled then return end
    self.enabled = true
    self.gen += 1
    self.saved = {}; self.env = {}; self.hidden = {}
    self:_applyTo(Lighting)
    self:_applyTo(MaterialService)
    self.blankSky = makeBlankSky()
    self.blankSky.Parent = Lighting
    for k, v in pairs(FIXLAG_LIGHTING) do remember(self.env, Lighting, k, v) end
    for k, v in pairs(FIXLAG_TERRAIN) do remember(self.env, workspace.Terrain, k, v) end
    pcall(function()
        remember(self.env, Lighting, "Technology", Enum.Technology.Compatibility)
    end)
    pcall(function()
        remember(self.env, UserSettings():GetService("UserGameSettings"),
            "SavedQualityLevel", Enum.SavedQualitySetting.QualityLevel1)
    end)
    pcall(function()
        remember(self.env, settings().Rendering, "QualityLevel", Enum.QualityLevel.Level01)
    end)
    table.insert(self.conns, workspace.DescendantAdded:Connect(function(d)
        if self.enabled then self:_process(d) end
    end))
    table.insert(self.conns, Lighting.DescendantAdded:Connect(function(d)
        if self.enabled then self:_process(d) end
    end))
    task.spawn(self._rescanLoop, self, self.gen)
end
function FixLag:stop()
    if not self.enabled then return end
    self.enabled = false
    for _, c in ipairs(self.conns) do c:Disconnect() end
    self.conns = {}
    restoreStore(self.saved); restoreStore(self.env)
    self.saved = {}; self.env = {}
    if self.blankSky then self.blankSky:Destroy(); self.blankSky = nil end
    for inst, parent in pairs(self.hidden) do pcall(setProp, inst, "Parent", parent) end
    self.hidden = {}
end

-- ============================================================
-- FULL BRIGHT
-- ============================================================
local FullBright = { enabled=false, originals=nil, conn=nil }
local FB_VALUES = {
    Brightness = 2, Ambient = Color3.fromRGB(180,180,180),
    OutdoorAmbient = Color3.fromRGB(180,180,180),
    ExposureCompensation = 0.2, GlobalShadows = false,
    EnvironmentDiffuseScale = 0.6, EnvironmentSpecularScale = 0.6,
}
function FullBright:start()
    if self.enabled then return end
    self.enabled = true
    self.originals = {}
    for k in pairs(FB_VALUES) do self.originals[k] = Lighting[k] end
    for k, v in pairs(FB_VALUES) do pcall(function() Lighting[k] = v end) end
    self.conn = Lighting:GetPropertyChangedSignal("Brightness"):Connect(function()
        if self.enabled and Lighting.Brightness ~= FB_VALUES.Brightness then
            Lighting.Brightness = FB_VALUES.Brightness
        end
    end)
end
function FullBright:stop()
    if not self.enabled then return end
    self.enabled = false
    if self.conn then self.conn:Disconnect(); self.conn = nil end
    if self.originals then
        for k, v in pairs(self.originals) do pcall(function() Lighting[k] = v end) end
        self.originals = nil
    end
end

-- ============================================================
-- SPEED WALK
-- ============================================================
local SpeedWalk = { enabled=false, value=CONFIG.WalkSpeed.Default, original=nil, conns={}, propConn=nil }
-- Theo sự kiện: chỉ ghi đè khi game đổi WalkSpeed, không kiểm tra mỗi frame
local function speedHook(hum)
    if SpeedWalk.propConn then SpeedWalk.propConn:Disconnect() end
    SpeedWalk.propConn = nil
    if not hum then return end
    if SpeedWalk.original == nil then SpeedWalk.original = hum.WalkSpeed end
    hum.WalkSpeed = SpeedWalk.value
    SpeedWalk.propConn = hum:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
        if SpeedWalk.enabled and hum.WalkSpeed ~= SpeedWalk.value then
            hum.WalkSpeed = SpeedWalk.value
        end
    end)
end
function SpeedWalk:start()
    if self.enabled then return end
    self.enabled = true
    speedHook(getHumanoid())
    table.insert(self.conns, LocalPlayer.CharacterAdded:Connect(function(char)
        local hum = char:WaitForChild("Humanoid", 5)
        if self.enabled and hum then speedHook(hum) end
    end))
end
function SpeedWalk:stop()
    if not self.enabled then return end
    self.enabled = false
    if self.propConn then self.propConn:Disconnect(); self.propConn = nil end
    for _, c in ipairs(self.conns) do c:Disconnect() end
    self.conns = {}
    local hum = getHumanoid()
    if hum then hum.WalkSpeed = self.original or CONFIG.WalkSpeed.Default end
    self.original = nil
end
function SpeedWalk:set(v)
    self.value = clamp(tonumber(v) or self.value, CONFIG.WalkSpeed.Min, CONFIG.WalkSpeed.Max)
    if self.enabled then
        local hum = getHumanoid()
        if hum then hum.WalkSpeed = self.value end
    end
end

-- ============================================================
-- HIGH JUMP
-- ============================================================
local HighJump = { enabled=false, value=CONFIG.Jump.Default, mode="JumpPower", original=nil, conn=nil, propConns={} }
local function detectJumpMode(h)
    if not h then return "JumpPower" end
    return h.UseJumpPower and "JumpPower" or "JumpHeight"
end
local function applyJump(h)
    h = h or getHumanoid(); if not h then return end
    if HighJump.mode == "JumpPower" then
        h.UseJumpPower = true; h.JumpPower = HighJump.value
    else
        h.UseJumpPower = false; h.JumpHeight = HighJump.value
    end
end
local function clearJumpHooks()
    for _, c in ipairs(HighJump.propConns) do c:Disconnect() end
    HighJump.propConns = {}
end
-- Theo sự kiện thay vì PreSimulation mỗi frame
local function jumpHook(hum)
    clearJumpHooks()
    if not hum then return end
    HighJump.mode = detectJumpMode(hum)
    if HighJump.original == nil then
        HighJump.original = (HighJump.mode == "JumpPower") and hum.JumpPower or hum.JumpHeight
    end
    applyJump(hum)
    local function enforce()
        if HighJump.enabled then applyJump(hum) end
    end
    for _, prop in ipairs({ "JumpPower", "JumpHeight", "UseJumpPower" }) do
        table.insert(HighJump.propConns, hum:GetPropertyChangedSignal(prop):Connect(enforce))
    end
end
function HighJump:start()
    if self.enabled then return end
    self.enabled = true
    jumpHook(getHumanoid())
    self.conn = LocalPlayer.CharacterAdded:Connect(function(char)
        local hum = char:WaitForChild("Humanoid", 5)
        if self.enabled and hum then jumpHook(hum) end
    end)
end
function HighJump:stop()
    if not self.enabled then return end
    self.enabled = false
    clearJumpHooks()
    if self.conn then self.conn:Disconnect(); self.conn = nil end
    local hum = getHumanoid()
    if hum then
        local o = self.original or CONFIG.Jump.Default
        if self.mode == "JumpPower" then hum.UseJumpPower=true; hum.JumpPower=o
        else hum.UseJumpPower=false; hum.JumpHeight=o end
    end
    self.original = nil
end
function HighJump:set(v)
    self.value = clamp(tonumber(v) or self.value, CONFIG.Jump.Min, CONFIG.Jump.Max)
    if self.enabled then applyJump() end
end

-- ============================================================
-- ATTACK
-- ============================================================
local AttackState = {
    cooldown = 0.15, maxDistance = CONFIG.AttackDistance,
    settleTime = CONFIG.AttackSettle, lastAttackAt = 0, debug = false,
}
local function attackTarget(target)
    if not target or not target.Parent then return false end
    local hrp = getHRP(); if not hrp then return false end
    local enemyRoot = target:FindFirstChild("HumanoidRootPart") or target.PrimaryPart
    if not enemyRoot then return false end
    local dist = (hrp.Position - enemyRoot.Position).Magnitude
    if dist > AttackState.maxDistance then return false end
    local now = os.clock()
    if now - AttackState.lastAttackAt < AttackState.cooldown then return false end
    AttackState.lastAttackAt = now
    if AttackState.debug then
        print(string.format("[Attack] HIT %s — dist=%.1f", target.Name, dist))
    end
    return true
end

-- ============================================================
-- ITEM FINDER
-- ============================================================
ItemFinder = {
    enabled = false, espEnabled = false,
    Discovered = {}, espObjects = {},
    scanConn = nil, removeConn = nil, Blacklist = {},
    KEYWORDS = { "chest", "fruit", "devil", "treasure", "loot", "rương", "ruong" },
    IGNORE = {
        "door","gate","shop","sign","teleport","elevator","button",
        "lever","npc","dialog","bank","atm","vehicle","baseplate",
        "spawnlocation","camera","light","humanoid","head","torso",
        "effect","sound","guiparent","hint","label","frame","ui",
        "gui","text","mesh","union","tool","weapon","sword",
    },
}
local function _l(s) return string.lower(s) end
local function _kw(name, list)
    local n = _l(name)
    for _, k in ipairs(list) do
        if n:find(k, 1, true) then return true end
    end
    return false
end
-- Kiểm tra rẻ trước (ClassName, hàm C), chỉ so khớp IGNORE khi đã là ứng viên
function ItemFinder:isCollectible(inst)
    if not inst or not inst.Parent then return false, nil end
    if not (inst:IsA("Model") or inst:IsA("BasePart")) then return false, nil end
    if Players:GetPlayerFromCharacter(inst) then return false, nil end
    local kind
    if inst:FindFirstChildWhichIsA("ProximityPrompt", true) then kind = "prompt"
    elseif inst:FindFirstChildWhichIsA("ClickDetector", true) then kind = "click"
    elseif _kw(inst.Name, self.KEYWORDS) then kind = "name"
    else return false, nil end
    if _kw(inst.Name, self.IGNORE) then return false, nil end
    return true, kind
end
function ItemFinder:isBlacklisted(inst)
    local exp = self.Blacklist[inst]
    if not exp then return false end
    if os.clock() > exp then self.Blacklist[inst] = nil; return false end
    return true
end
function ItemFinder:addBlacklist(inst, seconds)
    self.Blacklist[inst] = os.clock() + (seconds or 8)
end
function ItemFinder:addESP(inst)
    if self.espObjects[inst] then return end
    local base = inst:IsA("BasePart") and inst or inst:FindFirstChildWhichIsA("BasePart")
    if not base then return end
    local hl = Instance.new("Highlight")
    hl.Name = "ItemESP"
    hl.FillColor = CONFIG.ItemESP.FillColor
    hl.OutlineColor = CONFIG.ItemESP.OutlineColor
    hl.FillTransparency = 0.6; hl.OutlineTransparency = 0
    hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    hl.Adornee = inst; hl.Parent = inst
    local bb = Instance.new("BillboardGui")
    bb.Name = "ItemESP"; bb.Size = UDim2.new(0, 130, 0, 32)
    bb.StudsOffset = Vector3.new(0, 2.5, 0); bb.AlwaysOnTop = true
    bb.Adornee = base; bb.Parent = base
    local bg = Instance.new("Frame")
    bg.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
    bg.BackgroundTransparency = 0.35
    bg.Size = UDim2.new(1, 0, 1, 0)
    bg.BorderSizePixel = 0; bg.Parent = bb
    local bc = Instance.new("UICorner"); bc.CornerRadius = UDim.new(0, 5); bc.Parent = bg
    local nameL = Instance.new("TextLabel")
    nameL.BackgroundTransparency = 1
    nameL.Size = UDim2.new(1, -8, 0, 16)
    nameL.Position = UDim2.new(0, 4, 0, 1)
    nameL.Font = Enum.Font.GothamBold; nameL.TextSize = 11
    nameL.TextColor3 = Color3.fromRGB(255, 220, 100)
    nameL.TextXAlignment = Enum.TextXAlignment.Left
    nameL.Text = normalizeName(inst.Name); nameL.Parent = bg
    local distL = Instance.new("TextLabel")
    distL.BackgroundTransparency = 1
    distL.Size = UDim2.new(1, -8, 0, 12)
    distL.Position = UDim2.new(0, 4, 0, 17)
    distL.Font = Enum.Font.Gotham; distL.TextSize = 10
    distL.TextColor3 = Color3.fromRGB(220, 220, 220)
    distL.TextXAlignment = Enum.TextXAlignment.Left
    distL.Text = "..."; distL.Parent = bg
    self.espObjects[inst] = { hl = hl, bb = bb, distL = distL }
end
function ItemFinder:removeESP(inst)
    local e = self.espObjects[inst]
    if not e then return end
    if e.hl then e.hl:Destroy() end
    if e.bb then e.bb:Destroy() end
    self.espObjects[inst] = nil
end
function ItemFinder:register(inst, kind)
    if self.Discovered[inst] then return end
    self.Discovered[inst] = { key = normalizeName(inst.Name), kind = kind }
    if self.espEnabled then self:addESP(inst) end
end
function ItemFinder:unregister(inst)
    self.Discovered[inst] = nil
    self:removeESP(inst)
end
function ItemFinder:scanNode(inst)
    local ok, kind = self:isCollectible(inst)
    if ok then self:register(inst, kind) end
end
-- Quét chia lô để không đứng hình khi map lớn
local ITEM_SCAN_BATCH = 3000
function ItemFinder:scanAll()
    for i, d in ipairs(workspace:GetDescendants()) do
        if not self.enabled then return end
        self:scanNode(d)
        if i % ITEM_SCAN_BATCH == 0 then task.wait() end
    end
end
function ItemFinder:start()
    if self.enabled then return end
    self.enabled = true
    task.spawn(self.scanAll, self)
    self.scanConn = workspace.DescendantAdded:Connect(function(d)
        if not self.enabled then return end
        local node = d
        if d:IsA("ProximityPrompt") or d:IsA("ClickDetector") then
            -- prompt load sau vật chứa: quét lại vật chứa nó
            node = d.Parent
            if node and node:IsA("Attachment") then node = node.Parent end
        elseif not (d:IsA("Model") or d:IsA("BasePart")) then
            return
        end
        task.defer(function()
            if self.enabled and node and node.Parent then self:scanNode(node) end
        end)
    end)
    self.removeConn = workspace.DescendantRemoving:Connect(function(d)
        if self.Discovered[d] then self:unregister(d) end
    end)
end
function ItemFinder:stop()
    if not self.enabled then return end
    self.enabled = false
    if self.scanConn then self.scanConn:Disconnect(); self.scanConn = nil end
    if self.removeConn then self.removeConn:Disconnect(); self.removeConn = nil end
    for inst in pairs(self.Discovered) do self:unregister(inst) end
    self.Discovered = {}; self.Blacklist = {}
end
function ItemFinder:setESP(on)
    self.espEnabled = on
    for inst in pairs(self.Discovered) do
        if on then self:addESP(inst) else self:removeESP(inst) end
    end
end
function ItemFinder:getPosition(inst)
    if inst:IsA("BasePart") then return inst.Position end
    if inst:IsA("Model") then
        local r = inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart")
        return r and r.Position or nil
    end
    return nil
end
function ItemFinder:collect(inst)
    if not inst or not inst.Parent then return false end
    local p = inst:FindFirstChildWhichIsA("ProximityPrompt", true)
    if p then
        pcall(function()
            p.MaxActivationDistance = math.huge
            p.RequiresLineOfSight = false
            p.Enabled = true
        end)
        pcall(function()
            p:InputHoldBegin()
            local holdDur = p.HoldDuration or 0.2
            task.delay(holdDur + 0.15, function()
                pcall(function() p:InputHoldEnd() end)
            end)
        end)
        return true
    end
    local cd = inst:FindFirstChildWhichIsA("ClickDetector", true)
    if cd then
        pcall(function()
            cd.MaxActivationDistance = math.huge
            cd:Click(LocalPlayer)
        end)
        pcall(function()
            if fireclickdetector then fireclickdetector(cd) end
        end)
        return true
    end
    if inst:IsA("BasePart") or inst:FindFirstChildWhichIsA("BasePart") then
        return true
    end
    return false
end
function ItemFinder:updateDistanceLabels()
    if not self.espEnabled then return end
    local myHrp = getHRP(); if not myHrp then return end
    for inst, e in pairs(self.espObjects) do
        if e.distL and inst.Parent then
            local pos = self:getPosition(inst)
            if pos then
                e.distL.Text = string.format("%d studs",
                    math.floor((pos - myHrp.Position).Magnitude))
            end
        end
    end
end

-- ============================================================
-- AUTO FARM
-- ============================================================
local AutoFarm = {
    enabled=false, selectedType=nil, target=nil, conn=nil,
    noclipHeld=false, status="Tắt",
    findCache=nil, findTimer=0, savedState=nil,
    height = CONFIG.FarmHeight.Default,
    distance = CONFIG.FarmDistance.Default,
    settleStart = nil, targetChanged = nil,
}
local MOVER_NAMES = {
    "AutoFarmAlignPos","AutoFarmAlignOri",
    "AutoFarmHover","AutoFarmGyro","AutoFarmRootAtt",
}
local function destroyMovers(hrp)
    if not hrp then return end
    for _, n in ipairs(MOVER_NAMES) do
        local m = hrp:FindFirstChild(n)
        if m then m:Destroy() end
    end
end
local function getAllEnemies()
    local list = {}
    for _, inst in ipairs(CollectionService:GetTagged(CONFIG.EnemyTag)) do
        if inst:IsA("Model") then table.insert(list, inst)
        elseif inst:IsA("BasePart") and inst.Parent and inst.Parent:IsA("Model") then
            table.insert(list, inst.Parent) end
    end
    if #list == 0 then
        local folder = workspace:FindFirstChild(CONFIG.FallbackEnemyFolder)
        if folder then
            for _, inst in ipairs(folder:GetChildren()) do
                if inst:IsA("Model") then table.insert(list, inst) end
            end
        end
    end
    return list
end
local function getEnemyTypes()
    local set = {}
    for _, m in ipairs(getAllEnemies()) do set[normalizeName(m.Name)] = true end
    local arr = {}
    for k in pairs(set) do table.insert(arr, k) end
    table.sort(arr); return arr
end
local function isEnemyAlive(m)
    if not m or not m.Parent then return false end
    local h = m:FindFirstChildOfClass("Humanoid")
    return h ~= nil and h.Health > 0
end
local function findNearestEnemy(typeName)
    local hrp = getHRP(); if not hrp then return nil end
    local best, bestDist = nil, math.huge
    for _, m in ipairs(getAllEnemies()) do
        if isEnemyAlive(m) and normalizeName(m.Name) == typeName then
            local root = m:FindFirstChild("HumanoidRootPart") or m.PrimaryPart
            if root then
                local d = (root.Position - hrp.Position).Magnitude
                if d < bestDist then
                    bestDist = d; best = { model=m, root=root }
                end
            end
        end
    end
    return best
end
local function autoFarmSetup()
    local hum = getHumanoid(); local hrp = getHRP()
    if not hum or not hrp then return end
    AutoFarm.savedState = {
        anchored = hrp.Anchored, platformStand = hum.PlatformStand,
        autoRotate = hum.AutoRotate, walkSpeed = hum.WalkSpeed,
        jumpPower = hum.JumpPower, jumpHeight = hum.JumpHeight,
        useJumpPower = hum.UseJumpPower,
    }
    destroyMovers(hrp)
    local mode = CONFIG.MoveMode
    if mode == "Anchored" then
        hrp.Anchored = true; hum.PlatformStand = true; hum.AutoRotate = false
        hum.WalkSpeed = 0; hum.JumpPower = 0; hum.JumpHeight = 0
    elseif mode == "Align" then
        hrp.Anchored = false; hum.PlatformStand = true; hum.AutoRotate = false
        hum.WalkSpeed = 0; hum.JumpPower = 0; hum.JumpHeight = 0
        local att = hrp:FindFirstChild("AutoFarmRootAtt")
        if not att then
            att = Instance.new("Attachment"); att.Name = "AutoFarmRootAtt"; att.Parent = hrp
        end
        local ap = Instance.new("AlignPosition")
        ap.Name = "AutoFarmAlignPos"
        ap.Mode = Enum.PositionAlignmentMode.OneAttachment
        ap.Attachment0 = att; ap.MaxForce = 1e6; ap.MaxVelocity = math.huge
        ap.Responsiveness = 25; ap.Position = hrp.Position
        ap.ApplyAtCenterOfMass = false; ap.Parent = hrp
        local ao = Instance.new("AlignOrientation")
        ao.Name = "AutoFarmAlignOri"
        ao.Mode = Enum.OrientationAlignmentMode.OneAttachment
        ao.Attachment0 = att; ao.MaxTorque = 1e6; ao.MaxAngularVelocity = math.huge
        ao.Responsiveness = 25; ao.CFrame = hrp.CFrame; ao.Parent = hrp
    elseif mode == "Ground" then
        hrp.Anchored = false; hum.PlatformStand = false; hum.AutoRotate = true
        hum.WalkSpeed = 0; hum.JumpPower = 0; hum.JumpHeight = 0
    end
end
local function autoFarmRestore()
    local s = AutoFarm.savedState
    if not s then return end
    local hum = getHumanoid(); local hrp = getHRP()
    if hrp then destroyMovers(hrp); hrp.Anchored = s.anchored end
    if hum then
        hum.PlatformStand = s.platformStand; hum.AutoRotate = s.autoRotate
        hum.WalkSpeed = s.walkSpeed; hum.JumpPower = s.jumpPower
        hum.JumpHeight = s.jumpHeight; hum.UseJumpPower = s.useJumpPower
    end
    AutoFarm.savedState = nil
end
local function autoFarmMove(dt, hrp, enemyPos)
    local mode = CONFIG.MoveMode
    if mode == "Align" then
        local ap = hrp:FindFirstChild("AutoFarmAlignPos")
        local ao = hrp:FindFirstChild("AutoFarmAlignOri")
        local standPos = enemyPos + Vector3.new(0, AutoFarm.height, 0)
        if ap then ap.Position = standPos end
        if ao then ao.CFrame = CFrame.lookAt(standPos, enemyPos) end
    elseif mode == "Ground" then
        local currentPos = hrp.Position
        local dirXZ = Vector3.new(currentPos.X - enemyPos.X, 0, currentPos.Z - enemyPos.Z)
        if dirXZ.Magnitude < 0.01 then dirXZ = Vector3.new(0,0,-1) end
        local goalPos = enemyPos + dirXZ.Unit * AutoFarm.distance
        goalPos = Vector3.new(goalPos.X, currentPos.Y, goalPos.Z)
        local delta = goalPos - currentPos
        if delta.Magnitude > 0.3 then
            hrp.CFrame = CFrame.lookAt(currentPos + delta * math.min(1, dt*14), enemyPos)
        else
            hrp.CFrame = CFrame.lookAt(currentPos, enemyPos)
        end
        hrp.AssemblyLinearVelocity = Vector3.zero
    else
        local currentPos = hrp.Position
        local standPos = enemyPos + Vector3.new(0, AutoFarm.height, 0)
        local dist = (standPos - currentPos).Magnitude
        local newPos
        if dist > 0.3 then
            newPos = currentPos:Lerp(standPos, math.min(1, dt * 14))
        else newPos = standPos end
        hrp.CFrame = CFrame.lookAt(newPos, enemyPos)
        hrp.AssemblyLinearVelocity = Vector3.zero
        hrp.AssemblyAngularVelocity = Vector3.zero
    end
end
local function autoFarmStep(dt)
    if not AutoFarm.enabled then return end
    if not isAlive() then return end
    if not AutoFarm.selectedType then AutoFarm.status = "Chưa chọn quái"; return end
    local hrp = getHRP(); if not hrp then return end
    AutoFarm.findTimer += dt
    if not AutoFarm.findCache or AutoFarm.findTimer > CONFIG.RetargetInterval then
        AutoFarm.findCache = findNearestEnemy(AutoFarm.selectedType)
        AutoFarm.findTimer = 0
    end
    local found = AutoFarm.findCache
    if not found or not isEnemyAlive(found.model) then
        AutoFarm.target = nil; AutoFarm.findCache = nil
        AutoFarm.settleStart = nil; AutoFarm.targetChanged = nil
        AutoFarm.status = "Chờ quái"; return
    end
    AutoFarm.target = found.model
    local enemyPos = found.root.Position
    autoFarmMove(dt, hrp, enemyPos)
    if AutoFarm.targetChanged ~= found.model then
        AutoFarm.targetChanged = found.model
        AutoFarm.settleStart   = os.clock()
    end
    local settleElapsed = os.clock() - (AutoFarm.settleStart or 0)
    local settled = settleElapsed >= AttackState.settleTime
    local realDist = (hrp.Position - enemyPos).Magnitude
    if settled then
        if attackTarget(found.model) then
            AutoFarm.status = string.format("Đánh %s", found.model.Name)
        else
            AutoFarm.status = string.format("Chờ (%.1f)", realDist)
        end
    else
        AutoFarm.status = string.format("Ổn định %.1fs", settleElapsed)
    end
end
function AutoFarm:start()
    if self.enabled then return end
    self.enabled = true
    self.findTimer = 0; self.findCache = nil
    self.settleStart = nil; self.targetChanged = nil
    if not self.noclipHeld then NoclipManager:acquire(); self.noclipHeld = true end
    autoFarmSetup()
    self.conn = RunService.Heartbeat:Connect(autoFarmStep)
    self._respawnConns = self._respawnConns or {}
    table.insert(self._respawnConns, LocalPlayer.CharacterAdded:Connect(function()
        task.wait(0.3)
        if self.enabled then
            autoFarmSetup(); self.settleStart = nil; self.targetChanged = nil
        end
    end))
end
function AutoFarm:stop()
    if not self.enabled then return end
    self.enabled = false
    if self.conn then self.conn:Disconnect(); self.conn = nil end
    if self._respawnConns then
        for _, c in ipairs(self._respawnConns) do c:Disconnect() end
        self._respawnConns = nil
    end
    self.settleStart = nil; self.targetChanged = nil
    autoFarmRestore()
    self.target = nil; self.findCache = nil; self.status = "Tắt"
    if self.noclipHeld then NoclipManager:release(); self.noclipHeld = false end
end
function AutoFarm:setHeight(v)
    self.height = clamp(tonumber(v) or self.height, CONFIG.FarmHeight.Min, CONFIG.FarmHeight.Max)
end
function AutoFarm:setDistance(v)
    self.distance = clamp(tonumber(v) or self.distance, CONFIG.FarmDistance.Min, CONFIG.FarmDistance.Max)
end
function AutoFarm:restartMover()
    if not self.enabled then return end
    autoFarmRestore(); autoFarmSetup()
    self.settleStart = nil; self.targetChanged = nil
end

-- ============================================================
-- AUTO LOOT — Sweep bounds cố định
-- ============================================================
local AutoLoot = {
    enabled=false, target=nil, conn=nil,
    noclipHeld=false, status="Tắt",
    findCache=nil, findTimer=0, savedState=nil,
    failCount = 0, lastAttempt = 0,
    arrivedAt = nil, lastTarget = nil,
    sweepQueue = nil, sweepIdx = 0, sweepWaitUntil = 0,
    lastChestFoundAt = 0,
    SWEEP_BOUNDS = 5000,
    SWEEP_CELL = 500,
    SWEEP_PAUSE = 0.45,
    SWEEP_Y = 120,
    SWEEP_COOLDOWN = 1.5,
    SWEEP_MAX_WP = 600,
}
local function buildSweepQueue()
    local hrp = getHRP()
    local px, pz = 0, 0
    if hrp then px, pz = hrp.Position.X, hrp.Position.Z end
    local B = AutoLoot.SWEEP_BOUNDS
    local minX, maxX = px - B, px + B
    local minZ, maxZ = pz - B, pz + B
    local queue = {}
    local cell = AutoLoot.SWEEP_CELL
    local y = AutoLoot.SWEEP_Y
    for x = minX, maxX, cell do
        for z = minZ, maxZ, cell do
            table.insert(queue, Vector3.new(x, y, z))
        end
    end
    table.sort(queue, function(a, b)
        local da = (a.X - px)^2 + (a.Z - pz)^2
        local db = (b.X - px)^2 + (b.Z - pz)^2
        return da < db
    end)
    if #queue > AutoLoot.SWEEP_MAX_WP then
        local trimmed = {}
        for i = 1, AutoLoot.SWEEP_MAX_WP do trimmed[i] = queue[i] end
        queue = trimmed
    end
    print(string.format("[Sweep] Bounds %d studs, cell %d → %d waypoint",
        B*2, cell, #queue))
    return queue
end
local function findAllLoot()
    local list = {}
    for inst in pairs(ItemFinder.Discovered) do
        if inst.Parent
           and not ItemFinder:isBlacklisted(inst)
           and nameMatchesLootFilter(inst.Name) then
            table.insert(list, inst)
        end
    end
    return list
end
local function findNearestLoot()
    local hrp = getHRP(); if not hrp then return nil end
    local best, bestDist = nil, math.huge
    for _, inst in ipairs(findAllLoot()) do
        local pos = ItemFinder:getPosition(inst)
        if pos then
            local d = (pos - hrp.Position).Magnitude
            if d < bestDist then
                bestDist = d; best = { inst = inst, pos = pos }
            end
        end
    end
    return best
end
local function autoLootSetup()
    local hum = getHumanoid(); local hrp = getHRP()
    if not hum or not hrp then return end
    AutoLoot.savedState = {
        anchored=hrp.Anchored, platformStand=hum.PlatformStand,
        autoRotate=hum.AutoRotate, walkSpeed=hum.WalkSpeed,
        jumpPower=hum.JumpPower, jumpHeight=hum.JumpHeight,
        useJumpPower=hum.UseJumpPower,
    }
    hrp.Anchored = false
    hum.PlatformStand = true
    hum.AutoRotate = false
    hum.WalkSpeed = 0
    hum.JumpPower = 0
    hum.JumpHeight = 0
end
local function autoLootRestore()
    local s = AutoLoot.savedState
    if not s then return end
    local hum = getHumanoid(); local hrp = getHRP()
    if hrp then hrp.Anchored = s.anchored end
    if hum then
        hum.PlatformStand = s.platformStand
        hum.AutoRotate    = s.autoRotate
        hum.WalkSpeed     = s.walkSpeed
        hum.JumpPower     = s.jumpPower or hum.JumpPower
        hum.JumpHeight    = s.jumpHeight or hum.JumpHeight
        hum.UseJumpPower  = s.useJumpPower
    end
    AutoLoot.savedState = nil
end
local function moveToLoot(hrp, itemPos, dt)
    local currentPos = hrp.Position
    local dist = (itemPos - currentPos).Magnitude
    local dirXZ = Vector3.new(currentPos.X - itemPos.X, 0, currentPos.Z - itemPos.Z)
    if dirXZ.Magnitude < 0.01 then dirXZ = Vector3.new(0, 0, -1) end
    local standPos = itemPos + dirXZ.Unit * CONFIG.StopDistanceLoot
    if dist > CONFIG.TeleportThreshold then
        hrp.CFrame = CFrame.lookAt(standPos, itemPos)
        hrp.AssemblyLinearVelocity = Vector3.zero
        hrp.AssemblyAngularVelocity = Vector3.zero
    else
        local alpha = math.min(1, dt * 10)
        local newPos = currentPos:Lerp(standPos, alpha)
        hrp.CFrame = CFrame.lookAt(newPos, itemPos)
        hrp.AssemblyLinearVelocity = Vector3.zero
    end
    return dist
end
local function doSweep(hrp)
    local now = os.clock()
    if not AutoLoot.sweepQueue or #AutoLoot.sweepQueue == 0 then
        AutoLoot.sweepQueue = buildSweepQueue()
        AutoLoot.sweepIdx = 1
        AutoLoot.sweepWaitUntil = 0
        if #AutoLoot.sweepQueue == 0 then
            AutoLoot.status = "Sweep queue rỗng"
            return
        end
    end
    if AutoLoot.sweepIdx > #AutoLoot.sweepQueue then
        AutoLoot.sweepIdx = 1
    end
    if now < AutoLoot.sweepWaitUntil then
        AutoLoot.status = string.format("Chờ load %d/%d",
            AutoLoot.sweepIdx, #AutoLoot.sweepQueue)
        return
    end
    local wp = AutoLoot.sweepQueue[AutoLoot.sweepIdx]
    hrp.CFrame = CFrame.new(wp)
    hrp.AssemblyLinearVelocity = Vector3.zero
    hrp.AssemblyAngularVelocity = Vector3.zero
    AutoLoot.sweepIdx += 1
    AutoLoot.sweepWaitUntil = now + AutoLoot.SWEEP_PAUSE
    -- Item mới load vào được ItemFinder bắt qua DescendantAdded,
    -- không cần quét lại toàn workspace ở mỗi waypoint
    AutoLoot.findCache = nil
    AutoLoot.status = string.format("Quét map %d/%d",
        AutoLoot.sweepIdx - 1, #AutoLoot.sweepQueue)
end
local function autoLootStep(dt)
    if not AutoLoot.enabled then return end
    if not isAlive() then return end
    local hrp = getHRP(); if not hrp then return end
    AutoLoot.findTimer += dt
    -- Không dò ProximityPrompt đệ quy mỗi frame: retarget định kỳ là đủ
    local needRetarget = (not AutoLoot.findCache)
        or (not AutoLoot.findCache.inst.Parent)
        or AutoLoot.findTimer > CONFIG.RetargetInterval
    if needRetarget then
        AutoLoot.findCache = findNearestLoot()
        AutoLoot.findTimer = 0
    end
    local found = AutoLoot.findCache
    if not found or not found.inst.Parent then
        AutoLoot.target = nil; AutoLoot.findCache = nil
        AutoLoot.failCount = 0
        AutoLoot.arrivedAt = nil
        local now = os.clock()
        if now - AutoLoot.lastChestFoundAt > AutoLoot.SWEEP_COOLDOWN then
            doSweep(hrp)
        else
            AutoLoot.status = "Chờ rương..."
        end
        return
    end
    AutoLoot.lastChestFoundAt = os.clock()
    if AutoLoot.lastTarget ~= found.inst then
        AutoLoot.lastTarget = found.inst
        AutoLoot.target = found.inst
        AutoLoot.failCount = 0
        AutoLoot.lastAttempt = 0
        AutoLoot.arrivedAt = nil
    end
    local itemPos = ItemFinder:getPosition(found.inst) or found.pos
    local dist = moveToLoot(hrp, itemPos, dt)
    if dist <= CONFIG.StopDistanceLoot + 1.5 then
        if not AutoLoot.arrivedAt then
            AutoLoot.arrivedAt = os.clock()
        end
        if os.clock() - AutoLoot.arrivedAt > 0.15 then
            local now = os.clock()
            if now - AutoLoot.lastAttempt > 0.4 then
                AutoLoot.lastAttempt = now
                ItemFinder:collect(found.inst)
                AutoLoot.failCount += 1
                if AutoLoot.failCount >= 5 then
                    ItemFinder:addBlacklist(found.inst, 8)
                    AutoLoot.findCache = nil
                    AutoLoot.target = nil
                    AutoLoot.lastTarget = nil
                    AutoLoot.failCount = 0
                    AutoLoot.arrivedAt = nil
                    AutoLoot.status = "Skip " .. found.inst.Name
                    return
                end
            end
            AutoLoot.status = string.format("Nhặt %s (lần %d)",
                found.inst.Name, AutoLoot.failCount)
        else
            AutoLoot.status = "Chuẩn bị..."
        end
    else
        AutoLoot.arrivedAt = nil
        AutoLoot.status = string.format("→ %s (%.0f)", found.inst.Name, dist)
    end
end
function AutoLoot:start()
    if self.enabled then return end
    self.enabled = true
    self.findTimer = 0; self.findCache = nil
    self.failCount = 0; self.lastAttempt = 0
    self.arrivedAt = nil; self.lastTarget = nil
    self.sweepQueue = nil; self.sweepIdx = 0; self.sweepWaitUntil = 0
    if not ItemFinder.enabled then ItemFinder:start() end
    self.lastChestFoundAt = os.clock()
    if not self.noclipHeld then NoclipManager:acquire(); self.noclipHeld = true end
    autoLootSetup()
    self.conn = RunService.Heartbeat:Connect(autoLootStep)
    self._respawnConns = self._respawnConns or {}
    table.insert(self._respawnConns, LocalPlayer.CharacterAdded:Connect(function()
        task.wait(0.3)
        if self.enabled then autoLootSetup() end
    end))
end
function AutoLoot:stop()
    if not self.enabled then return end
    self.enabled = false
    if self.conn then self.conn:Disconnect(); self.conn = nil end
    if self._respawnConns then
        for _, c in ipairs(self._respawnConns) do c:Disconnect() end
        self._respawnConns = nil
    end
    autoLootRestore()
    self.target=nil; self.findCache=nil; self.status="Tắt"
    self.failCount = 0; self.lastAttempt = 0
    self.arrivedAt = nil; self.lastTarget = nil
    self.sweepQueue = nil; self.sweepIdx = 0; self.sweepWaitUntil = 0
    if self.noclipHeld then NoclipManager:release(); self.noclipHeld = false end
    if not ItemFinder.espEnabled then ItemFinder:stop() end
end

-- ============================================================
-- PLAYER ESP
-- ============================================================
local ESP = { enabled=false, entries={}, playerConns={} }
local function clearEspEntry(plr)
    local e = ESP.entries[plr]; if not e then return end
    if e.highlight then e.highlight:Destroy() end
    if e.billboard then e.billboard:Destroy() end
    for _, c in ipairs(e.conns) do c:Disconnect() end
    ESP.entries[plr] = nil
end
local function refreshEspFor(plr)
    if plr == LocalPlayer then return end
    clearEspEntry(plr)
    if not ESP.enabled then return end
    if CONFIG.ESP.SameTeamOnly and plr.Team ~= nil and plr.Team == LocalPlayer.Team then return end
    local char = plr.Character; if not char then return end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then return end
    local hl = Instance.new("Highlight")
    hl.Name = "UtilityESP"
    hl.FillColor = CONFIG.ESP.Color; hl.OutlineColor = CONFIG.ESP.Color
    hl.FillTransparency = 0.7; hl.OutlineTransparency = 0
    hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    hl.Adornee = char; hl.Parent = char
    local head = char:FindFirstChild("Head") or char:FindFirstChildWhichIsA("BasePart")
    if not head then hl:Destroy() return end
    local bb = Instance.new("BillboardGui")
    bb.Name="UtilityESP"; bb.Size=UDim2.new(0,140,0,42)
    bb.StudsOffset=Vector3.new(0,2.5,0); bb.AlwaysOnTop=true
    bb.Adornee=head; bb.Parent=head
    local bg = Instance.new("Frame")
    bg.BackgroundColor3=Color3.fromRGB(0,0,0); bg.BackgroundTransparency=0.4
    bg.Size=UDim2.new(1,0,1,0); bg.BorderSizePixel=0; bg.Parent=bb
    local bgc = Instance.new("UICorner"); bgc.CornerRadius=UDim.new(0,6); bgc.Parent=bg
    local nameL = Instance.new("TextLabel")
    nameL.BackgroundTransparency=1
    nameL.Size=UDim2.new(1,-8,0,16); nameL.Position=UDim2.new(0,4,0,2)
    nameL.Font=Enum.Font.GothamBold; nameL.TextSize=12
    nameL.TextColor3=Color3.new(1,1,1)
    nameL.TextXAlignment=Enum.TextXAlignment.Left
    nameL.Text = CONFIG.ESP.ShowName and plr.Name or ""
    nameL.Visible = CONFIG.ESP.ShowName; nameL.Parent=bg
    local distL = Instance.new("TextLabel")
    distL.BackgroundTransparency=1
    distL.Size=UDim2.new(0,50,0,16); distL.Position=UDim2.new(1,-54,0,2)
    distL.Font=Enum.Font.Gotham; distL.TextSize=11
    distL.TextColor3=Color3.fromRGB(220,220,220)
    distL.TextXAlignment=Enum.TextXAlignment.Right
    distL.Text="0"; distL.Visible=CONFIG.ESP.ShowDistance; distL.Parent=bg
    local hpB = Instance.new("Frame")
    hpB.BackgroundColor3=Color3.fromRGB(30,30,30); hpB.BorderSizePixel=0
    hpB.Size=UDim2.new(1,-8,0,6); hpB.Position=UDim2.new(0,4,1,-10)
    hpB.Visible=CONFIG.ESP.ShowHealth; hpB.Parent=bg
    local hbc=Instance.new("UICorner"); hbc.CornerRadius=UDim.new(0,3); hbc.Parent=hpB
    local hpF = Instance.new("Frame")
    hpF.BackgroundColor3=Color3.fromRGB(80,200,90); hpF.BorderSizePixel=0
    hpF.Size=UDim2.new(1,0,1,0); hpF.Parent=hpB
    local hfc=Instance.new("UICorner"); hfc.CornerRadius=UDim.new(0,3); hfc.Parent=hpF
    local conns = {}
    table.insert(conns, hum.HealthChanged:Connect(function(h)
        local mx = hum.MaxHealth
        if mx > 0 then
            hpF.Size = UDim2.new(math.clamp(h/mx,0,1),0,1,0)
            hpF.BackgroundColor3 = Color3.fromRGB(
                math.floor(255*(1-h/mx)), math.floor(255*(h/mx)), 80)
        end
    end))
    if hum.MaxHealth > 0 then
        hpF.Size = UDim2.new(math.clamp(hum.Health/hum.MaxHealth,0,1),0,1,0)
    end
    ESP.entries[plr] = { highlight=hl, billboard=bb, distLabel=distL, conns=conns }
end
local function espDistanceLoop()
    if not ESP.enabled then return end
    local myHrp = getHRP(); if not myHrp then return end
    for plr, e in pairs(ESP.entries) do
        if e.distLabel and plr.Character then
            local root = plr.Character:FindFirstChild("HumanoidRootPart")
            if root then
                e.distLabel.Text = string.format("%d",
                    math.floor((root.Position - myHrp.Position).Magnitude))
            end
        end
    end
end
-- Gắn hồi sinh cho MỌI người chơi (kể cả người có sẵn lúc bật ESP)
function ESP:_hookPlayer(plr)
    if plr == LocalPlayer then return end
    table.insert(self.playerConns, plr.CharacterAdded:Connect(function(char)
        char:WaitForChild("Humanoid", 5)
        if self.enabled then refreshEspFor(plr) end
    end))
    table.insert(self.playerConns, plr.CharacterRemoving:Connect(function()
        clearEspEntry(plr)
    end))
    refreshEspFor(plr)
end
function ESP:start()
    if self.enabled then return end
    self.enabled = true
    for _, plr in ipairs(Players:GetPlayers()) do self:_hookPlayer(plr) end
    table.insert(self.playerConns, Players.PlayerAdded:Connect(function(plr)
        self:_hookPlayer(plr)
    end))
    table.insert(self.playerConns, Players.PlayerRemoving:Connect(clearEspEntry))
    table.insert(self.playerConns, LocalPlayer.CharacterAdded:Connect(function()
        task.wait(0.2)
        if self.enabled then
            for _, plr in ipairs(Players:GetPlayers()) do refreshEspFor(plr) end
        end
    end))
end
function ESP:stop()
    if not self.enabled then return end
    self.enabled = false
    for _, c in ipairs(self.playerConns) do c:Disconnect() end
    self.playerConns = {}
    for plr in pairs(self.entries) do clearEspEntry(plr) end
    self.entries = {}
end

-- ============================================================
-- AIMBOT — khoá camera vào mục tiêu gần tâm màn hình nhất trong FOV
-- ============================================================
local AimBot = {
    enabled = false,
    trigger = "Giữ chuột phải",   -- "Giữ chuột phải" | "Luôn bật"
    targetMode = "Người chơi",    -- "Người chơi" | "Quái" | "Tất cả"
    aimPart = "Đầu",              -- "Đầu" | "Thân"
    fov = CONFIG.Aim.Fov.Default,
    smooth = CONFIG.Aim.Smooth,
    teamCheck = true, wallCheck = true, showFov = true,
    target = nil, fovCircle = nil,
    _cand = nil, _candAt = 0,
}
-- Thiết bị chỉ có cảm ứng không có chuột phải -> mặc định luôn bật
if UserInputService.TouchEnabled and not UserInputService.MouseEnabled then
    AimBot.trigger = "Luôn bật"
end
local AIM_BIND = "UtilityAimBot"
local AIM_PARTS = {
    ["Đầu"]  = { "Head", "HumanoidRootPart" },
    ["Thân"] = { "UpperTorso", "Torso", "HumanoidRootPart" },
}
local aimRayParams = RaycastParams.new()
aimRayParams.FilterType = Enum.RaycastFilterType.Exclude
aimRayParams.IgnoreWater = true

local function aimPartOf(model)
    for _, n in ipairs(AIM_PARTS[AimBot.aimPart]) do
        local p = model:FindFirstChild(n)
        if p and p:IsA("BasePart") then return p end
    end
    return model.PrimaryPart
end
-- Danh sách model mục tiêu, cache ngắn hạn để không dựng lại mỗi frame
function AimBot:_candidates()
    local now = os.clock()
    if self._cand and now - self._candAt < CONFIG.Aim.CandidateRefresh then
        return self._cand
    end
    local list = {}
    if self.targetMode ~= "Quái" then
        for _, plr in ipairs(Players:GetPlayers()) do
            local sameTeam = plr.Team ~= nil and plr.Team == LocalPlayer.Team
            if plr ~= LocalPlayer and plr.Character and not (self.teamCheck and sameTeam) then
                table.insert(list, plr.Character)
            end
        end
    end
    if self.targetMode ~= "Người chơi" then
        for _, m in ipairs(getAllEnemies()) do table.insert(list, m) end
    end
    self._cand, self._candAt = list, now
    return list
end
local function canSee(cam, part, model)
    if not AimBot.wallCheck then return true end
    local ignore = { model }
    local myChar = getCharacter()
    if myChar then table.insert(ignore, myChar) end
    aimRayParams.FilterDescendantsInstances = ignore
    local origin = cam.CFrame.Position
    return workspace:Raycast(origin, part.Position - origin, aimRayParams) == nil
end
-- Trả về (part, khoảng cách tới tâm) nếu model ngắm được trong bán kính limit
local function scoreTarget(cam, center, model, limit)
    if not model.Parent then return nil end
    local hum = model:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then return nil end
    local part = aimPartOf(model)
    if not part then return nil end
    local camPos = cam.CFrame.Position
    if (part.Position - camPos).Magnitude > CONFIG.Aim.MaxDistance then return nil end
    local sp, onScreen = cam:WorldToViewportPoint(part.Position)
    if not onScreen then return nil end
    local d = (Vector2.new(sp.X, sp.Y) - center).Magnitude
    if d > limit or not canSee(cam, part, model) then return nil end
    return part, d
end
local function findAimTarget(cam, center)
    local bestModel, bestPart, bestDist = nil, nil, AimBot.fov
    for _, model in ipairs(AimBot:_candidates()) do
        local part, d = scoreTarget(cam, center, model, bestDist)
        if part then bestModel, bestPart, bestDist = model, part, d end
    end
    return bestModel, bestPart
end
local function aimStep(dt)
    local cam = workspace.CurrentCamera
    local holding = AimBot.trigger == "Luôn bật"
        or UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
    if not cam or not holding or not isAlive() then AimBot.target = nil; return end
    local center = cam.ViewportSize / 2
    local model, part = AimBot.target, nil
    -- Giữ mục tiêu cũ trong vùng rộng hơn 25% để không nhảy qua lại
    if model then part = scoreTarget(cam, center, model, AimBot.fov * 1.25) end
    if not part then model, part = findAimTarget(cam, center) end
    AimBot.target = part and model or nil
    if not part then return end
    local camCF = cam.CFrame
    local alpha = 1 - AimBot.smooth ^ (dt * 60) -- mượt đều ở mọi FPS
    cam.CFrame = camCF:Lerp(CFrame.lookAt(camCF.Position, part.Position), alpha)
end
function AimBot:refreshCircle()
    local c = self.fovCircle
    if not c then return end
    c.Size = UDim2.fromOffset(self.fov * 2, self.fov * 2)
    c.Visible = self.enabled and self.showFov
end
function AimBot:set(key, value)
    self[key] = value
    self.target = nil; self._cand = nil
    self:refreshCircle()
end
function AimBot:start()
    if self.enabled then return end
    self.enabled = true
    -- Chạy ngay sau camera mặc định để ghi đè hướng nhìn
    RunService:BindToRenderStep(AIM_BIND, Enum.RenderPriority.Camera.Value + 1, aimStep)
    self:refreshCircle()
end
function AimBot:stop()
    if not self.enabled then return end
    self.enabled = false
    RunService:UnbindFromRenderStep(AIM_BIND)
    self.target = nil; self._cand = nil
    self:refreshCircle()
end

-- ============================================================
-- UI COMPONENTS
-- ============================================================
local GlobalConns = {}
local function track(conn) table.insert(GlobalConns, conn); return conn end

local layoutCounter = 0
local function nextOrder() layoutCounter += 1; return layoutCounter end

local function isPress(input)
    local t = input.UserInputType
    return t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch
end

-- 1 bộ kéo-thả dùng chung cho cửa sổ, nút U và mọi slider
-- (thay vì mỗi thành phần tự gắn InputChanged/InputEnded toàn cục)
local Drag = { input = nil, move = nil, finish = nil }
local function beginDrag(input, onMove, onEnd)
    Drag.input, Drag.move, Drag.finish = input, onMove, onEnd
end
local function isDragInput(input, dragInput, mouseType)
    return input == dragInput or (input.UserInputType == mouseType
        and dragInput.UserInputType == Enum.UserInputType.MouseButton1)
end
track(UserInputService.InputChanged:Connect(function(input)
    if Drag.input and isDragInput(input, Drag.input, Enum.UserInputType.MouseMovement) then
        Drag.move(input.Position)
    end
end))
track(UserInputService.InputEnded:Connect(function(input)
    if Drag.input and isDragInput(input, Drag.input, Enum.UserInputType.MouseButton1) then
        local finish = Drag.finish
        Drag.input, Drag.move, Drag.finish = nil, nil, nil
        if finish then finish() end
    end
end))

local function label(parent, props)
    props.BackgroundTransparency = 1
    props.Font = props.Font or Enum.Font.GothamMedium
    props.TextSize = props.TextSize or 12
    props.TextColor3 = props.TextColor3 or THEME.Text
    props.TextXAlignment = props.TextXAlignment or Enum.TextXAlignment.Left
    props.Parent = parent
    return new("TextLabel", props)
end
local function hoverable(btn, base, hover)
    btn.MouseButton1Down:Connect(function()
        tween(btn, { BackgroundColor3 = hover:Lerp(THEME.Accent, 0.18) })
    end)
    btn.MouseButton1Up:Connect(function()
        tween(btn, { BackgroundColor3 = UserInputService.TouchEnabled and base or hover })
    end)
    btn.MouseEnter:Connect(function() tween(btn, { BackgroundColor3 = hover }) end)
    btn.MouseLeave:Connect(function() tween(btn, { BackgroundColor3 = base }) end)
end
local function rowCard(parent, height, class)
    local row = new(class or "TextButton", {
        BackgroundColor3 = THEME.Card, Size = UDim2.new(1, 0, 0, height),
        LayoutOrder = nextOrder(), Parent = parent,
    })
    if row:IsA("TextButton") then row.AutoButtonColor = false; row.Text = "" end
    corner(row, 9)
    stroke(row, THEME.Stroke, 1, 0.65)
    return row
end
local function safeCall(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then
        warn("[Pta Hub]", err)
        notify("Lỗi: " .. tostring(err), true)
    end
end

local UI = {}
local searchEntries = {}
local function indexControl(page, control, title)
    table.insert(searchEntries, { page = page, control = control, title = title })
end
function UI.section(page, title)
    label(page, {
        Text = title, Font = Enum.Font.GothamBold, TextSize = 13,
        TextColor3 = THEME.Text, Size = UDim2.new(1, 0, 0, 21),
        TextYAlignment = Enum.TextYAlignment.Bottom, LayoutOrder = nextOrder(),
    })
end
function UI.toggle(page, text, default, callback)
    local row = rowCard(page, 38)
    indexControl(page, row, text)
    hoverable(row, THEME.Card, THEME.CardHover)
    label(row, { Text = text, Size = UDim2.new(1, -64, 1, 0), Position = UDim2.fromOffset(12, 0) })
    local sw = new("Frame", {
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0),
        Size = UDim2.fromOffset(36, 18), BackgroundColor3 = THEME.Off, Parent = row,
    })
    corner(sw, 9)
    local knob = new("Frame", {
        AnchorPoint = Vector2.new(0, 0.5), Size = UDim2.fromOffset(14, 14),
        BackgroundColor3 = Color3.new(1, 1, 1), Parent = sw,
    })
    corner(knob, 7)
    local state = default
    local function render(animate)
        local swColor = state and THEME.Accent or THEME.Off
        local knobPos = state and UDim2.new(1, -16, 0.5, 0) or UDim2.new(0, 2, 0.5, 0)
        if animate then
            tween(sw, { BackgroundColor3 = swColor })
            tween(knob, { Position = knobPos })
        else
            sw.BackgroundColor3 = swColor; knob.Position = knobPos
        end
    end
    render(false)
    row.MouseButton1Click:Connect(function()
        state = not state
        render(true)
        safeCall(callback, state)
    end)
    return { set = function(v) state = v; render(true) end }
end
function UI.slider(page, text, min, max, default, callback, isFloat)
    local row = rowCard(page, 54, "Frame")
    indexControl(page, row, text)
    label(row, { Text = text, Size = UDim2.new(1, -80, 0, 28), Position = UDim2.fromOffset(12, 2) })
    local box = new("TextBox", {
        AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 6),
        Size = UDim2.fromOffset(54, 20), BackgroundColor3 = THEME.Bg,
        Font = Enum.Font.GothamMedium, TextSize = 11, TextColor3 = THEME.Text,
        ClearTextOnFocus = false, Text = "", Parent = row,
    })
    corner(box, 4)
    local bar = new("Frame", {
        Position = UDim2.new(0, 12, 0, 36), Size = UDim2.new(1, -24, 0, 5),
        BackgroundColor3 = THEME.Off, Parent = row,
    })
    corner(bar, 3)
    local fill = new("Frame", { BackgroundColor3 = THEME.Accent, Size = UDim2.fromScale(0, 1), Parent = bar })
    corner(fill, 3)
    local knob = new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(12, 12),
        BackgroundColor3 = Color3.new(1, 1, 1), Parent = bar,
    })
    corner(knob, 6)
    -- Vùng bấm cao hơn thanh trượt cho dễ chạm trên mobile
    local hit = new("Frame", {
        BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 28),
        Size = UDim2.new(1, 0, 1, -28), Parent = row,
    })
    local value
    local function setValue(v, fire)
        v = clamp(tonumber(v) or value or default, min, max)
        if not isFloat then v = math.floor(v + 0.5) end
        local changed = v ~= value
        value = v
        local a = (v - min) / (max - min)
        fill.Size = UDim2.fromScale(a, 1)
        knob.Position = UDim2.fromScale(a, 0.5)
        box.Text = isFloat and string.format("%.2f", v) or tostring(v)
        if fire and changed then safeCall(callback, v) end
    end
    setValue(default, false)
    local function fromX(x)
        setValue(min + (x - bar.AbsolutePosition.X) / bar.AbsoluteSize.X * (max - min), true)
    end
    hit.InputBegan:Connect(function(input)
        if not isPress(input) then return end
        page.ScrollingEnabled = false -- không cuộn trang khi đang kéo
        beginDrag(input, function(pos) fromX(pos.X) end,
            function() page.ScrollingEnabled = true end)
        fromX(input.Position.X)
    end)
    box.FocusLost:Connect(function() setValue(box.Text, true) end)
end
-- Dropdown xổ ngay trong trang (tự co giãn, không lệch vị trí khi cuộn/scale)
function UI.dropdown(page, text, getItems, onChange, default, searchable)
    local holder = new("Frame", {
        BackgroundColor3 = THEME.Card, Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nextOrder(), Parent = page,
    })
    indexControl(page, holder, text)
    corner(holder, 9)
    stroke(holder, THEME.Stroke, 1, 0.65)
    new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Parent = holder })
    local head = new("TextButton", {
        AutoButtonColor = false, Text = "", BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 38), LayoutOrder = 1, Parent = holder,
    })
    label(head, { Text = text, Size = UDim2.new(0.5, -12, 1, 0), Position = UDim2.fromOffset(12, 0) })
    local valueLbl = label(head, {
        Text = default or "Chọn...", TextColor3 = THEME.Accent,
        TextXAlignment = Enum.TextXAlignment.Right, TextTruncate = Enum.TextTruncate.AtEnd,
        AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -28, 0, 0),
        Size = UDim2.new(0.5, -28, 1, 0),
    })
    local arrow = label(head, {
        Text = "▼", TextSize = 9, TextColor3 = THEME.SubText,
        TextXAlignment = Enum.TextXAlignment.Center, AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -8, 0, 0), Size = UDim2.new(0, 16, 1, 0),
    })
    local body = new("Frame", {
        BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y, Visible = false, LayoutOrder = 2, Parent = holder,
    })
    padding(body, 0, 8, 8, 8)
    new("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder, Parent = body })
    local search
    if searchable then
        search = new("TextBox", {
            PlaceholderText = "Tìm...", PlaceholderColor3 = THEME.SubText, Text = "",
            ClearTextOnFocus = false, BackgroundColor3 = THEME.Bg, Size = UDim2.new(1, 0, 0, 24),
            Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = THEME.Text,
            LayoutOrder = 0, Parent = body,
        })
        corner(search, 4)
    end
    local emptyLbl = label(body, {
        Text = "(Không có dữ liệu)", TextSize = 11, TextColor3 = THEME.SubText,
        Size = UDim2.new(1, 0, 0, 22), Visible = false, LayoutOrder = 1,
    })
    local current, items = default, {}
    local function setOpen(open)
        body.Visible = open
        arrow.Text = open and "▲" or "▼"
    end
    local function filter()
        local q = search and search.Text:lower() or ""
        for name, b in pairs(items) do
            b.Visible = q == "" or name:lower():find(q, 1, true) ~= nil
        end
    end
    local function rebuild()
        for _, b in pairs(items) do b:Destroy() end
        items = {}
        for i, name in ipairs(getItems()) do
            local b = new("TextButton", {
                AutoButtonColor = false, Text = "   " .. name, Size = UDim2.new(1, 0, 0, 24),
                BackgroundColor3 = name == current and THEME.CardHover or THEME.Bg,
                Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = THEME.Text,
                TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = i + 1, Parent = body,
            })
            corner(b, 4)
            b.MouseButton1Click:Connect(function()
                current = name; valueLbl.Text = name
                setOpen(false)
                safeCall(onChange, name)
            end)
            items[name] = b
        end
        emptyLbl.Visible = next(items) == nil
        filter()
    end
    head.MouseButton1Click:Connect(function()
        local open = not body.Visible
        if open then rebuild() end
        setOpen(open)
    end)
    if search then search:GetPropertyChangedSignal("Text"):Connect(filter) end
end
function UI.button(page, text, callback, color)
    local base = color or THEME.Card
    local b = rowCard(page, 38)
    indexControl(page, b, text)
    b.BackgroundColor3 = color and color:Lerp(THEME.Card, 0.78) or base
    base = b.BackgroundColor3
    if color then stroke(b, color, 1, 0.35) end
    b.Text = text; b.Font = Enum.Font.GothamBold; b.TextSize = 12; b.TextColor3 = color or THEME.Text
    hoverable(b, base, base:Lerp(Color3.new(1, 1, 1), 0.08))
    b.MouseButton1Click:Connect(function() safeCall(callback) end)
end
function UI.status(page)
    local row = rowCard(page, 26, "Frame")
    row.BackgroundColor3 = THEME.Bg
    stroke(row, THEME.Stroke)
    return label(row, {
        Text = "Trạng thái: Tắt", TextSize = 11, Font = Enum.Font.Gotham,
        TextColor3 = THEME.SubText, TextTruncate = Enum.TextTruncate.AtEnd,
        Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -20, 1, 0),
    })
end
function UI.note(page, text)
    label(page, {
        Text = text, TextSize = 13, LineHeight = 1.15, Font = Enum.Font.Gotham, TextColor3 = THEME.SubText,
        TextWrapped = true, AutomaticSize = Enum.AutomaticSize.Y,
        Size = UDim2.new(1, 0, 0, 0), LayoutOrder = nextOrder(),
    })
end

-- ============================================================
-- BUILD UI
-- ============================================================
local WIN = { W = 600, H = 400, Top = 54, Side = 142, Foot = 24 }

local screenGui = new("ScreenGui", {
    Name = CONFIG.GuiName, ResetOnSpawn = false, IgnoreGuiInset = true,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling, Parent = PlayerGui,
})

NotifyContainer = new("Frame", {
    BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0),
    Position = UDim2.new(0.5, 0, 0, 56), Size = UDim2.new(1, 0, 0, 0), Parent = screenGui,
})
new("UIListLayout", {
    Padding = UDim.new(0, 6), HorizontalAlignment = Enum.HorizontalAlignment.Center,
    SortOrder = Enum.SortOrder.LayoutOrder, Parent = NotifyContainer,
})

-- Vòng FOV của AimBot (tâm màn hình)
AimBot.fovCircle = new("Frame", {
    BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5), Visible = false, Parent = screenGui,
})
new("UICorner", { CornerRadius = UDim.new(1, 0), Parent = AimBot.fovCircle })
stroke(AimBot.fovCircle, THEME.Accent, 1.5, 0.25)
AimBot:refreshCircle()

local toggleBtn = new("TextButton", {
    Size = UDim2.fromOffset(40, 40), Position = UDim2.new(1, -52, 0, 60),
    BackgroundColor3 = THEME.Bg, AutoButtonColor = false, Text = "PTA",
    TextColor3 = THEME.Accent, Font = Enum.Font.GothamBlack, TextSize = 15,
    Parent = screenGui,
})
corner(toggleBtn, 12)
hoverable(toggleBtn, THEME.Bg, THEME.CardHover)
stroke(toggleBtn, THEME.Stroke, 1)

local main = new("Frame", {
    Name = "Main", AnchorPoint = Vector2.new(0.5, 0),
    Position = UDim2.new(0.5, 0, 0.5, -WIN.H / 2), Size = UDim2.fromOffset(WIN.W, WIN.H),
    BackgroundColor3 = THEME.Bg, ClipsDescendants = true, Parent = screenGui,
})
corner(main, 15)
stroke(main, THEME.Stroke)
local mainScale = new("UIScale", { Parent = main })

-- Thanh tiêu đề
local topBar = new("Frame", {
    BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, WIN.Top), Parent = main,
})
local logo = new("Frame", {
    Position = UDim2.fromOffset(10, 7), Size = UDim2.fromOffset(38, 38), ClipsDescendants = true,
    BackgroundColor3 = THEME.Accent, Parent = topBar,
})
corner(logo, 11)
new("UIGradient", {
    Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(138, 210, 199)),
    Rotation = 55, Parent = logo,
})
label(logo, {
    Text = "PTA", TextColor3 = THEME.Bg, Font = Enum.Font.GothamBlack, TextSize = 14, Rotation = -7,
    TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1),
})
label(topBar, {
    Text = "Pta Hub", Font = Enum.Font.GothamBold, TextSize = 15,
    Position = UDim2.fromOffset(58, 10), Size = UDim2.new(1, -144, 0, 19),
})
label(topBar, {
    Text = UserInputService.KeyboardEnabled and (CONFIG.ToggleKey.Name .. " · Ẩn/hiện") or "Kéo để di chuyển",
    Font = Enum.Font.Gotham, TextSize = 10, TextColor3 = THEME.SubText,
    TextTruncate = Enum.TextTruncate.AtEnd,
    Position = UDim2.fromOffset(58, 30), Size = UDim2.new(1, -144, 0, 15),
})
local function topButton(text, xOffset, hoverColor)
    local b = new("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, xOffset, 0.5, 0),
        Size = UDim2.fromOffset(34, 34), BackgroundColor3 = THEME.Card,
        AutoButtonColor = false, Text = text, TextColor3 = THEME.Text,
        Font = Enum.Font.GothamBold, TextSize = 14, Parent = topBar,
    })
    corner(b, 9)
    stroke(b, THEME.Stroke, 1, 0.45)
    hoverable(b, THEME.Card, hoverColor)
    return b
end
local closeBtn = topButton("×", -10, THEME.Danger)
local minimizeBtn = topButton("–", -46, THEME.CardHover)
new("Frame", {
    BackgroundColor3 = THEME.Stroke, Position = UDim2.fromOffset(0, WIN.Top),
    Size = UDim2.new(1, 0, 0, 1), Parent = main,
})

-- Thân: sidebar + nội dung + footer
local body = new("Frame", {
    BackgroundTransparency = 1, Position = UDim2.fromOffset(0, WIN.Top + 1),
    Size = UDim2.new(1, 0, 1, -(WIN.Top + 1)), Parent = main,
})
local sidebar = new("Frame", {
    BackgroundColor3 = THEME.Side, Size = UDim2.new(0, WIN.Side, 1, 0), Parent = body,
})
corner(sidebar, 14)
-- che các góc bo không nằm ở góc cửa sổ (chỉ giữ góc dưới-trái)
new("Frame", { BackgroundColor3 = THEME.Side, Size = UDim2.new(1, 0, 0, 10), Parent = sidebar })
new("Frame", {
    BackgroundColor3 = THEME.Side, Position = UDim2.new(1, -10, 0, 0),
    Size = UDim2.new(0, 10, 1, 0), Parent = sidebar,
})
local tabList = new("ScrollingFrame", {
    BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = sidebar,
    CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
    ScrollingDirection = Enum.ScrollingDirection.Y, ScrollBarThickness = 3,
    ScrollBarImageColor3 = THEME.Stroke,
})
padding(tabList, 6, 5, 6, 5)
new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder, Parent = tabList })

local contentArea = new("Frame", {
    BackgroundTransparency = 1, Position = UDim2.fromOffset(WIN.Side, 0),
    Size = UDim2.new(1, -WIN.Side, 1, -WIN.Foot), Parent = body,
})
local footer = new("Frame", {
    BackgroundTransparency = 1, Position = UDim2.new(0, WIN.Side, 1, -WIN.Foot),
    Size = UDim2.new(1, -WIN.Side, 0, WIN.Foot), Parent = body,
})
new("Frame", { BackgroundColor3 = THEME.Stroke, Size = UDim2.new(1, 0, 0, 1), Parent = footer })
local footerText = label(footer, {
    Text = "Sẵn sàng", Font = Enum.Font.Gotham, TextSize = 10, TextColor3 = THEME.SubText,
    TextTruncate = Enum.TextTruncate.AtEnd,
    Position = UDim2.fromOffset(10, 1), Size = UDim2.new(1, -20, 1, -1),
})

-- Tabs
local Tabs = { list = {}, current = nil }
local function selectTab(tab)
    if Tabs.current == tab then
        tab.page.Visible = true
        return
    end
    Tabs.current = tab
    tab.page.Position = UDim2.fromOffset(0, 53)
    tween(tab.page, { Position = UDim2.fromOffset(0, 48) })
    for _, t in ipairs(Tabs.list) do
        local on = t == tab
        t.page.Visible = on
        tween(t.button, { BackgroundColor3 = on and THEME.Card or THEME.Side })
        tween(t.text, { TextColor3 = on and THEME.Accent or THEME.SubText })
        tween(t.bar, { BackgroundTransparency = on and 0 or 1 })
        for _, segment in ipairs(t.icon) do
            tween(segment, { BackgroundColor3 = on and THEME.Accent or THEME.SubText })
        end
    end
end
-- Small vector icons keep navigation readable at the same scale as its labels.
local function tabIcon(parent, index)
    local holder = new("Frame", {
        BackgroundTransparency = 1, Position = UDim2.new(0, 9, 0.5, -8),
        Size = UDim2.fromOffset(16, 16), Parent = parent,
    })
    local segments = {}
    local function line(x1, y1, x2, y2)
        local dx, dy = x2 - x1, y2 - y1
        local segment = new("Frame", {
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromOffset((x1 + x2) / 2, (y1 + y2) / 2),
            Size = UDim2.fromOffset(math.sqrt(dx * dx + dy * dy), 1.7),
            Rotation = math.deg(math.atan2(dy, dx)), BackgroundColor3 = THEME.SubText,
            Parent = holder,
        })
        corner(segment, 1)
        table.insert(segments, segment)
    end
    local shapes = {
        {{3, 8, 13, 8}, {9, 4, 13, 8}, {9, 12, 13, 8}, {3, 4, 3, 12}},
        {{3, 3, 7, 3}, {9, 3, 13, 3}, {3, 13, 7, 13}, {9, 13, 13, 13}, {3, 3, 3, 13}, {13, 3, 13, 13}},
        {{9, 2, 4, 9}, {4, 9, 9, 9}, {9, 9, 7, 14}, {7, 14, 13, 6}, {13, 6, 8, 6}},
        {{3, 5, 13, 5}, {3, 5, 3, 13}, {13, 5, 13, 13}, {3, 13, 13, 13}, {6, 2, 10, 2}},
        {{2, 8, 6, 4}, {6, 4, 10, 4}, {10, 4, 14, 8}, {14, 8, 10, 12}, {10, 12, 6, 12}, {6, 12, 2, 8}, {7, 8, 9, 8}},
        {{3, 4, 13, 4}, {3, 8, 13, 8}, {3, 12, 13, 12}, {6, 2, 6, 6}, {10, 6, 10, 10}, {7, 10, 7, 14}},
    }
    for _, segment in ipairs(shapes[index] or {}) do line(table.unpack(segment)) end
    return segments
end
local function newTab(name)
    local button = new("TextButton", {
        AutoButtonColor = false, Text = "", BackgroundColor3 = THEME.Side,
        Size = UDim2.new(1, 0, 0, 36), LayoutOrder = #Tabs.list + 1, Parent = tabList,
    })
    corner(button, 9)
    local bar = new("Frame", {
        BackgroundColor3 = THEME.Accent, BackgroundTransparency = 1,
        Position = UDim2.new(0, 0, 0.5, -8), Size = UDim2.fromOffset(3, 16), Parent = button,
    })
    corner(bar, 2)
    local text = label(button, {
        Text = name, Font = Enum.Font.GothamMedium, TextColor3 = THEME.SubText,
        Position = UDim2.fromOffset(30, 0), Size = UDim2.new(1, -34, 1, 0),
        TextTruncate = Enum.TextTruncate.AtEnd,
    })
    local page = new("ScrollingFrame", {
        BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 48),
        Size = UDim2.new(1, 0, 1, -48), Visible = false,
        ScrollBarThickness = 3, ScrollBarImageColor3 = THEME.Stroke,
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y, Parent = contentArea,
    })
    padding(page, 6, 10, 8, 10)
    new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder, Parent = page })
    local tab = { name = name, button = button, bar = bar, text = text, page = page, icon = tabIcon(button, #Tabs.list + 1) }
    table.insert(Tabs.list, tab)
    button.MouseButton1Click:Connect(function() selectTab(tab) end)
    return page
end

-- ===== TAB: DI CHUYỂN =====
local pageMove = newTab("Di chuyển")
UI.section(pageMove, "Tốc độ")
UI.toggle(pageMove, "Speed Walk", false, function(on)
    if on then SpeedWalk:start() else SpeedWalk:stop() end
end)
UI.slider(pageMove, "WalkSpeed", CONFIG.WalkSpeed.Min, CONFIG.WalkSpeed.Max,
    CONFIG.WalkSpeed.Default, function(v) SpeedWalk:set(v) end)
UI.section(pageMove, "Nhảy")
UI.toggle(pageMove, "High Jump", false, function(on)
    if on then HighJump:start() else HighJump:stop() end
end)
UI.slider(pageMove, "Jump", CONFIG.Jump.Min, CONFIG.Jump.Max,
    CONFIG.Jump.Default, function(v) HighJump:set(v) end)
UI.section(pageMove, "Khác")
UI.toggle(pageMove, "Noclip", false, function(on)
    if on then NoclipManager:acquire() else NoclipManager:release() end
end)

-- ===== TAB: AIMBOT =====
local pageAim = newTab("AimBot")
UI.section(pageAim, "AimBot")
UI.toggle(pageAim, "Bật AimBot", false, function(on)
    if on then AimBot:start() else AimBot:stop() end
end)
UI.dropdown(pageAim, "Kích hoạt", function() return { "Giữ chuột phải", "Luôn bật" } end,
    function(v) AimBot:set("trigger", v) end, AimBot.trigger)
UI.dropdown(pageAim, "Mục tiêu", function() return { "Người chơi", "Quái", "Tất cả" } end,
    function(v) AimBot:set("targetMode", v) end, AimBot.targetMode)
UI.dropdown(pageAim, "Ngắm vào", function() return { "Đầu", "Thân" } end,
    function(v) AimBot:set("aimPart", v) end, AimBot.aimPart)
local aimStatus = UI.status(pageAim)
UI.section(pageAim, "Tinh chỉnh")
UI.slider(pageAim, "Bán kính FOV", CONFIG.Aim.Fov.Min, CONFIG.Aim.Fov.Max,
    AimBot.fov, function(v) AimBot:set("fov", v) end)
UI.slider(pageAim, "Độ mượt (0 = khoá ngay)", 0, 0.95, AimBot.smooth,
    function(v) AimBot:set("smooth", v) end, true)
UI.toggle(pageAim, "Bỏ qua đồng đội", AimBot.teamCheck, function(on) AimBot:set("teamCheck", on) end)
UI.toggle(pageAim, "Kiểm tra tường", AimBot.wallCheck, function(on) AimBot:set("wallCheck", on) end)
UI.toggle(pageAim, "Hiện vòng FOV", AimBot.showFov, function(on) AimBot:set("showFov", on) end)
UI.note(pageAim, "Mục tiêu 'Quái' dùng chung danh sách quái của Auto Farm "
    .. "(tag " .. CONFIG.EnemyTag .. " hoặc thư mục " .. CONFIG.FallbackEnemyFolder .. ").")

-- ===== TAB: TỰ ĐỘNG =====
local pageAuto = newTab("Tự động")
local farmToggle, lootToggle
UI.section(pageAuto, "Auto Farm")
farmToggle = UI.toggle(pageAuto, "Auto Farm", false, function(on)
    if on then
        if AutoLoot.enabled then AutoLoot:stop(); lootToggle.set(false) end
        AutoFarm:start()
    else AutoFarm:stop() end
end)
UI.dropdown(pageAuto, "Loại quái", getEnemyTypes,
    function(v) AutoFarm.selectedType = v end, nil, true)
UI.dropdown(pageAuto, "Mode bay", function() return { "Align", "Anchored", "Ground" } end,
    function(v)
        CONFIG.MoveMode = v
        if AutoFarm.enabled then AutoFarm:restartMover() end
        notify("Mode: " .. v)
    end, CONFIG.MoveMode)
UI.slider(pageAuto, "Độ cao farm", CONFIG.FarmHeight.Min, CONFIG.FarmHeight.Max,
    CONFIG.FarmHeight.Default, function(v) AutoFarm:setHeight(v) end)
local farmStatus = UI.status(pageAuto)
local pageLoot = newTab("Auto Loot")
UI.section(pageLoot, "Auto Loot")
lootToggle = UI.toggle(pageLoot, "Auto Loot Rương (sweep map)", false, function(on)
    if on then
        if AutoFarm.enabled then AutoFarm:stop(); farmToggle.set(false) end
        AutoLoot:start()
    else AutoLoot:stop() end
end)
UI.slider(pageLoot, "Bán kính sweep (x1000 studs)", 1, 10, AutoLoot.SWEEP_BOUNDS / 1000, function(v)
    AutoLoot.SWEEP_BOUNDS = v * 1000
    AutoLoot.sweepQueue = nil
    AutoLoot.sweepIdx = 0
end)
local lootStatus = UI.status(pageLoot)

-- ===== TAB: HÌNH ẢNH =====
local pageVis = newTab("Hình ảnh")
UI.section(pageVis, "Hiệu năng")
UI.toggle(pageVis, "Fix Lag (siêu mạnh)", false, function(on)
    if on then
        FixLag:start()
        notify("Fix Lag: BẬT — xoá texture, bầu trời, hiệu ứng")
    else
        FixLag:stop()
        notify("Fix Lag: TẮT")
    end
end)
UI.toggle(pageVis, "Full Bright", false, function(on)
    if on then FullBright:start() else FullBright:stop() end
end)
UI.section(pageVis, "ESP")
UI.toggle(pageVis, "ESP Vật phẩm", false, function(on)
    if on then
        if not ItemFinder.enabled then ItemFinder:start() end
        ItemFinder:setESP(true)
    else
        ItemFinder:setESP(false)
        if not AutoLoot.enabled then ItemFinder:stop() end
    end
    notify(on and "ESP item BẬT" or "ESP item TẮT")
end)
UI.toggle(pageVis, "ESP Người chơi", false, function(on)
    if on then ESP:start() else ESP:stop() end
end)
UI.toggle(pageVis, "ESP - chỉ khác đội", CONFIG.ESP.SameTeamOnly, function(on)
    CONFIG.ESP.SameTeamOnly = on
    if ESP.enabled then ESP:stop(); ESP:start() end
end)

-- ===== TAB: CÀI ĐẶT =====
local setMenuVisible -- gán bên dưới
local setMenuMotion, resetMenuPosition
local pageSet = newTab("Cài đặt")
UI.section(pageSet, "Menu")
UI.note(pageSet, "Phím " .. CONFIG.ToggleKey.Name .. " hoặc nút PTA để ẩn/hiện menu. "
    .. "Giữ và kéo nút U để đổi vị trí.")
UI.toggle(pageSet, "Hiệu ứng menu", true, function(on) setMenuMotion(on) end)
UI.button(pageSet, "Đặt lại vị trí menu", function() resetMenuPosition() end)
UI.button(pageSet, "Ẩn menu", function() setMenuVisible(false) end)
UI.button(pageSet, "Gỡ script (tắt mọi tính năng)", function() screenGui:Destroy() end, THEME.Danger)

-- ============================================================
-- UI LOGIC
-- ============================================================
local baseScale, userMoved = 1, false
-- Tự thu nhỏ cửa sổ cho vừa màn hình nhỏ (mobile), căn giữa nếu chưa bị kéo
local minimized = false
local menuWidth = WIN.W
local openingTween
local function cancelOpeningTween()
    if openingTween then
        openingTween:Cancel()
        openingTween = nil
    end
end
local function fitScale()
    local vp = screenGui.AbsoluteSize
    if vp.X <= 0 or vp.Y <= 0 then return end
    menuWidth = math.clamp(vp.X - 20, 380, WIN.W)
    baseScale = math.min(1, math.max(1, vp.X - 20) / menuWidth, math.max(1, vp.Y - 24) / WIN.H)
    main.Size = UDim2.fromOffset(menuWidth, minimized and WIN.Top or WIN.H)
    cancelOpeningTween()
    mainScale.Scale = baseScale
    if not userMoved then
        main.Position = UDim2.new(0.5, 0, 0.5, -WIN.H * baseScale / 2)
    end
end
resetMenuPosition = function()
    userMoved = false
    fitScale()
end
screenGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitScale)
fitScale()

setMenuVisible = function(visible)
    cancelOpeningTween()
    main.Visible = visible
    if visible then
        mainScale.Scale = baseScale
        if UI_MOTION then
            mainScale.Scale = baseScale * 0.965
            openingTween = TweenService:Create(mainScale, TWEEN_FAST, { Scale = baseScale })
            openingTween:Play()
        else
            mainScale.Scale = baseScale
        end
    end
end

topBar.InputBegan:Connect(function(input)
    if not isPress(input) then return end
    local startPos, startInput = main.Position, input.Position
    beginDrag(input, function(pos)
        local d = pos - startInput
        userMoved = true
        main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X,
            startPos.Y.Scale, startPos.Y.Offset + d.Y)
    end)
end)

minimizeBtn.MouseButton1Click:Connect(function()
    minimized = not minimized
    body.Visible = not minimized
    minimizeBtn.Text = minimized and "+" or "–"
    main.Size = UDim2.fromOffset(menuWidth, minimized and WIN.Top or WIN.H)
end)
closeBtn.MouseButton1Click:Connect(function() setMenuVisible(false) end)

-- Nút U: chạm để mở/đóng menu, giữ và kéo để di chuyển tự do
do
    local moved = false
    toggleBtn.InputBegan:Connect(function(input)
        if not isPress(input) then return end
        local startInput, startAbs = input.Position, toggleBtn.AbsolutePosition
        moved = false
        beginDrag(input, function(pos)
            local d = pos - startInput
            if not moved and d.Magnitude < 6 then return end
            moved = true
            local size, screen = toggleBtn.AbsoluteSize, screenGui.AbsoluteSize
            toggleBtn.Position = UDim2.fromOffset(
                clamp(startAbs.X + d.X, 0, screen.X - size.X),
                clamp(startAbs.Y + d.Y, 0, screen.Y - size.Y))
        end)
    end)
    toggleBtn.MouseButton1Click:Connect(function()
        if moved then moved = false; return end
        setMenuVisible(not main.Visible)
    end)
end
track(UserInputService.InputBegan:Connect(function(input, gp)
    if not gp and input.KeyCode == CONFIG.ToggleKey then
        setMenuVisible(not main.Visible)
    end
end))

-- Vòng cập nhật chung: nhãn ESP + trạng thái (chỉ vẽ chữ khi menu đang mở)
local function aimText()
    if not AimBot.enabled then return "Tắt" end
    return AimBot.target and ("Khoá " .. AimBot.target.Name) or "Đang chờ mục tiêu"
end
local function featureText(feature)
    return feature.enabled and feature.status or "Tắt"
end
task.spawn(function()
    while screenGui.Parent do
        ItemFinder:updateDistanceLabels()
        espDistanceLoop()
        if main.Visible then
            farmStatus.Text = "Trạng thái: " .. featureText(AutoFarm)
            lootStatus.Text = "Trạng thái: " .. featureText(AutoLoot)
            aimStatus.Text = "Trạng thái: " .. aimText()
            local active = {}
            if AutoFarm.enabled then table.insert(active, "Farm: " .. AutoFarm.status) end
            if AutoLoot.enabled then table.insert(active, "Loot: " .. AutoLoot.status) end
            if AimBot.enabled then table.insert(active, "Aim: " .. aimText()) end
            footerText.Text = #active > 0 and table.concat(active, "  •  ") or "Sẵn sàng"
        end
        task.wait(CONFIG.RefreshInterval)
    end
end)

local function safeStop(fn)
    local ok, err = pcall(fn)
    if not ok then warn("[Pta Hub] cleanup:", err) end
end
screenGui.Destroying:Connect(function()
    for _, c in ipairs(GlobalConns) do c:Disconnect() end
    safeStop(function() AimBot:stop() end)
    safeStop(function() SpeedWalk:stop() end)
    safeStop(function() HighJump:stop() end)
    safeStop(function() AutoFarm:stop() end)
    safeStop(function() AutoLoot:stop() end)
    safeStop(function() ESP:stop() end)
    safeStop(function() FixLag:stop() end)
    safeStop(function() FullBright:stop() end)
    safeStop(function() ItemFinder:stop() end)
    safeStop(function() NoclipManager._refCount = 0; NoclipManager:_stop() end)
end)

-- The compact logo is optional when EditableImage is unavailable.
local function applyBadgeArt()
    local image
    local ok = pcall(function()
        local rgb = table.concat({
    "b2c5d2afc2ceafc3ce8ea6b23f5d696885939dbfd5c8e4f5cdd8df1f646601727004797402938a05ccbca0fcf995fffc5fe6e0204446001217032027092931153b45285764467c8e689eb37fb4c990c3d79fcfe2b4dff1c2e7f6dcf7fee7fafde6f9fdd5f4fdc2e7f5aad7e894c6d982b7ca669daf4f8596386c7a23505c133b44082930021e24011a1f01191e001b20011f2401262a012f33013d40014e50026364015f61015f60017b7c027070017876019794016c6c01383a003235002b2e",
    "c8d7e2cad8e2bdcdd75f79843856616a8795d8effbd7e0e42b5c60005d5c036a6703736d008f8624d3c764faf14edcd5244749000d12021e230421280c2e3719444f2d606f498194609aae71aabe7db4c98fc3d79dcee1add9eac1e7f7c9ecf9c8ebf9b9e1f2b1dbec96c7da88bdd073abbe5f98aa447b8c336a7822535f133d460a2e36032228011c22011b20011c21012024002629002f32013f4101535401595b016061028282028a8901838200b2ad02a8a501595a014547013b3d003133",
    "e4edf5edf4fa94a7b044616d37566289a4afeaeded2a515600474a03605e015f5b026c6702938b1bdacd35cdc41d3c3f000b10021e23031e2408282f1036401d4d59336a7a478295538fa2639eb26aa5b980b8cc83bace99ccdea5d5e6aedbebaddbeb9dcedf9accde82b8cb77afc2629db0528fa13d77862a616e20546013414b0a313905272e011f24011c21011d21001f24002529012f32014042014a4c01545502777603908f01949305c8c425ebe6069c9b006867015a5a014445003638",
    "ffffffdae1e45c77834966724466738ba2ae496063043c42055556015f5c02585501706b00b4a828c7bd1b373a000c12021e23011d2204232a0b2e36123d48215562326d7d3e7a8c4a87995390a35c9aad6eabbe70acbf88bfd28fc5d69accdd97cadc85bdcf83bacc74adbe639eb05794a5448292387483245c681b505b13444f0a343d042930022329011e24011d22012024012529013033013a3c014445015f5f027c7b01919000cbc769fcfb4df0ed00aba703848201605f004748013437",
    "f8f9fb8da3ae54728052707e62808f4d5d5c2545460b494d016462025754025c59009b912abfb61d3438000c11021d21011c2102202606282f0c343c154550235a682e68783572823f7d8e4482935392a45c9cae609fb178b4c67eb9c98cc2d286becf73afc06ea9bb65a1b35290a04a89993978872e6c7a205a66154b5511454f0a3841042b3201252b012227011f2401212500262a012e3101363901474901616104777700b0ac50f4f1e8ffff25f3f000b1ad04797701585700404300282c",
    "b5c7d36d8b9c617f8f748c998a86775e645718454a036161026d6a01514f00978d28b6ad1a2e32000b10021c20011a1f011e2303232a072c330d3942174a5520576425606e2e6a793573823979884788984b8d9d5596a66cabba71aebc9ecbd696c6d166a5b45e9cac5797a64385943c7d8b30707e2664711f5a651249530e424c093b44042f3702272e01242901222701232701272b012b2f013639014749015a5a02797801c2bd89ffff65faf900c8c502878501605f014d4d013135002125",
    "88a6ba7796a9869eaed0bda1bca27d334d4d0a565902847f015b5802988e29b6ad17272b000b10021b1f00181d011b2101202504262d0830380e3c461447521a505c255f6c2262702766743575823c7f8e3f82904d909d67a4b070abb4cce2e7b7d4dc63a1ac5694a14b8d9b3a7c8a30727f2d6c791d5e6914566016515a0b414a093b4405343c022c3201262c01252a01262a00272c012c3001373a014345025556007a791cd2cd35e1dd00b1ac028481016261005050013a3e012428001f23",
    "8eaec294b2c6908e84ae9673505f5815484c078a85027a7402968c28b3ab122126000b1002191e00171c001a1f011d2201212704282f08323a0c3b4411434d134a5527606a5f8d963675812369763579853a7d89498d9768a3a9a1c4c5f2f3f2bbcdd684b3b856939a428590347783296b76185f6a2a6b755d8e95225d65074049073c4405363e023037012a3001282d01272c00282d012e32013539013f41015152038d8a17b7b4007c7b036a69015958014a4b01414401292d012024001b20",
    "b5d0e474858a4e574e314d4f1b444a0b717008a19905a4982ca9a210181d000c1102191e00171c01191d011b20011e230123290429300730380a38410e4049164b54124c5646737ba0b7be74a6af347a85327a8341899069a2a3edf3f1eee8de909ca0dde6e4659a98377e872a737d266e78679ba3a0b9bf477a810748510d464e063d4403383f02343b012d34012a3001292e012a2e012e32013336013c3e015858038a88006060014e4f014849013f41013b3e012c30012125001c2100181d",
    "7388902a44481f444c19444b0e565a0caba414d0c2309e990e1419000e1302191d00171b00181d011a1f011d2201202502242b042931062f360a3840093b44043b450a444d09464f49727bd3dae0cbdee3689fa6478e91aad1d6eee4e1cae0d8408787bec0c5b1d3d53e87895b999fc7dde1d2dadf4b767e00434c00434b003d45003e4605404703383e013137012d33012b30012b30012d32013236013e3f016261015253013b3d013c3e013537013234012b2f012125001d22011a1f00171c",
    "1c3e471a424c14434b11454d03929037f8eb3899950b0f1400111601181d01171b01191e011a1f011c21011e2401212702252c042a31062e360c384032697051838a46788128656e0c4e575c808aeff0f2f5fafdb3cdd48a979e5c9694b0f9f82cc4bc336c6e7b9097a6c6cef4fafbf1f1f261858c07515925707747878e5d92974b8688134d5202383e02353b013136012f34012e32012f33023437024849024a4c023336023437012f32002b2f01292c012226011f23011b2001181d00161b",
    "19414b13414a13414a006e714df1eb509a9a040e1400151a02191e01181d01191e011a1f011c21011e2301202602232903272e042b32062f3708333b0e434b3c7d8185b4b6c9d7d9b5cbd17c9ca868838d799198a2b8c199afbc5292951ad6c511bea953878789a6b396b1bb6a868c52727b6b909aa6c8cfccdcdd93bebb478b8a0d5054013b41043d42043a3f063a3e06383d00303500303500373a003e42002e33002d31002d31002c30032b2f022529012125011e23011b2000191d00171b",
    "123d4712404905525a2bd2cf4c9496001117011a1f021a2001181e01191f011b20011c22011e2402202602232903262c042930052d33062f3607323a07343c00303900464b207d7c3f9b9153918d4a84822f65671b56545a7f81bec7cf6adac86fd8c2c2c6cb5e807f124d481a5756367371468983348b7f1a8277004f4f00383e003b41003e44003c43003d440040450041460443470d484a1752531d504e22504c224f4c15434003303200242800272b03272a012125011e22011b1f00181d",
    "113e480c414a1da6a629898c00151b011b20011c21011b20011b21011c21011d23011f2502212703232903262c04282f052b33062e3507303709333b09373f0b3b4309363f04505403605e00373a004a480a60591271641e6956939b86fff4e8fff5e99b9d841867510e79670a6d62005750003f3e004f4e025c5d003d4400474d004d53105e5f30757066948798b2a183a69250847739726a226b66166b661b7d752a978c50baad64b7aa507e74133d3a002a2c052a2c012125001d21001b1f",
    "0f3b461570761e7b80001c22021d21011e23011d22011e23011e24021f2502212703222903242b04272d052a31062d34072f360831390a363d0c3a420c3c440d3f470b434a0a40470a444c0d4d540e51570d575b1565642b7a726d8f6ff7eacdfaeaca6a8d6b268379157673066666015e61005b5f005e610666690f77772183803b8f874f988a589483528678447f7521625e08494b023c4000353a00353900373b004446126668279d9a4fd6c59dd5c04a6559042f2f0d3132052729011c20",
    "124d57135e6802242a011d2102212602202502202603212703222903232a04252c05282e052930052b32082e360931380c353d0e3a420e3c450e3e4711424a12464e134950134f5711545c10595f106165136b6e15787720868135938887b79a8bb79a339a901a9a91009d94009e960ba59f23b9b227c4bb22afab169290127d7c086668005559004b5100464e00485000474f00444a014046013b40033b4005383c042d310022270022260041422f978dc6e1c94f5f4f17403c0f3435011e22",
    "16535f062b32001b2002202602212705252b05252b05252b07282e082930092c330a2e350b30370a32390b343b0f3a420e3d470e3e4912434d1649511a4d541d535916565d0e57600a5d650a696f0e7a7d188d8d27a39e44bcb34bc7bd46cbc14cd1c84fdbd24ee5db55eee770f6f062fcf731efe909c3c200959b007e86006e78006a73006e7602777f018990029ea400979d007c8400656d04525a02424900363c00313804353a032d30052529083b3a68a18fdcccaa3c513d052e30022226",
    "072d35001c2101202601202502212705252b0b2d330c2d340b2d3410313711353b12383e0f363d123b4216434c154650204d532a545823555b1c545c3b7479a6bdbd98bbc08fbbc192c0c69accd1a4d9dbb1e4e3c1eeecd5f8f6d9fcfad9fefddcffffdeffffe6fffff2ffffdbfdffa8f7f88deaec8be1e581dbdf79d4d875d1d56ed0d467d2d661dadd6deff0a0ffff86fbfc60e0e144c2c523b0b21eb3b44ab7b87ebbb747737103262c01262a0b35364c7261ede0bf6a7054022d31022125",
    "001c2101202601202602222803242a06272d0b2d331a3a3e1e3c401d3c402543462543472c4c4f35595e2f565c2c54592a54582253591a525b2c6d75aacbd0ebf0f3e8f3fdd6e7f5cee2f1cfe4f3dbecfaedf7fffffffffffefefffdfdfbfdfde0f7fcc1f0f8a3e7f184dbe56ccbd75ab9c747acba30a5b021a0a9169ca4109a9f0e9b9e0da5a50bbab608dad414f4ef04e8e200d1cb19d5d047dedc83c9c88dcebf388b81022b2f01272c01262a0431322b635ac3c4a541574a00252a011e23",
    "01202501212702232904252c05272e082a310c2f3518373c41504c565e556a66558279648684745e6e6930565b1b4a53154852144a551c5a649cbdc3eeeff2fffffffafeffe5f3fdd4e9f8cce5f5cfe8f7dcf1fbf3fbfcfbfefefdfffff8ffffdaf6feb8e4f599cfe17dbccf69afc159a9bb47a4b43aa6b42aa7b311aab100b5b600c1bd00d4cc00e7de0cf1ea40fcfa5dffff73f4f36abec064807c429786027872001d2401252a01292e01272b01383b307367a7a9820f3837022429011c21",
    "01202602222903252c05282f082c340c313916393f334b4b696554c3a173efd6b0fee4b8baa07b455c5a16464f0c424b0a414b144f598daeb3d2d8dbe0e8edd9e5eddae5ecdfeaefe0edf2e1eff5eaf6f9fefffffffffffff6f8fdf0f3f7f1f5deeff8bedcea9ec8dc8cbbd088bdd388c6da94deee83e4f070e9f05ff1f159faf762ffff74ffff95ffffc3ffffcef4f687b4b94f706f4d5c4d29987e067d76011d2402272c012a2f012d32042d310056566e9f84556c5c00242b07262b011b20",
    "02212703242b05272f072b330a30390f363f173d45676e64e3d2bbfff4e1fbffffedeee6c9c7bc98aeb281a4ab769ea668959e8aa9ad989b955f6c6b5364664a5f63475f62455f614762615068625f726853715d51896c49ae8d37ae912e8b7423524880979fb2d6eba4cae0aad6ecb9dcea65838359918a5eafa07fd2c17ad0c060b3a563a49c66a09a6c9d9a61897e78815c96946d3aa58800706b021a22012a2f012d3301303502343800424555af9b72988104353c02252a001e24001b20",
    "03222804252c062830082b340b2f390e353e163c442d44455b786e94c9cbf0ecefeaf6fdbed6e8b5cbdabdcfddd3e0ece9f2fcf9fcfff3f5f6f2f4f6dce6efc5d5e1afc5d29cb7c58ba9b880a0af7fa1b16c90980443330063430992730060411a5045bbd5e6b7d7edc0ddefe0f8ff99afb300422c00664400a77d3accbd11c4aa009169005b4000473400372a2e5e40e0d19d45b09300696506282f012e33013035013439044246024a495ca7a0b7d5bd185151002b3202252a001d23001b20",
    "05242b06262e082931092c350b30390d323b0f333c0f353d132e330e686641a2a6c8c9cff2fcffc9deedb4cbdcbcd1e1d3e2eff1f6fafdfdfcfdfefcf4fafdd6e8f5b6d0e19bbace89abc082a5bb7da4ba97bcd1a5bcc9242e340002080102098797a2def5ffdaecf7edf9fdfdf7f83b8e7f02846b061215042223092725061d1c0115174c6e756c8e99789aa589aab4a6c7ceb8e0e2abc3c616575d01313603363b023c410556557eb4a5fff9e55b807500373e022c31012329001d23001b20",
    "06262e07272f0829320a2c350c2e380d303a0d323a0d323a0d32390c282f0c888720969887959fe8f0f4f3fffff0fbfff7fffffffffffffffffffffffffffffefdffe4ebfbcfdff3c3ddf0b6d5eaa1c2d792b6cca0c5dbaccfdc285359184449e2f1f7f4fbfdfafcfcffffffbcc7c708b59c124f4c000c11021e2200171c021d20648d958ab3c788b2caacd1e8cfeafcfdffffc1c9cd81aebd5a949b003438064045004146309a94e3f5e292a99613535602363d01292f012228011e24001b20",
    "0827300828310a2a330b2d360c2e370f313a10363f0a313a09333b0330360c343c29b6b1179996748b918b9b9a7d929485989593a194a3af96adbca29dbaa495c1b18ec5bc84b1ab7c9b9a98aeb6bedaefaacadf99bdd4b8d7ec55767d799699fffffffdfbfafcfdfdfffbfb64bcb131b7ad081a1f032c2f00262a0731357aa3ac98bbd090b5cdb9d8eddfeff9ffffffb3bfc14574866ca6beabd7e00f5c6000484b209d9889d8cc467d74054b50033e4401303600262d012128011e23011e23",
    "0929320a2a330b2c350c2e370d30380d313a0b333c09353e043840034b510033380a363c08978d2e5c5c1a33380c2c30113232163c3933575007402f005e3d00977513af98008964003922567678d7eefeb8d5eac1def1b0c8d5243f41e6e9eaf8fefeeefbfbffffffc8dbd767d0c74071720024270033370b464a89b6bfa6c5d9a1c1d8cae3f5ecf6fbffffffa6b5ba416c7e6596ac71a9c0c0e3f464b7b715a89f58c7bd165e5e003c4202383d013036012a3001242b012127001d220f3943",
    "0b2b340c2c350c2d3710333c10363f0c353e0a3b4306434a056f73024d5304313700242b1643499abdcb87a5ba8da9bc9eb8cbd8e4f392a9a805201c030d1201171a041c1d0015180d2a2ed2e2eae7f6fedfeef8f6ffff678084657f7fe9ffffc1f9f8cdfcfbfbffff5ebbab28bfaf0d373a003f430e606498c6cdb9d1e3b2cee3d9edfbf4fafdffffff8d999c4064736b97ae74a1b890c1d9c6e6f6defefd35b3ab025154003b4103363b013035012b3101282e01252b001e220b353e184856",
    "0c2c350d2e370e30390f343d0e38410c3d4606454d017a7e067a7c054146083a41002b3283a6afbcd4e7a0bfd3b6d0e4e5f6ffcfd6d71344390b2d2b0e3c3e0d50510e555711454896b2b4fffffff9fafafefffee7eeee2b4849a8e0dd96fcf599f8f0c0ffffabe2df0ea3840c7b6d003d42168c8daad9dfc9daeac2d9ebe9f6ffeef5f8f1f5fc82a0a2000704415f668fbad18bb6cdb8ddf0daf3fcffffff74b3b5004d52043d41013338012e34012b3101292f002228062e351546533a6d7b",
    "0d2e380f313b0f343e0f353f0f3e470a4850077c8131c0be0f696b093f47002f38387079d8ecf8b8d2e5bcd5e7daecfacedde58ba4b192aab7acc4cfbad5dec7e6eed1eef4e3f2f4fffffffffffffdfdfcffffff8296984d76758efffa5ef2de6af4e257feec3fa69501765b004846229a9accf7fbdfe5f0d7e8f4f0faffd2dfe5ccd6e3709d9e00201e0319180c463f9ebdceb4daefd2edfaeef8fcfffefedef4f4106e72013d4202363b012f35012d3300282e032b3211434f30657491cce2",
    "0f323c10343e113741123c4612495108696f87ece954b0ab0442490c3c450a4954bbd7dee4f3ffc5dcedd7eaf9c6d6e06d8fa3779cb392b5cba6c5dbbcd6ebd6e9faf7fbfffffffff8f9fadbe6ebcbdce6a4bbc12f444474d7ce39f5de22e3c605e5bf1fe1c2196454004f3e2f7572d7f3f3fdf7fbf4faffecf0f2abbcc5acbdcc66a49f00373206161b081d2001614e6aa7a5e9fbffebf7fafffffdf4fafbffffff63a9ad004146043a3f013238012f35012c3210414c265a6869a5bd8ac7e3",
    "113641123742133a451a4d570d535a8ccfcb95c9c3054c5212434c043f4b6ea1acfcffffcbe2f2deeffccad8e26d8fa2789db497bad0afcfe3c2dff1d9eefcf3fafff1f9fccee3ebadcad9a6c0d16e8e9409252034716d38fce300d0ac01cca303cd9f2399810033253a6a5ee3e7e5fffffffdfefdd6d9da91a7b2a0b5c356978f003a31001c2000363700292b0054480b8774e9ecedfffefef6fbfcd8ecf9cfe3f3c0e0e404555b023c4102373c0030350d3f482155624b849964a0ba73afc9",
    "153a45163c471a454f0d444f6b9b99c0d2c214525711434e12424d2d6a79e3f4f8d4e9f7e4f5fed2dee47595a88eb0c6b1d4e5c2def0d0e4f4e1eaf5e6ecf1cfebeec0dbe5b7cfe0abc1ce497e78004e3b062c2643d6c300d3aa03ab85028c690b967300483836554ae7e6e4fffffff8f5f1c7c9c999acb6afc5d14b7e7700544133858360aba965c3bf6cc7c367b1af40aca19ad7d2faffffe6f4fdb6d4e79cbdd2cce1ec498c9000383e04383e0a3e461f5360366e814b8299558ea670acc6",
    "183e4a1e47521b4b563b6d72c2cfbe3967681245501c47510f48559fc2cbe9f6ffe3f3fed9e2e57b9aac7fa6b75aa1a128514e24605826796b2498802bc3aa6edfd13bccba28a28b218d7900977700231d287b7521e1bb008464035c46055b440061483c584eedebe9fffffff4ede5c9c9c6b0bfc8c0d3dc48726d003c2935cabcd8fffffdffffceffff9bffff56fffd2afce60fccb643baadd6edf3b8d5e982a7bb91afc29ec5cc014248083e461c515d2e64743a6f823d7286528aa15a91a8",
    "1e4653214a561c515ea0bbb3708e87114552204b561745504d7c88e9f5fce3f3ffdfe6ea7899a953858d1885780e7264003f3100342b00504200705f1c938964a6a7379e9a078170056f630b343405262a37cbb303775c024739054738005139488473f2eceaf0edead4d2cfccd1d3c4d3ded1dee641706800362425c2b0bcffffcbf8f971f8f330f5e507e8ce00d0b300b09500917e007364257e72aed0d8a2c3d8648ba0adc6d43f7b810c48542b606e3065763366773a6d8046798e376578",
    "254e5c224f5d51838bafc1b8366065224d59254f5a255562bbd0d8f1fcffdee7eb688e99296867007f662cb9a411997f02544b02101702181f02171f001c2300272b002328011e26011f260014192a948d1c9b82004738074a3f004e394b9c89f2f1efccceceabb5bbbecdd8ddeaf5dae5ee42726a00433549cebeb5ffffb4feff60fef91cfde80cedcf10cdb212b49d0fa18c0f9682067465005145125a4e96bdc2a2c3d784a9bc9cc1c91d5b692e62722e6070316273396a7d376477376376",
    "2e5a6923556489aaac93aaa6325e662f596426515c74949df9feffe5ecf163858a0c544c00886a41efdc5fd4ba00997f021b2201272b01292d012c3001303604343902353a02353a012f33124e513dc3b3016653065d4f00664e56af9ce4e6e8a6b1b999aebab2c6d6e6f2fbe3edf1507f7300483624998156b5a758b6a54dcdb844d6bd38bca634a5932d94842684781f7368235b5617988502745e03564808544687b1b2bddbedc0dfeb548e9a255c6c3162713464753765773a67793d6a7d",
    "3765763162738dacab819e9d436b743b636d486b72dee7eaf9f8fa5b7c7c00514100a88a4bf8e6e6efd588bc87003b3c02272c01303501303501323801353a01373d013a3f02404500353a3eaba91dab97017a6800927760c6b3dbdfe493a8b59ab6c4b4cbdadeeefae6eaeb808a7014382a033c37003e3700322c003b35064a430c4e4701403b003531002f2b002b2800252300382d2b877a0fd1a900a77d00876700664f6ca9a4f6f9feb0d2da2665763665753766783c6a7c416f8249788c",
    "4273864171847299a08ca9a7658387527176afbcbcfffefe557d7b00625634bca783d0b6a49a7493814836564802303703393e01383e01393f013a40013e4301424802494e014c5019777a4fdcd400a69100c7ad7bedddeff0f7b3c7d6c8dcebe2ebf8e8f1fce5e6e4b5a0723b4730001e24021e21011c21031e24021d23011c2100191f01191f021f24022227022328041e2303544e14a38398ecd875fde957f6de3eecd604b19c56beb6edf8f95d92a2336678426f81457387518095578397",
    "53869b54869a6592a186a9ada6afa6b4b4a6f4f3f37497972a7b707cac8f969065605733213e3100353c00383f08424706424904444a03464c03484e024c51015156025d6200787b61d6d722ded002e4d391fff9d0d5d894aeb595adb397afb08ab9b2c3d5c2f1d39c686a46002b31033234012f32002f32013034023034002e3102373a024445013e4203383d09383f103c410c37404e9e80ffe8b5e7d1a79abca979c0b66cd7cd51d4caa2ede7c3dae13f788c4c7a8e56869b6894a84d798c",
    "6da1b86ca0b56d9fb286abb8c1c6bbfffef5d6d6ca9a98759f8d637068482b48410b40490f454e164b50154d52114d530c4f55064e5502525800555b006166037e7e03a5a142e1de77fdfb12f9f2a8ffff709e9d00424100444100635700a48a56d6ace0e7be9a987c013837023f41023d3f023d40013c40003f420055540a7e79058581015e6005474e0d434b14444d1b48511c49523c585d60776e4c685b285c571760612f74776d9ca0a1c1c6c2d7dd6a97aa54879d78a4b96895aa5a899e",
    "91c3d98cbed386b6ca86b2c4cbdbdff7ebdac3b18b878a713f696c205c6a215b66225c63215b62235d63255f631e60631d686a2c7c7a2885802e988e31ab9c2ab8ad0ccdc892fbfb92ffffa8f3f445919200565400706a07948716b29d2dae9555836e375b4e084945044e4f024e4f00505100565601716f16aaa24fe7e136e3dc0482810a565e134f581a4d571f505a2654602c59652b5a652655622354642e5b6b376173396779396d803f778b52879c6194aa83b0c48ab5cc78a8bf7eacc3",
    "b7e2f5b6e0f3a6d4e89ecce0bac4bf96a59d80a8b480abb7769ca16f93926e928f72938d78968d8a9f93a2b2a0a2b5a2a8bba4afc2a590b39c5d9e92298e8a068b8f20c7cde0ffffa0e4e51ea9ab00aca816c6be16b4a8168781155e5b094b4c005051005d5b006d6800857a00968c16a8a020c3b826d4c827d3c919bfba068a8b0d5d651a56612056612559652c5d6b3464723c6a783f6d7b3f6d7b43728147788a4a7c8f5085995b90a5689cb26ca3bb8cbcd2afd7eca2cfe5aad4e8acd4e9",
    "e3faffebfcffe4f9ffcfebf5b4d6e3a7d5ed98c6db8ab8cb88b4c58cb0ba96b0b1aab7adc0c1afd9d0b8ebdfc7cdc9afa1ab976c90873a7c7e1a767e107b8500949c9febefb1eeee32d1d155d7d841c0c0168386065a5d005759006a6800898000a69807b5a72fd1c37df1e77ffef141eddc1bbcb1078c8a00717509666e19646f2565712f6a7739707f4479895485976492a2759dac78a0af719cad709daf71a1b475a6bb7eafc58abcd296c6ddadd6e8dcf3fce1f5feeefafef0feffdef6ff",
    "b9deefc8e7f6d8f2fcddf6fed9f6ffc9ecf9bae3f4add9ed9bcce286bcd477aec672a7be6fa0b2749da9779ba15b8b95407e8c3077872677861f7a860e7e8b3cb9c0acf4f43bc7cb3cacb31a899200787f0384870b9c9b13b6af27d1c860ece399fbf58cfffd74fff85ff1e824d0c600a09a0080820573790c6c751569731e6a75256b78316f803e77894c83955e90a375a1b38fb3c297bbc98ab7c986b6ca85b8cf8cc0d79dcfe5afdcf0bfe7f8dcf5ffe7f9ffe4f7fddbf2fccae7f5b8ddee",
    "417a964884a05190ac5e9ab5639bb46198b05d92aa5f91a76c93a16d919a6c8e945c7f884d727c486d774e737a325e6820556014535d0a535e045560005f6c238c980b849000697600616d00687201757d06858b0d9b9e16b7b62bd8d264f4ee8dfaf83be5dd12c5bd05a4a00a8587066f7401626801575f004f58024e5804535c03475107444d0b46500f46501449531d4953355a62476a6f46697156767d6c898c6d8c92658c975e8fa2578ea55f98b068a1bb619bb6558faa4b839f427a94",
    "2955673263763e74893e758b487f963f768c467384afb6ace2dbc2bbb8a4425c5c1d4248163e4437585a869992446e721d565e0f555d09636c0c727d0d939d4eced440c9ce0db8bc0ea9ad11a2a5119ca0119da114acac1abfbd2adbd36af4ed99fbf954ede52ad6cf1bc0bc13acaa13999a12909210909210949610a4a620b5b612888d0b646c0c535c084a531049512451575775756a80791f43441c3e4042564fbab29be6dec5bbbbac4e7780386e7f457b9041758a427488336376285567",
    "2f5c704d859b366b7d19425147798e669eb48ab6c7e8e9e3fffff3fef4dfe1dac4c2c4b3a7b0a4a0a79cbabcaf7c9189486e70295d651a5c66146873107c8837c3cad0ffff67ffff29dedf18bebe16b7b72dc9c850deda7fece8b1f5f2ebfbf9fffcfae4f9f6b2f3f080e9e653dcd83cc9c72db7b621a8a81a9fa017999b23a3a716777d105a6212525a1a5058325b5f5c7773949f94bebfaeafb5a6c2c3aeded6bafbf1dafffff2f5f3e99bc3cd6ca4b5477d8e15414e366877538b9f2c5b6f",
    "3c6b803a6c82316073234a591c46554a7d8d629fb17bb1c2b4ced3b9bfb5b1ac9acec1a7ebdcbdfeefd4fff5e0f3e7d2c9cbb98ca6a0568487346e7521656e09727f4cc7cf99ffff11ede81bc0be2a888d0a696d0565662d7873669585b8c6afede9d3b9c7b0749c8c3d807613646103525400464a003e43003c4205404808434c12444b214e5337646561827b9ea995d0caacf3e7cbfff8e0f8e8c4d6c8a5b2ac93acb0a2c0d2d186b8c45298a830697613404b18424f2c5c6e396c8037677a",
    "5d8aa05583994a788d416d8036677a75aabbd7eff3a5d1d97fbdc6478d9226585e294b4e425f5a6b877caac4b6a4c6bd80aca65e97963c8083266c7314626a0c5d670078847ce6ea48faf706d1c84ad7d2a4e3e695c1c75f9a9c739990b6bea7e6dfc9d4cbac989a7d446a632054560d4448043b4103383f033b4203444a055459106c7227a9ab2db0ae359891498f845a8c7f6c91837995815470622e55531f575a317d8257b0b77bc2ca9ed5dd387f902858683463754170844f7f9556869b",
    "6c97ae6792a85b859b4d778a41697b3c6f83a8cfdcfffffff4ffffa0f8f63ccbc61f9993227a75356f6842756d2c656719565a0e4d5408475005464e034750034d5603535e0b848f83f8fa0fdcd500a0991eb7b0a3e9eccdf2fe88c5d786b8c5a4c3c6a3c2c7acbcb75979730f4a5005404802384001353d01373f013d45024a51045d6307848a037a7f00585d00494f03454b08484a57918052b39c20ad9e1cc9bc56f0e9c7fefeffffff7fbecb225f70336172416f815483976290a66592a9",
    "8fb5cb7fa7bd6f97ac5f879b4f788a426b7b437c91b9dce7ecffffa9e5f262d1d611aaa6069b9436c6b659a4950e4d510f414a0c3f48093e47073f4905434d054954064e58004f5a319da76effff01b6ac007f7c00858165bcbdc3e5f1a0ccde92c2d4a8d1e4d6f0fed9e3e25f8b8c0a464d063c44033941013a41023f46004950005a6000686f005d63014b5105414703373e095c5b2abdad08a59300a19325ccc380ebefe5ffff99d2dc206b7e3866764673855581946994a97ca6bc8bb5cc",
    "c0dbedaeccdf93b4c87297ab557c8e456b7c3e677751879abce3efafdaec80b3c85ca1b01b7a82007b7b24b1aa0e6969083b440b39430b3d480c444f094d5902566204515d094e5900505c57c7cc31ece001847d056664006864419f9dc9e1e7c2dde8a6c9dac4e2f1ffffffeaf4f55d949d07515703686a04858409a29f2fc4c26edede9be7e76adbdb29c0bd0aa09d048381078a87007a77007b762fa9aa68c1ce9cdeeda8e3ec2c75872e5e6d3a66774d788a6c95a98fb4c8accde1c1dff1",
    "dfeff8b9d2e394b4c7789aac648697537685456a793c667553869aa8d2e57fb0c46896ab679aae377c8b0d747c1283870f535c125a63126d741182881ba2a631c1c414acb002878d016a7005666f32e0db06b3a6026a67055f5f00666052a195e5e6dedee8edc3dae8eaf5fbf5fdffc4e3f4659aa60e5e6300868416c5c05ef4efbeffffffffffb2ffff48efec0fc5c104a2a1008686098b8b3aabb158a8b86ab2c4a1dded3e83942b5c6b396574456e7e537c8e6a91a48fb1c5bfd9eaecf6fc",
    "c9ddedbbd1e3abc3d497afbe839ba96d89965a79864e6f7c416977628fa192bbd06a98ad6390a56f9eb3528ea12d7d8d368f9d3ea2ae52c0c97ae6eabefefdebffffc8fffe96e9ec58b6bf0e6c73067a8012c9bf008f8604706b0271691b948396bba3f9e8d5f5f6f5e3ebf1dceef9afd0e39ec3d773a3b11c7175119c9b62e2e196f4f4b2f8f980f2f453dddf2ac2c305b6b319b4b448b9c354a2b4579baf90c8db5996a8285b69396371456c7b597d8d6f92a282a3b595b5c9afcbdecde0ee",
    "d9e9f9cedfeebfcedbbbc3cabdbfbeb2b4b294a0a2758b925f7c87507482739baf85adc36c97ac6b97ac77a4bb619aaf4086994e98ab66b3c785d3e6c1f2fdfffcfcfdfdfdd5f7ffb8e8f984c1d12f76810f878910b4ab0792890a8d8217a4917ed2bf9ea994dfdcc6fffff7d3dfe79fbecf82a9bc7ba3b87ba8b737838906646c0b757e0b828a0f7881086a7325949867f3f262d4e05fb0c35ea2b682bace78aec1366978476f7a5677816c858d86979d91a3ab99b0beabc5d6c6ddefdceeff",
    "93acbac3cfdbe5e5e9f9f0eafbf3e7f5eadbd7cdc2a6abaa7d909764818d597e8d82aabf89b0c67aa4b97aa4ba80abc273a5bc5795aa5ea2b579bdd193d8ebcdfaffc5f5fdaee2f49ecfe496c4db88b9ce4e87962c9a9b28b2ab24aba02ebcaa70e9d696ccc45a897dc1c7b5f7eee2a3b8c2759bad678fa26893a88bb7c855959e0e545e10515d12505c08606a85e1e2a9fcff7ad1e375bbcf82bcd193c5d94b7e8f4f768368838c8e9b9dbbb7afdfd5c5dfd8ced7d6d8cfd8e3b6c7d684a1ae",
    "063c452859646c8993bfc5c6f8f3f0fffffffff7e9cfc8c197a4a9768f99628391638b9e9ac0d598bed392b9cf8db5cb8fb8ce8ab6ca397585286c7b3180903ea5b53c9dad4793a48ebed481b0c778a7bd7daac04c8d9a3fafb142bdb853d1c67bf0e4c7faf74fa09c3a7675859d95b9bfbb7897a45e86985b85996d9ab19bc5da5a96a520616e1c586542a2ad8debf89ce8f79bdcf095d0e6aadbee689db0527c8d678894889aa0c7c1b9fff4e2fffffcf8ece4abb7b451808515535800393c",
    "002325002b2e003b3f185c6073a099b1c9bfc9cec8d9cdcbb4b9bf89a0ac7293a26990a187afc2c9e3f3c6e0efbfddeeadd1e5a1c8dd77a5ba2d6777256271266f80266f80216373518b9e7ba9c06898ae6596ab6396aa4998a256c2c465d9d49cf7f1f7ffff84d2d0287c7f25646c4a757a79959e5c8496547e925b889e6c9cb47facc46197aa397c8c5fafc27bc4daa4e1f3c1eefbd6f6ff99c9da5c8fa36791a1809ba9afb3bacfc6c2bbc8c0adcabd529d9000615c00413f002f2f022526",
    "022125022629012d2f003c3c0868621592870985822e8d8d6ba1a793aeb999adbe93abbe93b7cad4e9f2fcffffd6ebf7a0c5d97ea8bd719cb25385993c75863d7c8d3c7b8d407c8e518e9f6fa2b76694aa5b8ba05c90a45596a55bb4bc6bd8d9a7f7f4f7ffffaef5f536979c2d6b75215b67326470557f8f557f93568297608da36896ad79a5bd79acc169a5ba7bb7cea2d8ebe4fbffe5f6fa8ebcd188a9bd8eacbb87afb85ea6a7228c89008980139d8b016e6201403d032f30012629002124",
    "011d22012327012d2f02393b015753006d63015b56005f5c007d7b15a8a758cacb8bd4dcb4d3e0cbdae9d6eaf6b9d8e99ec1d48fb5c881a9bd7ba4b976a3b877a8be7cadc28fbcd0d0e7f3b6d5e475a3b95e90a4548b9f5697a856a7b26bced48ff0f0b5fcfc99f2f658b4bd2e727e2f67742b5f6e3465754f7b8f5782965a879c6491a7709db484afc692bed392c3d7aad7ead4eefac3dceba0d2df80dde35be1dd23bdb5008c8600665f03645a007a6a025b54023e3d013031002427001d21",
    "011a1f01202401292c013739025452036661034f4d044142054d4d0479771fbfb83ceee75cfaf6a2f8fbe0f3fae4e9f4bed3e59abfd48ab2c880aac075a1b872a1b772a2b77cabc1b0d3e4a2c9db6b9db35990a3508d9f5095a655a4b262bfc878e0e57fe6ea70d0d860bbc63c8391366e7e386b7b3a6a7c416f81527f945b889e6491a7729eb582aec5a0c5dacfe1f0e8f2f9d0f5fc88f6f957fcf744faf022cfc108867d055754034a47025853037067015854013a3a002c2e002225001b1f",
    "01191e011e2301272a013537014c4d025857024949014142014849025a59007a7607a19b18c5be37e5e081faf8b7ffffbef3f7bdd6e69cbdd27ca5bb6c98ad6190a55b8ca1598a9f6598ae6294aa5084984b83964a889a4d92a353a1b05cb5c16ccdd66acad45cb7c356a9b84a90a03f78894073854374874777894f7d915b899e6693aa79a4bb9cbdd3b8ddeac2fcfdc0ffff68f7f22be4da12cdbe00b5a5008c8200676301525001484701524f02645f01504e01363800282b011f2400191e",
    "01191e011d22012529013235014547025051014344013b3d013f42014e5003636301747300807f00959301b3b012c3c01dcbc643c7c77ebec993bace7aa5ba6a97ad5f8fa558899e5a8ba157899f5083974c83974c899c4e92a4539fb05cb2c165c0cd61bcc955abba509dae4d91a346809346798c497a8e4f7e9257859a618fa574a0b67eb2c45dbcc332cdc924cdc80fcbc400b6ad009d95008e8703857f03726f015858014748014142014a4a01585701484901333601262a001d2200181e",
        })
        image = game:GetService("AssetService"):CreateEditableImage({ Size = Vector2.new(64, 64) })
        local rgba = buffer.create(64 * 64 * 4)
        for pixel = 0, 64 * 64 - 1 do
            local src, dest = pixel * 6 + 1, pixel * 4
            for channel = 0, 2 do
                buffer.writeu8(rgba, dest + channel, tonumber(string.sub(rgb, src + channel * 2, src + channel * 2 + 1), 16))
            end
            buffer.writeu8(rgba, dest + 3, 255)
        end
        image:WritePixelsBuffer(Vector2.zero, image.Size, rgba)
        local content = Content.fromObject(image)
        for _, target in ipairs({ logo, toggleBtn }) do
            local badge = new("ImageLabel", {
                Name = "PTAArtwork", BackgroundTransparency = 1,
                Size = UDim2.fromScale(1, 1), ScaleType = Enum.ScaleType.Fit,
                ImageContent = content, Parent = target,
            })
            corner(badge, 10)
        end
        for _, child in ipairs(logo:GetChildren()) do
            if child:IsA("TextLabel") then child.Visible = false end
        end
        toggleBtn.Text = ""
    end)
    if not ok then
        if image then image:Destroy() end
        for _, target in ipairs({ logo, toggleBtn }) do
            local badge = target:FindFirstChild("PTAArtwork")
            if badge then badge:Destroy() end
        end
        toggleBtn.Text = "PTA"
        return
    end
    screenGui.Destroying:Once(function() image:Destroy() end)
end

-- Search existing controls across tabs without changing their callbacks.
local searchBar = new("Frame", {
    Position = UDim2.fromOffset(10, 8), Size = UDim2.new(1, -20, 0, 34),
    BackgroundColor3 = THEME.Card, Parent = contentArea,
})
corner(searchBar, 9)
stroke(searchBar, THEME.Stroke, 1, 0.4)
label(searchBar, {
    Text = "⌕", TextSize = 20, TextColor3 = THEME.SubText,
    TextXAlignment = Enum.TextXAlignment.Center,
    Position = UDim2.fromOffset(5, 0), Size = UDim2.fromOffset(28, 34),
})
local searchBox = new("TextBox", {
    BackgroundTransparency = 1, Position = UDim2.fromOffset(36, 0),
    Size = UDim2.new(1, -70, 1, 0), Text = "", PlaceholderText = "Tìm chức năng...",
    PlaceholderColor3 = THEME.SubText, TextColor3 = THEME.Text,
    Font = Enum.Font.GothamMedium, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left,
    ClearTextOnFocus = false, Parent = searchBar,
})
local clearSearch = new("TextButton", {
    AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -4, 0.5, 0),
    Size = UDim2.fromOffset(26, 26), BackgroundTransparency = 1,
    Text = "×", TextColor3 = THEME.SubText, Font = Enum.Font.GothamBold,
    TextSize = 15, Visible = false, Parent = searchBar,
})
local results = new("ScrollingFrame", {
    BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 48),
    Size = UDim2.new(1, 0, 1, -48), CanvasSize = UDim2.new(),
    AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y,
    ScrollBarThickness = 3, ScrollBarImageColor3 = THEME.Stroke,
    Visible = false, Parent = contentArea,
})
padding(results, 6, 10, 8, 10)
new("UIListLayout", { Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder, Parent = results })
local emptyResult = label(results, {
    Text = "Không tìm thấy chức năng.", TextColor3 = THEME.SubText,
    Size = UDim2.new(1, 0, 0, 36), Visible = false,
})
local accentGroups = {
    a = "àáạảãâầấậẩẫăằắặẳẵÀÁẠẢÃÂẦẤẬẨẪĂẰẮẶẲẴ",
    e = "èéẹẻẽêềếệểễÈÉẸẺẼÊỀẾỆỂỄ",
    i = "ìíịỉĩÌÍỊỈĨ", o = "òóọỏõôồốộổỗơờớợởỡÒÓỌỎÕÔỒỐỘỔỖƠỜỚỢỞỠ",
    u = "ùúụủũưừứựửữÙÚỤỦŨƯỪỨỰỬỮ", y = "ỳýỵỷỹỲÝỴỶỸ", d = "đĐ",
}
local folded = {}
for plain, letters in pairs(accentGroups) do
    for _, code in utf8.codes(letters) do folded[utf8.char(code)] = plain end
end
local function searchText(value)
    local parts = {}
    for _, code in utf8.codes(value) do
        local char = utf8.char(code)
        table.insert(parts, folded[char] or string.lower(char))
    end
    return table.concat(parts)
end
local function updateSearch()
    local query = searchText(searchBox.Text):match("^%s*(.-)%s*$")
    local active = query ~= ""
    clearSearch.Visible = active
    results.Visible = active
    for _, tab in ipairs(Tabs.list) do
        tab.page.Visible = not active and tab == Tabs.current
    end
    for _, child in ipairs(results:GetChildren()) do
        if child:IsA("TextButton") then child:Destroy() end
    end
    emptyResult.Visible = false
    if not active then return end
    local count = 0
    for _, entry in ipairs(searchEntries) do
        local tab
        for _, candidate in ipairs(Tabs.list) do
            if candidate.page == entry.page then tab = candidate; break end
        end
        if tab and searchText(tab.name .. " " .. entry.title):find(query, 1, true) then
            count += 1
            local result = new("TextButton", {
                Size = UDim2.new(1, 0, 0, 38), BackgroundColor3 = THEME.Card,
                Text = entry.title .. "  ·  " .. tab.name, TextColor3 = THEME.Text,
                Font = Enum.Font.GothamMedium, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd, AutoButtonColor = false, LayoutOrder = count, Parent = results,
            })
            corner(result, 9)
            padding(result, 0, 10, 0, 10)
            hoverable(result, THEME.Card, THEME.CardHover)
            result.Activated:Connect(function()
                searchBox.Text = ""
                searchBox:ReleaseFocus()
                selectTab(tab)
                task.defer(function()
                    RunService.Heartbeat:Wait()
                    if Tabs.current ~= tab or not entry.control.Parent then return end
                    local y = entry.page.CanvasPosition.Y + entry.control.AbsolutePosition.Y
                        - entry.page.AbsolutePosition.Y - 8
                    entry.page.CanvasPosition = Vector2.new(0, math.max(0, y))
                end)
            end)
        end
    end
    emptyResult.Visible = count == 0
    results.CanvasPosition = Vector2.zero
end
searchBox:GetPropertyChangedSignal("Text"):Connect(updateSearch)
clearSearch.Activated:Connect(function() searchBox.Text = ""; searchBox:ReleaseFocus() end)
for _, tab in ipairs(Tabs.list) do
    tab.button.Activated:Connect(function()
        if searchBox.Text ~= "" then searchBox.Text = ""; searchBox:ReleaseFocus() end
    end)
end
selectTab(Tabs.list[1])
applyBadgeArt()
-- Slowly moving rainbow borders and layered highlights give the panel depth.
local rainbow = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 65, 95)),
    ColorSequenceKeypoint.new(1/7, Color3.fromRGB(255, 145, 45)),
    ColorSequenceKeypoint.new(2/7, Color3.fromRGB(255, 220, 65)),
    ColorSequenceKeypoint.new(3/7, Color3.fromRGB(65, 230, 125)),
    ColorSequenceKeypoint.new(4/7, Color3.fromRGB(40, 220, 240)),
    ColorSequenceKeypoint.new(5/7, Color3.fromRGB(65, 110, 255)),
    ColorSequenceKeypoint.new(6/7, Color3.fromRGB(180, 75, 255)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 65, 95)),
})
local motionTweens = {}
local function rainbowEdge(parent, thickness, transparency)
    local edge = stroke(parent, Color3.new(1, 1, 1), thickness, transparency)
    local gradient = new("UIGradient", { Color = rainbow, Rotation = 0, Parent = edge })
    local motion = TweenService:Create(gradient,
        TweenInfo.new(6, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1),
        { Rotation = 360 })
    table.insert(motionTweens, motion)
    motion:Play()
    return motion
end
local rail = new("Frame", {
    Name = "SpectrumRail", Position = UDim2.new(0, 8, 0, WIN.Top - 2),
    Size = UDim2.new(1, -16, 0, 2), BackgroundColor3 = Color3.new(1, 1, 1),
    ZIndex = 5, Parent = main,
})
corner(rail, 1)
local railGradient = new("UIGradient", { Color = rainbow, Parent = rail })
local bevel = new("Frame", {
    Name = "LowerBevel", AnchorPoint = Vector2.new(0.5, 1),
    Position = UDim2.new(0.5, 0, 1, 0), Size = UDim2.new(1, -24, 0, 2),
    BackgroundColor3 = Color3.fromRGB(55, 65, 74), ZIndex = 4, Parent = main,
})
new("UIGradient", {
    Color = ColorSequence.new(Color3.fromRGB(16, 19, 22), Color3.fromRGB(75, 85, 95)),
    Rotation = 90, Parent = bevel,
})
local menuBorderMotion = rainbowEdge(main, 1.6, 0.12)
main:GetPropertyChangedSignal("Visible"):Connect(function()
    if main.Visible and UI_MOTION then menuBorderMotion:Play() else menuBorderMotion:Pause() end
end)
local launcherMotion = rainbowEdge(toggleBtn, 1.5, 0.05)
setMenuMotion = function(enabled)
    UI_MOTION = enabled
    cancelOpeningTween()
    mainScale.Scale = baseScale
    if enabled then
        if main.Visible then menuBorderMotion:Play() end
        launcherMotion:Play()
    else
        menuBorderMotion:Pause()
        launcherMotion:Pause()
    end
end
stroke(logo, THEME.Accent, 1, 0.25)
corner(topBar, 15)
topBar.BackgroundTransparency = 0
topBar.BackgroundColor3 = THEME.Side
new("UIGradient", {
    Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(195, 205, 215)),
    Rotation = 90, Parent = topBar,
})
logo.MouseEnter:Connect(function() tween(logo, { Rotation = -5 }) end)
logo.MouseLeave:Connect(function() tween(logo, { Rotation = 0 }) end)
toggleBtn.MouseEnter:Connect(function() tween(toggleBtn, { Rotation = 5 }) end)
toggleBtn.MouseLeave:Connect(function() tween(toggleBtn, { Rotation = 0 }) end)
screenGui.Destroying:Once(function()
    for _, animation in ipairs(motionTweens) do animation:Cancel() end
end)

notify("Pta Hub sẵn sàng — " .. CONFIG.ToggleKey.Name .. " để ẩn/hiện")

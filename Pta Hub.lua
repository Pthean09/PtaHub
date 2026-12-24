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
local TWEEN_FAST = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local function tween(inst, props, info)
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
function UI.section(page, title)
    label(page, {
        Text = title, Font = Enum.Font.GothamBold, TextSize = 13,
        TextColor3 = THEME.Text, Size = UDim2.new(1, 0, 0, 21),
        TextYAlignment = Enum.TextYAlignment.Bottom, LayoutOrder = nextOrder(),
    })
end
function UI.toggle(page, text, default, callback)
    local row = rowCard(page, 38)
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
    local b = rowCard(page, 32)
    b.BackgroundColor3 = base
    b.Text = text; b.Font = Enum.Font.GothamBold; b.TextSize = 12; b.TextColor3 = THEME.Text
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
        Text = text, TextSize = 11, Font = Enum.Font.Gotham, TextColor3 = THEME.SubText,
        TextWrapped = true, AutomaticSize = Enum.AutomaticSize.Y,
        Size = UDim2.new(1, 0, 0, 0), LayoutOrder = nextOrder(),
    })
end

-- ============================================================
-- BUILD UI
-- ============================================================
local WIN = { W = 480, H = 350, Top = 52, Side = 112, Foot = 24 }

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
corner(sidebar, 10)
-- che các góc bo không nằm ở góc cửa sổ (chỉ giữ góc dưới-trái)
new("Frame", { BackgroundColor3 = THEME.Side, Size = UDim2.new(1, 0, 0, 10), Parent = sidebar })
new("Frame", {
    BackgroundColor3 = THEME.Side, Position = UDim2.new(1, -10, 0, 0),
    Size = UDim2.new(0, 10, 1, 0), Parent = sidebar,
})
local tabList = new("Frame", {
    BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = sidebar,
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
    if Tabs.current == tab then return end
    Tabs.current = tab
    tab.page.Position = UDim2.fromOffset(0, 5)
    tween(tab.page, { Position = UDim2.fromOffset(0, 0) })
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
        BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false,
        ScrollBarThickness = 3, ScrollBarImageColor3 = THEME.Stroke,
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y, Parent = contentArea,
    })
    padding(page, 6, 10, 8, 10)
    new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder, Parent = page })
    local tab = { button = button, bar = bar, text = text, page = page, icon = tabIcon(button, #Tabs.list + 1) }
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
UI.section(pageAuto, "Auto Loot")
lootToggle = UI.toggle(pageAuto, "Auto Loot Rương (sweep map)", false, function(on)
    if on then
        if AutoFarm.enabled then AutoFarm:stop(); farmToggle.set(false) end
        AutoLoot:start()
    else AutoLoot:stop() end
end)
UI.slider(pageAuto, "Bán kính sweep (x1000 studs)", 1, 10, AutoLoot.SWEEP_BOUNDS / 1000, function(v)
    AutoLoot.SWEEP_BOUNDS = v * 1000
    AutoLoot.sweepQueue = nil
    AutoLoot.sweepIdx = 0
end)
local lootStatus = UI.status(pageAuto)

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
local pageSet = newTab("Cài đặt")
UI.section(pageSet, "Menu")
UI.note(pageSet, "Phím " .. CONFIG.ToggleKey.Name .. " hoặc nút U để ẩn/hiện menu. "
    .. "Giữ và kéo nút U để đổi vị trí.")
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
screenGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitScale)
fitScale()

setMenuVisible = function(visible)
    cancelOpeningTween()
    main.Visible = visible
    if visible then
        mainScale.Scale = baseScale * 0.965
        openingTween = TweenService:Create(mainScale, TWEEN_FAST, { Scale = baseScale })
        openingTween:Play()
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

local function applyWelcomeArt(label)
    local rgb = table.concat({
        "afc3cfaec1ceabbecaa9bdc9aabecba9bdcaa7bcc7a7bbc6a6bac6a2b8c59eb5c29ab0bd95adba99b1be5674824665714866724665713c5b6866818ea1c0d28badc291b3c795b6cb9fc0d3a7c7dab0d0e3bcdbedc8e4f4d0ebf9d9eef8ffffff99a9ac042a3006575a02918c027470017572017773017c77027e7803817b048b83039288039c9203a99d03b9aa03cab906e1cd34f5e68dfcfaebfdfde5fcfdc6fdfeb1fdfd90fdfb7ffcf76ff8f05fede535e1d978fbf25c7474010b0f02181e01171c01181e011a20021c22021e2403212705242b07272f0a2b330c2e370f333c143a4419414b1e495423505d2959673365743f7283487e9051889a5b90a56499af6fa3b778acc181b4c988bbd089bcd18bbed290c2d69ccddfa7d5e89ccde1a3d2e5a9d7e9b6dff2c2e8f9c3e8f9bce4f6c2e7f8c8ecfad5f4fde5fbfde8fbfde3fafce7fcfdedfdfdf2fefefafdfefafdfef0fdfdebfdfde7fdfdddf7fdd8f5fcddf9fddff8fdc7ebf9bae2f2b4deedb6dfefb8e1f0abd6e89ecee095c8da",
        "91c4d693c6d78ec2d384b9cd7bafc270a6b8689fb26299aa5e94a6598fa0508596487e8d4175843a6c7b3264722c5d69275460224e5a1c475217404a143b4410343d0c2e37092a3106262d052229032026021e24021c22011a1f01181e01181d01181d00171c01171d00171d00191e011a1f011b20001c21001c21001e2200202400212600242800272b00292d002b2f002e32003235013639013a3c013f41014244004648014b4d014f52025859035d5d026364036566026768016c6d015c5e01575a015759015b5b015a59016161016a6b027071017b7a028281027070026a6802636102656301666400817e018f8e018481018a87027f80027a79017c7b01434601393c01383a013437003134003032002e31002c2f002a2e00282c00272ab3c6d3b1c4d0afc2cfadc2cfadc2cfadc1ceadc0ccacc0cbaabec9a6bcc8a3b8c59db3c0a4bac8728d9a43626e4967734765704664703c5b6866808ca9c6d891b3c898bace99bbd0a3c4d8adcde1bedbedc9e4f4d1ebfaddf0faffffffacb9bc",
        "072b3104494c03878601726e027270017371017672017974027873037f79038882039289029d9302aa9f03bbae03cdbc08e4d049f7eeb5fcfce3fcfdbcfdfeacfdfc91fdfb80fcf76af5ed5beae33be0d97bf5f0637a7a00080c02181d01181d01181e011a1f011b21021d23021f2604222906252c0828300b2c350e303a113640163d471b444f204b572554612c5d6c366877407485497f90538a9c5c91a6659bb06da4b776acc17eb3c782b7cc83b9cd88bcd18fc2d69dcee19acce095c8dc9ecfe2a5d4e7b6dff2bce4f5b9e3f4b7e0f2bbe2f4c2e8f8d1f2fcdff9fde1f9fddcf7fddff8fde4fafde9fbfdf2fdfef1fdfde6fbfde2f9fddff9fdd6f4fcd0f1fcd4f4fddaf5fec6e9f7b5dfeeaedaeaaedaebb0dcecabd8e99ccddf93c6d88cbfd38bbfd28bc1d283b9cc79aec26fa6b8679eb16298aa5b90a1558c9d4f8697477e8e4177863a6d7c3365732d5e6b285662224f5b1d485318424c143d4611363f0d31390a2c3307272e05242b042128031f25021d23011b21001a1f011a1f",
        "00191e00191e01191e01181e01191f001a1f011b20001c21001d22001e2300202501222701242800272a01292d012b2f002f32013235013639013a3d013f41014245014749014b4d01505302585a025e60026365026567026b6d016062015a5d01595c015c5d015d5d016363026f70017677017a7901808101787a016e6e016867026969016e6c017c7a00999600898800908d008c8a018081018988005c5d013b3e013f41003b3d013639013336013234003033002e30002c2f012a2d00282bb6c8d5b6c8d5b6c7d4b6c7d4b5c6d4b5c7d3b4c6d2b3c4d0afc2ceacc0cca6bbc7abbfcb92a9b546647149687347657045636f45636e3c5b67637d89b1cddf9abcd1a0c0d4a4c4d8abc9debcd9ebcfe8f7d2ebfadff0f9ffffffafbabe04283003414504807f016967016c6a01706d01706d01747102736e017570027e78028780029189019c9302aba003baae01ccbd17eada6bf9f3cafdfeaefdfd9efcfa89fcf876f9f263f1e954e6de3bdfd883f5f1607071000308021a1f01181d01181e",
        "01191f011a20011c22021e2403202605232906252c0829310c2e360f323c13384118404a1d4752214e5a2757642e5f6e376a7b407687498092528a9d5c93a8659bb16ca4b873abc07ab0c57cb2c77eb5c984bacf8fc3d897cadd8ec2d692c5d999cbdea3d2e6b1dcefb4def1afdceeb0dbedb3ddeebde4f5cdeffcd7f4fed8f5fcd4f2fdd8f4fcdcf5fde0f8fde9fcfde7fbfdddf6fdd9f5fdd8f5fdcff0fbc9ecfaccedfbd2f1fdc5e9f7b1ddeda9d6e7a6d4e6a7d5e7a8d5e79accde90c5d788bcd084b9cd85bacd81b6c979aec26fa6b8659daf5f97a9588fa05187984c8394477e8e3f7685396e7d3265742c5e6b265763214f5b1d495418434c153e471138400d323b0b2d3508293006252b042228032026021e23011c22011b21001a20011a1f00191e01191f00191e011a1f001a20011c21011d21001d22011f2401202501222700242801272a01292d012c30002e32013235013639013a3d013f4201444601484a014c4f01535502595b025f6102616302696b016162015c5e015c5d",
        "015e5f015f60026364027071027b7d017f7f018281018282007476016d6d016b6b017272017a77019e9a009390009695009794018b8a019190017a79014041014446014143013d3f01393b003639013537003235002f33002d30002c2f002a2dbccddabccddabecdd9becedabdcdd9bdcdd8bcccd6b8c9d4b4c6d1b0c3cfadc1ccadc0cb59747f47657147657145636f43616d43616d3b5a67617c87b9d4e5a5c6daadcbdeb1cee2bcd7ead4ebf9d7eefce0f1f9ffffffb2bdc006252e063c43047676006464016464016c6b006c69016d6a01716d016f6a01756f017e7601887f019189029e9402a99e02b5aa02d4c51ef1e096fcf8a2fdfc8afcf87ffdf669f6ed54ebe44de4dd3ae0d98af3ee576a6a000509031b2001181c01181d01191e011a1f011b20011c22021e2404202705232a07272e0a2a320c2f3810343c143a4319424d1e4a5524525d285a662f6371376d7d4178894a8194528b9e5b94a8639bb06aa3b76fa9bc74adc077aec27cb2c782b8cd8ec2d68cc0d488bdd18ec2d5",
        "94c7daa2d2e5aad8ebadd9eca7d5e7a8d5e8acd8eab8e1f2c8ebfad0f0fdcff1fcccedfcd0f0fcd3f2fdd8f4fde1f9fddef8fdd5f2fdd1f0fccfeffcc9ecf9c2e7f7c3e8f8c9ecfbc4e9f8afdbeca6d3e5a0cfe1a0cfe1a1d0e29bccde8fc3d585bbce80b5c97eb3c77cb2c578aec16ea6b8639aad5b93a5568d9f4d8595487e8e457b8b3e7484376d7b3166732c5e6b265763204f5b1c495418434d153e47113a420e343c0b2f37082a3106262d042329032026011e24011d22001c21001b20011b20011a1f01191f011a1f011a1f001b20001c21001d22001e23011f2401202501212600242800272a00292d012c2f002f32003135013639003b3e01404201454601494b014f51015557025a5c025d5e026466026061015c5e025c5e015f60016061016565026e6f027e7f018384018584028e8c017f7e007474017070017775007b77039e9b019b98019e9c01a3a2019d9a02979401979600505001494a01484a004546013f41013b3d003a3c003739003436013235003033012d31002b2e",
        "c1d2dec3d2dec5d4e0c6d5e0c6d4dec5d3dec2d1dbbeced8bbcbd6b3c5d0bccdd8788f9945626d4b687345636f44616d415f6c43606c3b5a67617c88c3dcecb2d0e4bbd7e9bbd7ead3eaf8dcf1fde3f2faffffffb8c3c509272f07373d057271016261016060016765016b68016966016b69016b67016e6901756f017e7601877f029189019b9102a49a03bdb100dcca4af2e696fefa74faf272fbf159efe649e4dc48dfd833ded790f2ee5b6464000509041b2000181d01181d01191e011a1f011b20011c21021c22021e2504212706242b08282f0b2c340e313a113640143c4719444f204c58255461295b69306474396f8043798a4a8194528b9f5b94a8629baf67a0b56ba4b96ea7bb73abbf79b0c582b8cc87bdd281b7cc82b8ce87bdd291c5d8a0d1e4a5d4e6a5d4e69fcfe2a1d0e3a6d4e6b3deefc1e7f6c7ebfac6eaf9c4e8f7c7eaf9caecfad0f0fcd9f4fdd7f3fdcceefbc8ebf9c7eaf9c2e7f6bbe2f2b8e1f1bee5f5c0e6f5addaeba2d1e399c9dc98c9dc98c9dc98cadd8dc1d4",
        "84bacd7cb3c678aec276adc072aabd6ca5b7629aad5a91a3538a9c4a8192447b8b4076863c7282366c7b3066742b606c26586421505c1c495418434d153f48113a430e353d0c3038092b3307272e05242a032128021f25011e23011d23011c22011b20001b1f011a1f011a20001a1f011b21011c21001d22011e23011f2401212500222701242801262a01292d002b2f002e32003234013639003a3d014042014547014b4c01525301565902585a025f60015c5e015a5b025c5d015e60016162026565026e6f017f80018788018a89029594028886017978017675017c7b00807d039f9c02a5a202a6a102b0ac02afab02a19d01aca8016c6c014d4f005052014b4d014648004244003f41013c3e01393a013739003537003234002f32002d30c8d8e4cad9e4cddae5cedbe5cddbe4ccd9e2c8d6e0c4d3ddbecdd7c3d2dd9db0b94965704e6a7548657046636f42606c415f6b43606c3c5b68617c87cde3f1c0dceec2def0cce6f5dff3fee5f3faffffffbfc7ca0d2932063137076b6b015d5e",
        "025b5b026161026663016965016865016866026763016e6901756f017d7701867f028d8501968e03a89e00c2b512dacb6ff8ef6df7ef61f6eb4eebe13cded63ddad12cdad18aece9555c5d00060b041d2101171c01181d01191e011a1e011a20011b21021d22021d2404202706232908262d0929310c2d360f333d123943153f4a1a4651204e5a2656642b5e6d3267773b7182447a8d4a8296528b9f5a94a66099ae649db266a0b469a2b670a9bd76adc27fb6cb7cb3c879b1c57eb5c984b9ce91c5d89bcde09fd0e39ccde099cadd9bccdea1d0e3aedbecbae3f3c0e6f6bee5f4bbe3f3bee5f4c2e7f5c8ebf9d0f0fccdeffbc3e9f7bee5f4bee5f4bce3f3b2ddedaedaebb4deefb9e2f2abd8e99dcddf94c5d890c3d690c3d692c5d88bc0d381b8cb78b0c374abbe71a9bb6ea7ba68a1b4619aad5890a34f8698477f904177883b7283386f7e346b7a3065742b606c26596521515c1c495418434e143e47103a420e363e0c32390a2d3508293105262c042329032127011f24011d23011c22",
        "011b21011b20011b20001a20011b20011b21011d21011d22011e2301202401212601232700242801262a00282c002b2e002e31003135013538003b3d014043014548024c4e025254025455025a5b01595b015657015859015b5c015f61026566026d6e027f7f028989028c8b039997039290017f7f007e7d01817f008684049f9c02afac01aba602bcb503bdb702b1ac01b9b3019390015758005b5b015556014f50014a4b014648014345003f40003d3e003a3c003638003335003133002e31d1dee9d2e0ead5e1ebd6e2ebd6e1ebd3dee8cedae4cad7e1c6d5dfc3cfd95d78834d6a764b677348657144616e425f6c425f6c43616c3d5d6a637e89d7eaf7cae4f5cbe5f5e2f4fcecf7fbffffffc4cbce0f2931052b3208676901595a015657015b5c015f5e016462016662016865016360016662026e6902746f027a7501817b01898202989003ada202bdb035e6d95ef5e956f1e647e7dd30d8d030d6cd28d9cf8beae64d555600070b041d2201181d01181d00181d01191e011a1f011a20",
        "021c22021d23041f2505222807252c08282f092b320c303810353f133c4617424d1c495420515c2759662e6271356a7a3e7485447b8e4a8497518c9f5892a55c97aa5f99ae629cb0659eb36ba5b973adc178b1c672abbf76aec17bb2c680b7cb8fc4d893c7db96c9de92c5d992c5d895c7d99ccddfaad8eab4deefb9e2f2b5e0f0b3deefb6e0f0bae2f1c0e6f5c6ecf9c4eaf8bbe4f2b6e0f0b5dff0b4dfefaad7e9a8d6e8acd8e9b2dceda9d6e898c9db8fc2d589bdd088bdd089bed28abed27eb5c876adc06fa8ba6aa4b669a2b5639db05d98ab5791a34c8597457e8f3f7686397080346c7b3168762e6472295f6c25596520525d1c4a5617444f133f48113b440e373f0b333a0a2f37082b3306282f05252c032228021f25011e23011d22011c21001b20011b20011a20011b21001c21001c22011d22001e23001f2300212400222601242800262900282b002a2e002d31013134013639013c3f014043014648014d4f015051015456015658015354015557015858025d5e016465016d6d",
        "027c7d038686028a89029795039a9901868501858402888601908d029d9a04b9b601b1ad06c6c209cac309c6bf00bdb804b9b5016969006667016161015a59015454015051014c4d014749004445014142013c3d003839013537003334003032d7e3eedae5efdde7f0dee7f0dde6efd9e3ecd6e1e9cfdce5dbe5ec8599a14e6b77516d784a677247636f43606c42606c42606c45626e3f606c65828de2f2fcd0e9f9e5f4fbf7fbfbffffffc8ced011293103242b096265035355025153015859015a5a015e5c01625f006461016360015d5a026662026d6802716c02787202807a028a84029c9401a99f07cabd3beadc4beadf3ce2d726d1c921cdc321d9cf8ee8e4484d4e00080c041d2201181d00181d00181d01191e011a1f011a1f011c21021d22031e2404212705242a07262e092a310b2d350d313a113741143e491944501d4b57225460295c6a306474376e7e3e7687447d8e498497508a9e548fa25893a65a95a95d97ab629cb168a3b773adc170abbf6ea7bb72abbf77afc37eb7ca",
        "8ac1d58cc0d58fc3d789bfd38cc0d38fc2d498cadca5d5e6addaebb1ddeeaddaebaddaebb0dcecb2dcedb8e2f1bfe7f5bde5f4b5dfefb0dcecacdaebacd9eaa4d3e4a3d1e4a4d2e4a9d6e8a5d4e695c7da8abed283b8cc81b7cb82b8cb85bbcd7cb4c673acbe6aa4b6649eb1619baf5f99ac5994a75590a24c8799437d8d3e7686366e7d326a772e65732b6170285e6a24596520525e1c4c5717465113404b103c450e37400b333b0a2f37082c34062a3105272d03232a022127021f24011d23011c21011c20011b20011c20011c21001c20011c21011d22001e23001f2300202400222600242801262a00282c012a2e012e3101323500373a013b3e01404201474a014b4c014e4f015154014f51015254015556015a5a026061016a6b027b7b028484038786039290039b99028a89018a89018c8b019492029b9704bbb800b7b307cec910d9d319dbd403cdc60ad4cf038686017070016f6f016665015e5e01595a015555015151014d4e01494b014243013d3f003a3c003638003435003133",
        "dfeaf3e1ebf4e4ecf5e5edf5e3ecf3e1e9f1dae4ece3ecf4b7c3c955717c58747f4f6b774a667244616d43606c425f6b42606c4664704263716c8b98e8f7fedcf0fcfafbfbffffffcfd5d71731390320260d5e63075055044a4e015556015555015959015e5c01625e006462015a57015e5a026460026964026f6a02777202817a028d86039b9301b3a70fd5c73be2d531ded21dccc314c3ba19d6cb83e3de40454700090d041e2300181d00181d01191d01191e011a1f011a20011b21021c21021d23031f2604232906252c0828300a2c340c2f380e343d12394316404b1946521e4d592356632a5f6d3168773770813d7687437d904884964d899c508ca0548fa35691a45a94a85f9aae67a2b76ea9bd68a2b669a4b86da8bc72acc07eb7ca86bdd188bdd287bdd181bacd85bbce89bed194c7da9fd1e3a5d6e7a9d8e9a6d5e6a7d5e6a9d7e8aad7e9b0dceeb8e2f2b6e1f1addbeba9d8e8a5d5e6a5d4e59ecfe09cccdd9bccdd9fd0e19fd0e292c6d884bbce7eb5c87bb2c57bb2c67db5c7",
        "7ab2c46fa8bb67a1b3609bad5c96a95a95a85591a4518d9f4a8698427d8c3b7585346d7c2f67742c6371285f6c265c682358641f525f1c4d5818485314424c113c450e37400b333c093038082d35062a3205282f04252b022228022026011e24011d22011c22011c21001c20011c21011c21011d21011e22011e23001f2300202400222600232700262901282b012b2e012e3101323500383a013b3e014144014547014749014c4e014a4c014e4f015153015657015d5e016566017474027f7f028382038e8d039a99028e8d018b89028d8c019897019f9d06bdba00c0bc09d2cb16e5de29eae412e4dd16e6df12afaf007e7e027f7e017574016a6a01656402605f015b5b015757015253014b4c014445013f41003c3d00383a003537003334e9f1f8eaf1f9edf3f9ecf3f8ecf2f7e7eff5e4edf5dee4e96c838d5b778157747e506c7847637044626e42606b425f6b43616d496773466a7b7a98a6f0fbffe8f4f9ffffffd5dadc1c3840022026115c610d5358094247025155015253015555",
        "015958015e5b016664005c5b015753015e5b02615d026763026f6a02787202847e02908803a39a00c2b423d8ca2ddbcf14cbc105bdb516d7cc89e1da373c3e000a0e041e2301181d01181e00181e01191e011a1f011b20011b21011c21021d23031e2404212705242b08272f0a2a320b2e360d323a10363f133c4616434e1a49541f505c2458652c6170326a7a3771813c7788417d904682954a87994d8a9c4f8c9f528ea15893a65d98ac66a1b565a1b4629eb164a0b468a4b86faabd7cb6ca81b8cc83bace7eb7cb7ab5c87eb7ca84bace91c5d89acddf9fd1e3a1d3e59ed0e1a1d1e2a2d3e3a4d3e4a9d8e9b1ddeeb0ddeca5d6e6a1d2e39fd0e09fd0e098cbdc94c6d893c7d895c9db97cbdd90c4d680b7cb7bb2c577afc175aec075aec075aec16ca5b7639eb15c98aa5893a55490a2508e9f4c899a488495417d8c3a7484336d7b2d657329606e265d69245a652257631e525e1b4e5917495413434d103d470e38410b343c093139082d36062b3204282f04262c032329022127021f25",
        "011e23011d22011c21001c21001c21011d22011d22001d22011e23001f2301202400222600242800252901282c002b2f012e3201333601383a013c3f01414301424401474801464701484a014d4e015152015858016161016e6e027979027f7c02888602959402918f018b8a028f8e029c9a01a3a105bfbc02c9c405d4d029eee937f1ed33f3ef26f4ef32d8d5009897029290018685017a79017472026c6b016766016362015c5c015454014d4d014748014244003d3f00393a013638013536eff6fcf2f7fdf4f9fdf4f8fcf2f6faebf1f7f7fafe94a5ac5c7782617b8556727d4c697547647144626e43616d42616c45636f4d6c7a4b718288a5b1f8fefeffffffd7dbdc213b42011f2618585d12565a0d3e4407484e015052015152015555025c5902635f01686501524f015955015c5902625e02676302706c027d7502888003978e00b0a50bc7ba24d8ca13cabe00bbb114dbcf8adfdb38373a000a0f041e2200181d00191e01191d01191d011a1f001a1f011b20011c21011d22031e24",
        "041f2604232807252d0929310a2c340c30380e343d113942133f491745501b4b571f535f255a682c6373326c7b3671813b7688407b8e4480934784964a87994c899a508c9f5590a45a96aa609cb05d99ad5d99ad5f9baf64a0b46da9bc78b2c67ab3c67db6c976b2c576b1c579b3c680b7cc8dc3d595c9db9acddf9acddf98cbde99ccde9bcede9ecfe0a3d3e4aad8e9a9d8e99fd1e29acdde98ccdc98ccdc92c7d88bc0d28cc1d38dc2d591c5d78cc1d37eb5c877afc172abbd6ea9bb6da7ba6da8ba69a4b6619cae5a96a85591a34f8c9d4c8a9b488597458292417c8c3a7584326d7a2d6572285f6c255b672258632055611e525e1b4d5918495413444f103f490e39430b353e09323a072e37062c3305292f04272d03252b022228022026011f25011e23001d22011c22011c21001c21001d22011d23011e23001f2300212500222700242800262a01282c002b2f012f32013336013739013b3e013c3f004144004244014345014749014c4d015354025c5c01676701727102787502827f",
        "028e8d018f8f018988028f8f029a9901a6a404bebc03cdc800d5cf2af2ef4cf8f550f8f63ef9f660f4f20bbcb901a6a4029a98018a89018483017a78017472016e6d016565015c5c015555014f4f01494a014345003d40003a3c003738003436f7fcfef9fcfefafdfefbfdfef4f8fbfeffffc8d0d4647d8868818d5d7884506d794b687447657144636f44626e45646f49687550717f50768794afbaffffffd7dbdc24394000181e2555591e565c0e3e440d4349044b4f015051015252015756025c5a026e6b01585601504e015854015e5a02635f026a6502756f018078028e8502a19802b4a915d1c511c9bd00b6aa14dacc80dbd5323135000b10031d2200171c00181d00181e00181e01191e011a1f011b20011b21011c22011e24031f2604222705242b07272f092a320a2e350d323a0f363f113b4514414c1847511b4e5a205562265d6b2d6675316b7b3571823a76863e7a8c427e904581944783964986984d8b9d538fa25996a95896a95693a65895a85c99ac619eb16ca8bc72adc1",
        "73aec274b0c371adbf73aec176b0c27cb5c888c0d28ec5d794c9db94c8da91c7d792c8d994c9db98cbdd9ecfe1a5d5e5a4d5e599ccdd94c8da91c7d891c7d88dc3d485bccd84bbcd85bccf8ac0d289becf7cb3c573abbd6ca7b967a3b567a2b566a1b465a1b45f9aac5894a6508e9f4b8999488595458394427f8f3e7b8b387382316b792c6471275e6b2359661f56621e535f1d515d1a4d5917495413454f11404a0e3b450b363f09323a072f37062c3304293004272d03252b032329022128012025011f24011e24011d22001c22011d21001d21001d22011e23001f2401212500222700242801262a01282c012b2f012f3201323501373a01393c013c3f013e40013f40014345014748014d4e025757026161026a6a026f6e027a77018583018a8a018786018e8d02989701a6a503bcb905d3cf02d8d11df1ec5bfcfc69fbfb5cfbfb82fcfb27e1dd00c0bc03b1af019f9c009492018a89018481017d7b017070016464015c5c015556014f4f00494a014244013e4000393c01383c012c2f",
        "fdfdfdfdfdfdfefefefdfdfdfdfefef0f2f27f939c6f8792657f8c55717e506e7a4b69754866714665714665714a69754b6b78567886486f80b1c4cde4e5e6253c4300161d2f5052305c60103f441042480a454a024f50025051015454015856016865016b68014a49015351015754015d5a01666102706a01797201857e02998f00a59908c3b710cec000b4a91edcd189d8d2282b2e000c11031d2100181c00181d00181d00191e01191e00191e011a20011c21011c22011d23011f2403212704232905252c082830092b330b2f370d333c103741113c4714434d1849541d505c21576528606e2d6675316b7b3571813975853c79893f7b8c427e904480924784964b899b508ea05592a5508ea1518ea05492a45a97aa609eb16aa7ba6ba8bb6daabd6daabd6ba9bb6faabd71acbf77b2c584bdcf89bfd28fc5d78fc4d68bc3d48cc4d48ec5d593c7d999cbdda0d2e29ed1e194c7d98ec3d58ac2d389c1d287c0d17fb8ca7eb7c980b7c984bbcd84bacb7ab2c46fa8ba68a3b5639eb0629daf",
        "609daf619db05c98aa5491a24d8a9b4886964582914280903e7c8c3c7988367280316b782b6371255d692159641d54601c515d1b4f5b194d5916495413455011414a0f3c450c37400a333b073037062c34042a3103272e03262c02242a022329012127011f25011f24001e23011e23011d22011e22001e22001f2401202501212501222601242801262a01292d002c30012e3201323601353801383b013a3d013c3e013f41004345014748014f4f015b5a016565026868017070017c7c01858501808101888701949201a4a203b6b305d3d002dad515f1eb5cfcfc82fcfe80fdfda8fdfe63f8f600e0da05cbc702b6b301a8a5009d9a019692018c89017d7b017170016564015c5c015455004e4e014849004344003d3e003c4001323600272bfefdfdfefdfdfdfdfefcfcfdffffffa4b3ba748b966d86925d788556737f516f7b4c6a764a68744966734c6b784d6c7a5474815073816c90a3bdcbd234484c001a22395353446564123f441344490f4247064b4f024f50025152015655025e5c",
        "017d7a01504e014d4b015250015955015d5a01686402746e027f79019088029d9302b1a50acec100baaa27e1d790d6d527292c000d12031b2000171b01181d01181d00181d00191e00191e011a1f011b20011c21011d23021f2402202503222805242a06262e082a320a2d340c31390e353e0f3943123e4815454f194b571e525e235a682961702c6574306a79346f7f3673843976873b78893e7a8b407d8e4581944986984f8c9f4f8c9f4b899b4d8a9c518ea05794a65f9db065a4b765a3b669a6ba66a4b766a4b76aa7b96da9bb75b0c37fb9cb83bccf8bc1d389c0d286bed087c0d189c2d18ec4d593c7d89bcede9accdd8ec3d588bfd082bbcd81bbcd80bbcc7ab4c778b2c479b3c47db6c77db5c775afc26aa4b6649fb05f9bac5d99aa5d99aa5c98a95996a8518e9f4b8899468393417f8f3d7c8c3a798937758434707e2e6977296471245c692056621c535e1a4f5b184d58174b56164a5413455011414b0e3d470b38420a343d083139062e35042a3203282f03272d02252b02242a",
        "012228012126012025011f24011e23011e22011e23011e23011f2400202501212601222601242801262a01292d002b2f012f3201323601343800363a00373a013b3e013f4101434501484a015152015c5d016162016968017272017d7d017d7d028382028d8b029f9c01afac04cbc803d8d30feee851fafa88fbfda0fcfdc3fdfdbdfdfe07faf802e6e003cbc601bbb801b1ae01a5a3029895018684017b7a017170016564005b5b015354014c4d004648014142003f4001383c01282d00272bfdfdfdfdfdfefcfcfcffffffd2dadd78919d748d9a617d8b5b7985557380516f7c4e6b784c69764e6c784f6d7b5472805372816a8c9cb3c6d030434700161e4455515a6e671640451844491242470b464a034e51024e4f02545402585603797501696601474601514f015552015c59016360016d68017a7401898402968e02a19806c4b700beae30e4da87d0ce202224000f13031b1f01171b00181c01181d00181d01191d011a1e011b1f011b20011c22011d22021f24022025022127042329",
        "05252d072830082c330a2e370c323b0d373f0f3b4412404a1547511b4e5a205461255c6a28606f2c65742f6979326d7e3470823573843875873b77883d7a8a427e914785974b899c4886974886974b88994d8c9e5392a45b9cae5f9fb261a0b363a3b65f9eb161a1b363a2b467a5b771afc17ab6c87eb9ca85bece83bdcd81bacc85bdce85becf8ac1d28fc4d599cbdb97cadb89bfd183bccc7eb8c97bb6c87bb7c876b1c373aec073aebf75afc176afc170abbd67a2b4609cac5b98a85795a55594a45592a35592a34f8c9d4886964280903c7c8b387887377685347281316f7d2c687628626f225c691e56611b515c184d59164b5616495415485313465110424c0e3d470b3a430a363f08323b062e36042b3303293002272d02252c02242a012329012127012026012025001f24001e23011e23011e23011f2400202400212601232700242800272a00282d002b2f012f3201313501343701343800373a013b3e014042014345014b4d015557015a5b016161016c6c027576027474017c7c",
        "02868502979502a7a303c1be04d1cd07eae33dfaf785fbfdadfdfdd4fefef6fefe7afdfe0ffbf901e8e102d2cd02c5c102b5b101a19d01908d018380027a77026d6b016362015959015052004a4c004446004041013e41002c3000282c002629fefdfdfbfcfdfcfdfef5f6f78fa4ae76929f698694627f8c5b798655738053717d516e7b526e7b53717d557380557482668796b5c5cd38484c00182048544e717b701d42461d464a174448124247074d50014f51015051025756026c6901817d014746014f4d01524f01585501615e016b6601756f01857e01938b029c9206baac00c2b03de7dd91cbcb171d1f000e13031a1e00161b00171c01171c01181d01191d01191d011a1f011b20011c21011d22011e24021f2502202703222805252b06272f072a32092d350a30380d353d0e3941103d4614424c1749531d505c215765245b69275f6d2a64732e6877306b7b326e7f3470823673843874843b78883f7c8d4583944583954381914583944886974b8a9b5190a25899ab5a9bad5e9eb0",
        "5e9eb15b9bad5c9cad5e9daf63a2b46fadbf76b2c47ab6c77fbbcb7eb9c97eb8c882bbca83bccb88c0cf8dc1d298cada95c9da85becf7fbac97ab5c677b3c477b2c472adbf6faabb6ea9ba6ea9bb6faabc6ba6b964a0b35d99ab5695a55391a2508f9f4f8d9d4f8d9e4c8b9b4584943f7e8d38788735758334728131707f2d6c7a2b687627616e215c681d566119505b174d58154b5514485314475213465111434d0e3e480c3b440b384008343b063037042c3403293002272e01262c02242a012329012328012127012126012024011f23011e23011f2400202401202401222500232700252900262b00292d012c2f012e3100303301323501343701373a013b3e013f41014547014f5101545501595a016262026f6f027070027373027d7c028e8c029d9a02b5b103c8c403dfd928f8f276fbfca9fdfde0fdfdfffdfed1fefe6afdfe1dfcfb00f0ec02d9d602c2bf01aca7019b96018987017e7c02726f026867015e5e015455004e5000494a00434401444701323500292d01272b002427",
        "fbfcfdf3f7fcffffffb5c2c87993a17591a06a8796617f8d5b798657758255728055727f5875825a77845a7885658492b2c5cf435356031e24535b508887772545482146491c45491642460e464a035354015151015657015f5f028b8801595801464501514e015452015c5a01666102716b01807a018f8602998f04b2a500c6b347ebe191c2c413191d00101403191d00161a00171c01171c01171c01181d01191d01191e011a1f011b20011b20021d22021e2402202603212704232a05252c062830082b33092f370b32390d363e0f3b44123f4914454f194b561e525f215765225a68265f6c2963712b66752e6978306c7b326e7f3470803672833976863c7a8b407f903e7c8c3f7d8d4180914584954987974f8ea05595a75797a95a9bac5899ab5696a75797a9599aab609fb16cabbc71aec077b4c57bb7c879b6c77ab5c67eb8c880b9c886bdcc8abfd098c9da95c9d883bdcd7cb8c877b4c473b0c073afc06eaabb69a6b668a5b668a4b66aa6b767a4b5639fb15a98a95392a3508e9e",
        "4c8b9a4988984988984888984282923c7b8b377685337381306f7e2e6d7c2b697728667425616e205c671c566118505b164c57154a541348531347521145500f434d0d40490c3c450a384109343c063038042c34032a3102272e01262c01252b01252a012329012228012126012025011f25012024011f24001f2401212500222601232700252900272b01292d002a2e002d30002d3100303301333601373a013a3c013f41014749014c4e015253015959026465026868016c6b02747302828002929003a7a303bbb702cec910eee859faf894fbfcd2fefdfffdfdf9fdfda7fdfe5cfdfe13fafa00e9e402cec902b7b301a4a001908e018280017674026c6a026362015858015252004d4e00454600464900393e002a2d01282c002529002327f0f5faf8fcffdde3e8829ba97c96a6718e9e6a879762808f5d7a895977855976845b78855f7c89607c89688492b0c2cb495a5e0b2123676657a89f85364d4c27474920464a194448144247094e51025455015655015e5d017b7a017f7a014341",
        "01504e015350015a5701615e016d68027d77028d8503998f04aba000bcab41ece389b7b80e111500121603191d01151900161b01171b01171c01181c01191d01191e01191e011a1f011b20011c22021e23021f2503212703232903242b05262e062a30072c340930380b333b0d3840103c4512414b1647511a4c581e5360205765225a67245d6b27606f2964732c68772e6a79306c7b316e7e3371813673833b78893b798a3978873c7a8b3f7d8d4282924685964d8d9f5191a35495a75596a85394a65292a35394a45797a95e9eaf69a8ba6eabbd73b0c176b4c475b2c376b2c17bb6c47eb7c685bcca8cc0ce9eccd99bcad785bdcb7bb7c674b1c070acbc6facbc6ba8b865a3b363a1b1639fb165a2b462a0b15f9dad5697a64f8f9f4b8a9b4888974485944484934384943f808f39798835748330707e2d6d7b2b6a7829677526637123606d205b661c566118505b154c5613495212475111464f10444e0f424c0d40490c3d460a394208353e063139052e35032b3202282f02272d02252c",
        "01252b01242901232901232801212701212601202400202401212501222600222600242701252901272b00292d012a2e012b2f012d30013034013436013639013a3d014245014648014b4d015152015d5d016161016262016a6a02767502848202949103adaa03bbb605dbd526f4ee69fbf99ffcfde5fdfefffefec8fdfe80fdfd25fbfd00eeec02d5d102beba02aca8019997018785017b7901716e016765015c5b01555501505000494900494a004246002b3001292e01262a002428002226ecf3faf5f9fb9bb1be809cad7995a5718d9e6987976381915f7c8b5d7a895e7b8864808d68838f6c8692b9c7cf5d6a6d1b2825726a54c6b1904b5852314b4a294b4d1e474b18444910494e04555702555502605e026c6a029791005350014d4c01535101595701605e016c67017a73028a82039e9304b4a700b8a74beae57fafb00a0d0f00121702181d00161a00161b00171c00171b01171c01181c00191d011a1e011b20011b20011c21011d22011e2302202503222804242a04252c06282f",
        "062b32082d350931390b353e0d3942103d4713434d1748531b4e5a1d515e1f5563215966235c69255e6d2863712a66752b68772d69792e6b7a316e7e3472813875863774853776863a79883d7b8a3f7e8d448494498a9b4d8d9f5090a25091a24d8ea04e8fa05192a15595a55b9cac66a5b66aa8b970aebe73b0c072afbe74b0be79b3c17db6c486bccb90c3d0a7d1dda2ced989becb7db7c573afbe6dabba6ba9b967a6b562a0af609eae609cad619eaf5e9cac5999a85293a24a8c9b47879844859541829140808f3e7f8e3c7d8c3776853272812e6e7c2b6b7829677427657224616e215e6b1f5a661c556018515c154c5613485211465010454e0f434c0e414a0c3f490a3d46093a4208373f06333b052f37032c33032a3102282f02262d01252b01252a01242901232901222701222600212600212601222601222701232801242801262a00272b00292d012a2e012b2f012d30013034013336013639013c40014144014648014b4c015354015b5b015c5d016161016a69017876028581",
        "029b9903a9a605c3bd07e2db28f4ed6bfcfaa6fcfdf9fdfec3fdfe86fdfd33fcfd00f3f102dad501c1be01afac02a09d018c8a017e7c017572016a68015f5e015757015251014c4b014a4a014a4c003035012b2f01282c002529002327002025f4f9ffc1cfd87e9cae839fb07794a4718d9e6a889865839363808f637f8d68828f6f88956e8895bcc9d07580813d3e328d7d60dec7a56564563b4d4a324e4e254a4b1e4a4d15474b0a5456035756025e5d02646203968e027c77014646015553025957015f5d01696601787302888003a09605b5a700bba853efe780a8ab060b0e00131802181c00151a01161a00161c01171c01181c01181d01181d01191e011a1f011b20011b21011c21011d22011f2402212603222903242b05262d06282f062b33092f370b323b0b363f0d3a43103f4913444f174954194e5a1c515d1d53601f5764225a68245d6b25606e2763712865742966762c69772f6c7b3370803572823372803574823877853979873c7c8b428292458697498a9a4a8b9b4a8c9c",
        "488b9a4a8d9d4f90a05494a35a9baa63a2b266a6b66dacbb71afbd70acba72aeba78b2bf7cb6c38cbecb98c8d4c1e1e9bbdbe28bc0cc7fb8c574b0bd6caab869a7b664a4b25f9dac5c9aaa5c99a85c9baa5b9aa95595a44f8fa04788984284944081913d7f8e3c7d8c3b7c8a39798834748330707e2c6d7a29687626647125637022606d205d691e5b671c566017515b154d5712485210464f0f444e0e424c0d404a0b3f480a3d46093b4408384006343c053037032e35032c32022a3002272e01262c01252b01242a01232901232801232700222701212701222701232700242801252901262a01272b01282c00292d002a2f012d3101303301323501373a013b3f013f42014446014b4d015253015455015a5b016060016b6b02777501898701979502aaa605cbc505e3db2ff5ef6efcfbd7fdfdc1fcfe5bfcfd2ffcfb00f3f002ddd801c3bf00afad02a19e02908d01807d007674016b69016160015a5a015353014d4d014949014e5001373b002a2f002a2e01272a012327002125001f23",
        "e3ebf08ca8ba85a2b5809daf7793a6718fa06d8a9b6986966986956d8896778f9c708b99bac6cf888e8f5c4e37b4956df0dcbd877b664f554c425652304e4f254c4f19484b0e4d50045859025b5a01666403807c02a19a014e4e015654015a5701615d026a6501756e01847c03a39703b3a600b9a653f2e9789d9f02070900141a02161b00151a00161a00161b00171b00171c00181c01181d01191e001a1e011a1f011b20011b20011d21021e23021f2502212703222903242b05272e062931072d340930380b343c0c38400e3b4511404a134550164954184c571a4f5b1b515e1e5561205865225c69235e6c25616f2763712865732a67752d6a7a316f7f306f7d316f7d3271803474823676853b7b8a408090428493438695458797458897458897488b994b8d9c50919f5899a85fa0af65a4b36cabb870adba6eabb871acb877b1bc7fb7c293c3cea6d2dde6f5f9e4f1f392c5d083bac675afbc6ca8b567a6b364a2b05c9aaa5898a65796a55797a55797a65192a14d8e9d458796408190",
        "3d7e8d397b8a387a883879873678863374822e6f7d2a6b7827677424647023616d22606c1f5d681e5a661c576117515b154d571349530f464f0e444d0d424b0c404a0a3e470a3d46093b4408384106363e053139042f37032d33022a3102282f02272d02262c01252a01242901232900232800232700222801232801232800242800252a00262a00272c01282c00292d002b2e012d3001303401343701373a003b3e003f41014346014c4e014d4f015152015858016263026a6a01787901888601949103b2af04ccc506e4dc3df9f69ffcfcc3fcfd28fcfa0cf8f400eae603d8d302c7c001b2ae01a19f01918d01817f017875016c6a016260015c5a015554014f4f004a4a014e4f014245002b30002b2f01282c002529012226001f24001d22a4bdcc85a4b987a4b67f9caf7896a97391a3718e9f6f8b9b718d9d7d96a477919fbfcbd2a2a29f7e623cd6a76ff9ebd2aa90706f66535b635a3f55532b4e501e4a4d14474b09565a035e5e026865026f6c03aca5026c6901504e015d5a02625f",
        "026a6601777001857c03a69c03b8a900bdab5ff8f070939400020501151a01161b00141901151a00151b00161b00171b01181c00181d00181d01191e01191f001a20011b21011c21011d22001e2401202602222803242a04252c06282f072a32082d360a31390b353e0c39420f3d4611414b134550154853164a56184e591b505c1d535f1f5663215a67225d6924606d26616f2764722966742b69782d6c7b2c6b792e6c7a306f7d327381347583397a893d7f8e3e81903f8291418593428594428694458896488b984c8f9c5597a55d9dab63a2b069a8b56eabb76faab571abb677b0ba81b6c096c5cfb9dce5f5f9fbf0f4f7a9d2d983bac477b0bb6da7b466a3b063a0ad5a99a65696a35494a15393a15294a24e8f9e4a8c9b4385943e7f8e3a7c8936798635778434758433758231717f2c6d7b28697726667223636f22606c215f6b1f5d691d5a651a576217525c144d57124a540e46500d444d0c424a0b40490a3e47093d46093b4408394207363f05333b043038032e35022c32022a30",
        "02282e01272d01252b01252901242900242900232800242901242901242900252a00252a01262b01272c01282d012a2e012c2f012e3201313500343701373a013c3e013f4101464802494b014c4e015051015859026161026c6c027a7a018481019a9703b3b101cbc412eae25afbfbc8fcfd26f5f000eee603ddd703cdc803beb902afa902a09e01908d01807d017775016e6b016462005c5b015655004f4f004b4c004a4c01484c012f33012b3001292d01262a002428012125001f23001d218dabc08caabe86a3b67f9cb07b99ad7895a87793a57591a27f99a97d96a6bfcdd6b5b5b2987a50f4c685fff9e7dbb585937652726d5d4859542f5050234c4f19494c0f4d51066061026765016f6c039a9402978f014b49015d5b02625f026a6501777101847d05a89e03bdaf00c0af69faf4728a8d00020701151a01151900141900151901151a00161a00161b00171c00181c00171d00181d01191e001a1f011a20011c21011c22011d23011f2502212602222803242a04272e062931072c34",
        "082f370a323a0a363f0c3a430f3d4710414c12444f134651154954174c581a4f5b1b515e1e55621f5864215b67245e6b24606e2763702866732b69762b6a772a69762c6a782d6e7b30717f3374823779873b7d8b3d7f8e3e808f3f82913f82914083914285934588964a8d9b5496a45b9ba8609fad67a5b16da9b470aab472abb57ab0b986b8c199c5cfd7eaeffcfbfbc8d8e2cde2e883b9c37ab1bc6ea8b367a3ae63a0ab5a98a455939f52919e50919f4f919e4b8d9b4789984184923c7d8b377a8733768331738130717f2f717e2e6f7d2b6b7926687424657123626e21606c205f6a1e5e691c5b661a586116535d145059124b540e47500d444e0b424b0a40480a3e47093d46093b4407394206373f05353d04323a032f36022d34022b3102292f01272d01262c00252a00242a01252a01252a01252a01252a01252a01262b01262a00272b01282c01292d012a2f012c30012e3200313500343700373a013b3e014043014446014648014a4c025152015758026161026e6d027675018784",
        "029e9c02b3af06cec61bf2ec9cfdfe4eebe600d9d207c9c502bfbb02b4b001a4a1019996028b89017d7a017573016c6a016362005c5c015555015050004c4d004648014c4f013338012c30012a2e01272b002428002227002024001e22001d2191afc38caabe87a5b8819fb27e9bae7c9aad7b98ab819cad7d98a9bdcbd6bbbebb907349f9cd8efffffffbe2b6bd925e79715f4e5b55345151264d4e1d4b4f144a4e095c5e026564026f6c03878205b6ae005c59015855026460026a6502776f01837c05a69c02beae00c3b366faf35c7d7f00010602161b01151900141800141901151a01161b00161b00171c00181c00181d00181d00191e011a1f011a20011b20011c21011d22011e2402202601212602222803252b04272f062a32072d34082f3709323b0a363f0c3a430e3d4710414b12434f134651144853164b56174e591a505c1b535e1e5864215e6a19586525626e2765712866732a68752a68752968752a69762c6c792e707d327380357885387b893b7e8d3b7e8d3d808f3c7f8e",
        "3e818f408491438693498c995295a15a9ba7609fab66a5af6fa9b273abb476adb581b3bb8cbbc2a7cdd4f8fbfcffffffb1c7d4d7e2ea9fc9d178b0ba72abb46aa4ae659fa95a97a254929d50909c4e909b4b8e9b488a984487953f8290387c883477843073802e717e2d6f7c2c6e7b2c6d7b2a6b7826677323646f21616d1f606b1f5f6a1d5e681b5c661a5a631a58610d4d560f4d570f4a550d454e0b424b0a40480a3e47083c45083b4307394206374006353d05333b033138022f35022d33022a3001282e01272d01262b01252b01252b01262b01262b01262b01262b00262b01272b01272b01282d00292d012a2f012c31012f3300313400343701373a003b3e013f4101404201434601494b014f50015758026363016b6a027875028f8c02a19e04b4b000dad253fcf86de8e700beb906b3b002aeab02a8a5029997018f8c028683017876017270016967016160015b5b015454014f4f004c4d004546015052014042012c30012b2f01282c012529002227002025001e23001d22001c21",
        "91afc48eacc189a7bb84a2b6819fb2809eb184a1b37d9aacb8c8d4bcc2c5705d43d19f63fffae7fde5bbc9a06b7f73605660573c55532c4f4f214c4f184a4d105456056967036e6b02827c05b8ad038c8400534f016560026a6502797101847d04a69c02c0b002caba6efcf84f737400000403171c01141800141800141800151a01161a00161b00161b01171c01181d00181d01191e01191e011a1f001b20011b21011c21011e23011f2401202601222702232a03252c05282f062a32072d3508303909333c0a37400c3a440d3d470e3f4911424d12444f134751144953164c58184f5a1a525d1a55612563704479821d616c2465712c69752967742867732967742a69752b6c782d6f7b31727e347683377a87387d8a387d8a397e8b3a7d8a3c7f8c3e8390428592488c9851949f5999a461a0aa67a4ae72aab27aaeb57eb0b68cbabf92bec4d3e5e9fffffffefefeb3c7d2b0c5d4c7dde47cb2bb75acb46ca5ae68a1aa5c97a155929d50909a4c8e99488b974588954084913c808d367a86",
        "3275812e717d2c6f7c2b6d7a2b6b782a6a78296a7725677323646f21626d20606a1e5f691d5f691f606a1b5d6607515b326b7529636d0a48520d464f0b424b0a41490a3e47093c44083b43073a4106384005363e05343c03323a033037022e34022c32022a3001282e01272d01272c01262c00262c01272c01272c01272c00272b01272c00282c00282d00292e002a2f012c31012f3301313500343701383a003b3d003c3f013f41004446004749014e50015858016060016a68027e7c03918e03a19c02c0ba12ece572efee08acaa03a09e029c9b019a98008f8d018483017f7c017572016d6b016664015e5d015959005453014f4f004b4c004546014d4e014c4f012e32012d3001282c01262a012328012125001f23001d22001c21011b2093b2c790aec38caabe87a6ba85a4b788a6b97f9eb2b6c9d5bfc7ca4e4b40926e45f1dfc1e2c49abe91598978615e645a425754315150264d4f1c4c50144b4e0a6464046d6a037f7a05a29b05bdb3005c57016661026b6602777102867e05a79d",
        "01c0b102cdbd6ffbf651696b00000503171d01141800131800141800151900151a01161a00161b00161c01171b01181c00181d01191e00191f001a1f001b20011c21011c22011e23011f2501202602222802242a03262c042830062b33072e3608313909343c0a37400c3a440d3c460e3e4810404b11434d124550134852144a56174d5918505c1b5560175561527e8788a9b03575811c616e2d6c772c6a762968752a6a762b6c782d6e7b30717d327481357886367b87367a87377c88387b883b7e8a3c818d408490478c9750939e5697a15f9ea869a5ad75abb183b1b689b7b994bdc0b1ced1fafcfcfbfcfefffefeb5c8d297b3c4c8d9e29fc6cc76acb374a9af6da4aa5f99a158949d51919a4a8d974588934386923d818e3a7d8a34788430737f2d707c2b6e7a296b7728697628687527687525667323646f21626d1f606a21616c22636d10596317626d76a2a8688e950e4c550e4a530c464f0b434c0a4149093e46083d45073b4306394206384005363e04343c03323b033138022f36",
        "022d33022b31022a3001292e01282e01282e01272d01272d01272c00272c01272c01272c00282c00282d00292e002b2f012d31012f3301313601343701373a01393c013b3e013f42014245014849015050015757015e5d026c6b02828103908b04a6a100ccc754edeb1da9a8008e8b028e8c018a89018482017a79017574016f6d016766016361005c5b015756015051004d4e00494b004647014547015455013135012d31012a2e01262b002428012226002024001e22001c21001b20001a1f97b5ca93b1c690aec28dacbf8eacbf83a3b8b3c8d6c9d2d73f45425b4c36d6c098c4ae8a8870537d725f606359435755345352284f501f4d50184b4f0f585a046f6c037d77018c860cc9c104807b00615c016e6902787101847c05a79b00bfae07d1c572f6f3445a5900000403171d01131800141901131800141901151a00151a00161a00161b00171b00171c00171c00181d01191e001a1e001a1f011b20011c21011d23011e2401202502212602222802242b03262e042830062b33072e36",
        "08313909343c0a373f0b39420c3b440d3d470e3f4910424c11454f124751134953154c5717505b19525d1d57621254605c828ab6c5c872a1aa246e7a2569762f6e7a2d6d792d6e7a2e6f7b2f717d317481337885347985357985367a86377b87387d893b808b40838e468b964e939d5597a05f9da56ba6ac7aadb28fb7b79bbebda2c2c2e2ececfffffffcfdfefbf9f5c7ced1a6bfceaec5d4ccdee387b6b97fafb374a7ab659da25d979e52909a498b9444869040848e3b7f8a387c883377822f727d2c6f7a2a6d78286b7527697426687325687325677224667023656f24656f175e68135e6a6298a2c0d1d48aa7a9084e58104f590f4b530c464f0a434c094149073e47073d44063b43063a4206384005373f04353d03333b033239023037012e35012c33012b3101293001292f012a2e01282d01272c01272c00272c01282d00282c00282d01292d002a2e002b2f012e3201303401313600343801363a01383b013a3d013e41014244014849014e4f015656025f5f02727203817e04948f",
        "00aea929dcd832b5b300797703817f017d7a01787601706e016b6a01676501605e015d5c015a5800565401504f014b4b014748004446003f4101515301393d012c2f002b2f01282c012429012226002025011f24001d22011b20001a2000191f9ab8cd96b5c994b3c796b4c88aabc0aec6d6d1dadf3a484a3d3d33b8a583b5a383625c4e65665b5b60574457543451512a4e50224d501b4d51154e50086969047874018a830ebbb211b8b200615c02726c027a7301877f06a99e00bfac0bd6c87cf2ef3d4d4d00000403171c01131701131800141901151a01151a00151a00161b00161b00161b01171c01171c00181c00181d00191e001a1f001a1f011b20011d21011d23011f2401202501212702232902242b03262d042930052b33072e3608313909343c0a363f0b38400c3a430c3c460e3f480f414b10444d124650134853144b56164f5918515b1a545d1e5a6411515d5e8189c6cccec5dadf5a929c2169762d707c35748031717e2f727e317581347884337783347884357984367a85",
        "377c873b808a3f838e468a944e929a54969e619ea470a8ac81b1b39ebfbbabc2becad9d7fafbfffafbfdfffffff6ebd5a5a29ab7ccdb9ebccecbdbe7bbd3d286b3b180adae6da0a4619a9f52909747889143848e3e838c3a7e88367a853276812e727d2b6f7a296c77276a74266973266873256873256974286c76206770125d6746838bbfd7dadbdedf88a3a70b525c0f515a124f580e4b540c474f0a434c084149063f46063d44053b43053a4205384005373f03353d03343b03333a023138022f36012d34012b31012a3001293001292e01282d01282d01282d00282d00272d00282d01292d01292e012a2f012c30012e32012f3301313500333701343801373a003a3c013d3f014244004749014d4d01555402666502737203817e01979307c0bb23c7c5006e6e01747301706f016c6b016664016160015e5e015959015655015454015251014d4d01494a014547014344003d3e004a4c014245012b30012c2f01282c012529012327012126011f24011d23001c21001a2000191e00191d",
        "9dbcd19bbace9dbbce93b4c9aec7d9dce4e93a4c51253333938873a5977c4b534e4f5a544a5753405552325050284d50224b501c4e51174c4f0e5e6003787604867f06a1971ddad2047b76006f69017b7302887f06aa9f00bfae12ddd17feae6363e3f00020603171c00121701131700141801141901151a00151a00161b00161b01171b00171b00171c01171c00181d01181e00191e011a1f011b21011c21011d22011e23011f2401202601222702242903252b03272d042930052b32062d3607313909343c0a353e0b37400b39420c3c450d3e470f404a10434c11454f134852144a54164c5718505919525b1a545e1b56601f5c676f8c92a7b2b7edf0f1aecbcf4d8a9429727e307481377884357884347884337782357884357983357984377c863b7f883e848d4489924b909754959b619da273a9ac88b5b5aac4becad4cbf4f7f7f5f8fdfcfefffdf6e9fef4df7479768f9da3b7d0e1bcd1e0e7ecefa4c1b88fb4b07ba8a7649b9e52909649899042848d3d818a397e88347983307680",
        "2e737d2b707b296d78276b75266a75286b762b6e78236b7617646f3b7f89a4c3c8f5f7f8b1bcc07f9fa421666e0a4f591150590f4c560e4a530c475009444c084149063f46063e45063c43053a4104394004383f04373e03353d02343b023239023037012e35012c32012b31002a30012a3001292f01292f01292e00282e01282d01282d00292e01292e012b2f002c31012d32012f3301313501323600343801363a01393c003c3f014143004748014b4c025858026867027371028482019c970acac6027374006464016766016262015e5d015a5a015758015354014f50014d4e014c4c01494a014647014344014041013c3d01414301474a002d31002c2f01282b012529012327012125002024001d22001c21001b20001a1e00191e00181ca3c2d6a4c2d69cbcd1b1cbdce8eff344575c142c327173678d87733b4d4d4154523b5150364f502c4c4e264b4f204a4f1c4b50174e5112515506747601838000948c1bd1c711aea5006e67018078018a8006aea100beac1ce2d98de3e12c3131",
        "00040a03171c01121700131701131800141901141901151a00161a01161c01171b00171c00171c01181c00181d00181d01191e00191e011a20011b20001d21011e23011e24011f2501202601222802242a02262c03272e042930052b32062e3607313808333b09343d0a373f0a39410c3b450d3e470e40480f414b11444e124751144953154b55174d5718505918515b1c555e1856613970797b949a6d838ce6e8eaf3f9fa9dc1c6488b952d7885397e8b3a7d89357a85367a85377b85367a84377d853a80883e858d4289904a8f95549499619ca073a9ab8eb9b8b0c8c0eff0ebfffffffbfcfdfcfaf7f6e6cffefcf87a817b445656c1ced5d2e1ede6ecf3e5e6ddb1c2b588b0ac669d9f5492974a8a9041848c3c8189387d863379833077812f757e2c737c2a7079296e772b7079276d771b697439818a95bac0eff5f6f0f1f2778f967c9ba1498288064e5712525b0e4d560d4b540d49520b475008444c074149063f47053e45053c44053b42053a4104384004383f03373e03353c02333a",
        "013138012f36012d33012c32012c31002b30012a3001292f01292f00292e00282d00282e01292e012a2e012b2f002c30012d32002e3301303401323500343701353801383b013c3e014042004647014d4f015c5b02656302767501838102b8b4007e7e015455015f5e015959015657015354015253004f50004a4b014849014647014445004243013f41013d3e003b3c013b3c014548013034002a2e01282b012629012328012226001f24001e23011d22001b20001a1e00191d00181d00171cabc8dca5c4d9b3cee0eef5f951656b09242d54615d7b7b6c30484a344c4e314c4e2c4b4e284a4e23494e1e494f1b494f174c51134c500b656802807d00928c0fb9b026dad0007f7602867d028e8406b4a500c2ae22e8dd8edad925262600060c04171c01121601131701131801141901151a01161a01151a00161a00161c01171c01171d01181c01181d01191e00191e011a1f001a1f011b20001c21001c22011e23011f2501202501212702232902252b03262d04282f042930052b33062e36",
        "06303707323a08343c09353f0a38410b3b430c3d460d3e470e40490f424c11464f124852144953154b55154d57174f5919525c1f596213545e4d7c837b949c5c7986becbd1eaf2f8dbe9eca0c5ca4e919b317b873c808b3f818c3a7e87387d863980873b828a3e868d428a90488f9354949a619da173aaab8cb8b6c7dbd7fffffffdfcfdfffffff1e4d1f9eee2f5f4f0717c7740585b6f8184eaf0f8e3ecf3fffdfde5dfce93b2a968a0a1569497498a8f40838a3c8088377c85347a833279823078802f767e31767e2c737c1e6d7739808993bdc1d9e8ebe1e9efb9c8cc6180897b98a0639599034b5311535c0d4f580d4c550b4a530c49520a475008444c07424a064047063e46043d44053c43043a4103394104394003373f02363e02343b023239013037012e35012d33012c32002b31012b31012a30012a3001292e01292e01292e012a2e002a2f012b30012c30012d32002e33002f3301303500333601353801373a013c3e004042004547005254015b5b016665017271029c99019190",
        "01494b015656015051014f50014d4e014c4d014a4b004647004445004143014041003e40013b3d01393c01393a003538014042013437002a2e00282c012529012328002126012025011f24011d22011c20001a1f00191e00181d00181d00171cabc9dfb4d0e4f1f8fc5e707805232d3f51546c70672c484b2c494d29474c25474c21464c1f474d1d484e1a494f174b50144d520e565a057b7b038b8400a39b2de3dc0eaaa000867d03988e06baaa00c5b335eee78bd0cd1b1d1d00090f03171b00121600131700131801141901151a01161a01161a01161b00151b00161c00171c01181d00181d01191e01191e00191e001a1f011b21011c21011d22011d22001e24011f2501202601222702232902252c03272d04282f042a31042b32052d35062e3607313808333b09353f0b38410c3b430c3c440d3e460e40490e414b10434d114650134953154a54154c55154d5817515b19545d1d5760104f596b90967b959f53707dbecbd2d9e8f0dce6eed8e6eb97bec352929a3a828c40848d42868d",
        "3e848c3e858c3f888e438b91488f9452959a619ea272aaaa8dbbbaf0f7f7fefefefffffff2e9dde5d5c3fcf5f2c2ded6729b9a5770733d5c6199a5a9fdfefffbfcfcfefbf5a9bfb36da3a2589697498b8e40848a3b8187377e86347d84357d85367d85307a82287780438c9391bdc1d8e5e8d8e3ead2e3ebc5d1d555747c708c9481a7ab0c535b0d50590e4f580d4e560c4b550b49520a485108474f08454d07434a054148053f47053e45043d44053c43043b4203394103383f03373e02363d02343a013238013036012e34012d33012c32012c32002b31012b30002a2f012a2f012a2f012a2f002b2f002b30002c30012d32012e33012f3301303501323600343701373a013c3e00404201484a015353015c5c016666037d7b029795014c4f014d4e024b4c01494a014849014748014547014344014042003e41013c3f003a3d00383a01363901353801323501393c00363900292d00292c01262a012427012226012024001e23011d22011c21001b1f001a1f01191e01181d00171c00161b",
        "b3d2e6f8feff6c7d8300202a324a50626d6a2b494d28474d25464c21454b1e444a1c444b1b464d19484e184b50144e53104e53077073048a86009a911bccc42ddad2009084049e9507c1b100cbb945f3ee91c2c2161718000d1303171c00121700131800131800141900141901151a01161b01161b01161b00171b00171c00171c00181d01181d00191e011a1f001a1f011b1f011c22011c22011d22011e23001f2401202601212601222802232a03252c03272d03282f032931042b32052c33062e3607303808333b0a353e0b38400b3a420c3c430b3d450d40480e414a0f434c10454f124851134a53144b54154c56164f5917505a19525b18535d1d59637e9ea463828f617d89edf0f1e4edf2c5d7e2d5e2ead5e3e89bc3c757999f3e8890438991438a91418a90458e934a919554969b61a0a368a7a7c7dfdffffefffdfefef9f7f5cfc1adefdacec5e0d7cef2ee4ab8b4547a7e4f6d723c595cd1d2d2fffffff9fcffdce7e572a6a45a989a4e8f9144888d3e858a3a82883b8389348288",
        "297e854a939897c1c5d4e4e7d9e2e7c8d8dfdde9eef2f5f56e888f5b7b8488a5ac24656d084f571050590d4d550d4c540b4b530a4a5208495107484e06464d07444b064349044047043f46043e45053d44033c43033a41033a4003383f03373e02363c013339023137012f35012e34012d33012d32002c31002b31012a30012a30012a2f002a2f002b2f002b2f012c30012d31012e33012f3300303401323601343801383a013c3e014344014b4c015151015e5f016a68028f8b025556004446014848014547014346014244014143003f40003d3f013b3e013a3d01383b00363801343601333600313401323601373a00292c01282b012529012327012226012024011e23011d22001c21001b20001a1f01191f01191e01181d01171c00161bfeffff839296001f2a243f475666672d4c5124454c23444b1e42491c424919424918444b18464d17494f154c52114f540c5f65028b8b04999106baad47f0ea0fafa302a29606c7b800d1bf5bf8f38cb6b40b0f10000f1503171c011318011418",
        "01141801141900141900151a01151a01161b01161b01171c01171c01171c00181d01191e00191e00191e011a1f001b20011b21011c21011d22011d22011e23011f2501202501212801232902242a02252c03272e042830032a31042b32052c34062e3707313908333b09353d09383f0b3a410c3c430c3d460d40480e414a0f434d11464f114851124953134b54144b55144d57154e58164f591a535b124f5931666f88a4ad5d7e8c7a939ffefdfdfdfcfde3ecf0cad8e3cad7e1c7d9df9cc3c85d9fa4408c91448e924e949852989b51989b569ea0b0d2d3eef4fbecf3f9ffffffc6c3b9cdc0afd0d7cbade0dcffffff26c6bd1c84805c7075466c725d767bf1f3f4e3f1f8e2eef5bad5d65b9e9e4e95964d9295448b9139868b33888d519b9f90bcc0c1d4d9cad7dfcedde3e1eceff3fcfeffffff81969d54767f8aa7ae46797f02495111535c0d4f580d4d550c4c540b4c540a4b53084a5107485007474e05464d06454b054349044148044047043f46043e45033d43033c41033a4003383f",
        "02363c02343a013238013036012f35012e34012d33012c32012b31002b30002a30012b30012b2f002b30002c30012c31012d32012e33012f3401313501333601353800383b013e40014648014b4b015354005c5c017e7c016262013a3c014244014043013f42013d40003c3f013b3d01393c01383a013739013538013436013235013134003033013032013438002a2d00272b002529012327012226012024001e23001d22001c21011c20011b2000191f01191e01181d00171c00171c00161a89969a0728331a3841435b612a4b5221444c21444c1c41491a404818414817424a16454c16484f154b511150560e555906828403989500aea12eeae13fd8d200a89805cfbe00d8c779fcf981a6a5010b0d00111602171b00141901141901141900141a00151a00151a00151a01161b01161b00171b01171c01181c01181d01181d00191e01191f001a1f001a1f011b20011c22011d22011d22011e23011f24011f2501212601222802242a02252b02252c03272f042930042a32042b33052c34",
        "052e3606313808333b09353d09373f0939410c3e460e40480e40490e434c10464e114850114851124953134c55134c55144c56144d57154f58164f5819525a0c4a52567e868ba3ae51748396aab4ffffffffffffffffffdbe8edb7cbd6b5c4cfb7cbd29ac2c466a6a74b9699509b9d78b2b4cde3e4edf5fdd1e4f1eff8ffc1c4c095998fc9c9c093cdc8f1f9fafbffff2dc3bc008b823270716b868d41656c819296dbeaf3bad2e1deeaf3d0e2e47fb5b44d9a993f9191569fa18bbcc0a4c1c7a4bfc9bccfd7e6edf0fbfffff3fcffffffffa8b6bb4b6d787d99a26a91970549520f50580d50580d50580d4f570c4e560b4f560b4e560b4d55094b53084b52074a5107485007484f07484f05464c004046003c42014046023e44033c4203393f02363d02353b013338013137013036002f35012e34012d33012c32012c31012b31012b30012c30002c31002c31012d31012d32012e3300303401323601343701363901393b014041014647014d4d005454016969016b6b01373a013d40013c3f",
        "013c3e013a3d01393b01373a013639003538013437003336013234003033012f32002e31012d30013135012c3000272b01262a012328012226012025011f24011d22001c21001c21011b20011a1f01191e00181d00171c01171c00171b00161a0d2b3416333c38575f274a531d424a1f444c1b414a19414917414915414a15434b14464d134950124e550e5155096e7103989603a59e0ed6cb60f6f010bbac00d3c005e2d193fefd76959500060801131901161b00141801151900151901151a01151a01151a00151a00151a01161b00171b01181c00181c00181d01181d01191d00191e011a1f011a1f001b1f011b20011c22001c22001d23011e23011f2401202501212601222802232a02252c02262d03272e032931042a32042b32052c34052e3607303807333a08363e0a3b430d4149033a4200394108414810464f144b54164d56154c56144c57144e58144e58144e58144e58154f58154f58154f57185259124e5672929a7e98a45c7c8bc0ccd2fffffffcfcfcfdfffff3fdffd9e7ec",
        "b4c7d0a8bac4a8bfc590bec1a6c8caf2f5f7f6f7fce9f0f4eaf2f7c6cfd16c7f7c9ea6a074aca7aae7e7fffffffaffff2be1dc019f91008d8148767864848c3a595f95a6addce9f2dde7ede6edf3f3f7fabad3d28cb9ba91b3b991afb7b0c8d0e7f0f2fffffffffffff6fbfbffffffd3d9dc5f7d866e8d977d9da414545c0a4f570f51590d525a0d52590e535a0d545b0d545b0e545c10555c10555c0e545b095259014c5300464d00434900454c17575b2963680a4a50023f44023c4202393f02373d02353b013439013238013137013036012f35012e34012d33012d32012c32012c31012d31012c31012d31012d32012e32002f33003034013236013438013639013b3e014142014646004f4f015959006d6d003c3e01373a01393c01383b01373a01373a013538013437013336013235013134002f33012f32012e31002d30002b2f002e31012d3001272a01262a012328012226012125002024011f23011e22001c21011c21011b20011a1f00191d00181d01181c01171c00171c00161a",
        "1531392d4f5a264c551c40491d424b1a414a18404a16404a15414a14434c13444d13474f124b520e50560b595f048e8f059e9900c5ba4cf8f14de0d600d1bf13ecdea0faf95f8180000a0b02141a01151a00141800141900151a00141a00141a00151a00151a00161b01161b01161b01171c01181d00181d01181e01191e00191e001a1e001a1f011a1f011b20011c21011c22011d23011e23011e2401202501202601212701222902232a02252c02262d03292f042a30042a31042b33052d33062e3606303807333a09363d0839412c575e5780874f78812e626c0e545c0147510247520a4c570f4f5914515c18545f1a555f1a545f19535d17525c16515b17525a124f5722585f8ca4ac7b95a26c8997dce3e6fffffff9f9f9f9fcfdf3fdffecfaffd3e5efaec1caa5b6bd869598576f726f868d788c926e838973888c7b8e8e7597944ac2be7fffffe0fcfcfefeff45faf700cfc3039788066b67526c7256798157747a60777c657e825b767b405d61697d8399adb6a9c2cad2e7f1effeff",
        "fcfffffcfcfcf8f9fafdfefeeef0f1728b956d8b958da6ae33687002485010545c0f555d11575e125961145d64125e640d5d64085c63025b6200586000575e0459601e6b724e898e7a9ea293b6b6719a9c2b5b60053f45023d43023b4102393f02373e01363d01353b01343a013238013137013036013035012f34012e33012e33012e33012d32012d32002d31012e32002e32012f3301303501323601343801373a003d3f01414201494a014d4e01656501464800323501373a013538013538013437013337013236013235013135013033002e31002d31012c30002b2f012b2e012c2f012c2f00272a002629012428002126012025012025011f23011e22011d22011c21001b20001a1f01191e00191d01181d01181c00171c00161c00161a274d59254d581a40481b424b19404917404a15404914414a13434c12444d11464e114a510f50570c5156077b7e049d9a01b5ab1ae9df77f9f501ddce26efe4adf6f64f747400101304171d00161b00151901151900151a00151a00151a00151a",
        "00161b00161b00161c00171c00171c01171c01181d01191e01191e01191e011a1f011a1f011a20011b20011c22011d22011d22011e23011f24011f2501212601212701222801232a01242a02252c02272e03292f042a31042a31042b33052d34062e36062f3707323a08353c09373e08353d1d4f58599da0a2cdcec4ced2a6c3c77aa8ae508c94357680236a7617646f105d680e59640f586212566115556018565f1d58610f505a45727a95adb76b899786a0adf5f7f8fffffffffffffbfdfdebf6fbdff3fee2f3fed1e3edb2c6d05d73781e3b3f3c5d645a777e6d858a738c8d35a7a544ffff89fffffafbfdfffdfe75fdfb00fffe05c4b900978911636065848a66858c466a712f575d183a3f49676d9dbcc5c8e1eddcf2fedaf2fdecf8fbfdfefeffffffffffffffffff889ea565838d90a8b15d868d024c551058600c555e09585f065d6505646b0769710c747c1b8087328b914f9a9f75adb2a5c9cdd3e6e8eaebecdde1df97cbc5368180003f45003a41013f45023c42023b41023a40",
        "02393e01373d01363c01353a023339013138013137013036023036012f35012f34012f34012e34002e33012e33012e32002f33012f34013135013337013538003a3c013c3e01424401484a015758004f52013035013639013437013336013336013235013135013134013034012f33012e31002c30002b2f002a2e00292d00292d012b2f01272b002529002327002226012126012024011f24011e23001e22001d21011c20011b1f011a1e00191d00181d00181d00171c00171b01171b00161a234b561b41491a414b183f49173f49153f4914404a12414a12434c12464e11484f0f4e550c535909656a049b9b07aea802d6ca76fcf82aeee136f7ecb9edee3c656500191c04191f01171c00151b00161a00161a01161b01151b00161b00161c00161c01171c01171c00181c01181d01181d01191e01191e011a1f011a1f001a20011b20011b20011c21011c22011d22011e23011f2401202501202601212700222701222901232a02242a02252c03272e03292f032a31042b32042c33052d34",
        "062e3606303706323a08343b08363d0a394107363f003942076a6c469f9da7bec0e8e5e9fffffff7ffffdbeff3c2dbdfa4c8cd83b1b76099a141838c276e77165f6910555f12586100414a5f80888fa9b5859fadb2c1c9c6cfd2eceff0ffffffffffffffffffe2f4fccee8f6bedbeec1d9e79fb2b947656a204a4e4e7175537f8107a39926c2b647dcd266fefce7fcfc66fdfd00dfd307bbab049d8d007669556f72416c721e4b4d385d6289a4adabcdd9a8d1e4badef1dcf2fefffffffffffffcfcfcdce4e5b1c4c79eb5ba7e9aa3839da683a0a5064a5108555c0b5e6417686e2f7c82529ca079b9bd9cccd1bddfe2d5edf0e5f7fbf9fffffffffff1f0f1b8bebe72a19c2b908b005b5d003c43054249044047013d43023b42023b41023a4001393f01383e01363c02363b02343a013238013237013237002c32013036002f35013035013035002f34012f3401303400303501313500323601343800383a013b3d013f41014345014d4f015254013337013438013337013336013235013135",
        "013134013134002f33012f32012e31002d2f002b2f012a2e00292d00282c00292d01282c01252a012428002327012226012125001f24001f23011f23001e22011d22011c21001b1f001a1e00191d01181d00181d00171c00161b00161b00151a1b414a1a404a183f48163f49153f49133f4912404911424b12444d124750114a520d52590a575c068f9105aba900cac252f1ed67f9f54cfff7c3e5e62b575a002023041a2001181d00171c01161b00161a01161b01161c01161c00171c01171c01171c00171c01181d01181d01191e01191e01191f01191f001a1f011a20011b21011b21011c21011c22011d23011e23011f24011f2501202601212701212701222802232902242a02242c02262d02282e032930032931042b31042c33052d34062e3607303807323a07343c08353d09373f0a3b430e3e480b394401545a0c85812e828566868fafc0c4eff4f5fffffffffffffffffffffffff4fbfdd8eaf0afcfd683acb55b899232656e10363e829aa49db8c256757f43647052717a708991",
        "a5b5bad8dee0eff7fbe5f9ffd0eafab8d6e6b4d2e1acc7d57e99a23d686f6b91951b7c7600897c009b8b00ebdd61ffff2ee4d5008e75036f60008b792d766d62777b30595d72919a93b5c795b8caa6c9dac6e5f7e1f6ffe5eff1c3cecf8fa5aa5f7d833a5f66355f673d697074959b99afb6285255185459417a8175a6aeb0d2dccfe6f0e6f4fdf9fefffffffffffffffffffff1fafcbacfd0749395497e7d2c978d0d7d7900474e03404804434a023f45013e44023d43023b41023b42023a40023a4001393f02383d01373c01353b02343901343902353a1e4b4f04363b01323701313601313601313601313601323601323701333701343701373901393c003c3f01404201454701525500393d003236013337013236013235013135013134013034012f33012e32012e32012d31012c30002c30002b2f012a2e01292d01292d00262a002429012428002226012126002125002024001e24001e23011e23001d22011c21001b1f001a1f00191e01181d01181d00171c00161b00161b00161a",
        "183f48163e48163e48143f49133f48123f4911414911434c11464f1149520f4f570b515706777b04abaa00bcb629e7e089fbfb89ffffb9d6d71d505100272c041c2200191e01181d00181c01171c00161c01171c01171c01171d01181d01181d00181d01181d01181d01181d01191e01191f01191f011a1f011a20011b20011b20011b22011c22011d22011e23011e24011f2401202501212601212701222801222802242a03242b03262d02272e02292f032a30032a31032b32042c33052e35062f3607303807323a07333b08353d08363e0a39400a3a420b3e460e3d470c464f087575158885296970406d767f9ea2d1dbddfffefffffffffafffff4fcffe4f5fec9e6f3b1d1df8eaebe4768743951574562693f5f6555767f5a7e894e74803d64713e606b59737a839ba1bacad1dfeaf0c8e0eb97bccd96b9ca87a4b075929e79a3a400887a09b49e04ceb03ffef82dd2ba00977c059c890081718295956d8a908eacb787acbb82aabcbbd4e0d5e3eaaec1c677909543646a2c535c2f5b65",
        "3b6a74406d76446c733d6266304e533d575e224a52567f8d98bbcbbcdaebc1e1f2d8edf7effafffcffffffffffe9ecec9cb3b34d7a792b64642a7f7b1a988d046565003d45034249024349023f46013e44013d43023d42023d42023c42013b41023b40023a4002394002383e02383e02383d01383c033b3f2b616203393d01353901343801333801333801333701333701333801343801363901383c013a3d013d41013f42014b4e013f44013135013437013236013235013135013135013134013133003033012f32012e32012d31012d30012c30012b2f012a2e012a2d01282b01262a002529012528012327012226002125012124011f24011f24011e23001d22011c21011b20001a1f001a1e00191d01181d00181d00171c00161b00161b143c46143d47143d48133e48133f4911404911424c11454e114851104d550d52590a616604a6a500b8b211dbd26cf8f7cbffffaccacb0f4b4d002f33031d23001a1f01191e01181d01181d01181d00171d01171c00171c01181d01181d01181d",
        "01181d01181e00191e00191e011a1f011a1f011a20001a1f011b20011c21011c21011c22011d23011d23011e23011f25011f2602202601212702222802232902232a02252b03262c03272d03282e03292f032a31042b32042c33052d34062e35062f36072f3707313908323a08343c08353d08373f093840093a420a3d450c3f470b3943095e6113948e1f77781a545a25626872969ad1d9dafbf7f7fffffffffffffffffff8ffffdef6ffbbdeee88aebd51798332535a28464a30535743646950747d507a83416b72355c643b60695e797f8e9ea2d3e2e8b9d7e798baca6e94a1a1b5c0459b9300cdb201d3b139efe036d0b800cca900bfa44a8679a1aeb27697a094b5c4b4d0ddc9dadf899da05475793259602f59623d687142737a3e71772f5d601f3d3f1c383b2248502d59674f7d8e91bbcdc8e7f7f2fffffdfffffffffffffffff3f2f1d8dbdb92acab3674701155532665642d958e0e857c00464b023b4303444a014147024046013f45013e44023e43023e43023e43023d43023d42",
        "023d42023c42023c42023c41023c41023b40013a3f01393d00333801383d01363a01353a01363a01353a01353a01353a01353a01363a01383b01393c013b3f003e41014548014548013337013438013437013336013236003235013235013235013235003134013033013033002e32002d31012d30012c2f012b2e012a2d01282b01272a012629012528002428012226012226012125012024012024011f23001d22001d21011c20011b20011a1f001a1e00191d00181d00181d00171c00161b133b46133c47133e48123f4812404a11424b11434d104650104b530e535a0c545a08909402bab709cfc64bf5f1cdffff9ebebe034b4d00373c031d23011b20011a1f00191e01191e01191e01181d00181d01181d01181d01171d01181d01181e01191e01191e011a1f011a1f001a20011b20011b20011b20011c22011c22011d22011d23011e23011e24011f2502202602202601212702212801232902232a02242a03252c03272d03282e03292f032930042a31042b32042c33052d34062d34",
        "062e36072f3706303808313908333a08343c08353e08363f093840083941093b430a3f480b394306444b0a827e1d918e266e72175b613777793c7d7a487775739b989bb3b1becac9dadcdce8eaeef1f5fdddecf69fc1cf6794a241737d214b52173133243d3e3f646759868a5d878e496e7734565e5f7a7ec9d7dcd5e9f5a6c4cf91acb7aec4c316b39b00ecd130ecdc2fe2c700f7d81bab8fb5bfba99aeb29fbdc7c2d9e6cbd8db627e80345a60456c72588388527e8036605f1a3e3d0e2e3012363a214b534575816f9baba6c2d0dbe6eedbe3e9c8d2d2aabdbb83a5a0598d893b817c1c6b62206f6b155d5918625e27817919998e016664003b43024147024349024046014046024046013f45013f45023e44023f44023f44023f45023f45023f44023e44023f44023f44034045024045023f43023d42033e42013a3e01383c013a3e013a3f01393e02393d02393d02393d02393e033b3f033c40033e4202434603494c043a3d04393b04393b04383a043639033538023538023537013537",
        "01343602373a03393c013335013234013033012f32012e32012d30012a2e01292d01282b01272a002629012428012428012327012226012025012024011f23011e22011d21001c20011b20011a1f011a1f00191e01191e00181d00181c00171c133c46133d46123e48123f4911404a11434c10454e1049520e4f570c5258096f7503b7b701c3bd2eeee7bcffff87adad00494c023d43021d22001c21011b20011a1f001a1e00191e011a1e01191e01191e00181e01191d01181e01181d00191e01191f011a1f011a20011b20011b20011b21011c21011c22011c22011d23011e23011e23011e24021f2401202502212602212701222802222802232902252b02252b03262c03272e03282f04292f042a30042a31042c32052d34052e35062e35062e37062f3706303807313808323a07333b08353d08363e08373f083840083942083a43083d44083a4207364003686a0b9a941d777a1850570e7772007567006a63006f6809726b137f7626867c46958d72aca598bcbaa5c3c69bbec67aabb6",
        "4d8a93286267114243123d3d2c53534e6e7260848a4f747958787bbcc9cbdfeef6a9c4ceb7c4c988b4a10ed9c24efef450fdf00ed5b985af9ac5cacca5bdc3ddeaf1c5cecf5c77764f727561898a567f7e3053500e312d0934331a4f5136757a5292996ca0a580abae7ca6a45e9891378c81157e70027a6a007867007162007364006d5c017868106861135956188c80099082004d4f01383f02424701414601404601404601404601404502404502404501404502414602414702424702424802424702434803444903444904454a04464b03454a034348024348024146014045014044003e42003d4100393e00373c00373c00373b00353a00363b00393e004045003439002e33003035003035002f34002f3300313500333700373a003b3d033c3e06404106414502383a023638003236013437013335012f32012d30012b2e012a2d01282b01272a012629012529012427012327012226012125012024011e23011d22001d21001b20001b20001a1f011a1e01191e01191d00181d00171c",
        "123b46113c47103e48103f4910414b10434d10474f104b540e525a0a586006a8a902c1bb1ce9e5afffff709fa000484c044449011d23011b20011c20001a1f011a1f011a1f011a1f011a1f011a1f011a1f01191e00191e01191e00191e00191e001a1f001a1f011a1f011b20011c20011b21011c22011d22011d23011e23011e24021e25021f2501202502202602212702222802222802232902242a03252b03262c03262d04272e04282f042930042a30042b32052c33052d34062e35062f36072f37062f3706303807313807323907333b09353c08363d07353e07373f083840083941083941073a42073e4408353e024e53048f8a1783801a64680fb3a006bca40e8e820b6c6307685f006259005d55005c5200574b095e522c70684e7b7760888864a0a0469d9b2579770b49460a2a29324d4e7394947394955e7d7da9bbbce7f1f7c1d2d8dadbd76cc2a191f9f18efdf76bb88ddbd6cdc0cacae7eff2c4ccc9667d796b8987779b96415f5b0c2a2604393410625c248179368683427c7a",
        "3667631f534d05574b005243005044005d51005d50025a4f055e52075e52087d6e03bea109a28f0a69620c968602796f013b41023d4301424701404601404601414601414701414601414602414602414701424802424802444902454a02454b02464b02474c03494e044b4f054b4f074d51074c4f074a4d064a4e064b4f044a4d04494b06484b0c494b154d4f1c505026585732615e3b6763476f6a527a72587e745b786a5f7c6c607e705e7f71587d6e50776b436e6432615a1b5452054a49004040003739003537003b3d013e3f0a424304383a013437013235013033012e31012c2f012b2e012a2c01292b01282a01272a012629012427012226012125012024011f23001e22001d21001c21001c20001a1f01191e00191e00181e00171c113b45113c47113e48103f4910414b0f444e0f48510f50590c50580b8b8f02c1bc12e4dd9affff58909400494d05494f011e23001b20011c20001a20011a20011a1f011a1f011a20001a1f011a1f011a1f01191f011a1f011a20011a20011a1f",
        "001a1f011a1f011b20011b20011c21021d22011d22011e24011e24011e24011f24011f25021f2502202602202702212802222902232902242a03252b03262c03262c03262d03272e04282f042930042a31052c33052c34052d34062e35062f36072f3707303807313807313908323a08333b08343c08353d08363e08373f08383f083840073940073a41073b41063d4406373f043d44058e870b989417bcae0e9784011b1b033331033835023431033834043a36033734003633003430002f2a00342e0e483f1d61561e746b198078177c6f0b54471c453e6e85828fa8a4819793bcc5c2f2f5f6e9ebefd8d9c2b6dfc6aee6c9d3d5b7ebe8e7f3f5f3d7d8d1818f828ba1977b968e25463e0543350f715e0973630760550b594d054d41003b3200372f003f3500473d04453d05463c04493f02453d01423a02443e05373401141406897d09bda604a18c026a6502353e01404501414601404602414701424701424802424801424801424801434801444a01454c02464c02484d02484d02494d",
        "034b4e044d510652550c575811585a165d5d175d5e15595b0e585a105c5d105b5b105a5b105758145858175b5a1457571455551356541551511855551c605d1d535121524d275a523063593c695d4e756661837379998391ac93a7baa4aebda4a4b19b899d835f7f6d2f635a054d47004e4900403e003d3e05393a043537023435033334022f31022e30012c2e012b2d012a2d01292b02262a022529012427012226012125011f24001e22011d21001c20001b20011a1f00191e00191e00191e113b46103d47103f4910404a0f434c0e46500d4d560c4f580f6a7104bdb710ddd583f8f5418085004b52074c53011f25011c21011c21011b20011b20011b20011a1f011a20011b20011b20011a1f011a20011a20001a1f011b20011b20001b20011b20011b20001b21011c21011d22011d23011d23021e24011f24011f2502202502202602202602212702212802232903242a03242a03252b03262c04272d03272d03272e042830052931052a32052b32062d33052d34062e35062e35072f36",
        "07303707313807323908333a08333b09333c09353c08363d08363f09373f093840083840083941073941063a41063a41063c43063b4207363e0672731dd3c71f7068002a2a085a5d095257075255075a5905645f046961046e61046f5f056b5c036658005e51004f4300433901493e0a605311826e0c82690c4d3e63786dbec3b5b0b2a0cfcbbbf4f3effbf8f4f4eacbebe3bcfbf7f2fafbfae6e1d4a8a58fb4bbaa8290831d45390b6b550f7e63025244004035005745006c5502725c087b6709826e078770068470057767036b6003605a025553024d4e02494b02504f002521327f7a1db9ac035a5c033d4501444901414701424701434901444a01454a02454b01464c01464c01474c01464b01474c024a4f024c5103505306555708575909585a0a5b5c105f5f1c63632666652d6c673f7b73447d70447d6b438172387f74317c722177711a73701c757224777328736f2576721d7270167b780b7875016766006264006263005d5e005457005052004e50004f50005454005b58166b64",
        "3a84796baa93a2c5adcbd0bacec8b89ca6974f786c10514800413c004040053e3e063c3d043738033233033132032e30022c2f022a2c02292b022729022528022427012226012024011f23011f22011d21001c20011b1f001a1f001a1f001a1f103b46103e481040490f424b0f454d0f49530c515a0e545d04a3a111dfd681eeeb36737a004950084f56012026011c21011d22011c21011c20011b20011b20011b20011b20011b20011b20011b20011b21011b20011b20011c21011c21011c22001c21011c21011c22011d23011e23011e24011e24011f25011f2502202502202602212703212803222903232903242a03242a03252b04262d04272d04272e05282f042830052931052b32062b33062c33062d34062e35062e35072f3607303707303707313708323a09333b09343c09353d09363d09363e09373e09383f093940093a41093a42083b43073a42073b42073c44073e4507414706333b0d64692f9d95085b5b064b5208454b08414809414809424907464b084f52095b5a096762",
        "08786d0886760a8c7a118974157e68196b581a58461c5743256e59225642647562d8cfbadecdb2f2e2cefffefdfffdf6fff9edfffffff8efe1d3bf9dd8cdb2979b832b49351e5f490c60480758430d795d10a07f15aa8e15a08b138f810c827808726c05605d03525303494c01464901454901454901464901464800464a0853543b9090094e53014248024a4f01464b01454a01464b01474c02494e01494f01474d01464b01484d014c5003505405555805585b05595d055b5d035a5c02595b095d5d1c68663c7a725d8c7f82a38ea7bca3d5dac3e9e6cfece5c8e9e6cae2e4c4dcdcbaced4b3bcc6a6b1bd9e9eb5968bac917aa48c619c894f99893f99882d998b259f921da49615a69915aba014b4a615b7a813b6aa11ada20a9b94038b86007d7900807c008c8400a29437b8a78ec6b6cfd8c8dacec190a0942f665900453f0142410b4140073938043435053234043032042e30042b2d03292b02272a032629022427022225012124011f23011e22011d22011c20001b1f001b1f011a1e",
        "103d47113e4810414a10434c10464f0e4e56104d5504828513e0d96bdddc266a71004d550a5259012127011c21011e23011d21011c21011c21011c21011b21011b21011c21011c21011b21001b21011c21011c21011c21011d22011d22011d22011d23011d23011d23011e24011e25011f2501202502202602202601212602212703222803222903232903242a03252b03252b04262d04272e04282e04282f052a30052a31052b32062c33062d34062d34062d35062e36072f3608303707303807313808313808323909323a0a343d0a353d0a363e0a373f0a37400a39410a3b430a3c440a3d440a3d44093e46093e46093f46084047084046074449053a420f4c520b494f07414807434908444a08454c07474c07484d09484e0a484d0b474d0d494e0f5154115e5e1b746f2c8b7f3b998a419c88498c734f74594e70513e5c3d8a8d6ffaebd6fcefd4fdf8e5fdfefffdfefffefaf2f6e1bdf7e7cab4ab8b455a3b3662483570543c967836b2932ea690268e831d766f1361600a5857055554",
        "035153025153015253025253025153014f52014e51014d50014c5001494c035055004b50004b4f014d5101494e014b50014d52014c5101494e01494e024d5202525604575b055e60056166045f64005a5d005a5e006062066b6a25817b569d918eb8a6c6d3baefebcefffae0ffffe8ffffecfffff1fff8e7eae3cac3c7a59aaa8b748f75547c6936675b24564f15514d0c4948084242073e4008373a0933360a393b093d3e083f3f074344094c4d0a5a5a096b690a857f0c988e15afa41ad1c421ebdf37f6ef68eeec6ce3df2cd5ce04c0b202b8a442bba5b7dbc6f4e6d6aeb6a23b695607483f104a47154543093837093637073233062e2f052d2e052b2d05292b032629022427022225022124012024011f23011d22011c21011b1f001a1e103e4810404910424b10444d0f4a52104d550661661dd8d368d4d418606700515a0c575f01242a011c20011e24011d22011d22011c21011c22011c22011c22011c22011c22011d22011d22011d22011d22011d22011d23011e23011e23021e23",
        "021e24021e24021f24021f2502202602202601202602212602212702222802222903232903242a03242a03252b03262c04272d05282f05282f042a31042b31042b32052c33062c33062d34072e35072f36072f36083037072f370830380731380731390831390d38400e3c430a363e0a38410a38410a39410a3a430b3b440c3d460c3e460c3f460b3e460a3f460a404709404708414708414707424808454b06424807444b08464d09454c09464d09474d08484e094a510b4c520c4f540c52560d55570d5757105758145859165a5a1b605e28716d3b8c845da48f83a78897a47a7b8252bea26dfff9defcfdedfefdfcfefffffef8e4fff8d8d0bb8e7e7847788a5f729b735da5883d91842575701c68651766621465620f6562086563066361025f5e015b5c01595a01585a015759015558015457015457015355015256005054015256015357015155014f54015056015157025659046063056a6c066d6f046c6e006164005b5e0063660672742689845cada092cbb4bddec0dde9cbecebcf",
        "e5e2c5d0d2b6c2c8a5b4bc99a8b28c99a97e92a67c79967442745f1e6057054e4e00474b00454a004045003b4100373c00343900373b00383c00373c00353a003438003236003034002f32002f33002d31013337023437093e400f4a4b0f5958147e781ba29a46c5be80e0dd97f8f896ffff79faf33adccf10c7b14dc8accee5cfffefdea4ac922d5f4b2260581748450f3c3a0c3736083232083031092f31072c2e06292b042729032527022326022125022023011f23011d21011c20001a1e103f4a10404b10424d1046500f4d550a4b531cbfbe5dcacb14586005535b0c575f02272c001b21011e23011d22011d22011d22011d22011d22011d22011d22011d23011d23011d23011d23011d23011e23011d23011e23011e24021e23021e24021f25021f2502202502202602212602212702212803222803232802222903232a03242a03242b03252c04262d04272d03272e052830052a31052b31052d33052d34062d34062e35072e36072f36072f3708303808303808323909323a09333b",
        "09343c09343c0e3c430f3e460b38410c3b430c3b430c3b440c3c440c3d450d3e460c3f460c40470b40480b40480a41480941480a42480a424909434909444a09454c08474e0949500949500a4a510a4c520b4d530c4f550d51570d54590d565a0c585a0c5a5c105e5f1461611765641a68641f6964246b642a726945887b83a995b1bd9bb7a160f0c77afefef9fefefffefdfbfffff9ecd39cb9924cb0b08384a98e458b7d26766f1f736b1c756e19777015757010726e0b6e6c066b6a046867026565026363026262026061015f60015d60015c5e015b5e015b5d015b5e015b5e015c5f015c60015b5f025c60036568057273047b7a007473006466005f62006c6f1c84854a9e9977b7aaa7cdb8c6d9b7c0d1ada5bea185a79165927c51846d43795f346d572766551e64591466600a6261065f60045f61015c5e065a5b065355054f52054f5104505102494c034c4e03444701393d013a3e01383c01363a02353a02353901353901343802353801353902333700333701343702353902383c",
        "01393c044343045453025e5c0375700da29e29d0cd53f8f16ffef557ede03ad9bd6cd9bde7f8e9eadac662795f1c4e4419474317423d103b390d36360c3435092f30082d2e05292c06292b042629032327022125012023011e22001c20001b1f11404a12424c11434e104a540d434c15979a38b9bc10515c09555e0e586102292e001b1f011f24011d22011d22011e23011e23021d23011d22011d23011d23011e23011d23011d23011e23011e24011e24021e24021f24011f24011f25021f2502202602212702212702212702212803222802232903232a03232a03242a04242b03252b03252b03262d04272e04282f04292f052a31062b31062c32072d34072e35072e35072e36082f3708303808303908313909323a09343b0a343c0a353e0b363f0c38400b38400c39410d3a430c3b430c3b440d3c440d3d450d3e460d3f470d41480d424a0c424a0c424a0b424a0b434b0a444c0a454c0a454c09464e09484f094a51094b520a4c530a4d540b50560c51570d54590d575b0d595d0d5b5e",
        "0d5b5e0e5f61106263126564136767176c691d706c267770317c73387e713f807066937faebc9febcb90ffebb1fcfefdfcfefffcebb6efbe69bdc0966a9f8a3a85783282782c8378218178197e77147d77117c770a7a7607767405747203706f026e6d036d6c036c6c036b6b026a6b02686902666801676901676801686a016b6e026d6f036d70037274027c7d007b7b007070006d6d0f7a792c949149ada86fbcb089beac80b39b6aa0884c8d7b21716807635e03625c04625b08675f086962046361005c5e00585b00585a005b5c025c5d04585b045759035255024f53024c5101484d01464a014448014045014346024145013b40013c41013c41013b3f01393d01383c00363b013438003236003437013135013035013034013034013035013035012e33022e3307383c0c4b4e0e5b59025a56006c6803b1a532d8ca70eae17cf0e35fdcbcb8f1defff5e98d8e6d3255421f4b451e4640133c3b1039380d34340a3131092f3000252800282b04272a042327022225011f23011d21001b1f",
        "11414b11434c1047510f434c0e747c1aa2a60d4e580f5761115b63032b32001b20012025011e23011e23011f24011e24011e23011e23011e23011e23011e24011e24021e24011e24021f24021f25021f25021f2502202501202602202602212702212702212702222802222802222903232904242a03242b04252c04262c04252c03262c03272d03272e04282f052930062a31062b32062b32072d33082d34082e35082f36082f3708303808313909323a09333b0a343c0a353e0b363f0c38410d3a430e3b430d3b430d3b430e3b430e3d460f3e470f3f480f40480f40490f424a0f434b0e434b0d434c0d444c0e444c0d454d0c474e0c48500b49510b4a510a4c53094d540a4e560b4f560b51580b53590b555a0c585c0c595e0c5b600c5f620e61640f6565106869116b6a126e6c17726f1c7672247b752d807836857a448d7e579380739d81a5b99feddd9dfff9d2fdf9e0f9db87b1bd9768a0894e9382429082358d822b8a8120878018867f11867f0d857f08837e04807c037e7b027b78",
        "027a77027877027776027675017676027676027978027b7c027c7c047a7b037e7e008483008e8a00908e0588881d939336aaa746b7b14cb6ad46ad9f379a8d29817711706a00686900646700686a006b6b056f6e0a77740b7976046d6a01616201595b015357025154035054035054024f53024e52034d5102484e01484c01474c01454a014247013f44013d42013b40013b3f013a3f01393e01393f023a3f013b3f013b3f013a3e043a3e0a404301363a013438013236013136013035012f34012f33012f33002e31003034002e320333370a5051106968095453005f5b00a69639c9ba96eae397edd6afebd6fffbedb6a77b3f5d48264b441e433d163d390f36350f36340a343349665e1d444002292d04282a032326012124011e22001c2012434d12454f11444e0d5a640d848a10515a13545f125a64042f34001a1e011f24011e23011e23011e24011f25021f24021f24021f24021f24011f24021f25021f25021f25022026011f26022026022026022026022127032127032228032328",
        "03222803222903232903232a04242a04242b04252c05262d04262e04272e04272d04282e03272e042930052a31062a31062b32062c33072d34082e34082e35082f3608303709313809323a0a333a0a343c0b363d0c373f0d39420e3a430e3a430e3b440e3c440e3c450e3c450f3d470f3e48103f481040490f41490f414910424a10444c0f444c0f444c0f454d0f464e0f484f0e49500f4b530d4d540d4e560d4f560c51590c535a0c555b0d565c0d565d0c595f0c5b600c5e620c61650e656810686a126b6d126e6f137272147574187a771d7e7b24827d2c877f348b813c91854b998961a18b72a48697b18ceceac9faefccaab9926ea2875b9e8b499b8e3b988c34968b2b948a23928a1a908912918a0b918a068f89048f8a038e89028b86018885018683028583038a8804908c018d8b038c8b048d8b00918c009f9500b2a713bab137bfb957cdc960ceca46bfb8259e990e8580007370006e6d007475007c7e028283048686078482057273026065076568076062015055034f53014b50",
        "014c51004d52014e53014f54014f54025054025055024f53014d52014c5101494f01474d01454b014349014146014045013e43013d42013b4101393f01383d01373c01373b0034380b3f44285e6101363b02373d013539013337013136013034012e33012e32012d31012d31022f33012f3300292c0333350d5f5e105f5c024a4a00756b04937f6ccfc8aef2e2cce9ccfffbee989572495e4c35544822453e1c403d133a380d38367b8a7c33554c032b2d05282b022427022125011f23001c2112444f13454f124e5810687313515b15525d14596405313700191e011f24011e23011e23011e23011f24011f25012025021f2502202502202602202602202602212702212603212703212703212703212803222803222903232903232a03242a03242a03242a03252a04252b04262c05262d04272e05282f052930062930052930052930042931052a31052b32062c33062c34072e35082f36082f360930370830370931390a333a0b343b0b353d0c373f0e39420e3b440e3b430e3b440e3b44",
        "0e3b440e3c450e3d460e3e470f3e470f3f480f404810414910424b11444b12454c12464e11464e11474f11484f124952114b53104c54114e5611505810525a10545b10555d0e565d0e585e0e595f0d5a600d5d630c61660d64680e666a106a6d126c6f147072147575157b7a17807d1984811d8884248d872a908831938a37978d419c8f4ca0905ca69270ac9099bda2a4c0a474ab9061a8954ea29440a19538a09631a0952a9f95239f971d9f9813a0980aa19806a19804a29a04a29b03a099039e9804a09a04a29d05a6a106a7a102aba400b9af00c3b617d1c141dfd560e1db6bded950d3cb23b2ac03928d00807e007f80068a8a0b94930a9493078f8e088282056f7203606502565b025055014f5502555a02565b01525801535801535802525801525801525801535902545a02555a02565c01565c01545a015158024f55014c53014a5102494f01464c01444a014349004046013e45013c43013b41013a3f00383d00393d00383d00343901373c01353a013338013237003136013135",
        "012f34012e32012d32012d31012c30012b2f012d31002d2f0026290b494a2169670b3b3c0960540087713dc2b5d5f3e3f9f4dbf0ede27f7f5f465d492f4d4226473e193e39143c39053130093435072c2f04282b032427012124011f22011c2013454f134954125a6515525c16525c15596408353c001a1e011f24011e23011e23011e23011e23021f24011f2502202602202602212702212702222703222703222803222803222804222804222804222804232904242a04252b04252b04252b04252b05262c05272d05272e05282e05282f06292f062930072b31072b32072b32072b32072b32062c33062d34072d35072e35082f360930370830380932390a323a0a333c0c353d0c373f0d39410e3a430f3c450f3c450e3b440e3b450e3c450f3c460f3d460f3f480f404910404911424a12434c12454d14474e15484f164950164950154a52144a52154c53154d55144e5614505814525b14545c13555d12575f115960105a61105c630f5f641062671064690f666b116a6e136d71137174",
        "14757815797a177f7e1986831b8c881e908b23948e2998922e9c95339f9736a1973aa29742a5984aaa9a59b09e6ab6a16bb6a25caf9e4fac9e48ada03dab9f35aba031aca12cafa425b1a61eb2a814b3a909b5aa06b7ac07bbb006bab203b8af05bdb304beb402c1b800cdc200dbce18ecdf4ef5ea74f5ec7ff8f15ff2e824d6cb00b8af00a79f009c9a0aa1a112aaab12aaaa0b9999068082036a6f025e6301585f025960015a6101595e02585d01585d01565c01555b01565b01575c01575d01585e01595e015a5f015a61015d62025f65026268016268015e65015b6201585f01565c025459025257014f54014c52014a5001474c01444a014348004146013e43003c42003b40013b3f023a3e01373d01373c013439013237013136013035012f34012f34012d32002c31012b2f012a2e002a2d012b2e022f3100282b0f383a426e6d114d4c1063580a897152b7a9f4f6e7ffffe8d5cfbc666643435948304d4022463d2a4c43163d3a0d3838092e3105292c032529012225011f23001d21",
        "13465213525e15535d16525d17596409383e001a1e011f24011e23011e23011e23021f24021f24021f24011f2502202603222803232803232903232903232804232903232904232904232904232904242a05242a05252c05262c05262c06252d06262d06272d06282e06282f062a30072a31072b31072b32072b33072c33082c34082d34092d35082e35082f35082f360930370930390a32390a333a0b343b0c353e0d37400e38410e3a430f3c45103d460f3c450f3c460f3d460f3d450f3e47103f4911404911424c12444d12444d12444d14464f164951174a52194b521b4d541a4e56184e55184f5719515919535b19545c18565d16575e16575f155961135b62135d64125f6613626813646a14686e156c7115707415747816797b187d801a82831c86851e8b8920918e239692289a962ea09a33a49d39aba23aaea53baea43bafa53db1a640b4a846b6aa52bbad58bdaf4cb6a946b9ac42baae3dbaaf38bbb035beb331c2b62dc5b829c8bb21cbbd11d0c206d3c602d6c906d9cb0ddfd0",
        "0be7d80cebde25f3e954f9f086fbf5a1fcf98afcf946f6ed18eadd02d9cb05c8bf10beba16b8b613aeb00c9da105878b017478006c7101696f01676c02656b01636a026269026067015d64015d63015c62015c62015c63025d63015e64015f6601616701636a02666d02696f016b71016f75017279017279016e75016b7201676e01656b026168025e65015a6101575f01545b015057014d54014a5000474d00444a004247014045013e43013c41013a4001383e01373c01353a003338013137013135013034012e32012c31012b30012a2e01292d01292c012a2d032d30002a2c13393b55757508424113685b188c6e80bcaffffeebfefce6b09c766769484a5f4d3b594830504519403a0d37350a313209303203262a022327012024011e22154f5b15525e16505c1759650a3b4300191d011f24011e23011e23011f24011f23011f24011f24021f2502202502212603222804242a04242b04242b04242a04242a05252a05242a05242a05242a06252c06252d06262d06282e07282f07272e",
        "06282f07282f072930082a31082b32082c32092c34092d35092d35092e350a2f36092f370930370a30380a31380b32390b323a0a333b0b343b0b353c0c363e0d38410f3a42103c45103e460f3d460f3d460f3c45103c45113e4711414b12434d14454f13455013465013454f13454e15474f174951194c531b4e561d515820555c1f565d1c555c1e575e1f5a611e5b631d5d651a5d64185c64175d66165f6816606815636a14666d166970176c72177076177579187a7d1a7e821d83861f8889228d8d249391259996299e992fa39d35a8a23aafa842b7ae49beb349bfb447c0b545c1b744c3b843c5b943c5bb4ac9bd4fcbbf4bcbbf48cdc144cfc442d1c642d4c942d8cc44ddd043e2d331e3d422e7d91cede11df2e726f6ee3efbf458fdf677fdf79cfefbb6fefdaffdfd8afefa60fdf62ff2e81ce4da19dad118c9c513bdbd0baaad049197008288007b81007b82017a8102767d017178016c7401697101687001676f02666d01666d01666d01666d01676e016970026b72026d74026f76",
        "01727901767d027a81017f8601858c01888f018c94028f9602889001868e01838a017e8501798002737b026c7401656d016067015b6201575e015259014e55004c5200494f01464c014349014147013e44013c42013a4000383e00363b003439013237013036012f34012c31012b2f002a2e01292d01282c01282c01292c032d2f002729204a4b4b77720049422b826d41896bc7d3c5fffff0f1e1c2a38b556b72555d6a51344e421d3e380e3332092e2e072c2e03272a022427012125011e2216525e16505c1759650c4048001a1e011f24011e22011e23011e23011f24021f24011f24011f2501202502202602212602222704242a04252b05262c06262d05262c06262c06252c06262c06262d07272d07272e07282f07292f082a30092a31092a31092b31092b32092c330a2d340b2e350b2f360b30370b30370b30370b30380c32390c333a0b323a0c333a0c343b0c343c0c353c0c363e0c373f0e39410f3b44113e46113f47103d460f3c440f3c45113f4812444e144751144753134650",
        "13444e13444e154851154952174a53184d551a4f561c515821565c275c612b60652b60662961672a646a27636a24646b20636b1d636b1c636b1a646c19656e196870196b731a6e751a70781a767c1b7c801c80841e858821898c238e902693942b9a992ea19f33a8a438ada93fb3ad47bbb44fc3ba58cabf62d2c661d2c75dd3c959d5cb55d6cc51d7cd50dacf57ded459e0d657e1d854e4da51e7de53ece259f0e65bf4e956f7ec52f8ef54faf261faf773fdfc85fefe9ffefec0fdfed8fdfed3fefeb3fefe90fcfd5ff9f843f3ec30e8e019d4d00ccacb0bc0c306aeb303a0a6049ba105969d059199058a9204868f04848d057f89047b8505798304778204757f04747e04747e04757f04757e04757e057780057a83057e8605818a05848d058992048f9704959d059da505a5ac05a9b102b4b900b9bd03aeb405abb305a4ac049ba304929a04899104808704777f047079046a7203646c035f66035a6103565d025259034f56034c5203494f03464c02444a024249034046023e44033b41",
        "033a3f04373d04353a002f34002b30012a2e01292d01282c01282c01272b02282b062f30002728466b69386d63126053488067819171f9f8edfffef5e2bf849a86576d70562e4a3e1f413a133836092e2e06292a04262a022326012024001f2217505c1957650d444e001b20011e24011f24011f24011e24011e24011f24011f24011f2401202501202602212603212703212703232805242a06262c07282e08292f08292f08282f08282e08272e08292f08292f08292f092b300a2b320a2c330a2d330b2d340b2e350c2f350d30360d31380e323a0d333a0d333a0e333a0d333a0d343b0e353b0d343b0d353c0d363d0d363e0e373f0f38400f3942103c44124048113e47103c45124049144650154a55174a5514465113434d14444d16464f16474f154951144b54184e561c525a1f555d21585f245a61295f6536696d3f70733a6d713d7174366e732d6a712769712369712169721e69721b6a731a6b74196e7719727a19757d197a811a82871d878b1f8b8e209093249698279c9d2ba2a1",
        "31a9a737b0ad3db7b345beba50c6c05ccec766d6cf71ddd47de5db7de6de78e8e073e9e16eebe46bece66ff0ea76f3ef75f4f172f6f375f8f57bfaf683fcfa88fefc8afdfd93fcfd9ffdfeaefdfebffdffd0fdfde2fdfee6fdfecefdfda3fdfe82fdfd5dfbfa2cf8f607f4f000ede700e1e000d4d500cdcf00c7cb00c2c700bdc100b5bb00aeb500a7af00a2ab009ca50097a100929d008f9a008d98008c97008a94008791008690008590008690008792008994008e9800929c0096a0009ba600a3ae00adb700b9c000c7cd00d6da00e1e403eced0af0f100eaec00dee300ced300bfc400b0b700a3ac0096a0008c9700838d007a8400717a006a7300646e005d6600586000545c004f57004b5300474e00444b004249004047003d45003b4100373c003337002e34013237033035002b2f01282d01282c01272b01272b01282b032a2c042f300e3838648a8113594d3c715f738359e0d9c0ffffffffebbdd3aa5e6a684b3f5446294b42113a370a303009373803292a012226012024011e22",
        "195867104651001b20011e24011f24011f24011f25011e24011f24011f25011f24011f2501202502202602202602212702222703222804242905262b07282e0a2b310b2c320a2b310a2b31092a30092a31092a300a2b310b2d330c2d340c2e350c2e350d2f360e31370f32380f33390f343a10353c0f363c10353c0f363c0f353c0f353c0f353c0f363d0f383e10393f0f3940103a42133d45133e47103c45113c4515444d194d58184e5815495215444e16434c16434c12434d0f434e1246501a4c5321535926585e265a61235a61235a61255d642a636833696e487575729089899d95668c8b48848a3f828a377e8833808a30818c2f838d2e858e2e86902f8a93338f9735939b389aa13ba3a83fa9ac43aeb148b5b74ebcbc53c1c05bc7c564cfcb6dd5d175dad57edfdb8be5e095ebe69ef0ebb0f6f2bdfaf7b8faf7b5faf7b6fbf8b8fcfabcfdfbc1fdfccbfefecefdfecdfefed2fefed7fefedafefedffefee6fefee9fdfdedfdfdf5fdfdfefdfdfffefdf1fdfee1fdfed6fdfecbfdfd",
        "bdfdfca8fdfb9cfcfb97fcfb8ffcfa81f9f77bf9f87bf8f778f4f477f1f377f0f176ecee73e9eb71e5e86fe2e66ddfe36adbe068d9dd69d8dd69d8dd67d8dd68d7dc67d6dc64d4da62d2d95fd1d75ed2d85dd3d95ad4da57d6db56d8dd53dbdf53e0e354e7e954efef58f6f667fcfe82ffffabffffc0ffff96ffff6efeff57fafb51f1f04ce7e646dedf44d3d642cbcf40c2c83fb8be3dadb43ca4ac3e9ea63e979f3e92993e8d933d888f3c858b3d848a4082893c81863381872c818830868b4e919669979d86a4a2597578072d33022b2f01292d01282b01272a01272b01272b02292b072f31002c2b527872336a60285c4e778861ddca9dfffffffffdeaf0ca788d7d524e5e4b315146183e3a082f300a3c3f02282b012226012024001e22114853011e24001c22011f24011f24022025011f25011f25011f24011f25011f2501202501202602202602212702212703222803232804242a05262b07282e0a2a310d2e340e30350d2f350c2e340b2c330b2d330c2d330d2e340e2f350f3037",
        "0f313710323810333911353a11363b12373c12373d12383d13383e12383e11373e12383f12393f123a40123b41133b42143d45164048133f481441491a4b541d55601b525e17475115414916414912414a0f414b13464f2551573b5e5e4064643a62642e5e622359601e565e1e575f235b62296369346d7444787c5e8d8dd1dcdafffcfaeef2f2e8f2f3e4f2f3e2f2f3e4f3f5e5f5f6e6f4f6e7f6f7e7f6f7e9f7f8ebf8f9edf9faf1fafbf3fbfcf6fdfdf9fefefbfffffcfffffcfffffefffffffffffffffffffffffffffffffffffffffffffffffffffffffefffffefffffefefffffffffefffffefefffefefffdfdfffdfdfffefefffefefffefefffefefffdfdfffefdfffefdfffefefffefefffefefffefefffefefffffefffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffefffffdfffffbfffffafffff7fffff4ffffefffffedffffe9ffffe5ffffe1ffffdfffffdeffffdfffff",
        "e4ffffeffffffbfffffffefffffcfdfffefefffefefffefefffdfdfffcfcfffefefffffff5ffffdeffffccffffbeffffadffff9bffff7fffff6bfffc5efffa52fef747faf443f8f33ef3ee3befe930efe724f1ea29ede451f1ea9affffddfffffff6f0e3e8d0779b8f0b3138012c31012b2f01292d01282b01272b01272b01282c022a2c052d2f002d2d315852567f7632605180916dd2c088fffdfafefbecd1ae6173715152624d2f4a3f123434063031022528022327012126011f23011d22011f24001d22011f24001e24011f2401202501202401202501202501202601202601202601202601212702212702212803232804242904252a05262c07272e09292f0b2c321132381234390f32380f31370e30360e30360f303611323812333912343914343a14363a15373c16393e17393e173b40173b41183c41173b41153c42163c42163c42163d43173e4519414814414817444c27535c2d5f6921576218485217424b14414a0d3f4910434c2a545854716b6980755f766d456967275a5f",
        "19525b1750591a535b1e5760245c64296369326b72427b8150939ab6d8dbfffffff2f5f7e8eff3e5ecefe2ecefe4edf0e5eef1e6eef2e8eef3e7eff3e7f0f4e8f0f5e9f1f5eaf2f6edf3f7eff5f8f1f6f9f1f7faf2f8faf4f9fcf6fafdf6fbfcf8fcfdf9fcfdfafdfefcfdfefcfdfdfdfdfdfdfdfdfdfdfdfdfdfdfdfdfdfdfefefdfdfefbfdfefbfefdfafdfdfafdfdf9fdfef7fdfef5fcfdf2fcfdf1fcfdeffcfdedfcfeebfcfdeafcfde7fcfde5fbfde2fbfcdcf9fbd7f8fbd0f7fac8f5f8c0f3f6baf1f5b6eff4b1edf1aaebefa7e9eea4e8ec9de5e999e3e796e1e48edce089dadf83d8dc7cd3d778d2d672d0d36fcdd06cc9cd68c5c866c3c565c4c661c4c75ec4c75ac4c655c4c651c4c64fc7c84dcaca4bcccc48cecc45d1cf44d7d343dcd842e5e247f0ef50f9f866fbfc8bfdfcaefdfdb5fdfe8afcfd60fcfc48f9f849f5f343ede83bdeda37d0ce32c7c630c2c12dbebc25b8b71db2b215b0b10dacad0aa8aa02aaaa00b2b000beb811ccc663e7e4befcfaedfdfef3e3dfc3b29f",
        "75b5972d847900262d002b31012c3100292e01282d01272b01272b01262a032a2e02292c032c2d05313015423e688f85366e5f5f826a989969f9f3ddfefdf4baa169656a4b3c554721423c0c3132104d4c042e31012327002125011e23001c21011e23011f25001e23011f24011f25001f2501202501202501202601202602202601202601212702222802222802222803232903242a04262c05262c07272d08292f0a2b310d2f3514363b18393e15373c13353b11333912333a14353a16363b17373c18373d19393e1a3a3f1b3b401d3d421d3e421d3f441e40441d3f441c40451b3f451a3f451d43481a434819444a33595f42656b3058611b485116424a12404a0f424c214f55456765657d73687f764c6d682a5659154951114852164d5619505a1b525b1d565e215a62286269306c743e7b8249969eb2daddffffffd0dbdf91aab5d0dde4bed0dabacfdab6cdd9b4cddab5cedcb4cfdcb2ceddb2cedeb3cfe1b2d0e1b4d3e4b6d6e7b9d9ebbdddeec1e1f0c8e5f3cee9f7d5eefadcf2fb",
        "e1f4fce8f8fdeffbfdf6fcfdfafdfdfcfdfdfefdfefefefefefdfdfdfdfdfefdfdfefdfdfafdfef6fdfdf2fdfdedfcfee6fdfedefcfed4fbfdcaf9fdc2f7fcb7f6fcadf4fba5f3fa9ef2f995f0f88bedf482eaf07be6ee73e4ec69dfe85edae357d5df4fcfda48cbd643c7d23bc2cd33bcc82bb5c123aeba1cabb718a8b310a2ac09a1aa019fa8009ba4009aa200989f00959c00949b009298009297009294008f92008f9300929500939600949800989b009e9f00a2a300a8a800aeae00b6b500bfbe00cac800d7d400e8e500f2ef09f7f529fbf93cfaf90ef9f700f3f000e6e300d9d400cec900bfbb00b4b200adac00a6a500a4a2009f9f009c9c009f9f00a9a900b5b301c6c346e0dda7f4f3f8fffffffafdded7d3b9af9d698d741fb8a30b807d00242c022e33012c3200292f01282d01272c01272b01272b01262a01272a01282b032b2c0833310b3b36638d8322685d3d6e5c7c865ff3eed8fffff3ac9d6f5e63472a483f183c380b3334042c3003272b012327012024011e23001c21",
        "011e24011e24011f24011f24012025011f2501202501202602202701212601222702212702222802232902222802232903242a03252b05262d07272d08282f082930092b310b2e341032381a3a3e1f3e421a3a3f18383e16373d18383d1a3a3e1d3c401e3c40203e4222404323404425424526434527454726454724444824444823444924464a1f454933595c557578486b70254e5519434a14414a15454e2d5559506d6a5e77704a6b682653590f444e0c434d144951184c54194d551950591b535c1d5760205b632661682f6c733e7b8345949fa6d9dfffffffdce4e78aa6b2d9e2e7fcfffff3fbffecf8ffe2f2fddbedfad4e8f6cee5f3cae2f1c6dfefc3dcedc1dbecc1ddedbfdeedc1deeec4e0f1c8e3f2cce5f4d0e8f7d6ecf9dbf0fbe0f3fde5f6fdecfafdf4fcfdf9fdfdfdfdfdfefdfdfefdfdfefdfdfdfdfdfefefefefdfdfcfdfdf9fefef3fdfeebfcfee2fbfddaf9fdd2f7fdc9f6fdc1f4fbb9f3fab1f1f9aaeef7a2edf498e9f18ee5ed87e1e983dde67dd8e274d4de6ccfd9",
        "65cad55fc6d258c1cc51bbc749b4bf40aeba39a9b633a6b32da4b226a2ae219faa1b9ea7169ca6169ca61399a21098a00e98a00d989f0a989f08999f06999e069a9e059a9e05999d05979b05989c069c9f06a0a205a4a505aaaa05afaf05b5b505bcbb05c4c205ccc906d7d206e5df02efea05f3ef06f5f000efe905e4de05d8d205d0cb05cbc704c5c204bebc03b7b503b5b207b7b307bcb700c9c300d7d013e6e069f3efd1fffffffffff2f0f2a5bab88696838e9274449c8507cebd087d79011e24022d31012b3000292f01292e01282c01272c01272b01262a01262a01272a01292b022c2e073333063835537f771b564f2d6152738566f6f1e5ffffe69b9570404f3c27433c143634082f31042a2e02262a012327012024011d22001b20011e23011e23011f24011f25011f2501202601202601202601212701202701212702222802232903242a03242a03242a03252c04272d06272d07282e082930082a30092c320c2d330f3036133439203d402b4446254144203d411e3c40203e41",
        "2440432742442a44462d46472e4747324949334b4a344c4b304a4a314c4b334e4e2d4a4d345254627775627a7c32585e2049501d4950204b523c5e5e5b736e516f6c2f585c11434d0b3e4a10434d15464f154750144851154a53164d5619505a1d565f215b642661692d69703d7a81448e99a2d2d8ffffffd7e0e390abb5e6ebeeffffffeef9fcecf6fde6f2fddfeefbd8eaf7d0e5f4cce2f1c8dfefc4ddeec2dbecc0dbecc0dbecc0dbecc1ddedc4deefc6e1f1c9e3f2cde6f4d2eaf7d7edfaddf1fce6f6fdedfafdf4fcfef9fdfdfdfefefefcfdfdfdfdfdfdfdfefdfdfefefdfefdfefcfdfef6fdfdeffdfde8fbfedff9fed7f6fdd0f3fcc6f0fbbdedf8b5eaf6ade7f4a4e4f09be0ec94dde98cd9e584d5e27fd2de77ccd970c8d56ac4d262bfcc5ab9c753b1c14bacbc45a8b73ea5b438a2b132a0af2c9fad279da9219ca81e9ca71b9ba5199aa4169aa41399a30f99a20b9aa2079aa105999f04989d039a9e029ca0039a9d02999c029d9f03a0a103a3a402a7a702adac02b2b102b8b6",
        "03bfbc03c8c303d3cd04e0d904e9e304e9e306ece704f1ec04eee703ebe405e3db06d8d003cfc902cbc702cec904d2cc02d8d100e0d700e8de1fefe77df9f6e7ffffffffffcedadc6a9a9c467c77758d797491791ba29500d8cb0a6d6c011c21012d3101292e00282d00282d01282d00272c01272b01262b01262a01262a00272b01292c022c2e043434033735427873104e4a2a6052788d71fcf6e1fcf1be85876b28423622433e153937052c2e042a2e02252a012226011e23001c21001b1f011d23001e23011f2401202501202601212601212701212701212701212701222802232902242a03242a03252b04252c04262e05272e06282f072930092a310a2b320a2c330c2e350f313613343819383c2943453a4d4c364a4a2c46462843452d4647344b49374c4a3b4e4d3c4f4d43545147575244545042544f4757533f514e5c6b667f8a81576c6b3250532a4d512d52564b68675f76704e6b6929545b14455013434d17464f16464f14454f144650154851164b53174d56194f581b535c",
        "1e5861225c6428636a336e76347c8794c4ccffffffd7e0e387a2ade5ebedfffffffbfcfcf9fdfef2fbfeeaf5fde4f1fddeeefbdaebf8d4e7f5cee4f2cbe1f1c8dff0c6dfefc5deeec3ddeec4ddefc6dff0c9e2f2cce5f3d1e8f6d7ecf9ddf0fce3f4fdebf8fdf2fbfef8fdfdfdfdfdfdfdfdfefdfdfefdfdfdfdfdfefefefefdfdfefefefefdfdf9fefdf2fdfdebfbfee4f9fddbf6fdd2f3fcc9f0fbc1ecf8b7e7f4ade2f0a5deec9cd9e893d5e48ed2e185cddc7dc8d778c4d373c0cf69b9c860b2c159adbe54abbc51a9b94aa5b643a3b43fa1b13aa0af37a0af32a0ad2d9fab299eaa269eaa229da91e9ca81a9da8149ca70d9ba5089da4059ea4059fa503a0a4029ea2029ea003a1a302a5a502a9a902adad03b2b103b8b503beb903c7c104d2cb03dcd302e2d704e3d905eae104f3ec02f8f402f9f401f8f103f1ea02eae201e7df03e7de0aebe209efe803f2eb08f3eb3cf3eea2fcfbf5fffffbf9faa4c6c84b878b1e5e5d436f608a998653968300b5a507e3d40b5e5e001a21012d31",
        "00282d01272c00272c00272c01272c01272b01272c01272b00272b00272b00282c012a2d022e2f0334340541412487810d514d2e6253849578fffacdddce976a756225433b143b380c3232052b2d052a2d022429012125011d23001c21001b1f011e24011f24011f2401202501212601222702222802232902222902222902232903242a03242a03242b04252c05262d05272e05282f06292f072a30092b310a2d330c2e350e303610323713333919373c203d403348484d57504b57513a4e4c384c4b43544f4855504b5751505a535961585f64595b61575a61565d625786887a8b8f8155655f475a564d5f5c5f6e68707e7456706c2c555b1948521a48511b485117464f15454e15454e154650154852164a54174c55184e581a515b1c545d1f5861245d652f6972256e7980b4bbffffffd4dde189a2ade5eaecfffffffcfdfdfefdfefdfefef8fdfdf2fbfdebf5fde7f3fce2f0fbddedfad8ebf8d4e8f6cfe4f4cce3f3cae1f2cae2f2cbe2f2cee5f3d0e7f5d2e8f6d5eaf8d9edfbddf0fc",
        "e3f4fdebf8fdf2fbfdf8fdfdfdfdfdfefdfdfefefefefdfdfdfefefefdfdfdfdfdfefefefffdfefdfdfdf9fdfdf3fcfde7fafddff7fed6f3fccbeefac0e9f6b6e3f2aedeeea5d9ea9ed5e596d1e28fcdde87c9d97cc1d274bacb6fb5c569b1c262aebe5caabb58a8b954a7b750a4b64ca5b548a5b547a6b543a6b53ea7b53ba5b337a5b133a6b131a8b329a5b022a3ae1ca2ae16a4ad0da4ab08a5aa06a8ac04a8ab02a9ac02afb003b3b303b6b503bbb903bfba01c6c004d2c904ddd204e5d904e7db04eadf04efe402f4e900f9f104fcf71ffcf92cfbf918f9f511f7f217f7f324f9f52afaf529fbf741f9f675fbf7c0fffff5ffffdeeced82b9bc25777a094e50255a556b87767e8e7e257e6f00c6b413ede00a515200181f012c3101272c01272c01272b01272c01272c00272b01272c01272c01272c01272c01282c01292d002b2d0633351241410a52501d8e8713524b2e6152b1b590faeaabb2af8950685b1a423c0c3738072e31052b2e03272b012227001f24011d23001b20001a1f",
        "011e24011f25011f2501202601212601212702222802232802232a03242b03252b04252c04252c04262d04262d05272d06282f06282f072930072a31092b330b2d340d2f3610323814353a16363b1a383d213e402b43433f4e4a63645767675a505a53515b545f62566365586c6b5c7772607b7361776f5d7f7763aa9f88938e7b686b5e6c6c5e787769908f7f7b8278425f60285158264f56204b531b485118475016464f164650164751164852164953164a54174c55184e581b525a1d555e2059622b646c226a7578adb5ffffffd5dde0859faae6ebeefffffffcfcfcfefefefefefefefdfdfdfdfefcfdfef6fcfef0f8fde8f4fde3f0fcddedfbd8ebf9d6e9f8d5e9f7d5e9f7d3e8f6d1e7f6d2e8f6d2e8f7d3eaf8d6ebfad9edfbdef0fce4f4fdeaf7fdeffafdf6fcfdfdfdfdfefdfdfefdfdfefdfdfdfdfdfefdfefefefefefdfefefdfdfefdfefbfdfdf3fcfde7f9fddef5fdd5f0fccaebf9c0e5f5b8e1f1b0ddeea7d7e9a1d3e599cee08fc7d983c0d27ab9cb76b5c773b4c66eb1c4",
        "69aec164acbe61adbe5facbe5baabb59acbc55acbc52abba4babbb46abba42abb940adbb3eb0bb38b0bb32afba2baeb826adb71daeb616b1b713b5b910b8bb0dbfbe05c3c104c8c403c9c502ccc700d4cc03ddd10de9dd06f3e505f3e605f3e806f8ee05fcf305fdf50dfcf723fbf946fcfd70fdfe64fcfe56fbfc59fcfb55fcfc59fcfc6bfbfba0fdfeeafffffbffffc7e1e163a6a60d656a004648204e4d3b625c738f79648879087a6a00d4c01ae6db09434700191f012b3000262b00262c00262c01262b01272b01272c01272c01282d00282d01282d01282d01292d012b2f012d2f033435013232196d6a20827d134b44376857ede2b1c8c0888f997f33574e0d3936093536082e3102262a03262a022227011f24001d22001b20001a1f011f2501202501202501202601212701222802222902232a02242a03252b03252b04262c05272e05282e062830062930072930072a30082a31092b320a2d340b2f350d303610323915363b1b3b3e223e412842423147453c4c484f574f7f7460",
        "8f7f67706d5c7a7260897c65908068a08b6da48969ac9172cdb696af987a8f7a619e8a6fb29e83a99d886f776d445c5d37575b2b5257234d541e4b531a4952194952174952164952164952164952164a53164b54174c55184f581c535c1e575f285f68195f696ea3abffffffd1d9dc8199a4e7eceefffffffefdfdfefefdfefefefffefefffefdfffefefffefefdfefef5fcfdeff9fde9f6fde5f3fde2f1fcdff0fcdbedfbd7ebf9d4e9f8d3e9f9d4eaf9d5eafad7ecfbdaeefcddf1fce1f3fce6f6fdebf9fdf2fcfdf8fdfdfdfdfdfefdfdfefdfdfefdfdfefdfdfefdfdfefdfefefdfdfefefdfefdfefbfdfef1fcfde6f9fdddf4fcd5f0fcccebf9c4e6f6bce2f2b2dceda8d5e79dcee092c5d98abed284bace7eb8cb79b5c976b3c774b1c671b0c46eb2c570b5c96db6c969b5c766b5c661b5c55bb3c356b4c351b5c34db6c34cbbc748bbc641bac438b9c32ebac326bbc224bfc420c5c919cccc10d0cd09d7d204dcd400ddd300e1d607eadf14f4e912f8ef0ffbf204faf205faf408fcf8",
        "12fdf922fcfa38fcfb4efcfc63fcfd78fdfe8ffdfe8afdfe80fdfe7efdfd91fbfbcbfffffffffffdfafab0d3d24d96970d5b5d024445224d49395e584b72687a907645705f00816d06ead424dfd40b383a001b21012a2f00252a00262c01262b00262b01272c01272c01282d01282d01292e01292e01292e012a2e012b2f012c30012e300235360238371c8c870f635e1450496e8a6ffff0b589906972846e17413d0e3938032c2f02262a02262b001e23001d23012025011d22011b21011a1f011f2501202601202601212602212702222802232903242a03242b03252c04262c05272d05272e06282f062930072a31092b330a2d350b2e360b2f370d30370e313910333912353b16383d1b3b3f2440423147463f4e4a4c554e565a50696555a28869bfa07aa88f6eb29471be9d76d8ae7fe0b386efcd9fe0b684d0a474dbb991e3caa5b4a08572706358676349616037575a2c53592852582350581e4e57194b54174952174952164952164a53164a54174b55184e571a515a1e555e286069",
        "1b616b649da4ffffffcfd7da738c97e6eaecfffffffafbfbfafcfef5fbfef2fafdf4f9fef5fafdf8fbfdfcfdfefffffefffffefbfffef4fdfeeffafdebf8fde8f6fde5f4fde2f2fddff1fcdef0fdddeffcdceffbddf1fddff2fde2f4fde6f6fdeaf8fdeffbfdf4fcfdfafdfdfdfdfdfefefefefdfdfefdfdfefefdfefdfdfefdfdfefdfefefdfdfefefefbfdfdf1fdfde9fafde2f5fdd8f0fcceebfac4e5f5b9dff0aed7e9a4d0e39bc8dd93c2d78dbed388bbcf82b7cb7fb6c97cb4c97cb6cb7cb7cd7ab8cd79bacd77bbce75bcce73bdcf71c0d06bc1d067c3d166c6d363cad55ecbd654c9d448c7d13cc7cf35cad037d1d437d8d92ddedc1de2dc0ee4dc02eadf01f0e30cf3e61bf9f020fcf716fcf80efcf818fcf923fdfb2dfcfc3ffcfc55fcfd66fbfd72fcfd80fdfd92fdfea6fdfeb7fefeaffdfdb3fbfce4fffffffffffaf6f6a7ced04395960559590038391e44443b5f5839635b537666849a752d6d580088710bf1d92cd6d10c3135001c23012a2f00252a01262b00262c01262c",
        "01272c01272c01282d01282d01292e012930012a30012b30012c30022f33012f32013133033b3a094e4d1d99930f5550206359c2c297d3cb9b677b60546e5f053234073335053033042b2f001f25264549173237001a20011c22001a2000191e011f2501202601202601212702222802232902242a03242b03242b04252c04262d04262d05282f062930072a31072b33082d340a2e360c30380e333a10353c14363e17393f1a3b401e3e412341432a454533494841504b575c516f695783745d9a8264d2aa7debc591e1b67ff0c187fcd6a1ffedc3fddea0fbd7a0fce6bdf2daafc2a68194836a7b7a6b606f684d66643d5d6030565c28535a2250581d4d56194a53174951174952174a53164b54184c56194e571a50591d535d265b65185a645f9aa1ffffffd0d9dd7c96a0e3e8eafcfeffecf5fae8f4fbe6f2fbe6f1fbe4effae1eefadfedf9ddecf8ddecf8e0edf8e5f0f9e9f3f9eff6faf2f9fbf0f9fbecf9fce9f7fce6f6fce5f5fce4f5fce4f5fce3f5fbe4f6fce5f6fce7f8fbe9f8fb",
        "edfafcf2fcfcf7fdfcfbfdfbfdfdfcfdfdfcfcfcfbfdfcfcfcfcfcfcfcfcfcfcfcfcfcfbfbfcfcfbfbfbf8fbfbf0fafbe6f8fbddf3fad2edf9c6e6f7bce0f2b2d9ecacd5e7a5cfe29dc8dd97c3d890bed38abacf88b9cd89bace8abdd28ac0d587bed385bfd384c0d582c1d580c3d680c7d87dcada7ccddd7dd2e076d4e16ad3df5fd2dd56d4dd52dae054e1e452e7e844ebea32ede926eeea1df0ea1df4ec2af8f23afbf740fcfb39fdfc38fcfa43fcfb52fcfc63fcfd6efcfc7cfcfd88fdfe91fcfd98fcfda4fcfdb3fdfdc2fdfdcdfdfddefcfdf9fffffffffff1f4f495c8c8358f92035c5f063b3c284847426661426b62386155637e6781936f1a654e00967910f7e029cdc60b292d001d2301282d00252a00262b00262c00272c00272c01272d01282d01292e012a2f002a30012a30012b31012d32012e330130340133360134360446451772701b958c13645a56856df3e2ad70866b657d64284f4b023033042e32032a2f03272b0120251834390d292e001c21011c21001a1f00191e",
        "011f2501202501212601222701222802232902242a03252b04262c04272d04272e05282f052930062930072b32082c34092e360a2f380b30380c323a0f343c13373f183c422040452b4748364e4c435550505c545e63566e6b59827760a08a6cbd9b75d9a977fad194ffeebcffeec4fefbe3fdfdddfefae1fffef2fee9bbe5bb86c1a380998c74777a6d5c6e69486464395c5f2c565c2552592050581d4e571b4d56194c55194c55184c55184d57194e581b50591d535d265c65185761548d93f5fbfbd3dcdf8da4adf2f4f6fffffff3fbfff5fcfff5fcfff5fbfff4fbfff3fafff0f8fff0f8fff0f7ffeff7ffedf7ffebf5ffecf6ffeff8fff3fcfff9fffffbfffffbfffffafffffafffffafffff9fffff9fffff9fffff9fffff9fffff9fffffafffffbfffffdfefffefffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff9ffffefffffe7fcffe2f9ffdbf4ffd4f1ffc1e2f1b2d7e8a2cade96c1d692bed391bed293c0d596c2d893c3d991c3d9",
        "8fc3d88ec4da8dc6db8fcade91d0e38ed3e48dd8e784d9e879dae86cdce765dfe963e5ec62edf05ef3f356f5f44df8f548f9f648f9f649fbf853fcfa66fdfb6afcfc5cfbfc5bfbfc66fbfc71fbfb74fcfc7efcfc89fcfc91fcfc9dfcfca8fcfcb5fcfcbffcfdc6fcfddafdfcedfdfdffffffffffffe8f2f288c4c53797980d6767023839294342516a65527267496a5e4a6a5890997586987b0d5d4d009a7c10f7e423c2bd062225001e2501272c00252a00262b01272c01272d00282d01282d01292e01292f012a30012b30002b31012c32012e33013035013136013438003437084243095654259995149284236f5fc2c29ab3b7903e61535c776a07383b063337032d3201262b012429012328001c22001d23011e23011b21001a1f00191e01202602202601212701222801222902232a02242a03242b04252c04262d05272e05282f062931062a31072a32082c34092d350a2f370b30380c31390e333c12373e173b421e404629484b3a51504f5d576260518172579f8765b2956ec7a072",
        "e1b079f9cc8bfee9aefdfde5fefffffdfdfdfdfcfdfdfffdfef7cffad79edbb78dae9c818a87746e786d596e694966663c6063325c612c595f27565f23545d21535c1f535d1e525c1d535d1e535d1d525c1f525c255a6414535d518b93f9ffffeaedf093a4aa8d9ea690a0a88b9ca48e9ea48e9ea58e9da48a9ca4879ca5879ba4869ca4859ca5869ea689a1a98ca4ab8da4ab8da4aa90a6ad92a9b192aab196acb29aafb4a0b4b8aabcbdb5c5c3beccc9ccd3cfd8dcd4e1e3d8eae8dbf0eddcf8f0dcfff7e3fff9e4fef4def6f1e0eeecdee9e7dae2e4d9dae0d8d3ddd6c9d8d4c1d2d0bcceccb9cacab9c8c8b9c8c8b7c6c7b3c3c3b1c0c1afbebfb1c2c3a9b5b7e6eaedb2d4e69dc6db9dc6db9bc4da9cc5db9cc6dc9cc7dd99c6dc99c7dd99cae09bcde29ed1e69fd7e9a8deeeb9eefbb2f3feb0f5fdb1f8ffb2fbffb1ffffb1ffffb0ffffb2ffffb4ffffb5ffffbdffffc4ffffc8ffffccfeffd1ffffd5ffffd5ffffd9ffffddffffddffffdeffffe1ffffe4ffffe8ffffeefffff3ffff",
        "f8fffffdfffffffffffffeffffffffdbeded7fc6c63093920e605d003c3b1a43445b736b6b867654705e5069565f7158aaa579819878035f5101a98912fce51eb7b4051e2200212701272c01242a00262b01272d01282d01292e012a2f01292f012b30012b30012c31002c32012e33012f3401313501333701363902393c044041115b5810696525b3aa0e837081997be9ddb248705f38675f2d5858002f34053136022c3102272c02242a012227022127011f24011d22001b21011a2000191f02202702212702212802232a03242b03242c03252d04262e05272f062931072932072b33082d35082e370a30380a313b0b333c0d353e0e3640103740113942143b441c414725474c34505241575576786bcec1b1d5c6b5decbb5e0caaee7caa8f7d5adffeac1fffcdcfefff7fffefffefdfdfdfdfffdfdf1fdf5ccf9d9acdfc19db9ab919897847e887d667c784e6f703a646a2d6068255c661f5b651b59631655611455611555621555611756611856611b5561125460568d97f0f3f0d8cfbf",
        "a59d88928e7b787c6e677068636e695b68675464655062644a6064435d63405b61405d633d5d643b5d623a5d623a5d613a5c603a5d603b5d5f3b5c5e3e5e5e44616048645f4b6661546a625a6d636272676f7b6c7a8470848a72909479989b7ea1a384acad8bacaf8da3a88797a2848e9c838698807a957e668e7b5885744c7f713f776d366c652f635f2b5b5a2a565729535526505220474a2041460b2a2c4f6469ddebf39dc6dca4c9dea1c8dea2c8dea4cadfa2c9e09fc9dfa0cbe1a4cfe4a7d3e7a5d6eaa5d6ebaddcedd9f1fad3d7d9bac9cbc4d0d2c4d0d1c3d1d3c5d4d4c4d6d6c3d8d6c4dad9c6dddac8e2dccce8e1e3f0e7f5f6eeedf5eedef0e7cdede4c8ede6c8eae5c6e7e4c5e4e2c4e3e1c4e4e2c3e4e2c4e4e2c5e5e4c4e7e5c4e9e7c5eceac3eeecd9f8f680c6c81d8b8c1568680f3d390f373355756c8a9a886b7d645b6e566d7d64888c66c6bb89729073005c4c01a7890df6dd14a8a2021b1e00222801272c01252a01262b00272d01292f012a2f002a2f012a30012b31",
        "012c32012d33012e3301303401313501323601343800363a013b3e04444509525102544f2b9d971ebcad488366eeddb188a1881b595137706d08383c023136022c3201292d01262b012328012126011f25011e24001d22011c21001a20001a1f02202602212702222802232903242a03252c03252d04262e052830062831072a32072b33072b34092d360a30390b323c0b333d0d353e0e3640103741113842143b441b3f4723454b2f4e514057575b6156c0b197fffbe7fffffdfffffffcfffff9fdfff9fcfff7f9fcf7f8f9fbfafafefefdfffffffffffffffffffffffcfffffaf9f8f4edf1efe5ecebd8e5e6c7dbdebbd2d8aeccd39ec3cb94bcc48fb8bf82b0b877aab36fa4ae659ca75d9aa35796a0488993558e98aebab971776b3941342d342b232d2416211b0e1c180a1916021311000f0d000f0d000e0d000d0b000c0b000b0a000a09000807000605000605000807000908000907000a09000d0b00100d000f0e00100e00110f00110f001512001915001914001a1500251c003226",
        "003f2f004430004030003c30003f31004a3800533f025c47045947044e3f05473a05493a044d3c054938043b2e032e24032a22042f2604342b0416110d242bcbdce3bfdbeb9ec5dba6cadfa7cbe1a8cce2a8cce2a8cde3acd1e6add4e9add6eba6d4e8add8ebc2e3f2c6eaf9e0eaee3454551436391d3e421e43481e4b4f205656205f5c21655f266f64307f6f3e907b48a08658ac8f6fb79f63b8a045a98f24988010917a08897402796c006e64006a6100656000625e01645f026562046765046c6807726e077672297a774a84832a584d1f3b2d4c6d659ca58c9c947081805b8a8861908b61b2a264e9d8a06b968400695804ac8d05ecd608959000151800252a01272c00262b01262c00282d01292e012a30002b30002b31012c32012d33012e34012f3401313601333701353901363a00373a023d40044647034849045353186c695be4d828a586d5cd9dc6cdae265e55236865265c5d002d32033136022b3101272d012429002227002026011f25001e23011d22001b21001b20001a20",
        "02212702212702222802232802232903242b03252c04262d05272f052830062831072931072a32082b34082d360a2f380b30390b313a0d333b0f343e113740143942163b431c3e4625464b344f50525f5a7a6e58c9ad86dccfa9ded9cdfffefefefffff7f8f9eef2f4e5e9ecdfe4e7dce1e4d3dadfccd6dcccd7deced9e1cfdbe2d2dfe7d9e5eee2ecf2e6f0f6ecf5faf3fafef8fefffbfffffcfffffffffffffffffffffffffffffffffffffffffffffffefffff2fafcd3dee2c7d2d6b8c4cba1aeb5919ea48a969d859096828c907d888b7682856e7b7e67767a6474796173775c7276587074566f725470735171724c6f6f4668694264653f64643a6261345d5b3057552d55512a524c274f49244d452149421d423c19403b1b48410e443600442f04564004654a05815b03966802a37102b37c04ca8d07eab404efbe01e7af02dd9f02ce9101bb8401a37401886002705103664b03543e01241f759aaae4f1fa9fc5dda9cce2accde4aed0e5aed1e6b0d3e8b2d5eab4d8ebb4daedafd8ec",
        "b9ddefcde8f6bce2f5e0f8ffa2b1b4102f30040d09043024043728033929033b2a034330044e3803543f035c480470570a836713856a12856a11896b07856d047765046957035f4f035849025244035142024d3e02493c03493c03493c034137033f35033c3303332c002520153b33617c67aeb8a7d5c69dcba35cc19b59caa669c7a96bdcbd77fbe6b55b8f7f006a5808ac8c05e0c604868200141900272b00272c01262b01282d00282e01292f002a2f012b31012c32012d33012e33012f3401313601333801363a01373c01383c023a3e023d40044244054a4a0e5a5900625c65c0bc5fd8c2a6be8ff6ecc75182731758542a6a6906373b013137012d33012a2f01272c012429012127002025001e25011d23011c22001b21001a20001a2002212702212802222803232903232a04242b04252c05262e05272f062830072931072a32082c34082c36092e360a2f380b30390c323b0c333c0e353f103840133942173c431d404728484b3851524b5a565b605669604e98a38f87bca2afb2ac",
        "eeeaecfffffffffffffefefefcfefef2f9fce7f1f7d8e5eec7d8e3bccfdcb0c6d4a6bdcd9fb7c89bb5c49cb5c49fb6c5a1b9c7a5bccaabc1ceb1c5d1b8c9d6becfdbc7d6e0d0dce6d6e1eadde6eee4ecf3eaf1f6ecf3f9f4f9fefdfffffffffffffffffffffffffffffffffffffffffefffffbfffff8fcfff5fafef5fafef4fafef1f8fceef6fbecf6fbe9f5fae7f4f9e5f2f9e3f0f7e2f0f7e1eff7deedf6dcecf4daeaf2d8e9f0d9e8efdae9efd9e6edd7e5ebd5e1e9d6dfe7bfcbd35a7987132425001c1001413002563c01724c028c5d03a76f03ca8403e7a006ffcd0cffcf02ffb901e39b02c28402ae76029b6a017e5804583f002012335c64d4e9f4cadeeba6c9e1b0d1e6b3d3e8b7d7eab8d7ebb5d6eab5d7ecb5d8edbdddf0cae4f3cae7f8c2e5f7c7ebfbecf4f74e717306211e004937015039027754017b5700845e01976d01b08202cc9603dea706f0c011fee86afefa89fefb26fef817ffea08fcd101e6b601cc9e01c09400b58b01a57f019775008c6f018469017b63006f5b",
        "016956016050005649015347005043054d3c849984e9c384ecc56affe188f9d779f8de92fff7dd589e8b007f6906a58b04cfb504756e001a1f002b3000292e01292e012a2f012a2f002b30012b30002c31002d32012e34002f3501303501313700343901373c01393e023c40033d41034145064749084e4e0d58570e716b31968e94f0e692cda6fffad590ab9023645d216968144c50002e35023036012c3101292f01282c012429012127002025011e24001d23001c22001b21001a2000191f02212803222803222903232a03242b04252c04252d05272e062730062831072932072a33082b35092d36092e370a2f380b313a0c323c0d343d0f363f113840153b431a3e451d41482244482846492c484a364c4a44524a5152497caca046bda6749195bfc3cbf1f5f6fffffffcfcfcf7fcfdf0fbffeffaffe4f2fad1e3efc4d8e4bed2dfb8cddbb1c7d6a9c0d0a2bbcba1b9c8a3bac9a5bccca9c0d0b0c6d5b8ccdbbed1e0c4d5e3c9d9e7cfdeecd7e5f1e0ecf7eaf3fbf5f9fdfbfbfcfcfcfd",
        "fdfdfdfdfdfdfdfcfcfcfdfcf6fafcedf4fbe3eef9dbe8f5d4e3efcdddebc6d8e6bdd1e1b7cbdcb1c6d6a8bfd0a0bacb9db7c99bb5c695b1c18dabbc8aa8b98aa7b887a5b682a2b482a2b482a4b580a3b580a5b684a8b885aabaa4c0cdcad9e384a8b526505100302102453101523802724d02926403a47601ad8524bca05fbcab27bda009b38c029e7602926a018f660278580155400b312a85b1c1e4f0f8b7d5e7b6d4e8b9d7ebb9d7ebb7d6eab8d7ebbadaeebbdbf0c8e3f4d1e8f6cce6f7cce9f9ceecf9f3feffbcc9cb1d4243033a2d01856600372801442e036948037f5802956902b07a02d59202edac00f8cf05fff269ffff95ffff1cffff00ffe402fdc602e9a903ce9102bc8601ad7c01976e018765017c5e027358016b53016550015e4c015545015344015444025544015944004630637452f3dfa0ffffe6fbfbd8fffcea62a085008a7006b09303d1b6036b66011d23023438012f34002e32012d32012c31012c31002d32012d32012e33012f3401303501313601323801343a",
        "01373c013b40023f42034346044648084d4f0f5857155f5c25767018887ca3e2dea8e9d2fcfde7c4ccaf397766196563206263003238023238012e33012c31022a3002282d012328012127001f25001e24001d22001c22001c21011a2000191f02212803222804222904232a04242b05252d06272e062830062831072931072932082b33082c35092d370a2f380b30390b30390c313b0d333d0f353f10373f123840143a41163b42183b411b3d422241452744462a45453148454449475cb2a716b3a24e818895a5b2ced9defffffffffffff9fbfcf0f9fee8f6ffe4f3fdd9eaf7c9ddebbdd2e1b8cdddb5cbdbafc7d7abc2d1a9bfceaabfd0adc3d3b4c8d7bccfdec3d5e3cadae6d0dfebd4e3efdae7f3e3eef9edf5fdf5fafefdfdfefefdfefefdfdfefdfefefefefefdfefdfdfdf6fbfdedf6fde5f0fcdcebf7d4e5f2ccdfecc4d8e8bcd1e2b4cbdbaac4d5a1bdcf9bb8cb95b4c78faec289a9bd83a4b87c9fb3799bb0779aaf7599ad7297ab6f95a97096aa7199ac729bae6998ad90b4c6",
        "e9eff3b8d9e0356a71000606000707011313011313001212011c1900221c001d16021c17011b17001615001011000d0f031719000b0d49616ac9e5f3d5e6f1b6d5eabedaedbcd9ecbad8ecbcdaedbcdbf0c3e0f3daecf8d6ebf9cee8f9d2ebfad9effbe7f8fdfffdfd648d900a2323005b48017b5f02715801573b02865c03a17302b48203c49305d3a914dcc534e0d268e1d59be2d997e4d867e0d238d8c60ed2b703cca902c19b01ac86019a7601926e028667037d6003775b036f5603675103624e03624f036554036c5804745b0872571b755635704a8e8450f4eadaffffff88ba9c00856906917a04b79c01726c002f34003b3d003338003439013539013136002f34012f34002f34002f3401303501313601313701333801353a01383e013b41013f44024548094e500f5758115a591a625d387c7534918182c7bfd0faefeafdf1e4dfc75d836c1c6461316a6b083f4402363b023137012e33012a3001272d01252a012228012127001f25001e24001c22001c21001c21001b20001a1f",
        "03222904222a05242b04242c05252c06262e06272f072830072831072932082a33092c34092c350a2e370b2f390b2f390c303a0c313b0e333c0e343d0e343d10353e11363f11363e12373f163b42193c421a3c411e3f422743452942413a474642b9b201b4a8397d7f6e899a96b0bceceff0fffffffbfbfceff9fde6f5fde1effbd9eaf8cee1efc1d7e6b9cfe0b4cbdcb3cadab2c8d8b2c7d7b3c9d8b6cbdabbcfdec2d4e3c9dae7d0dfecd6e4f0dde9f5e4eefaecf5fdf4f9fef9fcfefdfdfefefdfefefefefefdfdfefdfefefdfdfbfdfdf5fbfdedf5fde3eefad9e8f5d2e3f0cbdeecc1d6e5b8cedfb1cadbabc5d6a4bfd29cb9cc96b4c891b0c48cacc086a7bb81a3b77ea1b57c9eb2799cb0779cb0779cb1789fb278a0b37ba3b775a0b587aec2e6ecf1cfeff446868e061f1e001615021918001716001c1a011e1c011d1c011c1c011d1c001c1b01191901141501121409191aa0bcc7e7f4fbc3def0bfdcf0c0dcefbedbefc3def2c4e1f4cde6f7e5f3fbddf0fcd8edfbdbf0fce1f4fd",
        "edf9fcffffffcbd6d9285457043029018b6b02916f06bc97032f2700201b002722012926012b28022a2905312b0b3e300c453405433204453108422f08362a032b24012823012622001a19000f0e011313000e0f000504000706000403000100000202000605000707000b09000f0c00110d021d141334252c3d217569439fb99c008d76009281019a8900585600444b046e7206656b14606714545a013b4101363c01333801313601303501303600313601323701333801343a01383c013b4001404502454a00484b1665661b68662067633979705c9c887dbfade4faf5eefcf5f5ecdb8e9d7c337068376e6d1f5355003a3f03373d013137012d3301293001272d01242a002228002026001f25001d24001c22001c21011c21001b20001a1f04232a04232b05242c06252c05252d06262e072730072730082831072932082b33082b34092c35092d370b2f390c30390c303a0c313b0c323b0c333c0d333d0f343d0f333c0f343c11363e12373e13373e16383e183a3f1d3d40213f411d3a39",
        "314c4d32c6c200b3ab2273755d808d7195a2c0ccd1fffffffffffff4fafceaf6fddfeffbd6e7f5cde1f0c6dbeac0d6e5bad1e1b9cedfb9cfdfbcd1e0bdd2e1c0d3e3c4d7e6c9dbe9d1e0eedae7f3e3eef9ebf3fcf1f7fef7fbfefbfdfdfdfdfefdfdfefefdfdfdfdfdfefefefefdfdfefdfdfbfdfdf4fafdebf4fde2eefadce9f6d4e5f2c9ddecc0d6e6b9d1e0b3ccdcaac5d7a1bed29bb9cc97b6c991b1c58aacc188a9be85a7bb82a4b87fa3b67ea2b57da2b67ca2b67ca3b77ba3b781a8bb7fa8bd7aa6bed6dfe8e7f8fb68a2aa0c2526000c0c021a1c00171900161801161801171901161901151700151703191b00050747575cd6eef8e2eef6c0ddf2c4dff2c7e1f3cde4f6cae5f9d9ecfaeff8fee1f3fde0f2fde5f5fdecf9fdf7fefef9fdfcfffeff779ca014343500775903a57b05cda4088e7d000000000f1100111300151700191a001d1c00211f002624002926002726002423002323002222001d1e011a1a001919001617011516000606162d31315f6930606a376770406f79",
        "4f7b835e848b678b936e9399799aa085a2a98eadb2a1b9bbb1c3c5b1c5c5b9d7d4c9e7e6ceece9cee7e5ccd4d7c9e5e6cdeaece1f5f7c3e1e430757a003c43033c4101373c01343901323701323701323800343900353a01373c013a3f013e42024347014b4e21717218676523716d458a7e71a78f9ec5a6ebf6f0fffffffdf4e2beb78a56877a4276732e5f60023e43043c4101343a013035012c3101292f01272c01242a012228002126011f25011d23011c22011c21011b20001b20001a1f04232b05242b05252c06252d06262e07262e07272f07272f072830082932082a33092b35092c350a2d370b2e370b2f380c30390c313a0c313b0d323b0e333c0f333c0e333b0f333c10343b10343b11353c12353c14373d16383d15373b183b3d14313326535720cbc900b6ac157876567a87517e90839ca9eff2f4fffffff4fbfce7f5fddfeffbd9e9f7d2e5f3cbdfefc5dae9c1d5e6bfd4e5bfd4e4c2d6e6c4d8e8c7daeaccddecd3e1efdae7f4e3eef9edf5fdf5fafdfbfdfdfdfefefefefe",
        "fefdfdfefdfdfefefdfefdfdfefefdfefdfdfefdfefafdfdf3fafdebf5fde3effadbeaf7d1e3f1c7dcebc1d7e6b9d1e2b1cadca8c4d6a1bfd19cbace98b7cb93b3c88fafc48bacc188aabf87aabe88abbf83a8bc82a7bc83a8be83a9bf83abbf84abc083adc381acc3d5e0e9f0f8fb69a4af0e303300171a021f2200171a00181b01191c01181b01171a01181b011c2004181b9ab4c1eaf8ffd3e7f5c8e2f4cce4f7d4eafad4ebfbe4f2fdf4fbfee7f6fde8f6fdecf8fef4fcfefafefefafcfcfeffffdbe4e5386769083a3200b28903b78d04dfbd02312e01090b011314001315001416001718001719011a1b011c1c011c1d011c1d011b1c011b1c011a1b01191a001617001517021a1d001012133235388492b6dbe6c0e4eebfe4eec4e7f2c7eaf5c9ebf6caecf8cdeffad3f2fcd8f4feddf6fee4f7fde6f6fbdcf1f8d6e9f2d9e7f0d7e6f0deecf3e6f6faf0fafcffffffdadddc79a6aa004d54004349013d4201393e01363b00353a01343901343a01353b01373c01393e013c41023f44",
        "014347055355257b791c6c68428a8193bea2d0dcb7f3f3e5fffffffffcf6e5d2a07f9a7f4f817b3e6c6a07454a09414602393e013439022f35012c3101292f01262c01252a012328012127001e24011d23011c22001c21001b20001b20001a1f05242c06252c06252d06252d07262e07272f07282f072830082932082932082a33092b340a2c360b2d370b2e370b2f390c30390c303a0c303a0c313a0d323b0e333b0e323b0e323b0f333b0e333a0f333a10333a12353c11343a10343911343913383c0d2a2e2166691adbd600c2b807706c4e74805481935a7a8ac0ccd3fffffffbffffe8f6fce1f2fcdaebf9d4e6f6d0e3f2ccdfefc8dcecc4d9eac4d8eac6d9ebcaddedd0e0f0d6e4f2ddeaf6e4eefaeaf3fdf1f8fdf9fbfdfdfdfdfefefefefefdfefdfefefdfdfefefefefdfdfefefefefefefdfdfdf8fdfef0f8fde7f1fcdfedf9d8e8f5cfe2efc3d8e8bbd2e4b3ccdeacc7d9a6c2d5a1bed39ebcd09bbace97b7cc95b4cb92b2c891b3c993b5ca8db0c589aec388aec389aec48bb0c5",
        "8cb2c78eb4c993b9cd8ab4cbc6d9e6f1f8fa80b7c319454a00191c022327011f22001e21011e21001f2203232600181b435f64d8eef9e5f0f8cce5f7d9ecf9d9edfcdaeefcf0f8fdf8fcfeebf8feeefafdf4fcfdfafefefbfefefbfefefbfcfcffffff8ab0b2183c3c006c5801c69c03e2ba0ea49401060701171900131500131601141700141800151800171901181b00191c00191d00191c00191c00191c00191c00181a02191c000e121d474b3b929aafcbd3a0b8c36a92a47398aa7096a97398ab7298ab749aaf7ba1b883aac08cb2c895bace9dc1d5a4c7dba9cbdfaed1e4b5d9e9c4e1ecdaebf1edf6f8feffffb2c1c346747b9fc6ce225e63013e43023e44013a4001383d01373c01363c01363c01373c01393e013c41013e4301424602494c0553560d64632d847c4c998aa5cfb0f9faeafdfdfffdfefefcebc1adb491628a7f4e7a751552550c484c063f4402383e013338012e34002b3001292f01272c01252a012228002026001e24001d23001c22011c21001b20001b20001a1f",
        "05252c06262d06262d06262d06262e07272f072730072830082931082a33092b33092b340a2c360b2d360b2e380b2f390c30390c303a0c303a0d313a0d313b0e323b0e323b0e323a0e323a0e323a0e31390e32390f333a0e32380e32380e31370e31360f353a08252b1f808412e6e000bdb303706c4c777f5b8796376173829aa6f0f2f3fffffff2fafce8f6fde2f1fbdbecf9d6e8f7d4e6f5d3e4f3d0e2f2cee0f0cfe1f0d3e4f3d8e8f5deebf7e4effbebf4fdf1f7fdf7fbfefcfdfdfefefdfefefefefefdfefefdfefdfdfefdfefefefefefefefefdfdfdfefef5fbfdedf6fde3f1fbddecf8d6e7f4cce0eec1d8e9bad2e3b4cddfaec9dca8c5d8a6c3d7a4c2d6a0c0d49dbed29dbdd29bbcd297b9cf97b8ce94b7cc92b6cb91b6cb8fb4c990b5cb93b8ce99bdd29bc1d58ab8d1c2d9e7fdfdff8cbfca16484e002024022e3301272b00262a01272b022b2f0222259db5bdedfaffddedf9daeefbdff1fde3f2fdf7fbfef9fefef1fbfef7fdfefbfefefdfefdfefefefefefefcfdfdfeffff",
        "eaf0f14a7e7f0a3a3301b99300daae26f8e2184243000c0f01181a00161800151900161900161900171a00171b00191c00191d001a1e001b1e001a1e001a1e001c1f022023000c0f204a4c51a5afbbd3daa1bac95c8da26b97ab6a97ac6f9bb276a2b981abc28bb5cc96bfd6a4cae1afd4e9b7daefc0e0f5cde8fbdaf2ffe7fbfff7fffffffffffffffffffefe9db3b7355d6670a3aec1f6ff749aa0003a40034348003c42013a4001393e01383e01393f013a3f013b40013e4201424701484a0450520a5c5d1a7471328e8272c1aacaf3e5fcfffffefffffef4d0cdc99c8ba2905b847c255f601552550b474b053e4302373d013237012e34012a3001282e01262c012429012228002025001f24001e23011d22011c21011c21011b21001a1f06252d06262e06272e06262e07262e07272f07272f082830082931092a33092b340a2c350b2c350b2d360c2e370c2e380c2f390c30390c303a0c313a0d303a0d313a0d313a0d313a0d323a0d31390e333b0f353d0d31380d31380c30370c3037",
        "0c30360c30350a333802242b31999b17ebe300c8be0177713e6a735785922e5b6c4e7281c3ced4fffffffbfefeeff9fdecf8fee7f4fde0effbddedf9deecf9dfedf9ddedf9ddebf8ddecf8e0edfae4f0fcebf3fdf0f7fdf5fafefafdfefdfefefdfdfdfefdfdfefefefefdfefefefefefefefefdfefefefefdfefef8fdfdf2fafdebf5fde2effadbeaf7d3e5f3cae0f0c3daebbed6e7b8d1e3b4cee1b1cde0aecbdeaac9dda8c8dca8c7dba6c6daa3c4d9a1c3d79ebfd49cbed39cbed49abed398bcd198bbd197bad195bad098bdd390b9d1bbd5e3f2f3f889bdca205b6300242a023035012d31032e3200232736585bdcedf6eef7fce0f3fde3f3fdeaf6fdfbfdfdfafdfdf8fdfefdfefefefefdfffefefefdfdfefefefefefefbfcfcffffffa8c6c8265150016e5802e3b409fbe157b9b2050c0d011a1d00181b00181c00191d00191d00191d00191d001a1e001b1f001c20001d20011d20001c20011c200221240013172b595c5faeb8c3d6dea4becc6090a6759eb377a0b67ca4bb82abc2",
        "8eb7ce9bc1d9a3c8deafd2e7badaefc2e0f4c9e4f8d3eafbdcf1fde8f9fdf6fcfdfdfcfcfffffff9fafb83a1a929545f598b9b84c0d3ace5f2c0e2e912555a01444a024146013e43013c41013b40003b41013d43013f4301414601474b0250520861630d6b6a1c7b754ab5a590e9ddf2fdfefffcf3f8eec5bcc09689a593759b912d68671f5b5c114e52074449043c4202363c013137012c3300292f01272d01252b012329012228012126011f25001e24001d23001d22011c21001b21001a1f06252d06262e07272e07262f07272f07272f072830082931092932092a330a2b340a2c350a2c350b2d350b2d360c2e380c2f370c2f380c30390c303a0c30390d313a0d31390d30390c30380c323a0c32390c31390c31380b30370b30370b30370b2f350a3035083036053238082b3252b6b81ef9f300d4c6007b76396b735b8b963562703660708ca2acf9f9f9fffffff3fafcecf8fde8f5fde7f4fde4f2fce3f1fce4f2fce5f2fce4f2fce5f2fce6f2fdeaf5fdf0f7fdf5fafdf9fcfdfcfdfd",
        "fefdfdfefdfdfdfdfdfefdfdfefefdfefefefefefefefdfefefdfdfafdfdf5fbfdeff7fde6f1fcdeedfad9eaf8d4e7f6cde3f3c7deefc5dceec1daecbbd8e9bad7e9b7d6e9b6d4e7b6d4e6b3d2e5afd0e4afd0e3aecde1a8c8dda2c4d99dbfd599bcd398bbd296bad294b9d094bad09bbed38db8d0afcfe1faf8fb99c9d51b576200212600343a03353b00242993abb3f5ffffecf6fbe4f5fdf2fafefffefdfcfefefbfdfefefefefefdfdfefdfefefdfefefefefefdfefdfdfdfefefef5f7f76495950d433901bf9c00f2cf4bfff8395652000f11021c1f001b1f001c20001c21011d22001e22001e22011f23001f2301202400202400202401212503252900161a38626775bec7c5d9e19db9c86795ab79a2b77aa3ba80a9c08bb3ca94bbd29cc2d9a7cce2b4d5ebbcdbf0c7e2f6d2eafbddf0fde5f7fef1fcfdfdfffffdfdfdfffffff2f6f776969e204a565988997ab4c961a1b8a6d3dfdcffff65969c00454b04494e014247013f44003e43013f4401404501434801454a014d51045f61",
        "066c6b0f7b7732b7ab65e8dae9fcfdfdf9eed7d6a9a3b697779c8d578a833472702463641351540a484c05404503393f01343a012f35012c3201292f01272d01242b012229012127012026011f25011e24011e23011d23011c22001c21001a2007262f08272e08272e08272f082830082830082831082931092a320a2a330a2b340a2c340b2d360b2d360b2d370c2e370c2f380d2f380d2f390c30390d313a062a330b30390d323a0c31390c323a0c323a0c323a0b31390a30380b30370a303709303708303606303606323800323812363e7cd6d71cfaf300dac9007d7634676e5e8e9a3e6a762f5b69577681d8dde0fffffffbfcfdf7fdfff6fcfff6fcfff6fcfff6fbfff7fbfff7fcfff8fdfff8fdfff9fdfffafefffbfffffbfffffdfefffdfefffcfdfffcfdfefdfefffcfdfefefefffefffffefefffffffffffffffdfefff8fcfff2f9ffecf6ffe8f5ffe4f3fddfeffbdaedfad6eaf9d1e8f7cee7f6cae5f5c8e4f4c5e1f3bfdef1bfddf0bddbeeb6d5e8b0cfe2a9c9dea3c5da9fc1d7",
        "9dc0d69cbfd69bbfd69abed59bbfd59bc0d69ec2d896bfd6b6d3e4f3f3f7addee63c757e04343b00363c2d5a5fe0f0f6f6fcfdebf9fdf7fcfefffefdfefdfdfdfefdfefefefefdfdfefdfefefdfdfefdfefefdfefefefefcfcfcffffffc4d7d73c6c6602756000f8d91cfef37dcdc8051a19011e21011d20001f2301212400222500232600232701232600232600232701232700242800242802292d001b1e3d6d717dc2cecddfe69cb8c86996ac7da3b97ea6bd85adc490b8cf99bfd79fc5dbabcee4b9d8ecc2dff3cee6fad9eefde1f4feeafafef7fdfefffffefcfcfdffffffebf0f16b8e961e444e4f798c71a8be68a0b46ba7bd8fbfd0d8fcfec4e1e5095a60014e5301484d01444900434801434701494c004a4d03515402595c0266660675721ab5ab43e7d8e5fefef6f4e8aec098709b875c908748827c2161621c5c5f16575a0a4b4f044348023c4202373d013238012e34012a3101282e00262c01242b012229012127002026001f25011e24011e24011e23011d22011b21001b1f",
        "07262e08272f08272f0828300928300828310829310929310a2a320a2b330a2b340a2c350a2c350b2d370b2e370c2e370c2f380d2f380d2f390e313a082d3637596116414909343c0c323a0b323b0b313a0a323a0a31390a313909313809313808313807313804313702323703363b003339244b5498eaec1dfaf300dccb007d7635666d6c98a346717c36616d3e6573afbfc7f8f9f9f3f4f5f7f8f8f6f7f7f5f6f6f4f6f7f4f6f6f5f6f7f5f6f6f6f6f7f7f6f6f8f7f7fbf8f6fef9f6fffbf7fffdf8fffffafffffdfffffefffffcfffdfafdfbf9fcfbf9fafaf9f9f9f9f9f9f8f8f9f8f8f9f8f7f9f8f7f9f8f7f9f9f7faf9f7f9f9f5f8f9f4f8faf1f7f9eff6f9f0f7faebf4faeff7fcd0e9f9b3d3eab7d5e9b1d0e4adcde2aacbe0a6c8dda4c5dba1c3d9a0c2d99fc1d89fc1d89cc0d79bc0d7a1c4d994bcd4c1daeaadb6ba5279800b3237002e338faab0fdfffff2fafbf9fdfefffefefdfdfefefdfdfefefefefefdfefdfefefdfefefdfefefefefdfdfefdfdfefefefefcfcfc82aeab",
        "1a5a4701c6ad03ffec6fffff4a6f6a00131603222500202400242800252901262a01262a00262a00262b01272b00272b00272c01282d022c31001f244a767b8cccd8ccdde59ebac9709bb180a7bb83aac08db3ca96bbd29cc1d7a5c8dfb1d2e8bbdaefc8e2f6d4eafcdef1fde7f7fef1fcfefbfffefefdfefcfbfcffffffe6eced5e838e2146514d76886ca0b76297ad679eb46fa9be70afc8c0e3edf1ffff57949a004e54045055014a4f01494d01494d014b4f04575a056264006264046c6a10b6ab37e8dbe5fdfbe5eade86ae8c4e887b3d7f7c377473195c5e1554590f4d520a4b4f044449023e4301393f01343a013037002d33012a3000272e00252c00242a012229002127012026001f25011e24011d24011d23011c21011c21001b1f08262f082730082831082831082831082831082931092931092a330a2c340a2c350a2d360b2d360b2e360b2e370c2f380c2f380c30380d30380d30390c2f392148510e39410a323a0b323b0a333b0a323a0a323a09313a08323a08323906333a",
        "05333a04323903343a02343a01373d033c42002e343d646a98f9fb0bf5e903dac600877c3b737580a9b24a747f4f7b8888a4ab455d5f3d585b405a5e3d595f3f5b614260664a666b566c6c5d6e6c66706a727567817e6a92876ba19068ad996bbaa46fc7b177ccb781cdb67dc4ac73b69f6fb09a6fa596709692758f8f77878d7882907e86968585998c799389708b836c878468818260777a60777b5f757b60757a64797e65787d60747ad5dbdedef1feb9d7ecb9d7ebb4d2e7b2d0e6afcfe3adcde1abcbe0a8c8dea3c4dba1c3daa0c2d99fc2daa0c4daaacde2c7d4d932585e1c3638001c1e1b474bdbe8eff9fefefbfdfdfffdfefefdfefefdfefefefefefefdfefefefefefefefdfefefdfdfefdfdfefefdfcfcfcffffffcde0df3e84790e776016f8e935fef794ded7092b2801232601222601252901272b01272b01282c01282d002a2e002a2f012b30012b30022d3102313600282c57808795d2dfcee0e79eb8ca759eb687abc189afc592b8ce9bc0d7a0c3daaacbe1b9d7ecc1def2",
        "cbe5f8d8ecfde2f3fdecfafef7fefefefefefffefefbfcfcffffffe1e8ea5b7f881f424d4972846698af6092a86498ae679fb571aac071b1c8a2cdddf4ffffc3dfe205626902575d015056014f5301515404595b03616100656505777411b8b036ebdeebfffecce1d7629f84377f75237271246a6b1255591053570a4b5005454b034146023d4201373e01343a013137012e35012b3200292f01262d00242b00232a002228002127002027012025011f24011e23001d22001c21011b1f011b2007272f0827300828310829310929310929310929320a29320a2a330a2b340b2c350b2d360c2d360c2e370c2e370c2f380d30380d30390d2f390c30380d313a082d360b30390b323b0b333c0a333c0a323b09323b08333b07333b06343c04363d04343b03353c02363d023940023c42013d43043c4100252c447a8063ffff01ddc805c7b30080773a696b86adb3a3bec175827b2e4847344c4c2744441b3c3d1635371233341132321132310f323010342f13372f143a31173c321a41331e4636",
        "224937274d382a4f39284e38204b35184c351452391152390f53390f533b0e523e0f594514684e1471561369500d60490a5142094439063e3206372d062f27042a220429220526200114153a545ecbd1d3d7ebf8bad8edbcd8ecbad7ebb6d4e8b2d0e5adcde3aacbe1a9cadfa8c9dea7c8dda9cadea2c5dcd6eaf68f9fa2355f65162929001619799297fcfffffafbfbfefefdfdfefdfefdfdfefefefefdfefefdfdfefefdfefdfdfefdfdfefdfdfefdfdfefefdfcfdfdfffefe84bdb8155f4f28b4a73dffff90ffff5f8b86001e2004292c00262901282c002a2e012a2e012c30012d31012f3301303401303602323702363a002d32618d939fd8e6d0e3eaa0baca7ea4ba8caec48fb3ca98bbd29fc2d9a3c6ddafd0e6bcd9efc5e0f4cee6f9dbedfde7f6fdf2fcfdfbfefefefefefdfefefbfcfcffffffdbe4e7567b8421404b4a72846495ac5e8da36192a86599af6ba2b873abc17eb7cc8ac5dcd9f2f8f9ffff4d9b9e005d62045d6101595d03606201656501666408807b09c5b835f3e6",
        "dffffda5cfc73f917e29776f166c6b105f61064c50084c5006484d034147023e43013b4101373e01353b013238012f35012d33002a3101282f01262c00242b00232a012228002127012026012025001e24001e23001d22011d2200191d0a404a0828310928310929310929320a29320a2a320a2a330a2a330b2b340b2c350b2c350c2d360c2e370c2e380c2f380c2f380d30390d30390d30390d30390c31390c323b0b323b0b333c0b333c0a333c09333c08333c08343d07363d063a4203373f03383e02383f023b42033f4502424801383f01303703343a00202736959b2afaee00b8a505b1a5006e644973739faea338594d3257531e4a461246430e413f0b403c08403b08433d07463e064a3f064f42085645065946075b4807604908644b08684c0972500a7f58097c560a775606815b03976802a06e02a97702b88301c49100d5a207e9c11fefdb02edda00eac800deaa00c89301b48201a477028e67017958016950034436022b20061f218fa4ade9f6febedcf1c2ddf0bcd8ecb7d5e9",
        "b4d2e7b2d1e7b2d1e7b0cfe5b0cfe3b1cfe3b1d0e4b9d7ebd7e0e546676e305458011516123133d3e4e8fefefefefdfdfdfefefefefefefefefffdfefdfdfdfafefefcfefefbfefdfcfdfdfdfdfdfefefefcfcfcffffffdfebea43978b12705c71f3f098fefeb2ede910444001292c01292c002a2d012c2f002e31012f3200303400323601343900353a02383d013a3f01373b68989ea4deebd4e4eba2bdcd81a8be91b2c693b5cb9abdd3a1c3daa8c9dfb6d4e9c0ddf1c8e2f5d3e9f9e0f0fdecf8fef7fdfdfefefefffefefefefefbfbfcffffffd4dde24e748023424d486d7f6494aa5e8da3608fa56395ab689cb26ea5bb75adc383bbd087c5ddb5deedf9ffffbadfe0027579046c6f04696b016969036c6a088f8700c9bb4df9ecd7f8f674bbb226887b216e6a0b5e6006565a02484c04474b024348023f44023c4101383e00363c01333a013339013036012e33012b3100292f00272d00252c01242a002229012228012127012026001f25001e24011d23001e2400171b08353f184f5b",
        "092931092931092a32092a320a2a330a2a330a2b340a2b340b2b340b2c350c2d360c2e360c2f370d2f380d30380d30390d31390d31390d31390c313a0b313a0b323b0b323b0b333c0b343c0a353d09343d08363e07373f063d45043c43033a41023e44023f45034a4f03515601373c022e35012f35012d32022e33001f263cb2b313d9ca00a898049084002a2a011b1a081313020707040b0b060c0d060b0c070c0c070d0d070e0f080f0f070e0e080f0f0912110812110811110914130914130a1312091916062221102725002b2002563e047754038e6503a27504c18c03dea205f5b60bffdb44ffff69ffff1affed09ffcf05efad03cb8f01b47e029a6d027f5b03644c04463a003c2c4e767cf3fdffd2e8f7c5e0f3c1dcf0bfdaeebdd9edbad7ecb9d6ebb7d4eab7d4eab9d7eabdd9ebb9d7eae1f3ff9ba7ac2c575e132b2c000a0b688083fbfffffafbfafcfdfdfffdfefdfdfefafdfdf6fdfef4fdfdf5fefdf6fdfef8fefefbfefefcfefefdfdfdfafcfcffffff96c9c5127a6443b5a6",
        "b3fffff4ffff6fa49c002928042f32002b2f012d3101303301313501333600353800373b01393e023d41013f4405414675a6aca5e2eecfe3eaa1bccd87adc392b4ca96b8ce9fc1d6a3c4daafcee3bedbeec3def2cce4f6d6ebfae2f2fdeffafef9fefefefefefefefefefefefbfcfcffffffcdd7dd47697623434e476c7d608fa45d8ca05f8da36291a86699af6da2b874aac07bb1c888bed396cce0a2d7ebe8f8fbfcffff44aeb000828105797a067c7c04aaa100d9c775f9eed5f1ef45aea3188479196a69065a5b06595c02494e014247013f45013d42023b4001383d01353a003238013137013136013035012c3301293001272e01262c01242b00232a012229002228012127012026001f25011f24011f2400191c042831164b5a1a424e0a29320a2a320a2a320a2a330b2b330a2b330a2b340a2b340b2c350b2d360c2e370c2e380c2f380d30380d30380d30390e313a0d323a0d323b0c323b0b323b0b333c0c353d0b343d0a363f09373f083840073941073d4504424a033e4602434a",
        "02464c03545a025e63023d42023137012e35012b31012b30012b3000252a07232918beb703a897023a3a0d2d2e5e7f8a42647145626e43606b42606a415f68425f67435e67445e66455e66455e65475f674b626a4b636b4d666d516a71536b724d666c59737894a0a33d4e4b001f17044031024c3902513d025a46026953027d6408896f1c8f793a97845a9c89399780179078078871027e6501735801624901543e024e3c013a2c083534accfdef2f9fecbe4f5cae2f4c6e0f3c4def2c3def2c4def1c2ddf0c5def1c4dff1c4dff2c7e1f2cae5f7e3eaf055737b2b595b010f0f0b2526ccdbdefdfefef7fbfcfdfdfdf8fdfeeefdfeebfdfdebfdfdebfdfdeafdfeedfdfef3fdfdf6fdfef8fdfef7fdfdfdfeffeaf1f03d9c8c14705963ede9a4fefed7f3f1134f49012f31022f32002f3401323600343801363a00383c003b3f003e4202414600444806454a7eadb4ace6f1d6e7eda3bdce8bb0c599bacf9bbdd3a2c2d9aacae0b8d5e8c1dcefc6e0f3d0e7f9dbedfce5f4fdf2fbfdfcfefe",
        "fffefefffefefefefefbfcfcffffffc5cfd540616d23424c496f7f6291a55d8b9e5f8da26290a66594ab6a9cb373a6bd79aec582b7ce90c4d99ed0e4a2d8edccecf7ffffffb7e7e7029a970c949000b5a80fd3c197f7efade4de1fa69814837c0e626202535504525501474c014044013d42013b4001393e01363c01343a013238013036012f35012e34012d33012b3101282f01272d01252c01242b01232a012329012228002127002126012024012025011d21012127124a581945501844500929320a2a320a2a330a2a330b2b340a2b340b2c350b2c350b2d360b2e370c2e380d2e380d2f380e30390d30390d313a0d323a0d333b0d323b0d343d0b333b0c353e0b39410a37400a3942093a42073c44073d4505444c03454c024a50014c5304676b036c71023c4302363c013137012b31022b30012b3001292e01292e002025023e43067d770038365b7c8194c0d25879873e606d3c5c693a5a673a59663a59653b59653c5b67405d69435f6c496671526e785a757d647e86718890758d95",
        "8ea3a9d4dcde667672001a1601241f010b0d000e10000e10000f10011213011716001e1b00221d00281f002a2000251d001e19001716011415011214010f13000d1102161a0004054d7481f2fdffd8eaf8cee6f7cfe6f8cde5f6cde5f7cee6f7d0e6f7d0e6f7cfe6f7d0e6f7d3e7f8cce4f5e9f9ffa8b2b5316366193835000c0c597477fdfffff5fcfcf6fefeecfdfde0fdfde1fdfde1fdfddefdfeddfdfde1fdfde6fdfdedfdfdeefdfef2fdfef0fcfcffffff98cec704735b359c8845fffd89ffff79aba600242403353801313501343801383b013b3e013d41013f4400434803484d00484e094f5482b6bbb0e9f3d8e8eeaac2d391b5ca9cbdd1a3c2d8a7c7dcb0cee3bed9ecc3ddefc8e0f3d3e9f9ddeffce9f5fdf5fcfdfdfefdfefefefffefefefdfefbfcfcffffffbfcbd337586424434c476b7b6391a55f8c9f608da1628fa56593a96999b071a1b97bacc480b4cc8cbfd597c9dea2d2e7acdcf0beeaf9f7fcfefcffff44cec800bcac33d6c68eede758c4bc079586137e79095b5c",
        "004f52024e5301474b013f44013c4101393f01373d01363b01343a013238013036012f34012d34012c32012b31012a2f01282e00272d01262c01242b00232a012329012228002127012026012025012025001b200c445119485418444f1845520929330a2a330a2a330a2b330b2b340b2c350b2c360c2d360c2e370c2e370d2f380d2f390e30390e313a0e313a0e323b0d313b0e333b0e353d0b333b0b353d0a3740093a42093a43093a43073e45063f4705444b03484f02505700535a05787c078388013f4602393f02343a012f35012d32022a30022a31022e35032e35032f35022d3200464a297172a3c8d7a7cad992adbc7495a87f9eaf809fb1809eb1819fb283a1b489a6b992aec09bb5c7a6bfd0b3cad9bed3e1c6d9e6cddfecdceaf4ffffff9ca6a003262001373001322b011211011112001617011819011a1b001b1c011e1f012122022223032123022123012122012021011e1f011d1e011d1f021d200118190d2e34c3dee6f5fbfed3e9fad9ecfbd7ecfbdaedfbdbedfcdbedfc",
        "d9edfbd9ecfbd9edfbdbedfbdaecfbdcf0fcf7f9fa617e842e5b5d030f0e041e1eb7cfd2feffffe4fbfbdcfdfdd7fdfcd6fdfdd2fdfccffdfcd0fdfdd5fdfddafdfde0fdfde4fdfde9fdfdedfdfdf4fefef4f6f72f9d8d0359452ee0cc27fef48ff9f5235750012c2f023437003539013a3d013e4101434602464901494e034f54004f540f5a5f8ac0c5b3edf5dbeaefabc4d697b9cea3c1d4a3c4daaccbe1bdd7eac4ddefc4ddf0cde4f6d7ebfbdff0fdeaf7fdf5fcfdfdfefdfefdfefffffefcfdfdf8fbfcffffffb4c7cf2e4a55375a66456b7d648fa4608ca0628da2628fa46592a86a97ae709eb47ba9c183b2ca8cbbd294c5db9fcfe4aad6ebbce4f4caf0fce7fafdffffffb1f4f04ae5da86eee72ebbae078c80126f6e03585c005054014a4e01474c014045013c4101393e00363c01353a013339013137013036012f34022e33012d32012b31012a3001292e01272d00262d01262c00252b012329012228002227002026001f2501212600191d083945194c5919434f194753194753",
        "0a2a340b2b340b2b340b2c350b2c350c2d350c2d370d2e380d2f370d2f380d2f380d30390f313a10323b12363f0e333c0d323b0d323b0e38400c39410a363f0a3a430a3c45093d45083e4607414905464d04484e04575b00686e089092079595024249023c4402353c033137023136012d32032f36033239033037032e34022e3504353c002d349ab4bcc5e5f4b9d0dc96b8cf9fbdd39ebcd09dbbce9bb8cc9ab7cc9cb9cda2bdd1aac5d7b2ccdeb9d1e2bfd6e7c4dbecc9dff0d1e5f3fcffffc9d1cc213a32003229025646002e26010a0d00131400151901181b011a1c011b1d001c1f001f21012021012022011f21001f21011f21011e21011f2100202302252700181b7196a1ffffffe2f0fbe0f1fde2f2fde4f3fde6f3fde6f4fde7f4fde8f5fde6f4fce2f2fce3f2fce1f0fafbffffbcc2c53f6e75244445000707466566f2ffffe4fcfbc6fcfbcbfdfdc8fdfcc1fcfcbdfbfbc3fcfbc7fcfcc8fdfcd1fdfdd5fdfcddfdfde5fdfde3fcfcffffffa7d8d0006b5609746303fdde31fff1",
        "7bc3bd00313002393b003639003a3d01404401474a014d5001505504575b00575b13646993c6ccb5eef5ddeaefb0c6d7a1c0d4a9c5d7abc8dcb7d2e6c6ddefc7dff0c8e0f2d2e6f8dbecfbe3f2fcedf9fdf8fdfdfdfdfdfefdfdfffffff5fafcf1f8fbffffffacbdc5233b4100020153768479a0b5628c9f6791a66791a76893a96b96ae6f9cb37aa7be83b1c988b7cf93c1d79dcbe0a7d3e8b4ddf0c6ebfad3f4fde5fcfefcfdfdfffefe8cece81db9ad1a9b920e7474015b5e025458014e5201474c013f44003d4201393f00363c00343a003238013137012f35012f35012d34012c32012b31012b3001292f01292f01272d01262d01252c01242a002329012228002127002126012127001b1f06323a18515e1944501a48551b48561d4d5a0b2a340b2c350c2c350c2c350c2c360c2d360d2e370d2f370d2f380e2f380d2f390f313b0b2b36224b53356c720730390e363e0c333c0d353e0c3c440a39420a3c45093f4708414907434b06474d044b5104595e037e7f10a5a40da8a700464d",
        "014249023a41023339022d33033237043c4303373f032e35032c3302303604343b002a33426a71d5eefbd3e5eea1bed199b8cd99b6ca96b4c994b3c795b3c799b6c9a0bcd0a8c3d7b0cbdcb8d1e2bfd5e6c5daead0e3f3ddedf9f8fcfeeaecea4c655d003228015847014f3f001111011416001719001a1d011d2001202201212300222401242601262801262801252701252701252701262801272a022c2e01292c1d4a4fe0eef4fafcfde9f6fcedf9feeff9fdf0fafef1fafef2fafdf2fbfdf0fafeeef9fef1f9fdf2fafdeff9fdfdfcfc6b7f85336567071e1e021e1ea6c5c7f8ffffc3faf8c0fcfabcfcfbb2fcfab0fbf8b4fcf8b7fcf8bbfcf9c2fdfbc4fdfccffdfdd7fdfddbfdfdeafdfdfbfcfc3fb09a00493708bb9f00f6cd47fbea356d69002e30033c3e003b3e014144014a4d01525501585c04606400626717727698cfd4b8f0f6dce8eeb1c7d8a6c3d6abc6d9aecaddc5dbebcbe0f0c4ddefcbe2f4d6eaf9ddeefce5f4fdf1fafefafdfefdfdfdfffffefffffee7f1f9e9f3f9",
        "ffffffa1b5be203e44000704000000274d55a5c0cf6893a66c96ab6c95ac6f99af729db475a2b980aec588b7cf90bed59cc8dda7d2e6b0daeec1e5f7cceefce0f9fef3fefdf6fcfdffffffbeeeeb33a9a61c7f81076d6f035e60015155024b50014348003e43003b4001383d01353b013339003136003035012f35012e34012d33012b32012a30012a2f01292f01282e00272d00262c01252c01242a012329012228002227012227011e2301262d15515f1b47521a48541b49561c4c5a2156650b2a330b2b340b2d350c2d350c2d360c2d360c2e370d2f370d2f380e30390e30390e303a0f313b10353f0c37410c37400d363e0d37400d39420c3b440b3b440a3e4608424a07464d054950034d5405595e037f8408a5a513bab701515601474d03404603373d023237043f4405474e05373f032f3703303702303702313803363e0a3c46b2ccd6d8f0fbbbd0dc9abacf9ebcd09ab8cd97b7cc98b7cc9cbacea4c0d4aec9dcb7d0e3bcd6e6bfd8e9c6dceed3e7f6e6f3fcf9fcfdfefdfd738581",
        "062923015f4c016b54001816001214011b1d001f2200222401242701272900292c002b2d012d2f013032013133013032013031012f31012f31023134063c3e00333588a8aefffffff1f9fcf5fcfef8fdfdf9fdfefbfefefbfefefafefdf9fefefafdfefcfefefbfefdf6fbfcfeffffcbced1416b701d4848000807375d5de5fdfed6fcfbabfcf9b5fdf9a9fbf7a2fbf5a2fbf4a8fbf5adfcf7b2fcf9b7fcf9c0fdfbccfdfcd2fdfde3fcfcefffffbde1dc037a6105645003deb205efc54ecbbc042e2d013b3d023e40014346014c4e015558015f62046b6e006f731e868a9fd7dbbef1f5dfeaefb2c7d9adc7d9afc9dbb8d1e3cbe0eec8dfefc6ddeecee4f5d7eafae0effdeaf6fdf4fcfdfafcfefefefefffffff3f7fbd0e2f2e6f0f8ffffff93abb215323700201b021817020c0c00282c94b4bf8bb0c46896ac729cb376a0b679a5bc7daac284b2ca94c0d79ac5dba6d0e4b0d9edbfe4f6c9ecfcddf7fdf3fefeeafbfdeefcfefefefefbfefe62b8b92383860f6e7004606202555a024a4e",
        "014247013e43013a3f01373c01353a013338013137013035012f35002e33012d33012b31012b3101292f01292f00292e01272d01262c01262c01252a0123290122280122270021260020241049581a4a571a47531b49551c4c5a2156661a56670b2b350b2c350c2d350d2d360d2e370d2f370e2e370e2f380e30380e30390f313a0f313a0f323c0d333c0d333d0d343d0c353f0d38420d3c450c3d460a3e4709414908474f064e5405545a045a60077f8402868a07b7b6046e71014e5403484f02343b023c41075a5c074c5205313904303703323a03333a02333a063a4100303a6c9299e2f9ffcfe0eaa4c1d4a4c1d5a0bdd29ebcd19ebcd19fbed2a6c3d7afcadeb8d1e3c1d8e9c5dbeccde2f2d9ecf9e7f5fcf8fbfcffffffb1bebc192f2b01362c03735d023d34020e12021c1f032427032a2d032d30042f3203313503373a033a3d043d3f043e41043f42043f42043d40053d3f053d3f053c3f0034383c7075ebf3f5fdfdfdfbfcfdfefefdfefdfdfefefdfefefefefefefefefefefefe",
        "fffefdfefdfdfdfefefcfdfdffffff7b8d92306a6c071c1c00191797bdbdf2ffffaaf8f59cfcf699fbf495faf293f9ef93f9f09bfbf39ffcf5a3fcf6affcf7c2fdfacffdfce1fdfdaafdfad2ffff5bb0a2004835079d8100dba923f0cf2c726e002728023f40014345014e5001585b016669057275007c7f219498acdee3c2f1f6e3ecf0bbcedeb1cbddb3cddfc6dcebd4e6f3c7ddefc6def0d1e6f6dcecfbe1f0fcecf7fdf5fcfdf9fcfdfffffffcfcfddce6f0bdd6e8e2eef6fefdfd88a2a812323400292102201c00131503201e000e10407278b8d0e173a3bc7da7be7da8bf81adc486b2ca8ebad19cc6dba6cee3aed5eabde1f4c9ebfbdbf4fdedfbfee2f7fee5fbfef6fefdfbfdfdffffffb9e5e52f95991a757808656903565b014a4f014247023e43013a3f01373c01353a013338013137013035012f34012d33002c33012c31002b31002b3001293001292f01282e00272d01262d01262b00242a012328012329001d210b404c1a4e5b1b47531c4a571d4c582357661753644b7d8a",
        "0b2c350c2d360c2d360d2e370e2f380e30380e30380e2f390e30390e313a0e323b0f333c0f333c0d333d0d353e0d353e0d38410d3b440c3d460b3f480a424b08454d064e5605565e05626705757a017f850ebdbd07878701565b05545a013e4405565a08676907444a06303904343b04333a04333b04353d053941023a421d565ed3e9efe0f2fab8cfe0a7c4d8a8c4d7a4c2d6a3c1d5a6c3d8acc8dcb3cee1b8d2e5bed7e9c4daedd1e4f4e1f0fce9f5fdf6fcfefbfcfdd2dbde3b504c002d2300483a00302600090c001b1d001f2100282a002f31003438003a3d003f4200484b00525400585900585a005558005154004a4d00464800464900414566898ef2f5f7fcfefefcfdfdfefdfdfefefefdfdfdfefefefefefefefefefefdfefefefdfefdfdfefefefdfdfdffffffd8dcde4e7a7c2555510000002b4d4ce0fbfcd1fcfa91faf38df9ef82f7ec85f7eb8af8ec8df9ee8df9ef92faf198fbf3abfdf8cdfdfdcffcf88cfbf282fffbc1e4e20c6e5c02483703b89101cf9f1fd1ba063435",
        "00393a014143014c4d01595b016b6d067d7e008e9125adb0b4e6eaccf5fae5edf2bdd1e0b7cfe0c0d6e7cfe2efcde2f0c5dceecce1f2d4e7f7ddeefce6f4fdf0f9fdf4fbfcfcfefeffffffe7edf2bed0e0b3cde0e5f0f7fcfbfa7b969d10353800443a03332d010e0e001b1a012521020b0a053237adc6cfa1c6da85b1c887b2c989b4cb91bbd297c1d69fc8deaed4eabbdff2c9eafad5f0fce7f6fdd8f1fde0f7fef3fdfefefefefdfdfdfefdfdf7fdfd5dbabd2383870e6c6f03595d014d52014449013f44013a3f01383d01363b013439003238013136012f34012d33012c32012c32012c32012b30012a3001292f00282e00272d01262d01262b00242a01252b001e2206343e18505d1947531b4a561d4d59235765174f60427684bde6f20b2c350c2e360c2f370d2f380e2f380e303a0e303a0e303a0e313a0f323b0f333c0f333d0e343e0e353e0e36400f38420d3b430c3e460c40480b444c0b495009505706565e046168037075007e8317c2c21ab3b1026a6d045a6004484e107878",
        "0d6d70073a4206333c05363d05353c04353d05373e053941074049003e4996b7bef0ffffd3e3eeaecbdfb1ccdeacc9dcaac7dbadc9ddb2cee1b7d2e4bcd5e7bfd8eac3dbedd2e6f6dfeffbe3f2fcf5fcfff3f6f8c7d5de5c7172071a18103c391b4947212f31273d402f5255335b5e366467396d713a787c3d8487408e91429b9c45abab4bb8b74fbbba50b5b452aaab559fa259989c559196a9c5c8fffffff6fcfdf9fbfcfffefefdfdfdfefefefefdfdfefdfefefdfefefefdfefefefefefefefefefefefefcfcfcffffff899ca1407d7e0d302d000e0c85adaee7ffff9af7f184f9ed7cf5e776f5e679f6e880f9ea83f8ea84f8eb7ffaed96fdf6c1fefba6fcf277fae863faeaaffffc73b4a9003c2b046d5401ab8204cfa6038677002b2c014444014a4b015758016a6b06838400a3a42ccccfccf6f8ddfcfee5eef2bfd3e2bed4e3cddfecd6e6f2cbdfedc7ddedcfe2f2d7e8f7e0f0fce9f6fef2fbfdf7fcfdfffffff6f8fac7d6e1acc4d6adc7d9e6f0f6f7f6f77c99a00d3234004c41",
        "03463c00070c00111101231f01262403201d00181b60949bd2e3ee8bb9d095bed494bed698c2d9a0c8dea7cfe5bbdef1ccebfbd2edfbdff3fcd4edfbdbf3fcebfafefdfefefffdfdfdfefefbfcfcffffffb4e5e62e969b15737606606302515601474c014146013c4101393d01373b01353a013338013136012f35012e34012d33012d32012c31002b31012a3000292f01282f01272d01262c00262c01262c012126022b33144e5d1a4853194a561c4d592457651b5261346875a9dae9afe8fd0c2d360d2d360d2e370d2f380e2f390f303a0f313b0f323c0f323c0f333d0f333d0f343e0f363f0f3740103a4410404a0e3e470d40490c424a0c464e0b52590a5c62076167056d73007d811db2b241dbd906898904696c096b6f1a938f0f5f6005363e063a4205373f05353d06363e063840073b430a414a00424d3e7c86eefbfee8f4fabed7e9b7d2e5b4cfe2b3cfe1b6d1e3b8d3e5b9d3e6bcd5e8c0d8eac8dfefd6e9f8dceefbd7ecfbe8f6fef6f8f9b9ccd9abb9bf8599a2a5bac6baceda",
        "c9ddead2eaf5def4fbeaf9fff3fdfff9fffffefffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff5fbfcfafdfdfefefefdfefdfefefefefefdfefefefefdfefefdfdfefefefefdfefefdfefdfdfdfcfcfcffffffe0e2e44e777c336465000f0e244b48d0f7f8c0fbf972f7ea76f5e56ef3e26ff5e470f6e472f6e572f6e571f7e68ffbf0abfdf673fbea52f8e25bf8e05cfbe7bff0ec1a7f6b01342601866901947102be9c013f3c013a3a024a49025655016667077f7f00afaf38dfe3e5fdfefeffffe8f0f3c4d6e3c8dae8d8e6f1d7e5f1cbdeedcee1efd5e5f3daeaf8e5f3fceef8fdf0f9fcf9feffffffffdbe3e9a7bfcea7c0d2afc8d8e5eff5f1f2f36f8c930e3637005a4f04494001060a000e1100060700272101312b01403901222015575fc7dbe2a7cee299c3d99fc8dea3cbe1acd2e8bcddf1c6e6f8cae8f9e0f3fcd4edfcdbf2fce8f9fdfbfdfefefefdfefefefefefefdfdfdfdfdfef7fefe5dbdbf1a7d820a656903545a",
        "014a4f014348013e42013a3e01373c02353a013339013136012f35012e34012e34002c33002c32012b31012a31012a3001292f01272d01272d01272d00252b00252b0f4b591949551948541b4c592255631e53612c606d97ccdc9cddf5a7e0f50d2e370d2e370d2f380e30390e313a0f313b0f323c10333d0f343d10343e0f353e0f363f0f3740103942103c450f3d460e41490e434b0c464e0c53590c5b620b676d0a6f7502878b11abab73ede918b3af048583239090289e9a0a5457033942063d45063840063840073840083941083c440840490a4a53055260b6d4ddf5ffffd5e5f1b9d5e9bed7e9c0d8eac0d8e9bfd7e9bfd7e9bed7e9c0d8eacde1f1d8e9f7d7e9f7d3e8f7e3f2fdf9fafa93aec09db6c7bfd1dcc6d7e4c6d8e2c5d7e1c3d6e0c4d6e1c6d7e3c7d9e4c8dae5cbdce7cddee9cde0ebd0e2edd5e6f0d9e9f3dbeaf4dcebf5ddecf7dfedf8e4f1f9e9f4fbebf6fbf2f9fbf7fbfcfdfdfdfdfefefdfdfdfdfefefefefefefdfdfefefefefdfefefdfefefefefdfdfdfdfcfd",
        "fffffffffefeffffff93a2a6396b6e122e2e00131078a9a8e0ffff83f4e967f5e365f3e169f4e26af5e25ef3df57f2de59f4e08df9eb8df9e94cf5dc38f3d93ff3da2af2d56efdec89c8be004c37034b3b01856601a07d018672012829014645025252026363077b7a00a7a544e7e8edfeffffffffe9f0f4c9d9e6d4e2efe0ebf5d7e6f1d0e1efd5e5f2d9e9f6dfeefae9f5fceff9fcf4fbfeffffffedf0f3b5c6d19bb4c5aac2d0aac3d3e5eef4eaecee647f860d3b3a00695a034d4500060b000f11000f1200080a001f1d014f42014f44024037002a2e78a5abd1e6f49ac7deabd0e5b1d5eab9dcf0bfe1f4c0e2f4dbf1fbd6effddbf2fde6f7fcfafdfdfffefefdfefdfdfefefefdfefefdfdfbfcfdfffffface4e6228f95126c71035a5e014e5201464a013f43013a3f01383c01363b013439013238003036012f35012e34012d33012d32002c32012b31012b31002a3001282e01272d01272d0022270b4552194d5a1947531b4c592155621f5562255a6889bed08fd0ea93d2eba6e0f7",
        "0d2f380d2f390e303a0f313a0e313b0f323c10333d10343e10353f1036400f3640103740103842103a43103c45103f480e454c0d49510d555d0c5a610d5f660d6f750c848801b6b48ff0ef4bdfd60baaa25fc1bd42a7a3054f5202444c05414a073a42073941083942093b440a3d460a4049104a52004a566399a4f9ffffe7f3f9c5ddefc8dfefc9dfefc7deefc6ddeec3dbedc3dbedc7ddeed0e4f3d0e4f3cfe2f2d2e6f5e2f1fbfefdfd99b2c0698da47093a87196ad7599b0759ab1799fb57ea4ba84a9c08baec591b4cb97b9cf9dbdd3a3c3d8abcadfb1cfe4b7d4e8bfdaedc8e1f2cde5f5d4eaf9ddeffbe5f4fdeef9fef5fdfefbfdfdfefdfefefefefefdfdfefdfefffefefefefefdfefefafdfdf8fbfdf6fbfdf9fdfefffffffffffff4f7f8d5e2e9e3e8eb6183872f53550003021d423dc5f6f7b6fbf656f4e166f4e360f4e257f2dd4ef0d94df0d84ff4df6df6e659f3de2aefd222eed123eed11eefd107f1d191f0e82c8573013224026d52037d5f02ab8b01473f013535014c4b",
        "015b5a0973710096914cd8d7f1fffffffffeeaf2f5d1e0ebe2ecf5e8f0f8dce9f3dae8f3ddeaf6deecf8e7f2fceff9fdf3fafdfdfffffbfcfccad5dc98b0be96b0c0a8bfcea4bdcde4edf3e4e9ea5a787e093e3b017c6a03574e00070d001315001315001215001215000d0f015c4c026251015f50011d1b1e5d62d6e4ebb3d9edb7d9edbedff1bddff1bbdff2daf0fbdbf1fedaf1fce6f7fdfafdfdfffefefdfdfdfefefefefefefefdfefefdfdfcfdfdfefefef2fcfd4bb1b7137379065f6302525601484c014145013c4000393d01373b00353a013338013237003036012f35012e34012d33012c32012d32002c32012a3001292f01292f002227083b461a515e1948531b4c591f52602156642158637ab3c587c7e384c3dd95d2eba1dcf40e303a0e303a0e313b0f323c0f323c10333d10343f113640103640103741103741103842113a44113b44103d461040490f485010575e0d575f0e5b6310696f137d8307b2b071f2ee9bf7f22cdfd29be7e250a4a2005a5e044f5505444b063e46",
        "083c45083c45093c450a3f480c424b0e48520f4f5a1d6776d6ebf0f6fdfedaebf7cde4f5d1e5f5cde3f2cbe1f1cae0f1cde2f1cde1f1cbe0f0c9deeecbe0f0d2e6f5dfeffafefffea0b6c2658aa17496ab7699ae7698ad789ab07ea1b683a6ba89acbf8eb0c493b4c99abacea0bfd3a6c5d9afcce0b4d0e4bbd5e8c3dcedcae2f2d2e7f8daedfae1f1fce5f3feedf8fdf5fdfdfdfefefefefefefefefefefefefdfefefefefbfdfef7fbfdf4fafcf5fafefbfefffffffff8fafce1e8edc3d3dc9fbbc9cee0e9b6c1c24a76791a3231000100609b9addffff78f4e754f6e258f4df49f0da3dedd539edd443f1d950f1dc29ecd009e8c80ae7c80ceac90beccc01eac82af2d984c9c300483702382d017456038767028770012b2a0147450153510b686500857f57c6c3eafcfcf4fefef0f3f6dde7f0e9f1f8eef4fae7f0f8e5eff7e5eff8e8f2fbeff7fcf4fafcfafeffffffffe2e7eba5b8c48da8b798b2c0a3bbc998b5c6dee8eee1e9ea59767c083f3a028c78055d5600080d001619001518",
        "00171a001719001819000c10003c35017d66016b58034035002a2d92b9bce6f4febedff2c5e4f4c1e2f5d8f0fbdef3fddef3fce7f8fdf8fdfefffefdfdfdfdfefdfdfefdfdfefefefefdfdf9fdfdf4fcfdfbfcfdffffff9fdee115838a0a666a02565b014b4f014448013e43013a3f01373c01353b013439013338013137013035012f34012e34012e34012d33002c32002b31012b3100252a03333c1652601b48541a4b571e515f2155621d525f6ea7b87fbed873b3ce86c4de91cee79ad5ed0f313b0f323c0f333c0f333d10333d10333e11353f113640113741113741103842113a44113b45113f48103d4610464f11565e10525b0f596012676d147d8213a2a252f0ebcefdfd80f6f2b5f6f145a6a1005e620b525709464d09424a0940490a3e470a3d470b3f480d434c0e475116525c04546589b8c4feffffebf5fbd6ebfad7eaf8d3e7f7d1e6f6d3e7f6d2e5f4c9deeec6dcecc3daebcadff0d3e7f6ddeef9feffffa1b5c164899f7495aa7093a87194a97497ac769bb17da1b784a8bd",
        "8aacc190b2c799b9ce9ebed3a3c2d7a8c7dbadcbe0b7d3e6c2dbedc9e1f2d0e7f7d6eafad9edfbe1f1fdebf7fdf5fcfdfcfefdfefdfdfefefdfefdfefefdfefcfdfdf7fbfdf5fbfdf8fdfffefffffcfdfee9eef1c6d4dca9bfcb9fb9c693b3c2c7dbe5d8d9da668384446969010d0a143a379ff1f2aefbf651f7e554f4df3defd637eed52beed42cedd52ce7cc13e7c408e5c103e0be04dfbd05e2bf06e6c200e5bd72f2e23d8c82002d20034d3b015f4702917001504401373501504e0d625e0d777066bab7e2f3f4e6f8f9f5f6f7e7ecf2eef3f8f3f7fbf2f7fbeff5fbeef5fbf2f7fdf8fbfdfcfdfdfffffff7f8f9bfcbd290a8b58fa8b693adbb9bb4c394b2c2e0eaefd2dddf48676d094d43029b81045d5500090f00191c00181c001a1d001b1e001a1e00191b00191b001517027b66028068027560002d2833888af4f6f9cbe9f8c8e7f8def3fce5f6fddff4fce7f8fdf7fcfdfffefdfefdfdfefdfdfefefdfefdfdfdfefef7fcfef2fbfdebf8fdf2fafdfffefeedfbfb38a2aa0b6c73",
        "035b61014f5302474b024045013c4101383d01353b00343a013339013238013036013035012f35012f34012e34012d33012b3200292f012a31134e5b1b4b571a49561d505c205461194e5b5f98a979b6d06ba9c379b6d084c0db8ec9e394cfe80f323d10333d10343e10343f10343f10353f113640113741113742113843123a44123b46123e49113e48154852135e650f4f57115159156167197a7f18979843e0dbd0ffffe8fcfed6faf545b5a803696a10565c0a474e0942490a424b0a414a0c3f480b40490d424b10475015505a0f55623c8493f0f9fcf7fcfde3f3fcdceffcdaedfbd8ecfadaecfad4e7f5c5dcedc3dbecc5dceecee2f2d3e7f6dcedf8ffffffa3b7c360859a7194a76f91a67092a77397ac779ab07ca0b583a6bb8aacc291b3c898b9ce9fc0d5a2c3d9aac9deb2cfe2b9d5e7bfdaecc5def0cce3f4d1e7f7d8ebfbe0f1fdeaf7fdf3fbfdfcfdfdfefdfdfefefdfefdfefcfdfdfafdfdfcfefffffffffffffff0f3f5cfdbe1acc2cd97b3c18faebe90afbea2becbdee7ee",
        "b4bbbb2954531d504f1d2e2d000201559f9ecbffff63f4e342f4de3df0d82eefd61cebd01febd119e0c208debb07deb902dab404ddb604deb704dbb401dbb224f3ce9ad8d0054e4201271d015440015e47017c61013531024b460f5c561568617eb9b4e5eeeee2eeeefcfafbf1f1f4f6f7f9fafbfbfafcfdf6f9fdf6fafdf9fbfefcfcfdffffffffffffdbe0e3a2b3bd8ba4b18ca5b28ca5b399b2c091afbfdee7edc9d6d83d616504554a04af92056057000a10011c1f001c1f011e21001f22001f23001f22011e20011f2100101400494003a88702a486025d4c015c5bb6d7d9eaf9ffd8f1faeefafde2f6fde9f9fdf6fcfdfffefdfefdfdfefdfefefdfdfefefdfdfefdf6fcfeedf9fde8f6fde4f3fde1f2fcfafcfcffffff8bd0d40a788009616702535802494e024247023e42013a3f01373c00363b013439013239013237013036013035012f35012f35012e34012d3300282e0e47531b4e5b1a49551c4e5b205461174d59508a9b71aec7619fb96facc677b4cf80bdd889c5e085c1dd",
        "10333e10343f10353f113540113540113640113741113842123843133a44133b45133e48133e4915464f18646b124d55124c55165b6222747a258f914ad0cdb4fcfaffffffe1fbf54dc4b1127877145e630b4e540b494f0d464e0b3f490c40480c414a0e424c104650134d571a5864106375b7d6deffffffeff8fce3f4fde2f2fde0f1fddeeefacfe3f2c5ddeec7deefcae0f1d1e5f4d5e8f8deeef9ffffffa9bac56084997091a66d90a56f92a77497ac789cb17ea1b785a8be8cafc592b4cc99bbd09fc1d6a7c8ddb5d2e5bbd6e9bad6e9bfdaecc5def0cbe2f4d1e7f7d9ecfae1f1fde9f6fdf2fcfefcfdfdfefdfefdfdfdfdfdfdfffefefffffffffffff7f9fad9e4e9b6cbd69bb8c78cadbe90b0c095b2c288aabbb0c8d5dce3e67a8f9014514f154a47081a1900010011312d92eff0acfbf434f2d834f0d524edd110e4c60edfc20cd6b501d6b103d8b302d3ad04d5ad03d7ad02d7ac05ddb203d9b161edd452a39900291d033429014d3b0174570153430339361258501b60568ab1ac",
        "e8ebebe0e7e7fffefef9f9f9fbfbfbfefefdfefefefdfdfdfdfdfefcfdfdfdfefefffffff1f1f2bcc4ca92a6b08ba2ae8ba2af87a0ad8ea8b88facbce0e8edc1d0d2335759045b4c05c3a407625a00080e001e21011e2100212401222500242700252801262901252701222400202200151601a78e02d4ab03a083003b3150a2a2fefcfdecfbfde7f9fceafbfdf5fcfdfffdfdfefdfefefefefefefefffdfdfdfdfdf6fdfdedf9fde6f5fdddeffcd8ebf9d1e7f7eaf5fbffffffe5f8f828969c08666c02555b014b50024549023f44013c4101393e01373c01343a013339013238013137013137013036013036013036002a2f0a424c1b505d1a49541c4e5b205462184c58467f8f6ba8c15894ae65a1bb6da9c373b0ca7cb9d57dbad57ebcd6113540113640113640113640113741113842123843123843133a45133b46143d47133e4815444e206e74154e55164b541859601f6b702b868748c1bb9ef3eefffeffdbf8f261c9b8277f7d1661670d4e540c4d540d4e570d424b0d414a0d404a",
        "0e424b10454f144b561b57630f5e6e64a6b5fdfffff7fcfdeaf7fde7f6fee6f5fddbedf8cce2f3c9e0f1cbe1f1cfe4f3d5e8f7d8ebf9e0effbffffffacbdc761859a6f92a66f91a77194a97598ac799cb280a5bb89adc48fb4c994b8ce9abdd3a4c6dab2d0e3b9d5e9bbd7eabbd7eac0daedc7e0f3cee5f7d5eafadceffce1f2fde9f7fdf3fbfdfdfefefdfdfdfefdfdfffffefffffffcfcfde3edf1c1d4dea4bfce94b5c694b5c594b4c495b4c491b1c18fb1c2c7d7e2c0c8c9426c6e0e44450f2f2e011b1700201c0109073b9c96b1ffff56f4e128f3d719eace04ddbd06d9b806d1ae03d1ac04d2ad03cfa804d0a704cea404d1a505dcad06d9a905c4965ecfc00a655301251c014838004f3b016f53053832124c441f554893afa8e7e7e6e2e4e4fffffffdfdfcfdfdfcfefefefefefefefdfdfefefdfdfdfefffffffffefedadcdea2aeb68ca0ab8da4af8ba3af8aa3b18ea8b78cabbbe1e9eeb5c7c82d595b046e5a06cba6055a53000c1200212300212401262901282b012a2d012d30",
        "012f31012f31012e31002b2c012a2b001e1f016e6202dcb703ba98024a3c0a6e6ad1e7e8f9ffffebfafbf6fdfdfffefefefefefefdfefefefefefefdfefefef6fcfeedf8fde6f5fddceefcd3e9f8cae2f3c5e0f1cfe5f3f9fcfdffffff79c5c9006b7205585d014c5202464b024146023d42013a3f01383d01363b013439023339013238013137013136023137002d32053a4119515e1a49551c4c592054611a4d5a39708064a0b7548fa65c97b0629eb769a5be71aec775b1cc76b3cd80bdd7113641113741113741113641123842123843123944133a44133b45143d47153f49143f49216b731a58601647511a525b1d606728777a4eb0a98ae3d8f8fdfde5f7f376d0be33827e1b626610545a0e51571256600d414a0e424b0f424b10424c11454e144a5418525d1d606d268092d9eff3fefefef2fafdedfafee7f6fcd6ebf8cce4f5cce3f3cce2f3d4e7f6d8ebf9daedfae6f3fcffffffaebec86285996f91a56f92a77396aa789baf7da1b684a9bf8cb1c792b7cd99bdd3a0c4daadcde2",
        "b8d6e9b9d7ebbad6ebbfdaedc4dff1c9e2f5d0e6f8d8edfcdff1fde5f4fdecf9fdf5fcfdfcfdfdfffefefffffffffffeeff5f8d1e3ecb2cedd9cbed097bacc9ebdce9fbdcc9abac999baca8eb3c4a9c6d5dce3e98aa0a224595d163c3e09231e00241d022521001f1a0e37326ef1eca4faf30ef2d512e7cb03debd04d7b903cba902cda805cea804c9a203c7a004ca9f05d7a705d3a605b99000ae7f2ed0aa40aa9d002d20032f25014a38005d45044b3e143b352352449fb2abe8e6e4e3e2dffffffffdfdfdfefdfefefefefefdfefefefdfdfdfdfefefffffffff1efeec2c6c999a9b090a5af8ea5b08da6b290aab791acba8fadbde5ecf1a7bebe204b4d046f5a03d3ac055951000f14002627002527012b2e01303301343601383a013c3d013d3e013c3d013a3b01373801353500363400312d02b19803ac8c03736000524870cbc4fffffff3fcfcfefefefefefefefefefefdfdfefefefefefef7fdfeedf9fde4f4fdd9ecfbd4e9f9c9e1f2c0daedc0dbedb9d7e9e3eff6feffffd7eff2",
        "137f87035b6101505502484d024347023f43013c4101393f02373d01363b02343a013339013238013138012e3403333a154f5c1b4a561b4c592054611c4f5c2f67765995ac4d879e558da55a95ad5f9ab366a2bb6da8c16ca8c176b2cc7ebbd5123742133842123842123842133843143944143a45143b45153c46153e48153b441c5c661d5e6716444d184c541e5960256a6f4d9c9a85cdc0f2faf7f6faf795d4c0408b841c616615565b104f57104f580f424c0f434c10424c11434d13454f144854174f5a1f5c67166b7e8bc5d3fffffff7fcfceffafde5f4fbd3e9f7cee5f6cde4f5cee4f4d6e9f8dbedfbddeffce9f4fcffffffafbfc96285997192a47194a77698ac7b9db280a3b887acc28fb4ca97bbd09ec1d6a7c9dfb5d4e8bbd8ecb8d7ebbcdaefc4dff2c9e3f4cde6f7d4eafbdbeefddff1fde5f5fdeffbfdf8fefefffffffffffef7fafce0eff6c6e1edb2d3e2a6cbdca3c7d8a6c8d9a7c8d8a0c2d39fc0d09ec0d093bacdc5dae6d5dadd588585124e4f123231022c2300392f",
        "01322a01322a010a082c968f9fffff47edd700e3be05dbb805d8b704cba802c7a303c69f04c39b03bf9704c59a03cd9e04be9002a57c029f79019d7541d0b80f725e01151001392c014333035e480f3a301e4438a4b1abece8e5e5e3dffffffffefdfdfefefefefefefefefefefdfdfdfdfdfffffffefcfadddbd8afb5b89fadb399abb494a9b392a9b594aebc91adbb94b1c0e9eff39db6b815474902635002b492024c4500181c002d2d012b2c013435013c3d024142024647024b4b014e4f024f4f024f4f024d4d02494901464501434202262502675c02b29803937c01524415968be6f4f4fefefefcfcfdfefefefefefdfefefefefefef8fdfeeefafde6f6fdd7ebfad0e6f7c8e0f2bcd7e9bbd6e8b8d4e6afcee1bed8e7f3fbfcffffff63aeb3005f6605555a024a4f024449024045023c42023a4002383e02363d02353b01343a023238023137012f35124c581c4e5b1b4d5a1e52601d505d295f6e508ba24a829a4e869d528ba35792aa5d98b0639eb7629eb76ba6bf74b0c97bb8d2",
        "133843133944143944143944133a44143a45153b46153c47153d48153c47174854185a6619464f1a4d561d525a286b71448f9070b7aae7f1eafffcfbbcd9bd5394881e616519575e15545c14505810414a11434d11434c12434e144550154853174e591c56631e6574439cb2f0fbfdfefefdf2fbfddef0fbd2e9f8d0e7f6cfe5f5d0e5f5d9ebfadeeffce1f2fdeff7fdffffffb3c2cb63869a6f91a37193a7789aaf7ea1b684a8be88aec490b6cd9abfd5a6c8ddb3d3e5b9d8eab9d9ebbcdaedc1def0c6e2f4cde6f7d3eafad6edfcdbf0fde1f5feebf9fef7fdfefffffefefefeeff7fcd4ebf5bbdfeeb4dcedb6dbebb6d9e8b7d9e8b4d7e6acd1e0a7cbdba7ccdb9cc4d5a6cbdbe0eaf2afc0c12c736f0c3d3b092c27004f3e02453801372e023f330019130e312f54eee398f6ed01ddbc06dfbb05dab703c6a203c49e02c29b03ba9302ba9003c79b03bb8f02987202906b02997300956e0ca6831fb7a2003b2b011c18003c30024c3b0945351f382ca6b4ade5e0dbe5e1dcfffffffefdfd",
        "fffdfefefefefefdfdfdfdfdfdfefffffffff6f2eccdccc9adb4b7a6b2b7a2b1b89baeb796acb798b0bd94b0be96b3c2e6ecef91abac0f494a037d6602a783023029000f14032e2f043234043e4003494a025050005756006161006a69006d6c00747100797500706e006665005f5d005452004444003c3a009a8800917b05584800423c8bd1cefffffffbfcfcfcfdfdfefdfdfefdfef8fdfef0fcfde8f7fdd8edfbd1e7f8c6e0f0b9d4e8b7d4e7b5d2e4accadcabc9dba0c4d8d7e7effdffffc7e4e7066c7404585d024c5103454a024045023d42023b4002393f02373d02363c02343a02343a002f340e48531e525f1d4e5a1f53611d515f215765458096467e95487f964d859b528aa1558fa65b96ae5b96af609bb469a5bd73aec779b7d1143945143a45143a45153a46153b46153c47163d47163e48173f49163f491753601747501c4a531d515a2260673e8488559c95d2e3d2ffffffd9d9b86f9f8a26666b1d5b6015545b144e5711424b12424c12434d13444d154550164753174b56",
        "1b535e245e6c257990b4e0eafffffff6fbfde0f3fdd7ecfbd0e7f7cee5f5d1e6f6dbedfadff0fbe3f3fdf3f9fdffffffb6c4ce64869a7191a47293a7779baf7fa3b888adc291b6cb97bdd19ec4d8accfe2b7d8ebb9daecb8d9ecbcdbeec1dff1c6e2f4cce7f7d2ebfad5eefbdcf2fbeaf7fcf5fbfcf8fcfceaf6fadbf1facaecf8c1e8f6bee7f5c0e8f5c0e6f4c0e5f3bee4f1b9dfeeb2d9e9abd4e5a9d2e2a9d1e1c8e2eee2e5e9779c9c16615e0b2f2c033127016550014d3e014739024e3c011b160605051baba096fcf847e8ce00deb706dab803c6a103c09803bb9402b88e02b98f02b68f039b76028661028261028564028b68008d6418bea1097866001b14013027023d31034d3b1a3729a9b0aae4e0dce6e2ddfffffffdfdfdfefdfdfefdfefefdfdfdfdfefffffffffcf7eee4d9c7c6c2afb7bbaab5baa5b4bba0b2bb9bb0bb9bb3bf9ab4c2a2bdcaecf0f3859f9e093a3803725c038e7301342b001819003433003d3c005955006a6500777300878302969105a7a006b3a908bfb3",
        "0ed4c612ded110d0c413c0b712b2a915a39b1a9c95168b83119d90069a8a007666003d331a9388e4f9f8fafefefffdfdfbfcfcfcfdfdf6fdfdebf8fddceffcd4eafac8e1f2b9d6e9b7d4e7b2cfe3a8c6daa5c3d7a3c3d69bbed2adc8d9eefafcfcffff4f9aa200565c06505503474c024146023e44023b4102393f02383e03373c03363c0131360a414b1d56621e4f5b2053601f53602056633c778b40798e41788d467d924b829850879e538da4548ea65993ab5f9ab367a3bc71adc676b3cc153b46163b46163b47163c47163c47163d48183f49183e4918404a1a4a5617495219464e1e4d5720545c337076468c8daec3b0ffffffeae5d089a785306a6d22595f185158144e5712434d12434d13434d13444e14454f174752184a561a4f5a22596623677a6cb0c3fefffffcfdfde6f5fdd7edfbd2e9f8cfe6f6d2e7f7dcedfae3f2fde6f4fdf4f9fcffffffb9c7d163869a7090a37495a97b9db17fa3b886abc08db4c99dc4d8b6d6e7c8e4f4cce9fac9e7f9cce9fbd5eefedcf2ffe2f5ff",
        "e7f8ffeffcfff6fffffefffffffffffffffff9ffffedfaffe4f6ffe6f6ffe6f7ffedfafff3fcfff1fbffeefaffe7f8ffe1f6ffdcf2ffdaf0fcdcf0fbd5ecf8e2eff7ced5d6448584074742072b2200513e02785e015e4a01624c01543f011a16000000095c5136eddaa3f2e803e1b804dbb302c29c03ba9503b89002b88c02ad84029c79027d5e027355027859027a5b027b5c027d5b058b661cbca0024030011713033e31044434193f2eafb1ace5e1dee6e2defffffffefdfdfefefefefefefefdfefdfefffffffefcf2e7e4d8ccc5c3c1b6bcbfadb7bca8b6bda3b4bd9fb3bd9fb5c19db6c4a9c2d0f2f4f784a0a106413e056d58066351010c0a045f4f05ae900ba8905cccc392ebe7acefecbaf0eec5f3f2cff6f5d3f8f6d7faf7ddfefbe5ffffe9ffffeaffffeeffffeeffffe2ffffd9ffffc0ffffaefffd9af9f48ef2eb95e7e28dc4c2d8ebed92f5efecfbf9fffffff6fcfcf5fdfdecf9fddaeffccbe4f4bbd7eab8d5e7b2cfe2a6c5d8a0c0d49dbdd198bace99bacc93b5cacfdfe7",
        "faffffbad9dd02606705535802484e024248023e44033b4203394003383f03373e023338063a411b55621e515c20535f2154612054623670833d768b3c748840768c43798f487e944d849b4e869c518aa15992a95f99b265a1bb6ba8c289c3da173d48173d48173d48173e49163d48183f4a133c47174b551a47521a505b19454e1d4a541f5159295f653b7d8282a89afffbecf1ecde9dac8d3e767523575d1b4d55184d5616475115454f14444e13444e1445501646511849541a4d591d546124606f318499d5eff4fffffff2f9fdd9effcd1e8f7cfe6f6d4e8f8dceefbe4f4fdeaf7fef8fbfcffffffbccbd364889b7091a37496a87a9cb081a5b98bafc38eb5c9a1c9deb7d3e1c0d4d9c0d4d7b9d0d4b5cdd2b7ced2bbd0d3bcd1d3b9ced0b8cdcfb7cfd0b5cfcfb2cfceb0d1cfadd2d0acd3d1afd7d4b1ded8b2e1dbafe1daaee3ddaee6e0ace5e0a6dcd7a2d2cf9fcccaa0c9c8a6c9caaacac9afcbcbaac6c51c6e6b053c35054337008163017c5f017459028a6a025241010c0e00080b",
        "091b1d01c0a88aefe251ecd000d8ac05c09902bb9301b68e02b68d029c76027b5f026e53026c51026a4f026c50016f520277580065470f977910967a03261e022821053c2e234230b3b5aee1dddce8e5e2fffffffdfdfdfefdfefefdfdfefefefefffffffcf6f7ecdcdfd4c9c8c5c3bdc0c1b3bbc0aebbc2a9b9c1a3b7c1a4b9c4a1b9c6b0c6d2f1f3f5809898084540037b62066451000e0a01413508967d06b49553e8dca4ffffa9ffffd8ffffeefffff8fffffcfffffbfeffeffefff0fefeebfdfde4fbfde2fcfedffdfdd6fdfdcffdfcc4fcfcb9fcfbaefdfb9afcf88ffcf594fff68bfef378ebe04be2d440e3d0e3fcf9ffffffebfafce3f9fddaf1fcc6e1f2bad7e9b2d0e2a7c6d8a2c2d59bbcd094b6cb8db0c491b3c490b3c6a2bdcce3f6fbf2fdfe438e93004f55054b51024449023f45033c42043a4103394003363c03353c18505c1e545f1e525e205360205360316a7d3b7386396f823b72863e748841788c457d924880954a829851899f5790a75f99b15f9bb57bb7d280b9d0",
        "183e4a183e4a183f4a183f4a1a414c13394641707a38727a1947531c4e571d4b5422535d2458614681855e9590e9e5d0fcf8efa6ad8e50817d245a6022535a225d661b525b17454f17454f15444e16444f1645501848531a4c571d515d255c69226b7f89c2d1fffffffbfcfde1f3fdd4eaf9d1e7f7d4e9f8daedfae3f3fdecf8fdfafcfdffffffbdcad26386986c8e9f7394a77da0b285a9bb8ab0c295bbceb1d0e294b4bb4a9d98237773064c4c0e55550a55550c5c5b0e5c5c0c5d5c0e5d5f1062630e66650e66640e6d6810766c117a6d1082720e8b770c907b13a1891db2981bb59e09aa90079f84038871046e60095f57105a56165453195150154c4c2c5d5a0c2b25035e4c02b59102997602977301a68001463900060a0115180104080d72692ce1cba6eee604d7ad03c89d01bc9301bd9402ae89027f6301624c01634c01634c02614903614902614802654a01674b02664b14a3880a4f3f05241e073a2b203728b9b9b3e6e4e2ece9e8fffffffdfdfbfefdfdfefdfdfefefffefffe",
        "fffaedf4e6d5ddd4cccbc9c7c0c3c4bac0c4b4bfc5aebec6a9bbc5abbfcaa8bfccb7ccd7eff2f47a929309413a047359065d4b000c0a024a3d038b7000806137c8ba6efefd5ef9f696fcfcddfdfdeffdfdf4fdfdf2fdfedcfdfec8fdfeb9fcfdacfdfea1fdfd93fefd85fcfb72fcfa60fbf748faf328faf00ff9ea00f8e200f3d900e9ce00dec400cfb600c9b300c1ac21b7a9caeceaffffffdcf4fad3eefbd1ebf8c0ddeeabcbdea4c4d79cbdd193b5ca8dafc38baec188abbe89acbe81a7bbc6d9e2f2ffffabced300555e044f5502464b034147033e44043c42043a4003353a134a571f56621e525d20546021545f2e6576387084376c7e396e813a70833d728640768a42788d437a8e4880954f869c558da45993ab6ba7c17cb6ce3d7389193f4c1a3f4c1a404c1a414d1b424e19414d29515d254f5a1e505c1e4b5521505a2358613a71794f8d8cc3cebcfffffabbbe9f648e842d626822585e1f555d1f5a6418475118465017454f17454f1845501947521a4a551d4f5a225764286371",
        "438fa4ebf8fbfefefeedf7fed5ebfad4e8f8d5e9f9daecfae2f2fdecf7fefafcfcffffffc0ccd46083946e8f9f7395a57c9fb184a8b987adbe99becfa2c3cf5c9693066c5e3aaea9093d37020706041b1803251e032b24032f2603312703362b033d2f033f30034132044d3b04584103624a046f54077c5f07876d109a802cb59939bfa828ad97149e890b9a840d947b07876d03765f016f57016d55015d4a004e3e0f977f01c69c02b58903c39903b18f01362f00070c0017190012140a212401bca582e2d84ee2c800cb9d05c79e02c095029472016a53015d48015a45015844015743035a44025b44025b4302584200523a088b6d0d967b08201a05271a22402eb6b7b1e4e2e1eeececfffffffdfdfafefdfcfdfefffffffffef9effdf4e3f3e8dadfd7d1cdcccac0c4c6bdc5c8b9c4c9b3c2c9afc1cbb3c5d0afc4d0c1d3ddf1f2f470898b033a3602705a05504100000202473c038d7001916c2dcfc25bffff72fbf8c2fdfcf5fdfef9fefdfafdfeeffdfdd8fdfec8fefebefefeaefdfe",
        "9cfdfd8ffdfb80fdfa6efcf95afcf542fbf02afaeb12f9e408f4db0aedd109e4c705d8be05cdb506bfa904b29f05ab9b00a08f0e9d8fabd9d5ffffffd8eff9c9e7f5c5e3f2b6d6e8a1c2d695b8cc8db0c58aabbf87a9bc83a6b981a5b7779eb291afbfe0f4faecf9fd347f86014b5105494f044249033f46043e4502383d0f46501e56631d525d1f535f2154602b6171356e81346a7b366b7e376c7e396e813c71843d72853e738742778c467d924c83995189a05a95ac79b4cd45788f38697d1b414e1b424e1b424e1c434f1c434f1c455019414c1c495521535f224f5726565e2f626a47848988a99efffff5dad3b771938440747924565d2457601b4c551a48521847511847511847511946511947521b49551d4d5820535e2a5e6b276e81a5cfdbfffffff9fbfddceffcd4e9f8d4e8f8d9ecfae1f1fcecf7fefbfcfcffffffc6d1d86285966b8e9e7396a7799dae79a0b180aabc94becd75a5a91e6f67005c4b40b6ab35878000090604272102262001372c014034014f3f015d49016952",
        "017157007b5f018c6c019d7901ac8501c59b01deac01f0c506ffe740ffff8fffffdfffffa2ffff53ffff09fffa00ffe300f9c500e0ad00c79900a98302997901846733a79110d6ae02ebbe09a990021e1f000e1201181a01191b00070b0b746f26d2bf9be8df03d0a604d1a803b48f047b5f01654d02624d03574301544001503d014f3c01543e01574101523e014f3c014c350aad8e166a5602160c1b3627b9bdb8e6e3e3f0efeffffffefdfdf6fdfdfbfffffffefbf6faecdcf3e4d2f0e3d8e2dcd7d2d1d0c4c9cbbec6cbbdc8ceb7c7cfb3c5cfb9ccd6b6cad6ccdce5eff1f26d878805403b02735f03463b000001013e3402796100886529d8c85cffff6afbf9bffefefafefefafdfdf4fdfee1fdfeccfdfec0fdfeb1fdfe9ffdfc8efdfb83fcfa73fcf760fdf64dfcf333fcec1bfae409f5dd04f2d705f0d305ebce04dec201c8af01b69f02b19d02a99602a08f049c8b009583007f7089bdb8ffffffd2ecf7bbdfefbcdbebabccde95b8cc90b3c686a8bc82a4b87ea1b5799db0789baf",
        "6f95aabed3ddf5ffff9dc1c5004d54054d5304434a044148023b4109424a1d57641d535d1f535f1f535f285d6c336a7d32687834697a34697a366a7c386c7f3a6e813a6f813d728441758a457a8f4a81974e879c6ea8c14c809737677c3a6a7f1b42501c43501c44501d44511d46521e47531e4651204e5b214f5a26545d2a5c64447980588e8de8ecddf6eed288977a4b82862d60672658611d4b551b49531b49531a48521b48521a47521b47531c49541e4b57204f5b2558652861725a97abf8fdfefefefee7f4fcd4e9f9d6e9f9d8ebfadeeffceaf6fefbfcfcffffffc8d2d96486966d909e7498a7769bac799eaf85afbf81b2bc3d7c7800574c006a5c168f804fc9c002423802191601423601282102282002463802514103614d03705803816404927204a38105b69106cda405e3b80af7cf0dffe83efffd87ffffbbfffffbffffe5ffffb1ffff6fffff25fffa18ffea11ffd90aeec006d2aa04c8a301b793149c8345f6e2169a8f040f13001418011b1d01181a0014170c2b2d04c5b1",
        "82e3d852e5cb00c499059c7b016a5102614c026651025442034f3e014d3c014b39014d3a014f3c014c3a014d3a004b3703685218a0841131221d382abdc2bde6e5e4f3f3f3fffffdfcfcf4fffffcfffffdf7efe7eaddd0e5dacfdfd9d4dcd9d6d3d4d5c7ccd0bfc8cdc0cbd1bdccd5bbccd7c0d1dcbdd0dbd5e2ebf2f4f46e8988064139028066054d41000000013e3602745d007f5e1fd8c34affff71fbf8cbfefefcfefef8fefee7fdfecffdfec0fdfeb5fdfea7fdfd99fdfb89fdfb81fdfa71fcf65cfcf342fbed26f8e30bf3d901f1d402f0d204ecd004e4c804d2b603c3a902bfa802b7a002a490029987028f7f01897a028577038173006d6065a49ef9fdfdd6edf8b4d8e9b2d3e4a0c4d692b6c98eb0c47b9fb4779baf7598ac7699ac7196ab8faabbe5f7fcebf7fa2c737b01464d07464c044047053f461a56631e55611f546020545f255a6930677930657532677733677834687835697a376b7c386b7e396c7f3b6f823f738643788d447a8d5e97ae52879e3463773a697d37667a",
        "1c44511d45521e45521e47541f48541f4955204a5621515d23505b2959623468714b8c91a7c2bbfffff0b5b5924f7b793a6f75285b6422515c1c49531c4a541b49541b49531c48541c48541e49541f4b56204f5a2354602b5e6b2c6f84c4dee7fffffff4f9fdd7ebfad5e9f8d8eaf9dbeefce9f5fefbfcfcffffffced7dd6585966c8e9d779ba9779cab79a0b17fadba569192126258005b4e04736501756440cdc41a877900241d014d3f014b3c014e4003493c035445026553026d5b037965038771048f79059582099e8c10a79523ac9d41b1a656b4ac6ab9b382c1bc8fc7c291cac794c8c78fc4c284bcb86eb1af57aaa441a79d2ba497199c900b948705908207887e2e6a6a040e1100191c011c1f001a1e011f21000b0f0e847e21e0c69decdf07c195028f6e01644e02604c01604e015141024e3e024a3b014738014b39014d3b01453501473600523e00503a10a1820d5c46213128c6ccc8ece9e9f5f5f5fffffdfdfcf6fffffaf9f3eee5dbd2d6cec7d3d0cfd4d3d2d3d4d5d3d6da",
        "cbd1d8c1ccd3c1ced6c0cfd8c1d1dbc4d5e0c0d2dedae7eff3f4f362817f054038028164044d3e00050701493f01705c037e600fdabf36fff973fbf6d1fdfdebfdfeddfefed7fefec8fefeb4fdfda0fdfd89fdfc74fcf968fbf555fbf038faeb2bf9e61cf6df05f3d700efd100eccf04e9cd06dec103cfb201c0a402b69c02af9602a79001a38e029482028a7a028878017f7001786b027669057468006457459087e9f2f1d9eef9abd2e4adcfe09abed090b4c884aabe7297ab7397ab7396a97699ac7195a9c1d5dff5ffff93babe00454c0a4a5204414816535f1f58651f55611f55612458672d65752e63732f637430647431647533667734677935687a36687b376a7d3a6d803e71843f72854e869b5389a033627538677a3765783665771e46531f47541f4855204956214a57214b58244f5b23535e2654602d5e683d787f6ca9a9f8fbf8e1dbc370887541737935676d23525c214d571e4a551e49541d49541c49541e49551f4a55204c5722505924535e2a5a67255f7071a6b8ffffff",
        "fdfdfddfeffbd3e8f8d7e9f8daecfbe7f4fefbfcfcffffffd3dbe06687986d90a0779ba97096a473a1ad70a8ae2c726c00524600665a057b6b00806a26b3a43fc7be00312502332b016955016553028c72012d2a000b1100111500101601111601121800121800131901151a01171c011a1f011e21002728003232003f3e004d4b005151004d4d004646003e3d003232002729002124001d21001a1f00171c01151a01161c001519002023001d21011e21011f23001a1c0c333706c8b870e0d353d3b800956c037059026450025e4c024f41024a3c014638014437014a3b014c3b014636014737014d3c00523d087a5f12a17e283a30c6cbc7f2f1f0f8f8f8fffefcfffdf6fdf9f1e7ded7cfc7c1c6c5c4c4c7cac6c9ccccd0d4d0d6dbd1d8dec7d2dac7d4ddc5d5dec4d5e0c8d9e4c4d6e2e0eaf3f0f0f0638080053b34037962034b3e00060701493d02816503906f00d7b925fff485fbf7d1fdfdcffdfdc7fefecafdfec2fdfeabfdfd8ffdfc7efdfc6afcf74dfbf22bfbea12f9e205f7de",
        "00f6da00eecf02e5c703e2c303d8ba04cbad03c3a702b79d02ac9402a78f01a38b019d8701958102917e028371027a6a037869027366026c5f02665b06685c00584b256d65d0e0dfe1f2fca7cfe0a7cbdc93b9cc8cb0c480a4b77398ab7397ab7498aa6f96aa8eaabae2f6fcddf2f7226e7502495114535e205b681e56622056622258652b62732c62722d62712e62722f627330647431647633657734677835677936687a396b7e3c6e8042768a4e869f376578376578366577366477356476204957214957214b58224c59234d5a244e5b2856622e626c2b5a6531636d478b90b9d6d2fffef39ea58f547b764a787e2a596124515b214d571f4b561f4a561e4a551e4a551f4a56224d58234f5a25535e2a58642f5f6c387588ddecf1fffffeeff7fcd4e9f9d7eaf9d7eafae4f2fcfbfcfcffffffd8dfe36486966a8e9d6f93a167909e6a9ea8458a880c5a50005b4d03726202786803887406a68b6fede4107e6c01201902665402685404a085025f5300090e00191c01161a01181c01191e",
        "011b20001d21001f2300222601242800272b002b2f01303401343802383c033e41034346044043033c40033a3e02373b023337023034022e32012b2f012a2d01282b01262a0225290021250121250021250126290016191d8f8b1ed9c48ae5da06aa86027a6001675201644f01524302493d02463a01403402493c01483b014637014b3a01503e015744035f48079475337d65d3cac9f5f6f4f8f8f9fffffcfffaf0efe7decfc9c4c0bfbebec1c4b8bec3b9c1c7c0c9d0c9d1d7d0dae1cfdae3cedae3cad9e3cadae5d0dfeacadce8e7f0f8edeeed6785830b413a067b6304473c000000014d40037d60008e6b00dab752fef0a5fbfbb3fdfdaffdfdc7fefed0fefeb4fdfd92fdfd84fdfc74fcf952fcf331fbec19fae60bf8df03f5da04f1d705e9cc03e2c402d7bb01c7ad02c1a402bda101b39a01ab9402a68f029e8701968100927c018c7802867402816f017465026d5f026b5e02695c026458015f53045e530054480f5e54b9cfccebf7fea8cfe0a1c7da92b7ca8eb2c57fa3b57499ad",
        "7498ab7499ac6c95abc1d6e1f5ffff80b0b501525d25626e1f58642056642257652961702b62712c62712d61712e61712f61722f627331637432647533657734667836677938697c3b6d8048809639687b376376376577376476376477366477234c5a234c5a234d5b244e5c254f5c26515e2d5d68386b7532636c38707865a4a8f8fcf6d8d4bd667e74517f814f777c24535c27525d234d58214d58204c581f4b56204b56214d58244f5a27535d2a576233606c2c637493b9c6fffffffafcfcdcecfad6e9f9d7eafae1f0fcfafbfcffffffdde3e6648695608694618793648d9a61969e266f6a004e43006356037665017e6a05917a00a58655e1d063cfc1004832036252018b6e029a7d028f7c010c1000191c00171b00191d011a1e001a1e011c20011d21011f2300202400222600242900272c012a2e002c31012f34013337013639013539013338013136002f34012e32002c30012b2f01292d01272c01262a01252a01252a002529002528012628002124133e421bd1c065e2d44ec8b2",
        "007558036954026752015644014e4001493d01403401453801483b014639014c3b015240025c46056c53007558289078d5d9d6fdfcfdfafbfcfffefaf6f0e6d6d0c9bebdbcb9bdbfb6bdc1b3bbc0b3bdc4b9c5cdc1ccd5cad6dfd5e1ebd2e0eacfdee9d3e1edd6e5f0d0e2eeeef6fce9eae959777609464008836c05483a00010202453903715b00896a0cd3b16efaf0b5fefda7fefca7fefdbffefec0fefeacfefd90fdfc76fdfb5dfdf749fcf031fbec18fae508f7dc04f5d904efd404e2c503dfc002d1b401c1a901bca201b59c00ac9501a89101a38d019e8601988101907a00897401826f017b6a017869017566016f60016557025f52026054015e5201584d04574c00564b01544b9ab7b3f1f9ffb2d6e6a2c8da96bacd91b5c77da1b4779cae769bae6d98ae8db0c2ecfafddaeff22a7782205f6b215a6722586628606f2a62702b62702c61712d61712d61712e61712e617130617232627433637534657636677937687b42768c3b6b7e366173376477376476376376376477376476",
        "244e5c254e5d254f5c25505e26525f2855622c5a6631616d396a75428088a0c8ccfffffb97a3925678745981835372742a555e26515c254f5a234e59234e59234e58234e59244f5b28525d2b5560305d67346370548999f1f8fafefefeebf5fbd4e8f8d6e9f9dfeefbfafbfcffffffe4e9eb6587935a828e5c838f63909c4d8a8d0f5b52004e4404675a03796701806c04957b03b99817dfc3acf2ef127f6401463402b39003b48c04c4a9012425001518001b1e001b1f001c20011d21001d21011e22011f2301212600212600232800252a00272c01292e012c30012e32013034013136013136013135012f34012e33012d31012c30002c2f012b2e012a2d01292d01282d01292d01292d00292c012c2f001b1e31939129e4d28be2d807886a026f59016652025947005142014e4101463a01483a01514202473a024d3e015542015f4905735a0078582d8974d9e3e3fdfbfdfefffffefaf4dfd9d2bdbcbab3b8bbb2b9beadb7bdabb7bfaebac3b6c3ccbecbd5c8d5dfd3e1ebd6e4efd5e4ef",
        "d8e7f2d9e8f4d6e6f3f4faffe8e9e95c7b7c073d370a846f034c41000505044c4104765f007c611dcbb483fdf896fdfd8ffefaaefefcc4fefdb3fdfd9bfdfe93fdfc82fdfa67fdf84bfcf430fbec17fbe80af9e207f7db07f1d405e5c704e3c305d8b803c3a904c0a704bba102b19802a99002a28b029d87029c83029a8102967e028f7802887302836f028570037e6d017162016859026153025a4e01574c01574c005248025147025348004b41749c99f7fcfec0deeca1c8db9abfd294b8ca7ca2b579a0b47aa1b576a0b6cbdde7feffff7db1b8135d6a27606c2861702a63722a616f2b61702c61702c61702d60712e60702e60703061713262733363743565773666783d6f833b6b8034607237647637647637647637647737657737647726506027516027515f2753612955622c5a672f5d6a3463703a6c77559098e6f2f2f3f1e46f897f4d7476688888456b712a576129535e26505b25505b26515c26515c27515c29535e2b56602e5a653a6470386d7eb8d3dbfffffff8fafcd9ebf9",
        "d5e9f8dcedfaf8fafcffffffeaedef6b8a93527a845e858f6998a0387c7a005044005347046557017965018871039f8207c19e00e6c69afef87bcfbf00422904957901d2a305eec8045e57000f12012023001c20001e22011f23001f2400202400202501222601232801242901252a01272b00282d002a2f012c31012e33012f34013034013035003035013034012f33002e33012d31012d30012c30002c30012b2f012c30002c30012c30012d3000282b1641442ad5c85fe9de49bda8007a5b046e5a025c4a015344015345014b3e014c3e035d4e024f4002534302584602634e05785e00795b2e8a74e1eae9fdfdfffefffff2ece6c7c3bfadb2b6abb4bba9b5bca6b2baa6b4bea7b5c0adbdc8bacad5c5d4e0cddce7dce9f3dbe9f4ddeaf5ddebf6ddebf7fafeffe0e4e45d8182124a430c826a06483e00040500544400765b008b6f1adac86afdfb87faf98cfbf79afbfaa3fcfb9cfbfa8efbf975fbf95ffbf856fbf549fbf323faeb0df9e702f7e200f5db00f3d600eccd00e7c600e1be",
        "00d6b400ceae00c9aa00c3a500bc9f00b69900af9300ab8f00a98d00a389009e8400987f00947b00977e009a82008872027564016f5f026759015e5101574b015449015348015145024d43045147004d43548782f0f4f6cde7f2a6ccdea2c7d995bccf7ea7bc83abbf80a9be9dbdcdf5fcfed9eef12a74812766742c67762b63722b61702b606f2c61702d61702e61702e60702f607030617131627233627434647638697c3b6c803461733663753764763764773864773865783965793966792852622954632a55632a56642b58652e5d6a32606d3665703f767e84b0b0ffffffcfd6cc5d7f79487377658685335e672c58622a556029525e28535d28535e29535f2b55602d57612f5a6436606b3765746b9baafcfefffefefde6f1fad3e6f6dbebf9f7fafcffffffeef1f3708d9651757f6589925f9195216660004f4302594e036456017b66018d7304ae8f03d3aa00f3cf3ef9ebd5fbf9138d6a026e5502e9bd04f5ca0b9e91000f13012326011f23012024002025012226012227012327",
        "01242800242801242901252a00272b00282d012a2f012b30012d32012e34013035003136013136013136013136003035002f35002f34012e33002e33002e33002e33002f33002f34002f3301333600232738959426eadb7de2d9058f70027b63026351015c4c025849014e42014f4102655401584602584703604c026b54067b63007e6038937ee3ececfcfefffdfefdddd9d4b3b6b7a6b0b7a6b2b9a2b0b8a1b1baa2b3bda2b4c0aabcc9b5c8d6bdcfdcc9d9e6dae7f3e2eef9e1eef8e4f0f9e5f0f9ffffffdadede4e707010483f1692770a4f410009080369520ca28236baa480f6edb6ffffc6ffffc8ffffd7ffffd6ffffcdffffcaffffc9ffffbfffffb6ffffb1ffffb0ffffadffffa6fffea1fffba2fffaa2fff9a0fff79ffef49cfcf198f8ee96f4ea94f1e88eede389ebe189ebe185e9df7ce4da78dfd574d6d072d0ca73cec876ccc678cac47cc7c13dc6ba008c7503806d026d5c016454015e5001594c01584a025548015145015044055649004e4436746fe1e9e9e0f1fba8d0e2",
        "acd1e4a1c7d88cb5c893bacc8ab5cad0e4ecffffff7ab1ba1d6878306c7b2c66752b62712c616f2d61702d61702e61702f6170306070316171326273346274366577396b7e3563753663753764763965773966783a67793a677a3b687b3b687b2b56662b57672c59672c59672d5b682f5e6b32616f386671468088b9cfc7fffffeb6c4bc61807b486f73648483345e67305c662e59652c56622c55602c55602d56612f5862315b65355e683f65713f7282cfe1e8fffffff6f9fcd7e8f7d9eaf8f5f9fcfffffff3f5f576909852737e6f939c5386870d5248004d42035d5102695a017a66038f7504b79600deb714f5d33afbebdcfeff85dbc505644109d2ae00ffd912dbc4062224001f2201222501222701232701232801252900262a01262a00272b00262b00262c01282c01292d002b2f012b31012d32012e3401303501313601323601323701323701323701323701313601303600313600313601313600323700323600333602343700313424484c43dad05cf1e749beaa008162046e5b",
        "026655015f5001564a015447026a59015f4d025d4902695403745d06876e008768429a87eaf2f2fbfefffbfcfbcfcfcea5afb4a0afb89eaeb79bacb69cafbaa0b3bea3b7c2abbfcdb3c7d6bacddcc3d4e2d3e3f1e1eef9e6f2fbe8f4fdedf5fbffffffdadfdf5477770b3f36258a7314594a000604024f3e0685672e988366a89e80ada379a59977a99a75ab9b71ac9d71b3a06fb5a26cb4a16bb8a369bda863bea75ebda75ec2ab5cbfa655b39e51ab984ca795479f8e4299894096873c8f813784793380752f7b712c736c296f69266d672265601e5d5a1a5754184e4c164745164845164241163b3b15252441b7b316c0a600947903816c016e5b016756016352015e4e025b4c01594b025b4e035b4e055549005a4d1c6a62cad8d6eefaffb3d8eabaddeeadd0df99c2d497c2d6a8ccddf9fdfed5edf02e7f8e2f6f7e2d69782c65732d63722e62712e61712f617030617030617032627334637434637538687b3564773562753764773965783a67793a687a3b697b3d6b7d3d6b7e3d6b7e",
        "2e5a6a2e5b6b2f5c6b2f5c6c305e6d32606e376572396875528890cad5c9fdfcf79fb4ae53797a4670775f8283345e68345f69325e69315c672e58632f5863325a64335b65365f6840666f3d667289aab4fffffffdfefde5f0fad8e9f8f3f8fcfffffff7f8f87e949b58767f6e949d3e757302483c005346035c4f026958017c6501907507b89704e4bb1ff3d45efcf2affdfbf0fffb34926a1e916d09f0c00bf9da0f585400181a01272900242801262a01262b01262b01282c01282d01292d012a2e002a2e002a2f012b30012c31002c32012d32012f3401303601313601323701323801333800333901333901333800333901333901333901343a01343901353a00363b01373a033c3f002e31659b9c3af6e67ee3da06967b027762016d5b036959016051015b4d02766501675501614e016e5802786006907500906e4ba390f2f5f6fafefffbfaf9c7c8c9a1adb49dadb797aab598abb899adb99aafbca2b7c4aec3d1b1c6d6b5c9d9c2d4e3cfe0eddeecf7e9f4fcebf5fdf3f7fbffffff",
        "d5dada5e817e18554a338d762d574a00010004372b03433502594300583f00523a00563c00513900503900533c00513c005640005d4500604700654a00735400815f008967008d6a008866007a5c007357006950005c46005943005540004d3b004837004737004334003e31003b2f00362b002f26002b23002c24002a23002820002820002d25001a16000b091870694edfd2009879029478028a70027c6501715d026856016553016150026252015e4f00594b04594b005d4e0a574cafc5c2faffffbee2f2c2e4f4b2d6e6a3ccde9fcbe0d8ebf3ffffff76b4bf257182336f7f2e68762e65742f63722f62713061713060703061713363743563753766783765773663753765773866783a67793b68793c697b3d6a7d3e6c7f406d81406d81305c6e315e6f315e6f3260703361713563713d6b783d6f7b6e989dbfd0c6f5f6ec88a39f4872784771796687883c66703a646d35606b335e68335c66345d66375e67395f683d646c446a72557e88e7eff1fffffef4f8fcd9e9f8eff6fcfffffe",
        "fcfdfd83989e5a7a85719aa128615b003f3401564a026050016b58017c65029d8104c9a401e3ba1ff3d56efef6a2fcfaf9ffffaad5ba43744538d3a30ef4c31e9b8a01171a012a2d00262900272c01282d01282e00292e012a2e012b2f002c30002c30012c31012d32012e33012f34002f35012f3501313601323701323801333801343901353a01353b01363a01353b01353b01363b01363c00383d01393d01393e013a3f023d40003b3d27525559e2db54f3e946bdad007f66037664017260016959016455028371027c66016a57017863017e6705937b00957655af9cf4f7fafcfffff8f8f8bac2c69babb598abb695aab595abb898aebc9cb3c0a7bdcaafc5d3b0c6d6b5cadabfd2e2cbdcebdbe9f6e8f3fcf0f8fdf7fafcffffffd1d6d653716c1f5547529f83527457022117057a5e078b6e04957605a38005a38106a080069c7d069679068f7606917707997f0aa48a0eb59611c5a517d0b01ee1bd25f6cf30ffe132ffe327ffdd20f7d21bebc612d4b40fc4a70dbda10bb49909ab91",
        "07a589069e8405967c059178078e7705877104816b047b68057965047561046657045f50023c32012b26021d19002e2859c6c122c3a9009a79049b7c029174028b6f027e6402785f027761016a5701655301655401604f025b4c016455005a4f91b4b1ffffffcdecf8c9ebf8badbebaed6e9bcdeedfdfefed4ebef328496357484316c7a3067762f64732f62713061713061713162733363753665773767783664763765773966783a677a3c697c3d6a7d3e6b7e3f6c7f416e824270844271853360723361723361723462733564743765753f6c79406f7b83a3a6adc7bff0f2e384a2a04c757b436c76698888466e773f687239636d37606b375f6939606a3d636b40656c496c73466c74a9c2c6fffffffdfdfde4f0faeaf3fafefefdffffff91a2a75e7c8667939518554c00443803564a015e4f016e5901866c03ac8e06cea803e3b918f6d648fdef96fbfaedfbfcfffff997985d9ea97146f3b937d0b00b2e2c002a2b012a2c01292d012b2f012b30012c31012c31002c32012d32012e33",
        "012e34012f3501303501303601313601323701323801323801333901343901353b01363b01373c01373d01383d01383d01383d01393e013a3f013b40013c41003e4201404303454800383a6aa6a63bfff77ae7df05987f02866f027e6a017363016d5e028372028f79027b65028871028e7605a18800a08164b9a9fafbfdfbfffff6f6f6b6c0c696aab594aab593aab695adba97b0be9eb6c5adc4d2b2c8d7b0c7d7b7ccdcc1d4e3c9dbead8e7f5e4f1fbf3fafefafcfcffffffd3d6d559736e2951436594747c875c0a1f18045648046a57046254046155046458046458036057036258036158045e5704605806625b106660186a651d6c69276c6b306e6c396f6b45706b486d683a67633167622a65611b5f5c155e5a105d580c58530a565007554e05514c034f49034f48044e48034c46024a4302464102474001443d023d37013b33004839003a3302483d001b1723787378eedf01bd9304b58d02a98502a17d01997602967303947502866c01776201705b016e59016956026453036d5d",
        "00605474a4a1ffffffe0f6fdd5f1fbcbe8f5bfe3f4e3f3faffffff73b4c02e77893772803169783166743163733162723162723263743465763666773766773867783967793a687b3c6a7d3e6b7e406d80406e8142708343718545738746768a3664763764763764763765763867783a6979416e7d3e6e7c85a4a590b6b0e5eadb8ca8a6527c8448727c69878953767c3f69723d66703c646e3d646e40666f4669704c6d735070766d8e94f6f9fafefefef1f7fce9f4fbfdfdfdffffff9ca8ad6481895a868509483d00483c035a4d015e4d016e5802927606b89702cda700e4b80ef7d65cfbebbcfdfafdffffffffffe7ddb9ac8737b1d79b51f2c5285b55002325023032012c2f012c30012d32012e33012e33002f34002f3401303501303600313601313701323801323801323801333901343b01353b01363b01373c01373d01383e01393e00393f013a3f013c40013c41013d42013e43014044014146014347024649004548295d615fede857fef945c5b2009076048c78027e6c017e6d",
        "028978039e8702876f02927a039b8106b69900af8e6fc5b6fefefffdfffff2f3f3b0bbc296abb795abb895abb996aebc9bb3c1a7beccb2c9d8b2c8d8b3c9d8b9ceddc1d5e4c9dbe9d8e7f4e4f0fbf2f9fdfafbfbffffffcfd0cf60736e435d4c8b9a7097956211211a001c1f011517000e13000e12000e12000e12000f12000f13000f13001014001115001014001014001013001013001114001215001215001416001516001314001113001113000f12000f12000e11000d11000c10000c10000c11000c10000b10000b10000b10000b10000a10000b10000b10010c11000e1300090e01594c026a57016d5b023c3400332b8dd1cc46f0d100d09e06c79a04bf9203b68b02b18802ad8601a17c019677018b6f01826901776101715e026e5d047867006758599592f7f9faf3feffe4f7fcd4f0fbd1edf9fefeffd2eaee38899c397687346d7d3368783365763264753464753465753666783766773866773a68793b687b3d6b7d3e6d7f406f8142708343718546738748748848778c46778b",
        "3a687a3a697b3a697b3a6a7b3b6b7b3d6d7d4473824072808aa7ab7ca8a6d0dcce9eb3ad558088577d855f8186668283436b74446a73436972446973496c744f70755a777b58777bc4d3d6fffffff9fbfcebf6fcfafcfcffffffa3aeb26a878e558180014339004b4002574a016452017a6304a08302ba9600d1a807e9c14bf7ddb2fef9ffffffffffffd6d6c6b6a679d2b06ae2b460a4e79f419e8d012222033435022f31022f33012f3401303501303601313601313701313601323701323801333801343901333901343a01353b01363b00373c01373c01383d00393f013a3f013b41013b41013c42013e43013f4401404501414701444801464a01474b01494c03505300464965abac3fffff79efe603a68e03968201857401877501917d02b19a029a8102a08804a88d04bfa100b7967fd1c2fffffffdffffeef0f1aabac297adba96acb995acba98b0c0a2b9c8aec4d4b6ccdbb6ccdbb9ceddbed3e0c3d8e5cadcebd6e6f3e2f0fbeef6fdfbfcfcffffffd2d2d15c6b66515c43b09f62",
        "ac9c65162720001f21032221001f20002021012021001f21001f22002022002022002023002124012124002124002124002124012224012224012225022225022225022225032325022225022224022124012023011f23011f22001e22011e21011d20001d20001d20001d20011d1f001c1f001b1f001c1f001c1f001e20001f2100191c002323018d76007861036d5c001f17369083b3fff809f2c804e5b600d9a800d6a302d3a302c39703b99003af8801a48200a281029e81028871017d69017b690484700077653d8e89e9f0f1ffffffeffafcd8f4fceaf7fcffffff76b7c3317a8d387282356b7c3468783567783666783867793a687a3a677a3a687b3c697c3d6b7e3f6d80416f8343728545738746748848768a4b7a8e48798e5f8da33c6c7f3d6d7f3d6d7f3d6e7f3e6e8041708146748442728287a4aa79a3a5b3c8c0bfcbc259838962838954798170888a52757c4c71794b70784d71795273795c797d5f797b8ba3a5fdfefefdfdfdf3f8fcf8fafcffffffafb8bb6d858b487673",
        "004037024e4302594b016c5a048a7201aa8b00b69007d3a94af2d8a6fffcecffffedf6f5abbdad7c8861897737bf9034fac04cffe888b7c9970a3b3a03343503343602333602333702333702343802343901343a01343901343a01353a01353a01353b01363b01363c01373c00373d01383d01393f01393f003a40013c41013d42013d43013f4401404501414600434801454a01474c02494e014d510150530253560055572c6d6e69f1ef6bfefd46d2c200a68e04948301928101958201bda401ad9402a99006ba9e05d4b800c7a98ed9cefffffffcffffeceef0acbcc699b0be9ab1bf9bb3c29fb7c7acc3d2b7cddcb9d0debcd2e1c0d5e3c3d7e5c8dbe9cee0eed6e6f4e4f0fbebf4fdf9fafcffffffd2d1d069726b65633fcca65bbfa669182a24001e1f042424002022002122002022002022001f22011f23012023002023002023012023002023002023002023002023002023002023001f23001f23002023012023002023001f23001f23001e22011e22011f22001e22011e22011f22",
        "011e22011f23011f24001f23001f2301202401202401202401202300212401212401242600131700675f02b392019879035848005a44b1ece37fffed32f8d429f1cb1df0c50dedbf00e3b500ddaf00d8aa03cfa404c79e01c69c01c19b03ab8e01937c008975058e7b007f6e298682d9e5e6ffffffeffafce2f8fcfeffffd0eaee3a8c9f3d7889387081376b7c37697a38697a3a697b3c6a7c3d6a7c3d6b7d3e6c7f406e8242708444728646748949778b4a798d4d7c9148798e6191a66c98ab4070844071844071844171834272844473854776874273857899a181a6a882a6a7d1dacf6b8f935f82876384896482886e888a55788058797f59797e5e7c806a8283718686dee5e5fffffff7fbfcf5fafbffffffbec5c671898c406e6b003f37035045035a4d03746101907800aa8903b89444ddc4aefffddfffffc5e6e390ab98596b4a5954249b7931d19e44ebbd61c5b683717b69223e3704343406383a03373a03373a03373b02373b02373c02373c01373d01383d01383d01373d01383e",
        "01383e01393f01393f013940013940003a40013b42013c42013e43013f4401404501414601434701444801464a01484d014a4f024d5102515401565a01595c036164005a5d71b9ba57ffff86f1ea03bba303a291019d8d019f8c02c0a802c2a802b69d06c7ac05e1c303d4b89ee5ddfffffffeffffe9ecefadbfc9a1b8c59fb6c4a1b8c8adc3d2b8cedcbdd3e1c2d6e4c6dbe8c6dbe9cbddebcfe1efd4e5f3dae8f6e4f0fbebf5fdf8fafcffffffd0d0cc6d70647d6f44deaf57d0b47422352d00212005272701222400232500232501232500222500212500212501212501222500212500212500222600212500212600212600222600222600222600222600222600222601222600222600212500202500212400212400212500222501222601232700242901252800252901262a01262901252901252801252901262902282a02282b022b2d012a2d02bca203c09804a3860048314cbfa3eeffff80fbe87bfdea8bfce96afadf44f8d62af6d015f6ca05f2c700edc608edcd0deece00ebc4",
        "03d1b103a992018f7d048d7d008b7c198f88c9e0e2fffffff2fcfcf5fdfdffffff77b4c3387c8f3e76873b6e803b6c7e3b6b7c3c6b7c3d6c7e3e6c7f406d80426f8344718546738748758a4a798d4d7b8f507d934a7b905e8ea4739cb136617344768a44768945778946778a46778948788a4c7b8b4a7b8c6a929c8eacad5c8f96aec6bea5b9b35d81878299996a888d768d8d6c8688627f836781846e86876f8482aebab9fffffffbfcfcf6f9fbffffffcdd1d27c90923c6d6900443b03544a036355007e6a008d7406a48548ccb29dfdf4ceffffb2d6d1718d7b4b55374f4d2479642eb79245cbab59968e59465b490e3534002b2a04343607383b05373b04393c033a3e023a3e023a3f023a3f013a40013a40013a40013a40013a41013b41013b41013c42013c42013c42013c42003d43013e4401404501424701434801444901444901464b01494d014c50014e5201515501555801595d015f630265680067692d838473f5f574fdfd42d9cb00b29d04a79801ad9b02bda904d3ba04caae",
        "0adcc005ecd20adec3afeee4fffffffdffffe7ebeeb0c3d0a4bdcca8beccaec5d3b9ceddc2d6e3c4d9e7c7dceacde1eecee2f0d1e5f3d8e9f6dfeef9e3f0fae9f3fcedf5fdf7f9fbffffffd7d4cf756e5b987f4af2bd5dddbd7a314134052725072d2b01262801272901272901272900262800252700242800242701242700232800242701242800242800242800242800242900252801252900252901262901262901262900262901262900252901242801242801242801262900282b01292c012a2e01292d012c2f012e31022b2f012a2e02292e022a2e022b2f032c2f042d30062e31063234052729045e5a04e0c002d0a50a8c6a378c62e3fef7d8fdf6c2fbf2c1fbf2b6fcf1a4fbf08dfbee87fcef89fcf379fdf368fef743fbec14f6da00f2d200e7c600d0b503af9b079f9000a292109691b2d5d8fffffff6fbfcfffeffd1e8ec408b9e427c8c3e74853e70813d6e803f6e80406e81416f834370844572864775894a788c4c7b8f4e7d915180954d7e935b8aa080a6bb416b7e3b6779",
        "497b90497b904a7b8e4a7c8f4b7c8f4d7e904f7f9151829258889692afb164949c76a0a4baccc3859f9e7d979791a29e6e888a879692778c8c7b8d8d83908e939d98f1f3f3fefefef8fafbffffffdadbdb7c8e8e386c6700473e085a4f046b5c00806b03957b3fc0aa8df7ecb6ffff98c8c2627a6545502a5a4d20826832b0914ab7a0577d7d502d493e002a2f002e2e0b38380c3b3c08393c06393d063a3e053b3f053c41053c42043c41023c42033c43023d43013d43013d43013e44013e45013e45023f4502404601404601404601414601424801444a01464b02474c01484e014a4f014c51014f5301525601565901595d015e62016467016a6d0474770075787ccaca72ffff93f4f102cdbb04b3a002b8a602bfab06dbc505d7bc0cead003f6e215e6d2bef3ecfffffffeffffe3e8ebb5c8d2acc3d1adc5d4b7cfdebdd4e4bed6e5c2d9e9cbe0eed2e5f3daebf6e2eff9eaf3fbf3f9fdf8fdfffafefffdffffffffffffffffe0dad28a795dae8e4ffecc68eecd8f454b3a092a250a3230",
        "012a2c012a2c012b2c012b2d002a2d00292c01282b01282b00282b00282b00272a00282b00282b00272b00272b00272b01272b00282c01282b01292c01292d012a2d012a2d012a2e012a2d00292d012a2e002a2e012c2f012f32013034012f3201313401363a013338022f34022e33032e32042e330530350530350732370a34380a33370a33370c383b0d2c2f0fb0a400eabb2bc99f687943c9ddc0fffffffffffffffffffffffffdfffff4ffffe5ffffd9fefecbfdfdbcfcfbb1fbfa95fbf863faf43bf6ea0ef9e300f5df00e4d100c3b000a19206928aa3d4d3fffffff8fbfcfeffff7bb6c33e7f93447b8c4175864173844171844372854473874674884a778b4c7a8e4e7c91507f94538397528297598aa08bb1c34c778a406c7e436f824e80954f81955081954f819550829552839653849656879852869688a8af80a4aa5f8f9b83a9acb7c7bd859b989ca9a298a69f869591a2a498939d95979b92d4d4d0fffffffafafbffffffe6e6e5818e8b366662074d450f6458006e5d00816e",
        "3bb2a096f1e7abf3ee7fafa955644e574c23775b25a27c38b7944ba6934f656c451b3a3400272d042f320d39390b3a3b08393c073a3e063b3f063d41063d41063e43063e44073e45063f45053f4604404603404703414702414802414802424802424902434902444a01444a01444a01464b01474d01494e024b50024c51024e5301505501535801555a01595d015e6201636701696d027275037a7d0184872aa1a590fafa9afdfe42e9e000c4b205bfae02c3af06dcc602e5cd0bf1dd04faeb23ebdbcdf5f2fffdfff8fcfbd9e2e8b4cad7bed3e0ccdee9d5e6f2dcebf7e5f0faeff6fef8fcfffffffffffffffffffffffffffffffffffefdfbfaf9f7f6f3f5f1ecf5efe8ede0d0a8875cc7a664ffdb73f5da9d5f5c49132f240f3633022f30012f30012f30012e2f012d30012d30012c2f012c2f012c2f002c2f012b2e002b2e002b2f012c2f002b2f012b2f002c30002c30002c31012c30012d30002e31012e32012f32012f3200303301303301313400343601383b02373a013438013a3e",
        "013e4202363c02323703333804323905323807333808343a0a363d0d373d0d363d0e373c0f393e123d4014393b1a53550fdbbe48cf9bb3a657dfbe76fce2a1f4dbacead9b7ddd9c4dae1d6e1e8e1eaefebf5f8f5fbfefefbfffff5ffffefffffe8ffffddffffbeffff8afffc53fffa22faec06ddce00cbbc00b5ab86d0cffffdffffffffd4eaee498fa3498193467b8d45788a45768846758948778a4a798d4d7c90507e9352809654849956869b57889f90b5c75a859842708349758846728554879c54889c55889c55889c55889c57899c588a9c5b8c9d5b8d9d6a96a697b2b663949f719ba491b1b1bcc6bca2aa9fbebbabb2b4a8aca998b1aa95b9b8acfcfbfbfcfbfcfffffff0efee8b938e3b646019544e1663580373623aab9c94e6dcafe4de819e9757594460461e876027ba8d43caa6529c8f4e505d41123232002830093237103a3c0d3a3d0b3a3e0a3c3f093d41083d42083e4308404408414608414608414708414808424907424906424905434a04444b03444b03444b02464c",
        "02464c02474c02484d02484e01494f014a50014c52014e5302515502525602535802565b025a5f015e6201616602686b026f7201797d018285048f9200999d78dadb98ffff97f9f700decf05c8b802cab907decb04f3df0ff8e908fdf438f2e7dffaf8fffffffffffff6f6f9e0e9f0e4edf2e5edf1e1e9ecd4dfe2c9d6d8c0cfd0b4c7c7a9bebfa2b9b89ab1b091a8a68ca19d899a93859082878878958e739c926cb1976edcbb90e1bd73ffe67dfbe8af776d561e3626173c37063434023334023334013234013134013033013032002f32012e32012e31012e31002e31002e32002e32012e32002f3301303401303400303401313501323501323601343701353801363901373901373901393b014041014143013b3e014042014a4d02424602373c02353b03373d05363c06363b08373d0a39400d3b420e3a400f3940113a41123b41143d421840441d464a213c3d2f9d957ed594f2cd7bfef3ccfae9adf4d888e0bb64bba1538d915669865847785633765b367f654283705187795e9389",
        "74aaa292bdb7a6cdc9c1dddcd8eaead6f3f2c6fbf9a9fffb70fdf322d0ca78d3d2fafdfdffffff81b7c54584994d8193497c8f487a8d4a7a8e4b7c8f4e7e9251819553839855869a598a9f56899f92b6c86992a548758a507c904b788c4a788b5b8fa45c8fa45b8fa45b8fa45c90a35e90a35f90a35f91a46393a45f91a388aab48fafb5709ba683a6ad96afaec9ccc1d1c9b7d9cab1d4c5adddc6a5f2ece3fffffffefdfdf7f6f59da0974f746a1f594f22685c4499919ddbd5bedfdb86968b554f3a674d21a87832d2a14fd0ad59948b523e5140072d34022d350f383b103b3d0d3a3f0d3b400d3d420d3e430c3f440b40450b40460b41470b44490b44490a444a09454a0a454b09464d08464e08464e07484e06484e04474e04484e04494f034a4f034b51034c52024d52014e54014f5501515601535801555901575c015a5e015c60016265016769016b6e027375017e8100898d03989901abac2bc9caaffdfdbbfdfe3ef7ed00dfcd04d8c807e1d206faed0ffdf314fcf94df7f1ebfaf9",
        "fffffff8ffff85adae5e8c8f5685863c6e702a5c602156591b50521548491044430c43420a414009423e0a4640094d440c5a4e12685617745c21917543b1908bc5a7d2d4aef9f1d6fff29dfff4ba95805d2a3c2a1e433c0c3a3804383802373801363701353701343601333601333600333500323500323500323500323601333600333600333701343801363801363901373a00383b01393c013a3d013c3e013e41014043014143024748024f5001494c01494c025d5d025c5c014548023c40033d42043a4106383f073a40093c430b3d440d3c44103d45113e45123d45143e45153f461740471a43491f464c264b4d2f5b5cc2cea1fff7d4fffff6ffffeeffffc9fff09ff0d284c7bd799cac746e996b408460207557046e55005f4c005647005a4c006457006a5f0c756d21807a398a845ca7a58dc3c6a9d1d5ade2e18bd8d5b3e3e1f9fdfdd3e7ec4d91a752879b4d81944c7e914d7e9250809452829755859957879c5c8da1568aa192b7c879a1b34c7b90578296517e92507d914e7b8f",
        "6398ae6497ad6397ac6396ac6396ab6396ab6496aa6497ab6798aa6b9aab6898aaa2bbc28fafb57ca2aa96aeb0a9b4b0e0dccef5ead7f9e7c4fef3d9fffffffefefdfdfcfdadac9e5f7a6838706259938c9ecdcbcbd9d1969485574f37725120b17e34e1aa53d1ae658d875c3b4e420a2f360a3339133c3f133d410f3d410f3e430f40450f40460e41470d42480d43490c44490c444a0c454b0d474c0d484d0c474e0c484e0c494f0b4a500b4b510a4c52094c53084c52074c52064c52054c53044d54044f5403515603525702525802545a01565b01585d01595e025d61026063026366026b6d027375017a7b017f81018b8f05a6a70bc5bf00dfdc84f6f6caffff98fcfc00f4e605e5d305e8d90efaf40efdfb1afcfb68faf8f4fbfbffffffe3f2f348928e004e4a00413f003e3d003c3a003937003b37003d39003f3900423b004b4100594e00685b00786600907600ae8f00c8a722e1c35bf4daacf5cdf7fbcafffed4fbfbe4ffffe2b998773d442825493f123f3c073d3c033b3b01393a",
        "01383a01383a01373a01373a01373901373900363a01363a00363a01373b01373b01383b01393c003a3e013d40013e41013f4100414301474801494b01484a01494b025051035d5c035d5d035557026a69037c7a025f5f024549014248024146043e44063e4507414809424a0c40480e3e470f3e4712404815414916424a18434b19444c1a454d1b464e1e4850244d532c5051617068908a76ac9c79ac9f7daba285aaa589a2a48697a27f8da07d82a38465a288449d86309e8926a59122a6951fab9825b09e32b7a64ac0b359c6bc75d1c79dded7b9e6dfcfebe4e5f0ebfdf9f9e5f2f1dfefecfefefc88b7c54e869c55859951829651829654849956879c598a9f608fa3588ba28eb5c788aec05182985c8a9e58869b568499538196527f946ca1b96ca0b76b9fb46a9eb46a9eb36a9eb26a9eb26b9eb26b9eb06d9eb0709fb077a2b2acc2c897b3b691acb0b4bebac5c3b3eee1c7fffceffdfefdfcfcfcffffffccc6b578846f73918cb9cccae8e3d5c1a886785e387d5b2cb6833de4ad55",
        "d0b0687a795a2b4845103840163f451c444618424514414614424713434813444a12454b12464c12474d11484d11494e11494f10494f104a50114b50104b510f4b510e4c520d4d520d4e530d4f550b4f550a505609515608505607515607525806535805545905575c03585d02595e025b5f025d61025e6201616501686a047476057c7d007677007f7e048f8e07a6a50abebb05d5ce00eae338f7f7d3fdfed3fdfe36fefb01f6e905f0e420fbf715fefe16fcfa8bfbfbfffbfcffffffc1e1df1f7673005654055857034d4c024644024645024947024d4a02554f026058026b6001786a018878029b8501b69808d6b828e8cd60eed394eccecbe4b7fae99cfdfacefcffffffffffd6b38a5e562f2d4e4218443e09413f033e3e013c3c013c3d013c3d013b3d013b3d013b3d013c3e013c3e013b3e013c3f013c3f013d40013d41003e4101404200424501444701484a014c4d015251015a59015c5a02595905666403767201736f027e7d049c95048b8302595b024b4f024a4e024348034146",
        "05474d0948500c454d0d424a0f424b12424c13424b15434c18444e19464f1b47501c48511d49521e4a53214c54244f572b545b3155573c5957485d574159523753513251522d5054274d53244a52264e5729545e29555e2b5a6133696f3c787d417f844b898d5b95996a9fa278aeaf8fc2c0aed6d3c4e2ded6ede5f3faf2fffffffffffffffffdfffffde7f2f45c93a856879c55869b55879c59899f5c8ca26192a6598da386afc298bccc5a8ca36390a6608ea45f8ea35b8a9f5a889d5a889d74a8bf75a8bf74a7be73a7bd73a6bc73a6bb73a5ba72a3b871a2b772a2b576a4b67aa6b680aabab7cacfb5c5c4b0bebacecdbfebdabdfef6e9feffffffffffe0d3bcb3aa8fc8cec4f9efd6f4d7a1b78e548c6433aa7d41d8aa58b8a2606a745a29494c143f491b494f214c501d4a4e1b494e1a494e19484f18494f174a50174c51174d52174c52174d52184e54184e54164f54164f55175056165056154f54144f541250551251571153580f53590d53590c54590c54590c555a0a565c08585d",
        "0a5b5f085c60055d61025e61025f63016164036669046e6f016b6e006f700077760485840b979510aeaa0dc3bd01d0c600d6cb12e8e14ffaf8c8fcfcf3fdfea3fdfd05fdfa02faf327fbf92bfefe1afcfba1fbfbfffdfdffffff9acecd08706c005f5c04605e015a59014d4c00494701504e005655015b5802605b01686001746801887602a78f03ccae13ddc32bd6bf40cdb264d2a499dda8daf0b7ffffd2ffffe9fbe8d1dfbd8d6f6438325347164942074543014241014040013f4001404101404101404201414201414201414301414401414401424501434501434601454700464900484a004c4e015354015859015f5f026665036b68067b7500948a009a8f039f9707beb603bab2027f7c02595d02565a034c5103484d044f5506525a0a4c540d454e0f444c11444c13454e15454e17464f1847511b4a531d4a541e4b551f4b56204d57214e57234f5825515a27535c2e575e345a5f375b5f365c60325a5f2f585d2d565d2a545c25525b234f5a224f5a204d58214c5a24505e24505e",
        "2451602453612655652958692e5d6e3564743b6a7a447282507e8e608f9e719ead83abb99dbdc9b6ced8d1e0e58bb1c052879e5a8ba15c8ca25f8fa36494a85c91a87fabbfa2c4d46597ad6a98ae6896ad6795ac6492a86290a66190a66090a57db1c87cb0c77cb0c77cb0c67cb0c67baec37aacc179abbf77a9bc78a8bb7aa9bb7faabb82adbc8bb1bebbcbcecdd2cbcccdc0ebe3d6fffefdfffffef3e8d2dfd0aff9f8eaffffdedbbd7ea27c43b38347cb9c57a994585d6c57284e57204d5828545b2754592250571f4f551f50561f50571f50561d50561b50561a50561a50561b51571b52571c53591c535a1c545a1b555a1b555b1e565c1d565c19555a18555a17565a16575b15585d12585d10575c0f565c105a5f0f5a5f0f5d611162640d6266096366056466036567016567016668016869026f6f057d7d0b8d8b10a4a20fbbb708c2b900bdb400c4ba18d9cd3cece44bf6f476fcfdf7fefeeffdfe57fcfd06fcfb32fcfb41fdfe2cfcfcb8fbfcfffefffbffff6fbaba00706e016f6c",
        "036765025c5a015351004f4e01514f005350005853015f59016a6201827302a28e02b8a203bda606b69f09b89b11c79f3dd6ab8ceab4d6f9c1ebe7c6cdbca39f8b6476663a5a5e3c355648184b4507484702474701454601444501454601464701464801464801474801474801484902484901484a01484b014a4d014c4e014e4f015254025a5a016261016666016f6d037b7704877f009f9600cabe0eddcc44dfd42ad8d108aca3027d7902686b01595d02505503575b065c600a565e0e4b541048501149511248511447501648501848511a4a541c4c561e4d58204e59224f5a224f5a23505b24525c26535d27535e29545e2a565f2d57602f585f2f585f2c575f29545e27545d27545e26535d25525c25515d2856632c5b682b5a672b5c682d5e6b2f616e316371346675366a78386c7b3a6d7d3a6f803b72843c75883e778b407a8f477f954f859a54889e6091a55d8fa45e8fa46092a76597ac6195ac7ba9bdabccdc72a2ba72a0b671a0b6709eb56c9ab26b98af6a9ab06a99b06a9ab1",
        "8abdd488bbd286bbd085bad085b9cf84b8cc83b5c981b3c780b1c480b0c37fafc181afc188b2c293b6c29db9c2bccbcbdbddd3f4f4f2fefffffcf9ecf9f3e3fffffffaf2dfcaad7dad8146b28549a08957637c6e34636d2d5a66345f67325f662e5d64295a6127575f24565d24575e23575e21565d1f565c1f565c1e565c1e565c20565c21585e21585e20595f215a60215b60225b60235a5f245c60225d611f5c611d5d611b5e61195e61185f621861631762650f63661265681a6c6e2576750d686a0b6a6a056a6a046f6e0977740b827e0b908c0fa19c10b0a809b2a900ada200b3a716c8ba3ed4c64cd9ce3fded61ee3dc00f2f19afdfffffefec4fefe3afcfd3efcfd59fdfe47fdfdcdfcfcffffffe8f9f949abab007676037977026d6a01605e015554015453015756015c58005f5b016b6501827801998a02a491039b8b039584009b8500b19401d9b344f3c7a8ebc4b8c29c8785674b5642334933304f3d2d54492a5249194d47084c4a024b4b014b4b014a4b014a4b014c4c024c4d",
        "014c4d014c4d014d4d004e4f014f4f014e4f014f51015154015557015859015e5d016867017270027572037b7806938d00bbaf00dfd225f5ef81fefc9bfbf849e5dd08aaa2028481026f7102626502676a046a6e0a5f650e5259104b54124c55134c55144b54164b54184b54194b541b4b551d4d581f4f5a21515c23525d25535d26535e27545f2856612957622a58622c58622d58622d59632e59622d59622b57612a56612856602856612857632755602a5764305e6c2f5e6b2e5e6c2f5f6d3061703263733566763769793b6d7d3e6f803f7283417687457a8c477d8f4b819350859857899c5c8ca05d8ea25e8ea36393a86595aa6799af6599b175a6bcb4d3e281afc67aa8bf7ba9bf79a8bf75a4bc73a3ba74a3ba74a3ba74a4ba79a9c096c6dd95c5dc92c4da90c3d890c1d78fc0d48dbdd28bbacf8ab9ce88b7cc87b6c989b5c88eb7c995b9c89ebecaa9c3cad1dfe2fffffffcf9ebfefff6ffffffebd2aab38743926c31887a565f7e774077833f778449798246757c406e77386870",
        "32636b2e60692b5e672a5e66295e66295e66285d65275d64275d64265d63265d63285f64295f6531656a31666b2c656a2d64692b64672d64672f66692c66692b686b28686b28676a2467691e6668216d6d2a77754c8e86287b761c76731d7472207e7c228c881e958f1c9f9721aba21caea417aa9f17ab9d22b6a33ac5ad54ceb864cfbf5cccc037c6c10ebfbe00bfc000d8d52cf9f9f5fcfdf6fcfd88fdfe65fefd68fdfe66fcfddbfcfcffffffd1f0f029a0a2008282057e7d016a6a016261005f5f005d5e015e5d02666202766f028a81049688028f8203847b008578009a8800bfa613e0bd49e3be76c5a4739078415f5214443d05413c0c4a43124e47144f49114f4a0e4f4b054d4b014f4e01504f015150025252015353015454015353015354015556015757015858015958025a59015c5c025f5f016363026c6a02736f017a77048781059f9500c4b500e5d62efaf39ffffff7feffa8feff0ef0ea00c9bf03a29d037d7d027878047f7f086e730c57600f4f57105058115059144f58",
        "174e57184d571a4d571b4e581d4f5a1f505b20515c23535d2554602755612956622b58632b5a652d5a652e5b662f5b672f5b67305c67305c672f5b672e5b672d5b662d5a662b5a662c5a672c5b662e5d6a336271336170346372356573356575366777386a7a3b6d7d3d708140728342758642788a467c8e4a7f924d829550859954889c588ba05b8ea45e91a76395ab6698af6a9cb36a9db571a3bab5d5e48fbcd382b0c884b2c983b1c97fadc47cabc37dacc37dacc37dacc383b1c882b1c7a4d2e7a0d0e59ecee39ecee39ccce198c9dd96c7db93c3d892c1d690bed38fbcd190bccf93bdce96bece9cc0cea5c6d3eef5f9fdf9ecfffff5f8ead6cfa4639d732e80704e7d8d8488abb077a2a75d8a904e7c8449788248788148788145767e43737b41757b41757c3e7278366c7230676f2d666d2a646c29636a2a636a2b646a2e656b2f656a3d6f73407276386c703a6d703b6e6f507d7c4176743a73713b7674377675367575387775397c7a3c8380498e8a94c0b461aba253a79f52a99f",
        "54b0a34fb2a44cb1a352b3a450b1a15cb6a273c3aa7eccb080ccb172bfac4ab2a51ba19d009a9b00a2a600afb206c3c500e9eaa1fefefffbfdbdfbfd79fefe80fefd87fcfce9fcfdffffffb2e7e8149c9d00898b058283017172016c6d006b6b016e6c01767202857e02918601928802898001857900908200aa9709cdb22fe0c257d1b569a28c4a6a5e15423f003b39004442034e4b06504d044f4b044e4b04504d02514e035351025552015554015756025a59025d5b025e5c015e5d015e5d015f5f016262016364026464016564026866026e6c017571017a7602837f04948d01a99e00c6b500e5d43afbed90fefaaefcfb94fffc8bfffc23f3ee00c0b9089d99069897048d8d05767a095e670d555e10555e11535c13515a15505a18505a1a515a1c505b1d505b1f515d21525e22545f2454602656612857632a59652c5a672d5b68305d6a315f6b34606c34606c34606d34616d34606d33606d32606d32606d32606d32606e305f6c33626f3969793867773967773a697a3c6b7c3c6c7e",
        "3d6f803e718240738542758744788a467b8d497f914d829550859953889d578ba05b8ea45e90a66194aa6598ae689cb26a9eb56ba0b76da3b9b9d8e5a0c9de8ab9d18fbcd38fbbd38ab7ce88b5cd88b7ce89b7ce88b6cd8cb9d08db9d08fbbd1add9eeb0dcf0aedbefaad8eca9d6eba5d4e8a1d1e49ecde19bcade99c7db97c5d996c4d696c2d59cc4d49ac3d2cce2ebfffffbfdf4decdb28c946a2979705177969d9abecbbccecca9bcb794aeac7fa0a36e959b648e9559868d4e7d85487881467982477b834b808650848851838659878a608d8e5f8b8c518384477e80447c7f40777c3d73783e70744373754574754976754d787657807c59868057868054857e598c855a8f88569088659f9564a29765a49762a49667a7956aa58f6ba58e63a18a5ea08b76ad9893c0a8a1c6ad9bc0a682b6a154a595248f87078683008b8b009193039599059fa507b5b801d4d62ef6faf9fffff7fefe99fdfe7dfdfe9efdfdfafefeffffff88dddf019a9c008d91048a8c017f7f017d7d02817f018783",
        "018e88029990039d92049a8e009c8d00ae9c02ccb81be1d041daca59b0a148766d204b47003b3c004445004f4f045150034f4d01504f015351015553025653025653025755025a58025e5b02605d02625f026461016764026b67026e6a02706c01716e027270027370017471027b77038580048c86038f8902958e00a69a00c0b006dacc42eee48afaf692f6f248f2e903f0e200e4d600d7cb07d3ca0cb9b407a09f048585066c710a5e680d5c65105a6214565f16545e18535d1a535d1c535e1e535f21545f2256612457622557622658632859652a5a672c5b692e5d6a30606c33616e3562703665723966733a67743966743966743966733966733967733866743867753866743867763e6e7f3e6e7e3f6e7f416f8041708242728543748643768845788a477a8c497d8f4c80924e839652869a54899d578da25a90a55e93a86196ab6599af699db36da1b770a4bb73a7bd6ca4bbb5d6e3b4d9eb97c4db9ac5db9bc6dc97c3d994c0d694c2d796c3d897c3d898c4db98c4db9ec8dda3cce1",
        "b2ddf1b5e0f4bce5f7bce4f6b5e0f3b0ddf0aedaeda9d6eaa6d3e6a4cfe3a1cde19dcade9dcadd9bc7daadd4e4ffffffe5d4b48f7040685b3c7795998abad08bbbcf7cadbf83afbf96b8c0a5bebeaabfbc9cb2b080a0a1699499618f955c8a9155858d4c8089477c85477b834b7c834d7d835481865b86885d8a8b5d8c8c68918f6a949166908c658e89668f8b6b8f8b74928b75928a7f978d849d93809e9479998d789789769687789b8c769986819f8887a38887a48a8ea88da0b59dbccab5cbd4bccbd1b6b8c4ad99b19c6595892f7f7a167a79077b7b067f7e068384058c8e039699039ea103aaaf06bcc100dce19dfafdfffeffd8fefe94fdfeaffcfcfffffff6fefe5dd6d6009a9f028d91038c90038f90039593019c9602a59c03aa9e03b2a600beae00cdbb02e6d215f6e130eddd3fc6bf398d89205757033d40004043004a4c025050045251025453025756025857015a58015a59015d5a015f5c02615e03635f026662026965026d6802716b01756f027c7502817a03867e02877e",
        "01847e028680038b8505968e079f9602a29a00a59b00b1a400c8ba1ae3d747f6f07efcf86af0e724dcd000cbbf00c3b804beb506b8b10fb3ae24b8b6089c9d03797b06676c0a646a0f6068135b651658631857621b56611d5661205762215763235863245964265a66285b68295c692b5c6a2e5e6b30606e3363723565733767743968763b6a773d6c783f6d7a416e7c406c7b406d7b406d7c406d7b3f6d7b3e6c7b3e6c7b3f6e7d45768644758644748645768747788947788b487a8d4a7c8e4c7e914e819451849753879a558a9e588da25a90a55e93a96197ac649aaf679cb26ba0b66ea2b972a5bc75a8c07cadc573a9c1b0d3e1c1e2f2a1cee4a7d0e6a7d1e7a6cfe4a1cce1a1cce2a3cee2a4cee4a5d0e5aad3e8afd6eaadd5eaa9d1e6bde5f7bde5f8bfe6f9c4e9fac7ebfbc4e9f9bbe4f6b6e0f2b2dceeaed9ebacd6e9a8d3e7a6d1e4a0d2e8e2eff2bca2807064437e969897c7df98c8df8fbacc86b3c585b2c47eadbf72a5ba73a4b685acb89bb7bcaabfbda8bbb69ab1ac87a4a3",
        "869f9b829b947896916e9290699091638b8d5c85885e84856a8785698783688681799086839588909d8d9da492a3a690b4af92beb99bcec39fcec39acdc29bcbc29dc8c09ec5bea2c7c2aad0cab5d7d2bee3dfcaf1e9d0f7e7c6f0dfb9d6cba9a9ae8e71907c4c85782e77711c75741b7f7e1883831182850c878c098b90058a90038c9202979e05abb001c8ce2cf0f3f6fefef6fcfdadfdfec7fcfdffffffe0f6f738c7c9009ca106959a059b9e04aaa800b6b100beb608c7bc04d5cc00e4db00fbef15fff835feef42d7ce3ca09c23696a07474900414400494d015052045253025353015555015857025b5902605d036461026763026663026865026b67026f6a02726e037570027a7303807903897f039287049c9004a09403a29602a49804ab9c07b3a402b9a900bdab00c5b205d3bf20e3d541f5ed64fffb64faf144dfd211c2b400b0a500a69e05a39e07a9a306aba806a4a3078e8f018183047579096c720c646c116069155e67185c661b5a651d5a65205964225a65235a66255b68",
        "275c68275d692b5e6b2c5f6c2f616e3162703464723667763a6a793e6d7b3f6f7d41717f4473814675834876844a77854875834876844875844774834674834473824675844b7c8d4c7d8e4c7c8e4c7d904d7f914e81934f829450839652859854889b578b9e5a8ea25c91a65f94aa6297ad649ab0689db46ca1b76fa4bb73a7bf77aac27aadc57bafc780b4cb77b0c9aad1e0cdeaf9afd8edb4dbefb5dcf0b3daeeb0d7ebb0d8edb3daefb2daeeb6dcefc0e4f4c1e3f5b9def1b4daeeb4daeec7ecfbc7edfbc9edfbcaedfccceefcd2f1fdd2f1fdc8ebfbc0e6f8bae2f3b4def1b3dcefaddaefbcd7e0a298837e928d9fd2eaa7d7f09ec8dd98c3d693bfd28cbacd86b5c982b1c47fafc17babbc74a5b76da0b371a2b486afbaa0bbbdb0c2bfb6c1b8babeb0c0c0afc5c4afc7c6afc5c4acc1c2abc1c1aac4c0a8c3bea5c2bda3c3bda5c6bfa5cdc4a8d8caade4d2b0f4deb7fdedcafff7ddfff7dcfef5dffef7e7fefaedfffaeafff9e2fff2d4f6e2b9e8d2a4cbbf94a7aa8584997d6a9180",
        "4c89834489873e8a88398c8a318d8d24898c1a8187127b830b7d8407828804858c028d94029ca305b0b600d4dca5fbfdfffffed0fdfdc9fbfcffffffc4f0f11ebdbf009da209a1a603b4b600c2c000ceca16d9d322e7e413faf919ffff3bffff61eee95db9b53479790f4f51004447004c4f005558035759025658015657025959025d5c02605e016360026663026b6703726d037670037671027873027b75027f7902847d028a8302928804988d05a09504aea000beac00c8b300d1b900dac200e4cd00ecd408ebd63cefe178f9f28bfffe7dfffb56f3e223d6c100b4a400999100918e05999505a19b049f9a048c8c047d7f04797c05797c0874790b6a710e646d12616b1660691a5e681d5e681f5d68225d69245e6b265e6b285e6c2a606c2b616e2c626f306370336573356776386a783c6d7c4071804373834676854877864a79884d7b8a507d8c53808e55828f53818e52808e517f8e507d8d4e7c8c4e7d8d55849555849655849655869856889b57899c588a9e598b9f5a8da15c90a4",
        "5e92a66194a96497ad679ab16a9eb56ea2b970a5bc73a9bf78acc27aafc67eb3c982b6cc84b9d089bcd37fb9d2a6d1e1d6f0fdbce2f6c0e4f6c3e6f9c2e5f8bde2f5bfe3f6c1e5f8c4e7f9ceedfad5f1fcceedfbc6e7f9c3e4f6c1e3f6c0e3f5d2f1fdd3f1fdd5f3fdd7f3fdd7f3fdd8f4fedcf7fddef7fdd6f3fdcdedfcc4e8f8bbe3f5bce4f7b6cfd6a5cedfb2e5fea9d5e9a5cfe2a2cde29ecbdf99c6da93c0d58ebcd08ab8cc85b5c881b2c57daec17babbe79aabc75a8bc6ea2b56f9eb077a2b285aab393b0b4a0b5b3afbcb4c0c5b7d3d0bae5d9bbf3e1befdeac2fff1cafff7d6fffcdffffee6fffff3fffffbfffffafffffffffffffffffffffdf5fef8ddf9efc3f3dfabe7cf98d0c091b7b38ea1aa8d8aa18f73978e67948f5e918e4888883c84862e7f8221797e1a767e15747d12757d0f7a810b7f8606848b048a9102959c05a3a900b7be2ee1e9fafffff2fdfde3fdfdffffffa6e3e50bb2b600a9ad03b8bb00caca00d5d42de0df61f2f077ffff6fffff78f8f774cecd4a9494",
        "186566004f52004f5300575a025a5d035a5d025b5d025d5f025f60026262026564026967026c6a02706e017672027d7702847d038b82028d8402908703938903968c029c9104a29603aa9d01b8a602c9b704dbc71eebd749f7e653fdeb58fdee6efef5a1fdf8c9fdfdc0fffe81fdf437eedd06ccb600aa9900978f03908c059793049b9505928e057f81037277036e73056e73086d720c6d730e6b7311666f14626c18616b1c606a1f606b21616c24616d27616e2962702b64712e6572306673316774336976366a79396d7c3d707f4173824577874a7b8b4e7e8e5180905381915583935985965c87985f8b9b638e9d608d9c5f8c9b5e8a9b5d8a9a5b899a5f8da05e8da05e8c9f5f8ea16190a36292a56293a76394a96497ab6699ae689ab0699cb26d9fb570a3b973a7bc76abc17aaec57eb1c881b5cb85b8ce88bad18bbed48dc0d792c4db8cc3dca6d2e5e1f5fec8eafccbebfccfedfdcfedfdcdebfcd0edfdd2effdd8f3fde5f8fde7fafeddf5fdd9f2fdd6f0fdd2effcd0edfbceecfb",
        "def7fddff8fee0f9fde1f9fee3f9fde4f9fde5fafde5fbfde7fbfddff7fed8f3fed1f0fcc5e9f9bfe8fcbfe5f8b7deefb4ddefafdaebaad6e9a6d2e6a1cee29dcade98c6da95c2d690bed38dbbd089b8cd85b5c981b2c57dafc37cacc07baabc77a6b971a1b46e9dae6c9aaa6c99a86e99a6779ca67fa1a789a4a593a7a49caaa1aab0a1b3b39fbeb89cccc1a0dcc9a4ecd3a4f0dbaff4e4c0eddbb3dec89dc9ba95b1ac91959c8a80938874908a6489875d8684548481437b7a3a787a2f757a2a73792572782173791f747b1b767d17787f147982117d860d828a07868d058d95039aa105aaaf00c5cca9f3f7fffdfdf1fdfdffffff8edbdd01babb00bdbe00cbcb0ddbd848e9e991fafabfffffbbffff9ce1e166b1b1298384006569005b60005e63026065036063025f62026063026164026364026667026b6a026f6d027471027975027e7a02868103908803988e04a09402a59703a99b05b1a206b7a807bdad05c3b204cdba07dec914edd82df7e75ffdf1b2fefae1fefeecfefdf6feff",
        "f0fdfeacfcf64af6e30ce8ce00d0b900b2a202a29705a198059b9403918d05878705797c046f74056c72056c720769710a686f0f686f13676f1667711866701b646f1e646e21646e2464702665712966722c66742e6876326a78356b7a376e7d39707f3c7381407584457989497d8d4d7f915183945687985a8a9a5f8d9f628fa06592a36d97a8709aab739cac759eae6f9bac6f9bab709bac6e9bab6e9bad6c9bac6a99aa6a99ac6c9bae6e9cb06d9db16c9fb36ea2b670a3b871a5bb73a6bc76a9be79acc27db0c681b5ca84b8ce87bad08abed48ec2d894c5db98c8de9acbe19ecee49bcfe8aad7ede4f5fcd6f1fed6f1fdd9f2fedbf3feddf5fde1f7fee5f9feeafbfef5fdfef6fefeedfcfeedfcfeebfcfee8fafee2f8fed9f2fdd2edfcddf7fde4f9fde9fafdecfcfeedfcfdeefcfdeffcfdeffdfdeefdfeedfdfde7fafde3f9fddef8fdd4f0fbcaebfbc8eafbc3e7f8bde3f5b8dff1b3dceeaed9eba9d5e8a5d1e4a0cee19dcade9ac7dc97c5d993c0d58ebcd189b8cd85b6cb82b2c7",
        "7fafc37eadc07caabc7aa8b977a4b575a1b0739fad749ea9759da8779ca67a9ca3849fa18ba09f93a49d97a39ba0a69ba5a698a5a696b9b49ea9aa9899a1938e9b9082968d77918b6b8b885d86865481844a7d82427a803c787f35777e32777f2e767e28757d24757e21767f1d78811b7a83197c85167f8813838c0d8a9207939c07a0a700b2b739dbe1fbfefefdfdfefffdfd6ed1d400bfc100cecf18dada5ceeecaeffffd8ffffc9f1f283c8c838999c06787e006c71006e73026f75036c7101686c01676b01686b026a6d026a6d026c6e026f6f027473027b7802837e02898302908802968d039f9405a99d05b3a404beae04c6b505cbbb03d3c000dac500e2ce00ebd919f7e549fcef89fef6c8fefdf3fdfefffdfefffcfee2fdfd9cfcf642f8e800ebd100d6bb01c6b205b8aa04aba103a09902918c02818103787c057579047277067076076b7208696f0b676e10666f1566701867701b67721e67732066732367732669742969752c6a772e6c79316d7c346f7e3771803a73833e7686",
        "417a8a467d8e4a80914f849654889b588b9e5d8fa26294a66697aa6c9bad739fb079a4b582aaba89afbe8bb0c08eb3c286aebf85adbe84aebe82aebf7fadbe7dabbc7baabc7ba9bc7caabe7babbf7babc07cacc17daec47fb0c680b2c883b4ca86b7cd88bbd08bbed490c2d894c5db97c8de9bcbe1a0cfe5a6d2e9a9d6edadd9f0acdaf3b5e0f6e8f8fee4f9fee1f8fde5f9fde8fafeecfbfef1fdfdf5fefef8fefefcfdfdfdfdfefbfdfefafdfdf7fefdf2fdfde8fafdddf5fdd6f1fdd3f0fceafdffecfdfff0fefff3fffff7fefefafffdfdfefdfefefdfcfefdf9fdfdf7fdfdf3fdfdeffcfeecfdfee5fafedaf5fed1f0fdcaedfdc4e9fbbfe5f8bae3f5b5dff3b0dcf0abd8eca6d5e8a4d2e6a1d0e59ccce198c7dc94c3d990c0d58dbdd28abacf89b7cb87b5c884b2c581afc27fadbf7eabbc7faab97fa7b47fa5b17ea4ae7ea3ab7ea1a87a9ea57b9ca07f9c9f829c9d839c9c95a7a58aa1a0799696709393698e90648d905c8a8e588a8e4e858c447f87407d873a7b86357b86327b86",
        "2f7c862c7c87297d87287e8925808b23818c21848e1f86901d8c9618939d109ea70aacb301c2c7b3f3f5fffffff7fafb4cc9ce00bec41cdcdf6af4f4b6ffffccfcfc99dbdd4eb0b50f8c94007a81007a83007d85047c82027a7f01787d02777b01777b01797b027b7c027e7f028180038482028a8602908b019891019f9703a39b04aaa005b2a704bcae02c9b805d7c416e4d121ecdb1df0e124f3e43ff9eb64fcf295fdf8cafefce5fcfce7fefeddfffebefefb9bfdf97afdf733f8e713f0db08e6d00ad6c208c5b605b8ac04a29a038e8c028686028182027d7f037a7e06777c09747b0c727a0e7078116e77156d77196d771e6e79216f7b24707c28717e2b717f2d72803175833477853879883c7c8c417f904583934985974d889a518b9d568fa25d95a8629aad689eb170a2b676a7ba7babbf82b0c489b6c894bbcc9ec1d0a4c5d4adcad7b2cddabad3dfc1d7e1bad3deb2cfdcadcddca7cbdba3c9d9a1c7d79cc4d59ac2d597c1d495c0d495c0d494c0d493c0d593c1d693c3d895c5da",
        "97c7dc99cadf9ccce19fcfe5a3d2e8a7d5ecabd9efb0dcf2b4e0f6b9e4f9bee8fbc5ebfcebfafeeffdfeebfcfef1fdfdf6fdfdf9fefdfdfefefefefdfffdfdfffefdfffefefffffefffffefffffdfdfffef7fffef2feffeffeffedfeffebfdffcee9f4d1ebf6d3ecf7d5edf8d9eff9dff2fbe5f5fde9f8feedfafef1fcfef3fdfef7fefef9fffefbfffefdfffefdfffef6fefef1fdfeeefcfee9faffe2f7fedcf5fed7f2fdd2effaceecf9cae9f7c4e6f5c0e4f3bae0f0b5dcedb1d9eaabd5e7a4d1e29dcbdd96c6d991c1d58dbdd188b8cc85b5c883b2c580aec17ca9bb77a5b674a3b272a0ae719eab719ca8729ca6759ba57398a17b9ca2749aa167929b5e8e97598b95558a9450889349859043818d417f8c3c7d8b387d8a347b89317b892e7b892a7b89277b89257c89247d8a22808c1f828e1d84911a8a9616929f129da702a8b23ed1d8ffffffe4f4f433cdcf18dedf78fefdacfffface7e766bbc01d959d007f8a007c88007f8a048089047f88027c84017b82027b82027b81027c81",
        "037f82038184038485038787048c8c04929204989504a19c03aaa303b0a702bab000c7ba00d6c70be4d527f0e04cf8eb80fcf59ffdfaaafdfac7fdfdd5fdfdd4fcfcbafcfb96fcfa6efbf449f7ec37f4e72cf2e21dedde19e9d811ddcc0dcec00abeb307aaa2039995028f8d038988038383027f81027a7d037679047378077077086d740c6b73106b75116b75146a74176a75196a751c6b761f6c78226d79266c7a296d7a2c6f7d3170803572823875853d7889427c8d467f914a82944d859751899b588fa25d94a66398aa6a9cae71a0b278a6b782acbd8bb2c196b7c59ebdc9a2c0cca9c4d0b1c9d4b9ced7c0d2d9bdd0d8b3ccd6abcbd7a8c9d7a7c9d7a4c8d7a1c6d7a1c7d8a1c7d8a0c8d9a3cadca7cfe0abd3e4acd5e6aed7e8b2d9eab5ddedbadff0c0e3f3c5e7f6caeaf9cfeefbd3f0fdd7f3feddf6fee5faffebfcfff9fffffffffefefffefffffefffffdfffffefffffefefffefafefef6fdfdf2fdfeeefbfeeaf9fee7f7fee5f4fde1f2fbddeff9d9eef7d6edf7d3ebf5d1e9f3",
        "82bddd85c1e18ac4e58fc9e897d0eca0d7f2a9def7b2e4fab8e8fbc0ecfcc6effdcaf1fcccf2fcd0f3fcd1f2fccff2fdcef1fdccf0fcc9f0fcc7eefbc2ebfabde8f8bae5f8b7e2f6b3def4b0dcf1acdaefa9d8eea6d6eca2d2e89fd0e698cbe191c5dc89bed681b8cf7cb3ca79b0c675acc271a8be6fa5bb6da2b86a9fb4669bb06498ac6296aa6295a76192a46293a36694a363919f69939d628e995888965587954f839149818f437d8c3d78883875863573833272822e72822b7181266f80236e7f1e6d7d176b7b126b7a0e6b7a0a6b7a056d7b03707e027685017e8c028894009aa6caecf0d0f4f653e4e57af9f5aef8f887ced2399fa700818a007883007a86037a8704798401758001737d01727d00727c00727b00777f007b8300808600868a008d8e00929200999700a09e00a8a400b1ab00bbb200c9bf00d4ca0ee1d72aece251f6ed75fcf89cfefcc0fefddbfeffd8fdfebdfdfd9dfdfd75fdfb51fcf731faf216f6e803eedd00e5d500dece00d7c700d0c200c3b700b3a900a69e",
        "009a94008e8d008887008383007a7c007377006f7300696f00656b006169005d66005a6200586000576000565f00555f01545e02525c02505a03505b04525d055360094f5b0c4d5a104d5b134d5c164e5d19505f1b52621d536420566722586923596b255b6d265c6e265c6e275e702960722c627531677b356c803970843d748840758a44798d4d809553869a5a8c9e5a8b9e55889c51879c52889e558da25890a65a92a95e96ac6199b0649db469a2b86ea7be71acc474afc87ab4cc81bad189bfd790c5dc95cae29cd0e6a1d5eaa6d8eeabdcf1afdef3b4e2f5bce7f7c4ebfac9eefccbf1fdd2f2fdd5f3fdd7f3fddaf3fcdbf4fddaf4fdd6f4fdd0f3fdc8f0fdbeebfbb6e7fbb0e2f9a7dcf69fd6f297d0ec91cbe88cc7e485c1e07fbcdb6da7c46fa9c572acc877b0cc7cb4d07eb7d37fbad583bdda86c0dc88c1df8bc4e28bc4e28cc6e38dc8e48ec9e48ec8e48dc6e28ac4e088c2dd87c0dc87bfd985bcd784bbd483b9d281b7d080b5ce80b5cd7eb4cc7db1c97eb2c87eb1c87cb1c6",
        "79adc476a9c073a6bb72a4ba73a5ba74a6ba72a4b970a3b871a4b971a3b86fa1b66da0b46da0b46ea0b46fa0b471a2b576a7b876a8b978a9b86fa2b1689cac649aaa5b94a5548fa04e8c9c4986964380913e7b8c3b7a8b3579892f77872972822572812072801a6e7c156e7c116f7c0c6f7b0a737f08798608828f088996008a985dc5cdedffff7df3f489e1e269bfc41a9ea6008995008592018894048893028691018993028b94028c9403909603939805979c089ca10ca4a710a8ac17afb21eb6b728bbbc31c3c23acccb3ed6d346e1dc56ece65ef0e972f7f28cfcf9a1fefbb9fffec6feffc8fefed9fdfee4fefee8fdfde8fefddffefecefdfebffdfdb1fefc9dfdfb8bfbf77df9f46af6f061f2eb5aede551e5de4ddfda46dbd63bd1cd31c6c327bdbc1db6b614b2b00eabaa0aa3a40a9fa00a9b9c0994970a8f930c8a900c85890b8086097b820a787f0d757c0d717a0e6d760f6972106771146a74156b76126470125f6b145e6b155e6c175c6b1a5c6b1d5b6b1f5b6b235d6c275e6e",
        "2a60702e6274316577346879386c7d3b6e803f7385467a8c497e904a80934c81934c81944d8296588a9d6292a36594a46395a66496a96294a76395a96698ac6699ad6699ad679aad689aaf6a9db26c9fb36d9fb46da0b56ea1b670a3b872a5bb73a8bd76abc078adc379afc67bb1c97cb3ca7bb3cb7cb3cd7db5cf7eb7d27fbad781bdda89c5df92cbe695cfea95cfeb95cfea94cfea93cce991c9e790c8e58ec7e48bc3df8ac1dd88bfda82bad67eb6d379b1cd74adc870a9c56ca6c26aa3bf518aa6538ba7558ea95791ad5a93b05b96b25d9ab5619fba64a2bd67a3bf69a5c16ca8c471acc778b3cd79b3ce79b2ce77b0cb75aec975adc873acc571aac36fa8c26ea6bf6ca3bb6aa0b86a9fb66c9fb56c9eb46c9cb16b9aad6696aa6192a66091a45d8da25c8da15d8ea15b8da15b8da1578b9f54879b54879a54879a54879959899b5f8e9e6692a06a93a06b939f70959f79999f7c979b7390936c8b9164868c547a81466e773d697233666f2c67702666711e657019657014667010646f",
        "0c66700b69730b6a740a6a750a6c77096e7a08727e077785067c8a037c8c1696a4bce8eb70bec2338f97057b88007a8a00829003818f037a87017582007581007681017782017983017c8402808802848b04898f0790950a969b0d9ba011a1a416aaad1bb2b420babc24c5c425cbc828d0cd2dd6d22ddbd630e1da35e8df3defe650f5ec5ffaf26efbf58bfbf7a3fdfbc8feffd5feffb1fefe88fcfa71f9f45ef4ed4ef0e844ebe13ae2d931dad130d2c92ec3bd2fbbb731b9b630b0ae2da5a6299c9e2394971c9093158d900e898c0a85870981830a7d810a787c0a74790a7278096f74086d72086c730a6d750d6d750e6b75106c75136f7718717a25757d287c821a7981147079146e77157079166f78176d77176c761869731a67711c67701e656e20636d21646e24636d25606b285f6b2b606b31636f3c66714568714e6e7657757c5e7d836e8c937f9a9e809b9f75959b6c919b68919c638e9c628e9d5b899a5484965382935381925483955483955684955987985988995a899a5b8a9c",
        "5a8b9d5b8ea15f92a66498ac669aae679bb0679db2689eb5689fb769a0b96ba2bc6ca4be6da6c17bb3ce7eb6d07fb8d27eb6d17bb4cf78b1cc74aec971aac56ca5c0669eb9649cb7649ab66198b46097b35d95b05a92ac5990ab558da7528aa4386c863b6f893e748d407891437c9545809a48859f4e8ba45290aa5694ae5997b15998b25b97b1609bb45d97b15c94af5c94ad5991ab578ea7568ba35389a15188a052889f5489a0578aa05b8da26090a36492a66994a66791a1648d9c5e86945a8391567f8e527c8a507883577b82648286708a8a768a8a768d8d778e8d728684677d7d5e7475576d6e4c636642585a3d52513f55554d63613d575727484c20454b183f461139410d39420a3b44083d45063d44043a42033a43023a42023a42023b43013d46013f48013f4901414b00444f004a5600505d015563005f6f2b8b96278791006673006f7e00768703778701707f006b79006875006370005f6c005e6b005b68005965005a65005a65005965005a66005d69005f6b00616b00636d",
        "00697300717a00777e007b8200808500878c008f93009a9b00a5a500afad00bbb800c7c100d4cb02e2d710eee02af5ea62faf768f9f731f2ed12ece401e3d800d8cc00ccc100c0b700b4ae00a9a4009d9a009290008e8d008a89007f80007477006b6f006369005d6400565e004e56004b5300485000454d00444c00424a004149004049003f48003d46003a42003a41003a42003b4400404800434b003e4600444c003e4700353d00313a00313901313802323903343b05353d05363f053940053941063941063a41073b42073c46084049094048073f480a40480f3a4111363c183a401d3c402a45484058584e64614b5d584d5e595265625c6e6b6b7c7673837d7889847c8d89818f8a7c8c87708482667f7f627d825d7d85567b85587d885c828d5f8793618b9964909f6794a36493a45e8fa2588ba056899f54889e53899f558ba2558ba25f96ae639bb3649bb3669cb5659bb3639ab26299b26096b05d94ad5c92ab588ea8568ba55286a04c819b477d9644799141768d3f72893e7187",
        "36697f376a81386c82396d833a70873b72883b73893c748b3d768c3e778e40788f417a92447e95467f96477e96487e96497f964b80974b81974d80974c7f954c7f944d7f945082965484985c899a67909f6b919c6b8d966b8a906a878b69848868818173847f909a8ea2a8999ea2919196857b877d62746f46605f334e5223414515373c1031370f32390f333a11343a16393f244a5044686c385e621c474d133f470f3b440d3b430b3b440d3e470e424b0e434c0c444d0b464e0b4b530a505808535c075760045a64045c65045c65035e6803616c03616d02636f027280007685006977056e7c036f7e01687701647300616f015f6c015f6b01606b01626c01656f016670016870016c72016d73016c72016e7401717702727802717601727902777c037d8202808503838804898e059295089a9c0ca4a411afae1bb8b61fc1be24c8c52cd0cb35ddd83be9e142f0e75df7f25df6f144ece540e5de37ded62ed3cc2ac8c226c1bb22bab51cb3af13a6a30e9e9b089a98059392048989037f80",
        "047b7c037678027073026c6f01666a016166025e63025a6101565d01535a024f58024c55024a5202485102474f02474f024851024d5703596205666f05646d055b62035058044f58034a5203475004444c044149044048054048064049064048063f48063b4405373e05343b05333b07343c08343b073138072f360b31390d333b0d363d0f363d14383f22474d3a5e6023474b14383e12353b12343a17363a1f3b3d2d4444405754596b65757c70949481aeac97b5b099a7a491868d836d7f7b657c7b667e7d6881826a8488718d936d8e985e88955381924b7d8f46798d44788d43788d41768c467c924a8197497f96487f96487f97477e96467c93457a9243788f43778e41768c3f748a3e71883c6f853a6d84396b8137698038698038697f2854672a56692a586b2c596d2e5c702f5f7330637733677c35697f376c81386d84396f86396f873a6f863e7389467b91487d9346799044768c427488417285407083417082416e7f4771805478836883867a8d8b8d9993a5a99cbbb8a6c8bda5",
        "d7c3a2e8d1b0beb79f818d814d666427494f163c451138420e333c0e313a14373f143840153a41193e451d464e224c542c555c3c656b6686875b7e7f386165315b602e5d642c5f682a606825626a1f6169195d6511565f0d515b0b525b07505a054d58034e5803505b02515d01525d015562015865005a66006571027a8700818e0084900096a2009ca60296a003929b03959c02959b019397029397029197038e93038b9102878e028288017d8301798001777d01767d01737a01717701757b017a80017f8401808602858a028c8f029395049e9e05a6a407b1ac0bbbb50ec7c012d4ca1be2d534ebdf4ef2e866f8f290fcfb93fdfd74fcf85df7ec3aeee220e3d715ddd113d4ca13c6be0fbab30ab0aa07aaa505a29e029593028988018385027e8201787c017276016f73016a7001696e026c70026b70016a70026f74027276027277037177037077027077026d74026a71026a71026971046e76046d76045b63014c53024a5502465202414c02414a023f49023e48034049053e4907414c",
        "0846500947510948510a48520d4953114d57144e57174a541a49521f4952214a52214d55234c53274b50315355567473416567294f5324474b1c3f4315363c0f2f350c2e340d30370e2f36113035263f404b5b55797d6aaca386e8d2b1e7cda5d4c19ec5bea9b0b0a09a9e92848d846c7f7d5c7b8153788147727e3e6e7c3c6e7e3d6f7f3a6d7f3f7286477b904a8096477d9342768d3f748b3e71883e70873d6f863c6e8338697e3465793160742e5d712c5a6d2a576a2855682554662453652853652a56682c596b2e5c6e305f7231627534667a36697e33667c31657c366d8440798e4981954b8597487f944073883a697e3c6f83417b8f40798d3d71853e70844170824571825278827e9191b9bcb2e1d3bcf2d9b9f7d8b3f6d8b1f6debcf8efe28a958b45616036565a2b4c5222414822414722444a1f42491d4047264f5729555e2c565e355c6243686e55767a66838386988ec0c2b0adb7aa648786467378366c7428636b235d63124b520c454e0a444c05444d03454f024650045e68",
        "03626c005964005964005b6600606d006977017684038491049dad04bfc959e7ec6cedf032eff212e0e500cdd100bec300b1b700a8b001a2aa0298a2038f9903879103838d037f8a047d87047b86037a84037983037982037881037881037a83037d8603828803858a038b8e029193029899019d9e01a7a600b2ae00bbb500c7c000d5ca0ce2d426ebde43f2e761f8f192fbfa94fbfd70faf654f5ea35ecdf1fe3d50fddd002d2c700c4bc00bcb600b4af00ada902a5a2039c9a039595048f9003898c027f8402777e027279026b7302666f02666e02636b03606903626a03636b03636b03666e026971036f77037b8203868e04919504989c09a7ab10b3b713b2b608939904878f037880036872025e6801566100505b004e58014d5601414b003d47003b45003942003a43013b45033d46083e460c3d460e40482050572a596132656d4674795c7e7f79918babb5a8899b92577472456769395f622e575c255055214d521e43471c3c401f3e412543452541433a4f4c576256747766e8e0d0",
        "fdedd2faddb5fcdfb7f8debbead9c0c9c1af909a8e678587527881446f7b3f6f7d3b6f7f3b72814078883c71833a6e80407687487f9250869a4f839845788e3c7085386a8037697e39697d35657a326276305f732e5b6f2b596b2755672552642855682a576a2c596c2e5c6f305f7234657832697e2f6a8041798c50899b5790a34f899c3e76893063763b6e8343799049819a4f91a948889e40768b40748847788b4d7d8d547f8c95a8a9f1f1e6fff0caffe8befde9c3fcebcafdf3d7fff3cff8eddb93a19e597372425f6236575c3c62673a656c36626b336068315e662f5c63315d63345e653d656a4f7174698382889996b3b9adefeddee1e2d5adb8ae90a6a37b9b9b648e9154858a417a8035727a2e707827727a1f7079166a7412767f11848d0e88900c8f960c969d089ca205a1a802a1a800a7af00b3bd00c2ca20eff0ecffffe6fefea0fdff6dfcfe48f6f831f1f21ceeee09eae900dedd00d3d300caca00c2c300bbbc00b5b600b0b200abad00a8ab00a7aa00a6a800a5a700a7ab",
        "00adaf00b3b200bab900c3c000c9c500cec800d3cc00dbd104e5da11ebdf25f1e53ef5eb5cf9f279fbf691fcf9acfdfbccfdfdcefcfeb1fcfd9ffcf989faf475f8f05ff5ec3ff0e623ebdf12e7dc07e3d800ddd300d5cc00cec500c9c100c3bc00bab400b0ac00aba800a5a4009e9e009c9d009d9d009b9a009a99009a9a009d9c009e9e00a1a100a3a300a6a600abab00b3b400babb00bfbe00c4c300d4d112e9e300d1cc00bebb00a8a9009b9e00909303888e058288087d830b797f0d5e660e5a630f5c6410616a13676f19666e22656d2b656d33676f3f6f765e8386678686688887829b97a0b0aac1c8bbf0ece0c8cabe859286657e794d72723c6667356062335e6031595c32585a395e5e416261405b583f5753616e62898f85e7ddccfcf2dbfdf7e0fcefcbfdebc5ffe9c1fff3cff7f3e6adb4ab62888b527e884675823f6f7e3c6e7e40778848839741798e3b7185386f81356a7b4175874f819456899b56899d477d92306b8133697e35677b3060742e5d6f2c5b6d29576a295668",
        "2b586b2c596c2d5a6e2f5d713263772f69804d8ca279afbf5c93a543798e346b8229607625596d49819a4f88a1568fa75a95ae5091a93e758b467c924f8599588b9e6091a2739eabc6c6bbfffdeffefeedfdfdedfefeeefefff2fefffdfdf8e5fee6b8fbe4c8cfc6b7939c9768838653767944696c3c60623c5f613c5f623a5e623b5e61395c5f3a5c5e3f606246666655726f6c8580acbbb3a4b5ae758f8c5e8180527879466d7240676c3b666c36656d336771306d772a717b25737c24727c2875812b7b862e828e368d9b3a9ba73dacb545b9c04dc3c94bc7cd4ad7dc44f0ef8afcfafffcfde7fbf9bffdfd94fdfd6bfdfd56fcfc4df9f84ff8f650f9f653f9f550f9f34ff8f152f8f051f6ef4df3ed4bf1eb48efeb45ede942eae63de9e63dece73defe838f2ec39f8f244fbf552fcf65efdf86afdf977fdfa89fefb99fdfca9fefcbafefecbfefedffefef0fefef8fefefbfefef1fefee5fefed4feffc3fefeb0fdfe9dfdfb91fcfa84fbf874fbf768fcf75bfaf54ef9f244f8f13cf6ef",
        "36f1e935efe639f0e83fefe743ede644eee742e9e343e6e044e6e045e2dc47e4dd50e8e251ebe44dede64ef0e850f2e953f7ee5efdf569fff976fcf88afaf8b3fcfb8cefed64d4d54bbbc049a9b0469ca33f929b3b8b953d858f3b7d8737788132737c2b6f77266a7424636d255e68295a632c596133606638646a5072745070713e60614765655a7572758b84a8b7ae849992516f6b4a676444626042605e43605d425e5b415e5944615c4a6862516c67617773859189bdb9a8f2e2c7fae0acfbf2d8fdfffffefef5fefef1fdfcebfcfae7ffffffe2d3be89a4a26e9ca65c8e9a508593487e8d3c7080477f924f889e4b81964a7e94457d93285c7127576a3264774375876392a37badbe4b879e32698035667a3161742f5e712d5b6e2b5a6c2d596c2f5b6e305e71336478326a81528fa5a5d3e04c8da32a667e265a6f2251631f4d5d1b4959568ea6639eb85b95ae5c97b166a3bc67a4bb609bb05c94a95c93a9669aad78a5b79fb8bed0c9b6f0e4d7fdf8f3fffffffefffffefffffdfeff",
        "fdfceffdf0c8ffe7b5ffe2b7efd8b7d1c3acaead9e919a907a8982697b755e716a586c66586c66586d67596f695a716c62777272847ca1ada499a8a26b85824f7070406566365d61335c602954581d4b5219475014454e10444e0d434e0a434e07454f044852034c5802515d025662025b68066573096f7c0c7684128c9a1ab0bb0dd7da80f9f9fbfcfcd6fdfdd4fdfeb4fdfd68fbfa1bf0f104dcdd0dd5d81bd6d721d6d626dcdb2ededd35e0de3ee6e245ebe64defea5af3f06bf7f47ff9f691faf8a6fdfbbcfefecbfefed9fefee0ffffe8ffffeffffff3fffff7fffffcfffffffffffffffffffdfdfffcfcfffdfdfefefefffffffffffefffdfdfffdfdfffefffffefffefffffcfffff7fffff4fffff2ffffecffffe4ffffd8ffffc8ffffbdffffb3ffffa8ffff9fffff94ffff8cfffe79fffa67fdf65ef8f154f2eb4aede647e8e33de0db32d7d22cd2ce26c9c622bdbb22b4b324b1b228b6b728b7b926c2c31c959b1170780b626c095b6506545d034e5802495301475100434e003f49",
        "003d47023c46053a44073a43093a430d3a42103d4417454a1e4b513c61624263623a5c5d446361546e6b6e827b9aa5998e998c748173717e6f6d7a6b6c79696c77696c7769767f718b9182a8a692c4b69ce1cba9f8deb4ffe6b3fcecc4fefaebfdfefffdfcfffdfefffefffffffefbfdf3e3f4e4cdbdc6bd8fb6bf7ba8b3669dab5c95a46097a76ba2b468a4b85a94aa5891a75a95ab4d8c9e1b4a5a1d4959245161265667265a6d548395afd8e55f98ae336b8134657a305f732e5b6e2c596b32617534627634647838697e336a83629ab089c6d61a5e7525586a194556113643113542133b49143d4b345d6e55879d6fa5be7eb4cc81bad385c1da87c3d97bb6cc73abc179a9be84afc2a5c0c9cbcbc3e3d6c2f4e4ccfdf1defff9edfefcf8fefffffefffffefffafdfcedfef6d8ffefc7ffecbfffe9bcf8e2b9ebd8b6d8caabc5bda4b8b199ada58da39b849d94799b93789f9980b6b199aaaa94828c7c66796e536e674568644067663862632e5a5e28555b2250571e4e561c4d57184e57",
        "144f5912525d0f5660095561065761035a66015e6b00636f006c79007f8d0092a001a7b202d8ddb9fdfef9fefec1fdfeabfcfdaafcfe9efdfe64f2f324d5d801b4b900a4aa00a2a800a0a6009fa300a2a400a2a400a6a700aaac00afb000b6b602bcba08c4c014ccc720d2cc31d7d147ddd858e3dd6fe9e483efeb92f4eeabf7f2c1f9f6d0fcf9e3fcfbf4fbfcfcfdfdfefefdfefdfdfcfdfdf8fcfcf1fcfceafcfbe1fcfad3fbf9c3f9f7b4f7f5a3f5f394f1ef84eeec72e9e761e5e14cdeda3cd6d331ccc926c0be1db6b616acac11a2a20d999a09929406898d048388017c8200797f00777c007279006d74006a7100677100676e006b7300777f00838c008d95006a72005b6300535b004d5500485002464d03444c04434b05414a07414a0b424a0d424a10424a12434915444b1b474c1f4b4e2650532e56573d5e5a47635d516a626374687c867495957db9af8dc1b28abdac84c0b391c4ba9cccc3a6d7cdaae4d6b2f3e1b9ffe9bbffebb6ffecb7fff1c6fdf9dffdfff3fefffffeffff",
        "fefefffcfaf4fef7e4fcefd4f3e2c5dfd7c4c2d3d397c0cc89b6c27fb3c178b4c57ebbcc82bed27ebcd07bb8ca76b1c4639fb23d7584123e490e3a46103b471139451744512353621d556999d8e177b1c0346c84376a80336479326175305f7238677c38667b38667b37677c3a6c80346c845795ab4683961746550f34410e313d1033411337451339460c2f3b1034402a54634c798a6e9aad8eb9cca2cfe0a9dbedb0e2f4bbe3f2b1d8e8aad0e0b4d3e0bed4dcd2d8d6e8e0d0f7eaccfae8c4fae5c2fbe8ccfdf0dffff7effffffbfffffefffffefffffcfffff7fffff1ffffecffffebffffeafffee7fef9e5faf2dff8eddaf4e7d5f3e3ceebdac0d6c7adbdb59ca4a48f8b968672887d5d7c75476e6c31606221575c175258114d550c4c54094b55064b56034b56024c57004e5900515d005662005b68006774017380027e8b058f9c02b4bc28ecf0e8ffffebfdfd99fcfd69fafd50fafd67fcfe75fcfd5aeded3cd3d516b5b805949c04898f04878c048388048186048185048488048b8f",
        "049396049899049f9d05a6a30caca61fb4ac31beb544c5be57cec665d7cd77e1d489e9db9cf2e4bafbf0dbfff9f4fffffefffffffffffefffdeffff7d7fcf0bef4e7a9ecdf94e4d87cdacd64cfc34ec5bb38b9b024afa715aaa207a199009791008e8b00828200787a007175006b70006569006066005d6300585f00575e01575d01575d02575c02575d02555b02545b03565d035960035b63035d6603646e03687302545d014d56004a5300444d004149003f47003f46003d45003b42003a4000393f003b40023d420b414418474925504f365c584969635b746b7383778b9282a2a391beb8a4d7cdb8ecdfc9f7ecd6fbf2dffdf6ecfffdf5fffff3fffff3ffffeffffff1fffff5fefff8fffffafffffdfffffdfffbf1fff5e3ffedd0fde6bffce4bafcecc9f6eacee4e3d3cedbd9b7d5dda6cfdaa8d3e0b1dfecabe0f0a8dfefa9d9e996c5d47cacbb5b8c982f616c113d47052d370a323d0d36420d35400c323d0b303a14414d4284956aabbc3b748a376b7f35667b346378326275316175",
        "35627636627736637735647937677b3b6d823e748c3b7187356b7f2556661843511237440f323e0f313c11343f123845133c4a123f4d1a4a59316473518291719bab95b9c7bad7e2dbecf3f2fafdeff8fce8f3f9e3eff6e3ecf2e7edeedde0d8cdcab7c4ba9fc2b497c6b291d1b994dfc6a3e8d0aff2dcbff9e8d3fdf1e3fff8eefffefafffffffffffffffffffffffffffffffffffffffffffffffffffffffffffbfffdf1fcf5eaf2ede3e6e4dcd7dad2c4cec8aec2bf96b3b484a6a8719a9d608e924e808640787e357177286a711d686f16646c0e636c096872056b76016e7a007f8d019ba700bec846ebefedffffc7fdfd7ffcfe4afafd1bf8f823f7f635f8f533f8f41fe8e304cac600a9a9048789047379037277036f74027275037879057b7d097f800e8283188787218e8e2e97943d9e9a44a09c50a29d5ea79f6baaa37cb1a892bdb0aac9bbbcd0c3ccd9c7e8e9d4f2eed8e1e4cfd6ddcac7d5c2b6ccbaa4c4b498c0b285baad6fb0a560aba253a59e459f99399c9725938f188885",
        "1184820b7d7d07767606727404696e036368036166045a6004555a035258025056024d53024a5001484e01474e00464c00454b00464d004951004c54004c54004b5402464e05474e08454c0a444a11484f184e5521555b2b5b60325f653e6b704c797d5b85896e9396839e9f9dafadb1bdb8c7ccc3d9d8cde6e1d5f2eadcfef4e4fffdedfffff6fffffffffffffffffffefffffffffffffffffffffffffffbfffcf3fff8eafff2defae7cbf2d8b1e7cba1dabe91ccb082c2ab82bdae8abfb494c8c7b2dee4dee6edeee2eef1e4f2f6edf8fbf0fbfee9f9fdd2ebf1add1da88b2bd63909c396b771a4d5a0c3f4b0a39440e3a440e37410b313b082f38092f380f35401d4b592e6576396e8240758d396d81346477336275326073305e72305e713f6f833e6e823d6c803b6a7f3a6a7f3c6e8242768c386a7f3463773462743262742e5d6e2550611b4352153b47123845143e4a1a46531d4f5d2159692a65772d6a7e3575884485995e9baf83b8c7a3cfdbc3e3eadef0f4eef8faf6fbfcf4f8f9",
        "edf1f2e1e1d7cec9b6b7b3a1a7a490a09a859f947ca59576ad9a76b29d73baa374c3aa7cccb388d8c095e6cda4efd9b2f5e4c2faeccffdf4ddfdf6e1fbf3dffaf5e0fbf2d8fbeed1fbeacdf2e2c6e6dac0dbd4bfcacabbbbc2b7b0bdb5a2b8b495b1b18baaac82a7ab7ea6ab78a2a7729fa56a9ca261989e5a969d51939b4a939c429ba73aa4b034abb51dc7d08cf8fbebfefeb1fdfe77fcfd3afaf90bf5f20eefe819ebe217dfd81dd2cd19bec1009a9c008384006d71005c6102575c03565b035157024e54004b50004a4f00505501575a05585b0d5f61156364216665336e6a487c75628e83789c8e8ca693a9b69cdbdbc0ede8cececfb4adb9a495a99886a19373978b5d887f4b7e783d76732d6c6b2669691d6567145d5f0e5557095052084f51054e50054e50065052054c50054e51054f53044d51044f52055053054e5106535507575b075a5f0b606412676b176e721b70751d747a24797f2e787d33787e3b8086448187497e834f81865c868964898b6b8f907193937395937e9c98",
        "89a39c93a79ca0ac9caab09bb9b89dcbc2a3d9cba7e2d0a9e8d5acecd7adf1dcadf2e1b4f0e4bdf0e4c4f4e5c4f9eac7fcf2d3f9e9bff4dba7ebce95e2c388d7ba81c9af7abaa474b09c70aa9871a59978a49d81aca78dbab8a4cacbbbdbddd5e7eeeef4f9faf8fcfdf2f9fadeeef0c1dee39bc8d272aebc5194a4387f8f246e7d1a5f6c15505d14465213404a0f3a430c353e0d353f123b46184450204e5d28586a2f617332627537677b417389396b7f37687b38687b39687c396a7d3a6a7d427186416f843e6d813c6a7f39687d39677c3b6b80356478326073335e71325c6f325c6e325c6f315e70315f712e5e702d5f70285f70396e7f39798b2d768a34788b3c7d8f407e904381924787985294a461a3b274b0bc8bbdc6a8cdd1b3ceceafc5c4aabbb7acb5acb5b6a9c1bdabc3bca7c9bea6d1c3a4d6c4a2dbc8a3e1cea7e0cda6ddcaa5d8c5a1d3c29bd4c099d7c399dcc89ee7d2a5e9d19ddbc291cdba93b8af91a1a48a8f9b86809383728c7e6c898060827c5479764972723c6b6d",
        "316369275d641d596017575f12555d0a5059084f5906525c05535e0656620a616e0c6d7a0c737f0e808f0c97a30ccbd2a8fdffeffefdb3fdfe5cfdfe1cf9f512f3eb13efe70eede522ece266dddb7ecad04eb5b7239e9e1184860d797b0f7275126d71186d71206f722c73753677763b76733f75704777714f7c73587f7167877775907e86957e929a81a4a688c6bc96ebdcb5f5e6c1e5d3a3d1c49cbcb797aaad9597a5908098866e8c7c6487775c84745581724c7c6f3973692b6a642768632268641a636016605f135f5e0f5b5b0c59590a5757065454055455055253044c4f054b4e054a4e05454b07444a09444a0b44490b4248083f46073b42083940073a41053a4004363d03353b03373d033b41033d420742460a45490e484b154d4e1a4e4d1f504e255351295652315b563d645c486b62507066577569647c707585768a8f7da29f86b5ab8accb88be7cc99f6e0b4f1ddb7eddab5edd8aaeed7a3eed5a2ead09ce0c999d4c39ccfc2a2c7bfa1bcb99eb7b9a4a9b3a49eafa6a3b7b5",
        "a6bfbfb1cecfa9cfd294c3c973aeb9579aa8468c9c3e8494377d8c2e7281286a7821616f195360174b58194c591b4d5a1e4f5d2352612553632754632854642a56672d5a6b305f703565783a697d37677a37667a39687c3b6a7e3e6d803f6d8145748a46748b4574894373884272864170854171874070853f6d823d6a7e3a677a3865783763763763753865773b687b3e70833d778d65a5bdd2eef6b0dde67cc7d662b7c84ea7bb4797ab498fa14f8e9e5590a05b94a2669ba677a7ae75a3a86491944a74773d666a345c6135595e3c5d61486568577070697d7a828f889ea598b7b9a5d0cdb4e2dec5f0edd6fbf9e5fffff1fffffefffffffffefffffbf8fef8f3f6f3edecece2d9e0cfc2d3c4a8c6ba88b3ab71a5a25c9492467f80367073296469205a611a535b164f57104b530b48510b4852084953044a55024d5901525e00586400616c006c79017d8c00a1ad2be7efe1ffffeafefd84fdfe2ffcfc00f5ed01e0d802dcd600e1d600ddcf3ae1dbb1f6f8b9eef391dce075cacc4dafb2",
        "3493982a8185287b7f2f7d7f3a807e448380558c856994897e9e8d98ab94b3b99dcbc7a6e1d5adf7e5bbfff6dbfffdf4fdfcf9fdfbf5fdf9f0fdf9f1fcf8e9faefcfecdcb4dbcca8c4bb97abab8999a0828391796982705174683e6760325e5b2857561c4d4e1547491042450b3d41083a4005373d04343a033137012d34012b3201282f01262c01252c00262c00252c00252d002730002831002730002932002c3400293000272e002a3100303800353c00394100434a00494f034e540751560e51541758582869653e7b7153887a6a978683a78f9fb79bbbc7a6d4d6afece6bcf9f1cdfffadeffffe7ffffeffdfefafafaf9f4f5f1eaedd7d7d9b5bfc1a4a3a9918b988574887c5c77714b6a6a3c60622f585c2853582654593163684a7c805e91937fb0b274acb164a1a95c9aa54f909c4487963e86963887963084942985972f8a9b347f912e6d7f2b65762a5e6e2a5a6b2b59692b58682d5a6a2f5c6e33607336647638687a3c6c7f3e6e813c6c803d6e823f6f833f6e83406f84417084",
        "55889f50839a4f81974e80964d7e944c7e934c7d9349798e4574894270853f6c7f3d697b3a67793966783966783a697b3b6d8041768b4e8ea68dcddfffffffffffffebfdfec5f1f79ce0ea74ccda5ab6c74ca4b7519cac5d9aa7649aa55d919c4f838c40727738686c325e632e585c2b5358285053264d4f274d4f2b5152315656385e5c44676252726b67847981988b9bb0a0b3c7b7d1e0d3e7f2e8e3f0e7deeee9e3f1efe6f0edeaf2e9eef1e6ecefe4e5ede3d6ebe4c0e7e0ade0d998d8d285ccc972bebc5daeaf4ea2a43e94982e858b217b8119747a146f76106b730c676f08666e066a71046f7803798406909a00bdc561f4f7eeffffccfdfe58fcfe13faf800e8e004d4cc03cfc906cfc600d1c502d6c968e6e2bdf7fbd2f8fbc2eff198dde37bc9d06db8bc56a3a5418b8d357b7c397b7845807b4f837d5e8b82719588859c89a0ab91c6c5a6e5dfbff6efd8fff9effffffffffffffffff9ffffe0fff2bfebd39cc7b68aaba78592997f798c78607e7049726a3a6a652f6360245c5b",
        "1c5556154e4f0f484b094246053c4203393e01353b013339013137022e35022e34012c33012c33012d34022e3502313802323a01343b02373e023b43033f4604454d034a51055157085d640e6b7114767d1c878c2ea2a43aaeac43b7b255c1b860c6ba6dcebe85dbc6a1e1c9b6dfc4bbdec3c1dabdc1d4b6bccfb3b5c9b0aac2aa9eb9a691af9d8aa8948da78f96ab909cb08d889f7b7791765c7c6c476b603960592f595629545327525124515124515226555727585b2b5e6130666b377177407f8554959b50959e49919c43929f3b99a738a1b13baebd47bec961c9d48dd5df9bd9e138889a2b6778295f6f275a692857662957672c59692e5b6c315f703563743866793c6d8043738947788d497a904a7c92497c93487c92497d934d8197789db1749baf6b95ab608da355859b4e7f964b7d9349798f48758a467387426f83406c7f3e6a7d3d687a3a687a3a687a3b6c7e3f71854e8297599eb59cdae9fdfffffffefdfffffffffffff8ffffdcf6f9afe4ec86d3db65c0c849acb54199a0",
        "3d858c38757c306870285c6323555c215056204d53214c51244f532a53562e5758335c5b3b635f446a6450746a6285787294837d9f8c97b7a4b4d3bfa2ccba83b9ab7ab5a969a9a05a9e99519693498c8c468687438081427d80437c7f447d80447d82467e83477f844880854480863e7d84327a812c7b8129798023767f1c747e14717a0e737c0a788307808b068c9808a1aa05cbd395fafce9fefea3fcfe33fcfd10f7f304e5de03d1ca02c8c105c8bf02c6ba00c0b53ad3cd98ecefc9f6feedfcffe3f8fbb6e7f094d3dd7fbfc86eaeb760a1a64c8f943f81843d7c7c437d7b4e817b618b827a988b94a28db4b08de1d0a5f5e5c3e7dabbdfd5b6ded4b1d9cca7cbc3a2bbb89b909b856e897b6282754e756c3d696431625f275c5b1f5656195153124d500d484c084348054045033f44023d43013c43013e45013f4601404702444a02494f024b5203505603575c035d6104626704696d0674750a7e800e8689158d8f26989b3aa6aa4cb3b758c6c961e0e08ef9f986faf95de8e45bdad6",
        "4fc8c641b2b138a1a02e9595228989197c7d15717313686a1464661a6667236767296863336b62407265527f6e658e7a6c937f5d86755580704a7669406c6336625e2d5b582755552150511d4d4f1a4b4f1a4e521e565b2661662e6c71357c803a888e3d999f3caab03fb8c044c5cf5fd5de8ae7edb9f4f8ddfcfdfdfffff9ffff60b9c92b75882e6a7b2a6171295c6b2a5a692b5a6a2e5c6d3160713563743766783a697c3f6f8243738845768c487a914e8197588a9f6393a86e9aae729caf5987a0618ca56b95ac749bb0779db0769caf6c96aa5e8aa0537f954a778c426d823e697d3d687a3d687a3c67783b66783a67793b6b7d44768b53899e6caec4c0ebf6fffffffafbfdfcfdfefffdfeffffffffffffffffffe8ffffb9f5f684e1e153c5c437a7a6308e912f7b7f2a6d7325636821565b1f4d531d484e1d474d1e494d214e512755562e5b5c366361416e6a4d7a7257817968928885aea283aea267968f5b918b528d8848888440858239807e2f7a792471721d6a6d176468115d63",
        "0b585e07525a024b53004951004952004952014952024852014751014852024a54024d5702525d03596402637003717f067f8c0397a314d1d7b2feffdbfdfe79fdfe08fbf805ece404d3cb02c1bb02c0b904bab305b3ad00b7ad11c5bb61dcdcb8f1f9e6fafdf9fcfccfeef5ade1ecabdce69ed4de8ccad481c0ca7bb7bc71aaad6ba0a26e9d9c739c97799a8f8da290b8baa0cec5a6b3b193a5a78da3a7939da49296a190949f8ea8aa91748b7e3364642e6060255b5d1b5558155156114e530d4a5009474d06444b044149034048023f46013d44013c44023d45013d45013c44023e46023f47023e4702404901414901434b02474e024a51014e5502555c025a62026167026a7001757b008389009b9f00b7b700e0de00d7d600aead009e9e00949300868600787a007171006c6c0068670664630d63621562601d64632466652865632c6461316560396a6443736b44746c396a653265612b5f5d285b5a275756265756255b59235d5c236463236968216f6f237a7a20898820999728a9a8",
        "35b8ba54d0d180e5e5aff5f6d3fdfeeffffffffffffffffffffdfdfaffff6ecedc2b849a3270822b66772a606f2b5d6c2c5c6c2e5d6d3160713563743764763866793e6c7f46788c5384995f8fa46798ab6c9aae6c97ab6490a75a889f518198648fa7618da55d8aa15a879e59869d5d889f628ba0638da3648ea4618ca2588499517d904a7488426d7f3c67783964753965763a6879407083487d915c92a877bcd2d1f3fafffffffdfdfdfefefefcfefefbfdfdf8fdfdf2fdfef3feffecffffc7ffff95f7f569e2dc45c3be31a2a22182831b6f701d6b6b216c6a2363622358592152541f50522053542457582c5e5e35686640716e4d7c7764938b66958c4e807b4578753e7371376e6e326b6b2d686a2765681f60651b5e63175c6212596010565e0e545c0c50580b4e56094d55084d55074d55064d55044d55034c55034c56024f5902515c025560025c6703646f036f7b07828f00a3ad39e3e7d1ffffcefdfe33fdfc00f4ee05dad103c4bc03b2ae03b2ad04b2ac05b1a900b2a900bcb0",
        "44d3cea3e9f0c5f1f8f7fefdf1feffc9f3feb4e8f5a0dae796d1df97cfdc97cddb98cddb9dcdd9a5cdd5a9cbcfafc8c8b7c9c3b3c2b698b0a68ea89f89a39b829c9380998e81988b94a08eb7ae91838b773760602b5c5e225759174f54114a4f0c464c094349063f46043d44023a4101373e01363d01353d01343c01343c01333c01333c01343c01353d01363e01373f013941013b4301404701444b014a5100505701575e005e6501676d01727903808603909505adb006a5a9058a9005808404787b04717304696c046264045c60045a5c0757590c56580f55571355571656581956581d5757225a59295f5b2e655f48786b4f7a6a4e7b68507e694b7f6b3b7c6b2d7b6c257a6e207b72198079148e8712a19b1db5ad39cec560e3dd81f1ef9ffafabaffffcdffffd8ffffebfefef8fefefcfdfef9fcfdffffff92e2ed3498ad33798b2b697b2961722a5d6d2b5c6b2d5c6b2f5e6d3362723a6a7c417285497c8f548599598a9e5b8ca15d8ca15a899e57859c55849c56859c58879e5a8aa0",
        "6b96ad6b96ad6994aa6591a7628ea45e8aa05a869c568298537e94517c91527d91557f93537d9250798d4a7488446e81406a7d3e697a3e6c7d4374864f8497649cb185c6dae0f8fcfffffefdfefefefefef9fefefcfefef5fdfed9fcfdc3fcfcbffcfdb7fdfda8fffe8bfffb67f9f249e2da37bfb72d9f9924847f1e736d20706b297068316f66356c6434656130625f316664316868346a6a477b78497d79396e6d3268692f66682b6365275e61235b5f1e575d195359155157114e550d4b530b4a50094850084850084750074750054851044850044951034951034952024a54024c57024f5902515c025560035c6603636e03717c07899300afb76df0f3deffffa5fdfd08fcfb03ebe304d3c802bdb603a8a203a9a202ada503aaa106aba300b2a81ec0b87cdadeaeebf4e1f7f9f4fdfec1edf9ade3f1a0d7e48bc8d67fbece7fbccc84bccd8abecf95c4d2a2cad7aed1ddb9d8e2bcd9e2c0dae0bdd5dab3cccfa8c2c1aec1bd9caca6758a80a5a58c919580466a68265b5f1f5458154e54",
        "0f4a500a464e07434b054048033d45023a4202394001373f01363d01353d01353d01353d01353d01363d01363e013840013a41013c44013f4601424901464c014b5101505601555b015a61016268016d7201787e03899003898f027a80017175026a6e026468025e6202585b025357025154054e53094e520b4d510d4c50104b50114b4f134f521854551b56552a6c626291758ca57b96aa7e87ab8873ab925ba89751ad9f4abaac39cbbc32dbcb3febdb4ff7ea64fbf06dfff575fff984fefa92fdfca0fcfdb8fdfde4fdfefafdfefffefefbfdfdffffffafeff639a8bb357f912a6c7e276272285d6d2a5d6c2f617033637638687b3f6f8144738648788b4c7b8e4e7c90507e9252809656849a5a899e5d8ba1608ea3618fa5618fa66190a6729db4729cb36f99b06c97ae6a95ac6893a96590a5628da35e899e598498547e924f788c4a7285487183466f82446e81446e81436e81436e81447285497b8d578b9f6aa1b790cfe1edfcfefffefefdfdfef9fefeedfefef1fefef6fefed8fdfd",
        "a0fafb80f5f369ece856e3e049ded944e1d83ee7d838e3d434d4c834bfb533a89f2b8f87237b7221736825706230756441857155907d5180752d68682f6869265c5f21575b1f555b1c53591a5057174d54144b52124a511048500d47500b464e0a454d09444d08434c07434c06434c04434c03444d03444e03454f034751024852024b55024d57024f5a02525c025660035b66036470037480058a9407bac49ffafddffefe69fdfe00faf405e0d403c9bf03b3ab02a09c039b97029d9603a19a06a49d00aba309b2aa65cdcea1e5eec1eef4f1fcfdd1f0f9b0e2f0a7dae993ccdb87c0d085bccc87bbcb89bbcc8dbdcd97c3d09fc8d49fc9d6a3cddbaad2e1b6dae9c6e3f0d5eaf4f0f5f7b2bfbd75908d95a193969d8b4e706d22575e1c5359134d530d484f08444c054149043e46033b4302394002373e02353d02343d01343c01343c01343c01353c01353d01373e013940023c43013d45013f4701434a01474e014b52014f5601545a025960015f6601676e02727a027379026b7102646a",
        "025d6302575d025258024e54014b5101484d03464c04454b0544490741470941460b43470c464a0f4f5112605c296d5e3c8471bee1d6a8e4d37de2d261e5d147e2cb2fdfc61bddc311d8c113d4c014d5c216dbcb1ce1d421e8dc35ede34cf4ed6ffbf7bdfdfcf1fefeedfefef2fefefcfdfdfffffec7f6fa3ab3c73585992d72842a65762a61712c60713162733565763866783a67793c697b416d7f4773854c7a8c517f935785995d8aa0618ea46492a86694aa6895ab6996ad6996ad6997ad7fa8bf7ea6bd7ba3ba77a1b8749eb4709ab06c95ab6790a7618ba05d869b5a8398557e92527a8e4e778a4b7385467081436c7d416b7c416b7d426e804373854c7e915a8fa46cabc29fddedf9fffffefdfdfefcfdedfdfddbfcfedafcfdebfcfedffcfd99f4f560e3e54bd8d736cecb23c3bd19bdb611b8af09b6ac0abaaf16c2b628c6b93cc5b851bdb25aaea650978f438c7a6e8d706c947d327b74235e5f1e55591a5055184f54164d53134a5111474f0f454d0d444c0c424b0a414a0a414a",
        "0a404909404908404a07404a05414a04414b03414b02424c02444d03464f034751024952024b55024d57024f5a02515c025560035b67036570057580008b9725cfd6c8ffffd0fcfe29fefc01f1e707d4c803bdb403a9a202989402938f01938f029a95049a9403a29c00a19a43b5b38fdae3a9e2ebe8f8fae2f6fcaedeeea2d6e699cddd8bc1d285bacc86b9ca8bbdcc93c1d098c4d399c6d49fcad9a6cfdeabd2e2b2d7e7b7dbebc7e5f4f2fcffd1d9d984a0a2829d97889b8c587a76245a60195157114b510a444c074149053d46033b4303384003363e02353d02333c02343d02333c02343c01343c01353d01373e013940003b42013d44013f4701424a01474d014b51024e5501525801555d025a61015f6601666f02666d026066025c6202555b015056014c5201484f01454c02444a034248034047044046063f45073f45073f440844490658560d645e0b635484cdc7a1fcee12d5b30bcbaa00c3a300ba9e00b49d00b5a001b7a401bbab04c4b40acdbf17d5c928ded430e9e367f5f2",
        "c9fdfce9fdfed4fdfddefefefdfdfefffefde4fcfe54c8da3891a6357b8e2f6e7f2e66762e62723061723362733765763b68793f6b7d436f814874874d7a8d537f925885985d8a9e628fa46793a96b98ae709bb2739fb677a4bb79a5bc79a5bb8ab1c886aec583abc27fa8bf7ba3bb779fb6739bb16f97ad6a92a7658da261899e5d8599588194547d8f51798b4c7587487284456f81436e7f426e7f426f804676885083956197ab73b7cda9e1f1fcfffffdfcfdfbfefeddfcfdcbf7fdc3f3fdc6f1fdcff3fc9eebf15ad5d945c9ca39c1c01eb3ae09a7a204a29d03a09b009f98009f9600a89c0ebbaa2bd5c157e5d4cbf2eb6b9a864d7f6b3b887c226b68184e53154c5113494f11474e0f454c0e434a0d41490c41490c40490a3f48093f48093f48093f4809404907404a06404a05404a04414b03424c03444e034651034953034b54024b56024c56034d58024e5902515c035560035b6702647105737f00959f53e6eae6ffffa3fcfe05fdf906e7d902c9bd02b4ab029d9701928e018985",
        "028884018c88028e8905958f00938b27a39f83ced499d7e3d1edf1eefafeb6dfed9ed1e3a0cedf96c6d88fc0d28ebece90bece92c0d094c1d19ac6d6a2cbdcaad1e2b4d8e8c2e1f0cbe9f7d0edfaf1fdffeaeef099b4b7749b997c9d945f8480295d63175057114a510a424b073e46043b4303384003363f02353d02343d02343c02343c02353d01363d01373e01383f013a41003c43003e4501414801444b01484f014c52024f5601535a01575e015961015d6602636c026169035c6302585f02545a025056014c5101484e01454c024248023f46023d44033d43033d44043d44053e43044b4c035553034f4a21a2978cfcf313c7a907bd9f08af9905a69405a29203a09102a09203a59803aca104b3a811c0b725cec533ded779f3f1cdfbfdc5f8fdb6f9fdc7fcfdf7fefefefcfdf5ffff71dae83d9eb3398295327384316b7c3267773466763666773968793e6b7d436f804672844a7689507c8f5581945b869a618ca06692a76a97ac6f9bb0749fb579a2b97ca7be7fabc283aec586b0c7",
        "95bbd192b8ce8fb6cb8ab1c786adc382a9bf7da6bb7aa1b7759cb16f96ab6990a5648ba05e869a5a8296557e9151788b4b7486477183446f80446e7f436e7f4674854c7c8e53879a6197ad6cb3ccc0eaf5fffffffafdfef5fdfec7f2fdb8e9f9abe4f5a1e1f4b2e3f3aee5ee6bd1d633b9bb2eb0b020a5a40d999702928f028d8b048f8c04948f029d9400ae9e00c4ac46ecd9c2efe9338776327469247e75145e5f11484e0f454c0e434a0d41490c40480c3f470c3f470b3f480a3f48093f47083e47093d47073d47073e48063f49053f4904404b04424c05444e044651044953044b55044b56034a55034b55034b56024d5803515c035661025b6702647104768200abb392f6f8fafefe5dfdfe00f9f107d9ca02bdb102a69e01918d028884027d79027b7902837f028681068a86008a850e928d69bdc18acad7b4dde5f0fbfdc8e8f2a1d1e2a2cfdf9ecbdb9ac7d897c3d496c3d396c3d398c3d59cc6d8a5cddfb1d6e7bcdeeec9e6f6ddf4fde1f6fcf4fefffafbfcb5cbcf79a5a8709c98",
        "5b87862d6369154e5510484f0b4048083c4406394104373f03353e02343c02343c01353c01353d01363e01383f01383f003b41013d4401404601434901474e014b5202505702545c025a61015f6601636b01666e01687101656c015f66025a6001555b025156024d5201494f01464c014349023f46013c43013b41023c42013c4202464a014a4c0244450168623ef2e41eb7a700a08d049d8d02938603918504938702928701948b029b9205a69d11b5ad18c1b939d6ce9cf1efbef3f994ecf899eef9acf4fce0fcfefafdfdffffff8de0ec39a5ba3e8a9d35798b336f8032697a3466773667783a6a7a3e6c7d426f814673854b77894f7c8e5581945b869a628da16994a86f9baf75a0b57ba4ba7fa8be83acc388b2c88db7cd92bbd295bfd4a9cadfa3c5da9cc0d595bacf91b5cb8eb3c889aec484aabf7ea4b9789eb37197ad6990a5648ba060879b5a8294547c8e4f778a4c7587487282436c7c3e68783e6a7a416f8046778954889c689eb37abed4d4f1f8f5fffff0fefee0f7fdafe4f7",
        "a3daee9cd6e996d4e69bd1e3abd9e780ced834acb1219ca0259b9d14929206888802838303848304878504918c07aa9f00cab472f7e9a2dad218736620736a0d746d0c55580e41490c40470b3e470a3c460a3c450a3c450a3c45093c45093c45093d46093d46083e47083e48073f4906404a07414c06444e064550064752064954054b56054c56044b55034b55034b56024c57034f5a03525d025762025d68036975027e8916c0c7ceffffdefdfd1cfefd03efe206c8b803b0a6029892018984017e79027572037472037976027a76057e7a01857f0088814cacae8ac8d49bcfd9e8f6f8dcf1f8a8d3e3a4cfdfa7d0dfa3ccdb9fc8d89dc6d69dc6d79fc7d9a4cbddadd1e3badbedc4e3f4d7effbebfbfff2fcfcfbfefeffffffd1e1e67babb25b9293558a8c2d676e144c541149510d444b0a4048073e46053e46033e4601404701424901444a00454c01474e004a50004e5300525700565c005b60005f6500646a016a7002707603787c047e8204828704888c05888d048287047b80047479",
        "046e7303686d036166035b6102585c035358024f54024a5001484d01474c02474b01474b01474a00464614cabd1bc4b800897e048d8304887f04867d03867d038980028c8401908a079d9508aaa10cb7ae51d7d39eedf198e4ed7edeeb8ce2ef95e8f6bbf4fcedfdfefeffffb7eff53fadc239889c2f75872d69792e637331657637687a3c6c7e3e6c7e426f814673854b788a507c8e5581945b869a628ca16993a8709aaf77a0b57ea6bb84acc28ab3c890b8ce94bdd29bc3d89fc6dca2c9ddb6d4e7b3d1e4aecde0a7c7dba1c2d69cbdd195b8cc8fb2c788acc180a5ba799fb47198ac6c92a6688fa2648c9d5d8597557c8e4a71824268783e64753e66763f6979416c7d4571824b7d8f578b9f689fb584c4d9def8fce0fcfee6fcfecaeef9a3daee98cee18ec7da89c3d782bed293c5d88dc9d747abb31d8e94218a90198a8d0b8284057b7c027b7b037f7e038a8607a89c00cbb79cfaf167b9b203645e0a6b670763630c4d530c3d460a3d460a3b450a3b440b3b450a3b450a3b45093b45",
        "093d46093e470a3f490a404a0a424c09434d09454f0a48530a4a55094c57074e5a054f5a054f5a064f5a054e5a044e59044e59044e5a03505b02545e035762025e69046d7800879144dbddf1ffff9efcfd00fdf608ddcf05b8ad02a199018c8701807b02767202706f036d6c026d6c01706d03726f04807a00868032a19e83c3cc8ec6d1d4eaeef1fafeb8dbe8a9d2e1afd4e2acd0dfa5ccdba2c8d9a4c9dba8cddfaed1e3b7d9eac5e3f3d2ecfae7f9fdf5fdfdfdfdfefcfdfdffffffe5eef37faeb84c8e944a8c912f6e7616535b12535b0e575e0a575c08575c065a5e035d60035f6202616502646703666903696c046e7107747708797d077e82078488068b8f039397019ea100a8a900b3b200bdbc00c6c600c0c000b5b600aaab009fa0009596008a8b007d80007376006b6d006567005f6200595d005457005054004c5000444800323806837c15d0c402847e03857e027f79027d77027d77027f7902837d038b86099893039d9518b2ab73dcdd92e1ea71cfdc72d0de80d4e287dceb",
        "9de9f6dcfcfee5fffed2f7fa4bb4c838899c32798a2e6c7d2d63732c5e6d2c5c6c305f6f3a68794370824976894d7a8d527d915782965d899c648fa36b96aa749db17ba3b882a9be89afc48eb5ca94bbcf98bfd39ec4d9a5cbdfabd0e3b0d3e6bddaecbad7e9b6d3e6b2cfe2accadea7c6d9a0bfd399b9ce92b5c88baec285a8bc80a3b77b9fb37297aa638a9b547a8b4a7080466c7d466b7d446b7b4269784068773f6978416c7c4573844b7d8f598ca067a1b88fcadeddf8fed0f2fddef7feb7e2f19ccfe48cc1d57eb6cb7db4c877b1c57ab0c488bccd63aebb24848c17787f1a7e84117c8009787b037778027c7c038784039e960dbcb07bf0e9168b85025152065d5d08585b0b49500b3c450a3c460b3b440b3b440a3b450b3c460b3d470b3e480c404a0c424d0c444f0d47510c49530c4b560c4d590b515d0a546009576208586406576307556108546008535e07525d06515c04505b03525c03545e02586302626c05717b00979f7cf1f2e5ffff44fdf900ecdc07c4b602a89f01938c",
        "02837d027872026d6b026967026565026866016a68026d6a067c7700867e1f97907dbec491c4cfc3dee3f8fdffcde5efb4d7e3b8d7e4b2d3e0accedda9ccdcabcedfb1d2e4b9d9eac3e0f1cfeaf8e0f5fdf5fdfdfefefefefefefcfcfdfffffff5f9fc9ac1cb458b943b82892c70771451590c545b076669056c6e057274047b7b038383048c8a059693079f9c0aa9a411b1ad1fbbb62dc3c03cccc94dd5d061dbd873e1e086e6e693e8e99eebebaaf0efacf2f2a2efef98eaeb8be5e67ddfe070d9d960d1d255c7c84abdbd40b6b633b0ae20a9a611a29e0c9b9607948f06908c058d8806847f10b9b0068c89017875027976027874027875027b7702807b04898503928e00969031b6b47fd9df77cbd864bfce6dc5d474c7d781d1e287dcecc6f4fbd4fcfedcfefe5fc1d335899e33798a2e6e7e2d66752d617030606f3261703361703361703663733f6a7c4c7789598497618ca06590a46a94a8729baf7aa3b781a9bd89b0c491b6cb99bdd2a3c6d9accde1b3d3e6b9d9ebbfddefc4e1f2",
        "cce4f6c7e1f3c2dcefbcd7eab5d2e5b0cde1aac7dba2c1d59ebdd19bbbce91b2c681a4b76d92a45d8396557b8e53798c52788a4e74854a6f80466c7c446a794169773f6776406978416d7d4473844b7d8f5a8da063a0b69ccfe0d4f2ffc3e9fbd2effaa1d1e495c7db82b6ca76abc072a9bd6fa6ba6ba1b679abbe77b0c23c8b9819737c1b767f15757c0c7277047274027879058080008c8a17aaa747d9d2025e5d044d520753570851560b464e0c3c460b3c450c3c460d3d470d3f490d414b0e434d0e45500e47530e4a560e4e580e515c0d545f0c58630b5c670a5f6a08646f07687306657006606b075d68085a6509576307546007535e06535d05545e035661025c6504676f03767f13b4bba0fefda6fdfd0ff5e403d4c104b2a7029a92018981027974026e6a026664026261026160036564026866026a68087872068279178b8477b7b7a2c7ccb7d4d8f9fcfce5f1f5c1dbe5bad7e3b7d5e1b2d1dfb2d1e0b4d3e2b9d7e9c2dff0cde8f8daf0fcf1fbfdfefefefefdfdfefdfefcfcfd",
        "effcfef0fbffb0cfd94286902d787f2b7177144f570b4a51095d6104686b036d6f027474027c7b02868402928f02a19c01afa800bcb507c8c21ed6cf32e5dd48f3ea66fdf686ffffa5ffffc7ffffeefffffffffffcffffdeffffbaffff98ffff7afefd5af8f43ef1ea1fe8e012dfd60ed4ca09c6bf07bbb506b2ad05aba605a5a104a19d04a19d048f8d017c7b027b79027674027674027876037f7c058a86008b8508989351c4c679cdd85db6c35ab5c365bbca69bdcc7bc8da7dd1e3afe8f2caf7ffd8feff80d3e0328da3367a8b2f707f2e67772d63732f616f30606f32606f3663723964753c67773c67783f697a477082527d8f638da0769eb181a7bc86acc18ab0c593b8cc9dc0d4a7c8ddb1d0e4bbd8eac1ddf0c7e3f4cde7f8d2eafbdaeefcd5eaf9d0e6f6c9e0f1c1daecbbd6e9b8d4e7b5cfe2a6c2d48eadc07799ad6b90a3688ea1678da062879a5b8093577b8d5277884e73844a6f7e466c7b446a79416877406877406a79416d7d4574844c7d90588b9e5d9bb0a6d4e4c5e8fa",
        "bde2f5bde2ef92c4d88fbfd376abbf6ca2b6699fb36a9eb2679aae6e9fb37fb1c55398a72376821e737e1b727a0f6e74066f73037376057c7e007c7e19abaa1cb9b3044f52074f56084c520b4c540d434c0c3d470d3e490e3f4a0e414c0e444f0f47520f4b56104e5a11525e1056620f5b660f5f6a0f65700f6a750e6f7b0c7681097c8707788206707c066b7606667108616c085d68085a64095862075761055660035962035e67046a72007d863cced298ffff6cfbf500e9d505c2b302a49b028e87017e7802706c02696602636202605f025e5e026261026564036a660a756f117f7717827b75b2afb9d0d0c0d6d7f5f9faf4f8f9cedfe4c2d9e2bfd7e2b9d3e0b9d4e2bad7e6c0ddedcce6f5d9effce9f8fdfcfdfdfefdfdfefdfdfbfefeedfbfdd5f0fbe0f4ffc3dbe658939e27747c2b757c1759610b4b52085d61046e6f037575027e7d038b8903989503a5a004b2ac03beb815c9c32dd5cf42e3de59f0e96ff9f487fbfca4fbfcccfcfcf1fdfdfcfefef6fdfddffcfcb9fcfd94fafc",
        "74f9f854f1ee3be7e318ddd602d1c900c6be01b9b303aca803a19f039897039190028b8a02878701818102807f027b7b027978027a7904807f05868400858020a5a268cbd369bcca53aab859adbc5caebe60b2c273bfd178c7da93d8e6c4f1fbc9f6ffa4e3ed3395aa357a8b2f6f7f2e67772e63722f617030606f32616f3563713965743c67773f6a7b446e7f4973854d76884d778a4e798c5e879a799fb193b6c8a1c2d6a5c6dba9c9deb0d0e3bbd8eac4dff1cce5f6d4eafadbeffde2f4feeaf7fde2f3fddbedfbd7ebfad5e8f7cadfeeb2cbdc98b6c783a7ba7ca1b57ca1b47c9fb27598aa6d90a2678a9c6185965c7f90587a8b5376864e72814a6e7e466b7b436979426877406877406a79426e7e4574854b7c8f54889b5d99adabd5e8b5dbf0bbe0f1a7d1e285b7cd83b5ca6fa3b8689aaf6798ad6696ab6597ab6598ad77a8bd6aa3b6317d8a1d707c2376821a737c0e7076066f7303777900767b12b3b1159b9908474f094c540949510b49510c46500d4a530f4d560f50590f545e",
        "0f58620e5c660d616b0f67700d6b740b70790b767e0c7c840d838b0d8b930d91990c939b098f97088a93067f8a06767f056e7706687206646f07606b075c66075661065963035c65035f67046b7306868f4ee8e872ffff2ff2e400d6c205b1a502958d02857d027772026c69016664026160025e5d025d5d02615f046562076d691076701c807821887f76bdb3c3d3ccc8d6d2eff3f1fdfdfddfe6e7cbdae0c4d8e1bfd6e1bfd8e5c2dceac9e2f1d5ebf8e2f5fdf6fcfdfefefefefdfef7fefde8f9fdd8f0fbc4e4f5cae6f5d1e5f074a4af2670792a767c1b60670b494f09595e047374048180038c8903989404a4a006b2ae0cc1bc23cac735d6d24be5e162f1eb77faf68ffcfdb1fdfedafdfdf4fdfefefdfdf7fdfde2fdfdc5fdfea3fdfd80fafa61f4f146e8e52ddcd917d1cc09c5c003b9b403adab04a5a3039d9b02969502918f038888028281027f7f027d7d027e7e048483018281038a883cbab968c6d054aab94ea5b455a8b857a6b75daabc6bb5c772bcce7dc7d8b9e9f5b7ebfc",
        "b6ecf744a0b3327c8e3070802e67772e62722f607031606f33606f3562713964743d6877416c7c4570804973844e7789527b8e5882955e889b618a9d638b9f6e94a784a6b9a2bfd1bcd6e7c7e1f2cae4f5cfe7f8d7ebfae1f2fdeaf8fef2fcfef7fdfef5feffedf8fed6e7f1b6cfdda0bdce97b6ca99b7cb98b8cb92b2c587a8bb7fa1b3799aab7495a66e8f9f6889996283945d7e8f5879895376844e71804a6e7e466b7b436978426878426979426b7a426d7c43708149798b4e849769a1b6b2d9ecacd2e8b4daed8ebdd27caec47daec36c9db36494a96292a86292a76495a96496ab72a0b67cabbf4487971c6d7a2574812677831f778114777f0a797e01757a12a9aa11737909454f0b4c560b4c550c515a0f5761115d6613636b126970116e7610757c0f7c820f858a108d9211979c14a2a518adaf1fbbbb2bc9c833d3d237dbda2fd7d427d2d01cc7c512b9b80caeaf0aa5a6099c9e08939609898e0c888c0b6c73085d65075e6606656c006c7418999f36f9f64efaf30ddecd03c5b5",
        "03a397028c8403807b02716e026866036463036160025f5e025f5e0363600366630a716b187d7427877c37a5976dac9dc9cabedbded1f2f2eeffffffecebe9d4dcddcbdbe2c9dbe5c8dde8cbe0edd1e6f4dcf0fbeef9fefefdfdfdfefef2fdfee1f5fcd3edfbc9e5f5b6d9ebb0d4e7cbe2ef8fb5c12d737e2471791f666d0b4e54095a5e067778048c8904959205a29f0ab2ae20c1be33cdca43d9d759e7e46df2ee81faf79ffdfdb9fdfdcffdfdebfdfdfdfdfef3fdfed9fdfebcfdfda1fcfd85fafa6bf5f253e9e73edddc2dd1d01dc6c40fbbb907b2af03a8a603a19e039b9a039494028c8c028887018384028484028887008483129e9c51cbce5fbcc846a1af4ca3b251a2b351a1b259a5b767b0c16eb6c86bb8caa3dae8b4e5f6b9ecfc59adbd2f798c3272842f69792f64732f616f32606f3360703662723a64733c6776406b7a456f7e4973834e7888537c8d5781935d8698648b9e6b92a57299ac789db2779db2799fb38aacbfa5c2d2c8deebe3f2fdeefafff2fdfff6fdfefbfdfe",
        "f4f8fadae8efbcd4e1aecbdaaecbddb2ccdfafc9dca7c2d59ebbce96b4c78eadc087a7b880a0b07a9aaa7595a5708f9f6a8a996484935f7f8e597a885376844e71804a6f7d476d7c456a794267763f66753f6877416c7b4471824a798b4c829679acc1afd4e8a0c8dea4cce07dacc179a8be76a6bc6999ad6392a76391a56291a56594a96495aa6a9aaf7eabc15795a724727f2774822e79882d7c8a297f8b1f7b85127a8017979c115c6411555e125b64115b6412606813656d116a730b717707787e057f8501888c029496059fa10aa9ab14b7b824c7c734d5d545e3e45ef1f175f9fa60f5f543eceb32e0de27d4d31cc8c818babb17acaf159ea215a0a3149fa00e87890c707409606806606805687000697214b9bb21fdf538e8df00caba03b5a702998f02847e027976026c6a036766036563026261026261036461036763046e670f7a702083773195895bbdaa7d998ad5d3c6f0e8d2f8f1e6fffffff6f4f0e2e3e2d4dfe5d0dfe8d0e1ebd2e5f1d9ebf7e6f4fdfafdfefbfdfdecfafd",
        "def2fdcee9f9c1dff0b7d8eaa8cee19ec7dcbbd8e8a7c7d43d7e892371782772790f575d07575c06747607949106a4a009adaa1fbeba3acfcd50dddb65eae776f4f28bfbfaa6fdfcb6fdfdc2fdfdddfdfdfafdfee6fdfdc3fdfdabfdfd94fcfd7ef8f96af1f058e8e747dede36d3d329c8c81ebdbd14b3b309acab02a6a4039f9e039897019192028e8f038f91008e8e00908e28b8b859ced551aebc44a0af4ca2b14d9eae509dae57a1b362aabc68adc068b0c388c8d7acdef1b9e8f97bc5d42b798d316d7f2d66772f647330647232617033606f3662713a65743d6876416a79456d7c4972814f7686547c8c5981925e8698648b9d6a8fa26f94a7759aad7ca0b486aabe8fb2c693b6cb90b3c993b6cba7c4d5c9dbe4edf4f5ffffffffffffc5dbeac1daecc7ddefc8ddeec1d7e8b8d0e0b1cadcabc5d8a5c0d39eb9cb97b2c490acbd8aa6b684a0b07e9aa97a95a473909e6b899866849461808f5a7b895375834e707e4a6d7b476a78446876426876436978436b7a436d7d4570814b788a",
        "4f849886b4c8a3c8de9bc3d897c0d372a2b773a2b772a0b56997ad628fa4618ea36190a56493a86596ab6597ac7aa8be6ea4b8337d8d2873832f79892e7c8b30808f30818f2e88953497a33598a2359ea736a3ab38a7ae39adb33cb4b844bdbf4fc4c559c9ca62cecf68d6d66ddbda6ee0e075e7e681efee88f6f593fcfbb2fefec9fefeacfdfe85fafb69f4f454eaea3cd8da27c3c71db1b717a7ad129ba1178a8f16878b0e86890b797f0a656d095f6806646c06717708d1cc30ece320d6cb00b7a903a89c02938a02807a027671036d6a026966036764036664046864046b6604706806776c168175268a7b57c0ac84c3ad879484d3cfbcfaecd1fdf4e1fffffffdf9f6eee9e4dde1e3d7e1e8d8e5eddce9f4e1eff9f1f9fef7fdfde8f7fedbeffccbe5f5bcdaecb2d4e6a7ccdea0c6d892bdd1a4c9dbb4d1de5b939e22707926747b126065065b5f0677780b9b980fb0ab17b9b533cdca54dfdd6dedea80f7f694fdfda4fdfdb1fdfebcfefecefefeecfdfdd3fdfeb4fdfda0fdfe89fafd",
        "79f4f868eeee58e6e648dcde39d2d22dc9c921bfbf1ab7b711b1b105abaa03a6a6029f9e019b9a039a9a0094940aa09e3bcbcc54c7d14ba7b549a3b24ba2b14d9dad4e9aab559eaf61a5b864a6ba64a9bd77b8c9a6d7e9aadaee95d4e43384983371823069782e62712e5f6d2f5f6d315e6d3561703b66753f6978436b7a476e7e4c7282517686557c8b5b8192618798668c9e6c91a37195a8769aad7ca0b383a7ba8cafc292b5c899bacea5c4d8b0cde0b2cfe4aecce0aecbddc4d9e6e2ecf3d5e8f8d4e6f6cce0f0c5daecc1d6e8bcd2e3b6cddeb0c9daaac3d4a5bdce9eb7c898b1c192abbb8ea7b589a1af839caa7e97a577929f728d9b6a86935e7c895776835474815273804e707d4a6c7a486c79476c79466c7a456c7c456e7d4872824d7a8b55889b91bacf9ac0d59ac0d587b1c76f9db2739eb3709cb16795aa5f8da2618fa36290a56594a96897ac6798ae76a5bc7badc33f8597297484317b8b2e7d8c30809034849438899a3a90a03c97a63d9dac3fa3b042aab646b4bf4ebec9",
        "5acad369d5dd78e1e78aeef29df7fab1fdffcaffffe5fffff9fefffffefefffefefffefefcfefef7fefeedfefeddfcfdc8f6f9b8eef2ade5ebafe3ea85c8d11f8b9716838b1b878c1483880f797e0d686f0b626a07626a07868b08d2cb3de2da09bfb401ab9e02a09502938902817a037671036f6a046e6a046d68046e6802726a03766c067a6e0e8274228f7f3baa9487e3cb84a690929881dbceb8fff5dafef9e5fdfffffffdfaf5eee6e6e6e3dee5e9dce7eedfecf5e9f4fcf3fbfee3f2fdd5eaf8c6e1f1bad8eab0d1e3a6c9db9cc2d596bdd08ab6ca8fb9ccb5d2e078a9b51f6f77257a7e196e72065f620677790f9e9b1cc0bb28ccc846dbd867edeb84f9f98ffdfc95fdfd9efdfdaafdfdbafdfdd3fdfdbefcfda5fcfc8ffbfc7af8fb6af1f55deaec50e2e444d9dc36d2d32acbcb1cc3c211bebc0bb8b708b4b203b0ae02acaa01a6a5009f9d1dbbb84ed6db53beca4aaab84ba8b74ca3b34c9eaf4f9bad559daf5ea2b562a3b765a6ba68abbf99cddfa3d2e6a6d9ea4793a5327183",
        "336b7b3065732f606e2f5e6c315e6c335e6c36606d3a6371406977496f7f507584557989577c8c5c8090648797688c9d6d90a27296a7789bad7ea0b384a6b98bacbf93b4c799b9cda0bfd2a8c5d9b0cde0bbd4e8c8def0d0e4f5cde3f3c8dfefd3e5f5cee2f2cbdff0c8dcedc4d8eac0d5e6bbd0e1b7cdddb1c7d7acc2d1a6bccba1b7c59cb2c099aebb96abb690a5b0879da97f96a17b919b758d97718b956e899369858f627f895b7a8557768253737f50717e4d707d4b707d4a707e4a72814d76864f7d8d6190a398bed391b8ce95bcd17ca6bb709bb06f9aaf6e99af6895a9628fa46390a56492a66794aa6a99ae699aaf72a2b77fafc54f90a32c7787337d8d347f903583933887973b8b9b3d90a03f95a5419baa44a0af48a8b64fb1bf58bbc861c6d26bd0dc78dee78bebf39af5fab0fbfdcafdfde7fdfdfafdfdfdfdfefdfdfdfdfdfefffefefdfefef0fefedcfeffcefbffc9f8ffbef2ffc6f5ffb0e0eb54abb61d86901e7f861b7d8314777e116c740d656e08606903989b11cac4",
        "24d2c800b0a403a99d029d91039189038179027a7404757003746e02756e03776f037c7105817411897a22958329a08b63d1bda0d8c08c9c83b6ae8edccab0fef3dbfffae6fdfefdfffffefbf4eceeebe6e2e8ebdfe8efe5eff8eef7fddfeef8cde4f2c1dcebb7d5e5aecee0a3c6d998bdd190b7cc8bb4c887b1c47dabbfa7c8d997bdc9317b83247a7f1f7578076162077b7c18b0ad33d3cd47dfda69f1ed8dfbf99efefca6fefeafffffbcffffccffffddffffcdffffb7ffffa4ffff93ffff83fafa73f4f366f0ef5aeceb4ce6e43ee1de31dcd826dad61bd1cd0ec4c005bcb800b8b503b6b23ccfd15ad8e050bcc94eb2c050aebd50a7b750a2b3509daf559eb15ea1b560a0b566a4b864a5b88bc2d59fcee2a9d7eb65acbd337486356d7d32677533647233627035627038626f3b64713f6774426876446a77486d7b507483597d8c6184926889986d8d9c7191a07797a67c9cab81a0b186a5b78baabc91b0c298b7ca9fbccfa7c2d5adcadcb5cfe3bdd5e9c4dceecce2f2d5e8f7dcedfb",
        "cfe2f2cfe2f2cee1f1caddeec7daebc3d7e7c1d4e4bed0e0bbccdbb6c8d6b1c3d0aebfcbacbcc7a7b7c29eafb995a6af90a1a990a1a88ea0a7889ba281979e7d939a788e967189916b858e66808a5f7c865a79835676815275815074814e74824e7585527b8b5480916e9cb097bdd28fb5cb92b8ce729eb46f99ae6e98ac6e9aae6a97ac6491a56592a66694a86997ac6c9bb06e9eb371a2b783b1c7619bb0317b8d357f903882933885953b88993d8c9d4090a14496a7489dad4da4b353acbc5ab4c462becd6cc9d777d5e186dfec9beef8b1f9fec7fdfde0fdfdf9fdfefefefdfdfdfdfefdfefefefefdfdfdf8fdfeeafdfed8fbfdc6f5fcb4edfba4e6f7b1e9f8c6edf98ac6d13388961e7882207b8518767e156c740f60680c656d04a6a51bcbc50fc4b900ac9f03a49903998e04918802847c037e77037b74047c74047e7404817608887a1390811f98872aa5903cb8a5b0f5e4a2b9a49ca38baba98bd1c1a2faedd3fffbe2fdfcf7fffffffdf7eef5eee6e8ebede4ebf2e7f1f9ddebf5",
        "c8dcebbcd6e5b2cfdfa7c7d99fc1d495b9cd8db3c787afc382acbf7ea9bc71a0b59abcceafccd845879021767c257c8012636810656d14777e158188168c931b999d23a3a729a8ad2eb1b735bdc23dc7cb42ced143c9cb45c3c647bfc349babf48b7bc42b4b93fb0b53daeb33cacb239a9ad37b0b232afb045c8c947e9e700d1cc1bd5cf5be3e460d5e050bfcb53bac754b2c154acbc54a6b854a1b35aa1b460a3b661a2b666a4b964a4b979b6ca9ecde1a6d1e682bfd1377c8e3a7181356a783667743766733a66733c66733f6874436a76476d794b707d5073805577825778845a7a8661808c6b8a967794a17f9ba8839eab85a1af89a5b48eabba92afc097b4c69ebbcda5c0d3acc6d9b1ccdeb8d1e5bed7eac6dcefcee3f4d3e6f7d5e7f6c5dbedc6dbecc9dceccbddedcbdcecc9dae9c5d6e6c2d3e2c0d0debfcedcbfcbd7bbc7d1b3bfc8abb8bfaab4baaeb6bab1b8bbaeb6b8a6afb29da8ab96a3a7909ea287989d7f9298788d9470888f69828b627e875c7b85597984567782527582",
        "527684537888567e8d55829479a5b895bad08eb5cb87b0c66e9aae709aae6f99ad709bb16c99ae6694a86794aa6896ac6b9aaf6f9db371a1b772a3b883afc66ea4ba3780933781933c85973c86983f8a9b428da04692a44b99ab52a2b358aabb60b3c466bacb6dc2d377ccdd81d6e68fdff0a1ecf9b8f7fdd1fdfdebfdfdfefdfdfdfdfdfefdfdfefdfdfdfdfef4fdfdebfdfde1fdfdd4fafdc4f4fdb8ecfaace4f3a3def0b3e4f5aad8e65da1af2579871f78811e737c186b73135e660f797e0eaeaa1fcac505b2a702a99e04a297059a9106928a04888004857d05857b05867b06897e0b90811396871e9d8c2eab9732b69f8fe7d6d5eada8da28b92a28e9ca58ac5b898f2e5cafff9ddfdf9eefefffffffaf3f7f0e6ececece5ebf1dae7efc6d9e5b7d0deadc9d9a2c2d399bbcd91b5c889afc283abbe7da6ba78a2b679a2b66e9cb182abbfb3cfdc6299a3267e852e8c9018696e0f57610e606b08656e01687000707600767d007c8400838c008c94009199008b9300858c007f88007982",
        "00747d006e78006a7400687100656d00636a00676b00767969dedf1ff4ef44ede879eff362dae458c9d659c3d058b9c858b2c257abbc57a7b85da5b863a4b963a3b766a5b969a7bb70aec297cade9ecbe09bcee146899c3c73843b6e7e3a6c7a3b6a773e6a76416a76436b76476d784b707a50737d5576815b7a84607e8867838c6d8690728b94768e9778909a8097a289a1ad92aab697afbc99b2c09ab5c59ebacaa5bfd1abc4d5afc9dcb5cfe1bcd4e7c3d9ecc7ddefcae0f1cbe1f2cde2f3d1e3f3cee1f1cadcecc5d9e9c6d8e7c9d9e8cbdae9ccd9e7c9d7e3c2d0dbbbc7d1b9c3cbbcc4c9c1c5c9c4c6c8c4c5c5c3c3c1c2c1bebcbdb9b3b5b4acb0afa3aaaa99a3a4919da089989c809297758b926d858e67818b617e885c7a85587885567885557886557a89587f8f5a879984aec28fb4c98eb3c981abc06f9aaf729cb1719bb1739db36f9bb16a96ac6a97ad6c99af6f9db2719fb574a3b873a4b981aec578aac141879b3c839743889b438a9c468ea04992a54d97aa549eb25ba7b9",
        "61afc269b7ca71bed27bc9dc86d3e593dceea1e4f5afedfbbff6fdd3fcfdf4fdfdfffdfdfdfdfdfafdfdf3fdfde8fcfddcfcfdd2f8fdc9f4fdc2effcbdecfbb8e7f8b2e1f3a2d9eca4d9edb0ddee86bbcb3a87941c707a2170791d6e7615646c1086891aafac21c4be06aba10baaa108a197079b9208968c089087098f850b8f830e9286119889159c8c1fa7942db39d3abda559d0bbe3fef5aec6b27c9c887b998a92a38eb3af92e5d8c0fff5d7fef8e5fefffffefbf7f7eee3eaeae9dce4e9c6d6e1b5ccd8a8c3d29ebdce96b7c88eb1c385abbe7ea6b97aa1b6769db2739cb0739cb16997ad709eb4b6cfdd85b3bc2a83892c8a8b1e767a13616c10606a0c5f6909616a08656f076872076b75076f7706717a076e78066c7606697407677107656e06636c07636c08646d076a7209747a00747847c4c872ffff6df8f88ef5fa67e4ed66d8e365cdda5fc2d15fbacb5db2c45dacbe61abbe64a9bc67a6bb69a6bb6ca8bc6daabe93c6da9ac8dda5d2e55e9daf3d75894073833f6f7d406e7b",
        "436e7b456e7a496f7b4d727c53757f5878825f7b846680896d858d748b927c909685969b8e9da094a3a694a4a892a2a78fa1a990a5af9bb0baa6bac6a9bfcdaac1d1adc5d5b1c9dab6cedfbbd2e4bed6e8c0d7e9c2d9ebc8deeecfe4f4d7e8f8cde1f1d0e1f1d2e3f2d0e1f0cdddeccadbe9c7d7e5c7d5e1c6d1dcc2cdd5c5ccd2cccfd2d1d1d2d2d0d0d4d0cdd6d0cad6cfc7d6cec6d3cbc2ccc6bec3c1bab9b9b3aeb0ada5aaa99aa3a48e9b9e839499798d9570889069838c647f8a607c885b7b88587a88567a89587d8c598192628fa28bb3c88db1c790b6cb7ca6bc719bb2749eb4739db275a0b5739db36f9ab06e9ab06f9cb2729fb573a1b776a4bb75a5bb7facc37dadc44c8ca14085994a8ca04c8fa34e93a75196ab559cb05ba4b962acc069b3c770bace78c1d682cade8ed4e89bddf1aae7f8b8effcc6f7fde4fdfdfefefefdfefeedfdfee4fdfde2fdfed4f9fdc7f1fdbdebfcb5e7f7afe3f3acdff1a9dbeea8d8eca4d4e89bcee2a1d1e69cc9dd629eae2675801e6e781e6973",
        "186670138a8c2cbdb91eb9b316a9a116a79f0ea1970c9e930c9b900d978d12988c159a8d179f901aa49423b09c2fbaa33ec2ac42cdb4aff0e6e8f2ea79a9946a968b769a8c88a190a2a68dd1c8b1fdf2d7fff8dffdfefcfefcf9f5ede4e2e2e2cad5dcb4c7d2a6bfcc9bb8c892b2c28aacbe81a6b97ba2b5769db1739baf7098ac6c97aa6c97ab6b98ad6999afaecad89ec3cc32828a2d878c25808613606b115a640e5b660c5c670b5d69095e6908606a08626d09606c095f6a095e690b5d670a5b65095b65095b6508626a076c7403757b1caaaeb7fcfe9dfcfd94f9fd75eef773e5ef6fd9e66acddc66c3d465bbcd65b5c867b1c569aec36aabc16daac071abc16faabf87bdd19bc9dea5d1e578b3c6407c8f45778842728143707e45707d49717e4e737e537680597a83607e8768828a70878d788d9180929689989a919fa09da6a5a7adabaab0aea8afafa7b0b2a7b1b4a5b1b7a1b0b89fb1bba4b7c3afc3d0b8ccdab9cedeb9cfe0bcd2e3c0d7e8c5dbedcbe0f1cfe4f4d0e4f4d3e7f6",
        "ecf6ffe1effcd3e4f3cfe0efd0e0edcfdde9c9d6e2c7d3dfcbd4ddd4d9dfdbdce0dddcdce0dad8e4dbd6e8ddd4eaded4ecded3ecded1e9dbcee2d6cad9d0c5cec8bec3c0b8b8b8b3abafac9ea5a6929da087979b7c8f967389926c858f67828d617f8b5c7c8a597c8a597d8b5b80905b83946c98ac92b8cd90b4c991b7cd78a3b977a0b678a1b678a2b779a3b876a0b6739eb4739fb574a0b676a2b977a4bb78a6bc78a7bd7dabc281afc55793a9488a9f5292a75494aa5598ad589db25ea3b964aabf69b1c571b8cc79bed382c6db8bcee394d6eb9edef2a9e5f7baeefcd2fafdf5fefefafefee2fdfed3fbfed0f7fdcef4fec1ecfcb6e6f7b0e2f2a9ddeea3d7ea9ed2e79ccde399cadf97c7dc8fc2d78bbfd59ac8dd86b6c84187941e6b751f646f1c6e7722979836c2be1faca822aaa41ea7a019a69c17a49a14a09518a1951da5981ea79921ae9e2bbba635c1ab40c9b34dd7bd70e5d1f2ffffa5d2c1619e8f66978d6d978b7d9d8f93a18cc0bca5f8edd6fff6dafcfaf3fffefeefe8e0",
        "d1d4d4b6c7cfa4bbc799b4c38faebd85a7b97ea3b5779eb0739aad6f97aa6d95a86a93a76893a76b96aa6e9baf6497ad9ebfd1b9d2da488e972a838b29818718646f1359651159640f57630d58630c58640c59650d58640d58630d57630e57620e57620e59630d5c6609676e076d75008a90a0edf0dbffffa9fcfc95fafc83eef87be4f074d9e772cfe06dc5d76dbfd26fbace6eb5c970b2c771b0c574b0c674afc483bace9ecde1a2cee290c4d848879b487b8d4676864673824872804b73805176815778825d7c866581896d878e768c928092968a989a949fa09ea6a4a9aca9b6b5b0c1bdb6c5c1b9c4c0bac1bfbabebfbcbbbebfb8bec2b2bdc3acbac2a9bbc6acc1ceb4cad9bfd5e5c7dcecc9deeec8ddeec8deefcfe5f5e2f3fff1faff8499a7c3ccd6ebf1f8edf6ffdae8f2cfdce8d1dbe5d5dde6d8dde3dadce0dfdee1eae5e4f1eae4f5ebe2f9ebe0fcecdefdeedefdeedefcecdbf8e6d7efdfd1e3d6cad7cdc3cac5bcbbbbb4adb0ada0a8a795a0a288969c7c8f95738a926c8690",
        "66828d617f8b5e7e8b5b7e8c5b7f8e5d83945e87997aa4b997bcd294b8ce93b8cd7ba4bb7da5bc7da6bb7da6bb7ca5bb79a3b979a2b97aa4ba7aa4bb7aa5bd7ba7be7ba8bf7ba9bf7eacc387b3cb659db35392a65b99ae5d9eb460a1b763a4bb68a9bf6cafc572b6cb77bcd17dc2d783c8dd8acfe591d7ec9cdef2ace6fabcf1fcd6fafce6fcfdcffafcc4f4fcb9ecfbb9e9f9b9e7f7b0e1f2aadcefa4d6ea9ed0e59bcce297c7de93c3da8dbed48bbbd187b8ce81b4c98bbbd095c0d5639baa2a717c206a741e717835a7a73bc0bd25ada826aca724aba323aaa121aba020aa9e25aba027afa22cb8a835c2af3dc8b347d0bb58dcc559e6cfc3faf5e7f7f36fb4a05d9a905d948c64938970988c849c8aaaae99eae2cffff4d6fbf6e7fffffde5e1dabbc4c9a8bbc698b2bf8caab982a4b57c9fb1759aac7097a96c93a66992a56891a56791a56892a76a96ab6f9cb1689cb396bcd0cadee7609ba62b7f882e838a1d687215586313576211566111566111566210556110546010545f11545f",
        "12566112596410636d0f6c7500747c55cacfdeffffabfcfcb2fdfd9ff9fd8bedf984e3f17fdbeb7acfe176c8db76c3d776bdd275b9ce76b6cb78b4c978b3c97eb7cca1cfe3a3d0e4a3d2e65a98ac4a7f914b7a8b4977874a75834d7583527783587a855f7d8867828a71888f7c909587979a929d9ea1a6a5aeafacb8b6afc4bdb3d0c6bbdccfc2e0d3c6ded2c6dacfc4d5cec6d0ccc7cccac8c8caccc5ccd1c5d0d8c0d0dbbed1debed1dfbdd2e1c3daead7eaf9e8f5ffe2ebf3b6c2cb7089952651642b5567516f7f90a1add0d5ddeef2f8eef3f9e3e7ecdfe1e4e5e4e4ebe6e5f0e8e4f7ebe4fdf0e7fff7ebfefaedfefbedfefcedfefaebfef4e2fdeddcf6e3d4e9d9ccdbcfc4cbc3bbbbb9b3acafad9ea6a7919ca184959b7a8e96738a936c879166828e61808d5d7f8c5c7f8e5c8191608696608a9d83adc299bcd298bcd190b7cc7fa7be82aac082a9bf82aabf80a9bf81a8bf80a8bf80a9bf7ea9be7eaabf7eabc17fabc27eacc181aec48ab5cd71a5bb659fb565a0b569a5ba6cabc0",
        "71b0c479b7c97fbfd186c6d88ecdde98d3e59edaeaa5e0eeb4e8f6c3f0fcccf6fed6fcfee6fefedafcffcdf4ffc0eefeb8e8fab7e5f7b3e1f3a2d6eaa1d2e79bcbe197c7dd94c3d990bed58bbad086b6cd83b3ca83b2c87daec479adc388b8ce7faec143828d1f697127818547bdbe37b7b42bafaa2bafa928aca52aafa72cb2a82db1a731b7ab35bfb13dc7b746cebc50d6c35cdfca5fe9d48df5e8ffffff9fd7cb58a19556978f548f88598d86649188749385909d8ad8d3c2fbeacff2e9d6fffcecdbdad3abb9c09cb2bc8aa7b581a1b1799bad7296a86d93a56990a2668ea2668ea2648ea2658fa46792a86a97ac74a2b776a8bf90bdd3cee2ed7eadb62b7e882f7f87216873175863165763155661155661155561145360155460155560155762155e691469720e6b75189fa8b9fdfea5fafca8fcfdacfdfda1f8fc92edfb8de5f487daeb84d2e581cce07ec6db7ec2d77dbdd37ebbd07eb8ce79b5cc9bcee2a5d3e6aedbed75aec24d8599507f914c7a8b4d79884f7886537987597c88",
        "60808b68838e7189917c8f958b999c99a2a3a7aaa7b5b3adc4bdb3d0c6b9ddcebeead8c6f5e2cef8e6d2f6e4d2f2e0d1ebded2e6ddd4e1dbd7dcdad9d6d8daced4dac6d1dac6d4dfd1e0ebdfebf5dee7efbfc9d17c8f993a5d6a13404f0e3a49346272365a6a2a5161214c5d2f55675e7888a2adb8dedee3fcf8f7fff9f5faf1ebfaefe7fdf3e9fef9ecfefcf1fefef9fefefcfefefcfdfef9fdfdf1fef9e7feeedbf6e2d2e7d7cad6cbc2c7c1bab8b7b4a8adad9ba5a88f9da284969d7b9099748b966c869266839061818f5e808f5d81915e8394608699638fa490b7ce9cbfd59dc1d68fb7cd84adc388afc588afc589b0c587aec587adc486adc385aec383aec382aec482aec582aec483afc584b0c689b6cd7caec4427e902c6a793272823578893980903d8898428e9e4895a54e9cac55a5b55cafbf67becc75cdd97fdae593ebf2aaf4fa98e9f294dfe98ed7e48cd2df89ccda98d1e1aedbee96cbe197c7de92c2d990bed58cbad189b7cd86b4ca84b2c882b1c67faec47cacc175a8bc",
        "81b2c789b7c830757d236c7337979d4abfc034b3b033b2ae32b2ac32b2ac35b6ae37bab03abfb43dc4b747ccbd52d5c659dbcb63e3d170eddb80f8e8e1fefce4f8f664b9ac529c934c908a4c8a86508883598882688e827b9283bbbeb1ebddc9e3d8c2f9eedbd2d3cd98adb68aa6b17f9eac7798a86f93a46a90a1678d9f638b9e628a9e628b9f628ca0648fa46793a96d9ab07aa8bd88b7cd99c9dfd2e6f294bcc52d7b862e7a84286d791b5b671a59651a58641957631956631956631a5864195b6718636f1a69730d7c8675e9eca2f8fc8bf2f99df7fca3f9fca1f7fc97ecfa93e4f490dcee8dd5e889d0e488cbe087c6dc87c3d987c2d782bdd394cadfa8d7ebb0dcef8fc6d9548ea3558698517f90507c8c517b8a557c8a5a7f8b61828d698690728a937c909889979c97a1a3a8acaabab7b1cbc2b8d9ccbee8d7c6f5e0cdfcead5fff5dffff9e5fff7e5fef5e4fdf0e1f9eadef0e4dce7e0dae1dddbe2e2e3ebedefedeef3ced3d98d9ea745657216424f0c3b4816404e2148551f5460",
        "0e6269196b772b6575365c6b35566528505e224c5c3b5a69778692bfc2c9f6f1f0fffffdfffffdfdfff9fcfcfbfefdfcfefefefefdfefefdfefefdfefefefafefcf1fef3e4f5e7d7e5d8cad4cbc2c4bfb9b5b5b3a6acae99a4a88e9da384979f7b919a728b966b87946785926383925f83915e839360869760899d6f9cb29ec2d7a0c2d7a3c7dc91b9ce8bb2c88fb5cb8fb6cc8fb5cc8fb5cb8eb5ca8cb4c98bb2c989b2c887b0c785afc685afc686b1c783b0c791bbd199c1d4427e8e2a68782b6777276676256878256a7a266e7e25728226788928809227899c2a95a72fa2b439b7c741c4d337b3c335a6b8329db03095a7308fa12f8c9e90c8daa3d1e691c2d992c0d78dbad289b7ce85b3ca82b0c67faec37eacc27caac079a8be79a8bd71a4b885b5cb679eac276e762b778049b0b44abfbf37b2b03bb5b23ab7b23cb8b240beb642c3ba46c7bc50d0c45cdacd62e1d26de9d97bf2e392fbf1bbfbf8ffffff94ddd54ea69b4a9690448a8744868348828050837f5d888264867e9aaaa2",
        "dcd5c6cdc9bce2dacbc4c8c288a3ad819da97596a46d90a0678c9e63899c60889b5f879a5e889b5f899e608ca06490a56995ab729fb580aec49ac7dc93c5dcbedbec9cc1cd347c892f79852d737f1f5f6c1f5b691e5a681e5a671e5a671e5b681e616d1f697517687540bfc494f5fc78e1ef8ceaf593edf89ceffba1f1fc9ceaf999e4f598def195d9ec92d4e891d0e490cce190cadf8dc8dd97cde2aeddefafdbefa6d7e95e9db1598b9e558596538091547e8e567d8d5a7f8d60838f688792718c967b919987979c939da1a3a7a7b6b5b0c9c2b8dccec0eedac9fbe6d3fff3defefcecfdfef7fefefcfefef9fdfef2fdf9e9fcf2e3fff2e5fff8f0fff8f5e3e1e1a6afb45b767e214b580c3d4a14404c204552214f5a1861670d6d6f06636301242900343904515612697026707834637039586732546229505e2f5563556e7a949ca3d8d5d5fffcfbfffffffffffffdfdfdfefdfdfefdfdfdfdfdfefdfefefefbfefaf0fcf0e4f2e5d8e3d8cfd2cbc6c2c0beb2b6b8a2acb195a3a8889aa2",
        "7e949d748c976d8895688794658593628493608494618697648b9e6692a781abc0a6c8dda6c8dda8cadf92bad094b9cf96bcd196bcd197bdd298bdd296bcd194bad091b9cf8fb7cc8db5cb8bb4ca8cb4cb8eb6cd8bb5cba0c5d99dc4d53574862c6a7a2c6979276675256575266877266a7a266e7e27738427798a2880912a8a9b2d9aab31a2b33095a62e8e9f2d88992c83942e80912a7b8c388798a0cfe193c1d78cbad18ab7cd85b4ca80b0c77cabc379a8bf78a6bc76a4bb74a3b971a1b772a2b770a3b985b5ca47889529747e388e9658c0c345b6b83eb3b341b7b542bab645bfba4ac6be4ecbc258d4ca63ded36ae4d876eddf85f7eaa1fcf6b9fdfbf6fefecffaf856bbb2499f9842908c3e86843d7f7f417c7c467d7b51817e4d7b78769491c6c8bfb5bab3c5c5bbbac0bc7e9ba67393a16b8e9e658a9c6087995d85985c85985b85985c869a5d889c5f8ba06491a66a97ae76a3ba89b7cd92c0d683b8d0a1c8de9cc2d14183902974812d7380246371235f6d235e6c235e6c235f6d",
        "2366741f6573268f9b73e5ec73d3e379d9e885dfee8ee4f398e8f7a1ebfaa0e9f89fe3f5a0e2f39edef19bd9ec99d6e998d2e695d0e497d1e5b5e1f3b1ddf1b4e1f372aec25990a4598a9d5685965782925880905a81905f8392678894718d977c939c899ba196a2a5a3ababb6b6b2cac3bbddd0c4f0dfcefdedd9fff9e7fdfef4fefefdfefdfffefdfefefcfdfdfefffffffffffffcf8f0ebc0c0bf74858833595f15454f16424d204551204e58195e650f6e6f08716c025b5800373800222501272b012428002125002a2d0245480b62631d6d732e6b7439626e3d5d69385b66355c6549666b7f8987c2bdb7f3eae3fffffffffffffdfffffcfdfcfcfdfafdfdf1fef5e4f9e8dbeadcd3dad1cacbc7c2bdbebdb0b5b7a1acb195a4ab8c9ea68398a27b939e748f9b6d8b98688896648595618595628798638b9c6991a36c98ad92b9cfb1d0e4b0d0e4afcfe39cc0d6a0c3d8a1c4d9a3c5daa3c6daa0c4d99ec2d89ac1d598bfd395bed295bcd296bed399c0d69ec5da9bc4d9b7d8ec95bdce",
        "307081316f7e2c6878276474256474256575256777266a7b276f7f287485287d8d2a899a2c8fa12a8697298091287b8b2877882874862d7687256f7f5497a99dcadf81b2c882b1c87eaec47aaac178a7bf75a4bb73a2b872a0b7709fb56e9eb36e9fb36c9eb276a8bc74a8bb357c872f798347a4ab5bc2c742b3b547b7b849bcba4bc2be4ec7c255cec75fd8cf6be2d873e7dd81f1e591faf1acfdfaccfdfde4fcfdf7ffff7dded847a9a3449b973b8b89387f8038797a3a77783e76774478783c7073577f80afb8b2a4b0afaab4b1a6b2b271929f698c9c64899a5f86975c84965a83965a83965983975a84995b879b5f8ca16592a86c9ab17baac184b4ca84b4ca7baec78cbad0a3c7d84e8c9c28728030758328677627627128637228657428687723748359c8d270ccdc6dc6d876cee07dd4e589daec96e0f3a0e6f7a5e7f8a6e5f6a8e5f6a8e2f6a6dff3a4dcf0a2d9ed9dd5ebb8e4f5bae4f8bde7f98cc3d75c95aa5b8da158889a5683955783935a83945e84956387966a8b9975909c",
        "8097a18c9fa699a6aba6aeafb8b9b6ccc5bfded1c6efdecffcecd9fef8e6fdfdf3fcfcfafcfdfdfefffffffffffffdfbe8ddd5a9a8a15d73712955551a4f521c4d521f50571b6166117979077f7c016b65004844002d2d01222501252801272901232701252901292c02292d0125290024290134370853561771762a7b813c737a43667044646c496c71587977848f7fc5ba9ff3e2cffff8f2fffffffffffffdfbeafbeddff5e7dcece0d7dfd6cfd0ccc7c4c3c1b6babba7b1b49aa9af8fa1aa879ca68098a37a94a174919e6f8f9d6b8c9c698b9c688c9e688fa06b93a57099ac79a6bba8cbe0bbd9ebbedaecb7d6e8a8cbdfadcee1aecfe2b0d0e3adcee2a9cbdfa6c9dda3c7dca1c6dba1c6dba4cadea5cce0a4cae0a4cbe098c3daafd2e77fabbd2f6e7d316b7b2c6676286474266373266574266676266979276d7d287383297d8d2b8293297b8c287687287383287181286f7f2a6f802e7182286e7f71a9bc8ebad179a9c17baac176a6bd73a3ba71a0b66f9db36d9bb26c9ab16b9aaf",
        "6a9aaf6a9bb0679aaf79a9bd5b95a531788335848f57b6bd54bdc146b5b84fbebe52c5c255cac75cd1cd63d9d36fe3db7cebe28cf5eb9efcf7bcfdfdddfefee4fdfdfcfefeb7f9f64ebdb944a2a03a929135828433787b347477347175346f73396f72356a6f4270759aa8a699abae8da2a591a4a96b8e9c6388985f85965b82945881945781945882955883975985995b889d608da26795ac719fb77aaac07aa9c17cabc377a9c17daec59dc2d76098a92b72813376862e6d7c2c68772e6c7a2a6a7a43a3b268c4d465b7ca70c1d476c6db7ecde187d3e792d9ec9ee1f3a7e6f7ace7f8b0e8f9b2e7f9b2e5f8b0e3f6aadff3bae6f7c9eefdc6ecfea9daeb6aa6ba6498ab6090a35d8c9e5d8a9a5e899a638b9c678d9d6c8f9e72929f7c96a2869da692a4ab9eaaafabb2b4bcbcbacbc6c1d9cfc6e8dacef4e3d4fbeedcfffef0fffffffffffffef4e7e4d2b7a9a38b6a7f713e6e672e6463285f611d68670f7e79078f8403877b005f59003635002627012728012b2c012a2c002729002527",
        "00222700242801262901282b012b2e022d31022b3001272b002c2f04454815706f268c8c358b8e457b8051767a5f838379978ca9b296bcba9cc4bdaae3d9d3fff9f3fffcf1faebe0e4dbd2d8d2cccfcccac4c4c4b6bcbea8b4b99dadb494a7b08ca1ab839ba77d98a47895a37393a16f91a06e91a16d91a26c92a46f96a9739bae78a3b789b3c8bedbedc7e1f2cde6f6c1deefb8d8eabddbecbedcedbbdaebb6d5e8b4d4e7b3d4e8b3d5e8b0d3e7abcfe3a6cce1a3c9df9bc3d890bbd284b2c99ec3da6394a72c6776326a7a2c6676296474286474286575286777296b7b296f7f2975862c7b8b2a76862a7182296f80296d7e2a6d7d2b6c7c2d6e7d2e708036798a85b4cb81aec577a6bd75a4ba71a0b66e9db26b9ab06998af6797ad6696ac6696ac6597ac6597ac6699ad76a8bb478997347b873f919d60c2c74dbabc4fbbbe55c4c45acbc962d4d069dcd773e5de81eee593f8efa8fdf9cafdfdecfdfdf1fdfeeffdfde5ffff68ddd843a9a73b9999348789307a7e2f73782f6f742f6c72",
        "2f686f32686e30666d34656e869b9c8fa5a978959e809ca6648a995c82935a8192568092557f9256809357819557839759869b5d8ba06391a86997af72a0b874a3ba74a3bb76a6bc74a5bc72a4bc97bcd274a4b6337788377a8a3472822e6a7a3985955bb4c55eadc065b3c66db9ce74c0d57fc9de8bd1e696d8ec9fdef1aae5f6b3e9fabbedfbbfeefcc1eefcbbeafbc0ecfbd8f6fdd3f5ffc8eef97eb9ce6fa4b9689aae6494a66391a26390a0658e9f6890a06c92a27394a37998a5829ca78aa2ab96a8b0a3afb4b0b7babdbfbfc7c5c2d0cac3e2d7ccfdeddffffaeff8ede6d8d0c2cbc4a8c5bd998aa08455867a40746e2e77731a918b0ba89803a08f00796e004843012b2c012728002c2d002e2e012b2c01292a00272900252800242700212501232701242800262a01282b012a2d012c2f022f33023133012e31002f31013d3d09636322999544b1ac5ca9a76b9c9878a09977a4995f95885d887d78908dacb3b2e2dddbfaeee9e9e2dccccccbbbc0c2b5bdc1abb8bfa0b0b998abb5",
        "91a6b189a1ad839eab7e9ba97999a87697a67396a67295a77297a9749aac789fb27fa6ba86afc3a3c7dad6ecfad7edfce0f3fdd0e8f7cde6f7cee7f7cae4f4cae5f5cbe6f5c8e4f5c0dff1b7d9ecaed2e6a2c9de98bfd58eb7cc88b2c984afc582adc38eb7cf52889b306a7a336c7d2e67772c66762a66762b68772c6b7c2c6e7e2c72832d76862d74852c70812b6e7f2c6d7e2d6c7c2d6c7c2e6d7c337180307181518ca08db8cf75a5bc73a2b8709fb56c9bb16898af6697ac6594a96393a76192a76193a86194a86195a86a9eb168a1b13e849038839052aab163c7ca51bbbf58c3c55ccaca63d3d16cdcd878e6e184f0e898faf2affdfbd6fdfdf5fdfef9fdfdeafcfdfcfeff9cf5f144bab93e9d9f358c8f307e822d747a2c6f762b6a722b666e2a636c2d626a2c616b295e6869878c849da5698e9a6c919f5e8595567f91557f90547e91547e93557f945681955784985b889e608ca46492a96a98b06e9cb46f9eb5719fb673a2b873a2ba6ea0b88db6cd84b0c44283943a7c8d3c7c8d",
        "51a1b35da6b95fa9bd66afc46db4ca75bbd07dc3d888cbe196d6eaa4dff2b0e6f8bbebfbc6f2fdcef5fdd1f6fccef5fde6fcfee3fbfee1fcff9bd0e279b0c574a6ba6d9eb26a99ac6997a96a96a76c95a66f96a67398a8789aa9809eab87a2ae90a7b29baeb6a5b3baabb7bbb6bdbfcfcecaece3ddefe4e0c3c5c28399975782775089786ca08d73a99658a39449a79e24b8ae0abdb1019c8e00665c013d3b013030003131003433003132002d2e002b2c01292a01272900252700232600222401202400212501232701252901272a00282c012a2d012d2f022f3201333502383a02393a00373701413f0d67632b999453bfba6cc9c669b6b34a9792408f8a3286812573722f6c6f64888dafbabededadcdddbdcc0c8cca8b8c09fb1bb9bafbb95acb88ea6b489a3b284a1b0809faf7d9dad7c9cae7b9cae7a9eaf7ca1b381a6b886abbe8fb5c798bfd0c1ddeceaf8ffecfafef1fbfee3f4fee4f5fde4f5fde1f5fddaf1fdd0eafac3e1f3b3d4e8a2c7dc96bed391b9cf8ab4c985aec482acc1",
        "7da8bc74a3bb7dabc2487f91336d7e346d7d316a7a3069792f6a7a306d7e2f6f802f7182307586317485307283306f80306e7e306d7d316d7e326f7f3571813b78873d7e8f6fa4b885b1c86f9fb66e9cb46999b06797ad6595ab6392a86190a65f90a45f90a45f91a55f93a75e94a76ba3b55695a33c869141919c66bec463c4c95ac1c560c9cb65d2d16ddad879e4e286f0ea9cfaf4b5fefcdcfdfdfbfdfefcfdfdeefdfdebfdfed4fefd52d4d13ea4a53893963383882e787e2c71782b6b7329666f28626b275f69285f692d606b255a655579837796a25e86956189995a8394547e90547d90547d91547e9355809557829759869b5d8aa0618fa56592a96997af6a99b06d9bb26f9db4709eb672a1b96c9eb684afc692bace518d9f44899b589db05ea2b662a7bb68abc06eb1c775b8cd7dc0d588c8de93d1e5a1dbeeb1e5f7c4eefbd2f6fddefbfde2fcfdf0fdfef8fdfef6ffffc3e8f487bfd581b3c778aabe73a3b7719fb2719daf729cad739bac779cad7a9eae80a1b086a4b38da8b5",
        "93acb698aeb8a9b9c0c5cdd0dad9dac6caca85a0a33973760d63620e70681e7f752c8c8243a79d74cdc367dad131c7ba059385015a51013e3a013b3a013e3c013b3a013635013132002f2f002c2d002a2b002729012528002326002124001f22011f2301202401222601242701252900272b00292d012c2f022f32013235013538013a3b014141034847024c4900504a02635a1c90844dc0b847d2cd27c4c0229d9b1c777710686a046265075e642a6f7676989dbbc4c8d3d6dcbfcad2a0b5c192acba92abba8faaba8aa8b887a7b886a6b785a6b784a6b783a6b685a8bb8aadc090b3c599bccda5c7d7b2d3e4e3f3f9fbfefefdfefefcfefefcfffefcfffef3fcfee1f4fdcce7f7b8d8ebabcde2a3c7dc9cc1d693bad08ab3c984aec581abc07aa6bb719eb573a0b7729fb541788a387082386f81366e7f366f803570823472843474853376883576873573853571833571823572833773843976863d798b4380914e8c9e528ea07caac078a6bd6c9bb36998af6595ab6493aa6291a65f90a4",
        "5d8ea25c8ea25b8ea25b90a55c93a65e97aa64a2b34b919d418e994fa3ab71c9d060c3c861c8cb66d0d16ed9d879e3e185eee99bf9f4bcfefcdefdfefdfdfefafefeedfdfed2fdfde3ffff7fede93bb3b33b989c348a8e307c832e737c2b6c7529677028626c275f6a265e69285e6a2d606b265a66436e7a6c8e9c5c84945c8496588295527d90537d90537e91547f935581965883995a879d5e8ca2618ea56493a96796ad6a98b06d9ab26f9db4709eb572a1b86fa0b77eacc399c0d568a1b44c8fa35c9db265a5ba6aaabe70aec575b4cb7dbcd287c5da93cee2a1d8ebb0e2f4c1ecfad5f6fde7fdfdf5fefefdfdfdfefefee9f7fca2d4e791c3d687b7cc7fafc37aa9bd79a6b979a5b679a4b47ba2b37fa3b484a6b688a8b787a8b78dacb9a9bdc6cad1d7c8ced194abae477d81086063005a5b005f5d096b660d888017b6af2dd5cf53d7ce4bbfb10d917e00695901574b01524a004d47014440013d3c013838013435013131002e2f002b2c00292a012729002427012225002024001e22",
        "011f2301202401222500232601242801262a01282c012b2e012d30013134013536013939023e3e024644034e4c055b5604665f006f63007b6a0989790ca59c07c1ba06c2b909a39d097e7c07696a006264005e62076166427b8391aab0c7cdd3c9d3dba9bfcc91b0bf8cadbd8fafc090afc08cadbf8badbe8caec08eb0c391b4c799bacca4c3d4b0cedec3dceadeeff7fffefefefdfdfffdfdfdfefeedf8fddaeef8c4e0f0b2d3e6a6cadd9dc1d593b9ce8ab1c681abc07ba4ba76a0b6719cb16a96ab6591a7628fa46391a758899e4077893e77883d77893b76883a778939798a3a7c8d397d8d397c8c3a7a8b39798a3a798a3c7b8d3f7f904483944986994e8a9d5d97aa5c96a85a94a77cacc1709eb46b99af6795ab6392a8608fa45d8da25c8ca15a8ca0598ca1598ea15990a35992a55f9caf5d9faf48939e4697a260b5be6dc9d05fc4c967ced06fd8d879e1e085ede998f9f4b9fdfcdffdfefbfefef2fdfee2fdfdcafdfdc5fdfdb3fafa4bcccd3d9ea33891963282892f777f2b6e78",
        "29677228636e27606c275e6a275e6a285d6a2b5f6b265b67386775638898598395568193557f92517c8f537d91547e9255809557829858859c5a899e5e8ba1618fa56593a96895ad6a98b06e9bb2719eb573a0b776a4bc73a5bd7aabc29bc2d67aaec25798ad65a2b76eaac073aec478b3ca7fbad087c1d791c9de9ed3e7addef0bde7f8cdf1fce2fafdfcfdfdfefdfdfdfeffcae9f8a7d5e69bc7da90bdd188b6c983b1c482aec182adbf83adbe85acbc84abba87adbb98b6c4b6c8d2c8d1d7acc0c465989c1c757600646400636100676305737004979004c3b805d1c80ebcb10e9e8b008f78008870007b68036d60025e5401524c014a45014340013d3c013738013434013131002d2e002a2b002729002527012325002124002023001e21011e22011f2301202501212501232701252900272b012a2d012d30013033013336013839023d3d024443024d4a03575303645e05746b047e7202776901665b025d5602736d03a19c03c3bd02bdb603979106727201656700646800666b1a7378",
        "68999db0c2c9cad3dbb9cad79bbbcb90b4c493b5c696b7c996b7c996b8ca99bbcda0c0d2a8c8d9b3d1e1c6deebdeeef7edf8fdfbfdfefcfdfdf6fcfee9f7fdd5ecf8c4dfeeb4d2e4a6c8da98bcd08cb3c782aabf7aa4b976a0b5719bb16a95ab6490a6628ea35e8ba059889c58889c5386994d83954d84964b849649849648869847899a4588994685974784974783964683954885974d899b528ea15a94a75f98ab70a9bc70a9bc5997a972a6ba7eaabf6d9bb06897ac6392a85f8fa45c8ca15b8ca0598b9f588b9f578ca0578ea05891a45894a65fa1b3559daa4898a24ca2ac6dc5cd66c7cd65cacf70d5d878dfe081eae993f6f2aefcfbd6fdfdf2fdfee5fdfdd1fdfdc1fdfdabfafbbdfdfe73e3e43eaaaf3d949c35868e317a832d717b2b6a752a657129626f29606d295e6b295d6a295d6a2c5f6c295c6a336473578192578193527e90557f92537d91537e9255809456829758849a5a869c5d89a05f8da26390a66693a96996ad6c99b06f9bb3739fb775a3bb78a7be7aaac17aabc1",
        "98bfd48fbbcf66a2b76ba6bb77b0c67cb4ca83bad08bc2d795c9e0a2d3e7afddefbee7f7cbeffce4fafdf3fefdfcfffedef3fdc0e5f4afd7e7a1cbdd96c2d591bbce8eb8cb8db7c98bb5c887b4c58eb7c6aac5d2cbd4ddc1d0d686b4b7368f90007a79007572007572067e7a06989203bbaf02ccc203b9ad038c80026b60006859007967038c77048c77027a6a02685d025a5201504a01494501423f013b3b013737013334013031002c2d00292a012728012527012325012123001e22001d21011d22011e22001f2300212501222701242800262a01292c012c2f012f32013335013738013b3c014242024b4902555203635d04706803776d037368036b6202625b025550014a4701525101797502aba403c6be03b7af049490057b7c007677007474007a7c3b94978cb7b9c8d3dacdd7e2b1c9d89cc0d19bbfd1a1c2d3a3c3d4a5c5d7aac9dbb3d1e2bdd8e8c4deedc9e4f2dcf0f9edf9fedff3fdd3eaf8c8e2f1bedaeab3d1e1a9c9dba0c2d596bace8eb4c889afc486acc180a8bc79a2b7",
        "749eb3739cb1709aaf6c96ac6a95ab6b96ac6997ac6a98ac6b9aaf6a9bb0699db26aa2b56ba5b86ca3b86ea3b970a5ba73a8bd78acc184b3c88cb9cd9bc3d5a8cedebedfedb8dceb97c4d795bed083afc374a1b66a98ae6593a86190a45e8da25a8b9f588b9e578a9e558b9e558d9f5690a35794a65a9aac5ea5b34e9ba6499da759b2bb71cbd268cad070d3d876dddf7ce7e78bf3f0a5fcfac7fefedffdfdd0fdfdbefdfeb0fbfda0f5f8a8f5f996eef14abec33e969f388993337d8730747f2d6d782c68742b65712b626f2a606d295f6c2a5e6c2c5e6d2e606e2e606e326372507c8f578295537f92548094537f925580945682965883985a859a5c899e5e8ca2618ea46491a76794aa6b97ae6e9ab2719eb575a3ba79a7bd7dabc181aec47faec498c0d59cc4d873abc073adc382b7ce8abcd392c3d99acae0a3d3e6aedaedb9e3f5cceffcdcf8fdeafdfedef5fcb9e0f2b2d9eaadd3e4a3cdde9cc7d997c2d490bdcf8fbdcea5c8d6c6d4dfd0d9dfa5cecf59b5b2129c9900908d008d89",
        "02928c07a39e04c3be03dbd203c8bc02948b02645f024f4902544c026359036f6302796a02867301867301776802665c025952014f4a01474402403f013b3a013637013233012f30012b2d00282a002628012427012225002023011e22001c20011c20011d21001e22001f2401212601242701262a01282c012b2e012f31013234013638013b3c014141024a4802555103615b046d6503746a02706602675f036059025955015551024e4b014442013f3f005758018b8902c1b907d5cc0abfbb06a19e00928f009390009693199b9c69b5b8b7d3d7dae1e8cedce7b3d0e0a8cadbacccdeb3d0e1b6d2e3b8d3e3bad5e6c1dcebc8e2f1d7ecf8d5ebf8c9e3f2c0dbebb7d4e5afcedfa5c5d89dc0d398bbcf94b8cb8fb4c889b0c484acc07ea6bb7aa3b8769fb4729cb16e9ab06e9aaf6d98ae6b98ad6b99ae6c9bb06c9bb16b9db26ca0b571a5ba74a5ba75a6bc79aac07faec387b4ca93bdd2a1c8dab0d4e6cbe7f4eff9fee9f7fec2e0f1aacdde90b9cd7eabc172a1b76b9aae6493a75f8fa3",
        "5a8ca056899d54889c53899d548c9f5490a15594a55597a85aa0b059a4b14c9da94ca5b069c2cb71cfd66ed0d673d9dd78e3e584eeee97f9f8b7fdfdc8fdfdb8fcfdaafafc9ef4f898eff392eaef9cecf264d0d43e9da63b8a9535808b3276832f6f7b2e6a772d67742c64712c62712c616f2d616f2e606f2f61703162723263723464754e7c8f578498537f935581955481945681965783985985995b879c5c899f5f8da2628fa56593a96996ad6d99b1719db475a2b97aa6bd7eaac283afc688b3ca86b3c998c0d6a9cfe289bbd083b7cc91c1d597c6dba0cde1a8d3e7b1daecbee4f4ceeefbd7f3fddaf5fcbce1f3b4daeaaed4e4a9d0e0a2ccdd9ccadba2cdddc0d7e5d6dfe6c1dadd7bcece2ecac200c6b900c2b300beb117c0b830d3ce1ae7e104e0da02b5af027b7502534d014b4601524d015952025d54026159036a5f03756702817002817002746602655c025851014e4a01464301403f013b3a013636013233012e2f012b2d01282a002528002326012125001f23001d21001c1f",
        "011b20011c21011d21001f2301212501232601252901272b012a2d012e30013133013637013b3b014141024948025350025e59036a64037069036d6402665f025e57025651024f4d024c4a024b4a014c4b014848014345024e5105797808b4b108dfde0be2df18cdca10bfb900beb700bdb602bcb742c5c29bd9d9d9e7ebe4e7f0cedfecb7d6e6b6d5e4bcd7e6c1dbeac7dfedcbe2f0cee5f4d5eaf6d0e6f3c8e0eebed8e8b6d3e5b1cfe1adcbdda9c8daa5c5d7a1c2d59dbfd29abdd097bace95b8cb94b7cb92b5c994b8ca90b6c98eb4c88db3c88cb3c88cb4c98cb5ca8db6cc8eb9cf91bcd196bed398c0d49bc2d6a2c7daabcde0b6d6e6c4dfeed3eaf6ecf8fdfffffffffffef0f8fdcce4f1b0d0e39dc1d691b7cd84aec379a5b96b9baf6294a85b90a4578ea1568ea0558fa25491a35493a55497a8559bab5ba6b454a3af4ea4af56b1bb73cfd66fd0d66fd6db74dfe37ee9eb8df4f4a5fcfcaffcfda2f9fb99f4f790ecf08de8ec88e1e78be0e878d8df46adb63c8d99388491357a87",
        "32727f2f6c7a2e69762e66752f64733063723063723063723163723263733465753767773868784a798c578398537f935581945682965683975884995a869c5c899e5d8ba1608ea46491a76895ab6d98b0719db475a2b87aa6bd80aac184b0c689b4ca8eb8ce8ebad19bc5dab4d7e9a0cadd93c3d7a0cce0a7d1e4b0d8eabbdff0c7e8f7ccebfbd5f1fcc4e4f4b9dceeb5d9eaaed5e6add5e6c1dce9d9e2ecd3e1e69ddddb4bddd604e2de00efe500f3e610efe34cede477f4ef69f3ef2ad6cf06a19802706b02595401565201575302555102534f02554f025a52025f5702685e027266027c6e017c6e01716502635b025751014d4a014544013f3e003a39013536013132012e2f012b2c00272a012427012225012024011e22001d20001b1f011a1f001b20001c21011e2301202401222601242801262a00292d012d2f013133013537013b3b01414102484802524f025c59026761036d67026b6402635d025b56025450024e4c014b49024948014a47014b4901504e025453025555025757",
        "0371700aa5a320dad76af3f37df1ee3ce9e600e6e100e3da00dbd31ed7d370ddd8cae9eaf1eff4e6eaf4d0e3f0c6e1efc9e2f0cce4f1cfe5f2d1e7f4d1e7f4c9e1f0c2dcebbcd8e9b7d4e5b2d0e1adccdea7c8dba1c4d89fc2d79cc1d599bed396bcd092b9ce8eb6cc8db5ca88b1c682acc27faac07ba7be78a6bd78a6bc78a7be77a9bf76a8be75a7bd75a6bd75a7bd76aac07aaec482b4c98cbad29cc6dcb3d8ece2f3fceef9fec3e2f1a0c9de8bb8ce80aec478a6bc6ea0b46699ad5f93a85a8fa4578da1538c9f538da0528fa15190a25292a45295a65299a956a1b05aa9b753a6b252abb664c0c974d3da6cd3d872dce179e4e784edef96f8f99cf9fa90f2f48dedee86e6e980dfe57dd9e079d5de7ad4de57bec63e96a23b8694387e8b35768332707d316c7a3169783268773267773366763366753566763666763767783969793c6b7b3c6b7c4a778a5683975580945582965783985884995a869c5b899e5d8a9f5f8da26490a66894ab6c98af719db475a1b87aa6bd80abc185b0c7",
        "8ab5cb8fb9cf96bfd49cc4d9a5cce1bddcedb7d9e9a8d2e4b3d8e9bcdfefc8e7f5cdebf9d2edfbcce8f6bfe0f1bde0f0c9e2f0e0e8f3e8edf2c2eaeb73e4e11fe3dd00efea00fcf921ffff5bfffe93fefeadfffe84f6ee34d0c2009f91007d72016d6701686401625e015a5601545002514e02514d02544f015751025d5602665c026f6402786b01786b016e6401625a015651014c49014543013e3d003938013435013031012d2e012a2c002628002326002125001f23011d21001b1f001a1e01191f011a1f001c20011e22011f2401212501242701262901282c012c2f013033013537013a3c01404002474602504e025a5702645f036a6502676202605b035855025150024c4b024a49024948024847014948024b4b02504f025856026160026966036f6d007f7a07a7a34edcd9a1f7f6b0ffff78fefb22faf500f7f100f0e801e5dd4ce5e2a6eeeceaf5f5faf5faebf0f7dbecf5d7eaf4d6e9f5d4e8f5cee4f1c4ddecbdd8e8b5d3e3aecddfa7c8dba0c3d69abed395bbcf91b7cc8db5ca",
        "89b2c887b0c685afc582acc27ea9c079a5bb76a3b973a1b872a0b871a0b771a1b772a2b872a2b871a2b871a1b871a3b973a5bb77a9bf7eaec487b5cb95bfd5a5cce0bbddf0c2e3f4a3cee290bdd384b2c87aaabf71a1b66899ae6093a85b8fa5588da1558c9f528b9f508c9f4f8d9f4f8ea05090a25094a55199aa549eae59a7b659abb856adb857b3be6dcbd370d3da6fd7dd75dee37ce5e98af1f38ef2f485eaed7fe3e77cdde275d5dd71d0d96fcbd571cad467c4cd48a4af3e8a973b808f387987367381356f7d346c7b356a7a35697a35687836687837687938697a3a6a7b3b6b7c3d6c7e406e7f406e804a778b57839856829757839859859a59869c5c889e5e8aa0608da36491a76994ab6c99af719db376a1b97ca6bd82acc287b1c88db6cd93bcd19ac2d6a3caddacd1e3b2d5e7c8e3f2cfe9f5c3e2f0cbe7f4d2ecf9d6effbd6eef9d5ebf6e8eff8f2f2f8d7f2f394edea3fe9e600eee900faf600ffff4cffffa9fdfed8feffb8fffe64f6ed14d9c600b4a200988a02877e037c74",
        "016f69016460015c5901565301534f01514c01504c02524d025550025b5502625b026b62017369017469016a6201605a015451014b48014343013d3d003738013334012f30012c2e00282c002528002226012024011e22001d21001a1f00191d01181d011a1f001c20011d22011f2301212501232701252901282c012b2f012f32013437013a3b013f40024647024f4e01585603625e026762026460025d59035553024f4e024a4a014848024747014646014646024949024d4d025352025b5a02656302727004807c038c8800a19900bdb32edbd282f5f0b4feffa1fefe59fdfc0efefb00fbf900f6f33af2ee88f4f1d4faf9fdfcfcfdf9fbeef5fae5f3fbe2f1fad6e9f5cae0eebed9e8b5d2e3adcddfa6c7daa0c3d699bdd292b8cd8cb4c988b0c685adc382abc17fa8bf7da7be7aa6bc76a3ba75a2b875a1b874a2b874a3b975a3ba76a4ba76a5bb77a6bc79a8be7eabc184b0c68cb6cb96bed3a5caddb3d5e7cae6f3d3ecf7b4d8e89ec6da90bbcf84b0c575a6bb6b9eb46499ae5f96aa",
        "5c94a75892a55590a35290a25191a25191a25092a35096a6519baa539fae55a4b35aacba59adb958b1bd60bcc773d2d96dd4da72d9df77dfe582e9ed84e9ed7de1e577dae171d4dc6eced76ac8d268c4ce67c0cc68bfcb55aeb941909d3e83913b7c8b3a7685387281366f7f376d7d386b7c386a7b396a7b396a7b3b6b7c3c6c7d3d6d7f3f6e80406f824372844473854c798c57849958859a59869b5a879d5c899f5e8ca1618ea46592a86a95ac6e99b0719eb477a3ba7da7be83adc388b2c98eb7cd94bdd29cc3d8a7ccdfb2d4e6bbdaebc0deefd5ebf7e4f3fbe1f2fae7f5fceef7fcf8f8fbf1fafcc0f7f773f3f328f3f200f7f604fdfb34fffe7dfefebafdfebffdfd87fefa33faee00ecd900d1ba00b3a205a09403908601807801736b026862015f5b01595501545101514d014f4b014e4b01504c02544f015954026059026860027067017068016861015d5801524f014a48014242013c3c013637003233012e30002b2e00272b002528002226002024001e22001b20001a1e00181d",
        "01181d01191f001b20001d21011e2300202401232601252800272a012a2e012f3201333601393a013f40014546014e4d025756025f5b02635f01615d025b58025352014d4c014a49024747014545014444014545024747024c4b025150025757026160026c6a02787502868204959005a59d00b4a900c7ba08ded34ef2eba0fdf9bdffff92feff50fefe32fefe34fbfb4df9f984f9f9cdfbfbf7fdfdfefdfdf7fbfdecf7fdddeef9d1e6f3c3dcebb4d3e4aacadda2c5d89cbfd394b9ce8db4c987b0c583acc17fa8bd7ba4ba77a1b6739db36d9ab06a97ae6896ab6796ac6595ab6494a96293a96192a86192a86293a96394aa6596ad6899b06e9fb576a6bd7eafc693c2d79fcbdf85b4ca7ba9bf719fb66898ad5f93a75a8fa3588da1568b9f548b9e518b9d4f8b9e4e8c9e4f8ea04e90a14f92a35096a6519aaa539eae55a4b258aab759aebb5ab2be5db8c36cc8d270d3da6ed4dc74dae17be0e67be0e573d9df70d3da6aced666c8d165c2cc62bec860b9c55fb6c359afbc4798a5408795",
        "3f808f3c7a8a3b75853972823970803a6e7f3a6d7f3a6c7e3b6d7f3d6e803f6f804070824070824272844473854776884a778b4e7c9058859b5a879c5b889d5d8aa0608da36390a66693aa6b96ae6e9ab1729fb678a3ba7ea9bf83aec589b4c990b9ce97c0d4a0c7dbaccfe1b8d7e8c5dfefd3e8f5dff1f8f3f9fcfcfdfefefefeedfefdb8fdfc76f9f84df8f83efcfd4dfeff7cfeffb7feffc5fdfd92fbf73df9ed00f5e400ecd700dcc505ccb806baa903a69a02978b01877d027971016e6802635f015c5902565301524f014e4b014c49014c49014e4b01524e015752025e5802655f026d65026e6501665f025b5701504e014746014141013b3b013536003133002d2f002a2c00272a002428012226011f24001d21001b2000191e00181d01181e00191e001a1f001c21011e22011f2401212601242801262a012a2e012d3101323501383a013e3f014546014c4c025453025a59025e5c025c5b015756025151024c4c01484801454601434401424302434401454601494a014e4f025554",
        "025c5b02666402706e027c7802898502958f04a09a06aca403b7af00c6bc00d7ca1ce7dc69f5f0aafefcb9ffff98ffff6cfdfe64fcfc87fbfbbcfcfce9fefefffefefffefefdfcfde6f4fbd6ecf8cce4f2bcd8e8accddea1c3d799bdd192b8cc8cb4c887b0c581aac07ca6bc78a2b7739eb3709bb16c97ad6895aa6693a96492a86191a75f90a55d8ea35d8ea25d8ea35c8ea35c8fa35d8fa46092a86596ad699bb278aac07dafc66da0b66697ad5f8fa6588ca054899c51879a5086994e84974c84964a85974a86994a889a4a8a9c4b8d9e4c90a14e94a44f98a8529cac53a1af55a6b458abb95bb2bf5fb9c462c0ca6eced76ed1da72d5dd75d8e074d7df6ed1da69ccd465c6cf61c0cb5fbbc65db6c25bb2bf59aebc58abb94f9fae458c9b4283933e7b8c3c77883c75853c73843c71833d71823d70813e708240718241728443728443738545748646758849778a4c7a8e4e7c905280945a879c5c899f5e8ca2618fa56591a86894ab6b98af6f9bb374a0b77aa5bc7faac286b1c78cb6cb",
        "93bbd09cc2d7aacee0b9d8e8c8e2f1d8eef9eff8fcfffefefffffefbfefee5fefebafdfe8ffdfd81fefd8dfefea9fdfebcfdfe9dfcf94ef5ec0bedde00e6d300e1cc03d8c405ceba04c3b102b8a801a99b029a8f028d83027f7702746d026a6502615d015956025351014f4d014c4a014a48004a48014c4a01504e015551015c5702635d02696301696301625d025856014e4d014545013f4000393a013436013032002c2e00292b012629012328002125011f23001d21011a1f00191e00181d00181d00191e001a1f011c20011d22011f2401212501232801262a00292c002c2f003034013638013d3e014445014b4b025151025757025b5a025958025555024f50024a4b024647014344014142014042014143024445014748024c4c01515102585802605f026967027271027e7b03898403938e029c9603a6a006b0a906b8b000bfb600cbc200dcd430ece47ef9f6b0fefeaefeff91fdfe88fcfda1fcfdc5fcfdd1fcfde9fcfdfffefdf6f8fddaeef8c8e4f1c0dcecb6d4e5a7c9dc9abfd3",
        "92b8cb8bb2c785adc37fa8be7aa4b976a0b5729db26e99af6a96ac6694aa6492a76190a65f8fa55d8da35c8ca15b8ca05a8ba05a8ba05b8ca15c8da36090a76494ab6ea0b772a5bb6699ae6191a75b8ca2578a9d53879a5186994e84974c83964a83954984964a85974a87994a899b4b8c9d4c8fa04d92a34f97a7519bab52a0af54a5b357aab85bb1be5eb7c35fbdc967c7d16fd0d96ecfd970d2db6ed0d96acbd466c5cf61c0cb5ebac65cb6c358b1be56acbb56a9b755a4b4519faf4a92a1448697417e903f798b3e76873e75863e73853f728440718341728442728443748644748745748747758848778a4a798c4d7b8e4f7e925280945683985a879d5c8ba05f8da36290a66593a96996ac6e9ab1729fb677a4ba7ca8bf84b0c58fb9ce9dc3d7accfe1b7d8e9c3e1f1e0f0fafdfbfefbfdfde7fcfddefdfed1fdfeb8fdfdaafdfdb3fdfeb7fefe9dfcfa61f8f01cefe300e4d400dac800d3c106cdbc05c8b702c1b202baab02b3a502a89b019b90018e8502837b027871026d68016561",
        "015d5a01555401504f014c4b014948014847014947014b49014e4c015350015a5602605b026660016560015f5a015754024c4c014444013e3f01393a013435012f32002b2d00272b012528012226002025001e22011d21011b2000191e00171c00181d01191e011a1f011b20011d22001f2300212501232701262a00292c002c2f013033013538013c3d014244014949014f50025554025757025656025252024d4e024849014445014142013f41013f41014042024243014546014949014e4e025454025b5b026262026b6a027573037f7b028783028e8a029690029d9802a59e04aba506b2ac05bab400c3bb00d2c907e3db48f1ec93fbf9acfeff96fdff74fcfc5efbf965f8f68df2f1c7f4f3f1f8faecf2facce3f1b7d8e9b2d3e4adcee0a3c5d896bbcf8bb2c883abc27da7bc79a3b7759fb4719bb16c98ad6895aa6593a96391a76190a45e8ea35c8ca15a8ca0598a9f598a9e588a9f5a8ca05c8da25f8fa56798af6a9bb26192a85c8da3578a9e54879b5185994f83974c83964c8295",
        "4b82954983954a85974a87994b899c4b8c9e4c8fa04d92a34e96a7509bab519faf54a4b357aab85ab0bd5cb5c15fbbc763c1cc6ccad56dccd76bcdd769cad566c5d061c0cb5dbbc75ab6c259b1bf56acba54a9b753a4b452a0b0519cac4e96a647899a448293427c8e40798a40768840758741748641748642738643748844758845758947768a48778b4a798c4c7b8e4f7d9151809454829657849a59879d5d8ba0608ea46391a76795ab6c98ae709db377a4ba7daac086b2c792bbd09cc4d7a1c9ddafd3e5d3e4f1eff3f9e2f6f7b0f6f681f7f67cfbfa92fdfdadfdfec4feffb0fdfc71fbf728f4ec00e9dc00decf00d4c506ccbe06c4b703beb102b9ab02b4a702afa202a99d03a498029c9102908702857d027a7402706b01676401605e025957015352014e4d014949014747014646014646014848024c4b01514f015754025d5a01625e02625e015c59015452014b4a014343013d3e013739013335012e31002a2d01272a012428002226001f24001d22001c21011b2000191e00181d",
        "01181e01181e011a1f011b20001c21011e2301212500232700252a01292d002c30013033013537013a3d014043014648014c4d025152025555025453024f50024b4c024647014244013f41013e40013d3f013e40013f41014244014547014a4b024f50015657025e5d026564026d6b027472027b7902837f018884028d8902928e02989402a09b03a7a304aeab07b5b103c0b900ccc500dad31ce8e25af1ef88faf881fffe51fefa26f2eb1be1da45d9d793e1e1d5edf1e1edf5c7deedaccee0a2c7daa0c4d899bed38eb5cb85adc47ea7bc77a1b7729eb36e9aaf6a96ac6793aa6492a86290a6618fa45e8da35c8ca25a8ba05a8a9f59889e598a9f5a8ba15c8da36293aa6395ac5d8ea4598b9f55879b52859a5083984f82964d82964c83974b83964b84974a85994b889a4b8a9d4b8c9f4d90a14e92a34e95a7519aab529eae54a4b357a9b85aaebd5db5c25fbac762bfcb65c2cd6cc9d469c8d366c4d062bfcc5ebbc75ab6c358b2bf57adbc55a9b854a5b451a1b1509dae519aaa5095a6",
        "4a8c9e468496447f92437c8e42798b42788a43778943768944758945778945778a47778b49788c4b7a8d4c7b8f4f7d91527f9454819656839858869c5b899f5e8ca26290a66693a96a97ae709db478a5bb81adc389b4ca8cb8cd90bdd2a5c9dbc7dbe9d8e8efb5e7e76cdfdc37dfdb2eefeb4afbf97ffffea5fdfd86f9f740f4ee06ede200e1d500d6ca04cdc105c4b903beb403b9ae03b2a702aca102a79c02a398029e94029a9002968d02908702867e027c7602736e026a67016260015c5a01555402504f024a4b014748014545014444014445014747024a49014e4d015452015958015e5c025f5c015957015151014949014142013b3d013638013134012d3100292d01262a002328002125001f24001d22011c21001a1f00191e01181d01181e00191e001a1f001b20001c21011e2301202500232701252a01282c012c2f01303301353701393c013f4201444601494b024f50025253015251014e4f01494a014445014143013e40013c3e013c3e013c3f013e40014042014345024749",
        "024c4d015353025959025f5f016564026b6a027270027876027d7b02827f018684018b8802918e029794039e9b02a5a203acaa06b6b405bdba00c3bf00c9c400cfc82ad7d153e6e359f5f43af4ee13dcd608c3c129bcbe65c7ccaad8ded0e2eec4dbeba6c9dc97bed293bbcf90b6cc88b0c67fa8bf77a2b8719eb26d9aaf6a97ac6795aa6492a86290a75f8fa55d8da35b8ca15a8a9f59889e58899f588aa05a8ba15e8fa65e91a75a8ca257899e54869b5284995183984f83974e82974d83974b83974c85984c879b4c889c4c8b9e4c8da04d90a14e93a54f97a9519aab539eaf54a3b356a9b859aebd5db4c25fb9c761beca62bfcb66c3cf68c5d063c0cc5fbcc85cb8c659b4c256afbd55aab954a6b652a2b2509eae509bac5097a84e92a44c8da0488799458194447e91457c8d457a8c44798b45788b46778b47788b48798c49798e4a7a8e4b7c8f4f7e9252809453829655849757869b5a889e5d8ba1618ea46693aa6c99b072a0b679a6bc7eacc080afc387b5caa0c3d7bbd4e3b4d6de",
        "81cace3bbdbd11bebc11d3cf35ece763f9f471f2ed4fe4dd17dfd500dbd000d5ca02cec206c5bc03beb601b7af02b1a802aca301a79e01a198019c9302988f02958c029289028f86028b8301857e027e78017571026d6a016463015d5c015756015051014b4d014848014546014344014243014344004545014848014c4c015251015656015b5a015b59015654014f4f014748014041013a3d013538013033012c2f00292c002529002327002025001e23001c21001b20001a1f00191e00171d00171e00181e00191f001b20011c21011d2300202501222601242901272b002a2e012f3301333601383c013d4101424501494a024e4f025051024f50014c4d014749014345013f42013c3f013a3d013b3d013c3e013d3f013e4101414402444701494b014e50015455015a5a015f60016564016a69016f6e027473027776017b7a017f7e028382028887038e8d03939202999901a09f01a6a502abaa04afad02b0ad00ada900aaa508afac23c5c229ddda16e1de0dcbc803acad039fa22ea7aa",
        "7bbbc3b3d0dfbad2e3a0c4d78db7cc89b2c884aec47fa8bf79a4ba749fb56f9bb16a97ad6695ab6392a95f8fa65d8da35b8ca1598aa057889f57889d57889e588aa05a8ca35c8ea3588a9f55869e53859b5284995184985083984e83984d83984c84984d85994d879b4d899c4c8b9e4d8ea04e90a34e93a64f97a9509aac529eaf55a3b457a9b95aaebe5eb4c360b9c762bdca63becb64bfcc66c0cd63beca5eb9c75ab6c357b1bf55acbb54a7b751a3b34f9fb04f9cad4e98aa4f95a74e91a44d8ea14a899b478496467f92477d8f477c8e477a8d46798c47798d487a8d4a7b8f4b7c904d7c904e7e9251809554839755849857869b5a889e5f8da26391a76895ab6d99af719eb474a2b776a5bb84b0c49ec2d5a3c7d883bfc94ab0b518a2a307a5a30cc0bc19dcda2ce4e138d3cd20bdb800b4ad00b7af00bdb606beb704bbb402b7b001b2ac01aca601a59f019e98029a9402969001918b018e87028b8401898202878001847e01817c017b78017571016e6b016665015f5e015858015253",
        "014d4f01484a014547014344014143014143014143014344014647014a4a014f4f015354015757015756015252014b4d014446003f4001393c013437012f33012b2f01282c002529002226012024001d22001b20001a1f00191f00181e00171d00161d01171d01181e001a1f001b21011d2201202401222601242900262a00282d002d3100323500363a013c3f014144014748024c4d024f4f024d4f01494b014548014144013e41013b3e01393d013a3d013b3d013c3e013d40013f43014245014548014a4d015052025657015b5c015f60026363026868026b6b026f6f027373017575027878027c7c02818102858502898a018e8f019494019a99029d9c029e9c049d9c069b9b029493008c89008e8d06a3a106c1ba07cdc508b1b1009795008d8d128f9653a4ae9cc1d1abcadc8fb7cc85afc580abc07ba6bc77a3b9729eb56d9ab06997ad6594aa6191a75e8da45b8ca2598ba057889f56889e56879d57889f5a8ba15b8ca258899f55869d52849a5183985184985084984f83984e8398",
        "4c84984d85994d86994e879b4d8b9d4e8ea04f90a34f93a64f96a9519aac539eaf55a3b457a8b95badbe5eb3c361b8c762bcca63bdcb64bdcb65becb63bcca5fb8c65bb4c256adbd54a9b952a4b4509fb14f9cae4f99ab4e96a84e94a64f91a44d8ea24a8a9c488497478094487f91497d90487b8f487a8e497b8f4a7c904b7d904c7d924f7e93507f9453819654849858869a5b899e608da46592a86895aa6b98ad6e9bb1729fb476a3b98bb3c88bbbcd60acb8259aa1029397029a9a0fabaa0fcecb0cd4cc0db4ae049792008b88009591039f9b05a5a204aaa502aca802aaa602a6a202a19e029b97029591028f8b028b8802898502878302847f02817d027f7b027d7a027a78027876027372016d6c016867016161015b5b015455014f5101494b024647014345014043014042014042014143014344014446014849014d4e01515201555501545501505101494c014345013d4001383c013337002e33012b3000272c002428002125001f23001c21001b2000191f00181e00181d00161c",
    })
    local function channel(index)
        return tonumber(string.sub(rgb, index, index + 1), 16)
    end
    local image
    local success = pcall(function()
        image = game:GetService("AssetService"):CreateEditableImage({Size = Vector2.new(224, 224)})
        local rgba = buffer.create(224 * 224 * 4)
        for pixel = 0, 224 * 224 - 1 do
            local source = pixel * 6 + 1
            local dest = pixel * 4
            buffer.writeu8(rgba, dest, channel(source))
            buffer.writeu8(rgba, dest + 1, channel(source + 2))
            buffer.writeu8(rgba, dest + 2, channel(source + 4))
            buffer.writeu8(rgba, dest + 3, 255)
        end
        image:WritePixelsBuffer(Vector2.zero, image.Size, rgba)
        label.ImageContent = Content.fromObject(image)
    end)
    if success then
        screenGui.Destroying:Once(function() image:Destroy() end)
        return true
    end
    if image then image:Destroy() end
    -- Draw a compact preview when the experience restricts editable images.
    local square = new("Frame", {AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1, Parent = label})
    new("UIAspectRatioConstraint", {AspectRatio = 1, Parent = square})
    for row = 0, 23 do
        for block = 0, 1 do
            local stops = {}
            for step = 0, 7 do
                local x = math.round((block + step / 7) * 223 / 2)
                local i = (math.round(row * 223 / 23) * 224 + x) * 6 + 1
                stops[step + 1] = ColorSequenceKeypoint.new(step / 7,
                    Color3.fromRGB(channel(i), channel(i + 2), channel(i + 4)))
            end
            local strip = new("Frame", {Position = UDim2.fromScale(block / 2, row / 24),
                Size = UDim2.fromScale(1/2, 1/24), BorderSizePixel = 0,
                BackgroundColor3 = Color3.new(1, 1, 1), Parent = square})
            new("UIGradient", {Color = ColorSequence.new(stops), Parent = strip})
        end
    end
    -- Keep the lightweight PTA wordmark on the controls when image rendering is unavailable.
    return true
end

selectTab(Tabs.list[1])
do
    local welcome = new("Frame", {
        Name = "Welcome", Active = true, ZIndex = 20, BackgroundColor3 = THEME.Bg,
        Size = UDim2.fromScale(1, 1), Parent = main,
    })
    corner(welcome, 10)
    topBar.Visible = false
    body.Visible = false
    local art = new("ImageLabel", {
        BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 10),
        Size = UDim2.new(1, -24, 1, -76), ScaleType = Enum.ScaleType.Fit, Parent = welcome,
    })
    local enter = new("TextButton", {
        AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -12),
        Size = UDim2.fromOffset(168, 42), BackgroundColor3 = THEME.Accent,
        Text = "Vào Pta Hub", TextColor3 = THEME.Bg, TextSize = 15,
        Font = Enum.Font.GothamBold, Parent = welcome,
    })
    corner(enter, 9)
    enter.Activated:Connect(function()
        welcome:Destroy()
        topBar.Visible = true
        body.Visible = true
    end)
    local ok, loaded = pcall(applyWelcomeArt, art)
    if ok and loaded then
        -- Share the welcome artwork with the title and launcher while the hub is alive.
        local shared = pcall(function()
            local content = art.ImageContent
            if content == Content.none then return end
            local badge = new("ImageLabel", {
                Name = "PTAArtwork", BackgroundTransparency = 1,
                Size = UDim2.fromScale(1, 1), ScaleType = Enum.ScaleType.Fit,
                ImageContent = content, Parent = logo,
            })
            corner(badge, 10)
            for _, child in ipairs(logo:GetChildren()) do
                if child:IsA("TextLabel") then child.Visible = false end
            end
            local launcherArt = new("ImageLabel", {
                Name = "PTAArtwork", BackgroundTransparency = 1,
                Position = UDim2.fromOffset(2, 2), Size = UDim2.new(1, -4, 1, -4),
                ScaleType = Enum.ScaleType.Fit, ImageContent = content, Parent = toggleBtn,
            })
            corner(launcherArt, 10)
            toggleBtn.Text = ""
        end)
        if not shared then toggleBtn.Text = "PTA" end
    end
    if not (ok and loaded) then
        label(art, {
            Text = "PTA", TextSize = 48, Font = Enum.Font.GothamBlack,
            TextColor3 = THEME.Accent, TextXAlignment = Enum.TextXAlignment.Center,
            Size = UDim2.fromScale(1, 1),
        })
    end
end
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
    Name = "LowerBevel", AnchorPoint = Vector2.new(0, 1),
    Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 3),
    BackgroundColor3 = Color3.fromRGB(55, 65, 74), ZIndex = 4, Parent = main,
})
new("UIGradient", {
    Color = ColorSequence.new(Color3.fromRGB(16, 19, 22), Color3.fromRGB(75, 85, 95)),
    Rotation = 90, Parent = bevel,
})
local menuBorderMotion = rainbowEdge(main, 1.6, 0.12)
main:GetPropertyChangedSignal("Visible"):Connect(function()
    if main.Visible then menuBorderMotion:Play() else menuBorderMotion:Pause() end
end)
rainbowEdge(toggleBtn, 1.5, 0.05)
stroke(logo, THEME.Accent, 1, 0.25)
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

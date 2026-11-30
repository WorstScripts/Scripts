--// =====================================================================================================
--// WORST Key System - TEST VERSION
--//
--// HOW IT DECIDES WHAT TO SHOW
--//   * FIRST the window opens and checks the key system switch (Admin panel) for 2 seconds.
--//        OFF -> flip -> "The script is keyless for now" -> your scripts.   ON -> the rest below.
--//   * Mobile executor (Delta, Arceus X, Codex ...)  -> pop-up: "Are you on a CloudPhone?"
--//        Yes -> KEY MODE : paste a key (the key is in the Discord key channel) + Unlock
--//        No  -> AUTO MODE
--//   * PC executor                                     -> AUTO MODE
--//
--//   KEY MODE  : wrong key = the row shakes. Right key = flip -> "Verified! Thank you for joining our server [name]" -> your scripts.
--//   AUTO MODE : no key. A loading ring asks your site "is this player verified?" every few seconds.
--//               When the site says yes -> the ring turns into a check -> flip -> "Verified! Thank you for joining our server [name]" -> your scripts.
--//   YOUR SCRIPTS: the script-hub sends the scripts that are ON in the Admin panel (like the old WORST AUTH loader did),
--//                 and keeps listening for scripts you push live (only when getgenv().HubListen = true, same as before).
--//
--// TESTING:  TEST_MODE = true -> AUTO MODE finishes by itself after 6 seconds.  Test key (KEY MODE): WORST-TEST
--//           ASK_ON_PC = true -> the CloudPhone question shows on PC too.
--// =====================================================================================================

local CONFIG = {
	DISCORD     = "https://discord.gg/uron",
	INVITE_CODE = "uron",
	KEY_CHANNEL = "https://discord.com/channels/1552339582853324942/1576280584970576115",   -- where cloud phone players get their key

	-- AUTO MODE (your site)
	VERIFY_URL  = "https://api.worst.homes/key/check",    -- your Worker: "is this IP verified?"
	                       -- it must answer  {"verified": true, "discord": "TheirDiscordName"}  or  {"verified": false}
	VERIFY_PAGE = "",      -- optional: the page where players verify. Step 2 copies it. Empty = "Verify in our Discord server"
	CHECK_EVERY = 3,       -- seconds between checks
	TEST_MODE   = false,   -- true = AUTO MODE says "verified" after 6 seconds (just to see the animation). false = asks your site for real.

	-- KEY MODE (cloud phones)
	KEY_URL     = "https://api.worst.homes/key/checkkey", -- your Worker: CloudPhone key check
	TEST_KEY    = "WORST-TEST",      -- only works while TEST_MODE = true
	ASK_ON_PC   = false,   -- true = ask the CloudPhone question on PC too (for testing)

	HUB_URL     = "https://script-hub.worstasaiya.workers.dev",   -- after "Verified!", your scripts come from here (Admin panel > Scripts)
	LOAD_TIME   = 2.6,     -- seconds the loading bar takes
}

-- KEY MODE check: return true when the key is right (this test only accepts CONFIG.TEST_KEY)
-- (optional 2nd value: their Discord username, shown in "Thank you for joining our server ...")
local function checkKey(key)
	if CONFIG.TEST_MODE and key == CONFIG.TEST_KEY then return true, nil end
	local ok, body = pcall(function()
		return game:HttpGet(CONFIG.KEY_URL .. "?key=" .. game:GetService("HttpService"):UrlEncode(key) .. "&t=" .. math.random(100000, 999999))
	end)
	if not ok then return false end
	local okJ, data = pcall(function() return game:GetService("HttpService"):JSONDecode(body) end)
	return okJ and type(data) == "table" and data.valid == true, nil
end

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local player = Players.LocalPlayer

-- SPTS (Super Power Training Simulator) only: no loading bar - the "Verified!" card grows straight into the SPTS hub.
-- Every other game: nothing changes.
local SPTS_PLACE = 2202352383
local IS_SPTS = game.PlaceId == SPTS_PLACE

-- Remember the CloudPhone key on the device, so the player doesn't paste it every run.
-- Only works on executors that can save files (most mobile ones can). It's just the key, in the executor workspace.
local KEY_FILE = "WORST_saved_key.txt"
local hasFiles = typeof(writefile) == "function" and typeof(readfile) == "function" and typeof(isfile) == "function"
local function saveKey(key)
	if hasFiles and type(key) == "string" and key ~= "" then pcall(writefile, KEY_FILE, key) end
end
local function loadKey()
	if not hasFiles then return nil end
	local ok, isThere = pcall(isfile, KEY_FILE)
	if not (ok and isThere) then return nil end
	local ok2, text = pcall(readfile, KEY_FILE)
	if ok2 and type(text) == "string" then
		text = (text:gsub("^%s+", ""):gsub("%s+$", ""))
		if text ~= "" then return text end
	end
	return nil
end
local function forgetKey()
	if hasFiles and typeof(delfile) == "function" then pcall(delfile, KEY_FILE) end
end

-- AUTO MODE check: asks your site if this player is verified -> true / false, + their Discord username
local autoStartedAt = os.clock()
local function isVerified()
	if CONFIG.TEST_MODE then return os.clock() - autoStartedAt > 6, "TestUser" end
	if CONFIG.VERIFY_URL == "" then return false end
	local ok, body = pcall(function()
		-- "&t=" makes every check a new link, so the executor can't reuse an old "not verified" answer
		return game:HttpGet(CONFIG.VERIFY_URL .. "?userId=" .. player.UserId .. "&t=" .. math.floor(os.clock() * 1000) .. math.random(1000, 9999))
	end)
	if not ok then return false end
	local okJ, data = pcall(function() return HttpService:JSONDecode(body) end)
	if not (okJ and type(data) == "table" and data.verified == true) then return false end
	-- data.k = the loader key the site gives a verified player, so the script fetch below is accepted
	-- even if it leaves on a different IP (IPv4 vs IPv6) than the one that verified.
	local vkey = (type(data.k) == "string" and data.k ~= "") and data.k or nil
	return true, (type(data.discord) == "string" and data.discord ~= "") and data.discord or nil, vkey
end

------------------------------------------------------------------ is this a mobile executor?
-- Is the key system switched on? (Admin panel > Key system). If the hub can't be reached it counts as ON.
local function keySystemOn()
	local ok, body = pcall(function()
		return game:HttpGet(CONFIG.HUB_URL .. "/loader/status?t=" .. math.random(100000, 999999))
	end)
	if not ok then return true end
	local okJ, data = pcall(function() return HttpService:JSONDecode(body) end)
	if okJ and type(data) == "table" and data.key == false then return false end
	return true
end

local MOBILE_EXECUTORS ={ "delta", "arceus", "codex", "hydrogen", "cryptic", "vega" }
local execName = "Unknown"
pcall(function() if typeof(identifyexecutor) == "function" then execName = tostring((identifyexecutor())) end end)
local function isMobile()
	local low = execName:lower()
	for _, n in ipairs(MOBILE_EXECUTORS) do
		if low:find(n, 1, true) then return true end
	end
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

------------------------------------------------------------------ only one key window at a time
local env = (typeof(getgenv) == "function" and getgenv()) or _G
if env.WORSTKeySystem and typeof(env.WORSTKeySystem.close) == "function" then pcall(env.WORSTKeySystem.close) end
local alive = true
local connections = {}
local function connect(sig, fn) local c = sig:Connect(fn) table.insert(connections, c) return c end

------------------------------------------------------------------ helpers
local C = {
	window = Color3.fromRGB(8, 8, 8), field = Color3.fromRGB(28, 28, 28), stroke = Color3.fromRGB(105, 105, 105),
	text = Color3.fromRGB(242, 242, 242), sub = Color3.fromRGB(205, 205, 205), btn = Color3.fromRGB(30, 30, 30),
	main = Color3.fromRGB(90, 90, 90),
}
local function new(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do o[k] = v end
	o.Parent = parent
	return o
end
local function corner(p, r) return new("UICorner", { CornerRadius = UDim.new(0, r or 12) }, p) end
local function stroke(p, color, th, tr)
	return new("UIStroke", { Color = color or C.stroke, Thickness = th or 1, Transparency = tr or 0, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, p)
end
local function tw(o, props, t, style, dir)
	local x = TweenService:Create(o, TweenInfo.new(t or 0.2, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
	x:Play()
	return x
end
local function label(parent, text, x, y, size, color, font, align)
	align = align or Enum.TextXAlignment.Left
	local ax = align == Enum.TextXAlignment.Left and 0 or (align == Enum.TextXAlignment.Center and 0.5 or 1)
	return new("TextLabel", {
		AnchorPoint = Vector2.new(ax, 0.5), Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(400, size + 8),
		BackgroundTransparency = 1, Text = text, TextColor3 = color or C.text, TextSize = size,
		Font = font or Enum.Font.GothamMedium, TextXAlignment = align, RichText = true,
	}, parent)
end
-- Gotham -> GothamMedium and an outline on big text (same as the hub)
local function readable(root)
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox") then
			if d.Font == Enum.Font.Gotham then d.Font = Enum.Font.GothamMedium end
			if d.TextSize >= 20 and d.Text ~= "✓" then d.TextStrokeColor3 = Color3.new(0, 0, 0) d.TextStrokeTransparency = 0.55 end
		end
	end
end

------------------------------------------------------------------ ScreenGui
local gui = new("ScreenGui", { Name = "WORSTKeySystem", ResetOnSpawn = false, IgnoreGuiInset = true,
	DisplayOrder = 2147483647, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, nil)
do
	local function try(p) if not p then return false end local ok = pcall(function() gui.Parent = p end) return ok and gui.Parent == p end
	local hui = (typeof(gethui) == "function") and select(2, pcall(gethui)) or nil
	local okCG, cg = pcall(function() return game:GetService("CoreGui") end)
	if not (try(hui) or try(okCG and cg or nil)) then gui.Parent = player:WaitForChild("PlayerGui") end
end
local function close()
	if not alive then return end
	alive = false
	for _, c in ipairs(connections) do pcall(function() c:Disconnect() end) end
	pcall(function() gui:Destroy() end)
end
env.WORSTKeySystem = { close = close }

------------------------------------------------------------------ spinning things (ash borders, loading ring)
local spinList = {}
local function spin(g, speed) table.insert(spinList, { g = g, rot = math.random() * 360, speed = speed }) end
local function ashStroke(st, speed)
	st.Color = Color3.new(1, 1, 1)
	local g = new("UIGradient", { Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.00, Color3.fromRGB(38, 38, 38)), ColorSequenceKeypoint.new(0.30, Color3.fromRGB(48, 48, 48)),
		ColorSequenceKeypoint.new(0.46, Color3.fromRGB(125, 125, 125)), ColorSequenceKeypoint.new(0.50, Color3.fromRGB(235, 235, 235)),
		ColorSequenceKeypoint.new(0.54, Color3.fromRGB(125, 125, 125)), ColorSequenceKeypoint.new(0.70, Color3.fromRGB(48, 48, 48)),
		ColorSequenceKeypoint.new(1.00, Color3.fromRGB(38, 38, 38)) }) }, st)
	spin(g, speed or 70)
	return st
end
connect(RunService.Heartbeat, function(dt)
	for _, e in ipairs(spinList) do
		if e.g.Parent then e.rot = (e.rot + dt * e.speed) % 360; e.g.Rotation = e.rot end
	end
end)

------------------------------------------------------------------ flame burst (press effect)
local fxLayer = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 500 }, gui)
local function flame(obj, power)
	if not (alive and obj and obj.Parent) then return end
	power = power or 1
	local pos, size = obj.AbsolutePosition, obj.AbsoluteSize
	local cx, cy = pos.X + size.X / 2, pos.Y + size.Y / 2
	local ring = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(cx, cy), Size = UDim2.fromOffset(size.X, size.Y),
		BackgroundColor3 = Color3.fromRGB(235, 235, 235), BackgroundTransparency = 0.8, BorderSizePixel = 0, ZIndex = 500 }, fxLayer)
	corner(ring, 14)
	local rs = stroke(ring, Color3.new(1, 1, 1), 2, 0.2)
	tw(ring, { Size = UDim2.fromOffset(size.X + 26, size.Y + 26), BackgroundTransparency = 1 }, 0.45)
	tw(rs, { Transparency = 1 }, 0.45)
	task.delay(0.5, function() ring:Destroy() end)
	for _ = 1, math.floor(12 * power) do
		local warm = math.random() < 0.18
		local g = math.random(190, 255)
		local sz = 3 + math.random() * 5
		local sx, sy = cx + (math.random() - 0.5) * size.X * 0.8, cy + (math.random() - 0.5) * size.Y * 0.4
		local sp = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(sx, sy), Size = UDim2.fromOffset(sz, sz),
			BackgroundColor3 = warm and Color3.fromRGB(255, 190, 130) or Color3.fromRGB(g, g, g), BorderSizePixel = 0, ZIndex = 501 }, fxLayer)
		corner(sp, 99)
		local life = 0.45 + math.random() * 0.5
		tw(sp, { Position = UDim2.fromOffset(sx + (math.random() - 0.5) * 60, sy - (40 + math.random() * 70) * power) }, life, Enum.EasingStyle.Sine)
		tw(sp, { Size = UDim2.fromOffset(1, 1), BackgroundTransparency = 1 }, life, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		task.delay(life + 0.05, function() sp:Destroy() end)
	end
end

------------------------------------------------------------------ a button (dark fill, outline, hover, press bounce)
local function button(parent, text, x, y, w, h, size, fill, line)
	local b = new("TextButton", { Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h), BackgroundColor3 = fill or C.btn,
		AutoButtonColor = false, Text = text, TextColor3 = Color3.new(1, 1, 1), TextSize = size or 16, Font = Enum.Font.GothamBold }, parent)
	corner(b, 16)
	local st = stroke(b, line or C.stroke, 1)
	local sc = new("UIScale", { Scale = 1 }, b)
	local base = b.BackgroundColor3
	b.MouseEnter:Connect(function() tw(b, { BackgroundColor3 = base:Lerp(Color3.new(1, 1, 1), 0.08) }, 0.12) tw(st, { Color = Color3.fromRGB(190, 190, 190) }, 0.15) end)
	b.MouseLeave:Connect(function() tw(b, { BackgroundColor3 = base }, 0.15) tw(st, { Color = line or C.stroke }, 0.2) tw(sc, { Scale = 1 }, 0.2, Enum.EasingStyle.Back) end)
	b.MouseButton1Down:Connect(function() tw(sc, { Scale = 0.96 }, 0.08) end)
	b.MouseButton1Up:Connect(function() tw(sc, { Scale = 1 }, 0.25, Enum.EasingStyle.Back) end)
	return b, st
end

------------------------------------------------------------------ Discord helpers (open in the app if it can + copy the link)
local function discordRequest(body)
	local req = (syn and syn.request) or http_request or request or (http and http.request) or (fluxus and fluxus.request)
	if not req then return end
	body.nonce = HttpService:GenerateGUID(false)
	task.spawn(pcall, req, {
		Url = "http://127.0.0.1:6463/rpc?v=1", Method = "POST",
		Headers = { ["Content-Type"] = "application/json", Origin = "https://discord.com" },
		Body = HttpService:JSONEncode(body),
	})
end
local function copy(text) return typeof(setclipboard) == "function" and pcall(setclipboard, text) end

------------------------------------------------------------------ A WINDOW: ash border, glow, rising ash, ghost drag, pop in / out
local function makeWindow(w, h)
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local win = { w = w, h = h }
	win.fit = math.min(1, vp.X * 0.92 / w, vp.Y * 0.88 / h)   -- phones get a smaller window

	local card = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(vp.X / 2, vp.Y / 2),
		Size = UDim2.fromOffset(w, h), BackgroundColor3 = C.window, BorderSizePixel = 0, ClipsDescendants = true, Active = true }, gui)
	corner(card, 24)
	ashStroke(stroke(card, nil, 3, 0.02), 70)
	local scale = new("UIScale", { Scale = 0 }, card)
	win.card, win.scale = card, scale
	-- dark layer used while the card turns (flip)
	win.shade = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 50 }, card)
	corner(win.shade, 24)

	-- glow + rising ash
	local glow = new("Frame", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.fromScale(0.5, 1), Size = UDim2.new(1, 0, 0, 150),
		BackgroundColor3 = Color3.fromRGB(235, 235, 235), BackgroundTransparency = 0.9, BorderSizePixel = 0, ZIndex = 1 }, card)
	new("UIGradient", { Rotation = 90, Transparency = NumberSequence.new(1, 0) }, glow)
	local ash = {}
	for i = 1, 12 do
		local f = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(3, 3), BorderSizePixel = 0, ZIndex = 1,
			BackgroundColor3 = (i % 5 == 0) and Color3.fromRGB(255, 180, 120) or Color3.fromRGB(220, 220, 220) }, card)
		corner(f, 99)
		ash[i] = { f = f, t = math.random() * 8, life = 6 + math.random() * 4, x = math.random(), sway = math.random() * 12 }
	end
	local clock = 0
	local hb
	hb = connect(RunService.Heartbeat, function(dt)
		if not card.Parent then hb:Disconnect() return end
		if win.fading then return end
		clock += dt
		local s = math.max(scale.Scale, 0.01)
		local cw, ch = card.AbsoluteSize.X / s, card.AbsoluteSize.Y / s
		for _, p in ipairs(ash) do
			p.t += dt
			if p.t > p.life then p.t, p.x = 0, math.random() end
			local k = p.t / p.life
			p.f.Position = UDim2.fromOffset(p.x * cw + math.sin(clock + p.x * 9) * p.sway, ch - k * ch * 0.8)
			p.f.BackgroundTransparency = 1 - math.min(k / 0.15, 1) * (1 - k) * 0.6
		end
		glow.BackgroundTransparency = 0.9 + math.sin(clock * 0.6) * 0.03
	end)

	-- GHOST DRAG: only an outline follows your finger / mouse. The window follows when you let go.
	win.canDrag = true
	local ghost = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = Color3.fromRGB(235, 235, 235),
		BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false, ZIndex = 400 }, gui)
	corner(ghost, 24)
	local gStroke = ashStroke(stroke(ghost, nil, 3, 1), 160)
	local gScale = new("UIScale", { Scale = 1 }, ghost)
	ghost.Active = false
	pcall(function() ghost.Interactable = false end)   -- the ghost never blocks a click

	-- true when the press is on a button or the key box (those must work normally, never drag)
	local GuiService = game:GetService("GuiService")
	local function onControl(pos)
		local p1 = Vector2.new(pos.X, pos.Y)
		local p2 = p1 + GuiService:GetGuiInset()
		for _, d in ipairs(card:GetDescendants()) do
			if (d:IsA("GuiButton") or d:IsA("TextBox")) and d.Visible then
				local a, s = d.AbsolutePosition, d.AbsoluteSize
				for _, p in ipairs({ p1, p2 }) do
					if p.X >= a.X and p.X <= a.X + s.X and p.Y >= a.Y and p.Y <= a.Y + s.Y then return true end
				end
			end
		end
		return false
	end

	-- pressing only "arms" the drag; the ghost shows up once you actually move 6+ pixels
	local armed, dragging, startM, startP = false, false, nil, nil
	connect(card.InputBegan, function(input)
		if not win.canDrag then return end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			if onControl(input.Position) then return end
			armed, startM, startP = true, input.Position, card.Position
		end
	end)
	connect(UserInputService.InputChanged, function(input)
		if not (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then return end
		if armed and not dragging and (input.Position - startM).Magnitude >= 6 then
			dragging = true
			ghost.Size, ghost.Position, gScale.Scale = card.Size, card.Position, scale.Scale
			ghost.BackgroundTransparency, gStroke.Transparency, ghost.Visible = 1, 1, true
			tw(ghost, { BackgroundTransparency = 0.94 }, 0.15)
			tw(gStroke, { Transparency = 0.1 }, 0.15)
			tw(card, { BackgroundColor3 = Color3.fromRGB(14, 14, 14) }, 0.15)
		end
		if dragging then
			local d = input.Position - startM
			ghost.Position = UDim2.fromOffset(startP.X.Offset + d.X, startP.Y.Offset + d.Y)
		end
	end)
	connect(UserInputService.InputEnded, function(input)
		if not (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then return end
		armed = false
		if not dragging then return end
		do
			dragging = false
			tw(card, { Position = ghost.Position, BackgroundColor3 = C.window }, 0.35, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			tw(ghost, { BackgroundTransparency = 1 }, 0.3)
			tw(gStroke, { Transparency = 1 }, 0.3)
			task.delay(0.32, function() if not dragging then ghost.Visible = false end end)
		end
	end)

	function win.popIn() tw(scale, { Scale = win.fit }, 0.55, Enum.EasingStyle.Back, Enum.EasingDirection.Out) end
	function win.popOut()   -- waits until it is gone
		win.canDrag = false
		tw(scale, { Scale = 0 }, 0.35, Enum.EasingStyle.Back, Enum.EasingDirection.In).Completed:Wait()
		card:Destroy()
		ghost:Destroy()
	end
	return win
end

------------------------------------------------------------------ POP-UP: "Are you on a CloudPhone?"  (returns true / false, nil if closed)
local function askCloudPhone()
	local win = makeWindow(460, 250)
	local card = win.card
	local face = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 2 }, card)

	local ico = new("TextLabel", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromOffset(230, 24), Size = UDim2.fromOffset(56, 56),
		BackgroundColor3 = Color3.fromRGB(36, 36, 36), Text = "📱", TextSize = 26, Font = Enum.Font.GothamBold, TextColor3 = C.text }, face)
	corner(ico, 99)
	stroke(ico, Color3.fromRGB(150, 150, 150), 1)
	label(face, "Are you on a CloudPhone?", 230, 104, 22, C.text, Enum.Font.GothamBold, Enum.TextXAlignment.Center)
	label(face, "Like UGPhone, Redfinger, VSPhone", 230, 132, 14, C.sub, Enum.Font.Gotham, Enum.TextXAlignment.Center)
	local yes = button(face, "Yes", 40, 168, 180, 50, 18, C.main, Color3.fromRGB(210, 210, 210))
	local no = button(face, "No", 240, 168, 180, 50, 18, C.btn)
	local xBtn = new("TextButton", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(430, 28), Size = UDim2.fromOffset(36, 36),
		BackgroundTransparency = 1, Text = "X", TextColor3 = C.text, TextSize = 18, Font = Enum.Font.GothamBold }, face)
	readable(card)

	local answer, picked = nil, false
	yes.MouseButton1Click:Connect(function() if picked then return end picked, answer = true, true flame(yes, 1.2) end)
	no.MouseButton1Click:Connect(function() if picked then return end picked, answer = true, false flame(no, 1.2) end)
	xBtn.MouseButton1Click:Connect(function() if picked then return end picked = true end)

	win.popIn()
	repeat task.wait() until picked or not alive
	if not alive then return nil end
	task.wait(0.15)
	win.popOut()
	return answer
end

local startHub   -- defined further down (YOUR SCRIPTS), used when the window finishes

------------------------------------------------------------------ THE MAIN WINDOW (mode = "key" or "auto")
local B_W, B_H = 680, 380   -- front
local C_W, C_H = 420, 300   -- back: key accepted
local BACK_H = IS_SPTS and 258 or C_H   -- (SPTS: no loading bar, so the back is shorter)
local CHIP_Y = IS_SPTS and 180 or 222

local function buildMain(mode, checkFirst)
	local win = makeWindow(B_W, B_H)
	local card, scale, shade = win.card, win.scale, win.shade
	local busy = false

	local faceB = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(B_W, B_H), BackgroundTransparency = 1, ZIndex = 2 }, card)
	local faceC = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(C_W, BACK_H), BackgroundTransparency = 1, ZIndex = 2, Visible = false }, card)

	------------------------------------------------ left side: logo + 3 steps + avatar
	local logo = label(faceB, "W", 20, 38, 46, Color3.new(1, 1, 1), Enum.Font.GothamBlack)
	logo.Size = UDim2.fromOffset(50, 54)
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.fromRGB(40, 40, 40), Color3.fromRGB(255, 255, 255)) }, logo)
	label(faceB, "WORST", 74, 30, 17, C.text, Enum.Font.GothamBold)
	label(faceB, "Key System", 74, 50, 13, C.sub)
	new("Frame", { Position = UDim2.fromOffset(230, 18), Size = UDim2.fromOffset(1, B_H - 36), BackgroundColor3 = Color3.fromRGB(42, 42, 42), BorderSizePixel = 0 }, faceB)

	local STEP_TEXT = (mode == "key")
		and { { "Join our Discord", "Press the big button" }, { "Get your key", "Press here to open it" }, { "Paste your key", "Then press Unlock" } }
		or { { "Join our Discord", "Press the big button" }, { "Verify your Discord", CONFIG.VERIFY_PAGE ~= "" and "Press here to verify" or "In our Discord server" }, { "Opens by itself", "No key needed" } }
	local steps = {}
	for i, st in ipairs(STEP_TEXT) do
		local f = new("Frame", { Position = UDim2.fromOffset(16, 84 + (i - 1) * 62), Size = UDim2.fromOffset(198, 52), BackgroundColor3 = Color3.fromRGB(3, 3, 3), BackgroundTransparency = 1, BorderSizePixel = 0 }, faceB)
		corner(f, 14)
		local sk = stroke(f, Color3.fromRGB(58, 58, 58), 1)
		local dot = new("TextLabel", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromOffset(12, 26), Size = UDim2.fromOffset(28, 28),
			BackgroundColor3 = Color3.fromRGB(42, 42, 42), Text = tostring(i), TextColor3 = Color3.fromRGB(229, 229, 229), TextSize = 13, Font = Enum.Font.GothamBold }, f)
		corner(dot, 99)
		label(f, st[1], 50, 18, 13, Color3.fromRGB(229, 229, 229), Enum.Font.GothamMedium)
		local s2 = label(f, st[2], 50, 35, 11, C.sub, Enum.Font.Gotham)
		steps[i] = { f = f, stroke = sk, dot = dot, sub = s2, done = false }
	end
	local function stepDone(i, text)
		local s = steps[i]
		if not s or s.done then return end
		s.done = true
		s.dot.Text = "✓"
		tw(s.dot, { BackgroundColor3 = Color3.fromRGB(225, 225, 225), TextColor3 = Color3.fromRGB(17, 17, 17) }, 0.25)
		tw(s.f, { BackgroundTransparency = 0 }, 0.25)
		tw(s.stroke, { Color = Color3.fromRGB(154, 154, 154), Thickness = 2 }, 0.25)
		if text then s.sub.Text = text end
		flame(s.dot, 0.6)
	end
	-- step 2 as a button: KEY MODE opens the key channel, AUTO MODE opens VERIFY_PAGE (if you set one)
	local step2Link = (mode == "key") and CONFIG.KEY_CHANNEL or (CONFIG.VERIFY_PAGE ~= "" and CONFIG.VERIFY_PAGE or nil)
	if step2Link then
		local s = steps[2]
		local hit = new("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", ZIndex = 5 }, s.f)
		hit.MouseEnter:Connect(function() if not s.done then tw(s.f, { BackgroundTransparency = 0.4 }, 0.12) tw(s.stroke, { Color = Color3.fromRGB(170, 170, 170) }, 0.12) end end)
		hit.MouseLeave:Connect(function() if not s.done then tw(s.f, { BackgroundTransparency = 1 }, 0.15) tw(s.stroke, { Color = Color3.fromRGB(58, 58, 58) }, 0.15) end end)
		local stepBusy = false
		hit.MouseButton1Click:Connect(function()
			if stepBusy then return end
			stepBusy = true
			flame(s.f, 1.1)
			local guildId, channelId = step2Link:match("channels/(%d+)/(%d+)")
			if guildId then discordRequest({ cmd = "DEEP_LINK", args = { type = "CHANNEL", params = { guildId = guildId, channelId = channelId } } }) end
			local old = s.sub.Text
			s.sub.Text = copy(step2Link) and "Link copied!" or "Couldn't copy the link"
			task.delay(2.5, function() if alive and s.sub.Text ~= "Done" then s.sub.Text = old end stepBusy = false end)
		end)
	end

	local foot = new("Frame", { Position = UDim2.fromOffset(16, 304), Size = UDim2.fromOffset(198, 56), BackgroundColor3 = C.window, BackgroundTransparency = 0.3, BorderSizePixel = 0 }, faceB)
	corner(foot, 16)
	ashStroke(stroke(foot, nil, 2, 0.1), 110)
	local avatar = new("ImageLabel", { Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(36, 36), BackgroundColor3 = Color3.fromRGB(174, 174, 174), BorderSizePixel = 0 }, foot)
	corner(avatar, 99)
	task.spawn(function()
		local ok, img = pcall(function() return Players:GetUserThumbnailAsync(player.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100) end)
		if ok and alive then avatar.Image = img end
	end)
	label(foot, "\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}", 56, 20, 13, C.text, Enum.Font.GothamMedium)
	local footState = label(foot, (mode == "key") and "Waiting for a key" or "Waiting to verify", 56, 38, 11, Color3.fromRGB(225, 225, 225), Enum.Font.Gotham)

	------------------------------------------------ right side
	local RX, RW = 252, 406
	label(faceB, (mode == "key") and "Get your key" or "Verify with Discord", RX, 38, 26, C.text, Enum.Font.GothamBold)
	label(faceB, (mode == "key") and "Your key is in our Discord key channel." or "Join our server and verify. This opens by itself.", RX, 66, 14, C.sub, Enum.Font.Gotham)
	local xBtn = new("TextButton", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(B_W - 30, 34), Size = UDim2.fromOffset(36, 36),
		BackgroundTransparency = 1, Text = "X", TextColor3 = C.text, TextSize = 18, Font = Enum.Font.GothamBold }, faceB)
	new("Frame", { Position = UDim2.fromOffset(RX, 88), Size = UDim2.fromOffset(RW, 1), BackgroundColor3 = Color3.fromRGB(74, 74, 74), BorderSizePixel = 0 }, faceB)

	local dcBtn = button(faceB, "Join Our Discord Server", RX, 104, RW, 58, 19, Color3.fromRGB(38, 38, 38), Color3.fromRGB(189, 189, 189))
	local dcBusy = false
	dcBtn.MouseButton1Click:Connect(function()
		if dcBusy then return end
		dcBusy = true
		flame(dcBtn, 1.3)
		discordRequest({ cmd = "INVITE_BROWSER", args = { code = CONFIG.INVITE_CODE } })
		dcBtn.Text = copy(CONFIG.DISCORD) and "Invite copied - paste it in your browser!" or CONFIG.DISCORD
		stepDone(1, "Done")
		task.delay(2.5, function() if alive then dcBtn.Text = "Join Our Discord Server" dcBusy = false end end)
	end)

	------------------------------------------------ back side (C): key accepted
	local icoWrap = new("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromOffset(C_W / 2, 24), Size = UDim2.fromOffset(64, 64), BackgroundTransparency = 1 }, faceC)
	local icoGlow = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(64, 64), BackgroundColor3 = Color3.fromRGB(235, 235, 235), BackgroundTransparency = 0.7, BorderSizePixel = 0 }, icoWrap)
	corner(icoGlow, 99)
	local ico = new("TextLabel", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(32, 32, 32), Text = "✓", TextColor3 = Color3.new(1, 1, 1), TextSize = 30, Font = Enum.Font.GothamBold }, icoWrap)
	corner(ico, 99)
	stroke(ico, Color3.fromRGB(225, 225, 225), 2)
	local icoScale = new("UIScale", { Scale = 0.4 }, icoWrap)
	label(faceC, "Verified!", C_W / 2, 112, 22, C.text, Enum.Font.GothamBold, Enum.TextXAlignment.Center)
	local thanks = label(faceC, "Thank you for joining our server!", C_W / 2, 142, 13, C.sub, Enum.Font.Gotham, Enum.TextXAlignment.Center)
	thanks.Size = UDim2.fromOffset(C_W - 30, 22)
	thanks.TextTruncate = Enum.TextTruncate.AtEnd
	local barBack = new("Frame", { Position = UDim2.fromOffset(22, 166), Size = UDim2.fromOffset(C_W - 44, 8), BackgroundColor3 = Color3.fromRGB(50, 50, 50), BorderSizePixel = 0 }, faceC)
	corner(barBack, 99)
	local bar = new("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0 }, barBack)
	corner(bar, 99)
	new("UIGradient", { Color = ColorSequence.new(Color3.fromRGB(110, 110, 110), Color3.fromRGB(240, 240, 240)) }, bar)
	local pct = label(faceC, "0%", C_W / 2, 190, 12, C.sub, Enum.Font.GothamMedium, Enum.TextXAlignment.Center)
	if IS_SPTS then barBack.Visible, pct.Visible = false, false end   -- (SPTS: the card turns into the hub instead)
	local function chip(x, w, text)
		local f = new("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromOffset(x, CHIP_Y), Size = UDim2.fromOffset(w, 32), BackgroundColor3 = Color3.fromRGB(53, 53, 53), BorderSizePixel = 0 }, faceC)
		corner(f, 10)
		stroke(f, Color3.fromRGB(110, 110, 110), 1)
		local l = label(f, text, w / 2, 16, 12, Color3.new(1, 1, 1), Enum.Font.GothamMedium, Enum.TextXAlignment.Center)
		l.Size = UDim2.fromOffset(w - 10, 20)
		l.TextTruncate = Enum.TextTruncate.AtEnd
	end
	chip(C_W / 2 - 84, 156, "Executor: " .. execName)
	chip(C_W / 2 + 84, 156, (mode == "key") and "Key works ✓" or "Discord verified ✓")

	------------------------------------------------ FLIP (front to back) -> loading bar -> pop out -> loader
	local function flipAndLoad(discordName, keyless)
		busy = true
		if keyless then
			thanks.Text = "The script is keyless for now"
		elseif discordName then
			local safe = tostring(discordName):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")
			thanks.Text = 'Thank you for joining our server, <font color="rgb(255,255,255)"><b>' .. safe .. '</b></font>'
		end
		win.canDrag = false
		footState.Text = (mode == "key") and "Key accepted" or "Verified"
		task.wait(0.35)
		-- the front turns away: thinner and darker until it is a line
		tw(card, { Size = UDim2.fromOffset(0, (B_H + C_H) / 2) }, 0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		tw(shade, { BackgroundTransparency = 0.15 }, 0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		task.wait(0.31)
		-- the back comes round
		faceB.Visible, faceC.Visible = false, true
		tw(card, { Size = UDim2.fromOffset(C_W, BACK_H) }, 0.38, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		tw(shade, { BackgroundTransparency = 1 }, 0.38)
		tw(icoScale, { Scale = 1 }, 0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		task.delay(0.2, function() flame(ico, 1.4) end)
		task.spawn(function()
			while alive and card.Parent and not win.fading do
				icoGlow.Size, icoGlow.BackgroundTransparency = UDim2.fromOffset(64, 64), 0.7
				tw(icoGlow, { Size = UDim2.fromOffset(88, 88), BackgroundTransparency = 1 }, 1.2, Enum.EasingStyle.Sine)
				task.wait(1.3)
			end
		end)
		task.wait(0.4)
		if IS_SPTS then
			------------------------------------------------ SPTS: the card grows into the hub (no loading bar)
			task.wait(0.5)   -- (the check finishes popping in)
			local started = false
			-- the hub calls this when it starts growing: the card grows to the hub's final spot + size and fades out, at the same time
			local function morph(to)
				started = true
				if not (alive and card.Parent) then return end
				win.fading = true
				icoGlow.Visible = false
				local dur = tonumber(to.dur) or 0.75
				local fit = math.max(scale.Scale, 0.01)
				tw(card, { Position = UDim2.fromOffset(to.x + to.w / 2, to.y + to.h / 2), Size = UDim2.fromOffset(to.w / fit, to.h / fit) },
					dur, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)   -- (same curve as the hub's grow)
				local fadeT = dur * 0.4
				for _, d in ipairs({ card, table.unpack(card:GetDescendants()) }) do
					local props = {}
					if d:IsA("GuiObject") then props.BackgroundTransparency = 1 end
					if d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox") then props.TextTransparency, props.TextStrokeTransparency = 1, 1 end
					if d:IsA("ImageLabel") or d:IsA("ImageButton") then props.ImageTransparency = 1 end
					if d:IsA("UIStroke") then props.Transparency = 1 end
					if next(props) then pcall(tw, d, props, fadeT) end
				end
				task.delay(dur + 0.05, close)
			end
			local abs, size = card.AbsolutePosition, card.AbsoluteSize
			env.WORST_SPTSHandoff = { x = abs.X, y = abs.Y, w = size.X, h = size.Y, t = os.clock(), onStart = morph }
			task.spawn(startHub, win.unlockKey)
			-- wait for the hub to start growing; if it never does (not loaded, error), the card just pops out like before
			local w0 = os.clock()
			while alive and not started and os.clock() - w0 < 30 do task.wait(0.05) end
			if alive and not started then
				env.WORST_SPTSHandoff = nil
				win.popOut()
				close()
			end
			return
		end
		local t0 = os.clock()
		while alive and os.clock() - t0 < CONFIG.LOAD_TIME do
			local k = (os.clock() - t0) / CONFIG.LOAD_TIME
			local e = 1 - (1 - k) ^ 2
			bar.Size = UDim2.fromScale(e, 1)
			pct.Text = math.floor(e * 100) .. "%"
			RunService.RenderStepped:Wait()
		end
		bar.Size, pct.Text = UDim2.fromScale(1, 1), "100%"
		task.wait(0.35)
		win.popOut()
		close()
		startHub(win.unlockKey)   -- KEY MODE sends the CloudPhone key, AUTO MODE sends nothing (the hub checks the IP)
	end

	xBtn.MouseButton1Click:Connect(function()
		if busy then return end
		busy = true
		win.popOut()
		close()
	end)

	if mode == "key" then
		------------------------------------------------ KEY MODE: key box + Unlock
		label(faceB, "Your key", RX, 186, 14, Color3.fromRGB(229, 229, 229), Enum.Font.GothamMedium)
		local keyRow = new("Frame", { Position = UDim2.fromOffset(RX, 202), Size = UDim2.fromOffset(RW, 48), BackgroundTransparency = 1 }, faceB)
		local box = new("TextBox", { Size = UDim2.fromOffset(RW - 140, 48), BackgroundColor3 = C.field, BorderSizePixel = 0, ClearTextOnFocus = false,
			Text = "", PlaceholderText = "Paste your key here", PlaceholderColor3 = Color3.fromRGB(120, 120, 120), TextColor3 = C.text,
			TextSize = 15, Font = Enum.Font.GothamMedium, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd }, keyRow)
		corner(box, 16)
		new("UIPadding", { PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14) }, box)
		local boxStroke = stroke(box, C.stroke, 1)
		box.Focused:Connect(function() tw(boxStroke, { Color = Color3.fromRGB(190, 190, 190) }, 0.15) end)
		local unlockBtn = button(keyRow, "Unlock", RW - 130, 0, 130, 48, 16, C.main, Color3.fromRGB(210, 210, 210))

		local msg = new("Frame", { Position = UDim2.fromOffset(RX, 266), Size = UDim2.fromOffset(RW, 42), BackgroundColor3 = Color3.fromRGB(26, 26, 26), BorderSizePixel = 0, BackgroundTransparency = 1 }, faceB)
		corner(msg, 12)
		local msgStroke = stroke(msg, Color3.fromRGB(87, 87, 87), 1, 1)
		local msgIcon = new("TextLabel", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromOffset(12, 21), Size = UDim2.fromOffset(22, 22),
			BackgroundColor3 = Color3.fromRGB(87, 87, 87), BackgroundTransparency = 1, Text = "✕", TextColor3 = Color3.new(1, 1, 1), TextTransparency = 1, TextSize = 12, Font = Enum.Font.GothamBold }, msg)
		corner(msgIcon, 99)
		local msgText = label(msg, "", 44, 21, 13, C.text, Enum.Font.GothamMedium)
		msgText.TextTransparency = 1
		local function showMsg(text)
			msgText.Text = text
			tw(msg, { BackgroundTransparency = 0 }, 0.2) tw(msgStroke, { Transparency = 0 }, 0.2)
			tw(msgIcon, { BackgroundTransparency = 0, TextTransparency = 0 }, 0.2) tw(msgText, { TextTransparency = 0 }, 0.2)
		end
		label(faceB, "Paste your key, then press Unlock.", RX, 344, 12, Color3.fromRGB(181, 181, 181), Enum.Font.Gotham)

		box:GetPropertyChangedSignal("Text"):Connect(function() if #box.Text > 0 then stepDone(2, "Done") end end)
		local shaking = false
		local function shake()
			if shaking then return end
			shaking = true
			boxStroke.Color, boxStroke.Thickness = Color3.new(1, 1, 1), 2
			for _, dx in ipairs({ -9, 8, -6, 5, -3, 2, 0 }) do
				keyRow.Position = UDim2.fromOffset(RX + dx, 202)
				task.wait(0.045)
			end
			tw(boxStroke, { Color = C.stroke, Thickness = 1 }, 0.6)
			shaking = false
		end
		local function tryUnlock()
			if busy then return end
			flame(unlockBtn, 1.2)
			local key = (box.Text:gsub("^%s+", ""):gsub("%s+$", ""))
			if key == "" then
				showMsg('Type your key first  <font color="rgb(205,205,205)">· it is in our Discord key channel</font>')
				task.spawn(shake)
				return
			end
			local ok, good, name = pcall(checkKey, key)
			if ok and good then
				win.unlockKey = key   -- send it exactly as typed; the loader key has mixed case, so don't upper() it
				saveKey(key)          -- remember it so the next run fills it in by itself
				stepDone(3, "Done")
				task.spawn(flipAndLoad, name)
			else
				forgetKey()           -- the saved key is wrong now (key changed) - drop it
				showMsg('Wrong key  <font color="rgb(205,205,205)">· check it is the newest one, then try again</font>')
				task.spawn(shake)
			end
		end
		unlockBtn.MouseButton1Click:Connect(tryUnlock)

		-- If we saved a key before, fill it in and try it once. If it still works, it unlocks on its own.
		local remembered = loadKey()
		if remembered then
			box.Text = remembered
			stepDone(2, "Done")
			task.delay(0.25, function() if alive and not busy then tryUnlock() end end)
		end
		box.FocusLost:Connect(function(enter)
			tw(boxStroke, { Color = C.stroke, Thickness = 1 }, 0.2)
			if enter then tryUnlock() end
		end)
	else
		------------------------------------------------ AUTO MODE: loading ring that turns into a check
		label(faceB, "Status", RX, 186, 14, Color3.fromRGB(229, 229, 229), Enum.Font.GothamMedium)
		local row = new("Frame", { Position = UDim2.fromOffset(RX, 202), Size = UDim2.fromOffset(RW, 52), BackgroundColor3 = C.field, BorderSizePixel = 0 }, faceB)
		corner(row, 16)
		local rowStroke = stroke(row, C.stroke, 1)
		-- the loading ring (a circle outline whose bright part spins)
		local ring = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(30, 26), Size = UDim2.fromOffset(26, 26), BackgroundTransparency = 1 }, row)
		corner(ring, 99)
		local ringStroke = new("UIStroke", { Color = Color3.new(1, 1, 1), Thickness = 3 }, ring)
		local ringGrad = new("UIGradient", { Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.5, 0.15), NumberSequenceKeypoint.new(0.7, 1), NumberSequenceKeypoint.new(1, 1) }) }, ringStroke)
		spin(ringGrad, 360)
		-- the check that replaces it
		local okWrap = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(30, 26), Size = UDim2.fromOffset(30, 30), BackgroundTransparency = 1, Visible = false }, row)
		local okIco = new("TextLabel", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(225, 225, 225), Text = "✓", TextColor3 = Color3.fromRGB(17, 17, 17), TextSize = 16, Font = Enum.Font.GothamBold }, okWrap)
		corner(okIco, 99)
		local okScale = new("UIScale", { Scale = 0 }, okWrap)
		local status = label(row, "Waiting for Discord verification", 56, 26, 15, C.text, Enum.Font.GothamMedium)
		local every = label(row, "checks every " .. CONFIG.CHECK_EVERY .. "s", RW - 14, 26, 12, Color3.fromRGB(160, 160, 160), Enum.Font.Gotham, Enum.TextXAlignment.Right)
		label(faceB, "Tip: verify on the same Wi-Fi / internet as this device.", RX, 344, 12, Color3.fromRGB(181, 181, 181), Enum.Font.Gotham)

		-- "..." after the status text while it waits
		local waiting = true
		local waitText = checkFirst and "Checking key system" or "Waiting for Discord verification"
		if checkFirst then every.Text = "" footState.Text = "Checking..." end
		task.spawn(function()
			local n = 0
			while alive and waiting do
				n = n % 3 + 1
				status.Text = waitText .. string.rep(".", n)
				task.wait(0.45)
			end
		end)

		-- the ring turns into a check
		local function ringToCheck(text)
			waiting = false
			tw(ringStroke, { Transparency = 1 }, 0.15)
			task.wait(0.15)
			ring.Visible, okWrap.Visible = false, true
			tw(okScale, { Scale = 1 }, 0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
			flame(okWrap, 1)
			status.Text, every.Text = text, ""
			tw(rowStroke, { Color = Color3.fromRGB(225, 225, 225), Thickness = 2 }, 0.25)
			stepDone(1, "Done") stepDone(2, "Done") stepDone(3, "Done")
		end

		task.spawn(function()
			-- FIRST: ask the script-hub if the key system is on (shows "Checking key system..." for 2 seconds)
			if checkFirst then
				local t0 = os.clock()
				local on = keySystemOn()
				local left = 2 - (os.clock() - t0)
				if left > 0 then task.wait(left) end
				if not alive or busy then return end
				if not on then
					-- key system OFF: skip straight to the opening part
					busy = true
					ringToCheck("Keyless for now!")
					task.wait(0.8)
					busy = false
					flipAndLoad(nil, true)
					return
				end
				if isMobile() or CONFIG.ASK_ON_PC then
					-- key system ON + mobile: this window goes, the CloudPhone question comes
					busy = true
					waiting = false
					win.popOut()
					local cloud = askCloudPhone()
					if cloud == nil then close() return end   -- closed with X
					if alive then buildMain(cloud and "key" or "auto", false) end
					return
				end
				-- key system ON + PC: carry on waiting for Discord verification
				waitText = "Waiting for Discord verification"
				every.Text = "checks every " .. CONFIG.CHECK_EVERY .. "s"
				footState.Text = "Waiting to verify"
			end

			-- ask the site every CHECK_EVERY seconds
			autoStartedAt = os.clock()
			while alive and card.Parent and not busy do
				local ok, yes, name, vkey = pcall(isVerified)
				if ok and yes and not busy then
					if vkey then win.unlockKey = vkey end   -- send the loader key the site just gave us
					busy = true
					ringToCheck("Verified! Unlocking...")
					task.wait(0.8)
					busy = false
					flipAndLoad(name)
					return
				end
				task.wait(CONFIG.CHECK_EVERY)
			end
		end)
	end

	readable(card)
	win.popIn()
end

------------------------------------------------------------------ YOUR SCRIPTS (from the script-hub, same as the old WORST AUTH loader)
local function hubSend(path, body)
	local req = (syn and syn.request) or (http and http.request) or http_request or request or (fluxus and fluxus.request)
	if not req then return nil, "This executor can't make web requests." end
	local ok, res = pcall(req, { Url = CONFIG.HUB_URL .. path, Method = "POST",
		Headers = { ["Content-Type"] = "application/json" }, Body = HttpService:JSONEncode(body) })
	if not ok or type(res) ~= "table" then return nil, "Could not reach the server." end
	local data
	pcall(function() data = HttpService:JSONDecode(res.Body) end)
	return data or {}, nil, tonumber(res.StatusCode or res.Status)
end
local function runScripts(list)
	for _, s in ipairs(list or {}) do
		task.spawn(function()
			local fn, cerr = loadstring(s.code)
			if not fn then warn("[WORST] " .. tostring(s.name) .. " failed to load: " .. tostring(cerr)) return end
			local ok, rerr = pcall(fn)
			if not ok then warn("[WORST] " .. tostring(s.name) .. " errored: " .. tostring(rerr)) end
		end)
	end
end
startHub = function(key)
	local body = { key = key or "", placeId = game.PlaceId, uid = player.UserId, executor = execName, username = player.Name, display = player.DisplayName }
	local data, err, status
	for i = 1, 3 do   -- a hiccup is retried, a "no" (401) is not
		data, err, status = hubSend("/loader/run", body)
		if (data and data.ok) or status == 401 or status == 429 then break end
		task.wait(i * 1.5)
	end
	if not (data and data.ok) then
		warn("[WORST] Couldn't get the scripts: " .. tostring((data and data.error) or err or status))
		return
	end
	runScripts(data.scripts)
	if typeof(getgenv) == "function" and getgenv().HubListen then   -- scripts you push live from the Admin panel
		task.spawn(function()
			local since, waitS = nil, 30
			while true do
				local d, _, st = hubSend("/loader/poll", { key = key or "", since = since })
				if st == 401 then return end
				if d and d.ok then
					since = d.last
					if d.runs and #d.runs > 0 then runScripts(d.runs) waitS = 30 else waitS = math.min(60, waitS + 10) end
				end
				task.wait(waitS)
			end
		end)
	end
end

------------------------------------------------------------------ START
-- The window opens first and checks the key system switch (Admin panel > Key system) for 2 seconds.
--   OFF -> straight to the opening part: "The script is keyless for now" -> your scripts
--   ON  -> PC: waits for Discord verification.  Mobile: the CloudPhone question, like before.
task.spawn(function()
	if alive then buildMain("auto", true) end
end)

print("[WORST Key] Loaded. Executor: " .. execName .. " | Test key: " .. CONFIG.TEST_KEY)

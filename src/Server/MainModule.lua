local BerserkerAntiCheat = {}

local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")

assert(RunService:IsServer(), "BerserkerAntiCheat: Server only.")

local _pairs = pairs
local _ipairs = ipairs
local _pcall = pcall
local _tostring = tostring
local _type = type
local _math_abs = math.abs
local _math_sqrt = math.sqrt
local _math_max = math.max
local _math_min = math.min
local _math_random = math.random
local _math_floor = math.floor
local _math_exp = math.exp
local _math_deg = math.deg
local _math_acos = math.acos
local _os_clock = os.clock
local _table_insert = table.insert
local _table_remove = table.remove
local _table_create = table.create
local _table_concat = table.concat

------------------------------------------------------------------------
-- UTILITY
------------------------------------------------------------------------
local U = {}

U.ts = _os_clock
U.clamp = function(v, a, b) return _math_max(a, _math_min(b, v)) end
U.lerp = function(a, b, t) return a + (b - a) * t end
U.expDecay = function(score, rate, dt) return score * _math_exp(-rate * dt) end

U.push = function(t, v, maxLen)
	_table_insert(t, v)
	if #t > maxLen then _table_remove(t, 1) end
end

U.mean = function(t)
	if #t == 0 then return 0 end
	local s = 0
	for i = 1, #t do s = s + t[i] end
	return s / #t
end

U.stddev = function(t)
	if #t < 2 then return 0 end
	local m = U.mean(t)
	local v = 0
	for i = 1, #t do v = v + (t[i] - m)^2 end
	return _math_sqrt(v / (#t - 1))
end

U.median = function(t)
	if #t == 0 then return 0 end
	local sorted = table.move(t, 1, #t, 1, {})
	table.sort(sorted)
	local mid = _math_floor(#sorted / 2)
	if #sorted % 2 == 0 then
		return (sorted[mid] + sorted[mid + 1]) / 2
	end
	return sorted[mid + 1]
end

U.hash = function(s)
	local h = 2166136261
	for i = 1, #s do
		h = (h ~ string.byte(s, i)) * 16777619
		h = h % 2^32
	end
	return h
end

U.token = function(len)
	local c = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
	local t = _table_create(len)
	for i = 1, len do
		t[i] = string.sub(c, _math_random(1, #c), _math_random(1, #c))
	end
	return _table_concat(t)
end

U.salt = function() return _math_floor(_os_clock() * 1000) % 99991 end

U.deepcopy = function(tbl)
	if _type(tbl) ~= "table" then return tbl end
	local copy = {}
	for k, v in _pairs(tbl) do copy[k] = U.deepcopy(v) end
	return copy
end

U.safeCall = function(fn, ...)
	local ok, err = _pcall(fn, ...)
	return ok, err
end

U.angleVec3 = function(a, b)
	local dot = U.clamp(a:Dot(b), -1, 1)
	return _math_deg(_math_acos(dot))
end

------------------------------------------------------------------------
-- CONFIG
------------------------------------------------------------------------
local CFG = {}
CFG._data = {
	Enabled = true,
	PerfMode = "balanced",
	TickRate = { low = 1/5, balanced = 1/10, aggressive = 1/20 },
	ServerAuthority = {
		Enabled = true,
		SnapbackEnabled = true,
		SnapbackThreshold = 12,
		SnapbackStrength = 0.6,
		MaxPositionCorrectionPerSec = 3,
		ReconcileInterval = 0.2,
		MaxClientSpeedTrust = 1.25,
	},
	Detection = {
		Movement = {
			Enabled = true,
			BaseMaxSpeed = 32,
			FlyThreshold = 0.5,
			NoclipThreshold = 3,
			TeleportThreshold = 55,
			AccelWindow = 0.18,
			AirtimeThreshold = 4.5,
			SlopeAngleMax = 70,
			DirectionChangeThreshold = 145,
			TweenVelocityStddevMax = 0.4,
			BaselineWindow = 60,
			BaselineMinSamples = 40,
		},
		Combat = {
			Enabled = true,
			BaseAimbotSnapAngle = 12,
			ReactionTimeMin = 0.075,
			HitProbabilityThreshold = 0.91,
			MultiSnapWindow = 0.08,
			TargetSwitchWindow = 0.12,
			TargetSwitchMax = 3,
			MicroAdjustStddevMin = 0.005,
			TriggerbotMinInterval = 0.06,
			BaselineReactionWindow = 30,
		},
		Physics = {
			Enabled = true,
			DivergenceThreshold = 7,
			OwnershipInterval = 4,
		},
		Networking = {
			Enabled = true,
			GlobalSpamLimit = 80,
			GlobalSpamWindow = 1,
			ReplayWindow = 6,
			PayloadSizeLimit = 3072,
			BurstWindow = 0.25,
			BurstThreshold = 12,
			RemoteSchemas = {},
		},
		ClientIntegrity = {
			Enabled = true,
			HeartbeatDriftThreshold = 0.07,
			FakeLatencyDelta = 0.22,
		},
		Behavioral = {
			Enabled = true,
			CameraAnomalyThreshold = 0.83,
			CameraAngularVelMax = 2800,
			InputBotStddevMax = 0.0012,
			MacroRepeatThreshold = 0.9,
		},
		RemoteValidation = {
			Enabled = true,
			ValidateDamage = true,
			ValidatePosition = true,
			ValidateAction = true,
			MaxDamagePerHit = 100,
			MaxRangeFromServer = 60,
		},
	},
	AI = {
		RiskMax = 1000,
		DecayRate = 0.012,
		DecayInterval = 15,
		ConfidenceDecay = 0.018,
		CrossAmplifyBase = 1.35,
		CategoryWeights = {
			SpeedHack = 1.2, FlyHack = 1.3, Noclip = 1.4,
			Teleport = 1.35, AccelAnomaly = 0.9, PathAnomaly = 0.85,
			DirectionAnomaly = 0.8, SlopeAnomaly = 0.75,
			Aimbot = 1.5, AimbotSmoothing = 1.3, SilentAim = 1.4,
			InhumanReaction = 1.2, BotReaction = 1.35, MultiTargetSnap = 1.3,
			TriggerbotPattern = 1.2, TargetSwitch = 0.9,
			PhysicsDivergence = 1.1, FakePhysicsOwnership = 1.5,
			RemoteSpam = 1.0, RemoteBurst = 1.1,
			PayloadAnomaly = 1.0, ReplayAttack = 1.4,
			InvalidDamage = 1.8, InvalidPosition = 1.6, InvalidAction = 1.5,
			HeartbeatDrift = 0.9, FakeLatency = 1.0, LagSwitch = 1.3,
			TimeDesync = 1.1, InputBot = 1.2, CameraAnomaly = 1.1,
			EnvironmentTamper = 2.0, HoneypotTrap = 2.0, ManualFlag = 1.0,
		},
		Escalation = {
			Observe = 0, Flag = 280, ShadowFlag = 480,
			SoftPunish = 680, HardPunish = 880,
		},
	},
	Security = {
		TokenLen = 40,
		TokenRotation = 25,
		SaltRotation = 60,
		GhostVarCount = 12,
		IntegrityCheckInterval = 8,
	},
	Analytics = {
		MaxLogs = 400,
		LogDedupeWindow = 2,
	},
	Punishment = {
		KickEnabled = true,
		ShadowBanEnabled = true,
		SoftDesyncEnabled = true,
		FakeLagEnabled = true,
		DelayMin = 3,
		DelayMax = 10,
	},
}

CFG.get = function(path)
	local node = CFG._data
	for _, s in _ipairs(string.split(path, ".")) do
		if _type(node) ~= "table" then return nil end
		node = node[s]
	end
	return node
end

CFG.init = function(userCfg)
	if _type(userCfg) ~= "table" then return end
	for k, v in _pairs(userCfg) do
		if _type(v) == "table" and _type(CFG._data[k]) == "table" then
			for k2, v2 in _pairs(v) do CFG._data[k][k2] = v2 end
		else
			CFG._data[k] = v
		end
	end
end

------------------------------------------------------------------------
-- EVENT BUS
------------------------------------------------------------------------
local EVBUS = {}
EVBUS._cb = {}

EVBUS.on = function(ev, fn)
	if not EVBUS._cb[ev] then EVBUS._cb[ev] = {} end
	_table_insert(EVBUS._cb[ev], fn)
end

EVBUS.fire = function(ev, ...)
	local cbs = EVBUS._cb[ev]
	if not cbs then return end
	for i = 1, #cbs do task.spawn(cbs[i], ...) end
end

------------------------------------------------------------------------
-- LOGGER
------------------------------------------------------------------------
local LOG = {}
LOG._store = {}
LOG._lastLog = {}
LOG._hooks = {}

LOG.write = function(pid, cat, detail, sev)
	local now = U.ts()
	local key = _tostring(pid) .. cat .. detail
	local last = LOG._lastLog[key]
	if last and (now - last) < (CFG.get("Analytics.LogDedupeWindow") or 2) then return end
	LOG._lastLog[key] = now
	if not LOG._store[pid] then LOG._store[pid] = {} end
	local entry = { pid = pid, cat = cat, detail = detail, sev = sev or 1, t = now }
	U.push(LOG._store[pid], entry, CFG.get("Analytics.MaxLogs") or 400)
	for i = 1, #LOG._hooks do task.spawn(LOG._hooks[i], entry) end
	EVBUS.fire("Log", entry)
end

LOG.get = function(pid) return LOG._store[pid] or {} end
LOG.clear = function(pid) LOG._store[pid] = nil end
LOG.hook = function(fn) _table_insert(LOG._hooks, fn) end

------------------------------------------------------------------------
-- ADAPTIVE BASELINE SYSTEM
-- Solves: false positives from lag, low FPS, and individual play styles
------------------------------------------------------------------------
local BASELINE = {}
BASELINE._profiles = {}

local function newBaseline()
	return {
		speed = { samples = {}, mean = 0, stddev = 0, settled = false },
		reactionTime = { samples = {}, mean = 0, stddev = 0, settled = false },
		aimAngularVel = { samples = {}, mean = 0, stddev = 0, settled = false },
		heartbeatInterval = { samples = {}, mean = 0, stddev = 0, settled = false },
		networkDelta = { samples = {}, mean = 0, stddev = 0, settled = false },
		sampleCount = 0,
		lastUpdate = U.ts(),
	}
end

BASELINE.get = function(pid)
	if not BASELINE._profiles[pid] then
		BASELINE._profiles[pid] = newBaseline()
	end
	return BASELINE._profiles[pid]
end

BASELINE.clear = function(pid) BASELINE._profiles[pid] = nil end

local BASELINE_MIN_SAMPLES = 35
local BASELINE_MAX_SAMPLES = 80
local BASELINE_SIGMA_TOLERANCE = 3.2

BASELINE.record = function(pid, metric, value)
	local bl = BASELINE.get(pid)
	local m = bl[metric]
	if not m then return end
	U.push(m.samples, value, BASELINE_MAX_SAMPLES)
	if #m.samples >= BASELINE_MIN_SAMPLES then
		m.mean = U.mean(m.samples)
		m.stddev = U.stddev(m.samples)
		m.settled = true
	end
	bl.sampleCount = bl.sampleCount + 1
end

BASELINE.isAnomaly = function(pid, metric, value, sigmaOverride)
	local bl = BASELINE._profiles[pid]
	if not bl then return false, 0 end
	local m = bl[metric]
	if not m or not m.settled or m.stddev < 0.0001 then return false, 0 end
	local sigma = (value - m.mean) / m.stddev
	local tolerance = sigmaOverride or BASELINE_SIGMA_TOLERANCE
	local isAnom = _math_abs(sigma) > tolerance
	return isAnom, _math_abs(sigma)
end

BASELINE.adaptiveThreshold = function(pid, metric, baseThreshold, multiplier)
	local bl = BASELINE._profiles[pid]
	if not bl then return baseThreshold end
	local m = bl[metric]
	if not m or not m.settled then return baseThreshold end
	local adaptedMax = m.mean + m.stddev * (multiplier or 4.0)
	return _math_max(baseThreshold, adaptedMax)
end

------------------------------------------------------------------------
-- SECURITY ENGINE
------------------------------------------------------------------------
local SEC = {}
SEC._tokens = {}
SEC._replay = {}
SEC._ghost = {}
SEC._ghostSnap = {}
SEC._salts = {}
SEC._honeypots = {}
SEC._dynamicTraps = {}
SEC._globalSalt = ""

SEC.init = function()
	local gc = CFG.get("Security.GhostVarCount") or 12
	for i = 1, gc do
		local k = "___" .. U.token(8) .. "_" .. i
		SEC._ghost[k] = U.token(20)
	end
	SEC._ghostSnap = U.deepcopy(SEC._ghost)
	SEC._globalSalt = U.token(16)
end

SEC.issueToken = function(pid)
	local salt = U.token(8)
	SEC._salts[pid] = salt
	local raw = _tostring(pid) .. salt .. SEC._globalSalt .. _tostring(U.salt())
	local token = U.token(CFG.get("Security.TokenLen") or 40) .. _tostring(U.hash(raw))
	SEC._tokens[pid] = { tok = token, issued = U.ts(), salt = salt }
	return token
end

SEC.validateToken = function(pid, tok)
	local s = SEC._tokens[pid]
	if not s then return false end
	if (U.ts() - s.issued) > (CFG.get("Security.TokenRotation") or 25) then
		SEC._tokens[pid] = nil
		return false
	end
	return s.tok == tok
end

SEC.checkReplay = function(pid, rid)
	local now = U.ts()
	local win = CFG.get("Detection.Networking.ReplayWindow") or 6
	if not SEC._replay[pid] then SEC._replay[pid] = {} end
	local seen = SEC._replay[pid]
	if seen[rid] and (now - seen[rid]) < win then return true end
	seen[rid] = now
	for k, ts in _pairs(seen) do
		if now - ts > win * 2 then seen[k] = nil end
	end
	return false
end

SEC.rotateSalt = function()
	SEC._globalSalt = U.token(16)
	for pid in _pairs(SEC._tokens) do SEC.issueToken(pid) end
end

SEC.ghostIntegrity = function()
	local tampered = {}
	for k, v in _pairs(SEC._ghostSnap) do
		if SEC._ghost[k] ~= v then _table_insert(tampered, k) end
	end
	return tampered
end

SEC.honeypotHit = function(pid, trapId)
	if not SEC._honeypots[pid] then SEC._honeypots[pid] = {} end
	SEC._honeypots[pid][trapId] = U.ts()
	LOG.write(pid, "Honeypot", "Trap:" .. _tostring(trapId), 10)
	EVBUS.fire("HoneypotTriggered", pid, trapId)
end

SEC.makeDynamicTrap = function(pid)
	local trapId = U.token(6)
	SEC._dynamicTraps[trapId] = { pid = pid, created = U.ts() }
	return trapId, function()
		SEC.honeypotHit(pid, trapId)
	end
end

------------------------------------------------------------------------
-- HOOK ENGINE
------------------------------------------------------------------------
local HOOK = {}
HOOK._registry = {}
HOOK._hashes = {}

HOOK.register = function(name, fn)
	HOOK._registry[name] = fn
	HOOK._hashes[name] = U.hash(_tostring(fn))
end

HOOK.checkIntegrity = function()
	local tampered = {}
	for name, fn in _pairs(HOOK._registry) do
		if U.hash(_tostring(fn)) ~= HOOK._hashes[name] then
			_table_insert(tampered, name)
		end
	end
	return tampered
end

HOOK.makeDecoy = function(name, pid)
	return function()
		LOG.write(pid or 0, "Decoy", "Called:" .. name, 10)
		AI.addEvidence(pid or 0, "EnvironmentTamper", 180, 0.98)
	end
end

HOOK.makeDecoyTable = function(name, pid)
	return setmetatable({}, {
		__index = function(_, k)
			LOG.write(pid or 0, "Decoy", "Read:" .. name .. "." .. _tostring(k), 10)
			AI.addEvidence(pid or 0, "EnvironmentTamper", 140, 0.97)
		end,
		__newindex = function(_, k)
			LOG.write(pid or 0, "Decoy", "Write:" .. name .. "." .. _tostring(k), 10)
			AI.addEvidence(pid or 0, "EnvironmentTamper", 180, 0.99)
		end,
		__call = function()
			LOG.write(pid or 0, "Decoy", "Call:" .. name, 10)
			AI.addEvidence(pid or 0, "EnvironmentTamper", 200, 0.99)
		end,
	})
end

------------------------------------------------------------------------
-- AI ENGINE
------------------------------------------------------------------------
AI = {}
AI._profiles = {}

local function newAIProfile(pid)
	return {
		pid = pid, risk = 0, confidence = 0, state = "Observe",
		history = {}, catScores = {}, temporal = {}, stabilizer = {},
		crossCount = 0, sessionStart = U.ts(), lastDecay = U.ts(),
	}
end

AI.profile = function(pid)
	if not AI._profiles[pid] then AI._profiles[pid] = newAIProfile(pid) end
	return AI._profiles[pid]
end

AI.remove = function(pid) AI._profiles[pid] = nil end

AI.addEvidence = function(pid, cat, weight, conf)
	local p = AI.profile(pid)
	local weights = CFG._data.AI.CategoryWeights
	local w = (weights[cat] or 1.0) * weight
	local decay = CFG.get("AI.ConfidenceDecay") or 0.018
	local oldConf = p.confidence
	p.confidence = U.clamp(oldConf * (1 - decay) + conf * 0.3, 0, 1)
	local stabilizedConf = U.lerp(oldConf, p.confidence, 0.5)
	p.catScores[cat] = (p.catScores[cat] or 0) + w
	local catCount = 0
	for _ in _pairs(p.catScores) do catCount = catCount + 1 end
	p.crossCount = catCount
	local ampBase = CFG.get("AI.CrossAmplifyBase") or 1.35
	local amplifier = _math_max(1, ampBase ^ (catCount - 1) * 0.3 + 0.7)
	local scaledW = w * stabilizedConf * amplifier
	p.risk = U.clamp(p.risk + scaledW, 0, CFG.get("AI.RiskMax") or 1000)
	local now = U.ts()
	U.push(p.history, { t = now, cat = cat, w = w, conf = conf, snap = p.risk }, 200)
	U.push(p.temporal, { t = now, cat = cat, w = w }, 100)
	local tWindow = 8
	for i = #p.temporal, 1, -1 do
		if now - p.temporal[i].t > tWindow then _table_remove(p.temporal, i) end
	end
	U.push(p.stabilizer, p.risk, 12)
	AI._updateEscalation(pid)
end

AI._updateEscalation = function(pid)
	local p = AI._profiles[pid]
	if not p then return end
	local stableRisk = U.mean(p.stabilizer)
	local esc = CFG._data.AI.Escalation
	if stableRisk >= esc.HardPunish then p.state = "HardPunish"
	elseif stableRisk >= esc.SoftPunish then p.state = "SoftPunish"
	elseif stableRisk >= esc.ShadowFlag then p.state = "ShadowFlag"
	elseif stableRisk >= esc.Flag then p.state = "Flag"
	else p.state = "Observe" end
end

AI.decay = function(pid, dt)
	local p = AI._profiles[pid]
	if not p then return end
	p.risk = U.clamp(U.expDecay(p.risk, CFG.get("AI.DecayRate") or 0.012, dt), 0, CFG.get("AI.RiskMax") or 1000)
	AI._updateEscalation(pid)
	p.lastDecay = U.ts()
end

------------------------------------------------------------------------
-- NETWORKING ENGINE
------------------------------------------------------------------------
local NET = {}
NET._timestamps = {}
NET._burst = {}

NET.record = function(pid, remote)
	local now = U.ts()
	if not NET._timestamps[pid] then
		NET._timestamps[pid] = {}
		NET._burst[pid] = {}
	end
	if not NET._timestamps[pid][remote] then NET._timestamps[pid][remote] = {} end
	if not NET._burst[pid][remote] then NET._burst[pid][remote] = {} end
	_table_insert(NET._timestamps[pid][remote], now)
	_table_insert(NET._burst[pid][remote], now)
	local globalWin = CFG.get("Detection.Networking.GlobalSpamWindow") or 1
	local globalLim = CFG.get("Detection.Networking.GlobalSpamLimit") or 80
	local filtered = {}
	for _, ts in _ipairs(NET._timestamps[pid][remote]) do
		if now - ts <= globalWin then _table_insert(filtered, ts) end
	end
	NET._timestamps[pid][remote] = filtered
	local limit = globalLim
	local isSpam = #filtered > limit
	local burstWin = CFG.get("Detection.Networking.BurstWindow") or 0.25
	local burstThresh = CFG.get("Detection.Networking.BurstThreshold") or 12
	local burstFiltered = {}
	for _, ts in _ipairs(NET._burst[pid][remote]) do
		if now - ts <= burstWin then _table_insert(burstFiltered, ts) end
	end
	NET._burst[pid][remote] = burstFiltered
	local isBurst = #burstFiltered > burstThresh
	return isSpam, isBurst
end

NET.validatePayload = function(payload)
	if _type(payload) ~= "table" and _type(payload) ~= "string" and _type(payload) ~= "number" then
		return false, "InvalidType"
	end
	local ok, encoded = _pcall(HttpService.JSONEncode, HttpService, payload)
	if not ok then return false, "JSONFail" end
	if #encoded > (CFG.get("Detection.Networking.PayloadSizeLimit") or 3072) then
		return false, "OversizedPayload"
	end
	return true, nil
end

NET.clear = function(pid)
	NET._timestamps[pid] = nil
	NET._burst[pid] = nil
end

------------------------------------------------------------------------
-- REMOTE VALIDATION ENGINE
-- Solves: "nunca confiar no client" — server validates all game logic
------------------------------------------------------------------------
local REMOTEVAL = {}
REMOTEVAL._schemas = {}
REMOTEVAL._validators = {}

REMOTEVAL.registerSchema = function(remoteName, schema)
	REMOTEVAL._schemas[remoteName] = schema
end

REMOTEVAL.registerValidator = function(remoteName, fn)
	REMOTEVAL._validators[remoteName] = fn
end

REMOTEVAL.validateDamage = function(player, targetPlayer, damage, weaponName, hitPosition)
	if not CFG.get("Detection.RemoteValidation.ValidateDamage") then return true end
	local pid = player.UserId
	local maxDmg = CFG.get("Detection.RemoteValidation.MaxDamagePerHit") or 100
	if _type(damage) ~= "number" or damage <= 0 or damage > maxDmg then
		AI.addEvidence(pid, "InvalidDamage", 120, 0.95)
		LOG.write(pid, "RemoteVal", "InvalidDamage=" .. _tostring(damage), 9)
		return false
	end
	local attackerChar = player.Character
	if not attackerChar or not targetPlayer.Character then return false end
	local attackerHRP = attackerChar:FindFirstChild("HumanoidRootPart")
	local targetHRP = targetPlayer.Character:FindFirstChild("HumanoidRootPart")
	if not attackerHRP or not targetHRP then return false end
	local serverDist = (attackerHRP.Position - targetHRP.Position).Magnitude
	local maxRange = CFG.get("Detection.RemoteValidation.MaxRangeFromServer") or 60
	if serverDist > maxRange then
		AI.addEvidence(pid, "InvalidPosition", 100, 0.93)
		LOG.write(pid, "RemoteVal", "OutOfRangeDmg dist=" .. _math_floor(serverDist), 9)
		return false
	end
	if _type(hitPosition) == "userdata" then
		local hitDist = (attackerHRP.Position - hitPosition).Magnitude
		if hitDist > maxRange * 1.2 then
			AI.addEvidence(pid, "InvalidPosition", 80, 0.90)
			LOG.write(pid, "RemoteVal", "SuspiciousHitPos dist=" .. _math_floor(hitDist), 8)
			return false
		end
	end
	return true
end

REMOTEVAL.validatePosition = function(player, claimedPosition)
	if not CFG.get("Detection.RemoteValidation.ValidatePosition") then return true end
	local pid = player.UserId
	local char = player.Character
	if not char then return false end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if not hrp then return false end
	if _type(claimedPosition) ~= "userdata" then
		AI.addEvidence(pid, "InvalidPosition", 90, 0.92)
		return false
	end
	local serverPos = hrp.Position
	local clientPos = claimedPosition
	local delta = (serverPos - clientPos).Magnitude
	local maxDelta = 20
	if delta > maxDelta then
		AI.addEvidence(pid, "InvalidPosition", 70, 0.85)
		LOG.write(pid, "RemoteVal", "PosDelta=" .. _math_floor(delta), 7)
		return false
	end
	return true
end

REMOTEVAL.validateAction = function(player, actionName, actionData)
	if not CFG.get("Detection.RemoteValidation.ValidateAction") then return true end
	local pid = player.UserId
	local schema = REMOTEVAL._schemas[actionName]
	if schema then
		for field, expectedType in _pairs(schema) do
			if _type(actionData) ~= "table" or _type(actionData[field]) ~= expectedType then
				AI.addEvidence(pid, "InvalidAction", 85, 0.91)
				LOG.write(pid, "RemoteVal", "SchemaFail=" .. actionName .. "." .. field, 8)
				return false
			end
		end
	end
	local customValidator = REMOTEVAL._validators[actionName]
	if customValidator then
		local ok, result = _pcall(customValidator, player, actionData)
		if not ok or result == false then
			AI.addEvidence(pid, "InvalidAction", 90, 0.92)
			LOG.write(pid, "RemoteVal", "ValidationFail=" .. actionName, 8)
			return false
		end
	end
	return true
end

------------------------------------------------------------------------
-- SERVER AUTHORITY ENGINE
-- Solves: client-side movement trust — server reconciles and corrects
------------------------------------------------------------------------
local SERVERAUTH = {}
SERVERAUTH._playerState = {}
SERVERAUTH._correctionCount = {}

local function saState(pid)
	if not SERVERAUTH._playerState[pid] then
		SERVERAUTH._playerState[pid] = {
			lastValidatedPos = nil,
			lastValidatedTime = U.ts(),
			correctionsSent = 0,
			velocityHistory = {},
			serverSpeedMean = 0,
		}
	end
	return SERVERAUTH._playerState[pid]
end

SERVERAUTH.clear = function(pid) SERVERAUTH._playerState[pid] = nil end

SERVERAUTH.reconcile = function(player)
	if not CFG.get("ServerAuthority.Enabled") then return end
	local char = player.Character
	if not char then return end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hrp or not hum then return end
	local pid = player.UserId
	local st = saState(pid)
	local now = U.ts()
	local pos = hrp.Position
	local vel = hrp.Velocity

	U.push(st.velocityHistory, vel.Magnitude, 30)
	st.serverSpeedMean = U.mean(st.velocityHistory)

	if st.lastValidatedPos then
		local dt = now - st.lastValidatedTime
		if dt <= 0 then return end
		local dist = (pos - st.lastValidatedPos).Magnitude
		local impliedSpeed = dist / dt
		local maxTrust = CFG.get("ServerAuthority.MaxClientSpeedTrust") or 1.25
		local adaptedMaxSpeed = BASELINE.adaptiveThreshold(pid, "speed", CFG.get("Detection.Movement.BaseMaxSpeed") or 32, 3.5)
		local authorityMaxSpeed = adaptedMaxSpeed * maxTrust
		if impliedSpeed > authorityMaxSpeed * 1.5 and dt < 0.3 then
			local snapThr = CFG.get("ServerAuthority.SnapbackThreshold") or 12
			local snapStr = CFG.get("ServerAuthority.SnapbackStrength") or 0.6
			if dist > snapThr and CFG.get("ServerAuthority.SnapbackEnabled") then
				local correctedPos = st.lastValidatedPos:Lerp(pos, U.clamp(1 - snapStr, 0.1, 0.9))
				local ok = _pcall(function()
					hrp.CFrame = CFrame.new(correctedPos)
				end)
				if ok then
					st.correctionsSent = (st.correctionsSent or 0) + 1
					LOG.write(pid, "ServerAuth", "Snapback dist=" .. _math_floor(dist), 7)
					EVBUS.fire("PositionCorrected", player, correctedPos, pos)
				end
				st.lastValidatedPos = correctedPos
				st.lastValidatedTime = now
				return
			end
		end
	end

	local floorRay = workspace:Raycast(pos, Vector3.new(0, -5, 0))
	local isGrounded = floorRay ~= nil
	if isGrounded or vel.Magnitude < 1 then
		st.lastValidatedPos = pos
		st.lastValidatedTime = now
	end
end

SERVERAUTH.clampVelocity = function(player)
	if not CFG.get("ServerAuthority.Enabled") then return end
	local char = player.Character
	if not char then return end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if not hrp then return end
	local pid = player.UserId
	local vel = hrp.Velocity
	local adaptedMaxSpeed = BASELINE.adaptiveThreshold(pid, "speed", CFG.get("Detection.Movement.BaseMaxSpeed") or 32, 4.0)
	local maxTrust = CFG.get("ServerAuthority.MaxClientSpeedTrust") or 1.25
	local hardLimit = adaptedMaxSpeed * maxTrust * 1.8
	if vel.Magnitude > hardLimit then
		local ok = _pcall(function()
			hrp.AssemblyLinearVelocity = vel.Unit * hardLimit
		end)
		if ok then
			LOG.write(pid, "ServerAuth", "VelocityClamp=" .. _math_floor(vel.Magnitude), 6)
		end
	end
end

------------------------------------------------------------------------
-- DETECTION ENGINE (separated tick buckets)
------------------------------------------------------------------------
local DET = {}
DET._pstate = {}

local function pstate(pid)
	if not DET._pstate[pid] then
		DET._pstate[pid] = {
			lastPos = nil, lastVel = Vector3.zero, lastDir = nil,
			lastUpdate = U.ts(), airTime = 0,
			speedHist = {}, posHist = {}, tweenVelHist = {},
			hbHist = {}, hbSig = {}, lastHb = U.ts(),
			netDeltas = {}, timeSigHist = {},
			camHist = {}, aimHist = {},
			hitHist = {}, reactionTimes = {}, triggerTimes = {}, targetHist = {},
			inputPat = {},
		}
	end
	return DET._pstate[pid]
end

DET.clear = function(pid) DET._pstate[pid] = nil end

------------------------------------------------------------------------
-- MOVEMENT (runs on movement tick)
------------------------------------------------------------------------
DET.movement = function(pid, character)
	if not character then return end
	local hrp = character:FindFirstChild("HumanoidRootPart")
	local hum = character:FindFirstChildOfClass("Humanoid")
	if not hrp or not hum then return end
	local st = pstate(pid)
	local now = U.ts()
	local dt = now - st.lastUpdate
	if dt <= 0 or dt > 2 then
		st.lastPos = hrp.Position
		st.lastVel = hrp.Velocity
		st.lastUpdate = now
		return
	end
	local pos = hrp.Position
	local vel = hrp.Velocity
	local cfg = CFG._data.Detection.Movement
	local adaptedMaxSpeed = BASELINE.adaptiveThreshold(pid, "speed", cfg.BaseMaxSpeed, 4.0)

	if st.lastPos then
		local delta = pos - st.lastPos
		local dist = delta.Magnitude
		local speed = dist / dt

		BASELINE.record(pid, "speed", speed)
		U.push(st.speedHist, speed, 40)

		local isSpeedAnom, sigmaDist = BASELINE.isAnomaly(pid, "speed", speed, 4.5)
		if speed > adaptedMaxSpeed * 1.9 and dt < 0.45 then
			if isSpeedAnom or not BASELINE._profiles[pid] or not BASELINE._profiles[pid].speed.settled then
				local conf = U.clamp((speed - adaptedMaxSpeed) / (adaptedMaxSpeed * 1.5), 0.3, 1)
				AI.addEvidence(pid, "SpeedHack", 45 * conf, conf * 0.88)
				LOG.write(pid, "Movement", "Speed=" .. _math_floor(speed), 5)
			end
		end

		local speedStdDev = U.stddev(st.speedHist)
		if speedStdDev < cfg.TweenVelocityStddevMax and #st.speedHist > 20 and speed > adaptedMaxSpeed * 0.9 then
			AI.addEvidence(pid, "SpeedHack", 30, 0.70)
		end

		if dist > cfg.TeleportThreshold and dt < 0.18 then
			AI.addEvidence(pid, "Teleport", 110, 0.94)
			LOG.write(pid, "Movement", "TeleportDist=" .. _math_floor(dist), 8)
		end

		local accel = (vel - st.lastVel).Magnitude / dt
		if accel > 220 and dt < cfg.AccelWindow then
			local isAccelAnom = BASELINE.isAnomaly(pid, "speed", accel, 5.0)
			if isAccelAnom then
				AI.addEvidence(pid, "AccelAnomaly", 30, 0.70)
			end
		end

		if st.lastDir and delta.Magnitude > 0.5 then
			local currDir = delta.Unit
			local angle = U.angleVec3(st.lastDir, currDir)
			if angle > cfg.DirectionChangeThreshold and speed > adaptedMaxSpeed * 0.6 then
				AI.addEvidence(pid, "DirectionAnomaly", 28, 0.66)
			end
			st.lastDir = currDir
		elseif delta.Magnitude > 0.1 then
			st.lastDir = delta.Unit
		end

		local ray = workspace:Raycast(pos, Vector3.new(0, -4.5, 0))
		local grounded = ray ~= nil

		if ray then
			local slope = _math_deg(_math_acos(U.clamp(ray.Normal.Y, -1, 1)))
			if slope > cfg.SlopeAngleMax and speed > adaptedMaxSpeed * 0.5 then
				AI.addEvidence(pid, "SlopeAnomaly", 26, 0.64)
			end
		end

		if not grounded then
			st.airTime = st.airTime + dt
		else
			if st.airTime > cfg.AirtimeThreshold then
				AI.addEvidence(pid, "FlyHack", 72, 0.85)
				LOG.write(pid, "Movement", "AirTime=" .. _math_floor(st.airTime * 10) / 10, 7)
			end
			st.airTime = 0
		end

		if vel.Y > 0.5 and not grounded and hum.FloorMaterial == Enum.Material.Air and st.airTime > 0.8 then
			AI.addEvidence(pid, "FlyHack", 25, 0.66)
		end

		if dist > cfg.NoclipThreshold and not grounded then
			local wallRay = workspace:Raycast(st.lastPos, delta.Unit * dist)
			if wallRay then
				AI.addEvidence(pid, "Noclip", 95, 0.91)
				LOG.write(pid, "Movement", "Noclip", 9)
			end
		end

		U.push(st.posHist, { p = pos, t = now }, 25)
		if #st.posHist >= 6 then
			local ph = st.posHist
			local predictedStep = (ph[#ph].p - ph[#ph - 1].p).Magnitude
			local actualStep = (pos - ph[#ph].p).Magnitude
			if predictedStep > 0.5 and actualStep > predictedStep * 4.5 then
				AI.addEvidence(pid, "PathAnomaly", 30, 0.68)
			end
		end

		U.push(st.tweenVelHist, vel.Magnitude, 20)
		if #st.tweenVelHist >= 15 then
			local tvStd = U.stddev(st.tweenVelHist)
			if tvStd < 0.15 and U.mean(st.tweenVelHist) > adaptedMaxSpeed * 0.7 then
				AI.addEvidence(pid, "SpeedHack", 35, 0.72)
			end
		end
	end

	st.lastPos = pos
	st.lastVel = vel
	st.lastUpdate = now
end

------------------------------------------------------------------------
-- COMBAT (runs on combat tick, called manually from gun system)
------------------------------------------------------------------------
DET.combat = {}

DET.combat.aim = function(pid, lookVec)
	local st = pstate(pid)
	local now = U.ts()
	U.push(st.aimHist, { d = lookVec, t = now }, 80)
	local cfg = CFG._data.Detection.Combat
	local n = #st.aimHist
	if n < 3 then return end
	local prev = st.aimHist[n - 1]
	local curr = st.aimHist[n]
	local dt = curr.t - prev.t
	if dt <= 0 then return end
	local angle = U.angleVec3(prev.d, curr.d)
	local adaptedSnapAngle = BASELINE.adaptiveThreshold(pid, "aimAngularVel", cfg.BaseAimbotSnapAngle, 4.0)
	BASELINE.record(pid, "aimAngularVel", angle / dt)
	if angle > adaptedSnapAngle and dt < 0.045 then
		local isAnom, sigma = BASELINE.isAnomaly(pid, "aimAngularVel", angle / dt, 4.0)
		if isAnom or not BASELINE._profiles[pid] or not BASELINE._profiles[pid].aimAngularVel.settled then
			local conf = U.clamp(angle / (adaptedSnapAngle * 3), 0.5, 1)
			AI.addEvidence(pid, "Aimbot", 55 * conf, conf * 0.87)
			LOG.write(pid, "Combat", "AimSnap=" .. _math_floor(angle) .. " sigma=" .. _math_floor((sigma or 0) * 10) / 10, 7)
		end
	end
	if n >= 12 then
		local angles = {}
		for i = n - 10, n - 1 do
			if st.aimHist[i] and st.aimHist[i + 1] then
				local a = st.aimHist[i]; local b = st.aimHist[i + 1]
				_table_insert(angles, U.angleVec3(a.d, b.d))
			end
		end
		local std = U.stddev(angles)
		if std < cfg.MicroAdjustStddevMin and #angles > 6 then
			AI.addEvidence(pid, "AimbotSmoothing", 45, 0.78)
		end
	end
end

DET.combat.hit = function(pid, targetPid, hitPart)
	local st = pstate(pid)
	local now = U.ts()
	U.push(st.hitHist, { tgt = targetPid, part = hitPart, t = now }, 60)
	U.push(st.targetHist, { tgt = targetPid, t = now }, 40)
	local cfg = CFG._data.Detection.Combat
	local recentTargets = {}
	local recentHits = 0
	for i = #st.targetHist, 1, -1 do
		local e = st.targetHist[i]
		if now - e.t < cfg.MultiSnapWindow then
			recentHits = recentHits + 1
			recentTargets[e.tgt] = true
		else break end
	end
	local tgtCount = 0
	for _ in _pairs(recentTargets) do tgtCount = tgtCount + 1 end
	if tgtCount > 2 and recentHits > 3 then
		AI.addEvidence(pid, "MultiTargetSnap", 72, 0.86)
	end
	local switchCount = 0
	local lastTgt = nil
	for i = #st.targetHist, _math_max(1, #st.targetHist - 20), -1 do
		local e = st.targetHist[i]
		if now - e.t < cfg.TargetSwitchWindow then
			if lastTgt and lastTgt ~= e.tgt then switchCount = switchCount + 1 end
			lastTgt = e.tgt
		end
	end
	if switchCount > cfg.TargetSwitchMax then
		AI.addEvidence(pid, "TargetSwitch", 32, 0.70)
	end
	local heads = 0
	for i = 1, #st.hitHist do
		if st.hitHist[i].part == "Head" then heads = heads + 1 end
	end
	if #st.hitHist > 12 then
		local headRatio = heads / #st.hitHist
		if headRatio > cfg.HitProbabilityThreshold then
			AI.addEvidence(pid, "SilentAim", 62, 0.85)
			LOG.write(pid, "Combat", "HeadRatio=" .. _math_floor(headRatio * 100) .. "%", 8)
		end
	end
end

DET.combat.reaction = function(pid, dt)
	local st = pstate(pid)
	local cfg = CFG._data.Detection.Combat
	BASELINE.record(pid, "reactionTime", dt)
	U.push(st.reactionTimes, dt, 25)
	local adaptedMinReaction = _math_min(cfg.ReactionTimeMin, BASELINE.adaptiveThreshold(pid, "reactionTime", cfg.ReactionTimeMin, -3.0))
	local isAnom, sigma = BASELINE.isAnomaly(pid, "reactionTime", dt, -3.5)
	if dt < cfg.ReactionTimeMin and (isAnom or not BASELINE._profiles[pid] or not BASELINE._profiles[pid].reactionTime.settled) then
		AI.addEvidence(pid, "InhumanReaction", 52, 0.80)
	end
	if #st.reactionTimes >= 12 then
		local std = U.stddev(st.reactionTimes)
		if std < 0.004 then
			AI.addEvidence(pid, "BotReaction", 82, 0.92)
		end
	end
	local now = U.ts()
	U.push(st.triggerTimes, now, 30)
	if #st.triggerTimes >= 10 then
		local intervals = {}
		for i = 2, #st.triggerTimes do
			_table_insert(intervals, st.triggerTimes[i] - st.triggerTimes[i - 1])
		end
		local iStd = U.stddev(intervals)
		local iMean = U.mean(intervals)
		if iStd < 0.003 and iMean < cfg.TriggerbotMinInterval then
			AI.addEvidence(pid, "TriggerbotPattern", 68, 0.87)
			LOG.write(pid, "Combat", "Triggerbot=" .. _math_floor(iMean * 1000) .. "ms", 8)
		end
	end
end

------------------------------------------------------------------------
-- PHYSICS (runs on physics tick)
------------------------------------------------------------------------
DET.physics = {}

DET.physics.ownership = function(pid, character)
	if not character then return end
	local hrp = character:FindFirstChild("HumanoidRootPart")
	if not hrp then return end
	local ok, owner = _pcall(function() return hrp:GetNetworkOwner() end)
	if not ok then return end
	local player = Players:GetPlayerByUserId(pid)
	if owner ~= player then
		AI.addEvidence(pid, "FakePhysicsOwnership", 140, 0.94)
		LOG.write(pid, "Physics", "OwnershipMismatch", 9)
	end
end

DET.physics.divergence = function(pid, clientPos, serverPos)
	local div = (clientPos - serverPos).Magnitude
	local thr = CFG.get("Detection.Physics.DivergenceThreshold") or 7
	if div > thr then
		local conf = U.clamp(div / (thr * 4), 0.3, 1)
		AI.addEvidence(pid, "PhysicsDivergence", 52 * conf, conf * 0.85)
		LOG.write(pid, "Physics", "Div=" .. _math_floor(div), 6)
	end
end

------------------------------------------------------------------------
-- CLIENT INTEGRITY (runs on integrity tick)
------------------------------------------------------------------------
DET.integrity = {}

DET.integrity.heartbeat = function(pid)
	local st = pstate(pid)
	local now = U.ts()
	local dt = now - st.lastHb
	st.lastHb = now
	BASELINE.record(pid, "heartbeatInterval", dt)
	U.push(st.hbHist, dt, 80)
	U.push(st.hbSig, dt * 1000, 20)
	local std = U.stddev(st.hbHist)
	local thr = CFG.get("Detection.ClientIntegrity.HeartbeatDriftThreshold") or 0.07
	local adaptedThr = BASELINE.adaptiveThreshold(pid, "heartbeatInterval", thr, 5.0)
	if std > adaptedThr and #st.hbHist > 20 then
		AI.addEvidence(pid, "HeartbeatDrift", 26, 0.68)
	end
	if #st.hbSig >= 15 then
		if U.stddev(st.hbSig) < 0.08 then
			AI.addEvidence(pid, "HeartbeatDrift", 38, 0.74)
		end
	end
end

DET.integrity.networkTime = function(pid, clientTime)
	local st = pstate(pid)
	local serverTime = U.ts()
	local delta = _math_abs(serverTime - clientTime)
	local cfg = CFG._data.Detection.ClientIntegrity
	BASELINE.record(pid, "networkDelta", delta)
	U.push(st.netDeltas, delta, 40)
	local adaptedLatencyThr = BASELINE.adaptiveThreshold(pid, "networkDelta", cfg.FakeLatencyDelta, 4.5)
	if delta > adaptedLatencyThr then
		local isAnom = BASELINE.isAnomaly(pid, "networkDelta", delta, 4.0)
		if isAnom then
			AI.addEvidence(pid, "FakeLatency", 35, 0.72)
		end
	end
	local std = U.stddev(st.netDeltas)
	if std < 0.0008 and #st.netDeltas > 12 then
		AI.addEvidence(pid, "LagSwitch", 75, 0.85)
		LOG.write(pid, "Network", "LagSwitch", 8)
	end
	U.push(st.timeSigHist, delta, 30)
	if #st.timeSigHist >= 20 then
		local tsMean = U.mean(st.timeSigHist)
		local tsStd = U.stddev(st.timeSigHist)
		if tsStd < 0.001 and tsMean > cfg.FakeLatencyDelta * 0.5 then
			AI.addEvidence(pid, "TimeDesync", 42, 0.77)
		end
	end
end

------------------------------------------------------------------------
-- BEHAVIORAL (runs on behavioral tick)
------------------------------------------------------------------------
DET.behavioral = {}

DET.behavioral.camera = function(pid, camDir)
	local st = pstate(pid)
	local now = U.ts()
	U.push(st.camHist, { d = camDir, t = now }, 60)
	local n = #st.camHist
	if n < 3 then return end
	local prev = st.camHist[n - 1]
	local curr = st.camHist[n]
	local dt = curr.t - prev.t
	if dt <= 0 then return end
	local angle = U.angleVec3(curr.d, prev.d)
	local angVel = angle / dt
	local maxAngVel = CFG.get("Detection.Behavioral.CameraAngularVelMax") or 2800
	local anomThresh = CFG.get("Detection.Behavioral.CameraAnomalyThreshold") or 0.83
	if angVel > maxAngVel then
		local conf = U.clamp(angVel / (maxAngVel * 2), 0, 1)
		if conf > anomThresh then
			AI.addEvidence(pid, "CameraAnomaly", 40 * conf, conf * 0.82)
		end
	end
	if n >= 20 then
		local angVels = {}
		for i = n - 18, n - 1 do
			if st.camHist[i] and st.camHist[i+1] then
				local a = st.camHist[i]; local b = st.camHist[i+1]
				local ddt = b.t - a.t
				if ddt > 0 then
					_table_insert(angVels, U.angleVec3(b.d, a.d) / ddt)
				end
			end
		end
		if U.stddev(angVels) < 0.5 and #angVels > 10 then
			AI.addEvidence(pid, "CameraAnomaly", 33, 0.72)
		end
	end
end

DET.behavioral.input = function(pid, inputType, value)
	local st = pstate(pid)
	if not st.inputPat[inputType] then st.inputPat[inputType] = {} end
	U.push(st.inputPat[inputType], value, 120)
	local vals = st.inputPat[inputType]
	if #vals < 25 then return end
	local std = U.stddev(vals)
	local botStdMax = CFG.get("Detection.Behavioral.InputBotStddevMax") or 0.0012
	if std < botStdMax then
		AI.addEvidence(pid, "InputBot", 62, 0.83)
		LOG.write(pid, "Behavioral", "BotInput=" .. inputType, 7)
	end
	local repeats = 0
	for i = 2, #vals do
		if _math_abs(vals[i] - vals[i-1]) < 0.0001 then repeats = repeats + 1 end
	end
	if (repeats / (#vals - 1)) > (CFG.get("Detection.Behavioral.MacroRepeatThreshold") or 0.9) then
		AI.addEvidence(pid, "InputBot", 78, 0.89)
	end
end

------------------------------------------------------------------------
-- PUNISHMENT
------------------------------------------------------------------------
local PUNISH = {}
PUNISH._shadowBanned = {}
PUNISH._fakeLagged = {}
PUNISH._softDesynced = {}

PUNISH.kick = function(player)
	if not CFG.get("Punishment.KickEnabled") then return end
	local dMin = CFG.get("Punishment.DelayMin") or 3
	local dMax = CFG.get("Punishment.DelayMax") or 10
	task.delay(dMin + _math_random() * (dMax - dMin), function()
		if player and player.Parent then
			player:Kick("You have been removed from this experience.")
		end
	end)
end

PUNISH.shadowBan = function(player)
	if not CFG.get("Punishment.ShadowBanEnabled") then return end
	PUNISH._shadowBanned[player.UserId] = true
	LOG.write(player.UserId, "Punishment", "ShadowBan", 10)
end

PUNISH.fakeLag = function(player)
	if not CFG.get("Punishment.FakeLagEnabled") then return end
	PUNISH._fakeLagged[player.UserId] = true
end

PUNISH.softDesync = function(player)
	if not CFG.get("Punishment.SoftDesyncEnabled") then return end
	PUNISH._softDesynced[player.UserId] = true
	LOG.write(player.UserId, "Punishment", "SoftDesync", 7)
end

PUNISH.evaluate = function(player)
	local pid = player.UserId
	local p = AI.profile(pid)
	if p.state == "HardPunish" then
		LOG.write(pid, "Punishment", "Hard risk=" .. _math_floor(p.risk), 10)
		PUNISH.kick(player)
		EVBUS.fire("HardPunish", player, p)
	elseif p.state == "SoftPunish" then
		LOG.write(pid, "Punishment", "Soft risk=" .. _math_floor(p.risk), 8)
		PUNISH.softDesync(player)
		PUNISH.fakeLag(player)
		EVBUS.fire("SoftPunish", player, p)
	elseif p.state == "ShadowFlag" then
		LOG.write(pid, "Punishment", "Shadow risk=" .. _math_floor(p.risk), 6)
		PUNISH.shadowBan(player)
		EVBUS.fire("ShadowFlag", player, p)
	elseif p.state == "Flag" then
		EVBUS.fire("Flag", player, p)
	end
end

PUNISH.isShadowBanned = function(pid) return PUNISH._shadowBanned[pid] == true end
PUNISH.isFakeLagged = function(pid) return PUNISH._fakeLagged[pid] == true end
PUNISH.isSoftDesynced = function(pid) return PUNISH._softDesynced[pid] == true end

------------------------------------------------------------------------
-- WATCHDOG
------------------------------------------------------------------------
local WATCH = {}
WATCH._failures = {}
WATCH._restarts = {}

WATCH.record = function(sys, err)
	WATCH._failures[sys] = (WATCH._failures[sys] or 0) + 1
	LOG.write(0, "Watchdog", sys .. " err:" .. _tostring(err), 9)
end

WATCH.shouldRestart = function(sys) return (WATCH._failures[sys] or 0) >= 3 end
WATCH.reset = function(sys)
	WATCH._failures[sys] = 0
	WATCH._restarts[sys] = (WATCH._restarts[sys] or 0) + 1
end

WATCH.health = function()
	local report = {}
	for _, s in _ipairs({"Movement","Combat","Physics","Integrity","Behavioral","Networking","Security","ServerAuth"}) do
		report[s] = {
			failures = WATCH._failures[s] or 0,
			restarts = WATCH._restarts[s] or 0,
			healthy = (WATCH._failures[s] or 0) < 3,
		}
	end
	return report
end

------------------------------------------------------------------------
-- CORE ENGINE — separated tick buckets
------------------------------------------------------------------------
local CORE = {}
CORE._running = false
CORE._conns = {}

CORE.init = function(config)
	CFG.init(config)
	SEC.init()
	HOOK.register("workspace.FindFirstChild", workspace.FindFirstChild)
	HOOK.register("game.GetService", game.GetService)
	HOOK.register("Players.GetPlayers", Players.GetPlayers)
end

CORE.start = function()
	if CORE._running then return end
	CORE._running = true

	local perfMode = CFG.get("PerfMode") or "balanced"
	local baseRate = CFG._data.TickRate[perfMode] or CFG._data.TickRate.balanced

	local tMovement = 0
	local tCombat = 0
	local tPhysics = 0
	local tIntegrity = 0
	local tBehavioral = 0
	local tServerAuth = 0
	local tDecay = 0
	local tSec = 0
	local tSalt = 0
	local tIntegrityCheck = 0
	local tWatchdog = 0

	local function adaptedRate()
		local count = #Players:GetPlayers()
		if count > 50 then return baseRate * 2.2
		elseif count > 30 then return baseRate * 1.6
		elseif count > 15 then return baseRate * 1.2
		else return baseRate end
	end

	local movRate = adaptedRate()
	local rateUpdateTimer = 0

	local mainLoop = RunService.Heartbeat:Connect(function(dt)
		if not CORE._running then return end

		rateUpdateTimer = rateUpdateTimer + dt
		if rateUpdateTimer >= 5 then
			rateUpdateTimer = 0
			movRate = adaptedRate()
		end

		tMovement = tMovement + dt
		if tMovement >= movRate then
			tMovement = 0
			for _, pl in _ipairs(Players:GetPlayers()) do
				local char = pl.Character
				local pid = pl.UserId
				if char and CFG.get("Detection.Movement.Enabled") then
					U.safeCall(DET.movement, pid, char)
				end
				local p = AI._profiles[pid]
				if p and p.state ~= "Observe" then
					U.safeCall(PUNISH.evaluate, pl)
				end
			end
		end

		tServerAuth = tServerAuth + dt
		local saRate = CFG.get("ServerAuthority.ReconcileInterval") or 0.2
		if tServerAuth >= saRate and CFG.get("ServerAuthority.Enabled") then
			tServerAuth = 0
			for _, pl in _ipairs(Players:GetPlayers()) do
				if pl.Character then
					U.safeCall(SERVERAUTH.reconcile, pl)
					U.safeCall(SERVERAUTH.clampVelocity, pl)
				end
			end
		end

		tIntegrity = tIntegrity + dt
		local intRate = movRate * 2
		if tIntegrity >= intRate and CFG.get("Detection.ClientIntegrity.Enabled") then
			tIntegrity = 0
			for _, pl in _ipairs(Players:GetPlayers()) do
				U.safeCall(DET.integrity.heartbeat, pl.UserId)
			end
		end

		tPhysics = tPhysics + dt
		if tPhysics >= (CFG.get("Detection.Physics.OwnershipInterval") or 4) then
			tPhysics = 0
			if CFG.get("Detection.Physics.Enabled") then
				for _, pl in _ipairs(Players:GetPlayers()) do
					if pl.Character then
						U.safeCall(DET.physics.ownership, pl.UserId, pl.Character)
					end
				end
			end
		end

		tBehavioral = tBehavioral + dt
		local bhvRate = movRate * 3
		if tBehavioral >= bhvRate then
			tBehavioral = 0
		end

		tSec = tSec + dt
		if tSec >= (CFG.get("Security.TokenRotation") or 25) then
			tSec = 0
			for _, pl in _ipairs(Players:GetPlayers()) do
				SEC.issueToken(pl.UserId)
			end
		end

		tSalt = tSalt + dt
		if tSalt >= (CFG.get("Security.SaltRotation") or 60) then
			tSalt = 0
			SEC.rotateSalt()
		end

		tDecay = tDecay + dt
		local decayInt = CFG.get("AI.DecayInterval") or 15
		if tDecay >= decayInt then
			tDecay = 0
			for _, pl in _ipairs(Players:GetPlayers()) do
				AI.decay(pl.UserId, decayInt)
			end
		end

		tIntegrityCheck = tIntegrityCheck + dt
		local intChkBase = CFG.get("Security.IntegrityCheckInterval") or 8
		if tIntegrityCheck >= intChkBase + _math_random() * 4 then
			tIntegrityCheck = 0
			local tampered = HOOK.checkIntegrity()
			if #tampered > 0 then
				LOG.write(0, "SystemIntegrity", "HookTamper:" .. _table_concat(tampered, ","), 10)
				EVBUS.fire("SystemAlert", "HookTamper", tampered)
			end
			local ghostTampered = SEC.ghostIntegrity()
			if #ghostTampered > 0 then
				LOG.write(0, "SystemIntegrity", "GhostTamper", 10)
				EVBUS.fire("SystemAlert", "GhostTamper", ghostTampered)
			end
		end

		tWatchdog = tWatchdog + dt
		if tWatchdog >= 20 then
			tWatchdog = 0
			for _, s in _ipairs({"Movement","Combat","Physics","Integrity","Behavioral","Networking","ServerAuth"}) do
				if WATCH.shouldRestart(s) then
					WATCH.reset(s)
					EVBUS.fire("SubsystemRestart", s)
				end
			end
		end
	end)

	_table_insert(CORE._conns, mainLoop)

	_table_insert(CORE._conns, Players.PlayerAdded:Connect(function(pl)
		SEC.issueToken(pl.UserId)
		AI.profile(pl.UserId)
		BASELINE.get(pl.UserId)
		LOG.write(pl.UserId, "Session", "Join", 1)
		EVBUS.fire("PlayerJoined", pl)
	end))

	_table_insert(CORE._conns, Players.PlayerRemoving:Connect(function(pl)
		local pid = pl.UserId
		LOG.write(pid, "Session", "Leave", 1)
		EVBUS.fire("PlayerLeft", pl)
		task.delay(90, function()
			AI.remove(pid)
			LOG.clear(pid)
			DET.clear(pid)
			NET.clear(pid)
			BASELINE.clear(pid)
			SERVERAUTH.clear(pid)
			SEC._tokens[pid] = nil
			SEC._replay[pid] = nil
			SEC._honeypots[pid] = nil
			SEC._salts[pid] = nil
		end)
	end))

	for _, pl in _ipairs(Players:GetPlayers()) do
		SEC.issueToken(pl.UserId)
		AI.profile(pl.UserId)
		BASELINE.get(pl.UserId)
	end
end

CORE.stop = function()
	CORE._running = false
	for i = 1, #CORE._conns do CORE._conns[i]:Disconnect() end
	CORE._conns = {}
end

------------------------------------------------------------------------
-- PUBLIC API
------------------------------------------------------------------------
BerserkerAntiCheat.Init = function(config) CORE.init(config) end
BerserkerAntiCheat.Start = function() CORE.start() end
BerserkerAntiCheat.Stop = function() CORE.stop() end
BerserkerAntiCheat.On = function(ev, fn) EVBUS.on(ev, fn) end

BerserkerAntiCheat.GetPlayerData = function(player)
	local pid = player.UserId
	local p = AI.profile(pid)
	local bl = BASELINE._profiles[pid] or {}
	return {
		riskScore = p.risk,
		confidence = p.confidence,
		escalationState = p.state,
		categoryScores = p.catScores,
		crossDetectionCount = p.crossCount,
		sessionStart = p.sessionStart,
		baseline = {
			speed = bl.speed,
			reactionTime = bl.reactionTime,
			settled = bl.sampleCount and bl.sampleCount >= BASELINE_MIN_SAMPLES,
		},
		logs = LOG.get(pid),
	}
end

BerserkerAntiCheat.Flag = function(player, reason, severity)
	local pid = player.UserId
	AI.addEvidence(pid, reason or "ManualFlag", (severity or 1) * 50, 0.9)
	LOG.write(pid, "ManualFlag", reason or "ManualFlag", severity or 5)
	PUNISH.evaluate(player)
end

BerserkerAntiCheat.RecordAim = function(player, lookVector)
	DET.combat.aim(player.UserId, lookVector)
end

BerserkerAntiCheat.RecordHit = function(player, targetId, hitPart)
	DET.combat.hit(player.UserId, targetId, hitPart)
end

BerserkerAntiCheat.RecordReactionTime = function(player, dt)
	DET.combat.reaction(player.UserId, dt)
end

BerserkerAntiCheat.RecordPhysicsDivergence = function(player, clientPos, serverPos)
	DET.physics.divergence(player.UserId, clientPos, serverPos)
end

BerserkerAntiCheat.RecordRemoteCall = function(player, remoteName)
	local pid = player.UserId
	local isSpam, isBurst = NET.record(pid, remoteName)
	if isSpam then
		AI.addEvidence(pid, "RemoteSpam", 36, 0.80)
		LOG.write(pid, "Network", "Spam=" .. remoteName, 6)
	end
	if isBurst then
		AI.addEvidence(pid, "RemoteBurst", 42, 0.82)
		LOG.write(pid, "Network", "Burst=" .. remoteName, 7)
	end
end

BerserkerAntiCheat.ValidatePayload = function(payload)
	return NET.validatePayload(payload)
end

BerserkerAntiCheat.ValidateDamage = function(player, targetPlayer, damage, weaponName, hitPosition)
	return REMOTEVAL.validateDamage(player, targetPlayer, damage, weaponName, hitPosition)
end

BerserkerAntiCheat.ValidatePosition = function(player, claimedPosition)
	return REMOTEVAL.validatePosition(player, claimedPosition)
end

BerserkerAntiCheat.ValidateAction = function(player, actionName, actionData)
	return REMOTEVAL.validateAction(player, actionName, actionData)
end

BerserkerAntiCheat.RegisterActionSchema = function(actionName, schema)
	REMOTEVAL.registerSchema(actionName, schema)
end

BerserkerAntiCheat.RegisterActionValidator = function(actionName, fn)
	REMOTEVAL.registerValidator(actionName, fn)
end

BerserkerAntiCheat.ValidateToken = function(player, token)
	return SEC.validateToken(player.UserId, token)
end

BerserkerAntiCheat.IssueToken = function(player)
	return SEC.issueToken(player.UserId)
end

BerserkerAntiCheat.CheckReplayAttack = function(player, requestId)
	local isReplay = SEC.checkReplay(player.UserId, requestId)
	if isReplay then
		AI.addEvidence(player.UserId, "ReplayAttack", 90, 0.93)
		LOG.write(player.UserId, "Security", "Replay=" .. _tostring(requestId), 9)
	end
	return isReplay
end

BerserkerAntiCheat.RecordCameraMovement = function(player, cameraDir)
	DET.behavioral.camera(player.UserId, cameraDir)
end

BerserkerAntiCheat.RecordInput = function(player, inputType, value)
	DET.behavioral.input(player.UserId, inputType, value)
end

BerserkerAntiCheat.RecordNetworkTime = function(player, clientTime)
	DET.integrity.networkTime(player.UserId, clientTime)
end

BerserkerAntiCheat.GetHealthReport = function() return WATCH.health() end
BerserkerAntiCheat.GetLogs = function(player) return LOG.get(player.UserId) end
BerserkerAntiCheat.LogHook = function(fn) LOG.hook(fn) end
BerserkerAntiCheat.IsShadowBanned = function(player) return PUNISH.isShadowBanned(player.UserId) end
BerserkerAntiCheat.IsFakeLagged = function(player) return PUNISH.isFakeLagged(player.UserId) end
BerserkerAntiCheat.IsSoftDesynced = function(player) return PUNISH.isSoftDesynced(player.UserId) end
BerserkerAntiCheat.CreateHoneypot = function(trapName, player) return HOOK.makeDecoy(trapName, player and player.UserId or 0) end
BerserkerAntiCheat.CreateDecoyTable = function(trapName, player) return HOOK.makeDecoyTable(trapName, player and player.UserId or 0) end
BerserkerAntiCheat.CreateDynamicTrap = function(player) return SEC.makeDynamicTrap(player and player.UserId or 0) end

BerserkerAntiCheat._Internal = {
	U=U, CFG=CFG, EVBUS=EVBUS, LOG=LOG, SEC=SEC, AI=AI, NET=NET,
	HOOK=HOOK, DET=DET, PUNISH=PUNISH, WATCH=WATCH, CORE=CORE,
	BASELINE=BASELINE, SERVERAUTH=SERVERAUTH, REMOTEVAL=REMOTEVAL,
}

return BerserkerAntiCheat

-- Still under development, fixing bugs and starting the system!!!

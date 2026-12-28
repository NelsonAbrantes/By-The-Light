-- By The Light: paladin blessings, auras and Righteous Fury, for WoW: Forever.
--
-- Who gives which blessing to which class is shared with the other paladins
-- of the group in PallyPower's own addon messages ("PLPWR"): paladins using
-- either addon see and change each other's assignments.
--
-- The buttons cast through the game's secure buttons. Addons can only give
-- them a target out of combat: for the fight they get a queue of players, and
-- every click goes on to the next one (STEP).

local ADDON = ...

ByTheLight = {}
local BTL = ByTheLight

local PREFIX = "PLPWR"       -- PallyPower's messages
local READY_FOR = 2 * 60     -- after a ready check: how long db.readyTime counts
local URGENT_AT = 60         -- the last minute: the light goes faster
local SIZE, GAP = 32, 3      -- the bar's buttons
local SOON_SIZE = 24         -- a class whose blessing is only running out
local MEMBER_SIZE = 24       -- the buttons for each player (on hover)
local CELL = 26              -- the assignment window's cells

local DEFAULTS = {
  locked = false,
  scale = 1,
  freeassign = false, -- others may change my blessings (PallyPower's "Free assignment")
  -- (fewer buttons: Righteous Fury and the seal only when asked for)
  showRF = false,
  showSeal = false,
  showClasses = false, -- all class buttons, not only those that still need my blessing
  hideSolo = false,  -- no blessing buttons while alone
  hideParty = false, -- the same in a party (a raid always has them)
  -- The bar's look
  idleOpacity = 40,  -- nothing to do
  soonOpacity = 60,  -- a class whose blessing is only running out
  edge = 3,          -- the class colour round its button
  classMark = "color", -- and on it: "color" (nothing more), "icon", "name", "medal", "half", "flip", "ribbon"
  urgentLight = true,
  classDir = "right",          -- which way the class buttons go: right, left, up, down
  windowLayout = "horizontal", -- the window: a row for each paladin; "vertical": a column
  -- The text
  textSize = 100,
  font = "default",
  outline = "default",
  -- Blessings (minutes; readyTime 0: off)
  refreshTime = 5, -- less time left than this: needs casting again
  readyTime = 10,  -- the same, for a while after a ready check
  saveSymbols = true, -- one player alone gets the normal blessing
  waitAll = true,     -- no Greater while someone of the class is dead or far
  readyShow = "banner", -- on a ready check, who still lacks my blessings: "banner", "chat", "both", "off"
  -- Reminders on the screen
  remindRF = "auto",  -- Righteous Fury: "auto" (when I tank), "always", "off"
  remindOath = true,  -- Oath of Light (a Holy talent)
  remindTime = 2,     -- minutes left
  remindSize = 40,
  remindPoint = nil,
  -- The stance bar
  auraLight = true,
  auraNames = true,
  auraNameSize = 9,
  seal = nil, -- the seal on the seal button (SEAL_IDS)
  point = nil,
}

------------------------------------------------------------------------
-- Data, in PallyPower's numbering (it is what the messages carry)

local CLASSES = { "WARRIOR", "ROGUE", "PRIEST", "DRUID", "PALADIN", "HUNTER", "MAGE", "WARLOCK", "SHAMAN" }
local CLASS_INDEX = {}
for i, class in ipairs(CLASSES) do CLASS_INDEX[class] = i end

-- (4 and 5 were Salvation and Light: Forever doesn't have them, but the
-- numbers stay, for the messages)
local BLESSING_IDS = {
  19742, -- 1 Blessing of Wisdom
  19740, -- 2 Blessing of Might
  20217, -- 3 Blessing of Kings
  false, -- 4
  false, -- 5
  20911, -- 6 Blessing of Sanctuary
}
-- The Greater Blessings: the whole class of the group at once, for a Symbol
-- of Kings
local GREATER_IDS = {
  25894, -- 1 Greater Blessing of Wisdom
  25782, -- 2 Greater Blessing of Might
  25898, -- 3 Greater Blessing of Kings
  false, -- 4
  false, -- 5
  25899, -- 6 Greater Blessing of Sanctuary
}
local SYMBOL_OF_KINGS = 21177
local BLESSING_TIME = 60 * 60

local AURA_IDS = {
  465,   -- 1 Devotion Aura
  7294,  -- 2 Retribution Aura
  19746, -- 3 Concentration Aura
  19876, -- 4 Shadow Resistance Aura
  19888, -- 5 Frost Resistance Aura
  19891, -- 6 Fire Resistance Aura
  20218, -- 7 Sanctity Aura
}
local RF_ID = 25780 -- Righteous Fury
local RF_TIME = 30 * 60
local OATH_ID = 1328548 -- Oath of Light (Forever: on one ally at a time)
local OATH_TIME = 60 * 60
local HOLY_SHIELD_ID = 20925 -- (who has it is a tank)
-- The judgements that stay on the target (Forever: one from each paladin, and
-- the same one from two of them counts once), the most useful first. Seal: its
-- number in SEAL_IDS; name: the debuff's
local JUDGEMENTS = {
  { seal = 5, id = 20186 }, -- Wisdom
  { seal = 4, id = 20185 }, -- Light
  { seal = 2, id = 21183 }, -- the Crusader
  { seal = 3, id = 20184 }, -- Justice (never by itself: only by hand)
}
local SEAL_IDS = {
  21084,   -- Seal of Righteousness
  21082,   -- Seal of the Crusader
  20164,   -- Seal of Justice
  20165,   -- Seal of Light
  20166,   -- Seal of Wisdom
  20375,   -- Seal of Command
  1311656, -- Seal of Fury (Forever's tank seal)
}
-- Auto-assign: the blessings each class wants, best first (Might is melee
-- attack power only, so nothing for hunters; read in the game: Might 133,
-- Wisdom 40 mana every 5 seconds, Kings 10% stats, and no Sanctuary)
local PRIORITY = {
  WARRIOR = { 2, 3 },    -- Might, Kings
  ROGUE   = { 2, 3 },    -- Might, Kings
  PRIEST  = { 1, 3 },    -- Wisdom, Kings
  DRUID   = { 3, 1, 2 },
  PALADIN = { 1, 3, 2 },
  HUNTER  = { 3, 1 },
  MAGE    = { 1, 3 },
  WARLOCK = { 3, 1 },
  SHAMAN  = { 1, 3, 2 },
}
-- The same for a role, where it changes what they want
local ROLE_PRIORITY = {
  TANK = {
    WARRIOR = { 3, 2 },
    DRUID   = { 3, 2 },
    PALADIN = { 3, 1, 2 },
  },
  HEALER = {
    DRUID   = { 1, 3 },
  },
  FERAL = {
    DRUID   = { 3, 2, 1 },
  },
  DAMAGER = {
    PALADIN = { 2, 3, 1 },
    SHAMAN  = { 3, 1, 2 },
  },
}
local AURA_PRIORITY = { 1, 2, 3, 7, 4, 5, 6 }

------------------------------------------------------------------------
-- Helpers

local function Readable(value)
  return value ~= nil and not (issecretvalue and issecretvalue(value))
end

local function Print(...)
  print("|cfff5d36eBy The Light|r:", ...)
end

local function FirstName(name)
  return name and (name:match("^(%S+)") or name) or "?"
end

local function ClassColor(class)
  local c = (RAID_CLASS_COLORS or {})[CLASSES[class] or ""]
  return c and c.r or 1, c and c.g or 1, c and c.b or 1
end

-- The same, stronger (full brightness, a little less grey): round the buttons
local function StrongClassColor(class)
  local r, g, b = ClassColor(class)
  local top = math.max(r, g, b, 0.01)
  local function Strong(v) return math.max(0, 1 - (1 - v / top) * 1.25) end
  return Strong(r), Strong(g), Strong(b)
end

local function SetClassIcon(texture, class)
  -- (the game's class icon sheet holds other pictures on Forever)
  local name = CLASSES[class] or "WARRIOR"
  texture:SetTexture("Interface\\Icons\\ClassIcon_"..name:sub(1, 1)..name:sub(2):lower())
  texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
end

local function FormatTime(seconds)
  if seconds >= 3600 then return "1h" end
  if seconds >= 60 then return math.floor(seconds / 60).."m" end
  return math.floor(seconds).."s"
end

------------------------------------------------------------------------
-- State

local db
local me                  -- my full name ("First Last" on Forever)
local isPaladin = false
local initialized = false

-- Shared with the other paladins (saved, like PallyPower's)
local assign       -- [paladin][class] = blessing (0: none)
local auraAssign   -- [paladin] = aura (0: none)
local normal       -- [paladin][class][player] = blessing (one player's own blessing)
local pallys = {}  -- [paladin] = { blessings = {[i] = true}, auras = {[i] = true}, freeassign }
local leaders = {} -- [name] = true: group leader and raid assistants

local spells = { blessing = {}, greater = {}, aura = {}, seal = {} } -- [i] = { name, icon, known }
local rf = {}                               -- Righteous Fury: { name, icon, known, ends }
local oath = {}                             -- Oath of Light: the same, and who has it: on
local holyShield = {}

local roster = {}  -- { unit, name, class }
local expires = {} -- [player.."|"..spell] = time it runs out (0: missing)

local instead = {} -- [player] = the blessing they get, as another paladin gave them mine already
local insteadOf = {} -- [player] = the blessing of mine it was instead of
local chosen = {}  -- [class] = true: I picked its blessing by hand, so no other one instead
local clicked      -- the last cast asked of a button: { unit, spell }

local holder, autoButton, rfButton, sealButton
local classRow -- the class buttons, over the bar
local classButtons = {}
local flyout
local window

local Dirty, ShowReminders -- (below)

------------------------------------------------------------------------
-- Spells

local function SpellInfo(spell)
  if not (C_Spell and C_Spell.GetSpellInfo) then return end
  local ok, info = pcall(C_Spell.GetSpellInfo, spell)
  if ok and type(info) == "table" then return info end
end

local function IsKnown(name)
  if not name then return false end
  local info = SpellInfo(name)
  local id = info and info.spellID
  if not Readable(id) then return false end
  if IsPlayerSpell then
    local ok, known = pcall(IsPlayerSpell, id)
    if ok and known then return true end
  end
  if C_SpellBook and C_SpellBook.IsSpellKnown then
    local ok, known = pcall(C_SpellBook.IsSpellKnown, id)
    if ok and known then return true end
  end
  return false
end

local function Resolve(entry, id)
  if not id then entry.known = false return end
  local info = SpellInfo(id)
  entry.name = info and info.name or entry.name
  entry.icon = info and info.iconID or entry.icon
  entry.known = IsKnown(entry.name)
end

-- Returns true when what I know changed (the others are told)
local function ScanSpells()
  local before = ""
  for i = 1, #BLESSING_IDS do before = before..(spells.blessing[i] and spells.blessing[i].known and "1" or "0") end
  for i = 1, #AURA_IDS do before = before..(spells.aura[i] and spells.aura[i].known and "1" or "0") end

  local after = ""
  for i, id in ipairs(BLESSING_IDS) do
    spells.blessing[i] = spells.blessing[i] or {}
    Resolve(spells.blessing[i], id)
    after = after..(spells.blessing[i].known and "1" or "0")
  end
  for i, id in ipairs(AURA_IDS) do
    spells.aura[i] = spells.aura[i] or {}
    Resolve(spells.aura[i], id)
    after = after..(spells.aura[i].known and "1" or "0")
  end
  for i, id in ipairs(GREATER_IDS) do
    spells.greater[i] = spells.greater[i] or {}
    Resolve(spells.greater[i], id)
  end
  for i, id in ipairs(SEAL_IDS) do
    spells.seal[i] = spells.seal[i] or {}
    Resolve(spells.seal[i], id)
  end
  Resolve(rf, RF_ID)
  Resolve(oath, OATH_ID)
  -- (changed talents: without Holy Shield I no longer tank, though the group
  -- may still have me as its tank; no Righteous Fury until I cast it again)
  local shield = holyShield.known
  Resolve(holyShield, HOLY_SHIELD_ID)
  if shield and not holyShield.known then rf.off, rf.wanted = true, false
  elseif holyShield.known then rf.off = nil end

  if me then
    local info = pallys[me] or {}
    info.blessings, info.auras = {}, {}
    for i = 1, #BLESSING_IDS do info.blessings[i] = spells.blessing[i].known or nil end
    for i = 1, #AURA_IDS do info.auras[i] = spells.aura[i].known or nil end
    info.freeassign = db and db.freeassign
    pallys[me] = info
  end
  return before ~= after
end

------------------------------------------------------------------------
-- Names (PallyPower's way, so the messages match)

local function CleanName(name)
  if not Readable(name) or name == "" then return end
  if UnitName("player") == name then return me end
  return Ambiguate(name, "none")
end

-- Forever names have a space; NASSIGN splits on spaces, so it sends "_"
local function WireName(name) return (name:gsub(" ", "_")) end
local function UnwireName(name) return (name:gsub("_", " ")) end

------------------------------------------------------------------------
-- The group

local function UpdateRoster()
  local before = {}
  for _, member in ipairs(roster) do before[member.name] = true end
  wipe(roster)
  wipe(leaders)
  local function Add(unit)
    if not UnitExists(unit) then return end
    local name = CleanName(GetUnitName(unit, true))
    local _, class = UnitClass(unit)
    if name and Readable(class) and CLASS_INDEX[class] then
      roster[#roster + 1] = { unit = unit, name = name, class = CLASS_INDEX[class] }
      if not IsInRaid() and UnitIsGroupLeader(unit) then leaders[name] = true end
    end
  end
  if IsInRaid() then
    for i = 1, GetNumGroupMembers() do
      Add("raid"..i)
      local name, rank = GetRaidRosterInfo(i)
      name = CleanName(name)
      if name and Readable(rank) and rank > 0 then leaders[name] = true end
    end
  else
    Add("player")
    for i = 1, GetNumSubgroupMembers() do Add("party"..i) end
  end

  -- (in groups the game makes, like battlegrounds, PallyPower has no
  -- leaders: only the paladins themselves, or "Free Assignment")
  if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) and IsInInstance() then wipe(leaders) end

  -- Paladins who left the group are forgotten (their saved assignments stay)
  local inGroup = {}
  for _, member in ipairs(roster) do
    inGroup[member.name] = true
    -- (someone new may come blessed already: what I picked was for the others)
    if not before[member.name] then wipe(chosen) end
  end
  for name in pairs(pallys) do
    if name ~= me and not inGroup[name] then pallys[name] = nil end
  end
end

local function IsLeader(name) return leaders[name] == true end

-- Can I change this paladin's assignments?
local function CanEdit(paladin)
  if paladin == me or IsLeader(me) then return true end
  return pallys[paladin] and pallys[paladin].freeassign == true
end

------------------------------------------------------------------------
-- Messages

local queue, sending = {}, false
local lastSent

local function Channel()
  if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) and IsInInstance() then return "INSTANCE_CHAT" end
  if IsInRaid() then return "RAID" end
  if IsInGroup() then return "PARTY" end
end

-- (PallyPower knows no judgements: these go under a prefix of my own, "JUDGE
-- paladin number@paladin number")
BTL.PREFIX = "BYTHELIGHT"
BTL.users = {} -- [paladin] = true: they use By The Light too

local function SendNext()
  local item = table.remove(queue, 1)
  if not item then sending = false return end
  local channel = item.target and "WHISPER" or Channel()
  if channel then
    pcall(C_ChatInfo.SendAddonMessage, item.msg:find("^JUDGE ") and BTL.PREFIX or PREFIX, item.msg, channel, item.target)
  end
  C_Timer.After(0.1, SendNext)
end

local function Send(msg, target)
  if not Channel() then return end
  -- (the same message twice in a row: once is enough, like PallyPower)
  if not target and msg == lastSent then return end
  if not target then lastSent = msg end
  queue[#queue + 1] = { msg = msg, target = target }
  if not sending then
    sending = true
    SendNext()
  end
end

local function AssignString(paladin)
  local s = ""
  local list = assign[paladin] or {}
  for class = 1, #CLASSES do
    local b = list[class] or 0
    s = s..(b > 0 and tostring(b) or "n")
  end
  return s
end

-- Tells the group what I know and give (PallyPower's SELF, ASELF, NASSIGN, FREEASSIGN)
local function SendSelf(target)
  if not (isPaladin and me) then return end
  local s = ""
  for i = 1, #BLESSING_IDS do s = s..(spells.blessing[i].known and "10" or "nn") end
  Send("SELF "..s.."@"..AssignString(me), target)

  s = ""
  for i = 1, #AURA_IDS do s = s..(spells.aura[i].known and "10" or "nn") end
  Send("ASELF "..s.."@"..(auraAssign[me] or 0), target)

  local list = {}
  for class, players in pairs(normal[me] or {}) do
    for player, b in pairs(players) do
      list[#list + 1] = WireName(me).." "..class.." "..WireName(player).." "..b
    end
  end
  for i = 1, #list, 5 do
    Send("NASSIGN "..table.concat(list, "@", i, math.min(i + 4, #list)), target)
  end

  Send("FREEASSIGN "..(db.freeassign and "YES" or "NO").." | SYMCOUNT 0 | COOLDOWNS:n:n:n:n", target)

  -- (the leader tells those of the paladins without By The Light too)
  Send("JUDGE "..WireName(me).." "..(BTL.judge[me] or 0), target)
  if IsLeader(me) then
    for paladin in pairs(pallys) do
      if paladin ~= me and not BTL.users[paladin] and (BTL.judge[paladin] or 0) > 0 then
        Send("JUDGE "..WireName(paladin).." "..BTL.judge[paladin], target)
      end
    end
  end
end

local function Ensure(t, key)
  t[key] = t[key] or {}
  return t[key]
end

local function ClearAll(who)
  for paladin, list in pairs(assign) do
    if who == nil or paladin == who then
      for class = 1, #CLASSES do list[class] = 0 end
    end
  end
  for paladin in pairs(normal) do
    if who == nil or paladin == who then normal[paladin] = {} end
  end
end

-- A blessing's number from a message or the saved data (0: none, or one
-- Forever doesn't have)
local function Blessing(value)
  value = tonumber(value) or 0
  return BLESSING_IDS[value] and value or 0
end

local function ParseAssignString(paladin, text)
  local list = Ensure(assign, paladin)
  for class = 1, #CLASSES do
    local c = text:sub(class, class)
    list[class] = Blessing(c)
  end
end

local function OnMessage(sender, msg)
  sender = CleanName(sender)
  if not sender or sender == me or not Readable(msg) then return end
  local leader = IsLeader(sender)
  -- (others may change someone's blessings: the group leader, or anyone if
  -- that paladin allows it)
  local function Allowed(name)
    return name == sender or leader or (name == me and db.freeassign)
  end

  if msg == "REQ" then
    if IsInRaid() and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) and IsInInstance() then
      SendSelf()
    else
      SendSelf(sender)
    end
    return
  end

  local numbers, text = msg:match("^SELF ([0-9a-fn]*)@([0-9n]*)")
  if numbers then
    local info = { blessings = {}, auras = (pallys[sender] and pallys[sender].auras) or {},
      freeassign = pallys[sender] and pallys[sender].freeassign }
    for i = 1, #BLESSING_IDS do
      if BLESSING_IDS[i] and numbers:sub(i * 2 - 1, i * 2 - 1) ~= "n" and numbers:sub(i * 2 - 1, i * 2 - 1) ~= "" then
        info.blessings[i] = true
      end
    end
    pallys[sender] = info
    ParseAssignString(sender, text or "")
    Ensure(normal, sender)
  end

  local name, class, value = msg:match("^ASSIGN (.*) (%S+) (%S+)$")
  if name then
    name = CleanName(name)
    if name and Allowed(name) then
      Ensure(assign, name)[tonumber(class) or 0] = Blessing(value)
    end
  end

  name, text = msg:match("^PASSIGN (.*)@([0-9n]*)")
  if name then
    name = CleanName(name)
    if name and Allowed(name) then ParseAssignString(name, text) end
  end

  if msg:find("^NASSIGN ") then
    for pname, c, tname, b in msg:sub(9):gmatch("([^@]*) ([^@]*) ([^@]*) ([^@]*)") do
      local paladin = CleanName(UnwireName(pname))
      if paladin and Allowed(paladin) then
        local players = Ensure(Ensure(normal, paladin), tonumber(c) or 0)
        b = Blessing(b)
        players[UnwireName(tname)] = b > 0 and b or nil
      end
    end
  end

  name, value = msg:match("^MASSIGN (.*) (%S+)$")
  if name then
    name = CleanName(name)
    if name and Allowed(name) then
      local list = Ensure(assign, name)
      for c = 1, #CLASSES do list[c] = Blessing(value) end
    end
  end

  if msg:find("^CLEAR") then
    if leader then ClearAll() elseif db.freeassign then ClearAll(me) end
  end

  if pallys[sender] then
    if msg:find("FREEASSIGN YES") then pallys[sender].freeassign = true end
    if msg:find("FREEASSIGN NO") then pallys[sender].freeassign = false end
  end

  numbers, text = msg:match("^ASELF ([0-9a-fn]*)@([0-9n]*)")
  if numbers and pallys[sender] then
    pallys[sender].auras = {}
    for i = 1, #AURA_IDS do
      local c = numbers:sub(i * 2 - 1, i * 2 - 1)
      if c ~= "n" and c ~= "" then pallys[sender].auras[i] = true end
    end
    auraAssign[sender] = tonumber(text) or 0
  end

  name, value = msg:match("^AASSIGN (.*) (%S+)$")
  if name then
    name = CleanName(name)
    if name and Allowed(name) then auraAssign[name] = tonumber(value) or 0 end
  end

  Dirty()
  if window and window:IsShown() then window:Update() end
end

function BTL.OnJudge(sender, msg)
  sender = CleanName(sender)
  if not sender or sender == me or not Readable(msg) then return end
  local name, value = msg:match("^JUDGE (%S+) (%d+)$")
  name = name and CleanName(UnwireName(name))
  if not name then return end
  BTL.users[sender] = true
  if name == sender or IsLeader(sender) or (name == me and db.freeassign) then
    value = tonumber(value)
    BTL.judge[name] = JUDGEMENTS[value] and value or 0
    if window and window:IsShown() then window:Update() end
  end
end

------------------------------------------------------------------------
-- Changing assignments (and telling the others)

function BTL.SetJudge(paladin, judgement)
  BTL.judge[paladin] = judgement
  Send("JUDGE "..WireName(paladin).." "..judgement)
end

-- (of the others the seals aren't known: they are thought to have them all)
function BTL.CanJudge(paladin, i)
  return paladin ~= me or spells.seal[JUDGEMENTS[i].seal].known
end

function BTL.JudgeName(i)
  local info = SpellInfo(JUDGEMENTS[i].id)
  return info and info.name or spells.seal[JUDGEMENTS[i].seal].name or "?"
end

local function SetAura(paladin, aura)
  auraAssign[paladin] = aura
  Send("AASSIGN "..paladin.." "..aura)
  Dirty()
end

local function GroupPaladins()
  local list = {}
  for name in pairs(pallys) do list[#list + 1] = name end
  table.sort(list, function (a, b)
    if a == me then return true end
    if b == me then return false end
    return a < b
  end)
  return list
end

-- Is this player of the group offline?
function BTL.Offline(name)
  for _, member in ipairs(roster) do
    if member.name == name then
      local ok, online = pcall(UnitIsConnected, member.unit)
      return ok and Readable(online) and not online or false
    end
  end
  return false
end

local function IsTank(unit)
  if GetPartyAssignment then
    local ok, mainTank = pcall(GetPartyAssignment, "MAINTANK", unit)
    if ok and Readable(mainTank) and mainTank then return true end
  end
  if UnitGroupRolesAssigned then
    local ok, role = pcall(UnitGroupRolesAssigned, unit)
    if ok and Readable(role) and role == "TANK" then return true end
  end
  return false
end

-- "TANK", "HEALER", "DAMAGER", "FERAL", or nil when the game doesn't say
local function Role(member)
  if IsTank(member.unit) then return "TANK" end
  local role
  if UnitGroupRolesAssigned then
    local ok, value = pcall(UnitGroupRolesAssigned, member.unit)
    if ok and Readable(value) and value ~= "NONE" then role = value end
  end
  -- (a druid with rage or energy is a bear or a cat right now)
  if role ~= "HEALER" and CLASSES[member.class] == "DRUID" and UnitPowerType then
    local ok, power = pcall(UnitPowerType, member.unit)
    if ok and Readable(power) and (power == 1 or power == 3) then return "FERAL" end
  end
  if role then return role end
  if member.name == me and holyShield.known then return "TANK" end
end

-- The blessings a class wants, best first, with this role
local function Wanted(class, role)
  local name = CLASSES[class]
  return role and ROLE_PRIORITY[role] and ROLE_PRIORITY[role][name] or PRIORITY[name]
end

-- The judgements: a different one for each paladin. Those who hit the target
-- keep theirs on it: damage first, then tanks, and healers last
-- (those I can't change keep theirs)
function BTL.AutoJudge(list)
  local rank = { DAMAGER = 1, TANK = 2, HEALER = 4 }
  local taken, free, ranks = {}, {}, {}
  for i, paladin in ipairs(list) do
    if CanEdit(paladin) then
      free[#free + 1] = paladin
      local role
      for _, member in ipairs(roster) do
        if member.name == paladin then role = Role(member) end
      end
      ranks[paladin] = (rank[role] or 3) * 100 + i
    else
      taken[BTL.judge[paladin] or 0] = true
    end
  end
  table.sort(free, function (a, b) return ranks[a] < ranks[b] end)
  for _, paladin in ipairs(free) do
    local given = 0
    for i = 1, 3 do
      if not taken[i] and BTL.CanJudge(paladin, i) then given = i break end
    end
    if given > 0 then taken[given] = true end
    BTL.SetJudge(paladin, given)
  end
end

-- What most players of a class in the group want. Only as many blessings as
-- there are paladins matter: a bear and a cat want the same from one alone.
-- As many of each: the class' usual, or the first in the group
local function ClassWants(class, paladins)
  local function Key(wanted)
    local first = {}
    for i = 1, math.min(paladins, #wanted) do first[i] = wanted[i] end
    table.sort(first)
    return table.concat(first)
  end
  local usual = Wanted(class)
  local count, order = {}, {}
  for _, member in ipairs(roster) do
    if member.class == class then
      local wanted = Wanted(class, Role(member))
      local key = Key(wanted)
      if not count[key] then
        count[key] = 0
        order[#order + 1] = wanted
      end
      count[key] = count[key] + 1
    end
  end
  local best, most = usual, count[Key(usual)] or 0
  for _, wanted in ipairs(order) do
    local n = count[Key(wanted)]
    if n > most then best, most = wanted, n end
  end
  return best
end

-- Replaces the blessings of single players of a paladin: list[class][player]
-- (class: only that class changes), and tells the group what changed
local function SetOwn(paladin, list, class)
  local old, changes = normal[paladin] or {}, {}
  local function Change(c, player, blessing)
    changes[#changes + 1] = WireName(paladin).." "..c.." "..WireName(player).." "..blessing
  end
  for c = class or 1, class or #CLASSES do
    local before, after = old[c] or {}, list[c] or {}
    for player in pairs(before) do
      if not after[player] then Change(c, player, 0) end
    end
    for player, blessing in pairs(after) do
      if before[player] ~= blessing then Change(c, player, blessing) end
    end
    Ensure(normal, paladin)[c] = list[c]
  end
  for i = 1, #changes, 5 do
    Send("NASSIGN "..table.concat(changes, "@", i, math.min(i + 4, #changes)))
  end
end

local function SetAssign(paladin, class, blessing)
  Ensure(assign, paladin)[class] = blessing
  if paladin == me then chosen[class] = blessing > 0 or nil end
  Send("ASSIGN "..paladin.." "..class.." "..blessing)
  -- (chosen by hand: for the whole class)
  SetOwn(paladin, {}, class)
  Dirty()
end

local function AutoAssign()
  wipe(chosen)
  -- (paladins who are offline bless nobody: theirs stay as they are, and the
  -- others share everything)
  local list = {}
  for _, paladin in ipairs(GroupPaladins()) do
    if paladin == me or not BTL.Offline(paladin) then list[#list + 1] = paladin end
  end
  local plan = {}
  local own = {}
  for _, paladin in ipairs(list) do plan[paladin], own[paladin] = {}, {} end

  -- Who gives which of these blessings: [paladin] = blessing
  -- (player: for that one alone, changing as little as possible of the class')
  local function Share(class, wanted, player)
    -- (those I can't change keep theirs: the rest is shared by the others)
    local free, taken, share, count = {}, {}, {}, 0
    for _, paladin in ipairs(list) do
      if CanEdit(paladin) then
        free[paladin] = true
        count = count + 1
      else
        local theirs = player and normal[paladin] and normal[paladin][class] and normal[paladin][class][player]
        taken[theirs or assign[paladin] and assign[paladin][class] or 0] = true
      end
    end
    if player then
      for _, blessing in ipairs(wanted) do
        if count == 0 then break end
        if not taken[blessing] then
          count = count - 1
          for _, paladin in ipairs(list) do
            if free[paladin] and plan[paladin][class] == blessing then
              share[paladin], free[paladin], taken[blessing] = blessing, nil, true
            end
          end
        end
      end
    end
    for _, blessing in ipairs(wanted) do
      -- the paladin with the fewest blessings who has this one: the others
      -- are kept for the blessings only they have (as few: who gives it
      -- already, so that less is cast again)
      local best, bestCount
      for _, paladin in ipairs(list) do
        local info = pallys[paladin]
        if free[paladin] and not taken[blessing] and info.blessings[blessing] then
          local count = 0
          for _ in pairs(info.blessings) do count = count + 1 end
          if assign[paladin] and assign[paladin][class] == blessing then count = count - 0.5 end
          if not best or count < bestCount then best, bestCount = paladin, count end
        end
      end
      if best then
        share[best] = blessing
        free[best] = nil
      end
    end
    return share
  end

  for class = 1, #CLASSES do
    local wanted = ClassWants(class, #list)
    for paladin, blessing in pairs(Share(class, wanted)) do plan[paladin][class] = blessing end
    -- (a healer among damage dealers: their own blessing)
    for _, member in ipairs(roster) do
      local theirs = member.class == class and Wanted(class, Role(member))
      if theirs and theirs ~= wanted then
        for paladin, blessing in pairs(Share(class, theirs, member.name)) do
          if blessing ~= plan[paladin][class] then Ensure(own[paladin], class)[member.name] = blessing end
        end
      end
    end
  end

  for _, paladin in ipairs(list) do
    if CanEdit(paladin) then
      local row = Ensure(assign, paladin)
      for class = 1, #CLASSES do row[class] = plan[paladin][class] or 0 end
      Send("PASSIGN "..paladin.."@"..AssignString(paladin))
      SetOwn(paladin, own[paladin])
    end
  end

  -- The auras: a different one for each paladin, the most useful first
  -- (those I can't change keep theirs)
  local takenAura, auraPlan = {}, {}
  for _, paladin in ipairs(list) do
    local a = auraAssign[paladin] or 0
    if not CanEdit(paladin) and a > 0 then takenAura[a] = true end
  end
  for _, aura in ipairs(AURA_PRIORITY) do
    if not takenAura[aura] then
      local best, bestCount
      for _, paladin in ipairs(list) do
        local info = pallys[paladin]
        if CanEdit(paladin) and not auraPlan[paladin] and info.auras and info.auras[aura] then
          local count = 0
          for _ in pairs(info.auras) do count = count + 1 end
          if not best or count < bestCount then best, bestCount = paladin, count end
        end
      end
      if best then auraPlan[best] = aura end
    end
  end
  for _, paladin in ipairs(list) do
    if CanEdit(paladin) then
      auraAssign[paladin] = auraPlan[paladin] or 0
      Send("AASSIGN "..paladin.." "..auraAssign[paladin])
    end
  end
  BTL.AutoJudge(list)
  Dirty()
end

-- Each paladin of the group has a colour (mine is gold): their aura shines in it
local PALADIN_COLORS = {
  { 1, 0.82, 0.25 }, { 0.35, 0.65, 1 }, { 0.35, 0.95, 0.45 }, { 0.8, 0.5, 1 },
  { 1, 0.5, 0.75 }, { 0.35, 0.95, 0.95 }, { 0.95, 0.95, 0.95 }, { 0.65, 0.5, 0.3 },
}
local function PaladinColor(paladin)
  for i, name in ipairs(GroupPaladins()) do
    if name == paladin then
      local c = PALADIN_COLORS[(i - 1) % #PALADIN_COLORS + 1]
      return c[1], c[2], c[3]
    end
  end
  return 0.8, 0.8, 0.8
end

local function ClearAssignments()
  if IsLeader(me) then
    ClearAll()
    Send("CLEAR")
  else
    SetOwn(me, {})
    ClearAll(me)
    Send("PASSIGN "..me.."@"..AssignString(me))
  end
  Dirty()
end

-- Tells the group who gives what, in the chat ("Rethz: Kings to Warriors, Rogues")
function BTL.Report()
  local channel = Channel()
  if not channel then Print("not in a group.") return end
  local Locked = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if InCombatLockdown() or (Locked and Locked()) then Print("not during combat.") return end
  local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  local present = {}
  for _, member in ipairs(roster) do present[member.class] = true end
  for _, paladin in ipairs(GroupPaladins()) do
    local byBlessing, order = {}, {}
    local function Gives(b, name)
      if not byBlessing[b] then byBlessing[b] = {} order[#order + 1] = b end
      table.insert(byBlessing[b], name)
    end
    for class = 1, #CLASSES do
      local b = assign[paladin] and assign[paladin][class] or 0
      if b > 0 and present[class] then
        Gives(b, (LOCALIZED_CLASS_NAMES_MALE or {})[CLASSES[class]] or CLASSES[class])
      end
    end
    for _, member in ipairs(roster) do
      local players = normal[paladin] and normal[paladin][member.class]
      if players and players[member.name] then Gives(players[member.name], FirstName(member.name)) end
    end
    local parts = {}
    for _, b in ipairs(order) do
      local spell = spells.blessing[b] and spells.blessing[b].name or ("Blessing "..b)
      parts[#parts + 1] = spell..": "..table.concat(byBlessing[b], ", ")
    end
    local a = auraAssign[paladin] or 0
    if a > 0 and spells.aura[a] and spells.aura[a].name then parts[#parts + 1] = spells.aura[a].name end
    local j = BTL.judge[paladin] or 0
    if j > 0 then parts[#parts + 1] = BTL.JudgeName(j) end
    local line = FirstName(paladin).." - "..table.concat(parts, "; ")
    if #parts == 0 then
      -- (nothing for the classes here)
    elseif #line <= 250 then
      pcall(send, line, channel)
    else
      -- (too long for one chat line: one line per blessing)
      for _, part in ipairs(parts) do pcall(send, FirstName(paladin).." - "..part, channel) end
    end
  end
end

------------------------------------------------------------------------
-- Who needs a blessing

local function Flag(func, unit)
  local ok, value = pcall(func, unit)
  if ok and Readable(value) then return value end
end

-- Is this player too far for a blessing? (Forever hides UnitInRange, even out
-- of a fight; the range of a spell can be read)
local function IsFar(unit)
  for _, entry in ipairs(spells.blessing) do
    if entry.known and entry.name then
      local ok, inRange = pcall(C_Spell.IsSpellInRange, entry.name, unit)
      if ok and Readable(inRange) then return inRange == false end
      break
    end
  end
  return Flag(UnitIsVisible, unit) == false
end

-- nil: can be buffed; otherwise why not
local function Problem(member)
  if Flag(UnitIsConnected, member.unit) == false then return "offline" end
  if Flag(UnitIsDeadOrGhost, member.unit) then return "dead" end
  if member.unit ~= "player" and IsFar(member.unit) then return "far" end
end

-- The blessing I give this player, and whether it's their own (not the class')
local function Assigned(member)
  local own = normal[me] and normal[me][member.class] and normal[me][member.class][member.name]
  if own and own > 0 then return own, true end
  local list = assign[me]
  return list and list[member.class] or 0, false
end

-- The same, or another one for who has it already from another paladin
local function MyBlessing(member)
  local blessing, own = Assigned(member)
  if blessing > 0 and instead[member.name] then return instead[member.name], true, blessing end
  return blessing, own
end

-- In a fight (and some dungeons) the game hides the buffs: it answers "none",
-- which then means "can't tell"
local function AurasHidden()
  if C_Secrets and C_Secrets.ShouldAurasBeSecret then
    local ok, hidden = pcall(C_Secrets.ShouldAurasBeSecret)
    if ok and Readable(hidden) then return hidden end
  end
  return InCombatLockdown()
end

-- true and the buff; false: not on; nil: can't tell
local function HasAura(unit, name)
  if not (name and C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName) then return end
  local ok, data = pcall(C_UnitAuras.GetAuraDataBySpellName, unit, name, "HELPFUL")
  if not ok then return end
  if data == nil then
    if AurasHidden() then return end
    return false
  end
  if not Readable(data) then return end
  return true, data
end

-- When the blessing runs out: nil hidden (in combat), 0 not on
-- (length: how long it lasts, for when it is on but its time is hidden)
local function Expiry(unit, name, previous, length)
  local found, data = HasAura(unit, name)
  if found == nil then return nil end
  if not found then return 0 end
  local ok, time = pcall(function () return data.expirationTime end)
  if ok and Readable(time) then return (time > 0) and time or math.huge end
  -- (on for a while after it should have ended: cast again)
  if previous and previous > GetTime() - 5 then return previous end
  return GetTime() + (length or BLESSING_TIME)
end

-- Does this player have this blessing from another paladin, and until when does
-- it count? (its last quarter doesn't: too little left to give another one
-- and leave this to them). nil: can't tell
local function FromOther(unit, blessing)
  for _, entry in ipairs({ spells.blessing[blessing], spells.greater[blessing] }) do
    if entry.name then
      local found, data = HasAura(unit, entry.name)
      if found == nil then return nil end
      if found then
        local known, duration = pcall(function () return data.duration end)
        if not (known and Readable(duration) and duration > 0) then duration = BLESSING_TIME end
        local ends = Expiry(unit, entry.name, math.huge) - duration / 4
        local ok, source = pcall(function () return data.sourceUnit end)
        if ok and Readable(source) then
          local same = UnitIsUnit(source, "player")
          if Readable(same) then return not same, ends end
        end
        local got, mine = pcall(C_UnitAuras.GetAuraDataBySpellName, unit, entry.name, "HELPFUL|PLAYER")
        if not got or (mine == nil and AurasHidden()) then return nil end
        return mine == nil, ends
      end
    end
  end
  return false
end

-- Another paladin gave them mine: the next best one that nobody gave them.
-- Theirs about to run out doesn't count: mine takes its place
-- (BTL.rescan: when that changes with time alone)
local function ScanInstead(member)
  local blessing = Assigned(member)
  if blessing == 0 or chosen[member.class] then instead[member.name] = nil return end
  -- (mine changed since: the old answer is no longer true, hidden buffs or not)
  if insteadOf[member.name] ~= blessing then
    instead[member.name], insteadOf[member.name] = nil, blessing
  end
  local taken, counts = FromOther(member.unit, blessing)
  if taken == nil then return end -- (hidden: what we knew stays)
  local other
  if taken then
    local now = GetTime()
    local lasts = counts > now
    for _, b in ipairs(Wanted(member.class, Role(member))) do
      local entry, greater = spells.blessing[b], spells.greater[b]
      if b ~= blessing and entry.known then
        local theirs, theirCounts = FromOther(member.unit, b)
        if lasts then
          if theirs == false or (theirs and theirCounts <= now) then other = b break end
        elseif theirs == false then
          -- (one of mine still on them for long: it stays, a new one would
          -- take its place)
          local mine = math.max(Expiry(member.unit, entry.name) or 0,
            greater and greater.name and Expiry(member.unit, greater.name) or 0)
          if mine - now >= db.refreshTime * 60 then other, counts = b, mine - db.refreshTime * 60 break end
        end
      end
    end
    if other then BTL.rescan = math.min(BTL.rescan or math.huge, counts) end
  end
  instead[member.name] = other
end

-- The normal and the Greater one count the same (kept under the normal name)
local function ScanMember(member)
  ScanInstead(member)
  local blessing = MyBlessing(member)
  local entry = blessing > 0 and spells.blessing[blessing]
  if not (entry and entry.name) then return end
  local key = member.name.."|"..entry.name
  -- (the dead lose it: known even while the game hides the buffs)
  if Flag(UnitIsDeadOrGhost, member.unit) then expires[key] = 0 return end
  local normalTime = Expiry(member.unit, entry.name, expires[key])
  local greater = spells.greater[blessing]
  local greaterTime = greater and greater.name and Expiry(member.unit, greater.name, expires[key])
  if normalTime == nil and greaterTime == nil then return end -- (hidden, in combat: what we knew stays)
  expires[key] = math.max(normalTime or 0, greaterTime or 0)
  -- (another paladin's, in its last quarter: as good as none, mine is due)
  local theirs, counts = FromOther(member.unit, blessing)
  if theirs and counts <= GetTime() then expires[key] = 0
  elseif theirs then BTL.rescan = math.min(BTL.rescan or math.huge, counts) end
end

-- A blessing of mine was cast: on from now, even if the game hides the buffs
local function BlessingCast(id, target)
  local info = SpellInfo(id)
  local name = info and info.name
  if not Readable(name) then return end
  for i, entry in ipairs(spells.blessing) do
    local greater = spells.greater[i] and spells.greater[i].name == name
    if greater or entry.name == name then
      local member
      for _, m in ipairs(roster) do
        if target then
          if m.name == target then member = m end
        elseif clicked and clicked.spell == name and m.unit == clicked.unit then
          member = m
        end
      end
      if not member then return end
      for _, m in ipairs(roster) do
        if m == member or (greater and m.class == member.class and not Problem(m)) then
          expires[m.name.."|"..entry.name] = GetTime() + BLESSING_TIME
          -- (the Greater one took the place of their own: cast that again)
          local theirs = spells.blessing[MyBlessing(m)]
          if greater and theirs and theirs ~= entry and theirs.name then expires[m.name.."|"..theirs.name] = 0 end
        end
      end
      Dirty()
      return
    end
  end
end

local function Symbols()
  local count = C_Item and C_Item.GetItemCount and C_Item.GetItemCount(SYMBOL_OF_KINGS) or GetItemCount(SYMBOL_OF_KINGS)
  return Readable(count) and count or 0
end

local function TimeLeft(member, spell)
  local e = expires[member.name.."|"..spell]
  if not e or e == 0 then return 0 end
  return math.max(0, e - GetTime())
end

-- Less time left than this needs casting again (sooner after a ready check:
-- everyone is together and alive, and the fight is about to start)
local readyUntil = 0
local function RefreshAt()
  local minutes = db.refreshTime
  if GetTime() < readyUntil then minutes = math.max(minutes, db.readyTime) end
  return minutes * 60
end

-- Righteous Fury and my Oath of Light: when they run out
local function ScanOwn()
  if rf.known then
    local now, before = GetTime(), rf.ends
    -- (the dead lose it: known even while the game hides the buffs)
    local dead = Flag(UnitIsDeadOrGhost, "player")
    rf.ends = dead and 0 or Expiry("player", rf.name, before, RF_TIME) or before
    -- (it was on: wanted again when it runs out or I die, but not when I took
    -- it off myself)
    if rf.ends and rf.ends > now then
      -- (left on from when I tanked: not wanted again)
      if not (rf.off and before and before > now and rf.ends <= before + 60) then
        rf.wanted, rf.off = true, nil
      end
    elseif before and before - now > 5 and not dead then rf.wanted = false end
  end
  if not oath.known then return end
  -- (nil: can't tell, in combat or too far to see; what we knew stays)
  local function Ends(member)
    if member.unit ~= "player" and Flag(UnitIsVisible, member.unit) == false then return nil end
    local ok, data = pcall(C_UnitAuras.GetAuraDataBySpellName, member.unit, oath.name, "HELPFUL|PLAYER")
    if not ok then return nil end
    if data == nil then
      if AurasHidden() then return nil end
      return 0
    end
    if not Readable(data) then return nil end
    local got, time = pcall(function () return data.expirationTime end)
    if got and Readable(time) then return time > 0 and time or math.huge end
    return nil
  end
  local unknown = false
  for _, member in ipairs(roster) do
    local ends = Ends(member)
    if ends and ends > 0 then
      oath.ends, oath.on = ends, member.name
      return
    end
    if ends == nil and (not oath.on or member.name == oath.on) then unknown = true end
  end
  if not unknown then oath.ends = 0 end
end

-- Who gets the Oath: whoever had it, otherwise the tank
local function OathTarget()
  local tank
  for _, member in ipairs(roster) do
    if not Problem(member) then
      if member.name == oath.on then return member end
      if not tank and member.name ~= me and IsTank(member.unit) then tank = member end
    end
  end
  return tank
end

-- What to remind of: { entry, left } (left 0: not on)
local reminders = {}
local function BuildReminders()
  wipe(reminders)
  if Flag(UnitIsDeadOrGhost, "player") then return end
  local limit = db.remindTime * 60
  if GetTime() < readyUntil then limit = math.max(limit, db.readyTime * 60) end
  -- (not on at all: no reminder in town or alone, unless there is a fight)
  local fighting = InCombatLockdown()
  local matters = fighting or (IsInGroup() and not IsResting())
  local function Check(entry)
    if not entry.ends then return end
    local left = math.max(0, entry.ends - GetTime())
    if left < limit and (left > 0 or matters) then
      reminders[#reminders + 1] = { entry = entry, left = left }
    end
  end
  if rf.known and (db.remindRF == "always" or (db.remindRF == "auto" and not rf.off and (rf.wanted or holyShield.known or IsTank("player")))) then
    Check(rf)
  end
  -- (alone, the Oath has nobody to protect)
  if oath.known and db.remindOath and IsInGroup() then Check(oath) end
end

-- What I have to give: { blessing, spell, members = {...} } for each class,
-- and the players with a blessing of their own
local tasks = {}

local function BuildTasks()
  wipe(tasks)
  local symbols = Symbols()
  local refreshAt = RefreshAt()
  BTL.symbols = symbols
  for _, member in ipairs(roster) do
    local blessing, own, taken = MyBlessing(member)
    -- (theirs is the same as the class' after all: one button for all of them)
    if own and assign[me] and assign[me][member.class] == blessing then own, taken = false, nil end
    local entry = blessing > 0 and spells.blessing[blessing]
    if entry and entry.known and entry.name then
      local key = taken and ("instead|"..member.class.."|"..blessing) or own and ("own|"..member.class.."|"..blessing) or member.class
      local task = tasks[key]
      if not task then
        task = { class = member.class, blessing = blessing, spell = entry.name, icon = entry.icon,
          own = own, members = {}, key = key, taken = taken and spells.blessing[taken].name }
        tasks[key] = task
      end
      task.members[#task.members + 1] = member
    end
  end
  for _, task in pairs(tasks) do
    -- (missing: needs casting; none: of those, the ones without it at all)
    task.missing, task.none, task.lowest, task.next, task.lowestUnit = 0, 0, nil, nil, nil
    local nextFar
    for _, member in ipairs(task.members) do
      local problem = Problem(member)
      local left = TimeLeft(member, task.spell)
      member.left, member.problem = left, problem
      if problem ~= "offline" and problem ~= "dead" then
        if left < refreshAt then
          task.missing = task.missing + 1
          if left <= 0 then task.none = task.none + 1 end
          if problem == "far" then
            nextFar = nextFar or member
          elseif not task.next or left < task.next.left then
            task.next = member
          end
        end
        if not task.lowest or left < task.lowest then
          task.lowest, task.lowestUnit = left, member
        end
      end
    end
    task.next = task.next or nextFar
    -- (only running out: nobody is without it yet)
    task.soon = task.missing > 0 and task.none == 0
    task.urgent = task.soon and task.lowest < URGENT_AT

    -- The Greater Blessing, for a class: cast on anyone of it close by,
    -- it reaches the whole class
    task.gspell, task.gicon, task.gtarget = nil, nil, nil
    local greater = spells.greater[task.blessing]
    -- (one of the class dead or far: no Greater yet, it would miss them and
    -- cost a Symbol of Kings again later; offline ones aren't waited for)
    task.waiting = 0
    for _, member in ipairs(task.members) do
      if member.problem == "dead" or member.problem == "far" then task.waiting = task.waiting + 1 end
    end
    -- (only one needs it: the normal one lasts as long and costs nothing)
    task.single = db.saveSymbols and (task.missing == 1 or #task.members == 1)
    if not db.waitAll then task.waiting = 0 end
    if not task.own and task.waiting == 0 and not task.single
      and greater and greater.known and greater.name and symbols > 0 then
      task.gspell, task.gicon = greater.name, greater.icon
      if task.next and task.next.problem ~= "far" then
        task.gtarget = task.next
      else
        for _, member in ipairs(task.members) do
          if not member.problem then task.gtarget = member break end
        end
      end
    end
  end
  -- (the Greater one reaches the whole class: single players' own come after
  -- it, or it would take their place)
  for _, task in pairs(tasks) do
    local class = task.own and tasks[task.class]
    task.after = class and class.gspell and class.gtarget and class.missing > 0 or false
  end
end

local function SortedTasks()
  local list = {}
  for _, task in pairs(tasks) do
    list[#list + 1] = task
  end
  table.sort(list, function (a, b)
    if a.class ~= b.class then return a.class < b.class end
    return tostring(a.key) < tostring(b.key)
  end)
  return list
end

------------------------------------------------------------------------
-- The bar

-- The buttons' text: the size, font and outline of the options
local texts = {}
local FONTS = {
  friz = "Fonts\\FRIZQT__.TTF", arial = "Fonts\\ARIALN.TTF",
  morpheus = "Fonts\\MORPHEUS.TTF", skurri = "Fonts\\SKURRI.TTF",
}
local function StyleText(text)
  local base = texts[text]
  local flags = base.flags
  if db.outline == "none" then flags = "" elseif db.outline ~= "default" then flags = db.outline end
  text:SetFont(FONTS[db.font] or base.font, base.size * db.textSize / 100, flags)
end
local function AddText(text)
  local font, size, flags = text:GetFont()
  texts[text] = { font = font, size = size, flags = flags or "" }
  StyleText(text)
end

local function Style(button, size)
  button:SetSize(size, size)
  button.icon = button:CreateTexture(nil, "ARTWORK")
  button.icon:SetAllPoints()
  button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  button.border = button:CreateTexture(nil, "BACKGROUND")
  button.border:SetPoint("TOPLEFT", -1, 1)
  button.border:SetPoint("BOTTOMRIGHT", 1, -1)
  button.border:SetColorTexture(0, 0, 0, 0.9)
  button.text = button:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
  button.text:SetPoint("BOTTOMRIGHT", -1, 2)
  AddText(button.text)
  button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
end

-- Lit while something needs doing: a gold edge
local function Need(button, on, red)
  if on then
    if red then button.border:SetColorTexture(0.9, 0.15, 0.1, 1)
    else button.border:SetColorTexture(1, 0.82, 0.25, 1) end
  else
    button.border:SetColorTexture(0, 0, 0, 0.9)
  end
end

-- A soft light around the icon: something to look at
-- (a thin edge in that colour, with two comets of light going round it: round
-- soft dots, close enough together to be seen as one, smaller towards the tail)
local GLOW_DOT = "Interface\\AddOns\\ByTheLight\\Glow"
local TRAILS, TRAIL_DOTS, LAP = 2, 18, 2.2 -- LAP: seconds for one turn
local TAIL = 0.3 -- how much of the turn a tail covers
local function MoveTrails(glow, elapsed)
  glow.since = (glow.since or 0) + elapsed
  if glow.since < 0.016 then return end -- (60 times a second at most)
  glow.turn = ((glow.turn or 0) + glow.since / (glow.lap or LAP)) % 1
  glow.since = 0
  local w, h = glow:GetSize()
  if w ~= glow.w or h ~= glow.h then
    -- (as big as the icon asks for)
    glow.w, glow.h = w, h
    local size = math.max(8, math.min(w, h) * 0.24)
    for _, dot in ipairs(glow.dots) do dot:SetSize(size * dot.scale, size * dot.scale) end
  end
  -- (round the corners, not sharp at them)
  local radius = math.min(w, h) * 0.14
  local sw, sh, arc = w - 2 * radius, h - 2 * radius, radius * math.pi / 2
  local side1, side2 = sw + arc, sh + arc
  local around = 2 * (side1 + side2)
  for i = 1, glow.moving or #glow.dots do
    local dot = glow.dots[i]
    local s = ((glow.turn + dot.offset) % 1) * around
    -- (the second half of the turn is the first one, seen from the other corner)
    local back = s >= side1 + side2
    if back then s = s - side1 - side2 end
    local x, y
    if s < sw then x, y = radius + s, 0
    elseif s < side1 then
      local angle = (s - sw) / radius
      x, y = w - radius + radius * math.sin(angle), radius - radius * math.cos(angle)
    elseif s < side1 + sh then x, y = w, radius + s - side1
    else
      local angle = (s - side1 - sh) / radius
      x, y = w - radius + radius * math.cos(angle), h - radius + radius * math.sin(angle)
    end
    if back then x, y = w - x, h - y end
    dot:SetPoint("CENTER", glow, "TOPLEFT", x, -y)
  end
end

-- (plain: only one trail, in the colour as it is; lap: seconds for one turn)
local function Glow(button, r, g, b, plain, lap)
  if not button.glow then
    local glow = CreateFrame("Frame", nil, button)
    local pad = button.glowPad or 2
    glow:SetPoint("TOPLEFT", -pad, pad)
    glow:SetPoint("BOTTOMRIGHT", pad, -pad)
    glow:SetFrameLevel(button:GetFrameLevel() + 5)
    glow.edges = {}
    local function Edge(p1, p2, w, h)
      local t = glow:CreateTexture(nil, "OVERLAY", nil, 1)
      t:SetPoint(p1)
      t:SetPoint(p2)
      if w then t:SetWidth(w) else t:SetHeight(h) end
      glow.edges[#glow.edges + 1] = t
    end
    Edge("TOPLEFT", "TOPRIGHT", nil, 1)
    Edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
    Edge("TOPLEFT", "BOTTOMLEFT", 1, nil)
    Edge("TOPRIGHT", "BOTTOMRIGHT", 1, nil)
    glow.dots = {}
    for trail = 1, TRAILS do
      for i = 1, TRAIL_DOTS do
        local dot = glow:CreateTexture(nil, "OVERLAY", nil, 2)
        dot:SetTexture(GLOW_DOT)
        -- (between two pixels too, or it would shake as it goes)
        if dot.SetSnapToPixelGrid then dot:SetSnapToPixelGrid(false) end
        if dot.SetTexelSnappingBias then dot:SetTexelSnappingBias(0) end
        -- (the head big and bright, the tail thin and fading)
        local tail = (i - 1) / TRAIL_DOTS
        dot.offset = (trail - 1) / TRAILS - tail * TAIL
        dot.scale = 1 - 0.6 * tail
        dot.alpha = (1 - tail) ^ 1.5
        glow.dots[#glow.dots + 1] = dot
      end
    end
    glow:SetScript("OnUpdate", MoveTrails)
    button.glow = glow
  end
  if r then
    button.glow.lap = lap
    local light = plain and 0 or 0.25
    for _, t in ipairs(button.glow.edges) do t:SetColorTexture(r, g, b, plain and 0 or 0.85) end
    button.glow.moving = plain and TRAIL_DOTS or #button.glow.dots
    for i, dot in ipairs(button.glow.dots) do
      dot:SetShown(i <= button.glow.moving)
      -- (the head nearly white, the tail in the colour)
      local white = light + (1 - light) * 0.6 * math.max(0, 1 - ((i - 1) % TRAIL_DOTS) / 4)
      dot:SetVertexColor(r + (1 - r) * white, g + (1 - g) * white, b + (1 - b) * white, dot.alpha)
    end
    -- (seen in full even on a half seen button)
    button.glow:SetIgnoreParentAlpha(plain or false)
    button.glow:Show()
  else
    button.glow:Hide()
  end
end

local function Movable(button)
  button:RegisterForDrag("LeftButton")
  -- (shift: moving the bar, nothing cast)
  button:SetAttribute("shift-type1", "btlmove")
  button:SetAttribute("shift-type2", "btlmove")
  button:SetScript("OnDragStart", function ()
    if IsShiftKeyDown() and not db.locked and not InCombatLockdown() then holder:StartMoving() end
  end)
  button:SetScript("OnDragStop", function ()
    holder:StopMovingOrSizing()
    local point, _, relativePoint, x, y = holder:GetPoint(1)
    db.point = { point, relativePoint, x, y }
  end)
end

-- Runs inside the game's secure code, so it works in a fight too: each click
-- takes the next player of the button's queue, passing over the dead. (On the
-- way down only: the cast comes with the press or the release, and both have
-- to find the same player.)
local STEP = [[
  if not down or IsShiftKeyDown() then return end
  local side
  if button == "LeftButton" and self:GetAttribute("btl-left") then side = "1"
  elseif button == "RightButton" and self:GetAttribute("btl-right") then side = "2"
  else return end
  local count = self:GetAttribute("btl-count") or 0
  local i = self:GetAttribute("btl-index") or 0
  for step = 1, count do
    i = i % count + 1
    local unit = self:GetAttribute("btl-unit" .. i)
    if unit and SecureCmdOptionParse("[@" .. unit .. ",help,nodead]") then
      self:SetAttribute("btl-index", i)
      self:SetAttribute("spell" .. side, self:GetAttribute("btl-spell" .. i))
      self:SetAttribute("unit" .. side, unit)
      return
    end
  end
]]

local function SecureButton(name, parent, size)
  local button = CreateFrame("Button", name, parent, "SecureActionButtonTemplate")
  button:RegisterForClicks("AnyUp", "AnyDown")
  Style(button, size)
  Movable(button)
  SecureHandlerWrapScript(button, "OnClick", button, STEP)
  -- (what was asked for, and the next one shown at once)
  button:HookScript("PostClick", function (self, mouse, down)
    local side = mouse == "LeftButton" and "1" or mouse == "RightButton" and "2"
    if not (down and side) then return end
    local unit, spell = self:GetAttribute("unit"..side), self:GetAttribute("spell"..side)
    if unit and spell then clicked = { unit = unit, spell = spell } end
    Dirty()
  end)
  return button
end

-- (only what changed: this runs once a second)
local function SetAttr(button, key, value)
  if button:GetAttribute(key) ~= value then button:SetAttribute(key, value) end
end

-- left, right: which mouse buttons go through the queue
local function SetQueue(button, list, left, right)
  button.queue = list
  for i, entry in ipairs(list) do
    SetAttr(button, "btl-spell"..i, entry.spell)
    SetAttr(button, "btl-unit"..i, entry.member.unit)
  end
  SetAttr(button, "btl-count", #list)
  SetAttr(button, "btl-index", 0)
  SetAttr(button, "btl-left", left)
  SetAttr(button, "btl-right", right)
end

-- Who the next click is for (the same choice as STEP's)
local function NextEntry(button)
  local list = button.queue
  if not list then return end
  local i = button:GetAttribute("btl-index") or 0
  for _ = 1, #list do
    i = i % #list + 1
    if list[i].member.problem ~= "dead" then return list[i] end
  end
end

-- A task's players who need it, for the queue. For a fight (it can't change
-- during it) the far and the dead too, after the others: they may come back
local function AddNeeding(queue, task, fighting)
  local refreshAt, far = RefreshAt(), false
  for _, member in ipairs(task.members) do
    local problem = member.problem
    if member.left < refreshAt and problem ~= "offline" then
      if not problem or fighting then
        queue[#queue + 1] = { member = member, spell = task.spell, icon = task.icon,
          left = member.left, late = problem ~= nil, after = task.after, order = #queue }
      elseif problem == "far" then
        far = true
      end
    end
  end
  return far
end

local function SortQueue(queue)
  table.sort(queue, function (a, b)
    if a.late ~= b.late then return b.late end
    if (a.after or false) ~= (b.after or false) then return b.after end
    if a.left ~= b.left then return a.left < b.left end
    return a.order < b.order
  end)
end

local function Tooltip(owner, build)
  owner:SetScript("OnEnter", function (self)
    -- (to the side: above the bar opens the list of players)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    build(self)
    GameTooltip:Show()
    if self.OnHover then self:OnHover() end
  end)
  owner:SetScript("OnLeave", function () GameTooltip:Hide() end)
end

local function MemberLine(member, spell)
  local r, g, b = ClassColor(member.class)
  local state
  if member.problem == "offline" then state = "|cff888888offline|r"
  elseif member.problem == "dead" then state = "|cff888888dead|r"
  else
    local left = TimeLeft(member, spell)
    state = left <= 0 and "|cffff4040missing|r" or ((left < RefreshAt() and "|cffffd040" or "|cff80ff80")..FormatTime(left).."|r")
    if member.problem == "far" then state = state.." |cff888888(far)|r" end
  end
  GameTooltip:AddDoubleLine(FirstName(member.name), state, r, g, b)
end

-- The players of one class, on hover (out of combat only: the game doesn't
-- let addons show casting buttons during a fight)
local flyoutButtons = {}

local function FlyoutButton(i)
  local button = flyoutButtons[i]
  if button then return button end
  button = CreateFrame("Button", nil, flyout, "SecureActionButtonTemplate")
  button:RegisterForClicks("AnyUp", "AnyDown")
  Style(button, MEMBER_SIZE)
  button.name = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  button.name:SetPoint("LEFT", button, "RIGHT", 4, 0)
  Tooltip(button, function (self)
    if self.member then
      GameTooltip:AddLine(self.spell or "", 1, 0.82, 0.25)
      MemberLine(self.member, self.spell)
    end
  end)
  flyoutButtons[i] = button
  return button
end

local function HideFlyout()
  if flyout and flyout:IsShown() and not InCombatLockdown() then flyout:Hide() end
end

local function ShowFlyout(classButton)
  local task = classButton.task
  if InCombatLockdown() or not task then return end
  flyout:ClearAllPoints()
  if db.classDir == "up" or db.classDir == "down" then
    -- (a column of classes: the players beside it, under the tooltip)
    flyout:SetPoint("TOPLEFT", classButton, "TOPRIGHT", db.edge + 3, 0)
  else
    flyout:SetPoint("BOTTOMLEFT", classButton, "TOPLEFT", 0, GAP + 2)
  end
  flyout.owner = classButton
  for i, member in ipairs(task.members) do
    local button = FlyoutButton(i)
    button.member, button.spell = member, task.spell
    -- (far: no cast)
    button:SetAttribute("type", member.problem ~= "far" and "spell" or nil)
    button:SetAttribute("spell", task.spell)
    button:SetAttribute("unit", member.unit)
    button.icon:SetTexture(task.icon)
    local left = TimeLeft(member, task.spell)
    local out = member.problem == "dead" or member.problem == "offline"
    button.icon:SetDesaturated(out)
    button.icon:SetAlpha((out or member.problem == "far") and 0.45 or 1)
    button.text:SetText(left > 0 and FormatTime(left) or "")
    Need(button, not out and left < RefreshAt(), left <= 0)
    button.name:SetText(FirstName(member.name))
    button.name:SetTextColor(ClassColor(member.class))
    button:ClearAllPoints()
    button:SetPoint("BOTTOMLEFT", flyout, "BOTTOMLEFT", 0, (i - 1) * (MEMBER_SIZE + GAP))
    button:Show()
  end
  for i = #task.members + 1, #flyoutButtons do flyoutButtons[i]:Hide() end
  flyout:SetSize(MEMBER_SIZE, #task.members * (MEMBER_SIZE + GAP))
  flyout:Show()
end

-- The players' list, kept up to date while open (just blessed one: shown at
-- once). In a fight only what it shows changes: its buttons can't
local function UpdateFlyout()
  if not (flyout and flyout:IsShown() and flyout.owner) then return end
  local owner = flyout.owner
  if not InCombatLockdown() then
    if owner:IsShown() and owner.task then ShowFlyout(owner) else HideFlyout() end
    return
  end
  for _, button in ipairs(flyoutButtons) do
    if button:IsShown() and button.member then
      local member = button.member
      local left = TimeLeft(member, button.spell)
      local out = member.problem == "dead" or member.problem == "offline"
      button.text:SetText(left > 0 and FormatTime(left) or "")
      Need(button, not out and left < RefreshAt(), left <= 0)
    end
  end
end

-- The class colour round a button, as thick as the options say
local function ClassEdge(button)
  local pad = db.edge + 1
  button.border:ClearAllPoints()
  button.border:SetPoint("TOPLEFT", -pad, pad)
  button.border:SetPoint("BOTTOMRIGHT", pad, -pad)
  button.glowPad = pad + 3 -- (the light: outside it)
  if button.glow then
    button.glow:ClearAllPoints()
    button.glow:SetPoint("TOPLEFT", -button.glowPad, button.glowPad)
    button.glow:SetPoint("BOTTOMRIGHT", button.glowPad, -button.glowPad)
  end
end

-- The class on its button too, for who'd rather not tell it by the colour
-- (the options: its icon in a corner, its name over the top, a medal on the
-- edge, half the button, a card that turns, or a ribbon at the bottom)
local ROUND = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local SHORT = { "WAR", "ROG", "PRI", "DRU", "PAL", "HUN", "MAG", "LOCK", "SHA" }
local FLIP_EVERY, FLIP_TIME = 4, 0.3 -- (a turn: seconds between two, and how long it takes)

-- (a texture of the button, in a round shape when the game can)
local function Round(button, layer, sub)
  local t = button:CreateTexture(nil, "OVERLAY", nil, sub)
  if button.CreateMaskTexture and t.AddMaskTexture then
    local mask = button:CreateMaskTexture()
    mask:SetTexture(ROUND, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(t)
    t:AddMaskTexture(mask)
  end
  return t
end

-- The card: one frame turns all of them, and only while one is shown
local flipper = CreateFrame("Frame")
flipper:Hide()
flipper.buttons = {}
flipper:SetScript("OnUpdate", function (self, elapsed)
  self.since = (self.since or 0) + elapsed
  if self.since < 0.03 then return end
  self.since = 0
  local any = false
  for button in pairs(self.buttons) do
    if button:IsVisible() and db.classMark == "flip" then
      any = true
      -- (each a little after the one before, not all at once)
      local t = (GetTime() + (button.class or 0) * 0.3) % (2 * FLIP_EVERY)
      local back = t >= FLIP_EVERY -- (the class side)
      local into = t % FLIP_EVERY
      -- (how wide the face is: 1 flat, 0 edge on, half way through a turn)
      local open = into < FLIP_TIME and math.abs(1 - 2 * into / FLIP_TIME) or 1
      if into < FLIP_TIME / 2 then back = not back end
      local face = button.markFace
      if back or open < 1 then
        local w, h = button:GetSize()
        local inset = w / 2 * (1 - open)
        face:ClearAllPoints()
        face:SetPoint("TOPLEFT", inset, 0)
        face:SetPoint("BOTTOMRIGHT", -inset, 0)
        if back then
          SetClassIcon(face, button.class)
          face:SetDesaturated(false)
        else
          face:SetTexture(button.icon:GetTexture())
          face:SetTexCoord(0.08, 0.92, 0.08, 0.92)
          face:SetDesaturated(button.icon:IsDesaturated())
        end
        face:Show()
        button.markCover:Show()
      else
        face:Hide()
        button.markCover:Hide()
      end
    end
  end
  if not any then self:Hide() end
end)

-- The medal's size and how high its middle is over the button's top
local function MedalSize(w, pad)
  local width = math.floor(w + 0.5)
  local size = math.floor(width * 0.66 + 0.5)
  -- (same odd or even as the button, so it sits right in the middle)
  if (width - size) % 2 == 1 then size = size + 1 end
  -- (mostly above the button: only its bottom quarter covers it)
  return size, math.floor(size / 4 + 0.5) + pad
end

local function RibbonHeight(w)
  return math.max(9, math.floor(w * 0.28 + 0.5))
end

-- How far a class button reaches past its top and its bottom: its edge,
-- or the medal over it, or the ribbon under it
local function MarkReach(w, pad)
  local above, below = pad, pad
  if db.classMark == "medal" then
    local size, up = MedalSize(w, pad)
    above = math.max(pad, up + (size + 6) / 2) -- (6: the outer black circle)
  elseif db.classMark == "ribbon" then
    below = pad + RibbonHeight(w)
  end
  return math.ceil(above), below
end

local function ClassMark(button)
  local mark = db.classMark
  local w = button:GetWidth()
  local pad = db.edge + 1
  -- (the count over everything)
  button.text:SetDrawLayer("OVERLAY", 7)

  if mark == "icon" and not button.markIcon then
    button.markIcon = button:CreateTexture(nil, "OVERLAY", nil, 3)
    button.markIcon:SetPoint("TOPLEFT", -1, 1)
    SetClassIcon(button.markIcon, button.class)
    button.markBack = button:CreateTexture(nil, "OVERLAY", nil, 2)
    button.markBack:SetPoint("TOPLEFT", button.markIcon, "TOPLEFT", -1, 1)
    button.markBack:SetPoint("BOTTOMRIGHT", button.markIcon, "BOTTOMRIGHT", 1, -1)
    button.markBack:SetColorTexture(0, 0, 0, 1)
  end
  if button.markIcon then
    local size = math.floor(w * 0.42 + 0.5)
    button.markIcon:SetSize(size, size)
    button.markIcon:SetShown(mark == "icon")
    button.markBack:SetShown(mark == "icon")
  end

  if mark == "name" and not button.markName then
    button.markName = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    button.markName:SetDrawLayer("OVERLAY", 6)
    button.markName:SetPoint("TOP", 0, -1)
    button.markName:SetWordWrap(false)
    button.markName:SetFont((button.markName:GetFont()), 8, "OUTLINE")
    AddText(button.markName)
    button.markName:SetText((LOCALIZED_CLASS_NAMES_MALE or {})[CLASSES[button.class]] or CLASSES[button.class])
    button.markName:SetTextColor(ClassColor(button.class))
  end
  if button.markName then
    button.markName:SetWidth(w + 12)
    button.markName:SetShown(mark == "name")
  end

  -- The medal: the class icon in a circle of its colour, on the top edge
  -- (black outside, a thin ring in the class colour, a thin black line
  -- inside it: the ring stands out from the icon and from what is behind)
  if mark == "medal" and not button.medal then
    button.medalOut = Round(button, "OVERLAY", 2)
    button.medalOut:SetColorTexture(0, 0, 0, 1)
    button.medalRing = Round(button, "OVERLAY", 3)
    button.medalRing:SetColorTexture(StrongClassColor(button.class))
    button.medalIn = Round(button, "OVERLAY", 4)
    button.medalIn:SetColorTexture(0, 0, 0, 1)
    button.medal = Round(button, "OVERLAY", 5)
    SetClassIcon(button.medal, button.class)
  end
  if button.medal then
    local size, up = MedalSize(w, pad)
    -- (how much bigger than the icon each circle is: a 1 pixel black line,
    -- a 1 pixel ring in the class colour, a 1 pixel black line)
    local grow = { [button.medal] = 0, [button.medalIn] = 2, [button.medalRing] = 4, [button.medalOut] = 6 }
    for t, more in pairs(grow) do
      t:ClearAllPoints()
      t:SetPoint("CENTER", button, "TOP", 0, up)
      t:SetSize(size + more, size + more)
      t:SetShown(mark == "medal")
    end
  end

  -- Half: the class in the top left half, a gold line across
  if mark == "half" and not button.halfIcon then
    button.halfIcon = button:CreateTexture(nil, "OVERLAY", nil, 3)
    button.halfIcon:SetAllPoints()
    SetClassIcon(button.halfIcon, button.class)
    button.halfLine = button:CreateTexture(nil, "OVERLAY", nil, 4)
    button.halfLine:SetPoint("CENTER")
    button.halfLine:SetColorTexture(1, 0.82, 0.25, 1)
  end
  if button.halfIcon then
    local can = button.halfIcon.SetVertexOffset and button.halfLine.SetRotation
    if can then
      -- (the bottom right corner folded onto the bottom left one: a triangle)
      button.halfIcon:SetVertexOffset(4, -w, 0)
      button.halfLine:SetSize(w * 1.414, 2)
      button.halfLine:SetRotation(math.pi / 4)
    end
    button.halfIcon:SetShown(mark == "half" and can and true or false)
    button.halfLine:SetShown(mark == "half" and can and true or false)
  end

  -- The card: turns between the blessing and the class
  if mark == "flip" and not button.markFace then
    button.markCover = button:CreateTexture(nil, "OVERLAY", nil, 2)
    button.markCover:SetAllPoints()
    button.markCover:SetColorTexture(0, 0, 0, 1)
    button.markFace = button:CreateTexture(nil, "OVERLAY", nil, 3)
    button.markCover:Hide()
    button.markFace:Hide()
    flipper.buttons[button] = true
  end
  if button.markFace and mark ~= "flip" then
    button.markCover:Hide()
    button.markFace:Hide()
  end
  if mark == "flip" then flipper:Show() end

  -- The ribbon: under the button, in the class colour, with its short name
  -- (it hangs below the edge, so the blessing's icon stays clear)
  if mark == "ribbon" and not button.ribbon then
    button.ribbon = button:CreateTexture(nil, "OVERLAY", nil, 3)
    button.ribbon:SetColorTexture(StrongClassColor(button.class))
    button.ribbonText = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    button.ribbonText:SetDrawLayer("OVERLAY", 4)
    button.ribbonText:SetFont((button.ribbonText:GetFont()), 8, "")
    AddText(button.ribbonText)
    button.ribbonText:SetText(SHORT[button.class] or "")
    button.ribbonText:SetTextColor(0.08, 0.06, 0.03)
    button.ribbonText:SetShadowOffset(0, 0)
  end
  if button.ribbon then
    button.ribbon:ClearAllPoints()
    button.ribbon:SetPoint("TOPLEFT", button, "BOTTOMLEFT", -pad, -pad)
    button.ribbon:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", pad, -pad)
    button.ribbon:SetHeight(RibbonHeight(w))
    button.ribbonText:SetPoint("CENTER", button.ribbon, "CENTER", 0, 0)
    button.ribbon:SetShown(mark == "ribbon")
    button.ribbonText:SetShown(mark == "ribbon")
  end
  button.text:ClearAllPoints()
  button.text:SetPoint("BOTTOMRIGHT", -1, 2)
end

-- (key: the class, or a second button for those of it who get another blessing)
local function ClassButton(key, class)
  local button = classButtons[key]
  if button then return button end
  button = SecureButton(nil, classRow, SIZE)
  button.class, button.key = class, key
  button:SetAttribute("type", "spell")
  -- (the class: the edge in its colour)
  -- (thick, with a thin black line inside so it stands out from the icon)
  ClassEdge(button)
  button.border:SetColorTexture(StrongClassColor(class))
  button.inner = button:CreateTexture(nil, "BACKGROUND", nil, 1)
  button.inner:SetPoint("TOPLEFT", -1, 1)
  button.inner:SetPoint("BOTTOMRIGHT", 1, -1)
  button.inner:SetColorTexture(0, 0, 0, 1)
  Tooltip(button, function (self)
    local task = self.task
    if not task then return end
    local className = (LOCALIZED_CLASS_NAMES_MALE or {})[CLASSES[self.class]]
    if className then GameTooltip:AddDoubleLine(task.gspell or task.spell, className, 1, 0.82, 0.25, ClassColor(self.class))
    else GameTooltip:AddLine(task.gspell or task.spell, 1, 0.82, 0.25) end
    for _, member in ipairs(task.members) do MemberLine(member, task.spell) end
    if self.far then GameTooltip:AddLine("Too far to bless", 1, 0.6, 0.2) end
    GameTooltip:AddLine(" ")
    if task.gspell then
      GameTooltip:AddLine("Left click: Greater Blessing, the whole class ("..(BTL.symbols or 0).." Symbols of Kings)", 0.7, 0.7, 0.7)
      GameTooltip:AddLine("Right click: normal blessing, whoever has least time left", 0.7, 0.7, 0.7)
    else
      GameTooltip:AddLine("Left click: whoever needs it", 0.7, 0.7, 0.7)
      GameTooltip:AddLine("Right click: whoever has least time left", 0.7, 0.7, 0.7)
      local greater = spells.greater[task.blessing]
      if task.taken then
        GameTooltip:AddLine("Another paladin already gave "..task.taken, 0.5, 1, 0.5, true)
      elseif task.own then
        GameTooltip:AddLine("Their own blessing: the rest of the class gets another", 0.5, 1, 0.5, true)
      elseif task.waiting > 0 and greater and greater.known and (BTL.symbols or 0) > 0 then
        GameTooltip:AddLine("Greater waits: "..task.waiting.." of this class dead or far", 1, 0.6, 0.2, true)
      elseif greater and greater.known and (BTL.symbols or 0) == 0 then
        GameTooltip:AddLine("No Symbol of Kings: normal blessings only", 1, 0.3, 0.25)
      elseif task.single and greater and greater.known then
        GameTooltip:AddLine("Only one needs it: normal blessing, no Symbol of Kings used", 0.5, 1, 0.5, true)
      end
    end
    GameTooltip:AddLine("Hover: one player", 0.7, 0.7, 0.7)
    if not db.locked then GameTooltip:AddLine("Shift + drag: move", 0.7, 0.7, 0.7) end
  end)
  button.OnHover = ShowFlyout
  classButtons[key] = button
  return button
end

-- The blessing buttons can be kept for raids (the options)
local function BlessingsHidden()
  if IsInRaid() then return false end
  if IsInGroup() then return db.hideParty end
  return db.hideSolo
end

-- The cast targets: only out of combat (fighting: the last time before a fight)
local function UpdateSecure(fighting)
  if InCombatLockdown() then return false end
  if holder.scale ~= db.scale then
    holder.scale = db.scale
    holder:SetScale(db.scale)
  end
  local list = SortedTasks()

  -- The next ones to buff, anywhere
  local queue = {}
  autoButton.far = false
  for _, task in pairs(tasks) do
    if task.gspell and task.gtarget and task.missing > 0 then
      -- (a whole class missing it: the Greater one)
      queue[#queue + 1] = { member = task.gtarget, spell = task.gspell, icon = task.gicon,
        left = task.lowest or 0, late = false, order = #queue }
    elseif AddNeeding(queue, task, fighting) then
      autoButton.far = true
    end
  end
  SortQueue(queue)
  -- (Righteous Fury and the Oath come before the blessings)
  for i = #reminders, 1, -1 do
    local entry = reminders[i].entry
    local member
    if entry == oath then member = OathTarget()
    else
      for _, m in ipairs(roster) do if m.name == me then member = m end end
    end
    if member then table.insert(queue, 1, { member = member, spell = entry.name, icon = entry.icon }) end
  end
  SetQueue(autoButton, queue, true, nil)
  local best = queue[1]
  SetAttr(autoButton, "type1", best and "spell" or nil)
  SetAttr(autoButton, "spell1", best and best.spell or nil)
  SetAttr(autoButton, "unit1", best and best.member.unit or nil)

  -- Righteous Fury: on with a click, off with a right click
  rfButton:SetAttribute("type1", "spell")
  rfButton:SetAttribute("spell1", rf.name)
  rfButton:SetAttribute("type2", "macro")
  rfButton:SetAttribute("macrotext2", rf.name and ("/cancelaura "..rf.name) or nil)

  -- The seal: cast with a click, the next one with a right click
  local seal = db.seal and spells.seal[db.seal]
  if not (seal and seal.known) then
    db.seal = nil
    for i, entry in ipairs(spells.seal) do
      if entry.known then db.seal, seal = i, entry break end
    end
  end
  sealButton.spell = seal and seal.known and seal.name or nil
  sealButton:SetAttribute("type1", sealButton.spell and "spell" or nil)
  sealButton:SetAttribute("spell1", sealButton.spell)

  -- One button for each class I bless
  local shown = {}
  local x = 0
  local function Place(button)
    button:ClearAllPoints()
    button:SetPoint("LEFT", holder, "LEFT", x, 0)
    button:Show()
    x = x + SIZE + GAP
  end
  local hidden = BlessingsHidden()
  if hidden then autoButton:Hide() else Place(autoButton) end
  if rf.known and db.showRF then Place(rfButton) else rfButton:Hide() end
  if sealButton.spell and db.showSeal then Place(sealButton) else sealButton:Hide() end
  holder:SetSize(math.max(SIZE, x - GAP), SIZE)

  -- The classes: a row of their own, over the bar, with those that still need
  -- my blessing (all of them with /btl classes)
  x = 0
  local pad, dir = db.edge + 1, db.classDir
  -- (the medal goes over a button and the ribbon under it: room for them)
  local above, below = MarkReach(SIZE, pad)
  local upDown = dir == "up" or dir == "down"
  local across = upDown and above + below or 2 * pad
  if classRow.pad ~= pad or classRow.dir ~= dir or classRow.above ~= above or classRow.below ~= below then
    classRow.pad, classRow.dir, classRow.above, classRow.below = pad, dir, above, below
    -- (under the bar: what is over the first button must not touch it; over
    -- the bar: what is under them)
    local away = GAP + (dir == "down" and above or below) + 4
    classRow:ClearAllPoints()
    if dir == "down" then classRow:SetPoint("TOPLEFT", holder, "BOTTOMLEFT", 0, -away)
    elseif dir == "left" then classRow:SetPoint("BOTTOMRIGHT", autoButton, "TOPRIGHT", 0, away)
    else classRow:SetPoint("BOTTOMLEFT", holder, "TOPLEFT", 0, away) end
    for _, button in pairs(classButtons) do ClassEdge(button) end
  end
  local function PlaceClass(button, size)
    button:SetSize(size, size)
    button:ClearAllPoints()
    if dir == "up" then button:SetPoint("BOTTOM", classRow, "BOTTOM", 0, x)
    elseif dir == "down" then button:SetPoint("TOP", classRow, "TOP", 0, -x)
    elseif dir == "left" then button:SetPoint("RIGHT", classRow, "RIGHT", -x, 0)
    else button:SetPoint("LEFT", classRow, "LEFT", x, 0) end
    button:Show()
    x = x + size + GAP + across + 5 -- (room for the light)
  end
  for _, task in ipairs(list) do
    if not hidden and (task.missing > 0 or db.showClasses) then
    local button = ClassButton(task.key, task.class)
    button.task = task
    -- Left: the Greater Blessing (or the normal one without it); right: normal
    local left = task.gtarget or task.next or task.lowestUnit
    if not task.gspell then left = task.next or task.lowestUnit end
    local right = task.next or task.lowestUnit
    -- (far: no cast)
    if left and left.problem == "far" then left = nil end
    if right and right.problem == "far" then right = nil end
    button.far = not left
    button:SetAttribute("spell1", left and (task.gspell or task.spell) or nil)
    button:SetAttribute("unit1", left and left.unit or nil)
    button:SetAttribute("spell2", right and task.spell or nil)
    button:SetAttribute("unit2", right and right.unit or nil)
    local needing = {}
    AddNeeding(needing, task, fighting)
    SortQueue(needing)
    button.greater = task.gspell ~= nil
    SetQueue(button, needing, not button.greater or nil, true)
    PlaceClass(button, task.soon and SOON_SIZE or SIZE)
    shown[task.key] = true
    end
  end
  for key, button in pairs(classButtons) do
    if not shown[key] then
      button:Hide()
      button.task = nil
    end
  end
  return true
end

------------------------------------------------------------------------
-- The auras: a light on the game's own aura buttons (the stance bar)
--   in a paladin's colour: the aura given to that paladin isn't on
--   red: two paladins have the same aura (only one counts)
--   gold on all of them: no aura on, and none given to me
-- with the other paladins' names on top

local stanceState = {}

-- The stance bar buttons of my auras: [aura] = button, and the aura on (nil
-- when the game hides it)
local function StanceAuras()
  local byName = {}
  for i, entry in ipairs(spells.aura) do
    if entry.name then byName[entry.name] = i end
  end
  local buttons, active, readable = {}, nil, true
  local count = GetNumShapeshiftForms and GetNumShapeshiftForms() or 0
  for i = 1, count do
    local ok, _, isActive, _, id = pcall(GetShapeshiftFormInfo, i)
    local info = ok and Readable(id) and SpellInfo(id)
    local aura = info and byName[info.name]
    local button = _G["StanceButton"..i]
    if aura and button then
      buttons[aura] = button
      if not Readable(isActive) then readable = false
      elseif isActive then active = aura end
    end
  end
  return buttons, active, readable
end

-- The aura tooltips say why they shine, and the other paladins' auras
-- (the game rebuilds them while the mouse is on: hooked where it writes them)
local function AuraTooltip(tooltip, index)
  local ok, _, _, _, id = pcall(GetShapeshiftFormInfo, index)
  local info = ok and Readable(id) and SpellInfo(id)
  if not info then return end
  local aura
  for i, entry in ipairs(spells.aura) do
    if entry.name == info.name then aura = i end
  end
  if not aura then return end
  local added = false
  local function Line(...)
    if not added then tooltip:AddLine(" ") added = true end
    tooltip:AddLine(...)
  end
  local who = stanceState.info and stanceState.info[aura]
  local button = _G["StanceButton"..index]
  if who then
    for _, paladin in ipairs(who) do
      local r, g, b = PaladinColor(paladin)
      local state = ""
      if button and button.btlOn and button.btlOn[paladin] == false then
        state = paladin == me and " - turn it on" or " - not turned on"
      end
      Line(FirstName(paladin)..(paladin == me and " (you)" or "")..state, r, g, b)
    end
    if #who > 1 then Line("Two paladins with the same aura: only one counts", 1, 0.2, 0.15, true) end
  elseif stanceState.none then
    Line("By The Light: you have no aura on", 1, 0.8, 0.3)
  end
  if added then tooltip:Show() end
end
if GameTooltip.SetShapeshift then hooksecurefunc(GameTooltip, "SetShapeshift", AuraTooltip) end

-- Returns true when something needs doing
local function UpdateAuras()
  local buttons, active, readable = StanceAuras()
  if next(buttons) == nil then return false end

  if readable then
    -- (an aura I turn on becomes mine, and the other paladins are told; only
    -- when it changes, so the one the raid leader gave me stays until then)
    -- (after a reload the one given to me stays, unless I have none)
    if active and active ~= stanceState.active and active ~= (auraAssign[me] or 0)
      and (stanceState.seen or (auraAssign[me] or 0) == 0) and not InCombatLockdown() then
      SetAura(me, active)
    end
    stanceState.active = active
    stanceState.seen = true
  end
  active = stanceState.active

  -- Who has each aura: [aura] = { paladins }
  local info = {}
  for _, paladin in ipairs(GroupPaladins()) do
    local a = auraAssign[paladin] or 0
    if a > 0 then
      info[a] = info[a] or {}
      tinsert(info[a], paladin)
    end
  end
  stanceState.info = info

  local none = readable and not active
  stanceState.none = none
  local need = false
  local units = {}
  for _, member in ipairs(roster) do units[member.name] = member.unit end
  for aura, button in pairs(buttons) do
    local who = info[aura]
    button.btlOn = button.btlOn or {}
    local r, g, b
    if who then
      -- (is it on? mine: the one turned on; another's: on that paladin, as an
      -- aura reaches only their own party of the raid, not always me; far
      -- away the game doesn't say, and the last known stays)
      for _, paladin in ipairs(who) do
        local on
        if paladin == me then
          if readable then on = active == aura end
        else
          local name = spells.aura[aura].name
          -- (on me, from their party: on for sure)
          if HasAura("player", name) then on = true end
          local unit = units[paladin]
          if not on and unit and UnitIsVisible(unit) then
            -- (the game may hide others' buffs: none at all read means unknown)
            local ok, first = pcall(C_UnitAuras.GetAuraDataByIndex, unit, 1, "HELPFUL")
            if ok and first ~= nil then on = HasAura(unit, name) end
          end
        end
        if on ~= nil then button.btlOn[paladin] = on end
        if button.btlOn[paladin] == false and not r then r, g, b = PaladinColor(paladin) end
      end
      -- (red: the same aura twice; an offline paladin has none on)
      local count = 0
      for _, paladin in ipairs(who) do
        if paladin == me or not BTL.Offline(paladin) then count = count + 1 end
      end
      if count > 1 then r, g, b = 1, 0.2, 0.15 end
    elseif none and (auraAssign[me] or 0) == 0 then
      r, g, b = PaladinColor(me) -- no aura on, and none given to me: any will do
    end
    if r and db.auraLight then Glow(button, r, g, b) need = true elseif button.glow then Glow(button) end

    -- The other paladins' names on top, in their colour
    if not button.btlNames then
      button.btlNames = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
      button.btlNames:SetPoint("BOTTOM", button, "TOP", 0, 1)
    end
    if button.btlNames.size ~= db.auraNameSize then
      button.btlNames.size = db.auraNameSize
      button.btlNames:SetFont((button.btlNames:GetFont()), db.auraNameSize, "OUTLINE")
    end
    button.btlNames:SetShown(db.auraNames)
    local names = {}
    for _, paladin in ipairs(who or {}) do
      if paladin ~= me then
        local r2, g2, b2 = PaladinColor(paladin)
        names[#names + 1] = string.format("|cff%02x%02x%02x%s|r",
          math.floor(r2 * 255), math.floor(g2 * 255), math.floor(b2 * 255),
          (FirstName(paladin):sub(1, 3)))
      end
    end
    button.btlNames:SetText(table.concat(names, " "))
  end
  return need
end

-- The reminders: icons in sight, over the character. Nothing is cast with
-- them, so they can come and go in a fight
local remind
local moving = false
local function ReminderIcon(i)
  local icon = remind.icons[i]
  if icon then return icon end
  icon = CreateFrame("Button", nil, remind)
  icon:EnableMouse(false)
  icon.glowPad = 3
  Style(icon, db.remindSize)
  icon.text:ClearAllPoints()
  icon.text:SetPoint("TOP", icon, "BOTTOM", 0, -6)
  remind.icons[i] = icon
  return icon
end

function ShowReminders()
  local count = moving and 2 or #reminders
  if count == 0 then
    if remind then remind:Hide() end
    return
  end
  if not remind then
    remind = CreateFrame("Frame", "ByTheLightReminders", UIParent)
    remind.icons = {}
    remind:SetMovable(true)
    remind:SetClampedToScreen(true)
    remind:RegisterForDrag("LeftButton")
    remind:SetScript("OnDragStart", remind.StartMoving)
    remind:SetScript("OnDragStop", function (self)
      self:StopMovingOrSizing()
      -- (kept by its middle: one icon or two, it stays centered there)
      local x, y = self:GetCenter()
      local cx, cy = UIParent:GetCenter()
      db.remindPoint = { "CENTER", "CENTER", x - cx, y - cy }
      self:ClearAllPoints()
      self:SetPoint("CENTER", UIParent, "CENTER", x - cx, y - cy)
    end)
    remind:SetScript("OnMouseUp", function (_, button)
      if button == "RightButton" then BTL.MoveReminders() end
    end)
    local p = db.remindPoint or { "CENTER", "CENTER", 0, 170 }
    remind:SetPoint(p[1], UIParent, p[2], p[3], p[4])
  end
  remind:EnableMouse(moving)
  -- (over the options window while being moved)
  remind:SetFrameStrata(moving and "FULLSCREEN_DIALOG" or "HIGH")
  local size, gap = db.remindSize, 16
  remind:SetSize(count * size + (count - 1) * gap, size)
  for i = 1, count do
    local icon = ReminderIcon(i)
    local reminder = not moving and reminders[i]
    local entry = reminder and reminder.entry or (i == 1 and rf or oath)
    local left = reminder and reminder.left or 0
    icon:SetSize(size, size)
    icon:ClearAllPoints()
    icon:SetPoint("LEFT", (i - 1) * (size + gap), 0)
    icon.icon:SetTexture(entry.icon)
    if moving then
      icon.text:SetText("Drag")
      icon.text:SetTextColor(1, 1, 1)
      Glow(icon, 1, 0.82, 0.25)
    elseif left > 0 then
      icon.text:SetText(string.format("%d:%02d", math.floor(left / 60), math.floor(left % 60)))
      icon.text:SetTextColor(1, 0.82, 0.25)
      Glow(icon, 1, 0.82, 0.25)
    else
      icon.text:SetText("Missing")
      icon.text:SetTextColor(1, 0.3, 0.25)
      Glow(icon, 1, 0.2, 0.15)
    end
    icon:Show()
  end
  for i = count + 1, #remind.icons do remind.icons[i]:Hide() end
  remind:Show()
end

-- Moving them: on and off
function BTL.MoveReminders()
  moving = not moving
  Print(moving and "drag the reminders where you want them. Right click: done." or "reminders placed.")
  ShowReminders()
end

-- What the buttons show (works in combat too)
local function UpdateLook()
  local anything = false

  local best = NextEntry(autoButton)
  autoButton.best = best
  autoButton.icon:SetTexture(best and best.icon or "Interface\\Icons\\Spell_Holy_FistOfJustice")
  -- (how many are without it; nobody: the time left of the first to run out)
  local total, none, lowest = 0, 0, nil
  for _, task in pairs(tasks) do
    total, none = total + task.missing, none + task.none
    if task.soon and (not lowest or task.lowest < lowest) then lowest = task.lowest end
  end
  autoButton.text:SetText(none > 0 and none or (lowest and FormatTime(lowest)) or "")
  Need(autoButton, total > 0 or #reminders > 0)
  -- (grey: nobody to bless, or the next one is far)
  autoButton.icon:SetDesaturated(not best or best.member.problem == "far" or (total == 0 and #reminders == 0))
  anything = total > 0 or #reminders > 0
  ShowReminders()

  anything = UpdateAuras() or anything

  if rf.known then
    rfButton.icon:SetTexture(rf.icon)
    local on = HasAura("player", rf.name)
    if on ~= nil then rfButton.active = on end
    rfButton.icon:SetDesaturated(not rfButton.active)
    rfButton.icon:SetAlpha(rfButton.active and 1 or 0.6)
  end

  if sealButton.spell then
    sealButton.icon:SetTexture(spells.seal[db.seal].icon)
    local on = HasAura("player", sealButton.spell)
    if on ~= nil then sealButton.active = on end
    sealButton.icon:SetAlpha(sealButton.active and 1 or 0.7)
    Need(sealButton, sealButton.active)
  end

  for _, button in pairs(classButtons) do
    local task = button.task
    if task then
      -- (in a fight the buttons stay, but what they show goes on)
      -- (another blessing picked meanwhile: the cast can't change until it ends,
      -- so the icon doesn't either)
      local now = tasks[button.key]
      if now and (now.blessing == task.blessing or not InCombatLockdown()) then task = now end
      button.task = task
      if InCombatLockdown() and not button.greater then
        local entry = NextEntry(button)
        button.far = not entry or entry.member.problem == "far"
      end
      button.icon:SetTexture(task.gicon or task.icon)
      ClassMark(button)
      button.icon:SetDesaturated(button.far) -- (grey: nobody of it close enough)
      if task.none > 0 then
        button.text:SetText(task.none)
        button.text:SetTextColor(1, 0.3, 0.25)
      else
        button.text:SetText(task.lowest and FormatTime(task.lowest) or "")
        button.text:SetTextColor(1, 1, 1)
      end
      -- (blessed in a fight, when it can't be hidden: it fades out)
      -- (only running out: half seen, until the last minute)
      button:SetAlpha(task.soon and not task.urgent and db.soonOpacity / 100 or (task.missing > 0 or db.showClasses) and 1 or 0)
      -- (running out: a light in the class colour goes round, twice as fast in the last minute)
      if task.soon and db.urgentLight then
        local r, g, b = StrongClassColor(button.class)
        Glow(button, r, g, b, true, task.urgent and LAP / 2 or LAP)
      elseif button.glow then Glow(button) end
      anything = anything or task.missing > 0
    end
  end

  UpdateFlyout()

  -- All done: the bar steps back
  holder.idle = not anything
  holder:SetAlpha((anything or holder:IsMouseOver()) and 1 or db.idleOpacity / 100)
end

------------------------------------------------------------------------
-- Refreshing (batched: many events come at once)

local scheduled, pendingSecure = false, false

local function Refresh()
  scheduled = false
  if not isPaladin then return end
  BTL.rescan = nil
  for _, member in ipairs(roster) do ScanMember(member) end
  ScanOwn()
  BuildTasks()
  BuildReminders()
  if not UpdateSecure() then pendingSecure = true end
  UpdateLook()
  if window and window:IsShown() then window:Update() end
end

function Dirty()
  if scheduled or not initialized then return end
  scheduled = true
  C_Timer.After(0.2, Refresh)
end

-- On a ready check: who still lacks my blessings (or has them running out).
-- A band across the top of the screen, like a raid warning, with the classes
-- and how many of each; or a line in my own chat (the options)
local BANNER_ICON, BANNER_FOR = 28, 6 -- (icon size; seconds it stays)
local BANNER_FADE = 70 -- (the ends fade out over this much, like Glass's chat)
local banner

-- A texture that fades from clear to colour across its width (or the other way)
local function Fade(texture, r, g, b, a, clearFirst)
  texture:SetColorTexture(1, 1, 1, 1)
  local clear, strong = CreateColor(r, g, b, 0), CreateColor(r, g, b, a)
  if clearFirst then texture:SetGradient("HORIZONTAL", clear, strong)
  else texture:SetGradient("HORIZONTAL", strong, clear) end
end

local function ShowBanner(items, done)
  if not banner then
    banner = CreateFrame("Frame", nil, UIParent)
    banner:SetFrameStrata("HIGH")
    banner:SetPoint("TOP", UIParent, "TOP", 0, -170)
    banner:SetHeight(BANNER_ICON + 16)
    -- (no hard sides: the back and the gold lines fade out at both ends)
    local function Band(layer, height, side, r, g, b, a)
      local left = banner:CreateTexture(nil, layer)
      left:SetPoint(side.."LEFT")
      left:SetWidth(BANNER_FADE)
      Fade(left, r, g, b, a, true)
      local right = banner:CreateTexture(nil, layer)
      right:SetPoint(side.."RIGHT")
      right:SetWidth(BANNER_FADE)
      Fade(right, r, g, b, a, false)
      local middle = banner:CreateTexture(nil, layer)
      middle:SetPoint("TOPLEFT", left, "TOPRIGHT")
      middle:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")
      middle:SetColorTexture(r, g, b, a)
      -- (a line: its own height; the back: all the way down)
      if height then
        left:SetHeight(height)
        right:SetHeight(height)
      else
        left:SetPoint("BOTTOMLEFT")
        right:SetPoint("BOTTOMRIGHT")
      end
    end
    Band("BACKGROUND", nil, "TOP", 0.03, 0.02, 0.01, 0.85)
    Band("BORDER", 1, "TOP", 1, 0.82, 0.25, 0.9)
    Band("BORDER", 1, "BOTTOM", 1, 0.82, 0.25, 0.9)
    banner.label = banner:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    banner.icons = {}
    -- (in softly, and out softly after a while)
    banner.fade = banner:CreateAnimationGroup()
    local fadeIn = banner.fade:CreateAnimation("Alpha")
    fadeIn:SetFromAlpha(0) fadeIn:SetToAlpha(1) fadeIn:SetDuration(0.25) fadeIn:SetOrder(1)
    banner.fadeOut = banner.fade:CreateAnimation("Alpha")
    banner.fadeOut:SetFromAlpha(1) banner.fadeOut:SetToAlpha(0) banner.fadeOut:SetDuration(1) banner.fadeOut:SetOrder(2)
    banner.fade:SetToFinalAlpha(true)
    banner.fade:SetScript("OnFinished", function () banner:Hide() end)
  end
  local x = BANNER_FADE * 0.6
  banner.label:ClearAllPoints()
  banner.label:SetPoint("LEFT", x, 0)
  if done then
    banner.label:SetText("Everyone has your blessings")
    banner.label:SetTextColor(0.5, 1, 0.5)
  else
    banner.label:SetText("Still to bless")
    banner.label:SetTextColor(1, 0.82, 0.25)
  end
  x = x + banner.label:GetStringWidth() + 14
  for i, item in ipairs(items) do
    local icon = banner.icons[i]
    if not icon then
      icon = CreateFrame("Frame", nil, banner)
      icon:SetSize(BANNER_ICON, BANNER_ICON)
      icon.edge = icon:CreateTexture(nil, "BORDER")
      icon.edge:SetPoint("TOPLEFT", -2, 2)
      icon.edge:SetPoint("BOTTOMRIGHT", 2, -2)
      icon.tex = icon:CreateTexture(nil, "ARTWORK")
      icon.tex:SetAllPoints()
      icon.count = icon:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
      icon.count:SetPoint("LEFT", icon, "RIGHT", 4, 0)
      icon.count:SetTextColor(1, 0.35, 0.25)
      banner.icons[i] = icon
    end
    if item.class then
      SetClassIcon(icon.tex, item.class)
      icon.edge:SetColorTexture(StrongClassColor(item.class))
    else
      icon.tex:SetTexture(item.icon)
      icon.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      icon.edge:SetColorTexture(1, 0.82, 0.25, 1)
    end
    icon.count:SetText(item.count or "")
    icon:ClearAllPoints()
    icon:SetPoint("LEFT", banner, "LEFT", x, 0)
    icon:Show()
    x = x + BANNER_ICON + 6 + (item.count and icon.count:GetStringWidth() + 12 or 4)
  end
  for i = #items + 1, #banner.icons do banner.icons[i]:Hide() end
  banner:SetWidth(x + BANNER_FADE * 0.6)
  banner.fadeOut:SetStartDelay(done and 2.5 or BANNER_FOR)
  banner.fade:Stop()
  banner:SetAlpha(0)
  banner:Show()
  banner.fade:Play()
end

-- (test: shown even alone, as the options say, or the banner if they say nothing)
local function ReadySummary(test)
  local show = db.readyShow
  if test and show == "off" then show = "banner" end
  if show == "off" or not isPaladin or not (test or IsInGroup()) then return end
  Refresh()
  local refreshAt = RefreshAt()
  local parts, list, items, byClass = {}, {}, {}, {}
  -- (all of them: the class ones and those of single players)
  for _, task in pairs(tasks) do list[#list + 1] = task end
  table.sort(list, function (x, y)
    if x.class ~= y.class then return x.class < y.class end
    return tostring(x.key) < tostring(y.key)
  end)
  for _, task in ipairs(list) do
    local count, far = 0, 0
    for _, member in ipairs(task.members) do
      if member.left < refreshAt and member.problem ~= "offline" and member.problem ~= "dead" then
        count = count + 1
        if member.problem == "far" then far = far + 1 end
      end
    end
    if count > 0 then
      local class = (LOCALIZED_CLASS_NAMES_MALE or {})[CLASSES[task.class]] or CLASSES[task.class]
      parts[#parts + 1] = class.." x"..count.." ("..task.spell..(far > 0 and (", "..far.." far") or "")..")"
      -- (one icon for each class, however many blessings it lacks)
      local item = byClass[task.class]
      if not item then
        item = { class = task.class, count = 0 }
        byClass[task.class] = item
        items[#items + 1] = item
      end
      item.count = item.count + count
    end
  end
  for _, reminder in ipairs(reminders) do
    if reminder.entry.name then
      parts[#parts + 1] = reminder.entry.name
      items[#items + 1] = { icon = reminder.entry.icon }
    end
  end
  if show == "banner" or show == "both" then ShowBanner(items, #items == 0) end
  if show == "chat" or show == "both" then
    if #parts == 0 then
      Print("ready check: everyone has your blessings.")
    else
      Print("ready check, still to cast: "..table.concat(parts, ", "))
    end
  end
end

------------------------------------------------------------------------
-- The assignment window

local function SpellIcon(kind, i)
  local entry = spells[kind][i]
  return entry and entry.icon
end

-- Which blessings this paladin can give a class: those nobody else gives it
-- (all of them taken: any, or a click would do nothing), and who gives which
local function BlessingChoices(paladin, class)
  local info = pallys[paladin]
  local givers, options, all = {}, { 0 }, { 0 }
  for _, other in ipairs(GroupPaladins()) do
    local b = assign[other] and assign[other][class] or 0
    if other ~= paladin and b > 0 then givers[b] = givers[b] or other end
  end
  for i = 1, #BLESSING_IDS do
    if info and info.blessings[i] then
      all[#all + 1] = i
      if not givers[i] then options[#options + 1] = i end
    end
  end
  local full = #options == 1
  return full and all or options, givers, full
end

local function CycleBlessing(paladin, class, step)
  if not pallys[paladin] then return end
  local options = BlessingChoices(paladin, class)
  local current = assign[paladin] and assign[paladin][class] or 0
  local index = 1
  for i, value in ipairs(options) do if value == current then index = i end end
  index = (index - 1 + step) % #options + 1
  SetAssign(paladin, class, options[index])
end

local function CycleAura(paladin, step)
  local info = pallys[paladin]
  if not (info and info.auras) then return end
  -- (an aura another paladin already has is skipped)
  local taken = {}
  for other, a in pairs(auraAssign) do
    if other ~= paladin and pallys[other] and a > 0 then taken[a] = true end
  end
  local options = { 0 }
  for i = 1, #AURA_IDS do
    if info.auras[i] and not taken[i] then options[#options + 1] = i end
  end
  local current = auraAssign[paladin] or 0
  local index = 1
  for i, value in ipairs(options) do if value == current then index = i end end
  index = (index - 1 + step) % #options + 1
  SetAura(paladin, options[index])
end

-- (a judgement another paladin already has is skipped; all of them taken: any)
local function CycleJudge(paladin, step)
  local taken = {}
  for other, j in pairs(BTL.judge) do
    if other ~= paladin and pallys[other] then taken[j] = true end
  end
  local options, all = { 0 }, { 0 }
  for i = 1, #JUDGEMENTS do
    if BTL.CanJudge(paladin, i) then
      all[#all + 1] = i
      if not taken[i] then options[#options + 1] = i end
    end
  end
  if #options == 1 then options = all end
  local current = BTL.judge[paladin] or 0
  local index = 1
  for i, value in ipairs(options) do if value == current then index = i end end
  BTL.SetJudge(paladin, options[(index - 1 + step) % #options + 1])
end

-- What the judgement does (the game's own words, on its seal), and who has it too
local function JudgeTooltip(cell)
  local j = BTL.judge[cell.paladin] or 0
  if j == 0 then
    GameTooltip:AddLine("The judgement this paladin keeps on the target", 1, 1, 1, true)
    return
  end
  -- (by its name the game gives the rank I know; the number is the first rank)
  local seal = JUDGEMENTS[j].seal
  local mine = spells.seal[seal].name and SpellInfo(spells.seal[seal].name)
  local ok, text = pcall(C_Spell.GetSpellDescription, mine and mine.spellID or SEAL_IDS[seal])
  if ok and Readable(text) and text ~= "" then GameTooltip:AddLine(text, 1, 1, 1, true) end
  for _, other in ipairs(GroupPaladins()) do
    if other ~= cell.paladin and BTL.judge[other] == j and not BTL.Offline(other) then
      GameTooltip:AddLine(FirstName(other).." has this one too: only one of them counts", 1, 0.6, 0.2)
      break
    end
  end
  if cell.paladin ~= me and not BTL.users[cell.paladin] then
    GameTooltip:AddLine("Their addon doesn't show judgements: use Report to tell them", 1, 0.6, 0.2, true)
  end
end

local function CreateWindow()
  window = CreateFrame("Frame", "ByTheLightWindow", UIParent, "BackdropTemplate")
  window:SetFrameStrata("DIALOG")
  window:SetPoint("CENTER")
  window:SetMovable(true)
  window:EnableMouse(true)
  window:RegisterForDrag("LeftButton")
  window:SetScript("OnDragStart", window.StartMoving)
  window:SetScript("OnDragStop", window.StopMovingOrSizing)
  window:SetClampedToScreen(true)
  window:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1,
  })
  window:SetBackdropColor(0.05, 0.05, 0.06, 0.92)
  window:SetBackdropBorderColor(0.6, 0.5, 0.25, 0.8)
  tinsert(UISpecialFrames, "ByTheLightWindow") -- (Escape closes it)

  window.title = window:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  window.title:SetPoint("TOPLEFT", 10, -8)
  window.title:SetText("By The Light")

  local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
  -- (the game's own way to close it is blocked in a fight)
  close:SetScript("OnClick", function () window:Hide() end)
  close:SetPoint("TOPRIGHT", 2, 2)

  local gear = CreateFrame("Button", nil, window)
  gear:SetSize(14, 14)
  gear:SetPoint("RIGHT", close, "LEFT", -2, 0)
  gear:SetNormalTexture("Interface\\Buttons\\UI-OptionsButton")
  gear:SetHighlightTexture("Interface\\Buttons\\UI-OptionsButton", "ADD")
  gear:SetScript("OnClick", function () BTL.OpenOptions() end)
  gear:SetScript("OnEnter", function (self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Options", 1, 1, 1)
    GameTooltip:Show()
  end)
  gear:SetScript("OnLeave", function () GameTooltip:Hide() end)

  local NAME_W = 110
  local LEFT = 10
  local TOP = -30
  -- (vertical: the class names on the left, a column for each paladin)
  local CLASS_W, COLUMN = 96, 62

  -- Headers: the classes (with how many are in the group)
  window.headers = {}
  for class = 1, #CLASSES do
    local header = CreateFrame("Frame", nil, window)
    header:SetSize(CELL, CELL)
    header.icon = header:CreateTexture(nil, "ARTWORK")
    header.icon:SetAllPoints()
    SetClassIcon(header.icon, class)
    header.count = header:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    header.count:SetPoint("BOTTOMRIGHT", 1, -1)
    header.name = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    header.name:SetPoint("LEFT", header, "RIGHT", 6, 0)
    header.name:SetText((LOCALIZED_CLASS_NAMES_MALE or {})[CLASSES[class]] or "")
    header.name:SetTextColor(ClassColor(class))
    window.headers[class] = header
  end
  local AURA_X = NAME_W + #CLASSES * (CELL + 2) + 8
  local auraHeader = window:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  local AURA_Y = (#CLASSES + 1) * (CELL + 2) + 6
  auraHeader:SetText("Aura")
  local JUDGE_X, JUDGE_Y = AURA_X + CELL + 14, AURA_Y + CELL + 4
  local judgeHeader = window:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  judgeHeader:SetText("Judge")

  window.rows = {}
  -- A paladin's line (or column)
  local function ArrangeRow(row, i)
    local vertical = db.windowLayout == "vertical"
    row:ClearAllPoints()
    row.swatch:ClearAllPoints()
    row.name:ClearAllPoints()
    if vertical then
      row:SetSize(COLUMN, JUDGE_Y + CELL)
      row:SetPoint("TOPLEFT", LEFT + CLASS_W + (i - 1) * COLUMN, TOP)
      row.swatch:SetPoint("TOP", 0, 0)
      row.name:SetPoint("TOP", 0, -11)
      row.name:SetWidth(COLUMN - 4)
    else
      row:SetSize(JUDGE_X + CELL, CELL)
      row:SetPoint("TOPLEFT", LEFT, TOP - i * (CELL + 4))
      row.swatch:SetPoint("LEFT", 0, 0)
      row.name:SetPoint("LEFT", 12, 0)
      row.name:SetWidth(NAME_W - 18)
    end
    row.name:SetJustifyH(vertical and "CENTER" or "LEFT")
    local middle = (COLUMN - CELL) / 2
    for class, cell in ipairs(row.cells) do
      cell:ClearAllPoints()
      if vertical then cell:SetPoint("TOPLEFT", middle, -class * (CELL + 2))
      else cell:SetPoint("LEFT", NAME_W + (class - 1) * (CELL + 2), 0) end
    end
    row.aura:ClearAllPoints()
    if vertical then row.aura:SetPoint("TOPLEFT", middle, -AURA_Y)
    else row.aura:SetPoint("LEFT", AURA_X, 0) end
    row.judge:ClearAllPoints()
    if vertical then row.judge:SetPoint("TOPLEFT", middle, -JUDGE_Y)
    else row.judge:SetPoint("LEFT", JUDGE_X, 0) end
  end

  local function Row(i)
    local row = window.rows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, window)
    -- (the paladin's colour: their aura shines in it on the stance bar)
    row.swatch = row:CreateTexture(nil, "ARTWORK")
    row.swatch:SetSize(8, 8)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetWordWrap(false)
    row.cells = {}
    local function Cell(onClick)
      local cell = CreateFrame("Button", nil, row)
      cell:SetSize(CELL, CELL)
      cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
      cell.bg = cell:CreateTexture(nil, "BACKGROUND")
      cell.bg:SetAllPoints()
      cell.bg:SetColorTexture(1, 1, 1, 0.06)
      cell.icon = cell:CreateTexture(nil, "ARTWORK")
      cell.icon:SetPoint("TOPLEFT", 1, -1)
      cell.icon:SetPoint("BOTTOMRIGHT", -1, 1)
      cell.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      -- (how many of the class get another one: their names in the tooltip)
      cell.more = cell:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
      cell.more:SetPoint("BOTTOMRIGHT", 0, 1)
      cell:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
      cell:SetScript("OnClick", function (self, button)
        if not CanEdit(row.paladin) then return end
        if IsShiftKeyDown() then onClick(self, 0) else onClick(self, button == "RightButton" and -1 or 1) end
        window:Update()
        -- (the tooltip shows the new choice)
        if self:IsMouseOver() then self:GetScript("OnEnter")(self) end
      end)
      cell:SetScript("OnEnter", function (self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(self.tip or "None", 1, 0.82, 0.25)
        for _, member in ipairs(roster) do
          local players = self.players
          if players and players[member.name] then
            local r, g, b = ClassColor(member.class)
            GameTooltip:AddDoubleLine(FirstName(member.name), spells.blessing[players[member.name]].name, r, g, b, 1, 0.82, 0.25)
          end
        end
        if self.class then
          local _, givers, full = BlessingChoices(row.paladin, self.class)
          local current = assign[row.paladin] and assign[row.paladin][self.class] or 0
          if givers[current] then
            GameTooltip:AddLine(FirstName(givers[current]).." gives this one too: only one of them counts", 1, 0.6, 0.2)
          elseif full and current == 0 then
            GameTooltip:AddLine("The other paladins already give every blessing", 1, 0.6, 0.2)
          end
        end
        if self == row.judge then JudgeTooltip(self) end
        if CanEdit(row.paladin) then
          GameTooltip:AddLine("Click: next  Right click: previous  Shift: none", 0.7, 0.7, 0.7)
        else
          GameTooltip:AddLine("Only the group leader (or that paladin) can change this", 0.7, 0.7, 0.7)
        end
        GameTooltip:Show()
      end)
      cell:SetScript("OnLeave", function () GameTooltip:Hide() end)
      return cell
    end
    for class = 1, #CLASSES do
      row.cells[class] = Cell(function (_, step)
        if step == 0 then SetAssign(row.paladin, class, 0) else CycleBlessing(row.paladin, class, step) end
      end)
      row.cells[class].class = class
    end
    row.aura = Cell(function (_, step)
      if step == 0 then SetAura(row.paladin, 0) else CycleAura(row.paladin, step) end
    end)
    row.judge = Cell(function (_, step)
      if step == 0 then BTL.SetJudge(row.paladin, 0) else CycleJudge(row.paladin, step) end
    end)
    window.rows[i] = row
    ArrangeRow(row, i)
    return row
  end

  -- Bottom buttons
  local function Action(text, width, onClick, tip)
    local button = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    button:SetSize(width, 22)
    button:SetText(text)
    button:SetScript("OnClick", onClick)
    button:SetScript("OnEnter", function (self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(tip, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function () GameTooltip:Hide() end)
    return button
  end
  window.auto = Action("Auto", 70, function ()
      AutoAssign()
      window:Update()
      -- (says why a row stayed as it was)
      local kept = {}
      for _, paladin in ipairs(GroupPaladins()) do
        if not CanEdit(paladin) then kept[#kept + 1] = FirstName(paladin) end
      end
      if #kept > 0 then
        Print("not changed: "..table.concat(kept, ", ")..". Only the group leader can, or they allow it (\"Others may change mine\", or \"Free Assignment\" in PallyPower).")
      end
    end,
    "Shares the blessings, the auras and the judgements out among the paladins, by class and by role (tank, healer, damage). Players of a class with another role get their own blessing. The group leader changes everyone's; otherwise only yours (and of those who allow it).")
  window.clear = Action("Clear", 70, function () ClearAssignments() window:Update() end,
    "Takes away the blessings: everyone's if you are the group leader, otherwise only yours.")
  window.refresh = Action("Refresh", 70, function () Send("REQ") SendSelf() window:Update() end,
    "Asks the other paladins for their blessings again.")
  window.report = Action("Report", 70, function () BTL.Report() end,
    "Tells the group in the chat who gives which blessing, aura and judgement.")
  window.clear:SetPoint("LEFT", window.auto, "RIGHT", 4, 0)
  window.report:SetPoint("LEFT", window.refresh, "RIGHT", 4, 0)

  local free = CreateFrame("CheckButton", nil, window, "UICheckButtonTemplate")
  free:SetSize(22, 22)
  free.label = free:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  free.label:SetPoint("LEFT", free, "RIGHT", 2, 0)
  free.label:SetText("Others may change mine")
  free:SetScript("OnClick", function (self)
    db.freeassign = self:GetChecked() and true or false
    if pallys[me] then pallys[me].freeassign = db.freeassign end
    SendSelf()
  end)
  window.free = free

  window.empty = window:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  window.empty:SetJustifyH("LEFT")

  -- Everything in its place, sideways or upright (the option)
  local function Arrange()
    local vertical = db.windowLayout == "vertical"
    for class, header in ipairs(window.headers) do
      header:ClearAllPoints()
      if vertical then header:SetPoint("TOPLEFT", LEFT, TOP - class * (CELL + 2))
      else header:SetPoint("TOPLEFT", LEFT + NAME_W + (class - 1) * (CELL + 2), TOP) end
      header.name:SetShown(vertical)
    end
    auraHeader:ClearAllPoints()
    if vertical then auraHeader:SetPoint("LEFT", window, "TOPLEFT", LEFT, TOP - AURA_Y - CELL / 2)
    else auraHeader:SetPoint("CENTER", window, "TOPLEFT", LEFT + AURA_X + CELL / 2, TOP - CELL / 2) end
    judgeHeader:ClearAllPoints()
    if vertical then judgeHeader:SetPoint("LEFT", window, "TOPLEFT", LEFT, TOP - JUDGE_Y - CELL / 2)
    else judgeHeader:SetPoint("CENTER", window, "TOPLEFT", LEFT + JUDGE_X + CELL / 2, TOP - CELL / 2) end
    for i, row in ipairs(window.rows) do ArrangeRow(row, i) end
    window.auto:ClearAllPoints()
    window.refresh:ClearAllPoints()
    free:ClearAllPoints()
    if vertical then
      -- (two and two, and the check box under them)
      window.auto:SetPoint("BOTTOMLEFT", 10, 62)
      window.refresh:SetPoint("BOTTOMLEFT", 10, 36)
      free:SetPoint("BOTTOMLEFT", 8, 8)
    else
      window.auto:SetPoint("BOTTOMLEFT", 10, 10)
      window.refresh:SetPoint("LEFT", window.clear, "RIGHT", 4, 0)
      free:SetPoint("LEFT", window.report, "RIGHT", 10, 0)
    end
  end

  function window:Update()
    if self.layout ~= db.windowLayout then
      self.layout = db.windowLayout
      Arrange()
    end
    local count = {}
    for _, member in ipairs(roster) do count[member.class] = (count[member.class] or 0) + 1 end
    for class, header in ipairs(self.headers) do
      header.count:SetText(count[class] or "")
      header.icon:SetAlpha(count[class] and 1 or 0.35)
    end

    local list = GroupPaladins()
    for i, paladin in ipairs(list) do
      local row = Row(i)
      row.paladin = paladin
      row.name:SetText(FirstName(paladin))
      local editable = CanEdit(paladin)
      row.name:SetTextColor(editable and 1 or 0.6, editable and 0.85 or 0.6, editable and 0.4 or 0.6)
      for class, cell in ipairs(row.cells) do
        local b = assign[paladin] and assign[paladin][class] or 0
        cell.icon:SetTexture(b > 0 and SpellIcon("blessing", b) or nil)
        cell.icon:SetAlpha(count[class] and 1 or 0.4)
        cell.tip = b > 0 and spells.blessing[b] and spells.blessing[b].name or nil
        cell.players = normal[paladin] and normal[paladin][class]
        local more = 0
        for _, member in ipairs(roster) do
          if cell.players and cell.players[member.name] then more = more + 1 end
        end
        cell.more:SetText(more > 0 and "+"..more or "")
      end
      local a = auraAssign[paladin] or 0
      row.aura.icon:SetTexture(a > 0 and SpellIcon("aura", a) or nil)
      row.aura.tip = a > 0 and spells.aura[a] and spells.aura[a].name or nil
      local j = BTL.judge[paladin] or 0
      row.judge.paladin = paladin
      row.judge.icon:SetTexture(j > 0 and SpellIcon("seal", JUDGEMENTS[j].seal) or nil)
      row.judge.tip = j > 0 and BTL.JudgeName(j) or nil
      row.swatch:SetColorTexture(PaladinColor(paladin))
      row:Show()
    end
    for i = #list + 1, #self.rows do self.rows[i]:Hide() end
    self.empty:SetText(#list <= 1 and "Other paladins of the group appear here when they use By The Light or PallyPower." or "")
    self.free:SetChecked(db.freeassign)

    local width, grid, bottom
    if db.windowLayout == "vertical" then
      width = math.max(LEFT * 2 + CLASS_W + #list * COLUMN, 190)
      grid, bottom = JUDGE_Y + CELL, 94
    else
      width = math.max(LEFT * 2 + JUDGE_X + CELL, 480)
      grid, bottom = (#list + 1) * (CELL + 4), 42
    end
    self.empty:SetWidth(width - LEFT * 2)
    self.empty:ClearAllPoints()
    self.empty:SetPoint("TOPLEFT", LEFT, TOP - grid - 4)
    local height = 30 + grid + (#list <= 1 and self.empty:GetStringHeight() + 12 or 0) + bottom
    self:SetSize(width, height)
  end

  window:Hide()
end

function BTL.ToggleWindow()
  if not isPaladin then return end
  if not window then CreateWindow() end
  if window:IsShown() then
    window:Hide()
  else
    window:Update()
    window:Show()
  end
end

------------------------------------------------------------------------
-- The options page, in the game's own Settings (only its own controls:
-- custom ones can make the game complain when the page opens)

local function ResetPosition()
  if InCombatLockdown() then Print("not during combat.") return end
  db.point = nil
  holder:ClearAllPoints()
  holder:SetPoint("CENTER", UIParent, "CENTER", 0, -180)
end

local category
local function BuildOptions()
  local Settings = _G.Settings
  if category or not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterProxySetting) then return end
  local layout
  category, layout = Settings.RegisterVerticalLayoutCategory("By The Light")

  local function Apply()
    for text in pairs(texts) do StyleText(text) end
    Dirty()
  end
  local function Setting(key, varType, name)
    return Settings.RegisterProxySetting(category, "BYTHELIGHT_"..key:upper(), varType, name, DEFAULTS[key],
      function () return db[key] end,
      function (value)
        db[key] = value
        Apply()
      end)
  end
  local function Checkbox(key, name, tooltip)
    Settings.CreateCheckbox(category, Setting(key, Settings.VarType.Boolean, name), tooltip)
  end
  local function AddSlider(setting, low, high, step, tooltip, label)
    local options = Settings.CreateSliderOptions(low, high, step)
    options:SetLabelFormatter(_G.MinimalSliderWithSteppersMixin.Label.Right, label)
    Settings.CreateSlider(category, setting, options, tooltip)
  end
  local function Slider(key, name, low, high, step, tooltip, label)
    AddSlider(Setting(key, Settings.VarType.Number, name), low, high, step, tooltip, label)
  end
  local function Dropdown(key, name, choices, tooltip)
    Settings.CreateDropdown(category, Setting(key, Settings.VarType.String, name), function ()
      local container = Settings.CreateControlTextContainer()
      for _, choice in ipairs(choices) do container:Add(choice[1], choice[2]) end
      return container:GetData()
    end, tooltip)
  end
  local function Button(name, text, onClick, tooltip)
    if _G.CreateSettingsButtonInitializer then
      layout:AddInitializer(_G.CreateSettingsButtonInitializer(name, text, onClick, tooltip, true))
    end
  end
  local function Header(text)
    if _G.CreateSettingsListSectionHeaderInitializer then
      layout:AddInitializer(_G.CreateSettingsListSectionHeaderInitializer(text))
    end
  end
  local function Percent(value) return value.."%" end
  local function Minutes(value) return value == 0 and "Off" or value.." min" end

  -- (most used first; each part says what it is for)
  Header("Blessings")
  Slider("refreshTime", "Recast with less than", 1, 30, 1, "A blessing with less time left than this counts as missing, and its button lights up.", Minutes)
  Slider("readyTime", "After a ready check", 0, 30, 1, "Recasts earlier for 2 minutes after a ready check, or until the fight starts: with less time left than this. Off: the time above counts.", Minutes)
  Checkbox("saveSymbols", "Save Symbols of Kings", "When only one player of a class needs a blessing, casts the normal one: it lasts as long and uses no Symbol of Kings.")
  Dropdown("readyShow", "On a ready check, show", { { "banner", "Banner on the screen" }, { "chat", "Line in the chat" },
    { "both", "Both" }, { "off", "Nothing" } },
    "On a ready check, shows you (nobody else sees it) the classes that still need your blessings and how many of each, and if your Righteous Fury or Oath of Light is missing.")
  Checkbox("waitAll", "Greater Blessings wait for the whole class", "Casts no Greater Blessing while someone of that class is dead or too far, so nobody is left out.")
  Dropdown("windowLayout", "Who gives what: layout", { { "horizontal", "A row per paladin" }, { "vertical", "A column per paladin" } },
    "How the window with who gives which blessing is laid out.")
  Button("Who gives what", "Open", function () BTL.ToggleWindow() end, "Opens the window with who gives which blessing (also /btl, or a right click on the main button).")

  Header("Blessing buttons")
  Checkbox("hideSolo", "Hide when solo", "Hides the blessing buttons while you are not in a group. Reminders and auras still show.")
  Checkbox("hideParty", "Hide in a party", "Hides the blessing buttons in a party (in a raid they always show). Reminders and auras still show.")
  Checkbox("showClasses", "Show every class", "Shows a button for each class you bless, even when it has your blessing. Off: only the classes that need it.")
  Dropdown("classDir", "Class buttons go", { { "right", "Right" }, { "left", "Left" }, { "up", "Up" }, { "down", "Down" } },
    "Which way the class buttons line up from the main button.")
  Slider("edge", "Class color border", 0, 6, 1, "How thick the class color around each class button is.",
    function (value) return value == 0 and "Off" or tostring(value) end)
  Dropdown("classMark", "Show the class with", { { "color", "Border color only" }, { "icon", "Class icon in a corner" },
    { "name", "Class name" }, { "medal", "Medal" }, { "half", "Half and half" }, { "flip", "Turning card" }, { "ribbon", "Ribbon" } },
    "How a class button says which class it is for, besides the color of its border. Medal: the class icon on the top edge. Half and half: the class in one half, the blessing in the other. Turning card: turns between the blessing and the class. Ribbon: a band in the class color with its short name.")
  Checkbox("urgentLight", "Glow when running out", "A light in the class color goes around a class button while its blessing runs out, faster in the last minute.")
  Slider("soonOpacity", "Opacity when running out", 20, 100, 5, "How visible a class button is while its blessing is running out but not yet gone.", Percent)
  Slider("idleOpacity", "Opacity when all done", 0, 100, 5, "How visible the bar is when everyone has your blessings. With the mouse over it, it shows in full.", Percent)

  Header("Extra buttons")
  Checkbox("showRF", "Righteous Fury button", "Adds a Righteous Fury button next to the main button. Click: turn it on. Right click: turn it off.")
  Checkbox("showSeal", "Seal button", "Adds a seal button next to the main button. Click: cast the seal. Right click: pick the next seal.")

  Header("Size and position")
  -- (kept as 1 = 100%, like /btl scale)
  AddSlider(Settings.RegisterProxySetting(category, "BYTHELIGHT_SCALE", Settings.VarType.Number, "Bar size", 100,
    function () return math.floor(db.scale * 100 + 0.5) end,
    function (value) db.scale = value / 100 Apply() end),
    50, 200, 5, "The size of all the buttons.", Percent)
  Checkbox("locked", "Lock the bar", "Stops the bar from moving. Unlocked, hold Shift and drag a button to move it.")
  Button("Bar position", "Reset", ResetPosition, "Puts the bar back in the middle of the screen.")

  Header("Button text")
  Slider("textSize", "Size", 50, 200, 10, "The size of the numbers and times on the buttons.", Percent)
  Dropdown("font", "Font", { { "default", "Default" }, { "friz", "Friz Quadrata" }, { "arial", "Arial Narrow" },
    { "morpheus", "Morpheus" }, { "skurri", "Skurri" } }, "The font of the numbers and times on the buttons.")
  Dropdown("outline", "Outline", { { "default", "Default" }, { "none", "None" }, { "OUTLINE", "Thin" },
    { "THICKOUTLINE", "Thick" } }, "The dark edge around the numbers and times, so they can be read on any icon.")

  -- (each reminder under the role it is for; what they share comes after)
  Header("Tank reminder")
  Dropdown("remindRF", "Righteous Fury", { { "auto", "When tanking" }, { "always", "Always" }, { "off", "Off" } },
    "Shows an icon on the screen when Righteous Fury is running out, or is off in a group or a fight. When tanking: only with the tank role or the Holy Shield talent.")

  Header("Healer reminder")
  Checkbox("remindOath", "Oath of Light", "Shows an icon on the screen when your Oath of Light is running out, or is missing in a group. Only with the Oath of Light talent.")

  Header("Reminder look")
  Slider("remindTime", "Remind with less than", 1, 10, 1, "Shows the reminder when less time than this is left. After a ready check, the blessings' time counts if it is longer.", Minutes)
  Slider("remindSize", "Icon size", 24, 80, 4, "The size of the reminder icons.", tostring)
  Button("Reminder position", "Move", function () BTL.MoveReminders() end, "Shows the reminders so you can drag them. Click again when done.")

  Header("Auras on the stance bar")
  Checkbox("auraLight", "Glow on a missing aura", "A light goes around the aura you should have on but don't, in the color of its paladin. Red: two paladins have the same aura.")
  Checkbox("auraNames", "Paladin names", "Shows over each aura the name of the other paladin who has it.")
  Slider("auraNameSize", "Name size", 6, 16, 1, "The size of those names.", tostring)

  Settings.RegisterAddOnCategory(category)
end

function BTL.OpenOptions()
  if InCombatLockdown() then Print("not during combat.") return end
  if category then Settings.OpenToCategory(category:GetID()) end
end

------------------------------------------------------------------------
-- Setup

local function CreateBar()
  holder = CreateFrame("Frame", "ByTheLightBar", UIParent)
  holder:SetSize(SIZE, SIZE)
  holder:SetMovable(true)
  holder:SetClampedToScreen(true)
  holder:SetScale(db.scale or 1)
  holder:ClearAllPoints()
  if db.point then
    local p = db.point
    holder:SetPoint(p[1], UIParent, p[2], p[3], p[4])
  else
    holder:SetPoint("CENTER", UIParent, "CENTER", 0, -180)
  end

  -- Buffs the next player who needs it (also a key: Key Bindings > AddOns)
  autoButton = SecureButton("ByTheLightAuto", holder, SIZE)
  Tooltip(autoButton, function (self)
    GameTooltip:AddLine("By The Light", 1, 0.82, 0.25)
    local best = self.best
    if best then
      GameTooltip:AddLine("Next: "..best.spell.." on "..FirstName(best.member.name)
        ..(best.member.problem == "far" and " (far)" or ""), 1, 1, 1)
    elseif self.far then
      GameTooltip:AddLine("Those without your blessing are too far", 1, 0.6, 0.2)
    else
      GameTooltip:AddLine("Everyone has your blessings", 0.5, 1, 0.5)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click: buff the next one", 0.7, 0.7, 0.7)
    GameTooltip:AddLine("Right click: who gives what", 0.7, 0.7, 0.7)
    if not db.locked then GameTooltip:AddLine("Shift + drag: move", 0.7, 0.7, 0.7) end
  end)
  -- (right click: the window, not a cast)
  autoButton:SetAttribute("type2", "btlwindow")
  autoButton:HookScript("OnClick", function (_, button, down)
    if button == "RightButton" and not down then BTL.ToggleWindow() end
  end)

  rfButton = SecureButton("ByTheLightRF", holder, SIZE)
  Tooltip(rfButton, function (self)
    GameTooltip:AddLine(rf.name or "Righteous Fury", 1, 0.82, 0.25)
    GameTooltip:AddLine(self.active and "On" or "Off", 1, 1, 1)
    GameTooltip:AddLine("Click: on  Right click: off", 0.7, 0.7, 0.7)
  end)

  sealButton = SecureButton("ByTheLightSeal", holder, SIZE)
  sealButton:SetAttribute("type2", "btlseal")
  sealButton:HookScript("OnClick", function (_, button, down)
    if button ~= "RightButton" or down or InCombatLockdown() then return end
    -- (the next seal I know)
    local count = #SEAL_IDS
    for step = 1, count do
      local i = ((db.seal or 0) + step - 1) % count + 1
      if spells.seal[i].known then db.seal = i break end
    end
    Refresh()
    if GameTooltip:IsOwned(sealButton) then sealButton:GetScript("OnEnter")(sealButton) end
  end)
  Tooltip(sealButton, function (self)
    GameTooltip:AddLine(self.spell or "Seal", 1, 0.82, 0.25)
    if self.active then GameTooltip:AddLine("On", 1, 1, 1) end
    GameTooltip:AddLine("Click: cast it  Right click: next seal", 0.7, 0.7, 0.7)
  end)

  -- The class buttons: over the bar, those that still need my blessing
  -- (they come and go out of combat only: the game doesn't let addons show or
  -- hide casting buttons in a fight)
  classRow = CreateFrame("Frame", nil, holder)
  classRow:SetSize(SIZE, SIZE)

  flyout = CreateFrame("Frame", nil, holder)
  flyout:Hide()
  -- (gone when the mouse leaves the class button and the players)
  local since = 0
  flyout:SetScript("OnUpdate", function (self, elapsed)
    since = since + elapsed
    if since < 0.2 then return end
    since = 0
    if not (self:IsMouseOver(4, -4, -4, 120) or (self.owner and self.owner:IsMouseOver())) then HideFlyout() end
  end)

  -- The bar comes back to full sight under the mouse
  holder:SetScript("OnUpdate", function (self, elapsed)
    self.since = (self.since or 0) + elapsed
    if self.since < 0.25 then return end
    self.since = 0
    if self.idle then self:SetAlpha(self:IsMouseOver() and 1 or db.idleOpacity / 100) end
  end)
end

local events = CreateFrame("Frame")
local ticker

local function NothingAssigned()
  for _, b in pairs(assign[me] or {}) do if b > 0 then return false end end
  return true
end

local function Start()
  C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
  C_ChatInfo.RegisterAddonMessagePrefix(BTL.PREFIX)
  me = CleanName(GetUnitName("player", true)) or UnitName("player")
  ScanSpells()
  UpdateRoster()
  if not holder then CreateBar() end
  holder:Show()
  initialized = true
  BuildOptions()
  -- First time: my blessings shared out already, so the bar has something to do
  if NothingAssigned() then AutoAssign() end
  if Channel() then
    Send("REQ")
    SendSelf()
  end
  -- (the times on the buttons: once a second is plenty)
  if not ticker then
    ticker = C_Timer.NewTicker(1, function ()
      if not isPaladin then return end
      if BTL.rescan and GetTime() > BTL.rescan then Dirty() end
      BuildTasks()
      BuildReminders()
      if not InCombatLockdown() then UpdateSecure() end
      UpdateLook()
    end)
  end
  Refresh()
end

events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function (self, event, ...)
  if event == "ADDON_LOADED" then
    if ... ~= ADDON then return end
    ByTheLightDB = ByTheLightDB or {}
    db = ByTheLightDB
    for key, value in pairs(DEFAULTS) do
      if db[key] == nil then db[key] = value end
    end
    -- (0.1.0 showed them: hidden once, like a new install)
    if not db.fewerButtons then
      db.fewerButtons = true
      db.showRF, db.showSeal = false, false
    end
    db.assign = db.assign or {}
    db.auraAssign = db.auraAssign or {}
    db.judge = db.judge or {}
    BTL.judge = db.judge
    db.normal = db.normal or {}
    -- (who had my blessings before a /reload: the game may be hiding the buffs)
    for key, ends in pairs(db.blessed or {}) do
      if ends > time() then expires[key] = GetTime() + ends - time() end
    end
    db.blessed = nil
    if db.furyEnds and db.furyEnds > time() then rf.ends, rf.wanted = GetTime() + db.furyEnds - time(), true end
    if db.furyOff then rf.off, rf.wanted = true, false end
    db.furyEnds, db.furyOff = nil, nil
    assign, auraAssign, normal = db.assign, db.auraAssign, db.normal
    -- (saved by 0.1.0: Salvation and Light)
    for _, list in pairs(assign) do
      for class, b in pairs(list) do list[class] = Blessing(b) end
    end
    for _, classes in pairs(normal) do
      for _, players in pairs(classes) do
        for player, b in pairs(players) do
          if Blessing(b) == 0 then players[player] = nil end
        end
      end
    end
    return
  end

  if event == "PLAYER_LOGOUT" then
    db.blessed = {}
    db.furyOff = rf.off
    if rf.ends and rf.ends > GetTime() then
      db.furyEnds = math.floor(time() + math.min(rf.ends - GetTime(), RF_TIME))
    end
    for key, ends in pairs(expires) do
      local left = math.min(ends - GetTime(), BLESSING_TIME)
      if left > 0 then db.blessed[key] = math.floor(time() + left) end
    end
    return
  end

  if event == "PLAYER_LOGIN" then
    local _, class = UnitClass("player")
    isPaladin = class == "PALADIN"
    if not isPaladin then return end
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
    self:RegisterEvent("PLAYER_LOGOUT")
    self:RegisterEvent("SPELLS_CHANGED")
    self:RegisterEvent("GROUP_ROSTER_UPDATE")
    self:RegisterEvent("CHAT_MSG_ADDON")
    self:RegisterEvent("UNIT_AURA")
    self:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
    self:RegisterEvent("UPDATE_SHAPESHIFT_FORMS")
    self:RegisterEvent("READY_CHECK")
    self:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player")
    self:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    self:RegisterEvent("PLAYER_REGEN_ENABLED")
    self:RegisterEvent("PLAYER_REGEN_DISABLED")
    Start()
    return
  end

  if event == "CHAT_MSG_ADDON" then
    local prefix, msg, _, sender = ...
    if prefix == PREFIX then OnMessage(sender, msg)
    elseif prefix == BTL.PREFIX then BTL.OnJudge(sender, msg) end
    return
  end

  if event == "UPDATE_SHAPESHIFT_FORM" or event == "UPDATE_SHAPESHIFT_FORMS" then
    Dirty()
    return
  end

  if event == "UNIT_AURA" then
    local unit = ...
    if unit == "player" or (Readable(unit) and (unit:find("^party") or unit:find("^raid"))) then Dirty() end
    return
  end

  -- My own casts: the game may hide the buffs in a fight, but not these
  if event == "UNIT_SPELLCAST_SENT" then
    local _, target, _, id = ...
    self.sentTarget = CleanName(target)
    if Readable(id) and id == OATH_ID then self.oathTarget = self.sentTarget end
    return
  end
  if event == "UNIT_SPELLCAST_SUCCEEDED" then
    local _, _, id = ...
    if not Readable(id) then return end
    if id == RF_ID then
      rf.ends, rf.wanted, rf.off = GetTime() + RF_TIME, true, nil
      Dirty()
    elseif id == OATH_ID then
      oath.ends, oath.on = GetTime() + OATH_TIME, self.oathTarget or oath.on
      Dirty()
    else
      BlessingCast(id, self.sentTarget)
    end
    return
  end

  if event == "GROUP_ROSTER_UPDATE" then
    local wasGrouped = self.grouped
    self.grouped = IsInGroup()
    UpdateRoster()
    -- (just joined: ask the others and tell them about me)
    if self.grouped and not wasGrouped then
      rf.off = nil -- (a new group: its roles count again)
      lastSent = nil
      Send("REQ")
      SendSelf()
    end
    Dirty()
    if window and window:IsShown() then window:Update() end
    return
  end

  if event == "SPELLS_CHANGED" then
    if ScanSpells() then
      if NothingAssigned() then AutoAssign() end
      SendSelf()
    end
    Dirty()
    return
  end

  if event == "PLAYER_ENTERING_WORLD" then
    me = CleanName(GetUnitName("player", true)) or me
    self.grouped = IsInGroup()
    if not self.grouped then rf.off = nil end
    UpdateRoster()
    Dirty()
    return
  end

  if event == "READY_CHECK" then
    readyUntil = GetTime() + READY_FOR
    Dirty()
    -- (a moment later: the buffs read again first)
    C_Timer.After(0.5, ReadySummary)
    return
  end

  if event == "PLAYER_REGEN_DISABLED" then
    readyUntil = 0 -- (the fight started)
    HideFlyout()
    -- (the last chance to give the buttons their players)
    BuildTasks()
    BuildReminders()
    UpdateSecure(true)
    return
  end

  if event == "PLAYER_REGEN_ENABLED" then
    if pendingSecure then
      pendingSecure = false
    end
    Dirty()
    return
  end
end)

------------------------------------------------------------------------
-- Key bindings and the slash command

BINDING_HEADER_BYTHELIGHT = "By The Light"
_G["BINDING_NAME_CLICK ByTheLightAuto:LeftButton"] = "Buff the next player"
BINDING_NAME_BYTHELIGHT_WINDOW = "Who gives what (window)"

SLASH_BYTHELIGHT1 = "/btl"
SLASH_BYTHELIGHT2 = "/bythelight"
SlashCmdList.BYTHELIGHT = function (text)
  text = (text or ""):lower():match("^%s*(.-)%s*$")
  if not isPaladin then
    Print("only for paladins.")
    return
  end
  if text == "lock" then
    db.locked = not db.locked
    Print(db.locked and "bar locked." or "bar unlocked: Shift + drag a button to move it.")
  elseif text == "reset" then
    ResetPosition()
  elseif text == "move" then
    BTL.MoveReminders()
  elseif text == "options" or text == "config" then
    BTL.OpenOptions()
  elseif text == "rf" then
    db.showRF = not db.showRF
    Print(db.showRF and "Righteous Fury button shown." or "Righteous Fury button hidden.")
    Dirty()
  elseif text == "seal" then
    db.showSeal = not db.showSeal
    Print(db.showSeal and "seal button shown." or "seal button hidden.")
    Dirty()
  elseif text == "ready" then
    ReadySummary(true)
  elseif text == "classes" then
    if InCombatLockdown() then Print("not during combat.") return end
    db.showClasses = not db.showClasses
    Print(db.showClasses and "all class buttons shown." or "class buttons shown only while they need your blessing.")
    Dirty()
  elseif text == "report" then
    BTL.Report()
  elseif text:match("^scale") then
    local scale = tonumber(text:match("^scale%s+([%d%.]+)"))
    if InCombatLockdown() then Print("not during combat.") return end
    if scale and scale >= 0.5 and scale <= 2 then
      db.scale = scale
      Dirty()
    else
      Print("/btl scale 0.5 to 2 (now "..(db.scale or 1)..")")
    end
  elseif text == "" then
    BTL.ToggleWindow()
  else
    Print("/btl (who gives what), /btl options, /btl report, /btl ready (ready check test), /btl lock, /btl move, /btl reset, /btl classes, /btl rf, /btl seal, /btl scale 1.2")
  end
end

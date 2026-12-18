-- By The Light: paladin blessings, auras and Righteous Fury, for WoW: Forever.
--
-- Who gives which blessing to which class is shared with the other paladins
-- of the group in PallyPower's own addon messages ("PLPWR"): paladins using
-- either addon see and change each other's assignments.
--
-- The buttons cast through the game's secure buttons. Their target can only
-- change out of combat: in combat they keep the last one (blessings last an
-- hour, they are given before the fight).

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
  -- The bar's look
  idleOpacity = 40,  -- nothing to do
  soonOpacity = 60,  -- a class whose blessing is only running out
  edge = 3,          -- the class colour round its button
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

local BLESSING_IDS = {
  19742, -- 1 Blessing of Wisdom
  19740, -- 2 Blessing of Might
  20217, -- 3 Blessing of Kings
  1038,  -- 4 Blessing of Salvation
  19977, -- 5 Blessing of Light
  20911, -- 6 Blessing of Sanctuary
}
-- The Greater Blessings: the whole class of the group at once, for a Symbol
-- of Kings
local GREATER_IDS = {
  25894, -- 1 Greater Blessing of Wisdom
  25782, -- 2 Greater Blessing of Might
  25898, -- 3 Greater Blessing of Kings
  25895, -- 4 Greater Blessing of Salvation
  25890, -- 5 Greater Blessing of Light
  25899, -- 6 Greater Blessing of Sanctuary
}
local SYMBOL_OF_KINGS = 21177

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
local SEAL_IDS = {
  21084,   -- Seal of Righteousness
  21082,   -- Seal of the Crusader
  20164,   -- Seal of Justice
  20165,   -- Seal of Light
  20166,   -- Seal of Wisdom
  20375,   -- Seal of Command
  1311656, -- Seal of Fury (Forever's tank seal)
}
-- Tanks don't want Salvation (less threat): they get one of these instead
local TANK_BLESSINGS = { 3, 6, 5, 2, 1 } -- Kings, Sanctuary, Light, Might, Wisdom

-- Auto-assign: the blessings each class wants, best first
local PRIORITY = {
  WARRIOR = { 3, 2, 5, 6 },    -- Kings, Might, Light, Sanctuary
  ROGUE   = { 3, 2, 4, 5 },    -- Kings, Might, Salvation, Light
  PRIEST  = { 1, 3, 4, 5 },    -- Wisdom, Kings, Salvation, Light
  DRUID   = { 3, 1, 2, 4, 5 },
  PALADIN = { 1, 3, 2, 4, 5 },
  HUNTER  = { 3, 1, 4, 5 },
  MAGE    = { 1, 3, 4, 5 },
  WARLOCK = { 1, 3, 4, 5 },
  SHAMAN  = { 1, 3, 2, 4, 5 },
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
  Resolve(holyShield, HOLY_SHIELD_ID)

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
  for _, member in ipairs(roster) do inGroup[member.name] = true end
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

local function SendNext()
  local item = table.remove(queue, 1)
  if not item then sending = false return end
  local channel = item.target and "WHISPER" or Channel()
  if channel then
    pcall(C_ChatInfo.SendAddonMessage, PREFIX, item.msg, channel, item.target)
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

local function ParseAssignString(paladin, text)
  local list = Ensure(assign, paladin)
  for class = 1, #CLASSES do
    local c = text:sub(class, class)
    list[class] = tonumber(c) or 0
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
    for i = 1, 6 do
      if numbers:sub(i * 2 - 1, i * 2 - 1) ~= "n" and numbers:sub(i * 2 - 1, i * 2 - 1) ~= "" then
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
      Ensure(assign, name)[tonumber(class) or 0] = tonumber(value) or 0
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
        b = tonumber(b) or 0
        players[UnwireName(tname)] = b > 0 and b or nil
      end
    end
  end

  name, value = msg:match("^MASSIGN (.*) (%S+)$")
  if name then
    name = CleanName(name)
    if name and Allowed(name) then
      local list = Ensure(assign, name)
      for c = 1, #CLASSES do list[c] = tonumber(value) or 0 end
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

------------------------------------------------------------------------
-- Changing assignments (and telling the others)

local function SetAssign(paladin, class, blessing)
  Ensure(assign, paladin)[class] = blessing
  Send("ASSIGN "..paladin.." "..class.." "..blessing)
  Dirty()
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

local function AutoAssign()
  local list = GroupPaladins()
  local plan = {}
  for _, paladin in ipairs(list) do plan[paladin] = {} end

  for class = 1, #CLASSES do
    local free = {}
    for _, paladin in ipairs(list) do free[paladin] = true end
    for _, blessing in ipairs(PRIORITY[CLASSES[class]]) do
      -- the paladin with the fewest blessings who has this one: the others
      -- are kept for the blessings only they have
      local best, bestCount
      for _, paladin in ipairs(list) do
        local info = pallys[paladin]
        if free[paladin] and info.blessings[blessing] then
          local count = 0
          for _ in pairs(info.blessings) do count = count + 1 end
          if not best or count < bestCount then best, bestCount = paladin, count end
        end
      end
      if best then
        plan[best][class] = blessing
        free[best] = nil
      end
    end
  end

  for _, paladin in ipairs(list) do
    if CanEdit(paladin) then
      local row = Ensure(assign, paladin)
      for class = 1, #CLASSES do row[class] = plan[paladin][class] or 0 end
      Send("PASSIGN "..paladin.."@"..AssignString(paladin))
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
    for class = 1, #CLASSES do
      local b = assign[paladin] and assign[paladin][class] or 0
      if b > 0 and present[class] then
        if not byBlessing[b] then byBlessing[b] = {} order[#order + 1] = b end
        local name = (LOCALIZED_CLASS_NAMES_MALE or {})[CLASSES[class]] or CLASSES[class]
        table.insert(byBlessing[b], name)
      end
    end
    local parts = {}
    for _, b in ipairs(order) do
      local spell = spells.blessing[b] and spells.blessing[b].name or ("Blessing "..b)
      parts[#parts + 1] = spell..": "..table.concat(byBlessing[b], ", ")
    end
    local a = auraAssign[paladin] or 0
    if a > 0 and spells.aura[a] and spells.aura[a].name then parts[#parts + 1] = spells.aura[a].name end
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

-- nil: can be buffed; otherwise why not
local function Problem(member)
  if Flag(UnitIsConnected, member.unit) == false then return "offline" end
  if Flag(UnitIsDeadOrGhost, member.unit) then return "dead" end
  if member.unit ~= "player" then
    local ok, inRange, checked = pcall(UnitInRange, member.unit)
    if ok and Readable(inRange) and Readable(checked) and checked and not inRange then return "far" end
  end
end

-- The blessing I give this player, and whether it's their own (not the class')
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

-- A tank's blessing instead of Salvation: the first I have that no other
-- paladin already gives that class
local function TankBlessing(class)
  local given = {}
  for paladin, list in pairs(assign) do
    if paladin ~= me and pallys[paladin] and list[class] then given[list[class]] = true end
  end
  for _, b in ipairs(TANK_BLESSINGS) do
    if spells.blessing[b] and spells.blessing[b].known and not given[b] then return b end
  end
  return 0
end

local function MyBlessing(member)
  local own = normal[me] and normal[me][member.class] and normal[me][member.class][member.name]
  if own and own > 0 then return own, true end
  local list = assign[me]
  local blessing = list and list[member.class] or 0
  member.tank = IsTank(member.unit)
  if blessing == 4 and member.tank then return TankBlessing(member.class), true end
  return blessing, false
end

local function HasAura(unit, name)
  if not (name and C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName) then return end
  local ok, data = pcall(C_UnitAuras.GetAuraDataBySpellName, unit, name, "HELPFUL")
  if not ok then return end
  if data == nil then return false end
  if not Readable(data) then return end
  return true, data
end

-- When the blessing runs out: nil hidden (in combat), 0 not on
local function Expiry(unit, name, previous)
  local found, data = HasAura(unit, name)
  if found == nil then return nil end
  if not found then return 0 end
  local ok, time = pcall(function () return data.expirationTime end)
  if ok and Readable(time) then return (time > 0) and time or math.huge end
  return (previous and previous > 0) and previous or GetTime() + 3600
end

-- The normal and the Greater one count the same (kept under the normal name)
local function ScanMember(member)
  local blessing = MyBlessing(member)
  local entry = blessing > 0 and spells.blessing[blessing]
  if not (entry and entry.name) then return end
  local key = member.name.."|"..entry.name
  local normalTime = Expiry(member.unit, entry.name, expires[key])
  local greater = spells.greater[blessing]
  local greaterTime = greater and greater.name and Expiry(member.unit, greater.name, expires[key])
  if normalTime == nil and greaterTime == nil then return end -- (hidden, in combat: what we knew stays)
  expires[key] = math.max(normalTime or 0, greaterTime or 0)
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
  if rf.known then rf.ends = Expiry("player", rf.name, rf.ends) or rf.ends end
  if not oath.known then return end
  -- (nil: can't tell, in combat or too far to see; what we knew stays)
  local function Ends(member)
    if member.unit ~= "player" and Flag(UnitIsVisible, member.unit) == false then return nil end
    local ok, data = pcall(C_UnitAuras.GetAuraDataBySpellName, member.unit, oath.name, "HELPFUL|PLAYER")
    if not ok then return nil end
    if data == nil then return 0 end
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
  if rf.known and (db.remindRF == "always" or (db.remindRF == "auto" and (holyShield.known or IsTank("player")))) then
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
    local blessing, own = MyBlessing(member)
    local entry = blessing > 0 and spells.blessing[blessing]
    if entry and entry.known and entry.name then
      local key = own and ("own|"..member.name) or member.class
      local task = tasks[key]
      if not task then
        task = { class = member.class, blessing = blessing, spell = entry.name, icon = entry.icon,
          own = own, members = {} }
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
    -- (no Greater Salvation with a tank in the class: it reaches them too)
    local tankInClass = false
    if task.blessing == 4 then
      for _, member in ipairs(roster) do
        if member.class == task.class and member.tank then tankInClass = true end
      end
    end
    task.tankInClass = tankInClass
    -- (one of the class dead or far: no Greater yet, it would miss them and
    -- cost a Symbol of Kings again later; offline ones aren't waited for)
    task.waiting = 0
    for _, member in ipairs(task.members) do
      if member.problem == "dead" or member.problem == "far" then task.waiting = task.waiting + 1 end
    end
    -- (only one needs it: the normal one lasts as long and costs nothing)
    task.single = db.saveSymbols and (task.missing == 1 or #task.members == 1)
    if not db.waitAll then task.waiting = 0 end
    if not task.own and not tankInClass and task.waiting == 0 and not task.single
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
end

local function SortedTasks()
  local list = {}
  for _, task in pairs(tasks) do
    if not task.own then list[#list + 1] = task end
  end
  table.sort(list, function (a, b) return a.class < b.class end)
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

-- A soft light around the icon, breathing: something to look at
-- (a thin edge in that colour, with two trails of light going round it)
local TRAILS, TRAIL_DOTS, DOT, LAP = 2, 9, 4, 2.2 -- LAP: seconds for one turn
local function MoveTrails(glow, elapsed)
  glow.since = (glow.since or 0) + elapsed
  if glow.since < 0.03 then return end -- (about 30 times a second is smooth enough)
  glow.turn = ((glow.turn or 0) + glow.since / (glow.lap or LAP)) % 1
  glow.since = 0
  local w, h = glow:GetSize()
  local around = 2 * (w + h)
  for i = 1, glow.moving or #glow.dots do
    local dot = glow.dots[i]
    local s = ((glow.turn + dot.offset) % 1) * around
    local x, y
    if s < w then x, y = s, 0
    elseif s < w + h then x, y = w, s - w
    elseif s < 2 * w + h then x, y = w - (s - w - h), h
    else x, y = 0, h - (s - 2 * w - h) end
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
        dot:SetSize(DOT, DOT)
        -- (the head bright, the tail fading)
        dot.offset = (trail - 1) / TRAILS - (i - 1) * 0.02
        dot.alpha = 1 - (i - 1) / TRAIL_DOTS
        glow.dots[#glow.dots + 1] = dot
      end
    end
    glow:SetScript("OnUpdate", MoveTrails)
    button.glow = glow
  end
  if r then
    button.glow.lap = lap
    local light = plain and 0 or 0.45
    for _, t in ipairs(button.glow.edges) do t:SetColorTexture(r, g, b, plain and 0 or 0.85) end
    button.glow.moving = plain and TRAIL_DOTS or #button.glow.dots
    for i, dot in ipairs(button.glow.dots) do
      dot:SetShown(i <= button.glow.moving)
      dot:SetColorTexture(math.min(1, r + light), math.min(1, g + light), math.min(1, b + light), dot.alpha)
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

local function SecureButton(name, parent, size)
  local button = CreateFrame("Button", name, parent, "SecureActionButtonTemplate")
  button:RegisterForClicks("AnyUp", "AnyDown")
  Style(button, size)
  Movable(button)
  return button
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
    button:SetAttribute("type", "spell")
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

local function ClassButton(class)
  local button = classButtons[class]
  if button then return button end
  button = SecureButton(nil, classRow, SIZE)
  button.class = class
  button:SetAttribute("type", "spell")
  -- (the class: the edge in its colour)
  -- (thick, with a thin black line inside so it stands out from the icon)
  ClassEdge(button)
  button.border:SetColorTexture(ClassColor(class))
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
    GameTooltip:AddLine(" ")
    if task.gspell then
      GameTooltip:AddLine("Left click: Greater Blessing, the whole class ("..(BTL.symbols or 0).." Symbols of Kings)", 0.7, 0.7, 0.7)
      GameTooltip:AddLine("Right click: normal blessing, whoever has least time left", 0.7, 0.7, 0.7)
    else
      GameTooltip:AddLine("Left click: whoever needs it", 0.7, 0.7, 0.7)
      GameTooltip:AddLine("Right click: whoever has least time left", 0.7, 0.7, 0.7)
      local greater = spells.greater[task.blessing]
      if task.tankInClass then
        GameTooltip:AddLine("A tank is of this class: no Greater Salvation (the tank gets another blessing)", 1, 0.6, 0.2, true)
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
  classButtons[class] = button
  return button
end

-- The cast targets: only out of combat
local function UpdateSecure()
  if InCombatLockdown() then return false end
  if holder.scale ~= db.scale then
    holder.scale = db.scale
    holder:SetScale(db.scale)
  end
  local list = SortedTasks()

  -- The next one to buff, anywhere
  local best
  for _, task in pairs(tasks) do
    local member = task.next
    if member and (not best or (best.member.problem == "far" and member.problem ~= "far")
      or ((best.member.problem == "far") == (member.problem == "far") and member.left < best.member.left)) then
      -- (a whole class missing it: the Greater one)
      if task.gspell and task.gtarget then
        best = { member = task.gtarget, spell = task.gspell, icon = task.gicon }
      else
        best = { member = member, spell = task.spell, icon = task.icon }
      end
    end
  end
  -- (Righteous Fury and the Oath come before the blessings)
  for i = #reminders, 1, -1 do
    local entry = reminders[i].entry
    local member
    if entry == oath then member = OathTarget()
    else
      for _, m in ipairs(roster) do if m.name == me then member = m end end
    end
    if member then best = { member = member, spell = entry.name, icon = entry.icon } end
  end
  autoButton.best = best
  if best then
    autoButton:SetAttribute("type", "spell")
    autoButton:SetAttribute("spell", best.spell)
    autoButton:SetAttribute("unit", best.member.unit)
  else
    autoButton:SetAttribute("type", nil)
  end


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
  Place(autoButton)
  if rf.known and db.showRF then Place(rfButton) else rfButton:Hide() end
  if sealButton.spell and db.showSeal then Place(sealButton) else sealButton:Hide() end
  holder:SetSize(math.max(SIZE, x - GAP), SIZE)

  -- The classes: a row of their own, over the bar, with those that still need
  -- my blessing (all of them with /btl classes)
  x = 0
  local pad, dir = db.edge + 1, db.classDir
  if classRow.pad ~= pad or classRow.dir ~= dir then
    classRow.pad, classRow.dir = pad, dir
    local away = GAP + pad + 4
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
    x = x + size + GAP + 2 * pad + 5 -- (room for the light)
  end
  for _, task in ipairs(list) do
    if task.missing > 0 or db.showClasses then
    local button = ClassButton(task.class)
    button.task = task
    -- Left: the Greater Blessing (or the normal one without it); right: normal
    local left = task.gtarget or task.next or task.lowestUnit
    if not task.gspell then left = task.next or task.lowestUnit end
    button:SetAttribute("spell1", task.gspell or task.spell)
    button:SetAttribute("unit1", left and left.unit or nil)
    button:SetAttribute("spell2", task.spell)
    button:SetAttribute("unit2", (task.next or task.lowestUnit) and (task.next or task.lowestUnit).unit or nil)
    PlaceClass(button, task.soon and SOON_SIZE or SIZE)
    shown[task.class] = true
    end
  end
  for class, button in pairs(classButtons) do
    if not shown[class] then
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
      if #who > 1 then r, g, b = 1, 0.2, 0.15 end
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

  local best = autoButton.best
  autoButton.icon:SetTexture(best and best.icon or "Interface\\Icons\\Spell_Holy_FistOfJustice")
  autoButton.icon:SetDesaturated(not best)
  -- (how many are without it; nobody: the time left of the first to run out)
  local total, none, lowest = 0, 0, nil
  for _, task in pairs(tasks) do
    total, none = total + task.missing, none + task.none
    if task.soon and (not lowest or task.lowest < lowest) then lowest = task.lowest end
  end
  autoButton.text:SetText(none > 0 and none or (lowest and FormatTime(lowest)) or "")
  Need(autoButton, total > 0 or #reminders > 0)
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
      button.icon:SetTexture(task.gicon or task.icon)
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
        local r, g, b = ClassColor(button.class)
        Glow(button, r, g, b, true, task.urgent and LAP / 2 or LAP)
      elseif button.glow then Glow(button) end
      anything = anything or task.missing > 0
    end
  end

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

------------------------------------------------------------------------
-- The assignment window

local function SpellIcon(kind, i)
  local entry = spells[kind][i]
  return entry and entry.icon
end

local function CycleBlessing(paladin, class, step)
  local info = pallys[paladin]
  if not info then return end
  -- (a blessing another paladin already gives this class is skipped)
  local taken = {}
  for other, list in pairs(assign) do
    if other ~= paladin and pallys[other] and list[class] and list[class] > 0 then taken[list[class]] = true end
  end
  local options = { 0 }
  for i = 1, #BLESSING_IDS do
    if info.blessings[i] and not taken[i] then options[#options + 1] = i end
  end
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

  window.rows = {}
  -- A paladin's line (or column)
  local function ArrangeRow(row, i)
    local vertical = db.windowLayout == "vertical"
    row:ClearAllPoints()
    row.swatch:ClearAllPoints()
    row.name:ClearAllPoints()
    if vertical then
      row:SetSize(COLUMN, AURA_Y + CELL)
      row:SetPoint("TOPLEFT", LEFT + CLASS_W + (i - 1) * COLUMN, TOP)
      row.swatch:SetPoint("TOP", 0, 0)
      row.name:SetPoint("TOP", 0, -11)
      row.name:SetWidth(COLUMN - 4)
    else
      row:SetSize(AURA_X + CELL, CELL)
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
    end
    row.aura = Cell(function (_, step)
      if step == 0 then SetAura(row.paladin, 0) else CycleAura(row.paladin, step) end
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
  window.auto = Action("Auto", 70, function () AutoAssign() window:Update() end,
    "Shares the blessings and the auras out among the paladins. The group leader changes everyone's; otherwise only yours (and of those who allow it).")
  window.clear = Action("Clear", 70, function () ClearAssignments() window:Update() end,
    "Takes away the blessings: everyone's if you are the group leader, otherwise only yours.")
  window.refresh = Action("Refresh", 70, function () Send("REQ") SendSelf() window:Update() end,
    "Asks the other paladins for their blessings again.")
  window.report = Action("Report", 70, function () BTL.Report() end,
    "Tells the group in the chat who gives which blessing.")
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
      end
      local a = auraAssign[paladin] or 0
      row.aura.icon:SetTexture(a > 0 and SpellIcon("aura", a) or nil)
      row.aura.tip = a > 0 and spells.aura[a] and spells.aura[a].name or nil
      row.swatch:SetColorTexture(PaladinColor(paladin))
      row:Show()
    end
    for i = #list + 1, #self.rows do self.rows[i]:Hide() end
    self.empty:SetText(#list <= 1 and "Other paladins of the group appear here when they use By The Light or PallyPower." or "")
    self.free:SetChecked(db.freeassign)

    local width, grid, bottom
    if db.windowLayout == "vertical" then
      width = math.max(LEFT * 2 + CLASS_W + #list * COLUMN, 190)
      grid, bottom = AURA_Y + CELL, 94
    else
      width = math.max(LEFT * 2 + AURA_X + CELL, 480)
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

  Header("Bar")
  -- (kept as 1 = 100%, like /btl scale)
  AddSlider(Settings.RegisterProxySetting(category, "BYTHELIGHT_SCALE", Settings.VarType.Number, "Scale", 100,
    function () return math.floor(db.scale * 100 + 0.5) end,
    function (value) db.scale = value / 100 Apply() end),
    50, 200, 5, "The size of the whole bar.", Percent)
  Slider("edge", "Class color thickness", 0, 6, 1, "The thickness of the class color around each class button.",
    function (value) return value == 0 and "Off" or tostring(value) end)
  Slider("idleOpacity", "Opacity when done", 0, 100, 5, "The opacity of the bar when there is nothing to cast. Hovering over it shows it in full.", Percent)
  Slider("soonOpacity", "Opacity when running out", 20, 100, 5, "The opacity of a class button when its blessing is only running out.", Percent)
  Checkbox("urgentLight", "Light when running out", "A light in the class color goes around a class button while its blessing is running out, faster in the last minute.")
  Checkbox("showClasses", "Always show all classes", "Shows every class button, not only those that need your blessing.")
  Dropdown("classDir", "Class buttons direction", { { "right", "Right" }, { "left", "Left" }, { "up", "Up" }, { "down", "Down" } },
    "The direction in which the class buttons line up from the bar.")
  Checkbox("showRF", "Righteous Fury button", "Adds a Righteous Fury button to the bar.")
  Checkbox("showSeal", "Seal button", "Adds a seal button to the bar.")
  Checkbox("locked", "Lock position", "Prevents the bar from being moved with Shift-drag.")
  Button("Position", "Reset", ResetPosition, "Moves the bar back to the center of the screen.")

  Header("Text")
  Slider("textSize", "Text size", 50, 200, 10, "The size of the text on the buttons.", Percent)
  Dropdown("font", "Font", { { "default", "Default" }, { "friz", "Friz Quadrata" }, { "arial", "Arial Narrow" },
    { "morpheus", "Morpheus" }, { "skurri", "Skurri" } }, "The font of the text on the buttons.")
  Dropdown("outline", "Text outline", { { "default", "Default" }, { "none", "None" }, { "OUTLINE", "Thin" },
    { "THICKOUTLINE", "Thick" } }, "The outline around the text on the buttons.")

  Header("Blessings")
  Slider("refreshTime", "Renew below", 1, 30, 1, "A blessing with less time left than this needs casting again.", Minutes)
  Slider("readyTime", "Renew below after a ready check", 0, 30, 1, "The same, for 2 minutes after a ready check or until the fight starts.", Minutes)
  Checkbox("saveSymbols", "Save Symbols of Kings", "Casts the normal blessing when only one player of a class needs it.")
  Checkbox("waitAll", "Greater waits for everyone", "Casts no Greater Blessing while a player of the class is dead or far.")
  Dropdown("windowLayout", "Assignments layout", { { "horizontal", "Horizontal" }, { "vertical", "Vertical" } },
    "Horizontal: one row for each paladin. Vertical: one column for each paladin.")
  Button("Assignments", "Open", function () BTL.ToggleWindow() end, "Opens the window with who gives which blessing.")

  Header("Reminders on the screen")
  Dropdown("remindRF", "Righteous Fury", { { "auto", "When tanking" }, { "always", "Always" }, { "off", "Off" } },
    "Reminds you when Righteous Fury is about to run out, or is missing in a group or a fight. When tanking: with the tank role or the Holy Shield talent.")
  Checkbox("remindOath", "Oath of Light", "The same for your Oath of Light, while you are in a group.")
  Slider("remindTime", "Remind below", 1, 10, 1, "Reminds you with less time left than this. After a ready check, the time set for blessings counts if it is longer.", Minutes)
  Slider("remindSize", "Icon size", 24, 80, 4, "The size of the reminders.", tostring)
  Button("Position", "Move", function () BTL.MoveReminders() end, "Shows the reminders so that you can drag them. Click again when done.")

  Header("Auras on the stance bar")
  Checkbox("auraLight", "Light on auras", "A light goes around an aura that should be on and isn't, in the color of its paladin. Red: two paladins have the same aura.")
  Checkbox("auraNames", "Paladin names", "Shows the name of the paladin above their aura.")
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
      GameTooltip:AddLine("Next: "..best.spell.." on "..FirstName(best.member.name), 1, 1, 1)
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
    db.normal = db.normal or {}
    assign, auraAssign, normal = db.assign, db.auraAssign, db.normal
    return
  end

  if event == "PLAYER_LOGIN" then
    local _, class = UnitClass("player")
    isPaladin = class == "PALADIN"
    if not isPaladin then return end
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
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
    if prefix == PREFIX then OnMessage(sender, msg) end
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
    if Readable(id) and id == OATH_ID then self.oathTarget = CleanName(target) end
    return
  end
  if event == "UNIT_SPELLCAST_SUCCEEDED" then
    local _, _, id = ...
    if not Readable(id) then return end
    if id == RF_ID then
      rf.ends = GetTime() + RF_TIME
      Dirty()
    elseif id == OATH_ID then
      oath.ends, oath.on = GetTime() + OATH_TIME, self.oathTarget or oath.on
      Dirty()
    end
    return
  end

  if event == "GROUP_ROSTER_UPDATE" then
    local wasGrouped = self.grouped
    self.grouped = IsInGroup()
    UpdateRoster()
    -- (just joined: ask the others and tell them about me)
    if self.grouped and not wasGrouped then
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
    UpdateRoster()
    Dirty()
    return
  end

  if event == "READY_CHECK" then
    readyUntil = GetTime() + READY_FOR
    Dirty()
    return
  end

  if event == "PLAYER_REGEN_DISABLED" then
    readyUntil = 0 -- (the fight started)
    HideFlyout()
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
    Print("/btl (who gives what), /btl options, /btl report, /btl lock, /btl move, /btl reset, /btl classes, /btl rf, /btl seal, /btl scale 1.2")
  end
end

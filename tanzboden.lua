-- TANZBODEN (als startup.lua speichern)
-- Monitor liegt auf dem Boden, 7 breit x 6 hoch (andere Groessen gehen auch)
-- ===== HIER ANPASSEN =====
local KACHELN = 2    -- Kacheln pro Block in jede Richtung (1 = grosse Kacheln)
local WECHSEL = 20   -- Sekunden bis zum naechsten Muster bei "Automatisch"
-- =========================

local PROTOKOLL = "tanznetz"
local DATEI = "tanz_muster"

peripheral.find("modem", rednet.open)
if not rednet.isOpen() then error("Kein Modem gefunden!", 0) end
local mon = peripheral.find("monitor")
if not mon then error("Kein Monitor gefunden!", 0) end
mon.setTextScale(1)

-- Eigene Farben: 0 bis b = Regenbogen in 12 Schritten, c = weiss, d = dunkel, f = schwarz
local HEX = "0123456789abcdef"
local function palette(nr, r, g, b) mon.setPaletteColor(2 ^ nr, r, g, b) end
for i = 0, 11 do
  local h = i / 2
  local x = 1 - math.abs(h % 2 - 1)
  local f = ({ { 1, x, 0 }, { x, 1, 0 }, { 0, 1, x }, { 0, x, 1 }, { x, 0, 1 }, { 1, 0, x } })[math.floor(h) + 1]
  palette(i, f[1], f[2], f[3])
end
palette(12, 1, 1, 1)
palette(13, 0.12, 0.1, 0.2)
palette(15, 0.02, 0.02, 0.04)

local function farbe(nr)  -- Regenbogenfarbe, laeuft nach 12 wieder von vorn
  nr = math.floor(nr) % 12 + 1
  return HEX:sub(nr, nr)
end

-- ---------- Musik vom Musik-Computer ----------
local musik = { laeuft = false, hoehen = {}, letzte = -10 }
local bass, bassVorher, schlagZeit, schlaege = 0, 0, 0, 0
local lauf = 0  -- waechst mit der Musik, bei viel Bass schneller

local function spielt()
  return musik.laeuft and os.clock() - musik.letzte < 2
end

-- true, wenn gerade ein Bassschlag kommt (hoechstens etwa 3 pro Sekunde)
local function taktPruefen()
  if not spielt() then
    lauf = lauf + 0.12
    return false
  end
  local h = musik.hoehen
  bass = ((h[1] or 0) + (h[2] or 0)) / 2
  -- Ein Schlag ist, wenn der Bass ansteigt. Kommt lange keiner, geht es trotzdem weiter
  local pause = os.clock() - schlagZeit
  local schlag = pause > 0.33 and bass > 0.35 and bass > bassVorher + 0.05 or pause > 0.8
  bassVorher = bass
  lauf = lauf + 0.12 + bass * 0.35
  if schlag then
    schlagZeit = os.clock()
    schlaege = schlaege + 1
  end
  return schlag
end

-- ---------- Muster ----------
-- Jedes Muster gibt fuer eine Kachel (x, y) ihre Farbe zurueck
local B, H = 0, 0  -- Kacheln in der Breite und Hoehe
local MUSTER = {}

local feld = {}
MUSTER[1] = { name = "Disco-Kacheln",
  schlag = function()
    for i = 1, B * H do
      if not feld[i] or math.random() < 0.5 then feld[i] = math.random(0, 11) end
    end
  end,
  kachel = function(x, y)
    if (x + y + schlaege) % 2 == 0 then return "d" end
    return farbe(feld[(y - 1) * B + x] or x + y)
  end }

MUSTER[2] = { name = "Ringe",
  kachel = function(x, y)
    local dx, dy = x - (B + 1) / 2, y - (H + 1) / 2
    local ring = math.sqrt(dx * dx + dy * dy) - lauf
    if ring % 3 < 1 then return "d" end
    return farbe(ring)
  end }

MUSTER[3] = { name = "Equalizer",
  kachel = function(x, y)
    local band = math.floor(math.abs(x - (B + 1) / 2)) + 1  -- Bass in der Mitte
    local hoch = (musik.hoehen[math.min(8, band)] or 0) * H / 2
    local weg = math.abs(y - (H + 1) / 2)
    if weg <= math.max(0.5, hoch) then return farbe(8 - weg * 1.5 + lauf * 0.2) end
    return "d"
  end }

MUSTER[4] = { name = "Streifen",
  kachel = function(x, y)
    local v = x + (schlaege % 8 < 4 and y or -y) + lauf * 1.5
    if v % 4 < 1.5 then return "d" end
    return farbe(math.floor(v / 4) * 5)
  end }

MUSTER[5] = { name = "Farbwolken",
  kachel = function(x, y)
    local v = math.sin(x * 0.45 + lauf * 0.5) + math.sin(y * 0.55 - lauf * 0.35)
      + math.sin((x + y) * 0.3 + lauf * 0.25)
    return farbe(v * 2.5 + lauf * 0.4)
  end }

local wellen = {}
MUSTER[6] = { name = "Wellen",
  schlag = function()
    wellen[#wellen + 1] = { x = math.random(1, B), y = math.random(1, H), r = 0, farbe = math.random(0, 11) }
    if #wellen > 6 then table.remove(wellen, 1) end
  end,
  schritt = function()
    for i = #wellen, 1, -1 do
      wellen[i].r = wellen[i].r + 0.7
      if wellen[i].r > B + H then table.remove(wellen, i) end
    end
  end,
  kachel = function(x, y)
    for i = #wellen, 1, -1 do
      local w = wellen[i]
      local weg = math.sqrt((x - w.x) ^ 2 + (y - w.y) ^ 2)
      if math.abs(weg - w.r) < 0.9 then return farbe(w.farbe) end
    end
    return "d"
  end }

-- ---------- Auswahl ----------
local wahl = 0  -- 0 = automatisch wechseln
if fs.exists(DATEI) then
  local f = fs.open(DATEI, "r")
  wahl = tonumber(f.readAll()) or 0
  f.close()
  if not MUSTER[wahl] then wahl = 0 end
end

local function aktuell()
  if not spielt() then return MUSTER[5] end  -- ohne Musik nur ruhige Farben
  if wahl > 0 then return MUSTER[wahl] end
  return MUSTER[math.floor(os.clock() / WECHSEL) % #MUSTER + 1]
end

-- ---------- Zeichnen ----------
local function zeichnen()
  local b, h = mon.getSize()
  local bloeckeB = math.floor(b * 0.09375 + 0.3125 + 0.5)
  local bloeckeH = math.floor(h * 0.140625 + 0.3125 + 0.5)
  B, H = bloeckeB * KACHELN, bloeckeH * KACHELN

  local muster = aktuell()
  if taktPruefen() and muster.schlag then muster.schlag() end
  if muster.schritt then muster.schritt() end

  local win = window.create(mon, 1, 1, b, h, false)
  local leer, schwarz = (" "):rep(b), ("f"):rep(b)
  for y = 1, H do
    local teile = {}
    for x = 1, B do
      local breite = math.floor(x * b / B) - math.floor((x - 1) * b / B)
      teile[x] = muster.kachel(x, y):rep(breite)
    end
    local zeile = table.concat(teile)
    for k = math.floor((y - 1) * h / H) + 1, math.floor(y * h / H) do
      win.setCursorPos(1, k)
      win.blit(leer, schwarz, zeile)
    end
  end
  win.setVisible(true)
end

-- ---------- Design, in allen BomberComputer-Scripts gleich ----------
local DESIGN = {
  [colors.black] = 0x12151C, [colors.gray] = 0x39414F, [colors.lightGray] = 0x96A0B0,
  [colors.white] = 0xF2F4F8, [colors.green] = 0x3B9B68, [colors.lime] = 0x6FD49A,
  [colors.red] = 0xB8475A, [colors.orange] = 0xE8A15A, [colors.yellow] = 0xEBCB7A,
  [colors.blue] = 0x33557F, [colors.lightBlue] = 0x86B9EA,
}
local function designSetzen(ziel)
  if not (ziel.isColor and ziel.isColor()) then return end
  for farbe, wert in pairs(DESIGN) do ziel.setPaletteColor(farbe, wert) end
end

-- Leert den Bildschirm und schreibt die Titelleiste
local function kopf(titel)
  designSetzen(term)
  term.setTextColor(colors.white)
  term.setBackgroundColor(colors.black)
  term.clear()
  term.setCursorPos(1, 1)
  term.setBackgroundColor(colors.blue)
  term.write((" "):rep((term.getSize())))
  term.setCursorPos(2, 1)
  term.write(titel)
  term.setBackgroundColor(colors.black)
  term.setCursorPos(1, 3)
end

local function menue()
  kopf("TANZBODEN")
  print((wahl == 0 and "> " or "  ") .. "0) Automatisch")
  for i, m in ipairs(MUSTER) do print((wahl == i and "> " or "  ") .. i .. ") " .. m.name) end
  print("")
  print("Musik: " .. (spielt() and "laeuft" or "aus oder keine Verbindung"))
end

-- ---------- Ablauf ----------
-- Schutz durch das gemeinsame Passwort. "bomber" kommt vom Updater, ohne Passwort gilt alles als echt
local function echt(n) return not bomber or (bomber.pruefen(n)) end

local function waehlen(nr)
  if nr ~= 0 and not MUSTER[nr] then return end
  wahl = nr
  local f = fs.open(DATEI, "w")
  f.write(tostring(wahl))
  f.close()
end

-- Sagt dem Musik-Computer, welche Muster es gibt und welches laeuft
local function melden()
  local namen = {}
  for i, m in ipairs(MUSTER) do namen[i] = m.name end
  rednet.broadcast({ typ = "boden", muster = namen, wahl = wahl }, PROTOKOLL)
end

local function empfangen()
  while true do
    local _, n = rednet.receive(PROTOKOLL)
    if type(n) == "table" and type(n.hoehen) == "table" then
      musik = { laeuft = n.laeuft == true, hoehen = n.hoehen, letzte = os.clock() }
    elseif type(n) == "table" and n.typ == "muster" and type(n.nr) == "number" and echt(n) then
      waehlen(n.nr)
      melden()
    elseif type(n) == "table" and n.typ == "neustart" and os.clock() > 10 and echt(n) then
      -- Kurz nach dem eigenen Start nicht noch einmal, z.B. nach einem Server-Neustart
      os.reboot()
    end
  end
end

local function tanzen()
  while true do
    zeichnen()
    sleep(spielt() and 0.1 or 0.5)  -- ohne Musik reichen 2 Bilder pro Sekunde
  end
end

local function bedienen()
  while true do
    menue()
    melden()
    local timer = os.startTimer(2)
    local event, a
    repeat
      event, a = os.pullEvent()
    until event == "char" or (event == "timer" and a == timer)
    local nr = event == "char" and tonumber(a)
    if nr then waehlen(nr) end
  end
end

parallel.waitForAny(empfangen, tanzen, bedienen)

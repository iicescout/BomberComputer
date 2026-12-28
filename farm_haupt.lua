-- HAUPTCOMPUTER (als startup.lua speichern)
-- Diese Liste gilt nur beim ersten Start. Danach steht sie in der Datei
-- "farmen_config" auf dem Computer und wird von Updates nicht ueberschrieben.
-- Aendern mit: edit farmen_config
-- name: am besten hoechstens 9 Zeichen, jeder Name nur einmal
-- invertiert = true, wenn die Farm bei Redstone-Signal AUS geht
local FARMEN = {
  { name = "Farm 1", geraet = "redstone_relay_7", seite = "right" },
  { name = "Farm 2", geraet = "redstone_relay_7", seite = "left" },
  { name = "Farm 3", geraet = "redstone_relay_10", seite = "top" },
  { name = "Farm 4", geraet = "redstone_relay_8", seite = "right" },
  { name = "Farm 5", geraet = "redstone_relay_8", seite = "left" },
  { name = "Farm 6", geraet = "redstone_relay_10", seite = "bottom" },
  { name = "Farm 7", geraet = "redstone_relay_9", seite = "right" },
  { name = "Farm 8", geraet = "redstone_relay_9", seite = "left" },
  { name = "Farm 9", geraet = "redstone_relay_11", seite = "bottom" },
}
local DETECTOR_ID = nil  -- optional: nur diesem Computer vertrauen, z.B. 3
-- =========================

local CONFIG = "farmen_config"
if fs.exists(CONFIG) then
  local f = fs.open(CONFIG, "r")
  FARMEN = textutils.unserialize(f.readAll())
  f.close()
  if type(FARMEN) ~= "table" then error("Tippfehler in der Datei " .. CONFIG, 0) end
else
  local f = fs.open(CONFIG, "w")
  f.write(textutils.serialize(FARMEN))
  f.close()
end

local PROTOKOLL = "farmnetz"
local DATEI = "farmen_status"
local TIMEOUT = 3      -- Sekunden ohne Meldung, bis der Detector als weg gilt
local STARTZEIT = 10   -- so lange nach dem Start auf den Detector warten

peripheral.find("modem", rednet.open)

local startzeit = os.clock()
local seite = "start"
local status, geraetOk = {}, {}
local detector = { aktiv = false, online = {}, letzte = nil }
local meldung, meldungBis = "", 0

-- ---------- Farmen ----------
local function laden()
  if not fs.exists(DATEI) then return end
  local f = fs.open(DATEI, "r")
  local daten = textutils.unserialize(f.readAll())
  f.close()
  if type(daten) == "table" then status = daten end
end

local function anwenden()
  for i, farm in ipairs(FARMEN) do
    local signal = status[farm.name] == true
    if farm.invertiert then signal = not signal end
    if farm.geraet == "computer" then
      redstone.setOutput(farm.seite, signal)
      geraetOk[i] = true
    else
      geraetOk[i] = peripheral.isPresent(farm.geraet)
        and (pcall(peripheral.call, farm.geraet, "setOutput", farm.seite, signal))
    end
  end
end

local function uebernehmen()
  local f = fs.open(DATEI, "w")
  f.write(textutils.serialize(status))
  f.close()
  anwenden()
end

local function anzahlAn()
  local n = 0
  for _, farm in ipairs(FARMEN) do
    if status[farm.name] then n = n + 1 end
  end
  return n
end

-- ---------- Sperre durch den Detector ----------
local function verbunden()
  return detector.letzte ~= nil and os.clock() - detector.letzte < TIMEOUT
end

-- nil = Farmen duerfen an, sonst der Grund fuer die Sperre
local function sperrgrund()
  if not verbunden() then return "Detector fehlt" end
  if not detector.aktiv then return "Detector ist aus" end
  if #detector.online == 0 then return "Spieler offline" end
  return nil
end

local function melden(text)
  meldung, meldungBis = text, os.clock() + 4
end

local function sperrePruefen()
  local grund = sperrgrund()
  if not grund or anzahlAn() == 0 then return end
  -- Nach dem Start kurz warten, bis sich der Detector gemeldet hat
  if detector.letzte == nil and os.clock() - startzeit < STARTZEIT then return end
  status = {}
  uebernehmen()
  melden("Alle aus: " .. grund)
end

local function farmSchalten(i)
  local farm = FARMEN[i]
  if not status[farm.name] then
    local grund = sperrgrund()
    if grund then return melden("Gesperrt: " .. grund) end
  end
  status[farm.name] = not status[farm.name]
  uebernehmen()
end

local function alleSchalten(an)
  if an then
    local grund = sperrgrund()
    if grund then return melden("Gesperrt: " .. grund) end
  end
  for _, farm in ipairs(FARMEN) do status[farm.name] = an end
  uebernehmen()
end

local function detectorSchalten()
  if not verbunden() then return melden("Detector fehlt") end
  rednet.broadcast({ typ = "schalten", aktiv = not detector.aktiv }, PROTOKOLL)
end

-- ---------- Oberflaeche ----------
local knoepfe = {}  -- pro Bildschirm eine Liste

local function mitte(win, x, y, breite, text)
  text = text:sub(1, breite)
  win.setCursorPos(x + math.floor((breite - #text) / 2), y)
  win.write(text)
end

local function flaeche(win, x, y, b, h, farbe)
  win.setBackgroundColor(farbe)
  for zeile = y, y + h - 1 do
    win.setCursorPos(x, zeile)
    win.write((" "):rep(b))
  end
end

local function knopf(win, liste, k)
  flaeche(win, k.x, k.y, k.b, k.h, k.farbe)
  win.setTextColor(colors.white)
  local y = k.y + math.floor((k.h - (k.text2 and 2 or 1)) / 2)
  mitte(win, k.x, y, k.b, k.text)
  if k.text2 and k.h > 1 then mitte(win, k.x, y + 1, k.b, k.text2) end
  liste[#liste + 1] = k
end

local function zurueckKnopf(win, liste)
  knopf(win, liste, { x = 1, y = 1, b = 8, h = 1, text = "< Menue", farbe = colors.gray,
    taste = "z", aktion = function() seite = "start" end })
end

local function detectorText()
  if not verbunden() then return "Keine Verbindung" end
  if not detector.aktiv then return "Deaktiviert" end
  if #detector.online == 0 then return "Aktiv - offline" end
  return "Aktiv - online"
end

local seiten = {}

function seiten.start(win, liste, b, h)
  mitte(win, 1, 1, b, "HAUPTSYSTEM")
  local hoehe = math.floor((h - 5) / 2)
  knopf(win, liste, { x = 2, y = 3, b = b - 2, h = hoehe, text = "FARMEN",
    text2 = anzahlAn() .. " von " .. #FARMEN .. " an", farbe = colors.green,
    taste = "1", aktion = function() seite = "farmen" end })
  knopf(win, liste, { x = 2, y = 4 + hoehe, b = b - 2, h = hoehe, text = "PLAYER DETECTOR",
    text2 = detectorText(), farbe = colors.purple,
    taste = "2", aktion = function() seite = "detector" end })
end

function seiten.farmen(win, liste, b, h)
  mitte(win, 9, 1, b - 8, "FARMEN")
  zurueckKnopf(win, liste)
  local gesperrt = sperrgrund() ~= nil
  local reihen = math.ceil(#FARMEN / 3)
  local kb = math.floor((b - 2) / 3)
  local kh = math.max(1, math.floor((h - 4 - reihen) / reihen))
  for i, farm in ipairs(FARMEN) do
    local text, farbe = "AUS", colors.red
    if not geraetOk[i] then text, farbe = "FEHLER", colors.orange
    elseif status[farm.name] then text, farbe = "AN", colors.green
    elseif gesperrt then text, farbe = "GESPERRT", colors.gray end
    knopf(win, liste, {
      x = 1 + ((i - 1) % 3) * (kb + 1), y = 3 + math.floor((i - 1) / 3) * (kh + 1),
      b = kb, h = kh, text = farm.name, text2 = text, farbe = farbe,
      taste = tostring(i), aktion = function() farmSchalten(i) end })
  end
  local halb = math.floor((b - 1) / 2)
  knopf(win, liste, { x = 1, y = h - 1, b = halb, h = 1, text = "ALLE AN",
    farbe = gesperrt and colors.gray or colors.green,
    taste = "a", aktion = function() alleSchalten(true) end })
  knopf(win, liste, { x = halb + 2, y = h - 1, b = b - halb - 1, h = 1, text = "ALLE AUS",
    farbe = colors.red, taste = "n", aktion = function() alleSchalten(false) end })
end

function seiten.detector(win, liste, b, h)
  mitte(win, 9, 1, b - 8, "PLAYER DETECTOR")
  zurueckKnopf(win, liste)
  local function zeile(y, name, wert, gut)
    win.setBackgroundColor(colors.black)
    win.setCursorPos(2, y)
    win.setTextColor(colors.white)
    win.write(name)
    win.setCursorPos(13, y)
    win.setTextColor(gut and colors.lime or colors.red)
    win.write(wert:sub(1, b - 13))
  end
  local da = verbunden()
  local an, jemand = da and detector.aktiv, da and #detector.online > 0
  zeile(4, "Funk:", da and "verbunden" or "getrennt", da)
  zeile(5, "Detector:", an and "aktiv" or "aus", an)
  zeile(6, "Spieler:", jemand and table.concat(detector.online, ", ") or "offline", jemand)
  local frei = sperrgrund() == nil
  zeile(7, "Farmen:", frei and "freigegeben" or "gesperrt", frei)
  zeile(8, "Computer:", da and "ID " .. detector.id or "keiner", da)
  knopf(win, liste, { x = 2, y = 10, b = b - 2, h = 5,
    text = an and "DEAKTIVIEREN" or "AKTIVIEREN",
    text2 = an and "schaltet Farmen aus" or nil,
    farbe = not da and colors.gray or an and colors.red or colors.green,
    taste = "d", aktion = detectorSchalten })
end

local function zeichnenAuf(ziel, name)
  local b, h = ziel.getSize()
  local win = window.create(ziel, 1, 1, b, h, false)
  local liste = {}
  flaeche(win, 1, 1, b, h, colors.black)
  flaeche(win, 1, 1, b, 1, colors.blue)
  win.setTextColor(colors.white)
  seiten[seite](win, liste, b, h)
  if os.clock() < meldungBis then
    win.setBackgroundColor(colors.black)
    win.setTextColor(colors.yellow)
    mitte(win, 1, h, b, meldung)
  end
  knoepfe[name] = liste
  win.setVisible(true)
end

local function zeichnen()
  knoepfe = {}
  zeichnenAuf(term.current(), "terminal")
  local mon = peripheral.find("monitor")
  if mon then
    mon.setTextScale(1)
    zeichnenAuf(mon, peripheral.getName(mon))
  end
end

local function klick(name, x, y)
  for _, k in ipairs(knoepfe[name] or {}) do
    if x >= k.x and x < k.x + k.b and y >= k.y and y < k.y + k.h then
      return k.aktion()
    end
  end
end

local function taste(zeichen)
  for _, k in ipairs(knoepfe.terminal or {}) do
    if k.taste == zeichen then return k.aktion() end
  end
end

-- Meldet dem Info-Computer, welche Farmen laufen
local function infoSenden()
  local an = {}
  for _, farm in ipairs(FARMEN) do
    if status[farm.name] then an[#an + 1] = farm.name end
  end
  rednet.broadcast({ typ = "farmen", an = an, gesamt = #FARMEN }, PROTOKOLL)
end

-- ---------- Hauptschleife ----------
laden()
anwenden()
zeichnen()
local timer = os.startTimer(1)
local runden = 0

while true do
  local event, a, x, y = os.pullEvent()
  if event == "timer" and a == timer then
    timer = os.startTimer(1)
    runden = runden + 1
    sperrePruefen()
    if runden % 5 == 0 then anwenden() end
    infoSenden()
    zeichnen()
  elseif event == "rednet_message" then
    -- a = Absender, x = Nachricht, y = Protokoll
    if y == PROTOKOLL and type(x) == "table" and x.typ == "status"
       and type(x.online) == "table" and (not DETECTOR_ID or a == DETECTOR_ID) then
      detector = { aktiv = x.aktiv == true, online = x.online, letzte = os.clock(), id = a }
      sperrePruefen()
      zeichnen()
    end
  elseif event == "monitor_touch" then
    klick(a, x, y)
    zeichnen()
  elseif event == "mouse_click" then
    klick("terminal", x, y)
    zeichnen()
  elseif event == "char" then
    taste(a)
    zeichnen()
  end
end

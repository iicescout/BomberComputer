-- PLAYER-DETECTOR-COMPUTER (als startup.lua speichern)
-- ===== HIER ANPASSEN =====
local SEITE   = "back"          -- Redstone an, solange ein Spieler online ist
-- =========================

-- Die Spielernamen stehen nur auf diesem Computer, nicht im Script.
-- Neu eingeben: delete detector_spieler und reboot
local NAMEN_DATEI = "detector_spieler"
if not fs.exists(NAMEN_DATEI) and bomber and bomber.spieler then
  -- Der Name steckt schon in der Netzwerk-Adresse
  local f = fs.open(NAMEN_DATEI, "w")
  f.write(bomber.spieler)
  f.close()
elseif not fs.exists(NAMEN_DATEI) then
  print("Welche Spieler sollen erkannt werden?")
  print("Genau wie in Minecraft, mehrere mit Komma:")
  local eingabe
  repeat eingabe = read() until eingabe:find("[%w_]")
  local f = fs.open(NAMEN_DATEI, "w")
  f.write(eingabe)
  f.close()
end

local SPIELER = {}
do
  local f = fs.open(NAMEN_DATEI, "r")
  for name in f.readAll():gmatch("[%w_]+") do SPIELER[#SPIELER + 1] = name end
  f.close()
end

local PROTOKOLL = "farmnetz"
local DATEI = "detector_status"

local detector = peripheral.find("playerDetector")
              or peripheral.find("player_detector")
if not detector then error("Kein Player Detector gefunden!", 0) end

peripheral.find("modem", rednet.open)
if not rednet.isOpen() then error("Kein Modem gefunden!", 0) end

local aktiv = true
if fs.exists(DATEI) then
  local f = fs.open(DATEI, "r")
  aktiv = f.readAll() ~= "aus"
  f.close()
end

local online = {}

-- Schutz durch die Netzwerk-Adresse. "bomber" kommt vom Updater, ohne Adresse gilt alles als echt
local function signiert(n) return bomber and bomber.unterschreiben(n) or n end
local function echt(n) return not bomber or (bomber.pruefen(n)) end

local letzteAntwort = os.clock()
local function pruefen()
  local ok, liste = pcall(detector.getOnlinePlayers)
  if not ok or type(liste) ~= "table" then
    -- Ohne Antwort gilt nach 3 Sekunden niemand als online, damit die Farmen ausgehen
    if os.clock() - letzteAntwort > 3 then online = {} end
    return
  end
  letzteAntwort = os.clock()
  local gefunden = {}
  for _, name in pairs(liste) do
    for _, gesucht in ipairs(SPIELER) do
      if name == gesucht then gefunden[#gefunden + 1] = name end
    end
  end
  online = gefunden
end

local function senden()
  redstone.setOutput(SEITE, aktiv and #online > 0)
  rednet.broadcast(signiert({ typ = "status", aktiv = aktiv, online = online }), PROTOKOLL)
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

local function anzeigen()
  kopf("PLAYER DETECTOR")
  print("Computer-ID: " .. os.getComputerID())
  print("Status:      " .. (aktiv and "AKTIV" or "DEAKTIVIERT"))
  print("Online:      " .. (#online > 0 and table.concat(online, ", ") or "niemand"))
end

local function runde()
  pruefen()
  senden()
  anzeigen()
end

runde()
local timer = os.startTimer(1)

while true do
  local event, a, nachricht, protokoll = os.pullEvent()
  if event == "timer" and a == timer then
    timer = os.startTimer(1)
    runde()
  elseif event == "rednet_message" and protokoll == PROTOKOLL
     and type(nachricht) == "table" and nachricht.typ == "schalten" and echt(nachricht) then
    aktiv = nachricht.aktiv == true
    local f = fs.open(DATEI, "w")
    f.write(aktiv and "an" or "aus")
    f.close()
    senden()
    anzeigen()
  end
end

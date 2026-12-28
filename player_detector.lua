-- PLAYER-DETECTOR-COMPUTER (als startup.lua speichern)
-- ===== HIER ANPASSEN =====
local SEITE   = "back"          -- Redstone an, solange ein Spieler online ist
-- =========================

-- Die Spielernamen stehen nur auf diesem Computer, nicht im Script.
-- Neu eingeben: delete detector_spieler und reboot
local NAMEN_DATEI = "detector_spieler"
if not fs.exists(NAMEN_DATEI) then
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

local function pruefen()
  local ok, liste = pcall(detector.getOnlinePlayers)
  if not ok or type(liste) ~= "table" then return end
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
  rednet.broadcast({ typ = "status", aktiv = aktiv, online = online }, PROTOKOLL)
end

local function anzeigen()
  term.clear()
  term.setCursorPos(1, 1)
  print("=== Player Detector ===")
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
     and type(nachricht) == "table" and nachricht.typ == "schalten" then
    aktiv = nachricht.aktiv == true
    local f = fs.open(DATEI, "w")
    f.write(aktiv and "an" or "aus")
    f.close()
    senden()
    anzeigen()
  end
end

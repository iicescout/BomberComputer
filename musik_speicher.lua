-- MUSIK-SPEICHER (als startup.lua speichern)
-- Schickt seine .dfpwm-Dateien stueckweise an den Musik-Computer
-- Namen geben: label set Speicher-MeinLied
local PROTOKOLL = "musiknetz"
local FEHLER_DATEI = "letzter_fehler"

local function melden()
  local dateien = {}
  term.clear()
  term.setCursorPos(1, 1)
  print("=== Musik-Speicher ===")
  print(os.getComputerLabel() or "Kein Name (label set ...)")
  for _, name in ipairs(fs.find("*.dfpwm")) do
    dateien[name] = fs.getSize(name)
    print(" " .. name .. "  " .. math.floor(dateien[name] / 1024) .. " KB")
  end
  local frei = fs.getFreeSpace("/")
  print("Frei: " .. math.floor(frei / 1024) .. " KB")
  if fs.exists(FEHLER_DATEI) then
    local f = fs.open(FEHLER_DATEI, "r")
    print("Letzter Fehler: " .. f.readAll())
    f.close()
  end
  rednet.broadcast({ typ = "dateien", dateien = dateien, name = os.getComputerLabel(), frei = frei },
    PROTOKOLL)
end

local function schicken(id, n)
  if type(n.datei) ~= "string" or type(n.von) ~= "number" or n.datei:find("/")
     or not n.datei:find("%.dfpwm$") or not fs.exists(n.datei) then return end
  local f = fs.open(n.datei, "rb")
  f.seek("set", n.von)
  local daten = f.read(8 * 1024)
  f.close()
  rednet.send(id, { typ = "stueck", nr = n.nr, daten = daten }, PROTOKOLL)
end

local function arbeiten()
  peripheral.find("modem", rednet.open)
  if not rednet.isOpen() then error("Kein Modem gefunden!", 0) end
  melden()
  local timer = os.startTimer(3)
  while true do
    local event, a, n, protokoll = os.pullEvent()
    if event == "timer" and a == timer then
      melden()
      timer = os.startTimer(3)
    elseif event == "rednet_message" and protokoll == PROTOKOLL and type(n) == "table" then
      if n.typ == "lesen" then schicken(a, n)
      -- Kurz nach dem eigenen Start nicht noch einmal neu starten
      elseif n.typ == "neustart" and os.clock() > 10 then os.reboot() end
    end
  end
end

local ok, fehler = pcall(arbeiten)
if not ok and fehler ~= "Terminated" then  -- Strg+T beendet wie gewohnt
  print("FEHLER: " .. tostring(fehler))
  print("Neustart in 10 Sekunden...")
  pcall(function()
    local f = fs.open(FEHLER_DATEI, "w")
    f.write(tostring(fehler):sub(1, 200))
    f.close()
  end)
  sleep(10)
  os.reboot()
end

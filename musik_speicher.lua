-- MUSIK-SPEICHER (als startup.lua speichern)
-- Schickt seine .dfpwm-Dateien stueckweise an den Musik-Computer
local PROTOKOLL = "musiknetz"

peripheral.find("modem", rednet.open)
if not rednet.isOpen() then error("Kein Modem gefunden!", 0) end

local function melden()
  local dateien = {}
  term.clear()
  term.setCursorPos(1, 1)
  print("=== Musik-Speicher ===")
  for _, name in ipairs(fs.find("*.dfpwm")) do
    dateien[name] = fs.getSize(name)
    print(" " .. name .. "  " .. math.floor(dateien[name] / 1024) .. " KB")
  end
  print("Frei: " .. math.floor(fs.getFreeSpace("/") / 1024) .. " KB")
  rednet.broadcast({ typ = "dateien", dateien = dateien }, PROTOKOLL)
end

melden()
local timer = os.startTimer(3)

while true do
  local event, a, n, protokoll = os.pullEvent()
  if event == "timer" and a == timer then
    melden()
    timer = os.startTimer(3)
  elseif event == "rednet_message" and protokoll == PROTOKOLL and type(n) == "table"
     and n.typ == "lesen" and type(n.datei) == "string" and type(n.von) == "number"
     and not n.datei:find("/") and n.datei:find("%.dfpwm$") and fs.exists(n.datei) then
    local f = fs.open(n.datei, "rb")
    f.seek("set", n.von)
    local daten = f.read(8 * 1024)
    f.close()
    rednet.send(a, { typ = "stueck", nr = n.nr, daten = daten }, PROTOKOLL)
  end
end

-- MUSIK-SPEICHER (als startup.lua speichern)
-- Schickt seine .dfpwm-Dateien stueckweise an den Musik-Computer
-- Namen geben: label set Speicher-MeinLied
local PROTOKOLL = "musiknetz"
local FEHLER_DATEI = "letzter_fehler"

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

local function melden()
  local dateien = {}
  kopf("MUSIK-SPEICHER")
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

-- Schutz durch das gemeinsame Passwort. "bomber" kommt vom Updater, ohne Passwort gilt alles als echt
local function echt(n) return not bomber or (bomber.pruefen(n)) end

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
      elseif n.typ == "neustart" and os.clock() > 10 and echt(n) then os.reboot() end
    end
  end
end

local ok, fehler = pcall(arbeiten)
if not ok and fehler ~= "Terminated" then  -- Strg+T beendet wie gewohnt
  pcall(function()
    local f = fs.open(FEHLER_DATEI, "w")
    f.write(tostring(fehler):sub(1, 200))
    f.close()
  end)
  error(fehler, 0)  -- der Updater startet das Script gleich wieder
end

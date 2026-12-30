-- RAUMSCHILD MIT FUNK (als startup.lua speichern)
-- ===== HIER ANPASSEN =====
local TEXT        = "Energy Speicher"
local MODUS       = "rgb"     -- "rgb" = Regenbogen, "fest" = feste Farbe
local SCHRIFT     = "yellow"  -- Schriftfarbe bei "fest"
local HINTERGRUND = "black"
local TEMPO       = 5         -- Sekunden pro Regenbogen-Durchlauf bei "rgb"
-- Farben: white, orange, yellow, lime, green, lightBlue, cyan, blue,
--         purple, red, gray, black. SCHRIFT geht auch als "#ff8800"
-- =========================

local PROTOKOLL = "schildnetz"
local DATEI = "schild_text"

-- Aenderst du oben etwas, gilt das. Sonst gilt, was die Zentrale zuletzt gesendet hat
local VORLAGE = table.concat({ TEXT, MODUS, SCHRIFT }, "|")
local schild = { text = TEXT, farbe = MODUS == "rgb" and "rgb" or SCHRIFT }
if fs.exists(DATEI) then
  local f = fs.open(DATEI, "r")
  local daten = textutils.unserialize(f.readAll())
  f.close()
  if type(daten) == "table" and daten.vorlage == VORLAGE then schild = daten end
end

peripheral.find("modem", rednet.open)

-- Verteilt die Woerter auf Zeilen, nil wenn ein Wort zu lang ist
local function umbrechen(text, breite)
  local zeilen, zeile = {}, ""
  for wort in text:gmatch("%S+") do
    if #wort > breite then return nil end
    if zeile == "" then zeile = wort
    elseif #zeile + 1 + #wort <= breite then zeile = zeile .. " " .. wort
    else
      zeilen[#zeilen + 1] = zeile
      zeile = wort
    end
  end
  zeilen[#zeilen + 1] = zeile
  return zeilen
end

-- Eigene Farben und Regenbogen laufen ueber den Farbplatz "magenta"
local function regenbogen(mon)
  local h = (os.clock() / TEMPO % 1) * 6
  local x = 1 - math.abs(h % 2 - 1)
  local stufen = { { 1, x, 0 }, { x, 1, 0 }, { 0, 1, x }, { 0, x, 1 }, { x, 0, 1 }, { 1, 0, x } }
  local f = stufen[math.floor(h) + 1]
  mon.setPaletteColor(colors.magenta, f[1], f[2], f[3])
end

local function schriftfarbe(mon)
  local hex = schild.farbe:match("^#(%x%x%x%x%x%x)$")
  if hex then
    mon.setPaletteColor(colors.magenta, tonumber(hex, 16))
    return colors.magenta
  elseif schild.farbe == "rgb" then
    regenbogen(mon)
    return colors.magenta
  end
  return colors[schild.farbe] or colors.white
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

-- Alle Monitore: direkt am Computer und ueber Kabel mit Modems
local monitore = {}

local function beschreiben(mon)
  designSetzen(mon)
  -- Groesste Schrift suchen, bei der alles draufpasst, jeder Monitor fuer sich
  local zeilen, b, h
  for stufe = 10, 1, -1 do
    mon.setTextScale(stufe / 2)
    b, h = mon.getSize()
    zeilen = umbrechen(schild.text, b)
    if zeilen and #zeilen <= h then break end
    zeilen = nil
  end
  zeilen = zeilen or { schild.text:sub(1, b) }

  mon.setBackgroundColor(colors[HINTERGRUND] or colors.black)
  mon.setTextColor(schriftfarbe(mon))
  mon.clear()
  local oben = math.floor((h - #zeilen) / 2)
  for i, zeile in ipairs(zeilen) do
    mon.setCursorPos(math.floor((b - #zeile) / 2) + 1, oben + i)
    mon.write(zeile)
  end
end

local function zeichnen()
  monitore = { peripheral.find("monitor") }
  kopf("RAUMSCHILD")
  print("Text: " .. schild.text)
  print("ID:   " .. os.getComputerID())
  print("Funk: " .. (rednet.isOpen() and "an" or "kein Modem"))

  if #monitore == 0 then
    print("Kein Monitor gefunden!")
    return
  end
  print("Monitore: " .. #monitore)
  -- pcall: ein gerade abgebauter Monitor darf die anderen nicht stoeren
  for _, mon in ipairs(monitore) do pcall(beschreiben, mon) end
end

-- Schutz durch die Netzwerk-Adresse. "bomber" kommt vom Updater, ohne Adresse gilt alles als echt
local function echt(n) return not bomber or (bomber.pruefen(n)) end

local function melden()
  if rednet.isOpen() then
    rednet.broadcast({ typ = "schild", text = schild.text, farbe = schild.farbe }, PROTOKOLL)
  end
end

zeichnen()
melden()
local timer = os.startTimer(3)
local farbTimer = schild.farbe == "rgb" and os.startTimer(0.1) or nil  -- nur der Regenbogen braucht ihn

while true do
  local event, a, nachricht, protokoll = os.pullEvent()
  if event == "timer" and a == timer then
    melden()
    timer = os.startTimer(3)
  elseif event == "timer" and farbTimer and a == farbTimer then
    if schild.farbe == "rgb" then
      for _, mon in ipairs(monitore) do pcall(regenbogen, mon) end
    end
    farbTimer = schild.farbe == "rgb" and os.startTimer(0.1) or nil
  elseif event == "peripheral" or event == "peripheral_detach" then
    peripheral.find("modem", rednet.open)
    zeichnen()
  elseif event == "rednet_message" and protokoll == PROTOKOLL
     and type(nachricht) == "table" and nachricht.typ == "aendern"
     and type(nachricht.text) == "string" and nachricht.text:find("%S") and echt(nachricht) then
    schild = { text = nachricht.text, farbe = nachricht.farbe or schild.farbe,
               vorlage = VORLAGE }
    local f = fs.open(DATEI, "w")
    f.write(textutils.serialize(schild))
    f.close()
    zeichnen()
    melden()
    if schild.farbe == "rgb" and not farbTimer then farbTimer = os.startTimer(0.1) end
  end
end

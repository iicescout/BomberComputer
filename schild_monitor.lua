-- RAUMSCHILD MIT FUNK (als startup.lua speichern)
-- ===== HIER ANPASSEN =====
local TEXT        = "Energy Speicher"  -- mehrere Texte im Wechsel: "Energy Speicher | Etage 1"
local MODUS       = "rgb"     -- "rgb" = Regenbogen, "fest" = feste Farbe
local SCHRIFT     = "yellow"  -- Schriftfarbe bei "fest"
local HINTERGRUND = "black"
local TEMPO       = 5         -- Sekunden pro Regenbogen-Durchlauf bei "rgb"
local ANZEIGE     = 4         -- Sekunden, die jeder Text stehen bleibt (bei mehreren Texten)
local BLENDE      = 1         -- Sekunden zum Einblenden und zum Ausblenden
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

-- ---------- Texte im Wechsel ----------
local texte, nr, seit = {}, 1, 0  -- alle Texte, welcher gerade dran ist und seit wann

local function texteLesen()
  texte, nr, seit = {}, 1, os.clock()
  for text in schild.text:gmatch("[^|]+") do
    if text:find("%S") then texte[#texte + 1] = text end
  end
  if #texte == 0 then texte[1] = schild.text end
end

-- 0 = unsichtbar, 1 = volle Farbe
local function helligkeit()
  if #texte == 1 then return 1 end
  local t = os.clock() - seit
  return math.max(0, math.min(1, t / BLENDE, (ANZEIGE + 2 * BLENDE - t) / BLENDE))
end

local function zerlegen(wert)
  return { math.floor(wert / 65536) / 255, math.floor(wert / 256) % 256 / 255, wert % 256 / 255 }
end
local function farbwert(farbe)
  if DESIGN[farbe] then return zerlegen(DESIGN[farbe]) end
  return { term.nativePaletteColor(farbe) }
end

local function regenbogen()
  local h = (os.clock() / TEMPO % 1) * 6
  local x = 1 - math.abs(h % 2 - 1)
  local stufen = { { 1, x, 0 }, { x, 1, 0 }, { 0, 1, x }, { 0, x, 1 }, { x, 0, 1 }, { 1, 0, x } }
  return stufen[math.floor(h) + 1]
end

-- Die Schrift nutzt den Farbplatz "magenta". Zum Blenden wandert er zur Hintergrundfarbe
local function schriftfarbe()
  local hex = schild.farbe:match("^#(%x%x%x%x%x%x)$")
  local ziel = schild.farbe == "rgb" and regenbogen() or hex and zerlegen(tonumber(hex, 16))
    or farbwert(colors[schild.farbe] or colors.white)
  local grund, hell = farbwert(colors[HINTERGRUND] or colors.black), helligkeit()
  local f = {}
  for i = 1, 3 do f[i] = grund[i] + (ziel[i] - grund[i]) * hell end
  return f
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

-- Wie genau sitzt der Text in der Mitte? 3 = ganz genau, 2 = nur kuerzere Zeilen sind einen
-- halben Buchstaben versetzt, 1 = der ganze Text ist versetzt
local function genauigkeit(zeilen, b, h)
  local laengste, alle = 0, true
  for _, zeile in ipairs(zeilen) do
    laengste = math.max(laengste, #zeile)
    if (b - #zeile) % 2 == 1 then alle = false end
  end
  -- Eine gerade Zeilenzahl passt immer: noetigenfalls bleibt in der Mitte eine Zeile frei
  local hoch = (h - #zeilen) % 2 == 0 or #zeilen % 2 == 0
  if not hoch or (b - laengste) % 2 == 1 then return 1 end
  return alle and 3 or 2
end

-- Sucht die groesste Schrift, die genau in der Mitte sitzt. Mehr als die Haelfte
-- der moeglichen Groesse opfert sie dafuer nicht
local function schriftSuchen(mon, text)
  local groesste, beste
  for stufe = 10, 1, -1 do
    if groesste and stufe * 2 < groesste then break end
    mon.setTextScale(stufe / 2)
    local b, h = mon.getSize()
    local zeilen = umbrechen(text, b)
    if zeilen and #zeilen <= h then
      groesste = groesste or stufe
      local guete = genauigkeit(zeilen, b, h)
      if not beste or guete > beste.guete then
        beste = { stufe = stufe, zeilen = zeilen, guete = guete }
      end
      if guete == 3 then break end
    end
  end
  mon.setTextScale((beste and beste.stufe or 1) / 2)
  local b, h = mon.getSize()
  return beste and beste.zeilen or { text:match("^%s*(.*)"):sub(1, b) }, b, h
end

local function beschreiben(mon)
  designSetzen(mon)
  mon.setPaletteColor(colors.magenta, table.unpack(schriftfarbe()))
  local zeilen, b, h = schriftSuchen(mon, texte[nr])

  mon.setBackgroundColor(colors[HINTERGRUND] or colors.black)
  mon.setTextColor(colors.magenta)
  mon.clear()
  local oben = math.floor((h - #zeilen) / 2)
  local luecke = #zeilen % 2 == 0 and (h - #zeilen) % 2 == 1
  for i, zeile in ipairs(zeilen) do
    local y = oben + i
    if luecke and i > #zeilen / 2 then y = y + 1 end
    mon.setCursorPos(math.floor((b - #zeile) / 2) + 1, y)
    mon.write(zeile)
  end
end

local function alleBeschreiben()
  -- pcall: ein gerade abgebauter Monitor darf die anderen nicht stoeren
  for _, mon in ipairs(monitore) do pcall(beschreiben, mon) end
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
  if #texte > 1 then print("Texte im Wechsel: " .. #texte) end
  alleBeschreiben()
end

-- Schutz durch die Netzwerk-Adresse. "bomber" kommt vom Updater, ohne Adresse gilt alles als echt
local function echt(n) return not bomber or (bomber.pruefen(n)) end

local function melden()
  if rednet.isOpen() then
    rednet.broadcast({ typ = "schild", text = schild.text, farbe = schild.farbe }, PROTOKOLL)
  end
end

-- Wann sich das naechste Mal etwas bewegt. nil = ein Text in fester Farbe steht einfach still
local function naechsterTakt()
  if #texte > 1 then
    if helligkeit() < 1 then return os.startTimer(0.05) end
    if schild.farbe ~= "rgb" then
      return os.startTimer(math.max(0.05, seit + BLENDE + ANZEIGE - os.clock()))
    end
  end
  return schild.farbe == "rgb" and os.startTimer(0.1) or nil
end

local function bewegen()
  if #texte > 1 and os.clock() - seit >= ANZEIGE + 2 * BLENDE then
    nr, seit = nr % #texte + 1, os.clock()
    return alleBeschreiben()
  end
  local f = schriftfarbe()
  for _, mon in ipairs(monitore) do pcall(mon.setPaletteColor, colors.magenta, f[1], f[2], f[3]) end
end

texteLesen()
zeichnen()
melden()
local timer = os.startTimer(3)
local takt = naechsterTakt()

while true do
  local event, a, nachricht, protokoll = os.pullEvent()
  if event == "timer" and a == timer then
    melden()
    timer = os.startTimer(3)
  elseif event == "timer" and takt and a == takt then
    bewegen()
    takt = naechsterTakt()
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
    texteLesen()
    zeichnen()
    melden()
    takt = naechsterTakt()
  end
end

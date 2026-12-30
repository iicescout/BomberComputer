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

-- Verteilt die Woerter auf Zeilen, nil wenn ein Wort zu lang ist. laenge misst einen Text
local function umbrechen(text, breite, laenge)
  local zeilen, zeile = {}, ""
  for wort in text:gmatch("%S+") do
    if laenge(wort) > breite then return nil end
    if zeile == "" then zeile = wort
    elseif laenge(zeile .. " " .. wort) <= breite then zeile = zeile .. " " .. wort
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
    local zeilen = umbrechen(text, b, string.len)
    if zeilen and #zeilen <= h then
      groesste = groesste or stufe
      local guete = genauigkeit(zeilen, b, h)
      if not beste or guete > beste.guete then
        beste = { stufe = stufe, zeilen = zeilen, guete = guete }
      end
      if guete == 3 then break end
    end
  end
  local skala = (beste and beste.stufe or 1) / 2
  mon.setTextScale(skala)
  local b, h = mon.getSize()
  return beste and beste.zeilen or { text:match("^%s*(.*)"):sub(1, b) }, b, h, skala
end

-- ---------- Schrift aus Bildpunkten ----------
-- Normale Buchstaben gehen nur in feste Felder und sitzen deshalb oft einen halben daneben.
-- Darum wird der Text aus kleinen Punkten gezeichnet: jedes Feld hat davon 2 x 3.
-- Je Zeichen 5 Spalten von links nach rechts, das unterste Bit ist oben
local PUNKTE_MAX = 4  -- hoechstens so viele Bildpunkte pro Schriftpunkt, 0 = normale Buchstaben
local GLYPHEN, nummer = {}, 32
local function glyphe(code, hex)
  local spalten = {}
  for paar in hex:gmatch("%x%x") do spalten[#spalten + 1] = tonumber(paar, 16) end
  if code ~= 32 then
    while spalten[#spalten] == 0 do table.remove(spalten) end
    while spalten[1] == 0 do table.remove(spalten, 1) end
  else
    spalten = { 0, 0, 0 }
  end
  GLYPHEN[code] = spalten
end
for hex in ([[
  0000000000 00005F0000 0007000700 147F147F14 242A7F2A12 2313086462 3649562050 0008070300
  001C224100 0041221C00 2A1C7F1C2A 08083E0808 0080703000 0808080808 0000606000 2010080402
  3E5149453E 00427F4000 7249494946 2141494D33 1814127F10 2745454539 3C4A494931 4121110907
  3649494936 464949291E 0000140000 0040340000 0008142241 1414141414 0041221408 0201590906
  3E415D594E 7C1211127C 7F49494936 3E41414122 7F4141413E 7F49494941 7F09090901 3E41415173
  7F0808087F 00417F4100 2040413F01 7F08142241 7F40404040 7F021C027F 7F0408107F 3E4141413E
  7F09090906 3E4151215E 7F09192946 2649494932 03017F0103 3F4040403F 1F2040201F 3F4038403F
  6314081463 0304780403 6159494D43 007F414141 0204081020 004141417F 0402010204 4040404040
  0003070800 2054547840 7F28444438 3844444428 384444287F 3854545418 00087E0902 18A4A49C78
  7F08040478 00447D4000 2040403D00 7F10284400 00417F4000 7C04780478 7C08040478 3844444438
  FC18242418 18242418FC 7C08040408 4854545424 04043F4424 3C4040207C 1C2040201C 3C4030403C
  4428102844 4C9090907C 4464544C44 0008364100 0000770000 0041360800 0201020402
]]):gmatch("%x+") do
  glyphe(nummer, hex)
  nummer = nummer + 1
end
for code, hex in pairs({ [228] = "2055545578", [246] = "3845444538", [252] = "3C4140217C",
  [196] = "7815141578", [214] = "3D4242423D", [220] = "3D4040403D", [223] = "7E01494E30" }) do
  glyphe(code, hex)
end

-- Alle Spalten einer Zeile, zwischen den Buchstaben bleibt eine frei
local function spaltenVon(text)
  local spalten = {}
  for i = 1, #text do
    if i > 1 then spalten[#spalten + 1] = 0 end
    for _, wert in ipairs(GLYPHEN[text:byte(i)]) do spalten[#spalten + 1] = wert end
  end
  return spalten
end
local function punktLaenge(text) return #spaltenVon(text) end

-- true, wenn der Text gezeichnet ist. normalB = Breite des Monitors bei normalen Buchstaben
local function punkteZeichnen(mon, text, normalB)
  for i = 1, #text do if not GLYPHEN[text:byte(i)] then return false end end
  mon.setTextScale(0.5)
  local b, h = mon.getSize()
  local breit, hoch = b * 2, h * 3
  local zeilen, k
  for versuch = PUNKTE_MAX, 1, -1 do
    zeilen = umbrechen(text, math.floor((breit - 2) / versuch), punktLaenge)
    if zeilen and (#zeilen * 10 - 2) * versuch <= hoch - 2 then k = versuch break end
  end
  -- Auf winzigen Monitoren sind normale Buchstaben groesser und besser lesbar
  local normal = breit / (normalB * 6)
  if not k or k < normal / 2 then return false end

  -- Oberster und unterster Punkt des ganzen Texts, damit die Mitte wirklich stimmt
  local bild, oben, unten = {}, math.huge, 0
  for i, zeile in ipairs(zeilen) do
    local spalten = spaltenVon(zeile)
    local links = math.floor((breit - #spalten * k) / 2)
    for s, wert in ipairs(spalten) do
      for bit = 0, 7 do
        if math.floor(wert / 2 ^ bit) % 2 == 1 then
          local y = ((i - 1) * 10 + bit) * k
          oben, unten = math.min(oben, y), math.max(unten, y + k)
          for dy = 0, k - 1 do
            local reihe = bild[y + dy] or {}
            bild[y + dy] = reihe
            for dx = 0, k - 1 do reihe[links + (s - 1) * k + dx] = true end
          end
        end
      end
    end
  end

  local grund, schrift = colors.toBlit(colors[HINTERGRUND] or colors.black), colors.toBlit(colors.magenta)
  local versatz = oben - math.floor((hoch - (unten - oben)) / 2)
  local leer = {}
  mon.setBackgroundColor(colors[HINTERGRUND] or colors.black)
  mon.clear()
  for zy = 0, h - 1 do
    local r1 = bild[zy * 3 + versatz] or leer
    local r2 = bild[zy * 3 + 1 + versatz] or leer
    local r3 = bild[zy * 3 + 2 + versatz] or leer
    if r1 ~= leer or r2 ~= leer or r3 ~= leer then
      local zeichen, vorn, hinten = {}, {}, {}
      for zx = 0, b - 1 do
        local x = zx * 2
        local wert = (r1[x] and 1 or 0) + (r1[x + 1] and 2 or 0) + (r2[x] and 4 or 0)
          + (r2[x + 1] and 8 or 0) + (r3[x] and 16 or 0)
        -- Der sechste Punkt geht nur mit vertauschten Farben
        local umgekehrt = r3[x + 1]
        zeichen[zx + 1] = string.char(128 + (umgekehrt and 31 - wert or wert))
        vorn[zx + 1] = umgekehrt and grund or schrift
        hinten[zx + 1] = umgekehrt and schrift or grund
      end
      mon.setCursorPos(1, zy + 1)
      mon.blit(table.concat(zeichen), table.concat(vorn), table.concat(hinten))
    end
  end
  return true
end

local function beschreiben(mon)
  designSetzen(mon)
  mon.setPaletteColor(colors.magenta, table.unpack(schriftfarbe()))
  local zeilen, b, h, skala = schriftSuchen(mon, texte[nr])
  if punkteZeichnen(mon, texte[nr], b) then return end
  mon.setTextScale(skala)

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

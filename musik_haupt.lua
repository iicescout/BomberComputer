-- MUSIK-PLAYER MIT VISUALIZER (als startup.lua speichern)
-- Monitor 5 breit x 3 hoch, beliebig viele Speaker
-- ===== HIER ANPASSEN =====
-- dateien: * steht fuer beliebige Zeichen, Teile laufen der Reihe nach
-- teile:   so viele Dateien gehoeren zum Lied, egal auf welchem Computer sie liegen
local LIEDER = {
  { titel = "Demon Slayer Intro", dateien = "musik*.dfpwm", teile = 2 },
  { titel = "Zombie", dateien = "zombie*.dfpwm", teile = 4 },
}
-- Nur fuer den allerersten Start, danach stellst du die Boxen am Monitor ein.
-- Welche Boxen spielen: 1 = nur eine (kein Echo), 2 = zwei, "alle" = alle,
-- oder bestimmte mit Namen: { "speaker_2" }
local BOXEN       = "alle"
local REDSTONE    = "back" -- Redstone-Signal an dieser Seite startet die Musik
local SPULEN      = 10     -- Sekunden pro Druck auf Vor- oder Zurueckspulen
local VERSATZ     = 0      -- Sekunden: hoeher, wenn die Balken der Musik vorauslaufen
-- =========================

local dfpwm = require("cc.audio.dfpwm")
local RATE = 48000  -- Toene pro Sekunde
local PROTOKOLL = "musiknetz"
local STUECK = 8 * 1024

peripheral.find("modem", rednet.open)

local auswahl = 1      -- aktuelles Lied
local startzeit = nil  -- wann die Musik angefangen hat, nil = noch nicht
local beginn = 0       -- Stelle im Lied, ab der gespielt wird (nach dem Spulen)
local pausiert = false
local dauer = 0        -- Laenge des Liedes in Sekunden
local stuecke = {}     -- dekodierte Musik fuer den Visualizer

-- ---------- Lautstaerke ----------
-- Ueber 1 wird es kaum lauter, aber man hoert es weiter weg
local STUFEN = { 0, 0.05, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1, 1.5, 2, 2.5, 3 }
local LAUT_DATEI = "musik_lautstaerke"
local stufe = 7  -- beim ersten Start 50%
if fs.exists(LAUT_DATEI) then
  local f = fs.open(LAUT_DATEI, "r")
  stufe = math.max(1, math.min(#STUFEN, tonumber(f.readAll()) or stufe))
  f.close()
end

local function lauter(richtung)
  stufe = math.max(1, math.min(#STUFEN, stufe + richtung))
  local f = fs.open(LAUT_DATEI, "w")
  f.write(tostring(stufe))
  f.close()
end

local function jetzt() return os.epoch("utc") / 1000 end

local function position()
  if not startzeit then return beginn end
  return math.max(beginn, math.min(dauer, beginn + jetzt() - startzeit - VERSATZ))
end

-- ---------- Speaker ----------
local function alleSpeaker()
  local liste = { peripheral.find("speaker") }
  -- Nach der Zahl im Namen sortieren, damit speaker_7 vor speaker_10 kommt
  local function zahl(s) return tonumber(peripheral.getName(s):match("%d+$")) or -1 end
  table.sort(liste, function(a, b)
    if zahl(a) ~= zahl(b) then return zahl(a) < zahl(b) end
    return peripheral.getName(a) < peripheral.getName(b)
  end)
  return liste
end
if #alleSpeaker() == 0 then error("Kein Speaker gefunden!", 0) end

-- Am Monitor abgeschaltete Boxen. Liegt in einer eigenen Datei, damit ein
-- Update des Scripts die Auswahl nicht ueberschreibt. nil = noch nie eingestellt
local BOXEN_DATEI = "musik_boxen"
local aus = nil
if fs.exists(BOXEN_DATEI) then
  local f = fs.open(BOXEN_DATEI, "r")
  local daten = textutils.unserialize(f.readAll())
  f.close()
  if type(daten) == "table" then aus = daten end
end

-- Nur die Boxen, die spielen sollen
local function speakerListe()
  local liste = {}
  for i, s in ipairs(alleSpeaker()) do
    local dabei = BOXEN == "alle" or type(BOXEN) == "number" and i <= BOXEN
    if type(BOXEN) == "table" then
      for _, name in ipairs(BOXEN) do dabei = dabei or name == peripheral.getName(s) end
    end
    if aus then dabei = not aus[peripheral.getName(s)] end
    if dabei then liste[#liste + 1] = s end
  end
  return liste
end

local function boxAn(name)
  for _, s in ipairs(speakerListe()) do
    if peripheral.getName(s) == name then return true end
  end
  return false
end

-- Wo welche Box steht: Name -> Platz. Links oben ist 1, dann nach unten,
-- danach rechts von oben nach unten
local PLATZ_DATEI = "musik_plaetze"
local plaetze = {}
if fs.exists(PLATZ_DATEI) then
  local f = fs.open(PLATZ_DATEI, "r")
  local daten = textutils.unserialize(f.readAll())
  f.close()
  if type(daten) == "table" then plaetze = daten end
end

-- Gibt Platz -> Box zurueck und wie viele Boxen auf jeder Seite stehen
local function aufstellung()
  local alle = alleSpeaker()
  local reihen = math.max(1, math.ceil(#alle / 2))
  local platz, rest = {}, {}
  for _, s in ipairs(alle) do
    local p = plaetze[peripheral.getName(s)]
    if p and p <= reihen * 2 and not platz[p] then platz[p] = s else rest[#rest + 1] = s end
  end
  local frei = 1
  for _, s in ipairs(rest) do
    while platz[frei] do frei = frei + 1 end
    platz[frei] = s
  end
  return platz, reihen
end

-- Schaltet die Box auf Platz i um. Die letzte aktive Box bleibt immer an.
local function boxUmschalten(i)
  local box = aufstellung()[i]
  if not box then return false end
  local name = peripheral.getName(box)
  local an = boxAn(name)
  if an and #speakerListe() == 1 then return false end
  if not aus then
    local neu = {}
    for _, s in ipairs(alleSpeaker()) do
      local n = peripheral.getName(s)
      if not boxAn(n) then neu[n] = true end
    end
    aus = neu
  end
  aus[name] = an or nil
  local f = fs.open(BOXEN_DATEI, "w")
  f.write(textutils.serialize(aus))
  f.close()
  return true
end

local function stoppen()
  for _, s in ipairs(alleSpeaker()) do pcall(s.stop) end
end

local bereit = {}  -- Speaker, die sich schon gemeldet haben

-- Wartet, bis alle genannten Speaker bereit sind (hoechstens 3 Sekunden)
local function aufAlleWarten(namen)
  for name in pairs(bereit) do namen[name] = nil end
  local ende = os.startTimer(3)
  while next(namen) do
    local event, wer = os.pullEvent()
    if event == "speaker_audio_empty" or event == "peripheral_detach" then namen[wer] = nil
    elseif event == "timer" and wer == ende then return end
  end
  os.cancelTimer(ende)
end

-- Schickt ein Stueck an alle Speaker im selben Moment, damit sie gleich laufen
local function anAlle(speaker, ton)
  if startzeit then
    local namen = {}
    for _, s in ipairs(speaker) do namen[peripheral.getName(s)] = true end
    aufAlleWarten(namen)
  end
  bereit = {}
  local offen = speaker
  while #offen > 0 do
    local abgelehnt, namen = {}, {}
    for _, s in ipairs(offen) do
      local ok, angenommen = pcall(s.playAudio, ton, STUFEN[stufe])
      if ok and not angenommen then  -- nicht ok = Speaker abgebaut
        abgelehnt[#abgelehnt + 1] = s
        namen[peripheral.getName(s)] = true
      end
    end
    startzeit = startzeit or jetzt()
    offen = abgelehnt
    if #offen > 0 then aufAlleWarten(namen) end
  end
end

-- ---------- Dateien, hier und auf den Speicher-Computern ----------
local fern = {}      -- Dateiname -> { id, groesse }
local fehler = nil   -- Meldung fuer den Monitor

local function speicherMerken(id, n)
  if type(n) ~= "table" or n.typ ~= "dateien" or type(n.dateien) ~= "table" then return end
  for name, eintrag in pairs(fern) do
    if eintrag.id == id then fern[name] = nil end
  end
  for name, groesse in pairs(n.dateien) do fern[name] = { id = id, groesse = groesse } end
end

local function dateien()
  local muster = LIEDER[auswahl].dateien
  local liste, schon = fs.find(muster), {}
  for _, name in ipairs(liste) do schon[name] = true end
  local lua = "^" .. muster:gsub("[%.%-%+]", "%%%0"):gsub("%*", ".*") .. "$"
  for name in pairs(fern) do
    if not schon[name] and name:match(lua) then liste[#liste + 1] = name end
  end
  table.sort(liste)
  return liste
end

local function groesse(datei)
  if fs.exists(datei) then return fs.getSize(datei) end
  return fern[datei] and fern[datei].groesse or 0
end

local function laengeBerechnen()
  local bytes = 0
  for _, datei in ipairs(dateien()) do bytes = bytes + groesse(datei) end
  dauer = bytes * 8 / RATE
end

local function vollstaendig()
  return #dateien() >= (LIEDER[auswahl].teile or 1)
end

local nummer = 0
local function lesen(datei, von)
  if fs.exists(datei) then
    local f = fs.open(datei, "rb")
    f.seek("set", von)
    local daten = f.read(STUECK)
    f.close()
    return daten
  end
  for _ = 1, 4 do
    if not fern[datei] then return nil end
    nummer = nummer + 1
    rednet.send(fern[datei].id, { typ = "lesen", datei = datei, von = von, nr = nummer }, PROTOKOLL)
    local ende = os.clock() + 1
    while os.clock() < ende do
      local _, n = rednet.receive(PROTOKOLL, 0.5)
      if type(n) == "table" and n.typ == "stueck" and n.nr == nummer then return n.daten end
    end
  end
  return nil
end

-- Laedt immer einige Sekunden voraus, damit die Musik nicht stockt
local VORRAT = 6
local vorrat, allesGeladen = {}, false

local function laden()
  local weg = math.floor(beginn * RATE / 8)  -- so viele Bytes ueberspringen
  for _, datei in ipairs(dateien()) do
    local ende = groesse(datei)
    local von = math.min(weg, ende)
    weg = weg - von
    while von < ende and not fehler do
      local daten = lesen(datei, von)
      if daten and #daten > 0 then
        von = von + #daten
        vorrat[#vorrat + 1] = daten
        os.queueEvent("musik_neu")
        while #vorrat >= VORRAT do os.pullEvent("musik_weiter") end
      else
        fehler = "Speicher antwortet nicht: " .. datei
      end
    end
  end
  allesGeladen = true
  os.queueEvent("musik_neu")
  while true do os.pullEvent("musik_ende") end  -- abspielen beendet das Lied
end

-- CC:Tweaked komprimiert jeden Ton beim Abspielen noch einmal. Bekommt der
-- Speaker nur die Werte 127 und -128, kommen dabei genau die Bits der Datei
-- wieder heraus. So geht keine Qualitaet verloren.
local BITS = {}
for byte = 0, 255 do
  local acht, rest = {}, byte
  for i = 1, 8 do
    acht[i] = rest % 2 == 1 and 127 or -128
    rest = math.floor(rest / 2)
  end
  BITS[byte] = acht
end

local function rohTon(daten)
  local ton, n = {}, 0
  for i = 1, #daten do
    local acht = BITS[daten:byte(i)]
    for k = 1, 8 do ton[n + k] = acht[k] end
    n = n + 8
  end
  return ton
end

local function abspielen()
  local speaker = speakerListe()
  -- Ein Decoder fuer alle Teile, damit der Uebergang nicht knackt
  local decoder = dfpwm.make_decoder()
  local anfang = math.floor(beginn * RATE / 8) * 8
  sleep(0.15)  -- nach dem Spulen muessen die Speaker erst verstummen
  while true do
    while #vorrat == 0 and not allesGeladen do
      local event, wer = os.pullEvent()
      if event == "speaker_audio_empty" then bereit[wer] = true end
    end
    local daten = table.remove(vorrat, 1)
    if not daten then break end
    os.queueEvent("musik_weiter")
    local ton = decoder(daten)  -- nur fuer den Visualizer
    stuecke[#stuecke + 1] = { anfang = anfang, ton = ton }
    anfang = anfang + #ton
    anAlle(speaker, rohTon(daten))
  end
  -- Der Rest liegt noch im Speaker, also bis zum Ende warten
  while startzeit and position() < anfang / RATE - 0.05 do sleep(0.2) end
end

-- ---------- Visualizer ----------
-- Misst fuer jeden Balken, wie stark seine Tonhoehe gerade vorkommt
local PUNKTE, SCHRITT = 512, 4
local fenster = {}
for i = 1, PUNKTE do
  fenster[i] = 0.5 - 0.5 * math.cos(2 * math.pi * (i - 1) / (PUNKTE - 1))
end

local hoehen = {}   -- aktuelle Hoehe der Balken, 0 bis 1
local spitze = 0.01 -- lautester Wert der letzten Zeit

-- Das Stueck, das gerade zu hoeren ist, und die Stelle im Lied
local function aktuellesStueck()
  local stelle = math.floor(position() * RATE)
  while stuecke[1] and stuecke[1].anfang + #stuecke[1].ton <= stelle do
    table.remove(stuecke, 1)
  end
  return startzeit and stuecke[1], stelle
end

local function balkenBerechnen(anzahl)
  local stueck, stelle = aktuellesStueck()
  local probe = {}
  if stueck then
    local ton = stueck.ton
    local von = math.max(0, math.min(stelle - stueck.anfang, #ton - PUNKTE * SCHRITT))
    for i = 1, PUNKTE do
      local k = von + (i - 1) * SCHRITT
      local summe = (ton[k + 1] or 0) + (ton[k + 2] or 0) + (ton[k + 3] or 0) + (ton[k + 4] or 0)
      probe[i] = summe / (SCHRITT * 128) * fenster[i]
    end
  end

  spitze = math.max(0.01, spitze * 0.97)
  local staerken = {}
  for b = 1, anzahl do
    local staerke = 0
    if stueck then
      local ton = 60 * (4500 / 60) ^ ((b - 1) / (anzahl - 1))  -- 60 bis 4500 Hz
      local c = 2 * math.cos(2 * math.pi * ton * SCHRITT / RATE)
      local s1, s2 = 0, 0
      for i = 1, PUNKTE do s1, s2 = probe[i] + c * s1 - s2, s1 end
      staerke = math.sqrt(math.max(0, s1 * s1 + s2 * s2 - c * s1 * s2)) / PUNKTE * 4
      staerke = staerke * (1 + 2 * (b - 1) / anzahl)  -- hohe Toene sind leiser
    end
    staerken[b] = staerke
    spitze = math.max(spitze, staerke)
  end
  for b = 1, anzahl do
    local ziel = 0
    if staerken[b] > 0 then
      ziel = math.max(0, 1 + math.log(staerken[b] / spitze) / math.log(10) / 1.6)
    end
    hoehen[b] = math.max(ziel, (hoehen[b] or 0) - 0.12)  -- langsam fallen lassen
  end
end

-- Leinwand mit feinen Punkten: 2 x 3 Punkte pro Zeichen
local function leinwand(b, h)
  local punkte = {}
  local l = { b = b * 2, h = h * 3 }
  function l.punkt(x, y, farbe)
    if x < 1 or y < 1 or x > l.b or y > l.h then return end
    local zelle = math.floor((y - 1) / 3) * b + math.floor((x - 1) / 2) + 1
    local bit = 2 ^ ((y - 1) % 3 * 2 + (x - 1) % 2)
    local z = punkte[zelle] or { wert = 0 }
    if math.floor(z.wert / bit) % 2 == 0 then z.wert = z.wert + bit end
    z.farbe = farbe
    punkte[zelle] = z
  end
  function l.zeigen(text, x0, y0)
    for zelle, z in pairs(punkte) do
      local x, y = x0 + (zelle - 1) % b, y0 + math.floor((zelle - 1) / b)
      if z.wert >= 32 then text(x, y, string.char(128 + 63 - z.wert), colors.black, z.farbe)
      else text(x, y, string.char(128 + z.wert), z.farbe, colors.black) end
    end
  end
  return l
end

local VISUALIZER = {}

-- 1: klassische Balken, 2 breit mit 1 Abstand
VISUALIZER[1] = { name = "Balken", zeichnen = function(text, oben, platz, b)
  local anzahl = math.floor((b - 1) / 3)
  local links = math.floor((b - (anzahl * 3 - 1)) / 2) + 1
  balkenBerechnen(anzahl)
  for i = 1, anzahl do
    local voll = math.max(1, math.floor((hoehen[i] or 0) * platz + 0.5))
    for k = 1, math.min(voll, platz) do
      local farbe = k > platz * 0.8 and colors.red or k > platz * 0.5 and colors.yellow or colors.lime
      text(links + (i - 1) * 3, oben + platz - k, "  ", nil, farbe)
    end
  end
end }

-- 2: gespiegelt, Bass in der Mitte, Hoehen aussen
local REGENBOGEN = { colors.red, colors.orange, colors.yellow, colors.lime, colors.cyan,
                     colors.lightBlue, colors.blue, colors.purple }
VISUALIZER[2] = { name = "Spiegel", zeichnen = function(text, oben, platz, b)
  local anzahl = math.floor((b - 2) / 4)
  balkenBerechnen(anzahl)
  local l = leinwand(b, platz)
  local mitteX, mitteY = l.b / 2, l.h / 2
  for i = 1, anzahl do
    local farbe = REGENBOGEN[math.floor((i - 1) * #REGENBOGEN / anzahl) + 1]
    local hoch = math.max(1, math.floor((hoehen[i] or 0) * mitteY + 0.5))
    for dx = 1, 3 do
      local x = (i - 1) * 4 + dx
      for y = 1, hoch do
        l.punkt(mitteX + x, mitteY + y, farbe)
        l.punkt(mitteX + x, mitteY + 1 - y, farbe)
        l.punkt(mitteX + 1 - x, mitteY + y, farbe)
        l.punkt(mitteX + 1 - x, mitteY + 1 - y, farbe)
      end
    end
  end
  l.zeigen(text, 1, oben)
end }

-- 3: die Schwingung selbst, wie auf einem Oszilloskop
local welleSpitze = 20
VISUALIZER[3] = { name = "Welle", zeichnen = function(text, oben, platz, b)
  local stueck, stelle = aktuellesStueck()
  local l = leinwand(b, platz)
  local mitteY, schritt = (l.h + 1) / 2, 10
  local ton, von = stueck and stueck.ton, 0
  if ton then
    von = math.max(1, math.min(stelle - stueck.anfang + 1, #ton - l.b * schritt - 1500))
    -- Immer an einem Nulldurchgang anfangen, dann zappelt das Bild nicht
    for k = von, von + 1400, 4 do
      if (ton[k] or 0) < 0 and (ton[k + 4] or 0) >= 0 then von = k break end
    end
    local laut = 0
    for x = 1, l.b do laut = math.max(laut, math.abs(ton[von + x * schritt] or 0)) end
    welleSpitze = math.max(8, laut, welleSpitze * 0.95)
  end
  local vorher
  for x = 1, l.b do
    local wert = ton and (ton[von + x * schritt] or 0) / welleSpitze or 0
    local y = math.floor(mitteY - wert * (l.h / 2 - 1) + 0.5)
    local stark = math.abs(wert)
    local farbe = stark > 0.75 and colors.magenta or stark > 0.4 and colors.lightBlue or colors.cyan
    for k = math.min(y, vorher or y), math.max(y, vorher or y) do l.punkt(x, k, farbe) end
    vorher = y
  end
  l.zeigen(text, 1, oben)
end }

-- 4: Verlauf der letzten Sekunden, unten Bass, oben Hoehen, hell = laut
local HITZE = { colors.blue, colors.purple, colors.red, colors.orange, colors.yellow, colors.white }
local verlauf = {}
VISUALIZER[4] = { name = "Wasserfall", zeichnen = function(text, oben, platz, b)
  balkenBerechnen(platz)
  if startzeit then
    local spalte = {}
    for i = 1, platz do spalte[i] = hoehen[i] or 0 end
    verlauf[#verlauf + 1] = spalte
  end
  while #verlauf > b - 2 do table.remove(verlauf, 1) end
  for x, spalte in ipairs(verlauf) do
    for i = 1, platz do
      local stufeFarbe = math.floor((spalte[i] or 0) * (#HITZE + 0.99))
      if stufeFarbe > 0 then
        text(b - 1 - #verlauf + x, oben + platz - i, " ", nil, HITZE[stufeFarbe])
      end
    end
  end
end }

-- Wie stark der Bass gerade ist, 0 bis 1 (nach balkenBerechnen)
local function bass()
  return ((hoehen[1] or 0) + (hoehen[2] or 0) + (hoehen[3] or 0)) / 3
end

-- 5: viele schmale Balken mit weissen Punkten, die langsam herunterfallen
local kappen = {}
VISUALIZER[5] = { name = "Spitzen", zeichnen = function(text, oben, platz, b)
  local anzahl = math.floor(b / 2)
  balkenBerechnen(anzahl)
  local l = leinwand(b, platz)
  for i = 1, anzahl do
    local hoch = math.max(1, math.floor((hoehen[i] or 0) * (l.h - 2) + 0.5))
    for y = 1, hoch do
      local farbe = y > l.h * 0.7 and colors.magenta or y > l.h * 0.35 and colors.purple or colors.blue
      for x = 1, 3 do l.punkt((i - 1) * 4 + x, l.h + 1 - y, farbe) end
    end
    kappen[i] = math.max(hoch + 1, (kappen[i] or 0) - 0.5)
    for x = 1, 3 do l.punkt((i - 1) * 4 + x, l.h + 1 - math.floor(kappen[i]), colors.white) end
  end
  l.zeigen(text, 1, oben)
end }

-- 6: Strahlen rund um einen Kreis
VISUALIZER[6] = { name = "Sonne", zeichnen = function(text, oben, platz, b)
  local anzahl = 16
  balkenBerechnen(anzahl)
  local l = leinwand(b, platz)
  local mx, my = l.b / 2 + 0.5, l.h / 2 + 0.5
  local innen = 3 + bass() * 2
  for x = -6, 6 do  -- die Scheibe in der Mitte
    for y = -6, 6 do
      if x * x + y * y <= innen * innen then
        l.punkt(math.floor(mx) + x, math.floor(my) + y, colors.yellow)
      end
    end
  end
  local strahlen = 28
  for w = 0, strahlen - 1 do
    local winkel = w / strahlen * 2 * math.pi
    local band = math.floor(math.abs(w - strahlen / 2) / (strahlen / 2) * (anzahl - 1)) + 1
    local farbe = REGENBOGEN[math.floor((band - 1) * #REGENBOGEN / anzahl) + 1]
    local laenge = 0.1 + (hoehen[band] or 0) * 0.9
    -- Die Strahlen enden auf einer breiten Ellipse, damit der Monitor voll wird
    for k = 0, 40 do
      local anteil = k / 40 * laenge
      l.punkt(math.floor(mx + math.sin(winkel) * (innen + 2 + anteil * (l.b * 0.4 - innen)) + 0.5),
        math.floor(my + math.cos(winkel) * (innen + 2 + anteil * (l.h / 2 - innen - 2)) + 0.5), farbe)
    end
  end
  l.zeigen(text, 1, oben)
end }

-- 7: Flug durch die Sterne, der Bass gibt Gas
local sterne = {}
VISUALIZER[7] = { name = "Sternenflug", zeichnen = function(text, oben, platz, b)
  balkenBerechnen(8)
  local l = leinwand(b, platz)
  local tempo = 0.01 + bass() ^ 2 * 0.09
  for i = 1, 70 do
    local s = sterne[i]
    if not s or s.z <= 0.05 then
      s = { x = math.random() * 2 - 1, y = math.random() * 2 - 1, z = s and 1 or math.random() }
      sterne[i] = s
    end
    local farbe = s.z < 0.35 and colors.white or s.z < 0.65 and colors.lightBlue or colors.blue
    -- Schweif: vom alten zum neuen Ort
    for k = 0, 3 do
      local z = s.z - tempo * k / 3
      if z > 0.05 then
        l.punkt(math.floor(l.b / 2 + s.x / z * l.b / 4), math.floor(l.h / 2 + s.y / z * l.h / 4), farbe)
      end
    end
    s.z = s.z - tempo
  end
  l.zeigen(text, 1, oben)
end }

-- 8: Flammen, jede Tonhoehe heizt ihre Stelle
local GLUT = { colors.brown, colors.red, colors.orange, colors.yellow, colors.white }
local glut = {}
VISUALIZER[8] = { name = "Feuer", zeichnen = function(text, oben, platz, b)
  local anzahl = 16
  balkenBerechnen(anzahl)
  for y = 1, platz do  -- jede Zeile bekommt die abgekuehlte Hitze von darunter
    glut[y] = glut[y] or {}
    for x = 1, b do
      if y == platz then
        local band = math.floor((x - 1) * anzahl / b) + 1
        glut[y][x] = (hoehen[band] or 0) * (0.75 + math.random() * 0.45)
      else
        local u = glut[y + 1] or {}
        local mittel = ((u[x - 1] or u[x] or 0) + (u[x] or 0) * 2 + (u[x + 1] or u[x] or 0)) / 4
        glut[y][x] = math.max(0, mittel - math.random() * 0.22)
      end
      local stark = math.min(#GLUT, math.floor(glut[y][x] * (#GLUT + 0.9)))
      if stark > 0 then text(x, oben + y - 1, " ", nil, GLUT[stark]) end
    end
  end
end }

-- 9: Tropfen, laute Tonhoehen lassen es an ihrer Stelle regnen
local tropfen = {}
VISUALIZER[9] = { name = "Regen", zeichnen = function(text, oben, platz, b)
  local anzahl = 16
  balkenBerechnen(anzahl)
  local l = leinwand(b, platz)
  for i = 1, anzahl do
    local staerke = hoehen[i] or 0
    if startzeit and #tropfen < 120 and math.random() < staerke ^ 2 * 0.9 then
      tropfen[#tropfen + 1] = { x = math.floor((i - 1 + math.random()) * l.b / anzahl) + 1, y = 1,
        tempo = 1 + staerke * 1.8, laenge = 2 + math.floor(staerke * 5) }
    end
  end
  for i = #tropfen, 1, -1 do
    local t = tropfen[i]
    for k = 0, t.laenge do
      l.punkt(t.x, math.floor(t.y) - k, k == 0 and colors.white or k < 3 and colors.lightBlue or colors.blue)
    end
    t.y = t.y + t.tempo
    if t.y - t.laenge > l.h then table.remove(tropfen, i) end
  end
  l.zeigen(text, 1, oben)
end }

-- 10: bei jedem Bassschlag laeuft ein neuer Ring nach aussen
local ringe, bassVorher, ringFarbe = {}, 0, 0
VISUALIZER[10] = { name = "Ringe", zeichnen = function(text, oben, platz, b)
  balkenBerechnen(8)
  local l = leinwand(b, platz)
  local mx, my = l.b / 2 + 0.5, l.h / 2 + 0.5
  local jetztBass = bass()
  local letzter = ringe[#ringe]
  if startzeit and jetztBass > 0.45 and (jetztBass > bassVorher + 0.03 or not letzter or letzter.r > 14)
     and (not letzter or letzter.r > 4) then
    ringFarbe = ringFarbe % #REGENBOGEN + 1
    ringe[#ringe + 1] = { r = 2, farbe = REGENBOGEN[ringFarbe] }
  end
  bassVorher = jetztBass
  for i = #ringe, 1, -1 do
    local ring = ringe[i]
    local schritte = math.max(16, math.floor(ring.r * 8))
    for w = 1, schritte do
      local winkel = w / schritte * 2 * math.pi
      l.punkt(math.floor(mx + math.sin(winkel) * ring.r + 0.5),
        math.floor(my + math.cos(winkel) * ring.r + 0.5), ring.farbe)
    end
    ring.r = ring.r + 1.6
    if ring.r > l.b / 2 + 4 then table.remove(ringe, i) end
  end
  local kern = 1 + jetztBass * 3
  for x = -4, 4 do
    for y = -4, 4 do
      if x * x + y * y <= kern * kern then
        l.punkt(math.floor(mx) + x, math.floor(my) + y, colors.white)
      end
    end
  end
  l.zeigen(text, 1, oben)
end }

local VISU_DATEI = "musik_visualizer"
local visu = 1
if fs.exists(VISU_DATEI) then
  local f = fs.open(VISU_DATEI, "r")
  visu = tonumber(f.readAll()) or 1
  f.close()
  if not VISUALIZER[visu] then visu = 1 end
end

local function visuWaehlen(nr)
  visu = nr
  hoehen, verlauf, kappen, glut, tropfen, ringe = {}, {}, {}, {}, {}, {}
  local f = fs.open(VISU_DATEI, "w")
  f.write(tostring(visu))
  f.close()
end

-- ---------- Anzeige ----------
local function zeit(sekunden)
  sekunden = math.floor(sekunden)
  return string.format("%d:%02d", math.floor(sekunden / 60), sekunden % 60)
end

local KNOPF = 10  -- Breite der Knoepfe LEISER und LAUTER
local monB, monH = 0, 0
local ansicht = "player"  -- oder "boxen", "zuordnen", "visu"
local zuordnung = nil     -- laufende Zuordnung: { karte, nr, anzahl }

-- Auf der Boxen-Seite hat jede Box ein Feld am Rand, auf ihrer Hoehe
local FELD = 14
local function feld(i, reihen)
  local reihe = (i - 1) % reihen
  local oben = math.floor(reihe * monH / reihen) + 1
  local unten = math.floor((reihe + 1) * monH / reihen)
  if unten - oben >= 2 and reihe < reihen - 1 then unten = unten - 1 end  -- Abstand
  return i > reihen and monB - FELD + 1 or 1, oben, unten - oben + 1
end

-- Die 6 Knoepfe in der Mitte, jeder 7 breit mit 1 Abstand
local KNOEPFE = { "b", "rueck", "start", "s", "vor", "n" }
local function knopfX(i) return math.floor((monB - 47) / 2) + 1 + (i - 1) * 8 end

-- Lage der Felder im Visualizer-Menue: zwei Spalten, je 2 Zeilen hoch
local function visuFeld(i)
  local breite = math.floor((monB - 4) / 2)
  local reihen = math.ceil(#VISUALIZER / 2)
  local spalte = i > reihen and 1 or 0
  return 2 + spalte * (breite + 2), 3 + (i - 1 - spalte * reihen) * 3, breite
end

-- Uebersetzt Tasten und Tipps auf den Monitor in einen Befehl
local function eingabe(event, a, x, y)
  if event == "char" then
    a = a:lower()
    if ansicht == "visu" then
      if a == "v" or a == "x" then return "zurueck" end
      local nr = tonumber(a) == 0 and 10 or tonumber(a)
      if VISUALIZER[nr] then return "visuwahl", nr end
    end
    if a == "x" then return ansicht == "player" and "boxen" or "zurueck" end
    if a == "v" and ansicht == "player" then return "visu" end
    if a == "z" and ansicht == "boxen" then return "zuordnen" end
    if ansicht ~= "player" and tonumber(a) then return "box", tonumber(a) end
    return a == "p" and "start" or a
  elseif event == "key" then
    return a == keys.right and "vor" or a == keys.left and "rueck" or nil
  elseif event == "monitor_touch" and ansicht == "visu" then
    for i = 1, #VISUALIZER do
      local fx, fy, breite = visuFeld(i)
      if x >= fx and x < fx + breite and y >= fy and y <= fy + 1 then return "visuwahl", i end
    end
    if y >= monH - 1 then return "zurueck" end
    return nil
  elseif event == "monitor_touch" and ansicht ~= "player" then
    if x > FELD and x <= monB - FELD then  -- Mitte
      if y >= monH - 3 then return "zurueck" end
      if y >= monH - 7 and y <= monH - 5 and ansicht == "boxen" then return "zuordnen" end
      return nil
    end
    local _, reihen = aufstellung()
    local reihe = math.min(reihen, math.floor((y - 1) * reihen / monH) + 1)
    return "box", reihe + (x > FELD and reihen or 0)
  elseif event == "monitor_touch" then
    if y <= 2 and x > monB - 9 then return "boxen" end
    if y <= 2 and x <= 13 then return "visu" end
    if y >= monH - 1 then
      if x <= KNOPF + 1 then return "-" end
      if x >= monB - KNOPF then return "+" end
    elseif y >= monH - 3 then
      for i, befehl in ipairs(KNOEPFE) do
        if x >= knopfX(i) and x < knopfX(i) + 7 then return befehl end
      end
    elseif y >= monH - 6 and y <= monH - 5 then
      return "stelle", math.max(0, math.min(1, (x - 2) / (monB - 3)))
    end
  end
end

-- Oeffnet oder schliesst die Boxen-Seite, true = eine Box wurde umgeschaltet
local function boxenBefehl(befehl, wert, still)
  if befehl == "boxen" then ansicht = "boxen"
  elseif befehl == "visu" then ansicht = "visu"
  elseif befehl == "visuwahl" then
    visuWaehlen(wert)
    ansicht = "player"
  elseif befehl == "zurueck" then ansicht = "player"
  elseif befehl == "box" and boxUmschalten(wert) then
    local box = aufstellung()[wert]
    -- Kurzer Ton, damit man hoert, welche Box das ist
    if still and boxAn(peripheral.getName(box)) then pcall(box.playNote, "pling", 1, 12) end
    return true
  end
  return false
end

local function visuSeite(text, mitte, b, h)
  text(1, 1, (" "):rep(b), nil, colors.purple)
  mitte(1, "VISUALIZER WAEHLEN", colors.white, colors.purple)
  for i, v in ipairs(VISUALIZER) do
    local x, y, breite = visuFeld(i)
    local farbe = i == visu and colors.green or colors.gray
    for k = 0, 1 do text(x, y + k, (" "):rep(breite), nil, farbe) end
    text(x + 1, y, i .. ") " .. v.name, colors.white, farbe)
    if i == visu then text(x + 1, y + 1, "   ausgewaehlt", colors.white, farbe) end
  end
  mitte(h, "  ZURUECK  ", colors.white, colors.blue)
end

local function boxenSeite(text, mitte, b, h)
  local platz, reihen = aufstellung()
  for i = 1, reihen * 2 do
    local x, y, hoehe = feld(i, reihen)
    local farbe, zeile1, zeile2 = colors.gray, "?", ""
    if zuordnung then
      for name, p in pairs(zuordnung.karte) do
        if p == i then farbe, zeile1, zeile2 = colors.blue, "OK", name end
      end
    elseif platz[i] then
      local name = peripheral.getName(platz[i])
      local an = boxAn(name)
      farbe, zeile1, zeile2 = an and colors.green or colors.red, an and "ON" or "OFF", name
    else
      zeile1 = "-"
    end
    for k = 0, hoehe - 1 do text(x, y + k, (" "):rep(FELD), nil, farbe) end
    local start = y + math.floor((hoehe - 2) / 2)
    zeile2 = zeile2:sub(1, FELD)
    text(x + math.floor((FELD - #zeile1) / 2), start, zeile1, colors.white, farbe)
    if hoehe >= 2 then
      text(x + math.floor((FELD - #zeile2) / 2), start + 1, zeile2, colors.white, farbe)
    end
  end

  if zuordnung then
    mitte(2, "ZUORDNEN", colors.yellow)
    mitte(5, "Welche Box", colors.white)
    mitte(6, "macht gerade Ton?", colors.white)
    mitte(8, "Tippe ihr Feld an", colors.lightGray)
    mitte(10, "Box " .. zuordnung.nr .. " von " .. zuordnung.anzahl, colors.yellow)
    mitte(h - 2, "  ABBRECHEN  ", colors.white, colors.gray)
  else
    mitte(2, "BOXEN", colors.yellow)
    mitte(5, #speakerListe() .. " von " .. #alleSpeaker() .. " an", colors.white)
    mitte(7, "Feld antippen", colors.lightGray)
    mitte(8, "= ON oder OFF", colors.lightGray)
    mitte(h - 6, "  ZUORDNEN  ", colors.white, colors.blue)
    mitte(h - 2, "  ZURUECK  ", colors.white, colors.gray)
  end
end

local function zeichnen(spielt)
  local mon = peripheral.find("monitor")
  if not mon then return end
  mon.setTextScale(1)
  local b, h = mon.getSize()
  monB, monH = b, h
  local win = window.create(mon, 1, 1, b, h, false)

  local function text(x, y, inhalt, farbe, hinter)
    win.setCursorPos(x, y)
    win.setTextColor(farbe or colors.white)
    win.setBackgroundColor(hinter or colors.black)
    win.write(inhalt)
  end
  local function mitte(y, inhalt, farbe, hinter)
    inhalt = inhalt:sub(1, b)
    text(math.floor((b - #inhalt) / 2) + 1, y, inhalt, farbe, hinter)
  end

  win.setBackgroundColor(colors.black)
  win.clear()
  if ansicht ~= "player" then
    if spielt then balkenBerechnen(16) end  -- raeumt auch gespielte Stuecke weg
    if ansicht == "visu" then visuSeite(text, mitte, b, h) else boxenSeite(text, mitte, b, h) end
    win.setVisible(true)
    return
  end
  text(1, 1, (" "):rep(b), nil, colors.purple)
  text(1, 1, " Visualizer ", colors.white, colors.gray)
  text(b - 7, 1, " BOXEN ", colors.white, colors.gray)
  mitte(1, pausiert and "PAUSE" or spielt and "JETZT LAEUFT" or "MUSIK-PLAYER", colors.white, colors.purple)
  mitte(3, LIEDER[auswahl].titel, colors.yellow)

  local oben, platz = 5, h - 11
  if spielt then VISUALIZER[visu].zeichnen(text, oben, platz, b)
  else mitte(oben + math.floor(platz / 2), "Visualizer: " .. VISUALIZER[visu].name, colors.gray) end

  -- Fortschritt und Restzeit
  local pos = spielt and position() or 0
  local breite = b - 2
  local fertig = dauer > 0 and math.floor(breite * pos / dauer + 0.5) or 0
  text(2, h - 5, (" "):rep(fertig), nil, colors.purple)
  text(2 + fertig, h - 5, (" "):rep(breite - fertig), nil, colors.gray)
  if spielt then
    local rest = "noch " .. zeit(math.ceil(dauer - pos))
    text(2, h - 4, zeit(pos) .. " / " .. zeit(dauer), colors.lightGray)
    text(b - #rest, h - 4, rest, colors.white)
  else
    if fehler then mitte(h - 4, fehler, colors.red)
    elseif vollstaendig() then mitte(h - 4, "Laenge " .. zeit(dauer), colors.lightGray)
    else
      mitte(h - 4, "Nur " .. #dateien() .. " von " .. (LIEDER[auswahl].teile or 1) .. " Teilen gefunden",
        colors.orange)
    end
  end

  local mitteText = pausiert and "WEITER" or spielt and "PAUSE" or "START"
  local namen = { "|<", "-" .. SPULEN .. "s", mitteText, "STOPP", "+" .. SPULEN .. "s", ">|" }
  for i, name in ipairs(namen) do
    local farbe = colors.gray
    if i == 3 then farbe = mitteText == "PAUSE" and colors.orange or colors.green
    elseif i == 4 and spielt then farbe = colors.red end
    text(knopfX(i), h - 2, (" "):rep(7), nil, farbe)
    text(knopfX(i) + math.floor((7 - #name) / 2), h - 2, name, colors.white, farbe)
  end

  text(2, h, " - LEISER ", colors.white, colors.blue)
  text(b - KNOPF, h, " + LAUTER ", colors.white, colors.blue)
  mitte(h, "Laut: " .. math.floor(STUFEN[stufe] * 100 + 0.5) .. "%", colors.white)
  win.setVisible(true)
end

-- Schickt dem Tanzboden, wie laut 8 Tonhoehen gerade sind
local tanzHoehen, tanzSpitze = {}, 0.01
local function tanzSenden(laeuft)
  if not rednet.isOpen() then return end
  if laeuft then
    local h, sp = hoehen, spitze  -- der Visualizer behaelt seine eigenen Werte
    hoehen, spitze = tanzHoehen, tanzSpitze
    balkenBerechnen(8)
    tanzHoehen, tanzSpitze = hoehen, spitze
    hoehen, spitze = h, sp
  end
  rednet.broadcast({ laeuft = laeuft, hoehen = tanzHoehen }, "tanznetz")
end

local function anzeigen()
  while true do
    zeichnen(true)
    tanzSenden(startzeit ~= nil)
    sleep(0.1)
  end
end

local function liedWechseln(richtung)
  auswahl = (auswahl - 1 + richtung) % #LIEDER + 1
  beginn, fehler = 0, nil
  laengeBerechnen()
end

-- Laeuft neben der Musik. Gibt es zurueck, wird die Musik angehalten.
local weiter = false  -- true = danach an der Stelle "beginn" weiterspielen
local function bedienen()
  while true do
    local befehl, wert = eingabe(os.pullEvent())
    local pos = position()
    if boxenBefehl(befehl, wert, false) and not pausiert then
      beginn = pos  -- mit den neuen Boxen an derselben Stelle weiter
      weiter = true
      break
    elseif befehl == "+" then lauter(1)
    elseif befehl == "-" then lauter(-1)
    elseif befehl == "s" then break
    elseif befehl == "zuordnen" then
      ansicht = "zuordnen"  -- dafuer muss die Musik aus sein
      break
    elseif befehl == "start" then  -- Pause oder weiter, an derselben Stelle
      beginn = pos
      pausiert = not pausiert
      weiter = true
      break
    elseif befehl == "n" then
      liedWechseln(1)
      pausiert = false
      weiter = true
      break
    elseif befehl == "b" then
      -- Am Anfang zum vorigen Lied, sonst dieses Lied von vorn
      liedWechseln(pos < 3 and -1 or 0)
      pausiert = false
      weiter = true
      break
    elseif befehl == "vor" or befehl == "rueck" or befehl == "stelle" then
      local ziel = befehl == "vor" and pos + SPULEN or befehl == "rueck" and pos - SPULEN
        or wert * dauer
      beginn = math.max(0, math.min(dauer - 1, ziel))
      weiter = true
      break
    end
  end
  stoppen()
end

-- Laesst jede Box einzeln klingen, und du tippst an, wo sie steht
local function zuordnen()
  local alle = alleSpeaker()
  local _, reihen = aufstellung()
  ansicht = "zuordnen"
  zuordnung = { karte = {}, nr = 1, anzahl = #alle }
  local belegt = {}
  while zuordnung.nr <= #alle do
    local box = alle[zuordnung.nr]
    local timer = os.startTimer(0.5)
    local fertig = false
    while not fertig do
      zeichnen(false)
      local event, a, x, y = os.pullEvent()
      if event == "timer" and a == timer then
        pcall(box.playNote, "pling", 1, 12)
        timer = os.startTimer(1)
      else
        local befehl, wert = eingabe(event, a, x, y)
        if befehl == "zurueck" then
          zuordnung, ansicht = nil, "boxen"
          return
        elseif befehl == "box" and wert >= 1 and wert <= reihen * 2 and not belegt[wert] then
          belegt[wert] = true
          zuordnung.karte[peripheral.getName(box)] = wert
          fertig = true
        end
      end
    end
    zuordnung.nr = zuordnung.nr + 1
  end
  plaetze = zuordnung.karte
  local f = fs.open(PLATZ_DATEI, "w")
  f.write(textutils.serialize(plaetze))
  f.close()
  zuordnung, ansicht = nil, "boxen"
end

-- ---------- Hauptschleife ----------
local warAn = redstone.getInput(REDSTONE)

while true do
  beginn, startzeit, pausiert = 0, nil, false
  laengeBerechnen()
  tanzSenden(false)
  if ansicht == "zuordnen" then zuordnen() end
  zeichnen(false)
  term.clear()
  term.setCursorPos(1, 1)
  print("=== Musik-Player ===")
  print("Lied: " .. LIEDER[auswahl].titel)
  print("Teile: " .. #dateien() .. " von " .. (LIEDER[auswahl].teile or 1))
  for _, datei in ipairs(dateien()) do
    print("  " .. datei .. (fs.exists(datei) and "" or "  (Speicher " .. fern[datei].id .. ")"))
  end
  print(#speakerListe() .. " von " .. #alleSpeaker() .. " Boxen spielen:")
  for _, s in ipairs(speakerListe()) do print("  " .. peripheral.getName(s)) end
  print("")
  print("P = Start/Pause   S = Stopp")
  print("N = Naechstes     B = Voriges")
  print("Pfeil links/rechts = Spulen")
  print("X = Boxen         V = Visualizer")
  print("+ = Lauter      - = Leiser  (" .. math.floor(STUFEN[stufe] * 100 + 0.5) .. "%)")

  local event, a, x, y = os.pullEvent()
  local befehl, wert = eingabe(event, a, x, y)
  boxenBefehl(befehl, wert, true)
  if befehl == "zuordnen" then ansicht = "zuordnen" end
  local start = befehl == "start"
  if befehl == "+" then lauter(1)
  elseif befehl == "-" then lauter(-1)
  elseif befehl == "s" then stoppen()
  elseif befehl == "n" then liedWechseln(1)
  elseif befehl == "b" then liedWechseln(-1)
  elseif event == "rednet_message" and y == PROTOKOLL then speicherMerken(a, x)
  elseif event == "redstone" then
    local an = redstone.getInput(REDSTONE)
    start = an and not warAn
    warAn = an
  end

  if start and vollstaendig() and #speakerListe() > 0 then
    print("Spielt...")
    repeat
      weiter = false
      startzeit, stuecke, hoehen, spitze = nil, {}, {}, 0.01
      if beginn == 0 then verlauf = {} end
      vorrat, allesGeladen, bereit, fehler = {}, false, {}, nil
      if pausiert then parallel.waitForAny(anzeigen, bedienen)
      else parallel.waitForAny(abspielen, laden, anzeigen, bedienen) end
    until not weiter or not vollstaendig()
    stuecke = {}
    warAn = redstone.getInput(REDSTONE)
  end
end

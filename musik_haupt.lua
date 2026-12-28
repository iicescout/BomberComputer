-- MUSIK-PLAYER MIT VISUALIZER (als startup.lua speichern)
-- Monitor 5 breit x 3 hoch, beliebig viele Speaker
-- ===== HIER ANPASSEN =====
-- Lieder werden automatisch gefunden, hier und auf den Speicher-Computern:
--   Mein_Lied.1v3.dfpwm, Mein_Lied.2v3.dfpwm ... = "Mein Lied" in 3 Teilen
-- Nur fuer aeltere Dateien ohne diesen Namen stehen Titel und Teile hier:
local BEKANNT = {
  musik = { titel = "Demon Slayer Intro", teile = 2 },
  zombie = { titel = "Zombie", teile = 4 },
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

local LIEDER = {}     -- alle gefundenen Lieder, nach Titel sortiert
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
for _ = 1, 20 do  -- nach einem Server-Neustart melden sich die Boxen etwas spaeter
  if #alleSpeaker() > 0 then break end
  sleep(0.5)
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
-- Schutz durch das gemeinsame Passwort. "bomber" kommt vom Updater, ohne Passwort gilt alles als echt
local function signiert(n) return bomber and bomber.unterschreiben(n) or n end
local function echt(n) return not bomber or (bomber.pruefen(n)) end

local fern = {}      -- Dateiname -> { id, groesse }
local fehler = nil   -- Meldung fuer den Monitor

-- Zerlegt einen Dateinamen in Lied, Teil und Anzahl der Teile
local function zerlegen(datei)
  local lied, teil, von = datei:match("^(.+)%.(%d+)v(%d+)%.dfpwm$")
  if lied then return lied, tonumber(teil), tonumber(von) end
  lied, teil = datei:match("^(.-)(%d*)%.dfpwm$")
  if not lied then return nil end
  if lied == "" then lied = datei end
  return lied, tonumber(teil) or 1, nil
end

local function liederLaden()
  local alt = LIEDER[auswahl] and LIEDER[auswahl].schluessel
  local lieder = {}
  local function dazu(datei)
    local name, teil, von = zerlegen(datei)
    if not name then return end
    local bekannt = BEKANNT[name] or {}
    local lied = lieder[name] or { schluessel = name, dateien = {}, hoechster = 0,
      titel = bekannt.titel or name:gsub("_", " "), teile = von or bekannt.teile }
    lied.dateien[teil] = lied.dateien[teil] or datei
    lied.hoechster = math.max(lied.hoechster, teil)
    lieder[name] = lied
  end
  for _, datei in ipairs(fs.find("*.dfpwm")) do dazu(datei) end
  for datei in pairs(fern) do dazu(datei) end

  LIEDER = {}
  for _, lied in pairs(lieder) do
    lied.teile = lied.teile or lied.hoechster
    LIEDER[#LIEDER + 1] = lied
  end
  table.sort(LIEDER, function(a, b)
    if a.titel:lower() ~= b.titel:lower() then return a.titel:lower() < b.titel:lower() end
    return a.schluessel < b.schluessel
  end)
  if #LIEDER == 0 then
    LIEDER[1] = { schluessel = "", titel = "Keine Lieder gefunden", dateien = {}, teile = 1 }
  end
  auswahl = 1
  for i, lied in ipairs(LIEDER) do
    if lied.schluessel == alt then auswahl = i end
  end
end

-- Alle Speicher-Computer, die sich je gemeldet haben: ID -> { name, dateien, frei, letzte }
-- Die Namen stehen in einer Datei, damit nach einem Neustart auch die fehlenden auffallen
local LAGER_DATEI = "musik_lager"
local lager = {}
if fs.exists(LAGER_DATEI) then
  local f = fs.open(LAGER_DATEI, "r")
  for zeile in f.readAll():gmatch("[^\n]+") do
    local id, name = zeile:match("^(%d+) (.+)$")
    if id then lager[tonumber(id)] = { name = name, dateien = {}, frei = 0 } end
  end
  f.close()
end

local function lagerSichern()
  local zeilen = {}
  for id, l in pairs(lager) do zeilen[#zeilen + 1] = id .. " " .. l.name end
  local f = fs.open(LAGER_DATEI, "w")
  f.write(table.concat(zeilen, "\n"))
  f.close()
end

local function lagerMerken(id, n)
  local name = type(n.name) == "string" and n.name:find("%S") and n.name:gsub("\n", " ") or "Speicher " .. id
  local neu = not lager[id] or lager[id].name ~= name
  lager[id] = { name = name, dateien = n.dateien, frei = tonumber(n.frei), letzte = os.clock() }
  if neu then lagerSichern() end
end

local function lagerDa(l) return l.letzte ~= nil and os.clock() - l.letzte < 10 end

local function lagerListe()
  local liste, fehlen = {}, 0
  for id, l in pairs(lager) do
    liste[#liste + 1] = { id = id, l = l }
    if not lagerDa(l) then fehlen = fehlen + 1 end
  end
  table.sort(liste, function(a, b)
    if a.l.name:lower() ~= b.l.name:lower() then return a.l.name:lower() < b.l.name:lower() end
    return a.id < b.id
  end)
  return liste, fehlen
end

local function speicherMerken(id, n)
  if type(n) ~= "table" or n.typ ~= "dateien" or type(n.dateien) ~= "table" then return end
  lagerMerken(id, n)
  -- Die Meldungen kommen alle 3 Sekunden, neu sortiert wird nur bei Aenderungen
  local gleich = true
  for name, eintrag in pairs(fern) do
    if eintrag.id == id and n.dateien[name] ~= eintrag.groesse then gleich = false end
  end
  for name in pairs(n.dateien) do
    if not fern[name] then gleich = false end
  end
  if gleich then return end
  for name, eintrag in pairs(fern) do
    if eintrag.id == id then fern[name] = nil end
  end
  for name, groesse in pairs(n.dateien) do fern[name] = { id = id, groesse = groesse } end
  liederLaden()
end

-- Alle vorhandenen Teile eines Liedes in der richtigen Reihenfolge
local function dateien(lied)
  lied = lied or LIEDER[auswahl]
  local liste = {}
  for teil = 1, lied.teile do
    if lied.dateien[teil] then liste[#liste + 1] = lied.dateien[teil] end
  end
  return liste
end

local function groesse(datei)
  if fs.exists(datei) then return fs.getSize(datei) end
  return fern[datei] and fern[datei].groesse or 0
end

local function laenge(lied)
  local bytes = 0
  for _, datei in ipairs(dateien(lied)) do bytes = bytes + groesse(datei) end
  return bytes * 8 / RATE
end

local function laengeBerechnen() dauer = laenge() end

local function vollstaendig(lied)
  lied = lied or LIEDER[auswahl]
  return #dateien(lied) >= lied.teile
end

-- ---------- Reihenfolge der Lieder ----------
local WIEDERHOLEN = { "aus", "alle", "eins" }
local modus = { zufall = false, wdh = "alle", anwesend = 0 }  -- anwesend: Umkreis in Bloecken, 0 = aus
local UMKREISE = { 0, 8, 16, 32, 64 }
local MODUS_DATEI = "musik_modus"
if fs.exists(MODUS_DATEI) then
  local f = fs.open(MODUS_DATEI, "r")
  local zufall, wdh, anwesend = f.readAll():match("^(%a+) (%a+) ?(%d*)$")
  f.close()
  modus = { zufall = zufall == "ja", wdh = wdh or "alle", anwesend = tonumber(anwesend) or 0 }
end

local function modusAendern(befehl)
  if befehl == "zufall" then modus.zufall = not modus.zufall
  elseif befehl == "anwesend" then
    local naechster = 1
    for i, umkreis in ipairs(UMKREISE) do
      if umkreis == modus.anwesend then naechster = i % #UMKREISE + 1 end
    end
    modus.anwesend = UMKREISE[naechster]
  else
    for i, name in ipairs(WIEDERHOLEN) do
      if name == modus.wdh then
        modus.wdh = WIEDERHOLEN[i % #WIEDERHOLEN + 1]
        break
      end
    end
  end
  local f = fs.open(MODUS_DATEI, "w")
  f.write((modus.zufall and "ja " or "nein ") .. modus.wdh .. " " .. modus.anwesend)
  f.close()
end

local gespielt = {}  -- vorige Lieder, damit "zurueck" auch bei Zufall stimmt
local function liedSetzen(nr)
  auswahl = nr
  beginn, fehler = 0, nil
  laengeBerechnen()
end

local function liedWaehlen(schluessel)
  for i, lied in ipairs(LIEDER) do
    if lied.schluessel == schluessel then
      gespielt[#gespielt + 1] = LIEDER[auswahl].schluessel
      liedSetzen(i)
      return true
    end
  end
  return false
end

-- von_selbst = das Lied ist zu Ende. Gibt false zurueck, wenn Schluss sein soll.
local function naechstesLied(von_selbst)
  if von_selbst and modus.wdh == "eins" then
    liedSetzen(auswahl)
    return true
  end
  local andere = {}  -- vollstaendige Lieder in der Reihenfolge nach diesem
  for i = 1, #LIEDER - 1 do
    local nr = (auswahl - 1 + i) % #LIEDER + 1
    if vollstaendig(LIEDER[nr]) then andere[#andere + 1] = nr end
  end
  local nr = andere[1] or auswahl
  if modus.zufall and #andere > 0 then nr = andere[math.random(#andere)]
  elseif von_selbst and modus.wdh == "aus" and nr <= auswahl then return false end
  gespielt[#gespielt + 1] = LIEDER[auswahl].schluessel
  if #gespielt > 50 then table.remove(gespielt, 1) end
  liedSetzen(nr)
  return true
end

local function vorigesLied()
  if modus.zufall then
    local schluessel = table.remove(gespielt)
    for i, lied in ipairs(LIEDER) do
      if lied.schluessel == schluessel then return liedSetzen(i) end
    end
  end
  liedSetzen((auswahl - 2) % #LIEDER + 1)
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

-- ---------- Weiterspielen nach einem Neustart ----------
local STAND_DATEI = "musik_stand"
local amSpielen = false   -- true, solange ein Lied laeuft oder pausiert ist
local autoPause = false   -- true, wenn pausiert wurde, weil niemand da ist
local fortsetzen = nil    -- { schluessel, pos, art, bis } direkt nach dem Start
if fs.exists(STAND_DATEI) then
  local f = fs.open(STAND_DATEI, "r")
  local art, pos, schluessel = f.readAll():match("^(%a+) (%d+) (.+)$")
  f.close()
  -- Die Speicher-Computer brauchen einen Moment, bis sie sich melden
  if art then fortsetzen = { schluessel = schluessel, pos = tonumber(pos), art = art, bis = os.clock() + 60 } end
end

local function standSpeichern()
  if not amSpielen then return end
  local art = autoPause and "auto" or pausiert and "pause" or "laeuft"
  local f = fs.open(STAND_DATEI, "w")
  f.write(art .. " " .. math.floor(position()) .. " " .. LIEDER[auswahl].schluessel)
  f.close()
end

-- true, wenn das Lied von vorhin wieder da ist und weiterlaufen kann
local function fortsetzenPruefen()
  if not fortsetzen then return false end
  for i, lied in ipairs(LIEDER) do
    if lied.schluessel == fortsetzen.schluessel and vollstaendig(lied) then
      liedSetzen(i)
      beginn = math.max(0, math.min(dauer - 1, fortsetzen.pos))
      pausiert = fortsetzen.art ~= "laeuft"
      autoPause = fortsetzen.art == "auto"
      fortsetzen = nil
      return true
    end
  end
  if os.clock() > fortsetzen.bis then fortsetzen = nil end
  return false
end

-- ---------- Anwesenheit ----------
local WARTEN = 3         -- Sekunden ohne Spieler bis zur Pause
local da, leerSeit = nil, nil
local autoWunsch = nil   -- "an" oder "aus", bis es erledigt ist

local function detectorFinden()
  local d = peripheral.find("playerDetector") or peripheral.find("player_detector")
  return d and d.getPlayersInRange and d or nil
end

-- Laeuft nebenher und meldet, wenn jemand kommt oder alle weg sind
local function anwesenheit()
  while true do
    if modus.anwesend == 0 then da, leerSeit, autoWunsch = nil, nil, nil
    else
      local d = detectorFinden()
      local ok, spieler = false, nil
      if d then ok, spieler = pcall(d.getPlayersInRange, modus.anwesend) end
      if ok and type(spieler) == "table" then
        if next(spieler) then
          leerSeit = nil
          if da == false then autoWunsch = "an" end
          da = true
        else
          leerSeit = leerSeit or os.clock()
          if da ~= false and os.clock() - leerSeit >= WARTEN then
            da = false
            autoWunsch = "aus"
          end
        end
      end
    end
    if autoWunsch then os.queueEvent("musik_auto") end
    sleep(1)
  end
end

-- ---------- Tanzboden ----------
local boden = nil  -- { muster, wahl, letzte }
local boeden = {}  -- Computer-ID -> wann er sich zuletzt gemeldet hat
local function bodenMerken(n, id)
  if type(n) == "table" and n.typ == "boden" and type(n.muster) == "table" then
    boden = { muster = n.muster, wahl = n.wahl, letzte = os.clock() }
    boeden[id] = os.clock()
  end
end
local function bodenDa() return boden and os.clock() - boden.letzte < 8 end

-- Laedt immer einige Sekunden voraus, damit die Musik nicht stockt
local VORRAT = 6
local vorrat, allesGeladen = {}, false
local zuEnde = false  -- true, wenn ein Lied bis zum Schluss gelaufen ist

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
  zuEnde = not fehler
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
-- Die Visualizer brauchen das kraeftige Blau, deshalb hat die Leiste hier einen eigenen Farbplatz
DESIGN[colors.pink], DESIGN[colors.blue] = DESIGN[colors.blue], nil
local LEISTE = colors.pink

-- Schlanker Knopf mit runden Ecken, 3 Zeilen hoch, der Rand ist ein Drittel Zeile dick
local function pille(text, x, y, breite, inhalt, farbe, rand)
  rand = rand or farbe
  local rechts, innen = x + breite - 1, breite - 2
  text(x, y, "\159", colors.black, rand)
  text(x + 1, y, ("\143"):rep(innen), colors.black, rand)
  text(rechts, y, "\144", rand, colors.black)
  text(x, y + 1, "\149", rand, farbe)
  text(x + 1, y + 1, (" "):rep(innen), colors.white, farbe)
  text(rechts, y + 1, "\149", farbe, rand)
  text(x, y + 2, "\130", rand, colors.black)
  text(x + 1, y + 2, ("\131"):rep(innen), rand, colors.black)
  text(rechts, y + 2, "\129", rand, colors.black)
  inhalt = inhalt:sub(1, innen)
  text(x + math.floor((breite - #inhalt) / 2), y + 1, inhalt, colors.white, farbe)
end

-- Leert den Bildschirm und schreibt die Titelleiste
local function kopf(titel)
  designSetzen(term)
  term.setTextColor(colors.white)
  term.setBackgroundColor(colors.black)
  term.clear()
  term.setCursorPos(1, 1)
  term.setBackgroundColor(LEISTE)
  term.write((" "):rep((term.getSize())))
  term.setCursorPos(2, 1)
  term.write(titel)
  term.setBackgroundColor(colors.black)
  term.setCursorPos(1, 3)
end

local KNOPF = 10  -- Breite der Knoepfe LEISER und LAUTER
local monB, monH = 0, 0
local ansicht = "player"  -- oder "settings", "boxen", "zuordnen", "visu", "lieder", "reboot", "tanz", "speicher"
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

-- Lage der Felder in den Auswahl-Menues: zwei Spalten, je 2 Zeilen hoch
local function visuFeld(i, anzahl)
  local breite = math.floor((monB - 4) / 2)
  local reihen = math.ceil((anzahl or #VISUALIZER) / 2)
  local spalte = i > reihen and 1 or 0
  return 2 + spalte * (breite + 2), 3 + (i - 1 - spalte * reihen) * 3, breite
end

-- Settings-Menue: 3 x 3 Felder, die Ueberschrift steht ueber dem Knopf
local SETTINGS = { "visu", "boxen", "lieder", "tanz", "zufall", "wdh", "anwesend", "speicher", "reboot" }
local function settingsFeld(i)
  local schritt = math.floor((monB + 1) / 3)
  return math.floor((monB - schritt * 3 + 3) / 2) + 1 + (i - 1) % 3 * schritt,
    3 + math.floor((i - 1) / 3) * 5, schritt - 3
end

-- Liederliste: 7 Lieder pro Seite, jedes 2 Zeilen hoch
local PRO_SEITE = 7
local seite = 1
local lagerSeite = 1
local function lagerSeiten() return math.max(1, math.ceil(#lagerListe() / PRO_SEITE)) end
local function seiten() return math.max(1, math.ceil(#LIEDER / PRO_SEITE)) end

-- ---------- Fernbedienung ----------
-- Befehle gelten nur mit der PIN, die auf dem Musik-Computer steht
local FERN = "musikfern"
local PIN_DATEI = "musik_pin"
local pin
if fs.exists(PIN_DATEI) then
  local f = fs.open(PIN_DATEI, "r")
  pin = f.readAll()
  f.close()
end
if not pin or #pin < 6 then  -- frueher waren es nur 4 Ziffern
  pin = tostring(math.random(100000, 999999))
  local f = fs.open(PIN_DATEI, "w")
  f.write(pin)
  f.close()
end
local FERN_BEFEHLE = { start = true, s = true, n = true, b = true, vor = true, rueck = true,
                       ["+"] = true, ["-"] = true, zufall = true, wdh = true, lied = true,
                       neustart = true }

-- Nach 5 falschen PINs ist eine Minute lang Pause, ausser fuer bekannte Fernbedienungen
local vertraut, falsche, sperreBis = {}, 0, 0
local function fernBefehl(id, n)
  if type(n) ~= "table" or not n.befehl or not echt(n) then return nil end
  local jetzt = os.clock()
  local gesperrt = jetzt < sperreBis and not vertraut[id]
  local ok = not gesperrt and n.pin == pin
  if ok then
    vertraut[id] = true
    falsche = 0
  elseif not gesperrt then
    vertraut[id] = nil
    falsche = falsche + 1
    if falsche >= 5 then falsche, sperreBis = 0, jetzt + 60 end
  end
  rednet.send(id, { typ = "antwort", ok = ok, gesperrt = gesperrt }, FERN)
  if ok and FERN_BEFEHLE[n.befehl] then return n.befehl, n.wert end
end

local function fernSenden(spielt)
  if not rednet.isOpen() then return end
  local lieder = {}
  for i, lied in ipairs(LIEDER) do
    lieder[i] = { schluessel = lied.schluessel, titel = lied.titel, ok = vollstaendig(lied) }
  end
  local speicher = {}  -- fuer die Infozentrale
  for i, eintrag in ipairs((lagerListe())) do
    speicher[i] = { id = eintrag.id, name = eintrag.l.name, an = lagerDa(eintrag.l) }
  end
  rednet.broadcast({ typ = "status", titel = LIEDER[auswahl].titel, spielt = spielt, speicher = speicher,
    pausiert = pausiert, pos = spielt and position() or 0, dauer = dauer, laut = STUFEN[stufe],
    zufall = modus.zufall, wdh = modus.wdh, auswahl = auswahl, lieder = lieder }, FERN)
end

-- Uebersetzt Tasten und Tipps auf den Monitor in einen Befehl
local function eingabe(event, a, x, y)
  if event == "rednet_message" then
    if y == FERN then return fernBefehl(a, x) end
    if y == "tanznetz" then bodenMerken(x, a) end
  elseif event == "musik_auto" and autoWunsch then
    local wunsch = autoWunsch
    autoWunsch = nil
    return "auto_" .. wunsch
  elseif event == "char" then
    a = a:lower()
    if ansicht == "settings" then
      return (a == "e" or a == "x") and "zurueck" or SETTINGS[tonumber(a)]
    elseif ansicht == "speicher" then
      return a == "x" and "zurueck" or nil
    elseif ansicht == "tanz" then
      if tonumber(a) then return "bodenwahl", tonumber(a) end
      return a == "x" and "zurueck" or nil
    elseif ansicht == "reboot" then
      return a == "j" and "neustart" or "zurueck"
    end
    if a == "e" and ansicht == "player" then return "settings" end
    if ansicht == "lieder" then
      local nr = tonumber(a) and (seite - 1) * PRO_SEITE + tonumber(a)
      if a == "l" or a == "x" then return "zurueck" end
      if LIEDER[nr] then return "lied", LIEDER[nr].schluessel end
    end
    if a == "l" and ansicht == "player" then return "lieder" end
    if a == "w" and ansicht == "player" then return "wdh" end
    if a == "z" and ansicht == "player" then return "zufall" end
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
  elseif event == "monitor_touch" and y == 1 and x <= 10
     and ansicht ~= "player" and ansicht ~= "boxen" and ansicht ~= "zuordnen" then
    return "zurueck"
  elseif event == "monitor_touch" and ansicht == "settings" then
    for i, befehl in ipairs(SETTINGS) do
      local fx, fy, breite = settingsFeld(i)
      if x >= fx and x < fx + breite and y >= fy and y <= fy + 3 then return befehl end
    end
    return y >= monH - 1 and "zurueck" or nil
  elseif event == "monitor_touch" and ansicht == "speicher" then
    if y >= monH - 1 then
      return (x <= 12 or x > monB - 12) and "lagerseite" or "zurueck", x <= 12 and -1 or 1
    end
    local zeile = math.floor((y - 3) / 2) + 1
    local eintrag = zeile >= 1 and zeile <= PRO_SEITE and lagerListe()[(lagerSeite - 1) * PRO_SEITE + zeile]
    if eintrag then return "lagerweg", eintrag.id end
    return nil
  elseif event == "monitor_touch" and ansicht == "tanz" then
    if y >= monH - 1 then return "zurueck" end
    local anzahl = bodenDa() and #boden.muster + 1 or 0
    for i = 1, anzahl do
      local fx, fy, breite = visuFeld(i, anzahl)
      if x >= fx and x < fx + breite and y >= fy and y <= fy + 2 then return "bodenwahl", i - 1 end
    end
    return nil
  elseif event == "monitor_touch" and ansicht == "reboot" then
    if y < 10 or y > 13 then return nil end
    return x <= monB / 2 and "neustart" or "zurueck"
  elseif event == "monitor_touch" and ansicht == "lieder" then
    if y >= monH - 1 then
      return x <= 12 and "seite" or x > monB - 12 and "seite" or "zurueck", x <= 12 and -1 or 1
    end
    local zeile = math.floor((y - 3) / 2) + 1
    local lied = zeile >= 1 and zeile <= PRO_SEITE and LIEDER[(seite - 1) * PRO_SEITE + zeile]
    if lied then return "lied", lied.schluessel end
    return nil
  elseif event == "monitor_touch" and ansicht == "visu" then
    for i = 1, #VISUALIZER do
      local fx, fy, breite = visuFeld(i)
      if x >= fx and x < fx + breite and y >= fy and y <= fy + 2 then return "visuwahl", i end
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
    if y <= 2 and x <= 11 then return "settings" end
    if y == 3 then return "lieder" end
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
  if befehl == "settings" or befehl == "reboot" or befehl == "boxen" or befehl == "tanz"
     or befehl == "speicher" then
    ansicht = befehl
  elseif befehl == "lagerseite" then lagerSeite = (lagerSeite - 1 + wert) % lagerSeiten() + 1
  elseif befehl == "lagerweg" then
    -- Nur Computer ohne Antwort lassen sich aus der Liste nehmen
    if lager[wert] and not lagerDa(lager[wert]) then
      lager[wert] = nil
      for name, eintrag in pairs(fern) do
        if eintrag.id == wert then fern[name] = nil end
      end
      lagerSichern()
      liederLaden()
    end
  elseif befehl == "bodenwahl" then
    if bodenDa() and wert >= 0 and wert <= #boden.muster then
      boden.wahl = wert  -- sofort anzeigen, der Boden bestaetigt es gleich
      rednet.broadcast(signiert({ typ = "muster", nr = wert }), "tanznetz")
    end
  elseif befehl == "neustart" then
    standSpeichern()
    stoppen()
    rednet.broadcast(signiert({ typ = "neustart" }), PROTOKOLL)  -- die Speicher starten mit neu
    os.reboot()
  elseif befehl == "visu" then ansicht = "visu"
  elseif befehl == "lieder" then
    ansicht = "lieder"
    seite = math.ceil(auswahl / PRO_SEITE)
  elseif befehl == "seite" then seite = (seite - 1 + wert) % seiten() + 1
  elseif befehl == "zufall" or befehl == "wdh" or befehl == "anwesend" then modusAendern(befehl)
  elseif befehl == "visuwahl" then
    visuWaehlen(wert)
    ansicht = "player"
  elseif befehl == "zurueck" then
    ansicht = ansicht == "settings" and "player" or "settings"
  elseif befehl == "box" and boxUmschalten(wert) then
    local box = aufstellung()[wert]
    -- Kurzer Ton, damit man hoert, welche Box das ist
    if still and boxAn(peripheral.getName(box)) then pcall(box.playNote, "pling", 1, 12) end
    return true
  end
  return false
end

local function settingsSeite(text, mitte, b, h)
  text(1, 1, (" "):rep(b), nil, LEISTE)
  mitte(1, "SETTINGS", colors.white, LEISTE)
  local lagerZahl, fehlen = #lagerListe(), select(2, lagerListe())
  local umkreis = modus.anwesend
  local felder = {
    { "Visualizer", VISUALIZER[visu].name, LEISTE },
    { "Boxen", #speakerListe() .. " von " .. #alleSpeaker(), LEISTE },
    { "Lieder", LIEDER[auswahl].titel, LEISTE },
    { "Tanzboden", bodenDa() and (boden.muster[boden.wahl] or "Automatisch") or "Fehlt",
      bodenDa() and LEISTE or colors.gray },
    { "Zufall", modus.zufall and "An" or "Aus", modus.zufall and colors.green or colors.gray },
    { "Wiederholen", modus.wdh:sub(1, 1):upper() .. modus.wdh:sub(2),
      modus.wdh ~= "aus" and colors.green or colors.gray },
    { "Nur wenn da", umkreis == 0 and "Aus" or not detectorFinden() and "Kein Sensor" or umkreis .. " Bloecke",
      umkreis == 0 and colors.gray or detectorFinden() and colors.green or colors.orange },
    { "Speicher", lagerZahl == 0 and "Fehlt" or fehlen > 0 and fehlen .. " aus!" or lagerZahl .. " an",
      fehlen > 0 and colors.red or lagerZahl == 0 and colors.gray or LEISTE, fehlen > 0 and colors.green },
    { "Reboot", "Neu starten", colors.red },
  }
  for i, f in ipairs(felder) do
    local x, y, breite = settingsFeld(i)
    text(x, y, f[1]:sub(1, breite), colors.white)
    pille(text, x, y + 1, breite, f[2], f[3], f[4] or nil)
  end
  text(1, 1, "< Zurueck ", colors.white, colors.gray)
end

local function rebootSeite(text, mitte, b, h)
  text(1, 1, (" "):rep(b), nil, LEISTE)
  mitte(1, "REBOOT", colors.white, LEISTE)
  mitte(5, "Musik, Speicher und Tanzboden neu starten?", colors.yellow)
  mitte(7, "Die Musik spielt danach weiter.", colors.lightGray)
  local breite = math.floor(b / 2) - 3
  pille(text, 3, 10, breite, "Ja", colors.red)
  pille(text, b - breite - 1, 10, breite, "Nein", colors.green)
end

-- Welche Lieder auf einem Speicher liegen, z.B. "Zombie 1, 2"
local function lagerInhalt(l)
  local lieder, namen = {}, {}
  for datei in pairs(l.dateien) do
    local lied, teil = zerlegen(datei)
    if lied then
      if not lieder[lied] then
        lieder[lied] = {}
        namen[#namen + 1] = lied
      end
      table.insert(lieder[lied], teil)
    end
  end
  table.sort(namen)
  for i, lied in ipairs(namen) do
    table.sort(lieder[lied])
    namen[i] = (BEKANNT[lied] and BEKANNT[lied].titel or lied:gsub("_", " ")) .. " " .. table.concat(lieder[lied], ", ")
  end
  return #namen > 0 and table.concat(namen, " | ") or "leer"
end

local function speicherSeite(text, mitte, b, h)
  text(1, 1, (" "):rep(b), nil, LEISTE)
  mitte(1, "SPEICHER", colors.white, LEISTE)
  lagerSeite = math.min(lagerSeite, lagerSeiten())
  local liste, fehlen = lagerListe()
  for zeile = 1, PRO_SEITE do
    local eintrag = liste[(lagerSeite - 1) * PRO_SEITE + zeile]
    if eintrag then
      local l, y, antwortet = eintrag.l, 1 + zeile * 2, lagerDa(eintrag.l)
      local farbe = antwortet and colors.green or colors.red
      local info = not antwortet and "keine Antwort"
        or l.frei and math.floor(l.frei / 1024) .. " KB frei" or "verbunden"
      text(2, y, (" "):rep(b - 2), nil, farbe)
      text(3, y, l.name:sub(1, b - #info - 6), colors.white, farbe)
      text(b - 1 - #info, y, info, colors.white, farbe)
      text(3, y + 1, (antwortet and lagerInhalt(l) or "Antippen = aus der Liste nehmen"):sub(1, b - 4),
        colors.lightGray)
    end
  end
  if #liste == 0 then mitte(6, "Kein Speicher-Computer gefunden", colors.orange) end
  if lagerSeiten() > 1 then
    text(2, h, "  < VOR.  ", colors.white, colors.gray)
    text(b - 10, h, "  WEIT. > ", colors.white, colors.gray)
  end
  mitte(h - 1, #liste - fehlen .. " von " .. #liste .. " verbunden", fehlen > 0 and colors.red or colors.lightGray)
  text(1, 1, "< Zurueck ", colors.white, colors.gray)
end

local function tanzSeite(text, mitte, b, h)
  text(1, 1, (" "):rep(b), nil, LEISTE)
  mitte(1, "TANZBODEN", colors.white, LEISTE)
  if bodenDa() then
    local anzahl = #boden.muster + 1
    for i = 1, anzahl do
      local x, y, breite = visuFeld(i, anzahl)
      local an = boden.wahl == i - 1
      local farbe = an and colors.green or colors.gray
      pille(text, x, y, breite, i - 1 .. ") " .. (boden.muster[i - 1] or "Automatisch"), farbe)
    end
  else
    mitte(6, "Kein Tanzboden gefunden", colors.orange)
    mitte(8, "Ist sein Computer an und verbunden?", colors.lightGray)
  end
  text(1, 1, "< Zurueck ", colors.white, colors.gray)
end

local function liederSeite(text, mitte, b, h)
  text(1, 1, (" "):rep(b), nil, LEISTE)
  mitte(1, "LIEDER  (" .. #LIEDER .. ")", colors.white, LEISTE)
  seite = math.min(seite, seiten())
  for zeile = 1, PRO_SEITE do
    local nr = (seite - 1) * PRO_SEITE + zeile
    local lied = LIEDER[nr]
    if lied then
      local y, ganz = 1 + zeile * 2, vollstaendig(lied)
      local info = ganz and zeit(laenge(lied)) or #dateien(lied) .. " von " .. lied.teile .. " Teilen"
      local farbe = nr == auswahl and colors.green or colors.gray
      text(2, y, (" "):rep(b - 2), nil, farbe)
      text(3, y, (zeile .. ") " .. lied.titel):sub(1, b - #info - 6), colors.white, farbe)
      text(b - 1 - #info, y, info, ganz and colors.white or colors.orange, farbe)
    end
  end
  if seiten() > 1 then
    text(2, h, "  < VOR.  ", colors.white, colors.gray)
    text(b - 10, h, "  WEIT. > ", colors.white, colors.gray)
    mitte(h - 1, "Seite " .. seite .. " von " .. seiten(), colors.lightGray)
  end
  text(1, 1, "< Zurueck ", colors.white, colors.gray)
end

local function visuSeite(text, mitte, b, h)
  text(1, 1, (" "):rep(b), nil, LEISTE)
  mitte(1, "VISUALIZER WAEHLEN", colors.white, LEISTE)
  for i, v in ipairs(VISUALIZER) do
    local x, y, breite = visuFeld(i)
    local farbe = i == visu and colors.green or colors.gray
    pille(text, x, y, breite, i .. ") " .. v.name, farbe)
  end
  text(1, 1, "< Zurueck ", colors.white, colors.gray)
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
    mitte(h - 2, "  Abbrechen  ", colors.white, colors.gray)
  else
    mitte(2, "BOXEN", colors.yellow)
    mitte(5, #speakerListe() .. " von " .. #alleSpeaker() .. " an", colors.white)
    mitte(7, "Feld antippen", colors.lightGray)
    mitte(8, "= ON oder OFF", colors.lightGray)
    mitte(h - 6, "  Zuordnen  ", colors.white, LEISTE)
    mitte(h - 2, "  Zurueck  ", colors.white, colors.gray)
  end
end

local function zeichnen(spielt)
  local mon = peripheral.find("monitor")
  if not mon then return end
  mon.setTextScale(1)
  designSetzen(mon)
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
    if ansicht == "visu" then visuSeite(text, mitte, b, h)
    elseif ansicht == "lieder" then liederSeite(text, mitte, b, h)
    elseif ansicht == "settings" then settingsSeite(text, mitte, b, h)
    elseif ansicht == "reboot" then rebootSeite(text, mitte, b, h)
    elseif ansicht == "tanz" then tanzSeite(text, mitte, b, h)
    elseif ansicht == "speicher" then speicherSeite(text, mitte, b, h)
    else boxenSeite(text, mitte, b, h) end
    win.setVisible(true)
    return
  end
  text(1, 1, (" "):rep(b), nil, LEISTE)
  text(1, 1, " Settings ", colors.white, colors.gray)
  mitte(1, pausiert and (autoPause and "NIEMAND DA" or "PAUSE") or spielt and "JETZT LAEUFT" or "MUSIK-PLAYER", colors.white, LEISTE)
  mitte(3, LIEDER[auswahl].titel, colors.yellow)

  local oben, platz = 5, h - 11
  if spielt then VISUALIZER[visu].zeichnen(text, oben, platz, b)
  else mitte(oben + math.floor(platz / 2), "Visualizer: " .. VISUALIZER[visu].name, colors.gray) end

  -- Fortschritt und Restzeit
  local pos = spielt and position() or 0
  local breite = b - 2
  local fertig = dauer > 0 and math.floor(breite * pos / dauer + 0.5) or 0
  text(2, h - 5, ("\140"):rep(fertig), colors.lightBlue)
  text(2 + fertig, h - 5, ("\140"):rep(breite - fertig), colors.gray)
  if spielt then
    local rest = "noch " .. zeit(math.ceil(dauer - pos))
    text(2, h - 4, zeit(pos) .. " / " .. zeit(dauer), colors.lightGray)
    text(b - #rest, h - 4, rest, colors.white)
  else
    if fehler then mitte(h - 4, fehler, colors.red)
    elseif vollstaendig() then mitte(h - 4, "Laenge " .. zeit(dauer), colors.lightGray)
    else
      mitte(h - 4, "Nur " .. #dateien() .. " von " .. LIEDER[auswahl].teile .. " Teilen gefunden",
        colors.orange)
    end
  end

  local mitteText = pausiert and "Weiter" or spielt and "Pause" or "Start"
  local namen = { "|<", "-" .. SPULEN .. "s", mitteText, "Stopp", "+" .. SPULEN .. "s", ">|" }
  for i, name in ipairs(namen) do
    local farbe = colors.gray
    if i == 3 then farbe = mitteText == "Pause" and colors.orange or colors.green
    elseif i == 4 and spielt then farbe = colors.red end
    pille(text, knopfX(i), h - 3, 7, name, farbe)
  end

  text(2, h, " - Leiser ", colors.white, LEISTE)
  text(b - KNOPF, h, " + Lauter ", colors.white, LEISTE)
  mitte(h, "Laut: " .. math.floor(STUFEN[stufe] * 100 + 0.5) .. "%", colors.white)
  win.setVisible(true)
end

-- Schickt dem Tanzboden, wie laut 8 Tonhoehen gerade sind
local tanzHoehen, tanzSpitze = {}, 0.01
local function tanzSenden(laeuft)
  if not rednet.isOpen() or not bodenDa() then return end
  if laeuft then
    local h, sp = hoehen, spitze  -- der Visualizer behaelt seine eigenen Werte
    hoehen, spitze = tanzHoehen, tanzSpitze
    balkenBerechnen(8)
    tanzHoehen, tanzSpitze = hoehen, spitze
    hoehen, spitze = h, sp
  end
  -- Direkt an die Tanzboeden, damit nicht jeder Computer 10-mal pro Sekunde aufwacht
  for id, zeit in pairs(boeden) do
    if os.clock() - zeit < 8 then rednet.send(id, { laeuft = laeuft, hoehen = tanzHoehen }, "tanznetz")
    else boeden[id] = nil end
  end
end

local function anzeigen()
  local fernZeit, standZeit = -100, -100
  while true do
    zeichnen(true)
    tanzSenden(startzeit ~= nil)
    if os.clock() - fernZeit >= 1 then
      fernSenden(true)
      fernZeit = os.clock()
    end
    if os.clock() - standZeit >= 5 then
      standSpeichern()
      standZeit = os.clock()
    end
    -- In der Pause bewegt sich nichts, da reicht ein Bild pro Sekunde und eins nach jedem Tipp
    local timer = os.startTimer(pausiert and 1 or 0.1)
    repeat
      local event, a = os.pullEvent()
    until event == "timer" and a == timer or event == "musik_zeichnen"
    os.cancelTimer(timer)
  end
end

-- Laeuft neben der Musik. Gibt es zurueck, wird die Musik angehalten.
local weiter = false  -- true = danach an der Stelle "beginn" weiterspielen
local function bedienen()
  while true do
    local event, a, x, y = os.pullEvent()
    if event == "rednet_message" and y == PROTOKOLL then speicherMerken(a, x) end
    local befehl, wert = eingabe(event, a, x, y)
    if befehl and pausiert then os.queueEvent("musik_zeichnen") end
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
      autoPause = false
      weiter = true
      break
    elseif befehl == "auto_aus" and not pausiert or befehl == "auto_an" and autoPause then
      beginn = pos
      pausiert = befehl == "auto_aus"
      autoPause = pausiert
      weiter = true
      break
    elseif befehl == "n" then
      naechstesLied(false)
      pausiert = false
      weiter = true
      break
    elseif befehl == "b" then
      -- Am Anfang zum vorigen Lied, sonst dieses Lied von vorn
      if pos < 3 then vorigesLied() else liedSetzen(auswahl) end
      pausiert = false
      weiter = true
      break
    elseif befehl == "lied" and liedWaehlen(wert) then
      ansicht = "player"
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
liederLaden()
-- Der Tanzboden startet mit neu, egal wodurch dieser Computer neu gestartet wurde
if rednet.isOpen() then rednet.broadcast(signiert({ typ = "neustart" }), "tanznetz") end

while true do
  beginn, startzeit, pausiert = 0, nil, false
  laengeBerechnen()
  tanzSenden(false)
  fernSenden(false)
  if ansicht == "zuordnen" then zuordnen() end
  zeichnen(false)
  kopf("MUSIK-PLAYER")
  print("PIN fuer die Fernbedienung: " .. pin)
  print("Lied: " .. LIEDER[auswahl].titel .. "  (" .. auswahl .. " von " .. #LIEDER .. ")")
  print("Teile: " .. #dateien() .. " von " .. LIEDER[auswahl].teile)
  print(#speakerListe() .. " von " .. #alleSpeaker() .. " Boxen an")
  print("")
  print("P = Start/Pause   S = Stopp")
  print("N = Naechstes     B = Voriges")
  print("Pfeil links/rechts = Spulen")
  print("E = Settings      L = Lieder")
  print("Z = Zufall        W = Wiederholen")
  print("X = Boxen         V = Visualizer")
  print("+ = Lauter      - = Leiser  (" .. math.floor(STUFEN[stufe] * 100 + 0.5) .. "%)")

  local warte = os.startTimer(2)  -- damit die Fernbedienung den Stand bekommt
  local event, a, x, y
  parallel.waitForAny(function() event, a, x, y = os.pullEvent() end, anwesenheit)
  os.cancelTimer(warte)
  local befehl, wert = eingabe(event, a, x, y)
  boxenBefehl(befehl, wert, true)
  if befehl == "zuordnen" then ansicht = "zuordnen" end
  local start = befehl == "start" or befehl == "auto_an"
  if befehl == "s" or befehl == "n" or befehl == "b" or befehl == "lied" or befehl == "start" then
    fortsetzen = nil  -- wer selbst etwas drueckt, will nicht das alte Lied
  end
  if befehl == "+" then lauter(1)
  elseif befehl == "-" then lauter(-1)
  elseif befehl == "s" then stoppen()
  elseif befehl == "n" then naechstesLied(false)
  elseif befehl == "b" then vorigesLied()
  elseif befehl == "lied" and liedWaehlen(wert) then
    ansicht = "player"
    start = true
  elseif event == "rednet_message" and y == PROTOKOLL then speicherMerken(a, x)
  elseif event == "redstone" then
    local an = redstone.getInput(REDSTONE)
    start = an and not warAn
    warAn = an
  end

  if fortsetzenPruefen() then start = true end

  if start and vollstaendig() and #speakerListe() > 0 then
    print("Spielt...")
    amSpielen = true
    repeat
      weiter, zuEnde = false, false
      startzeit, stuecke, hoehen, spitze = nil, {}, {}, 0.01
      if beginn == 0 then verlauf = {} end
      vorrat, allesGeladen, bereit, fehler = {}, false, {}, nil
      if pausiert then parallel.waitForAny(anzeigen, bedienen, anwesenheit)
      else parallel.waitForAny(abspielen, laden, anzeigen, bedienen, anwesenheit) end
      if zuEnde and not weiter then weiter = naechstesLied(true) end
      if not pausiert then autoPause = false end
    until not weiter or not vollstaendig()
    amSpielen, autoPause = false, false
    -- Bei einem Ausfall (Server faehrt herunter) bleibt der Stand erhalten
    if not fehler and fs.exists(STAND_DATEI) then fs.delete(STAND_DATEI) end
    stuecke = {}
    warAn = redstone.getInput(REDSTONE)
  end
end

-- HAUPTCOMPUTER (als startup.lua speichern)
-- Diese Liste gilt nur beim ersten Start. Danach steht sie in der Datei
-- "farmen_config" auf dem Computer und wird von Updates nicht ueberschrieben.
-- Am Computer 1 druecken, dann + fuer eine neue Farm oder E zum Bearbeiten
-- name: am besten hoechstens 8 Zeichen, jeder Name nur einmal
-- invertiert = true, wenn die Farm bei Redstone-Signal AUS geht
local FARMEN = {
  { name = "Farm 1", geraet = "redstone_relay_7", seite = "right" },
  { name = "Farm 2", geraet = "redstone_relay_7", seite = "left" },
  { name = "Farm 3", geraet = "redstone_relay_10", seite = "top" },
  { name = "Farm 4", geraet = "redstone_relay_8", seite = "right" },
  { name = "Farm 5", geraet = "redstone_relay_8", seite = "left" },
  { name = "Farm 6", geraet = "redstone_relay_10", seite = "bottom" },
  { name = "Farm 7", geraet = "redstone_relay_9", seite = "right" },
  { name = "Farm 8", geraet = "redstone_relay_9", seite = "left" },
  { name = "Farm 9", geraet = "redstone_relay_11", seite = "bottom" },
}
local DETECTOR_ID = nil  -- optional: nur diesem Computer vertrauen, z.B. 3
-- =========================

local CONFIG = "farmen_config"
if fs.exists(CONFIG) then
  local f = fs.open(CONFIG, "r")
  FARMEN = textutils.unserialize(f.readAll())
  f.close()
  if type(FARMEN) ~= "table" then error("Tippfehler in der Datei " .. CONFIG, 0) end
else
  local f = fs.open(CONFIG, "w")
  f.write(textutils.serialize(FARMEN))
  f.close()
end

local PROTOKOLL = "farmnetz"
local DATEI = "farmen_status"
local TIMEOUT = 3      -- Sekunden ohne Meldung, bis der Detector als weg gilt
local STARTZEIT = 10   -- so lange nach dem Start auf den Detector warten

peripheral.find("modem", rednet.open)

local startzeit = os.clock()
local seite = "start"
local status, geraetOk = {}, {}
local detector = { aktiv = false, online = {}, letzte = nil }
local meldung, meldungBis = "", 0
local eingabe = nil       -- "neu" oder "bearbeiten", solange am Computer etwas eingetragen wird
local amComputer = false  -- true, waehrend der Computer-Bildschirm gezeichnet wird

-- Schutz durch das gemeinsame Passwort. "bomber" kommt vom Updater, ohne Passwort gilt alles als echt
local function signiert(n) return bomber and bomber.unterschreiben(n) or n end
local function echt(n) return not bomber or (bomber.pruefen(n)) end

-- ---------- Farmen ----------
local function laden()
  if not fs.exists(DATEI) then return end
  local f = fs.open(DATEI, "r")
  local daten = textutils.unserialize(f.readAll())
  f.close()
  if type(daten) == "table" then status = daten end
end

local function anwenden()
  for i, farm in ipairs(FARMEN) do
    local signal = status[farm.name] == true
    if farm.invertiert then signal = not signal end
    if farm.geraet == "computer" then
      redstone.setOutput(farm.seite, signal)
      geraetOk[i] = true
    else
      geraetOk[i] = peripheral.isPresent(farm.geraet)
        and (pcall(peripheral.call, farm.geraet, "setOutput", farm.seite, signal))
    end
  end
end

local function uebernehmen()
  local f = fs.open(DATEI, "w")
  f.write(textutils.serialize(status))
  f.close()
  anwenden()
end

local function anzahlAn()
  local n = 0
  for _, farm in ipairs(FARMEN) do
    if status[farm.name] then n = n + 1 end
  end
  return n
end

-- ---------- Sperre durch den Detector ----------
local function verbunden()
  return detector.letzte ~= nil and os.clock() - detector.letzte < TIMEOUT
end

-- nil = Farmen duerfen an, sonst der Grund fuer die Sperre
local function sperrgrund()
  if not verbunden() then return "Detector fehlt" end
  if not detector.aktiv then return "Detector ist aus" end
  if #detector.online == 0 then return "Spieler offline" end
  return nil
end

local function melden(text)
  meldung, meldungBis = text, os.clock() + 4
end

local function sperrePruefen()
  local grund = sperrgrund()
  if not grund or anzahlAn() == 0 then return end
  -- Nach dem Start kurz warten, bis sich der Detector gemeldet hat
  if detector.letzte == nil and os.clock() - startzeit < STARTZEIT then return end
  status = {}
  uebernehmen()
  melden("Alle aus: " .. grund)
end

local function farmSchalten(i)
  local farm = FARMEN[i]
  if not status[farm.name] then
    local grund = sperrgrund()
    if grund then return melden("Gesperrt: " .. grund) end
  end
  status[farm.name] = not status[farm.name]
  uebernehmen()
end

local function alleSchalten(an)
  if an then
    local grund = sperrgrund()
    if grund then return melden("Gesperrt: " .. grund) end
  end
  for _, farm in ipairs(FARMEN) do status[farm.name] = an end
  uebernehmen()
end

local function detectorSchalten()
  if not verbunden() then return melden("Detector fehlt") end
  rednet.broadcast(signiert({ typ = "schalten", aktiv = not detector.aktiv }), PROTOKOLL)
end

-- ---------- Oberflaeche ----------
local knoepfe = {}  -- pro Bildschirm eine Liste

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

local function mitte(win, x, y, breite, text)
  text = text:sub(1, breite)
  win.setCursorPos(x + math.floor((breite - #text) / 2), y)
  win.write(text)
end

local function flaeche(win, x, y, b, h, farbe)
  win.setBackgroundColor(farbe)
  for zeile = y, y + h - 1 do
    win.setCursorPos(x, zeile)
    win.write((" "):rep(b))
  end
end

local function knopf(win, liste, k)
  flaeche(win, k.x, k.y, k.b, k.h, k.farbe)
  win.setTextColor(colors.white)
  local y = k.y + math.floor((k.h - (k.text2 and 2 or 1)) / 2)
  mitte(win, k.x, y, k.b, k.text)
  if k.text2 and k.h > 1 then mitte(win, k.x, y + 1, k.b, k.text2) end
  liste[#liste + 1] = k
end

-- Ueberschrift mit schlankem Knopf darunter, zusammen 4 Zeilen hoch
local function kachel(win, liste, k)
  local function text(x, y, inhalt, farbe, hinter)
    win.setCursorPos(x, y)
    win.setTextColor(farbe)
    win.setBackgroundColor(hinter)
    win.write(inhalt)
  end
  text(k.x, k.y, k.titel:sub(1, k.platz or k.b), colors.white, colors.black)
  pille(text, k.x, k.y + 1, k.b, k.text, k.farbe)
  k.h = 4
  liste[#liste + 1] = k
end

local function zurueckKnopf(win, liste)
  knopf(win, liste, { x = 1, y = 1, b = 9, h = 1, text = "< Zurueck", farbe = colors.gray,
    taste = "z", aktion = function() seite = "start" end })
end

local function detectorText()
  if not verbunden() then return "Keine Verbindung" end
  if not detector.aktiv then return "Deaktiviert" end
  if #detector.online == 0 then return "Aktiv - offline" end
  return "Aktiv - online"
end

local seiten = {}

function seiten.start(win, liste, b, h)
  mitte(win, 1, 1, b, "HAUPTSYSTEM")
  kachel(win, liste, { x = 3, y = 4, b = b - 4, titel = "Farmen",
    text = anzahlAn() .. " von " .. #FARMEN .. " an", farbe = colors.green,
    taste = "1", aktion = function() seite = "farmen" end })
  kachel(win, liste, { x = 3, y = 11, b = b - 4, titel = "Player Detector",
    text = detectorText(), farbe = sperrgrund() and colors.red or colors.green,
    taste = "2", aktion = function() seite = "detector" end })
end

function seiten.farmen(win, liste, b, h)
  mitte(win, 10, 1, amComputer and b - 31 or b - 9, "FARMEN")
  zurueckKnopf(win, liste)
  local gesperrt = sperrgrund() ~= nil
  local reihen = math.ceil(#FARMEN / 3)
  local kb = math.floor((b - 8) / 3)  -- 2 Rand auf jeder Seite, 2 zwischen den Spalten
  local links = math.floor((b - kb * 3 - 4) / 2) + 1
  local kh = math.max(1, math.floor((h - 2) / reihen) - 1)
  local gross = 2 + reihen * 4 <= h - 1   -- Platz fuer die schlanken Knoepfe mit Ueberschrift
  local luftig = 2 + reihen * 4 <= h - 4  -- auch die unteren Knoepfe passen schlank darunter
  for i, farm in ipairs(FARMEN) do
    local text, farbe = "Aus", colors.red
    if not geraetOk[i] then text, farbe = "Fehlt", colors.orange
    elseif status[farm.name] then text, farbe = "An", colors.green
    elseif gesperrt then text, farbe = "Zu", colors.gray end
    local x = links + ((i - 1) % 3) * (kb + 2)
    local aktion = function() farmSchalten(i) end
    local zeichen = i < 10 and tostring(i) or i == 10 and "0" or nil
    if gross then
      kachel(win, liste, { x = x, y = 3 + math.floor((i - 1) / 3) * 4, b = kb, platz = kb + 1, titel = farm.name,
        text = text, farbe = farbe, taste = zeichen, aktion = aktion })
    else  -- bei sehr vielen Farmen kompakter
      knopf(win, liste, { x = x, y = 3 + math.floor((i - 1) / 3) * (kh + 1), b = kb, h = kh,
        text = farm.name, text2 = text, farbe = farbe, taste = zeichen, aktion = aktion })
    end
  end
  -- Zwei gleich breite Knoepfe unten, buendig mit den Spalten darueber
  local gesamt = kb * 3 + 4
  local halb = math.floor((gesamt - 3) / 2)
  local function unten(x, text, farbe, taste, an)
    local k = { x = x, y = h - 4, b = halb, titel = "", text = text, farbe = farbe,
      taste = taste, aktion = function() alleSchalten(an) end }
    if luftig then return kachel(win, liste, k) end
    k.y, k.h = h, 1
    knopf(win, liste, k)
  end
  unten(links, "Alle an", gesperrt and colors.gray or colors.green, "a", true)
  unten(links + gesamt - halb, "Alle aus", colors.red, "n", false)
  if amComputer then
    knopf(win, liste, { x = b - 8, y = 1, b = 9, h = 1, text = "+ Farm", farbe = colors.gray,
      taste = "+", aktion = function() eingabe = "neu" end })
    knopf(win, liste, { x = b - 21, y = 1, b = 12, h = 1, text = "Bearbeiten", farbe = colors.gray,
      taste = "e", aktion = function() eingabe = "bearbeiten" end })
  end
end

function seiten.detector(win, liste, b, h)
  mitte(win, 10, 1, b - 9, "PLAYER DETECTOR")
  zurueckKnopf(win, liste)
  local function zeile(y, name, wert, gut)
    win.setBackgroundColor(colors.black)
    win.setCursorPos(3, y)
    win.setTextColor(colors.lightGray)
    win.write(name)
    win.setCursorPos(14, y)
    win.setTextColor(gut and colors.lime or colors.red)
    win.write(wert:sub(1, b - 14))
  end
  local da = verbunden()
  local an, jemand = da and detector.aktiv, da and #detector.online > 0
  zeile(4, "Funk", da and "verbunden" or "getrennt", da)
  zeile(5, "Detector", an and "aktiv" or "aus", an)
  zeile(6, "Spieler", jemand and table.concat(detector.online, ", ") or "offline", jemand)
  local frei = sperrgrund() == nil
  zeile(7, "Farmen", frei and "freigegeben" or "gesperrt", frei)
  zeile(8, "Computer", da and "ID " .. detector.id or "keiner", da)
  kachel(win, liste, { x = 3, y = 11, b = b - 4, titel = an and "Schaltet Farmen mit aus" or "Detector",
    text = an and "Deaktivieren" or "Aktivieren",
    farbe = not da and colors.gray or an and colors.red or colors.green,
    taste = "d", aktion = detectorSchalten })
end

local function zeichnenAuf(ziel, name)
  designSetzen(ziel)
  local b, h = ziel.getSize()
  local win = window.create(ziel, 1, 1, b, h, false)
  local liste = {}
  flaeche(win, 1, 1, b, h, colors.black)
  flaeche(win, 1, 1, b, 1, colors.blue)
  win.setTextColor(colors.white)
  seiten[seite](win, liste, b, h)
  if os.clock() < meldungBis then
    win.setBackgroundColor(colors.black)
    win.setTextColor(colors.yellow)
    mitte(win, 1, h, b, meldung)
  end
  knoepfe[name] = liste
  win.setVisible(true)
end

local function zeichnen()
  knoepfe = {}
  if not eingabe then
    amComputer = true
    zeichnenAuf(term.current(), "terminal")
    amComputer = false
  end
  local mon = peripheral.find("monitor")
  if mon then
    mon.setTextScale(1)
    zeichnenAuf(mon, peripheral.getName(mon))
  end
end

local function klick(name, x, y)
  for _, k in ipairs(knoepfe[name] or {}) do
    if x >= k.x and x < k.x + k.b and y >= k.y and y < k.y + k.h then
      return k.aktion()
    end
  end
end

local function taste(zeichen)
  for _, k in ipairs(knoepfe.terminal or {}) do
    if k.taste == zeichen then return k.aktion() end
  end
end

-- Meldet dem Info-Computer, welche Farmen laufen
local function infoSenden()
  local an = {}
  for _, farm in ipairs(FARMEN) do
    if status[farm.name] then an[#an + 1] = farm.name end
  end
  local liste = {}  -- alles, was die Infozentrale fuer ihre Farmen-Seite braucht
  for i, farm in ipairs(FARMEN) do
    liste[i] = { name = farm.name, an = status[farm.name] == true, ok = geraetOk[i] ~= false }
  end
  rednet.broadcast({ typ = "farmen", an = an, gesamt = #FARMEN, liste = liste, sperre = sperrgrund(),
    detector = { da = verbunden(), aktiv = detector.aktiv } }, PROTOKOLL)
end

-- Befehle von der Infozentrale. Es gelten dieselben Sperren wie hier am Monitor
local function fernBefehl(n)
  if n.befehl == "alle" then alleSchalten(n.an == true)
  elseif n.befehl == "detector" then
    if detector.aktiv ~= (n.an == true) then detectorSchalten() end
  elseif n.befehl == "farm" then
    for i, farm in ipairs(FARMEN) do
      if farm.name == n.name and (status[farm.name] == true) ~= (n.an == true) then farmSchalten(i) end
    end
  end
  infoSenden()
end

-- ---------- Farmen eintragen und bearbeiten ----------
local SEITEN = { "top", "bottom", "left", "right", "front", "back" }
local SEITEN_DEUTSCH = { "oben", "unten", "links", "rechts", "vorne", "hinten" }

local function dialogKopf(titel)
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

-- Fragt nach einer Zahl von 1 bis hoechstens, leer = abbrechen
local function zahlFragen(frage, hoechstens, erlaubt)
  while true do
    write(frage)
    local text = read()
    if text == "" then return nil end
    local nr = tonumber(text)
    if nr and nr % 1 == 0 and nr >= 1 and nr <= hoechstens then
      if not erlaubt or erlaubt(nr) then return nr end
      print("Schon belegt, bitte eine andere.")
    else
      print("Bitte eine Zahl von 1 bis " .. hoechstens .. ".")
    end
  end
end

local function configSichern()
  local f = fs.open(CONFIG, "w")
  f.write(textutils.serialize(FARMEN))
  f.close()
end

-- Schaltet den Ausgang einer Farm aus, bevor sie geloescht oder umgesteckt wird
local function ausgangAus(farm)
  local signal = farm.invertiert == true
  if farm.geraet == "computer" then redstone.setOutput(farm.seite, signal)
  else pcall(peripheral.call, farm.geraet, "setOutput", farm.seite, signal) end
end

-- eigene = die Farm, die gerade bearbeitet wird, sie darf ihren Namen und Platz behalten
local function nameFragen(frage, eigene)
  while true do
    write(frage)
    local name = read():gsub("^%s+", ""):gsub("%s+$", ""):sub(1, 8)
    if name == "" then return nil end
    local doppelt = false
    for _, farm in ipairs(FARMEN) do
      if farm ~= eigene and farm.name:lower() == name:lower() then doppelt = true end
    end
    if not doppelt then return name end
    print("Den Namen gibt es schon.")
  end
end

-- Gibt Relay und Seite zurueck oder nil
local function anschlussFragen(eigene)
  local relays = {}
  for _, name in ipairs(peripheral.getNames()) do
    if peripheral.getType(name) == "redstone_relay" then relays[#relays + 1] = name end
  end
  table.sort(relays, function(a, b)
    return (tonumber(a:match("%d+$")) or 0) < (tonumber(b:match("%d+$")) or 0)
  end)
  if #relays == 0 then
    print("Kein Redstone Relay gefunden.")
    print("Modem am Relay mit Rechtsklick einschalten.")
    sleep(4)
    return nil
  end

  -- Welche andere Farm schon an einem Ausgang haengt
  local function belegt(geraet, seite)
    for _, farm in ipairs(FARMEN) do
      if farm ~= eigene and farm.geraet == geraet and farm.seite == seite then return farm.name end
    end
  end

  print("")
  for i, relay in ipairs(relays) do
    local benutzt = 0
    for _, seite in ipairs(SEITEN) do
      if belegt(relay, seite) then benutzt = benutzt + 1 end
    end
    print(i .. ") " .. relay .. "  (" .. benutzt .. " belegt)")
  end
  local nr = zahlFragen("Relay Nummer: ", #relays)
  if not nr then return nil end
  local geraet = relays[nr]

  print("")
  for i, seite in ipairs(SEITEN) do
    local farm = belegt(geraet, seite)
    print(i .. ") " .. SEITEN_DEUTSCH[i] .. (farm and "  belegt: " .. farm or ""))
  end
  local s = zahlFragen("Seite Nummer: ", #SEITEN, function(n) return not belegt(geraet, SEITEN[n]) end)
  if not s then return nil end
  return geraet, SEITEN[s]
end

local function farmEintragen()
  dialogKopf("NEUE FARM   (leer lassen = abbrechen)")
  local name = nameFragen("Name (z.B. Farm " .. #FARMEN + 1 .. "): ")
  if not name then return end
  local geraet, ausgang = anschlussFragen()
  if not geraet then return end
  FARMEN[#FARMEN + 1] = { name = name, geraet = geraet, seite = ausgang }
  configSichern()
  status[name] = nil  -- eine neue Farm ist immer erst einmal aus
  uebernehmen()
  melden(name .. " ist eingetragen")
end

local function platzVon(farm)
  for i, f in ipairs(FARMEN) do
    if f == farm then return i end
  end
end

local function farmBearbeiten()
  dialogKopf("FARM BEARBEITEN   (leer lassen = zurueck)")
  if #FARMEN == 0 then
    print("Es ist noch keine Farm eingetragen.")
    sleep(3)
    return
  end
  for i = 1, #FARMEN, 2 do  -- zwei pro Zeile, damit auch viele auf den Bildschirm passen
    local links = i .. ") " .. FARMEN[i].name
    local rechts = FARMEN[i + 1] and i + 1 .. ") " .. FARMEN[i + 1].name or ""
    print(links .. (" "):rep(math.max(2, 20 - #links)) .. rechts)
  end
  print("")
  local nr = zahlFragen("Nummer der Farm: ", #FARMEN)
  if not nr then return end
  local farm = FARMEN[nr]

  while true do
    local ausgang = farm.seite
    for i, seite in ipairs(SEITEN) do
      if seite == farm.seite then ausgang = SEITEN_DEUTSCH[i] end
    end
    dialogKopf("FARM BEARBEITEN   (leer lassen = fertig)")
    print("1) Name:       " .. farm.name)
    print("2) Anschluss:  " .. farm.geraet .. ", " .. ausgang)
    print("3) Umgekehrt:  " .. (farm.invertiert and "Ja (Signal = Farm aus)" or "Nein (Signal = Farm an)"))
    print("4) Platz:      " .. platzVon(farm) .. " von " .. #FARMEN)
    print("5) Loeschen")
    print("")
    local wahl = zahlFragen("Was aendern? ", 5)
    if not wahl then return end

    if wahl == 1 then
      local neu = nameFragen("Neuer Name: ", farm)
      if neu then
        local an = status[farm.name]
        status[farm.name] = nil
        farm.name = neu
        status[neu] = an  -- sie laeuft unter dem neuen Namen weiter
      end
    elseif wahl == 2 then
      local geraet, neueSeite = anschlussFragen(farm)
      if geraet then
        ausgangAus(farm)
        status[farm.name] = nil  -- am neuen Anschluss ist sie erst einmal aus
        farm.geraet, farm.seite = geraet, neueSeite
      end
    elseif wahl == 3 then
      status[farm.name] = nil
      farm.invertiert = not farm.invertiert or nil
    elseif wahl == 4 then
      local platz = zahlFragen("Neuer Platz (1 bis " .. #FARMEN .. "): ", #FARMEN)
      if platz then
        table.remove(FARMEN, platzVon(farm))
        table.insert(FARMEN, platz, farm)
      end
    else
      write("Wirklich loeschen? JA eintippen: ")
      if read():lower() == "ja" then
        ausgangAus(farm)
        table.remove(FARMEN, platzVon(farm))
        status[farm.name] = nil
        configSichern()
        uebernehmen()
        melden(farm.name .. " ist geloescht")
        return
      end
    end
    configSichern()
    uebernehmen()
  end
end

-- ---------- Hauptschleife ----------
laden()
anwenden()
zeichnen()
local timer = os.startTimer(1)
local runden = 0

local function hauptschleife()
  while true do
    local event, a, x, y = os.pullEvent()
    if event == "timer" and a == timer then
      timer = os.startTimer(1)
      runden = runden + 1
      sperrePruefen()
      if runden % 5 == 0 then anwenden() end
      infoSenden()
      zeichnen()
    elseif event == "rednet_message" then
      -- a = Absender, x = Nachricht, y = Protokoll
      if y == PROTOKOLL and type(x) == "table" and x.typ == "status"
         and type(x.online) == "table" and (not DETECTOR_ID or a == DETECTOR_ID) and echt(x) then
        detector = { aktiv = x.aktiv == true, online = x.online, letzte = os.clock(), id = a }
        sperrePruefen()
        zeichnen()
      elseif y == PROTOKOLL and type(x) == "table" and x.typ == "farmbefehl" and echt(x) then
        fernBefehl(x)
        zeichnen()
      end
    elseif event == "monitor_touch" then
      klick(a, x, y)
      zeichnen()
    elseif event == "mouse_click" then
      klick("terminal", x, y)
      zeichnen()
    elseif event == "char" then
      taste(a)
      zeichnen()
    end
  end
end

-- Laeuft neben der Hauptschleife, damit die Sperre auch waehrend der Eingabe gilt
local function eingabeSchleife()
  while true do
    os.pullEvent()
    if eingabe then
      if eingabe == "neu" then farmEintragen() else farmBearbeiten() end
      eingabe = nil
      zeichnen()
    end
  end
end

parallel.waitForAny(hauptschleife, eingabeSchleife)

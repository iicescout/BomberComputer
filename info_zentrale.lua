-- INFO-COMPUTER mit Monitor 7 breit x 3 hoch (als startup.lua speichern)
-- ===== HIER ANPASSEN =====
local HAUPT_ID = nil  -- optional: nur diesem Hauptcomputer vertrauen, z.B. 2
local EINHEIT = "FE"  -- oder "RF" oder "OP", ist alles dasselbe
-- =========================

local PROTOKOLL = "farmnetz"
local REAKTOR_PROTOKOLL = "reaktornetz"
local TIMEOUT = 3
local REAKTOR_TIMEOUT = 6
local PROJEKT = "iicescout/BomberComputer"
-- Diese Scripts erscheinen nicht unter "Seiten", updaten geht trotzdem
local AUSGEBLENDET = { ice_os = true, bomber_os = true, schild_monitor = true, player_detector = true, fusionreactor_mekanism = true }

peripheral.find("modem", rednet.open)
if not rednet.isOpen() then error("Kein Modem gefunden!", 0) end

local farmen = { an = {}, gesamt = 0, letzte = nil }
local speicher = nil
local funk = { wert = nil, letzte = 0 }  -- Speicherwerte vom Speicher-Computer
local reaktoren = {}  -- Computer-ID -> { wert, name, letzte }

-- ---------- Daten holen ----------
local function speicherLesen()
  for _, p in ipairs({ peripheral.find("draconic_rf_storage") }) do
    local ok, wert = pcall(function()
      local w = { voll = p.getEnergyStored(), max = p.getMaxEnergyStored(),
                  fluss = p.getTransferPerTick() }
      if p.getInputPerTick and p.getOutputPerTick then
        w.rein, w.raus = p.getInputPerTick(), p.getOutputPerTick()
      end
      return w
    end)
    if ok then return wert end
  end
  return nil
end

-- ---------- Text ----------
local EINHEITEN = { { 1e18, " Exa" }, { 1e15, " Peta" }, { 1e12, " Tera" },
                    { 1e9, " Giga" }, { 1e6, " M" }, { 1e3, " k" } }

local function zahl(n)
  for _, e in ipairs(EINHEITEN) do
    if math.abs(n) >= e[1] then
      return (string.format("%.2f", n / e[1]):gsub("%.", ",")) .. e[2]
    end
  end
  return string.format("%d", math.floor(n))
end

local function dauer(sekunden)
  local minuten = math.floor(sekunden / 60)
  if minuten < 1 then return "unter 1 Min" end
  if minuten < 60 then return minuten .. " Min" end
  local stunden = math.floor(minuten / 60)
  if stunden < 48 then return stunden .. " Std " .. minuten % 60 .. " Min" end
  return math.floor(stunden / 24) .. " Tage"
end

-- ---------- Zeichnen ----------
-- Ruhigere Farben, nur auf diesem Monitor
local FARBEN = {
  [colors.black] = 0x12151C, [colors.gray] = 0x39414F, [colors.lightGray] = 0x96A0B0,
  [colors.white] = 0xF2F4F8, [colors.green] = 0x3B9B68, [colors.lime] = 0x6FD49A,
  [colors.red] = 0xB8475A, [colors.orange] = 0xE8A15A, [colors.yellow] = 0xEBCB7A,
  [colors.blue] = 0x33557F, [colors.lightBlue] = 0x86B9EA,
}

local function text(win, x, y, inhalt, farbe)
  win.setCursorPos(x, y)
  win.setBackgroundColor(colors.black)
  win.setTextColor(farbe or colors.white)
  win.write(inhalt)
end

-- Ueberschrift mit feiner Linie darunter
local function ueberschrift(win, x, breite, inhalt, y)
  y = y or 3
  text(win, x, y, inhalt, colors.yellow)
  text(win, x, y + 1, ("\140"):rep(breite), colors.gray)
end

-- In Ordnung = Verbindung da, keine Notabschaltung und keine Gefahr.
-- Ein von Hand ausgeschalteter Reaktor ist auch in Ordnung.
local function reaktorOk(r)
  local w = r.wert
  if os.clock() - r.letzte >= REAKTOR_TIMEOUT then return false end
  return not w.fehler and not w.notaus and not w.gesperrt
    and type(w.temp) == "number" and w.temp < 1200
end

-- Zeile fuer die Checklist: Name, Ergebnis, Farbe. Bei mehreren Reaktoren mit Namen
local function reaktorZeile()
  local anzahl, schlecht = 0, {}
  for _, r in pairs(reaktoren) do
    anzahl = anzahl + 1
    if not reaktorOk(r) then schlecht[#schlecht + 1] = r.name end
  end
  local name = anzahl > 1 and anzahl .. " Reactors" or "Fission Reactor"
  if anzahl > 0 and #schlecht == 0 then return name, "I.O", colors.lime end
  if anzahl > 1 then name = #schlecht == 1 and schlecht[1] or #schlecht .. " Reactors" end
  return name, "n.i.o", colors.red
end

-- Schutz durch die Netzwerk-Adresse. "bomber" kommt vom Updater, ohne Adresse gilt alles als echt
local function signiert(n) return bomber and bomber.unterschreiben(n) or n end
local function echt(n) return not bomber or (bomber.pruefen(n)) end

-- ---------- Computer und Scripts aus dem GitHub-Projekt ----------
local FUNK = "bombernetz"
local NUR_VON_HAND = { fissionreactor_mekansim = true }  -- sonst fehlt kurz die Notabschaltung
local COMPUTER_DATEI, LISTE_DATEI = "info_computer", "info_scripts"

local function dateiLesen(name)
  if not fs.exists(name) then return nil end
  local f = fs.open(name, "r")
  local inhalt = f.readAll()
  f.close()
  return inhalt
end

local function dateiSchreiben(name, inhalt)
  local f = fs.open(name, "w")
  f.write(inhalt)
  f.close()
end

local function pruefsumme(inhalt)
  local a, b = 1, 0
  for i = 1, #inhalt do
    a = (a + inhalt:byte(i)) % 65521
    b = (b + a) % 65521
  end
  return b * 65536 + a
end

-- Alle Computer, die sich je gemeldet haben: ID -> { script, name, summe, letzte }
local computer = {}
for zeile in (dateiLesen(COMPUTER_DATEI) or ""):gmatch("[^\n]+") do
  local id, script, name = zeile:match("^(%d+) (%S+) ?(.*)$")
  if id then computer[tonumber(id)] = { script = script, name = name ~= "" and name or nil } end
end

local function computerSichern()
  local zeilen = {}
  for id, c in pairs(computer) do zeilen[#zeilen + 1] = id .. " " .. c.script .. " " .. (c.name or "") end
  dateiSchreiben(COMPUTER_DATEI, table.concat(zeilen, "\n"))
end

local function computerMerken(n)
  if type(n.id) ~= "number" or type(n.script) ~= "string" or not n.script:find("^[%w_%-]+$") then return end
  local name = type(n.name) == "string" and n.name:gsub("%c", " ") or nil
  local alt = computer[n.id]
  -- Mit IceOS laufen auf einem Computer mehrere Scripts
  local extra = {}
  for _, e in ipairs(type(n.extra) == "table" and n.extra or {}) do
    if type(e) == "table" and type(e.script) == "string" then
      extra[#extra + 1] = { script = e.script, name = name, summe = e.summe, letzte = os.clock(), fremd = n.fremd }
    end
  end
  computer[n.id] = { script = n.script, name = name, summe = n.summe, letzte = os.clock(), fremd = n.fremd,
    extra = extra }
  if not alt or alt.script ~= n.script or alt.name ~= name then computerSichern() end
end

-- Der Musik-Computer kennt seine Speicher am Kabel, auch wenn sie sich hier nicht selbst melden
local function speicherVomMusikComputer(liste)
  for _, s in ipairs(liste) do
    local c = type(s) == "table" and type(s.id) == "number" and computer[s.id]
    if c == nil or c and (c.vonMusik or not c.letzte or os.clock() - c.letzte >= 16) then
      if s.an or c == nil then
        computerMerken({ id = s.id, script = "musik_speicher", name = s.name })
        computer[s.id].vonMusik = true
        if not s.an then computer[s.id].letzte = nil end
      end
    end
  end
end

local function laeuft(c) return c.letzte ~= nil and os.clock() - c.letzte < 16 end

local scripts = {}   -- Namen aus liste.txt
local summen = {}    -- Script -> Pruefsumme der neuesten Version
local stand = nil    -- Nummer der neuesten Version
local versucht = false  -- true nach der ersten Abfrage bei GitHub
local neues = {}     -- Zeilen aus NEUES.txt, das Neueste oben
local function listeLesen(text)
  local neu = {}
  for name in text:gmatch("[%w_%-]+") do
    if not AUSGEBLENDET[name] then neu[#neu + 1] = name end
  end
  if #neu > 0 then scripts = neu end
end
listeLesen(dateiLesen(LISTE_DATEI) or "")

local function holen(adresse, kopf)
  if not http then return nil end
  local antwort = http.get(adresse, kopf)
  if not antwort then return nil end
  local inhalt = antwort.readAll():gsub("\r\n", "\n")
  antwort.close()
  return inhalt
end

-- Schaut nach, ob es im Projekt etwas Neues gibt: alle 15 Sekunden, bei offenen Seiten alle 5
local seitenOffen = false

local function neuesteVersion()
  -- Dieselbe Abfrage, die auch git benutzt: ohne Limit und immer aktuell
  local antwort = holen("https://github.com/" .. PROJEKT .. "/info/refs?service=git-upload-pack")
  local nummer = antwort and antwort:match("(%x+) refs/heads/main")
  return nummer and #nummer >= 40 and nummer:sub(-40) or nil
end

-- Laedt Liste und Scripts dieser Version, true = alles da
local function versionLaden(nummer)
  local roh = "https://raw.githubusercontent.com/" .. PROJEKT .. "/" .. (nummer or "main") .. "/"
  local liste = holen(roh .. "liste.txt")
  if not liste then return false end
  listeLesen(liste)
  dateiSchreiben(LISTE_DATEI, liste)
  local text = holen(roh .. "NEUES.txt")
  if text then
    neues = {}
    for zeile in (text .. "\n"):gmatch("(.-)\n") do neues[#neues + 1] = zeile:gsub("[^ -~]", "?") end
  end
  if not nummer then return false end

  local neu, alles, aufgaben = {}, true, {}
  for name in liste:gmatch("[%w_%-]+") do
    aufgaben[#aufgaben + 1] = function()
      local inhalt = holen(roh .. name .. ".lua")
      if inhalt then neu[name] = pruefsumme(inhalt) else alles = false end
    end
  end
  for i = 1, #aufgaben, 8 do  -- hoechstens 8 Downloads gleichzeitig
    parallel.waitForAll(table.unpack(aufgaben, i, math.min(i + 7, #aufgaben)))
  end
  summen = neu
  return alles
end

local function projektPruefen()
  while true do
    local nummer = neuesteVersion()
    local ok = nummer ~= nil
    if nummer ~= stand or #scripts == 0 then
      ok = versionLaden(nummer)
      if ok then stand = nummer end  -- sonst spaeter noch einmal
      os.queueEvent("info_zeichnen")
    end
    if not versucht then
      versucht = true
      os.queueEvent("info_zeichnen")
    end
    -- Nach einem Fehler laenger warten, damit GitHub nicht mit Anfragen ueberhaeuft wird
    local timer = os.startTimer(not ok and 60 or seitenOffen and 5 or 15)
    repeat
      local event, a = os.pullEvent()
    until event == "timer" and a == timer or event == "info_pruefen" and ok
    os.cancelTimer(timer)
  end
end

local function veraltet(c)
  return laeuft(c) and c.summe ~= nil and summen[c.script] ~= nil and c.summe ~= summen[c.script]
end

-- true, wenn auf diesem Computer irgendein Script veraltet ist
local function etwasVeraltet(c)
  for _, e in ipairs(c.extra or {}) do
    if veraltet(e) then return true end
  end
  return veraltet(c)
end

-- Alle Computer mit diesem Script, nach Namen sortiert
local function computerMit(script)
  local liste, an, alt = {}, 0, 0
  for id, haupt in pairs(computer) do
    for _, c in ipairs({ haupt, table.unpack(haupt.extra or {}) }) do
      if c.script == script then
        liste[#liste + 1] = { id = id, c = c, titel = c.name or "Computer " .. id }
        if laeuft(c) then an = an + 1 end
        if veraltet(c) then alt = alt + 1 end
      end
    end
  end
  table.sort(liste, function(a, b)
    if a.titel:lower() ~= b.titel:lower() then return a.titel:lower() < b.titel:lower() end
    return a.id < b.id
  end)
  return liste, an, alt
end

local function neustarten(ziele)
  if not next(ziele) then return end
  rednet.broadcast(signiert({ typ = "neustart", id = os.getComputerID(), nr = os.epoch("utc"), ziele = ziele }), FUNK)
  if ziele[os.getComputerID()] then
    sleep(0.5)
    os.reboot()
  end
end

local function veralteteZiele()
  local ziele, anzahl = {}, 0
  for id, c in pairs(computer) do
    if etwasVeraltet(c) and not NUR_VON_HAND[c.script] then
      ziele[id] = true
      anzahl = anzahl + 1
    end
  end
  return ziele, anzahl
end

local lager = nil  -- letzte Meldung der Lageruebersicht: { problem, knapp, letzte }

-- ---------- Seiten ----------
local ansicht = "start"       -- oder "scripts", "computer", "neues", "farmen"
local gewaehlt = nil          -- Script, dessen Computer gezeigt werden
local seite = 1
local sicher = { was = nil, zeit = -100 }  -- was zum ersten Mal angetippt wurde
local knoepfe = {}

local function fragt(was) return sicher.was == was and os.clock() - sicher.zeit < 4 end

-- true erst beim zweiten Tipp innerhalb von 4 Sekunden
local function bestaetigt(was)
  if fragt(was) then
    sicher.was = nil
    return true
  end
  sicher = { was = was, zeit = os.clock() }
  return false
end

-- Einfacher Knopf, eine Zeile hoch
local function knopf(win, x, y, breite, inhalt, farbe, aktion)
  win.setCursorPos(x, y)
  win.setBackgroundColor(farbe)
  win.setTextColor(colors.white)
  win.write((" "):rep(breite))
  win.setCursorPos(x + math.floor((breite - #inhalt) / 2), y)
  win.write(inhalt)
  knoepfe[#knoepfe + 1] = { x = x, y = y, b = breite, h = 1, aktion = aktion }
end

-- Schlanker Knopf mit runden Ecken. Der Rand ist nur ein Drittel einer Zeile dick,
-- dafuer sind die Zeichen 128 bis 159 da (jedes hat 2 x 3 kleine Punkte).
local function kachelKnopf(win, x, y, breite, inhalt, farbe, rand)
  local function zeichen(px, py, z, vorn, hinten)
    win.setCursorPos(px, py)
    win.setTextColor(vorn)
    win.setBackgroundColor(hinten)
    win.write(z)
  end
  local rechts, innen = x + breite - 1, breite - 2
  zeichen(x, y, "\159", colors.black, rand)
  zeichen(x + 1, y, ("\143"):rep(innen), colors.black, rand)
  zeichen(rechts, y, "\144", rand, colors.black)
  zeichen(x, y + 1, "\149", rand, farbe)
  zeichen(x + 1, y + 1, (" "):rep(innen), colors.white, farbe)
  zeichen(rechts, y + 1, "\149", farbe, rand)
  zeichen(x, y + 2, "\130", rand, colors.black)
  zeichen(x + 1, y + 2, ("\131"):rep(innen), rand, colors.black)
  zeichen(rechts, y + 2, "\129", rand, colors.black)
  inhalt = inhalt:sub(1, innen)
  zeichen(x + math.floor((breite - #inhalt) / 2), y + 1, inhalt, colors.white, farbe)
end

-- Zeigt Kacheln in 3 Spalten und 4 Reihen, die Ueberschrift steht ueber dem Knopf.
-- kachel(i) gibt Ueberschrift, Text, Zustand ("an", "aus", "fehlt") und Aktion zurueck
local function kacheln(win, b, h, anzahl, kachel)
  local spalten = 3
  local schritt = math.floor((b + 1) / spalten)
  local breite = schritt - 3
  local links = math.floor((b - schritt * spalten + 3) / 2) + 1
  local proSeite = spalten * 4
  local seiten = math.max(1, math.ceil(anzahl / proSeite))
  seite = math.min(seite, seiten)
  for platz = 1, proSeite do
    local i = (seite - 1) * proSeite + platz
    if i > anzahl then break end
    local x = links + (platz - 1) % spalten * schritt
    local y = 3 + math.floor((platz - 1) / spalten) * 4
    local titel, inhalt, zustand, aktion, farbe = kachel(i)  -- farbe nur, wenn sie nicht zum Zustand passt
    text(win, x, y, titel:sub(1, breite), zustand == "an" and colors.white or colors.lightGray)
    kachelKnopf(win, x, y + 1, breite, inhalt, farbe or zustand == "an" and colors.green or colors.red,
      farbe or zustand == "fehlt" and colors.red or colors.green)
    knoepfe[#knoepfe + 1] = { x = x, y = y, b = breite, h = 4, aktion = aktion }
  end
  if seiten > 1 then
    knopf(win, b - 21, h, 9, "< VOR.", colors.gray, function() seite = (seite - 2) % seiten + 1 end)
    text(win, b - 11, h, seite .. "/" .. seiten, colors.lightGray)
    knopf(win, b - 8, h, 8, "WEIT. >", colors.gray, function() seite = seite % seiten + 1 end)
  end
end

local KURZ = { fissionreactor_mekansim = "Fission Reactor", lager_ae2 = "Lager AE2" }
local function schoenerName(script)
  if KURZ[script] then return KURZ[script] end
  return (script:gsub("_", " "):gsub("(%a)(%a*)", function(a, rest) return a:upper() .. rest end))
end

local function scriptsSeite(win, b, h)
  local alleAn = 0
  kacheln(win, b, h, #scripts, function(i)
    local script = scripts[i]
    local liste, an, alt = computerMit(script)
    local zustand = #liste == 0 and "fehlt" or an < #liste and "aus" or "an"
    local einzeln = #liste == 1 and script ~= "musik_speicher"  -- dort immer mit Anzahl
    local inhalt = #liste == 0 and "Fehlt" or einzeln and (an == 1 and "An" or "Aus")
      or an .. " von " .. #liste .. " an"
    local fremd = false
    for _, e in ipairs(liste) do fremd = fremd or laeuft(e.c) and e.c.fremd or false end
    if alt > 0 then inhalt = inhalt .. " - Update!" elseif fremd then inhalt = inhalt .. " - " .. fremd end
    return schoenerName(script), inhalt, zustand, function()
      ansicht, gewaehlt, seite = script == "farm_haupt" and "farmen" or "computer", script, 1
    end
  end)
  for _, script in ipairs(scripts) do
    local liste, an = computerMit(script)
    if #liste > 0 and an == #liste then alleAn = alleAn + 1 end
  end
  if #scripts == 0 then
    text(win, 2, 4, "Liste von GitHub wird geladen...", colors.orange)
    return
  end
  local info = alleAn .. " von " .. #scripts .. " an"
  win.setCursorPos(b - #info, 1)
  win.setBackgroundColor(colors.blue)
  win.setTextColor(colors.white)
  win.write(info)
  if #scripts <= 12 then  -- sonst stehen dort die Knoepfe zum Blaettern
    local version = "Version " .. (stand and stand:sub(1, 7) or "unbekannt")
    text(win, b - #version - 10, h, version, colors.gray)
    if #neues > 0 then
      knopf(win, b - 8, h, 9, "Neues", colors.blue, function() ansicht, seite = "neues", 1 end)
    end
  end
  local _, anzahl = veralteteZiele()
  if anzahl > 0 then
    text(win, 2, h, "Veraltet: " .. anzahl, colors.orange)
    knopf(win, 16, h, 20, fragt("alle") and "Sicher? Nochmal" or "Alle updaten",
      fragt("alle") and colors.red or colors.blue, function()
        if bestaetigt("alle") then neustarten((veralteteZiele())) end
      end)
  end
end

-- Datum und Uhrzeit rechts in der Titelleiste, auf schmalen Bildschirmen ist dort kein Platz
local function uhrZeichnen(win, b)
  if b < 60 then return end
  local uhr = os.date("%d.%m.%Y %H:%M") .. " Uhr"
  win.setCursorPos(b - #uhr, 1)
  win.setBackgroundColor(colors.blue)
  win.setTextColor(colors.white)
  win.write(uhr)
end

-- Was sich geaendert hat. Zeilen ohne "-" sind Ueberschriften
local function neuesSeite(win, b, h)
  uhrZeichnen(win, b)
  local zeilen = {}
  for _, zeile in ipairs(neues) do
    local einzug = zeile:sub(1, 1) == "-" and "  " or ""
    local farbe = einzug == "" and colors.yellow or colors.white
    local rest = zeile
    while #rest > b - 3 do  -- an Leerzeichen umbrechen
      local bis = rest:sub(1, b - 3):match("^.*() ") or b - 3
      zeilen[#zeilen + 1] = { rest:sub(1, bis), farbe }
      rest = einzug .. rest:sub(bis + 1)
    end
    zeilen[#zeilen + 1] = { rest, farbe }
  end
  local platz = h - 4
  local seiten = math.max(1, math.ceil(#zeilen / platz))
  seite = math.min(seite, seiten)
  for i = 1, platz do
    local z = zeilen[(seite - 1) * platz + i]
    if z then text(win, 2, 2 + i, z[1], z[2]) end
  end
  if seiten > 1 then
    knopf(win, b - 21, h, 9, "< VOR.", colors.gray, function() seite = (seite - 2) % seiten + 1 end)
    text(win, b - 11, h, seite .. "/" .. seiten, colors.lightGray)
    knopf(win, b - 8, h, 8, "WEIT. >", colors.gray, function() seite = seite % seiten + 1 end)
  end
end

local function computerSeite(win, b, h)
  local liste = computerMit(gewaehlt)
  text(win, 2, 2, schoenerName(gewaehlt), colors.yellow)
  if #liste == 0 then
    text(win, 2, 5, "Kein Computer mit diesem Script gefunden.", colors.orange)
    text(win, 2, 7, "Er braucht den Updater als startup.lua und ein Modem,", colors.lightGray)
    text(win, 2, 8, "das die Infozentrale erreicht.", colors.lightGray)
    return
  end
  kacheln(win, b, h, #liste, function(i)
    local e = liste[i]
    local an = laeuft(e.c)
    local inhalt = not an and "Aus" or veraltet(e.c) and "An - Update!" or e.c.fremd and "An - " .. e.c.fremd or "An"
    if fragt(e.id) then
      inhalt = not an and "Entfernen?" or NUR_VON_HAND[e.c.script] and "Nur von Hand" or "Neu starten?"
    end
    return e.titel, inhalt, an and "an" or "aus", function()
      if not bestaetigt(e.id) then return end
      if laeuft(e.c) then
        if not NUR_VON_HAND[e.c.script] then neustarten({ [e.id] = true }) end
      else
        computer[e.id] = nil
        computerSichern()
      end
    end
  end)
  if h >= 19 then text(win, 2, h, "2x tippen: neu starten, bei Aus entfernen", colors.lightGray) end
end

-- Farmen steuern, dieselben Schalter wie am Farm-Computer
local farmMeldung = { text = "", bis = -100 }
local function farmBefehl(befehl, an, name)
  if an and befehl ~= "detector" and farmen.sperre then
    farmMeldung = { text = "Gesperrt: " .. farmen.sperre, bis = os.clock() + 4 }
    return
  end
  rednet.send(farmen.id, signiert({ typ = "farmbefehl", befehl = befehl, an = an, name = name }), PROTOKOLL)
  -- Sofort anzeigen, der Farm-Computer bestaetigt es gleich
  for _, f in ipairs(farmen.liste) do
    if befehl == "alle" or befehl == "farm" and f.name == name then f.an = an end
  end
end

local function farmenSeite(win, b, h)
  if not farmen.liste or not farmen.letzte or os.clock() - farmen.letzte >= TIMEOUT then
    computerSeite(win, b, h)  -- aus, nicht verbunden oder noch die alte Version
    return
  end
  local sperre, d = farmen.sperre, farmen.detector or {}
  if os.clock() < farmMeldung.bis then text(win, 2, 2, farmMeldung.text, colors.red)
  else
    text(win, 2, 2, sperre and "Gesperrt: " .. sperre or "Freigegeben", sperre and colors.orange or colors.lime)
  end
  kacheln(win, b, h, #farmen.liste, function(i)
    local f = farmen.liste[i]
    local inhalt = not f.ok and "Fehlt" or f.an and "An" or sperre and "Gesperrt" or "Aus"
    local farbe = not f.ok and colors.orange or not f.an and sperre and colors.gray or nil
    return tostring(f.name), inhalt, f.an and "an" or "fehlt", function() farmBefehl("farm", not f.an, f.name) end, farbe
  end)
  knopf(win, 2, h, 10, "Alle an", sperre and colors.gray or colors.green, function() farmBefehl("alle", true) end)
  knopf(win, 13, h, 10, "Alle aus", colors.red, function() farmBefehl("alle", false) end)
  local zustand = not d.da and "Fehlt" or d.aktiv and "An" or "Aus"
  local frage = d.aktiv and fragt("detector")
  knopf(win, 24, h, 16, frage and "Alles aus?" or "Detector: " .. zustand,
    frage and colors.red or not d.da and colors.gray or d.aktiv and colors.green or colors.red, function()
      if not d.da then return end
      -- Ausschalten stoppt auch alle Farmen, deshalb zweimal tippen
      if d.aktiv and not bestaetigt("detector") then return end
      farmBefehl("detector", not d.aktiv)
    end)
  knopf(win, b - 10, 1, 11, "Computer", colors.gray, function() ansicht, seite = "computer", 1 end)
end

-- Was in Ordnung sein muss. Es erscheint nur, was es in dieser Basis auch gibt
local function checkliste()
  local liste = {}
  local function dazu(name, ergebnis, farbe) liste[#liste + 1] = { name, ergebnis, farbe } end
  local function pruefen(name, ok) dazu(name, ok and "I.O" or "n.i.o", ok and colors.lime or colors.red) end

  -- Update steht immer ganz oben
  if next(summen) then
    local aktuell = true
    for _, c in pairs(computer) do
      if etwasVeraltet(c) then aktuell = false end
    end
    pruefen("Update", aktuell)
  elseif versucht then dazu("Update", "unbekannt", colors.orange)  -- GitHub nicht erreichbar
  else dazu("Update", "prueft...", colors.lightGray) end
  dazu(reaktorZeile())
  if lager then
    local knapp = #lager.knapp
    if lager.problem or os.clock() - lager.letzte > 20 then pruefen("Lager", false)
    elseif knapp == 0 then pruefen("Lager", true)
    elseif knapp == 1 then dazu(tostring(lager.knapp[1]), "knapp", colors.orange)
    else dazu("Lager", knapp .. " knapp", colors.orange) end
  end
  if speicher or funk.wert or #computerMit("energy_verbinder_info") > 0 then pruefen("Energiespeicher", speicher ~= nil) end
  if farmen.detector then
    local da = os.clock() - farmen.letzte < TIMEOUT and farmen.detector.da and farmen.detector.aktiv
    pruefen("Player Detector", da)
  end
  return liste
end

local CHECK_ZEILE = 12  -- hier beginnt die Checklist, darueber ist Platz fuer 5 Zeilen Farmen

local function farmenZeichnen(win, breite, h)
  ueberschrift(win, 2, breite - 2, "AKTIVE FARMEN")
  if not farmen.letzte or os.clock() - farmen.letzte >= TIMEOUT then
    text(win, 2, 6, "Keine Verbindung", colors.red)
  else
    local anzahl = #farmen.an .. "/" .. farmen.gesamt
    text(win, breite - #anzahl, 3, anzahl, colors.white)
    if #farmen.an == 0 then text(win, 2, 6, "Keine Farm aktiv", colors.lightGray) end

    -- Bis 5 Farmen eine Spalte, darueber zwei
    local reihen = CHECK_ZEILE - 7
    local spalten = #farmen.an > reihen and 2 or 1
    local spalte = math.floor((breite - 2) / spalten)
    for i, name in ipairs(farmen.an) do
      local x, y = 2 + math.floor((i - 1) / reihen) * spalte, 6 + (i - 1) % reihen
      if i == reihen * 2 and #farmen.an > i then
        text(win, x, y, "+ " .. #farmen.an - i + 1 .. " weitere", colors.lightGray)
        break
      end
      text(win, x, y, "\7", colors.lime)
      text(win, x + 2, y, tostring(name):sub(1, spalte - 3))
    end
  end

  local liste, gut = checkliste(), 0
  ueberschrift(win, 2, breite - 2, "CHECKLIST", CHECK_ZEILE)
  for i, z in ipairs(liste) do
    if z[3] == colors.lime then gut = gut + 1 end
    local y = CHECK_ZEILE + 1 + i
    if y <= h then
      text(win, 2, y, z[1]:sub(1, breite - #z[2] - 4))
      text(win, breite - #z[2], y, z[2], z[3])
    end
  end
  local summe = gut .. "/" .. #liste
  text(win, breite - #summe, CHECK_ZEILE, summe, gut == #liste and colors.lime or colors.orange)
end

local function speicherZeichnen(win, x, breite)
  ueberschrift(win, x, breite, "ENERGIESPEICHER")
  if not speicher then
    text(win, x, 6, "Nicht verbunden", colors.red)
    return
  end
  local s = speicher
  local function zeile(y, name, wert, farbe)
    text(win, x, y, name, colors.lightGray)
    text(win, x + 15, y, wert, farbe)
  end

  -- unbekannt = kein Fuellstand, geschaetzt = vom Speicher-Computer mitgezaehlt
  local bekannt = s.max > 0 and s.max < 9.2e18
  if s.unbekannt then
    zeile(6, "Gespeichert", "Startwert fehlt", colors.gray)
  else
    zeile(6, "Gespeichert", (s.geschaetzt and "ca. " or "") .. zahl(s.voll) .. " " .. EINHEIT,
      colors.lightBlue)
  end
  if bekannt then zeile(7, "Maximum", zahl(s.max) .. " " .. EINHEIT) end

  local function rate(y, name, wert, f)
    if wert then zeile(y, name, zahl(wert) .. " " .. EINHEIT .. "/t", f)
    else zeile(y, name, "kein Detector", colors.gray) end
  end
  rate(9, "Input", s.rein, colors.lime)
  rate(11, "Output", s.raus, colors.red)

  if s.rein and s.raus then
    text(win, x, 13, ("\140"):rep(breite), colors.gray)
    zeile(15, "Differenz", (s.fluss >= 0 and "+" or "") .. zahl(s.fluss) .. " " .. EINHEIT .. "/t",
      s.fluss >= 0 and colors.lime or colors.red)
    if s.voll > 0 and s.fluss < 0 then
      zeile(17, "Leer in", dauer(s.voll / -s.fluss / 20), colors.orange)
    elseif bekannt and s.fluss > 0 and s.voll < s.max then
      zeile(17, "Voll in", dauer((s.max - s.voll) / s.fluss / 20), colors.lime)
    end
  end
end

local function zeichnen()
  local ziel = peripheral.find("monitor")
  if ziel then
    ziel.setTextScale(1)
    for farbe, wert in pairs(FARBEN) do ziel.setPaletteColor(farbe, wert) end
  else
    ziel = term.current()
  end
  local b, h = ziel.getSize()
  local win = window.create(ziel, 1, 1, b, h, false)
  win.setBackgroundColor(colors.black)
  win.clear()

  win.setBackgroundColor(colors.blue)
  win.setTextColor(colors.white)
  win.setCursorPos(1, 1)
  win.write((" "):rep(b))
  win.setCursorPos(math.floor((b - 12) / 2) + 1, 1)
  local titel = ansicht == "start" and "INFOZENTRALE" or ansicht == "scripts" and "SEITEN" or ansicht == "neues" and "NEUIGKEITEN" or ansicht == "farmen" and "FARMEN" or "COMPUTER"
  win.write((" "):rep(math.floor((12 - #titel) / 2)) .. titel)
  knoepfe = {}
  if ansicht == "start" then
    knopf(win, 1, 1, 10, "Seiten", colors.gray, function()
      ansicht, seite, seitenOffen = "scripts", 1, true
      os.queueEvent("info_pruefen")
    end)
    uhrZeichnen(win, b)
  else
    knopf(win, 1, 1, 10, "< Zurueck", colors.gray, function()
      ansicht, seite = ansicht ~= "scripts" and "scripts" or "start", 1
      seitenOffen = ansicht ~= "start"
    end)
    if ansicht == "scripts" then scriptsSeite(win, b, h)
    elseif ansicht == "neues" then neuesSeite(win, b, h)
    elseif ansicht == "farmen" then farmenSeite(win, b, h)
    else computerSeite(win, b, h) end
    win.setVisible(true)
    return
  end

  local links = math.floor(b * 0.42)
  farmenZeichnen(win, links, h)
  for y = 3, h - 1 do text(win, links + 1, y, "\149", colors.gray) end
  local x = links + 4
  speicherZeichnen(win, x, b - x)
  win.setVisible(true)
end

-- ---------- Ablauf ----------
local function empfangen()
  while true do
    local id, n, protokoll = rednet.receive()
    if type(n) ~= "table" then n = {} end
    if protokoll == REAKTOR_PROTOKOLL then
      if n.typ == "reaktor" and type(n.werte) == "table" and echt(n) then
        reaktoren[id] = { wert = n.werte, letzte = os.clock(),
          name = type(n.name) == "string" and n.name or "Reaktor " .. id }
      end
    elseif protokoll == "lagernetz" then
      if n.typ == "lager" and type(n.knapp) == "table" and echt(n) then
        lager = { problem = n.problem, knapp = n.knapp, letzte = os.clock() }
      end
    elseif protokoll == "musikfern" then
      if n.typ == "status" and type(n.speicher) == "table" then speicherVomMusikComputer(n.speicher) end
    elseif protokoll == FUNK then
      if n.typ == "status" then
        local ok, grund = true, nil
        if bomber then ok, grund = bomber.pruefen(n) end
        n.fremd = not ok and (n.sig and "Falsche IP" or "Keine IP") or nil
        if grund ~= "doppelt" then computerMerken(n) end
      end
    elseif protokoll ~= PROTOKOLL then
      -- andere Funknetze ignorieren
    elseif n.typ == "farmen" and type(n.an) == "table"
       and (not HAUPT_ID or id == HAUPT_ID) then
      farmen = { an = n.an, gesamt = tonumber(n.gesamt) or 0, letzte = os.clock(), id = id,
        liste = type(n.liste) == "table" and n.liste or nil, sperre = n.sperre, detector = n.detector }
      if ansicht == "farmen" then os.queueEvent("info_zeichnen") end
    elseif n.typ == "speicher" and type(n.voll) == "number"
       and type(n.max) == "number" and type(n.fluss) == "number" then
      funk = { wert = n, letzte = os.clock() }
    end
  end
end

-- Die Infozentrale hoert sich selbst nicht, deshalb traegt sie sich selbst ein (IceOS macht das von allein)
local eigeneSumme = pruefsumme(dateiLesen("info_zentrale.lua") or "")

local function bedienen()
  while true do
    local _, name, x, y = os.pullEvent("monitor_touch")
    local mon = peripheral.find("monitor")
    if mon and peripheral.getName(mon) == name then
      for _, k in ipairs(knoepfe) do
        if x >= k.x and x < k.x + k.b and y >= k.y and y < k.y + k.h then
          k.aktion()
          break
        end
      end
      zeichnen()
    end
  end
end

local function anzeigen()
  while true do
    if not ICE_OS then
      computerMerken({ id = os.getComputerID(), script = "info_zentrale", name = os.getComputerLabel(),
        summe = eigeneSumme })
    end
    speicher = speicherLesen()
    if not speicher and os.clock() - funk.letzte < TIMEOUT then speicher = funk.wert end
    zeichnen()
    local timer = os.startTimer(1)
    repeat
      local event, a = os.pullEvent()
    until event == "timer" and a == timer or event == "info_zeichnen"
    os.cancelTimer(timer)
  end
end

parallel.waitForAny(projektPruefen, empfangen, anzeigen, bedienen)  -- Updates zuerst pruefen

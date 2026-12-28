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

peripheral.find("modem", rednet.open)
if not rednet.isOpen() then error("Kein Modem gefunden!", 0) end

local farmen = { an = {}, gesamt = 0, letzte = nil }
local speicher = nil
local funk = { wert = nil, letzte = 0 }  -- Speicherwerte vom Speicher-Computer
local reaktor = { wert = nil, letzte = 0 }  -- Werte vom Reaktor-Computer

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
local function text(win, x, y, inhalt, farbe)
  win.setCursorPos(x, y)
  win.setBackgroundColor(colors.black)
  win.setTextColor(farbe or colors.white)
  win.write(inhalt)
end

-- Ueberschrift mit feiner Linie darunter
local function ueberschrift(win, x, breite, inhalt)
  text(win, x, 3, inhalt, colors.yellow)
  text(win, x, 4, ("\140"):rep(breite), colors.gray)
end

-- In Ordnung = Verbindung da, keine Notabschaltung und keine Gefahr.
-- Ein von Hand ausgeschalteter Reaktor ist auch in Ordnung.
local function reaktorOk()
  local w = reaktor.wert
  if not w or os.clock() - reaktor.letzte >= REAKTOR_TIMEOUT then return false end
  return not w.fehler and not w.notaus and not w.gesperrt
    and type(w.temp) == "number" and w.temp < 1200
end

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
  computer[n.id] = { script = n.script, name = name, summe = n.summe, letzte = os.clock() }
  if not alt or alt.script ~= n.script or alt.name ~= name then computerSichern() end
end

local function laeuft(c) return c.letzte ~= nil and os.clock() - c.letzte < 16 end

local scripts = {}   -- Namen aus liste.txt
local summen = {}    -- Script -> Pruefsumme der neuesten Version
local stand = nil    -- Nummer der neuesten Version
local function listeLesen(text)
  local neu = {}
  for name in text:gmatch("[%w_%-]+") do neu[#neu + 1] = name end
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

-- Schaut alle 10 Minuten nach, ob es im Projekt etwas Neues gibt
local function projektPruefen()
  local roh = "https://raw.githubusercontent.com/" .. PROJEKT .. "/"
  while true do
    local nummer = holen("https://api.github.com/repos/" .. PROJEKT .. "/commits/main",
      { Accept = "application/vnd.github.sha" })
    nummer = nummer and nummer:match("^%x+$")
    if nummer ~= stand or #scripts == 0 then
      local liste = holen(roh .. (nummer or "main") .. "/liste.txt")
      if liste then
        listeLesen(liste)
        dateiSchreiben(LISTE_DATEI, liste)
      end
      if nummer and liste then
        local neu, alles = {}, true
        for _, name in ipairs(scripts) do
          local inhalt = holen(roh .. nummer .. "/" .. name .. ".lua")
          if inhalt then neu[name] = pruefsumme(inhalt) else alles = false end
        end
        summen = neu
        if alles then stand = nummer end  -- sonst beim naechsten Mal noch einmal
      end
    end
    sleep(600)
  end
end

local function veraltet(c)
  return laeuft(c) and summen[c.script] ~= nil and c.summe ~= summen[c.script]
end

-- Alle Computer mit diesem Script, nach Namen sortiert
local function computerMit(script)
  local liste, an, alt = {}, 0, 0
  for id, c in pairs(computer) do
    if c.script == script then
      liste[#liste + 1] = { id = id, c = c, titel = c.name or "Computer " .. id }
      if laeuft(c) then an = an + 1 end
      if veraltet(c) then alt = alt + 1 end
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
  rednet.broadcast({ typ = "neustart", id = os.getComputerID(), nr = os.epoch("utc"), ziele = ziele }, FUNK)
  if ziele[os.getComputerID()] then
    sleep(0.5)
    os.reboot()
  end
end

local function veralteteZiele()
  local ziele, anzahl = {}, 0
  for id, c in pairs(computer) do
    if veraltet(c) and not NUR_VON_HAND[c.script] then
      ziele[id] = true
      anzahl = anzahl + 1
    end
  end
  return ziele, anzahl
end

-- ---------- Seiten ----------
local ansicht = "start"       -- oder "scripts" oder "computer"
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

local function knopf(win, x, y, breite, hoehe, inhalt, farbe, rand, aktion)
  for k = 0, hoehe - 1 do
    win.setCursorPos(x, y + k)
    win.setBackgroundColor(rand or farbe)
    win.write((" "):rep(breite))
    if rand and k > 0 and k < hoehe - 1 then
      win.setCursorPos(x + 1, y + k)
      win.setBackgroundColor(farbe)
      win.write((" "):rep(breite - 2))
    end
  end
  inhalt = inhalt:sub(1, breite - (rand and 2 or 0))
  win.setCursorPos(x + math.floor((breite - #inhalt) / 2), y + math.floor((hoehe - 1) / 2))
  win.setBackgroundColor(farbe)
  win.setTextColor(colors.white)
  win.write(inhalt)
  if aktion then knoepfe[#knoepfe + 1] = { x = x, y = y, b = breite, h = hoehe, aktion = aktion } end
end

-- Zeigt Kacheln in 3 Spalten und 4 Reihen, die Ueberschrift steht ueber dem Knopf.
-- kachel(i) gibt Ueberschrift, Text, Zustand ("an", "aus", "fehlt") und Aktion zurueck
local function kacheln(win, b, h, anzahl, kachel)
  local spalten = 3
  local schritt = math.floor((b + 1) / spalten)
  local proSeite = spalten * 4
  local seiten = math.max(1, math.ceil(anzahl / proSeite))
  seite = math.min(seite, seiten)
  for platz = 1, proSeite do
    local i = (seite - 1) * proSeite + platz
    if i > anzahl then break end
    local x = 1 + (platz - 1) % spalten * schritt
    local y = 3 + math.floor((platz - 1) / spalten) * 4
    local titel, inhalt, zustand, aktion = kachel(i)
    text(win, x, y, titel:sub(1, schritt - 1), colors.white)
    knopf(win, x, y + 1, schritt - 1, 3, inhalt, zustand == "an" and colors.green or colors.red,
      zustand == "aus" and colors.green or nil, aktion)
  end
  if seiten > 1 then
    knopf(win, b - 21, h, 9, 1, "< VOR.", colors.gray, nil, function() seite = (seite - 2) % seiten + 1 end)
    text(win, b - 11, h, seite .. "/" .. seiten, colors.lightGray)
    knopf(win, b - 7, h, 8, 1, "WEIT. >", colors.gray, nil, function() seite = seite % seiten + 1 end)
  end
end

local function schoenerName(script)
  return (script:gsub("_", " "):gsub("(%a)(%a*)", function(a, rest) return a:upper() .. rest end))
end

local function scriptsSeite(win, b, h)
  local alleAn = 0
  kacheln(win, b, h, #scripts, function(i)
    local script = scripts[i]
    local liste, an, alt = computerMit(script)
    local zustand = #liste == 0 and "fehlt" or an < #liste and "aus" or "an"
    local inhalt = #liste == 0 and "Fehlt" or #liste == 1 and (an == 1 and "An" or "Aus")
      or an .. " von " .. #liste .. " an"
    if alt > 0 then inhalt = inhalt .. " - Update!" end
    return schoenerName(script), inhalt, zustand, function()
      ansicht, gewaehlt, seite = "computer", script, 1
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
  text(win, 2, 2, alleAn .. " von " .. #scripts .. " Scripts laufen", colors.lightGray)
  local info = "Version " .. (stand and stand:sub(1, 7) or "unbekannt")
  text(win, b - #info, 2, info, colors.lightGray)
  local _, anzahl = veralteteZiele()
  if anzahl > 0 then
    text(win, 2, h, "Veraltet: " .. anzahl, colors.orange)
    knopf(win, 16, h, 22, 1, fragt("alle") and "SICHER? NOCHMAL" or "ALLE UPDATEN",
      fragt("alle") and colors.red or colors.blue, nil, function()
        if bestaetigt("alle") then neustarten((veralteteZiele())) end
      end)
  end
end

local function computerSeite(win, b, h)
  local liste = computerMit(gewaehlt)
  text(win, 2, 2, schoenerName(gewaehlt), colors.yellow)
  if #liste == 0 then
    text(win, 2, 5, "Kein Computer mit diesem Script gefunden.", colors.red)
    text(win, 2, 7, "Er braucht den Updater als startup.lua und ein Modem,", colors.lightGray)
    text(win, 2, 8, "das die Infozentrale erreicht.", colors.lightGray)
    return
  end
  kacheln(win, b, h, #liste, function(i)
    local e = liste[i]
    local an = laeuft(e.c)
    local inhalt = not an and "Aus" or veraltet(e.c) and "An - Update!" or "An"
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

local function farmenZeichnen(win, breite, h)
  ueberschrift(win, 2, breite - 2, "AKTIVE FARMEN")
  if reaktorOk() then text(win, 2, 6, "Fission Reactor I.O", colors.lime)
  else text(win, 2, 6, "Fission Reactor n.i.o", colors.red) end

  if not farmen.letzte or os.clock() - farmen.letzte >= TIMEOUT then
    text(win, 2, 9, "Keine Verbindung", colors.red)
    return
  end
  local anzahl = #farmen.an .. "/" .. farmen.gesamt
  text(win, breite - #anzahl, 3, anzahl, colors.white)
  if #farmen.an == 0 then
    text(win, 2, 9, "Keine Farm aktiv", colors.lightGray)
  end

  -- Bis 5 Farmen eine Spalte, darueber zwei. Ab 11 Farmen ohne Leerzeilen
  local spalten = #farmen.an > 5 and 2 or 1
  local abstand = #farmen.an > 10 and 1 or 2
  local spalte = math.floor((breite - 2) / spalten)
  local reihen = math.ceil(#farmen.an / spalten)
  for i, name in ipairs(farmen.an) do
    local x = 2 + math.floor((i - 1) / reihen) * spalte
    local y = 9 + (i - 1) % reihen * abstand
    if y <= h then
      text(win, x, y, "\7", colors.lime)
      text(win, x + 2, y, tostring(name):sub(1, spalte - 3))
    end
  end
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
  if ziel then ziel.setTextScale(1) else ziel = term.current() end
  local b, h = ziel.getSize()
  local win = window.create(ziel, 1, 1, b, h, false)
  win.setBackgroundColor(colors.black)
  win.clear()

  win.setBackgroundColor(colors.blue)
  win.setTextColor(colors.white)
  win.setCursorPos(1, 1)
  win.write((" "):rep(b))
  win.setCursorPos(math.floor((b - 12) / 2) + 1, 1)
  local titel = ansicht == "start" and "INFOZENTRALE" or ansicht == "scripts" and "SEITEN" or "COMPUTER"
  win.write((" "):rep(math.floor((12 - #titel) / 2)) .. titel)
  knoepfe = {}
  if ansicht == "start" then
    knopf(win, 1, 1, 10, 1, "Seiten", colors.gray, nil, function() ansicht, seite = "scripts", 1 end)
  else
    knopf(win, 1, 1, 10, 1, "Zurueck", colors.gray, nil, function()
      ansicht, seite = ansicht == "computer" and "scripts" or "start", 1
    end)
    if ansicht == "scripts" then scriptsSeite(win, b, h) else computerSeite(win, b, h) end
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
      if n.typ == "reaktor" and type(n.werte) == "table" then
        reaktor = { wert = n.werte, letzte = os.clock() }
      end
    elseif protokoll == FUNK then
      if n.typ == "status" then computerMerken(n) end
    elseif protokoll ~= PROTOKOLL then
      -- andere Funknetze ignorieren
    elseif n.typ == "farmen" and type(n.an) == "table"
       and (not HAUPT_ID or id == HAUPT_ID) then
      farmen = { an = n.an, gesamt = tonumber(n.gesamt) or 0, letzte = os.clock() }
    elseif n.typ == "speicher" and type(n.voll) == "number"
       and type(n.max) == "number" and type(n.fluss) == "number" then
      funk = { wert = n, letzte = os.clock() }
    end
  end
end

-- Die Infozentrale hoert sich selbst nicht, deshalb traegt sie sich selbst ein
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
    computerMerken({ id = os.getComputerID(), script = "info_zentrale", name = os.getComputerLabel(),
      summe = eigeneSumme })
    speicher = speicherLesen()
    if not speicher and os.clock() - funk.letzte < TIMEOUT then speicher = funk.wert end
    zeichnen()
    sleep(1)
  end
end

parallel.waitForAny(empfangen, anzeigen, bedienen, projektPruefen)

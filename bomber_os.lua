-- BOMBER OS: Desktop, Taskleiste und mehrere Programme gleichzeitig auf einem Computer
-- Wird vom Updater geladen, wenn beim Start O gedrueckt wurde. Einstellungen: Datei "os_apps"
-- k kommt vom Kern: haupt, stand, text, extra, lesen, schreiben, herunterladen, melden, schutz
local k = ...
local VERSION = "1.0"
local PROJEKT = "iicescout/BomberComputer"
local CFG_DATEI, AN_DATEI, FUNK = "os_apps", "os_an", "bombernetz"
local ICH = os.getComputerID()

-- ---------- Design ----------
local DESIGN = {
  [colors.black] = 0x12151C, [colors.gray] = 0x39414F, [colors.lightGray] = 0x96A0B0,
  [colors.white] = 0xF2F4F8, [colors.green] = 0x3B9B68, [colors.lime] = 0x6FD49A,
  [colors.red] = 0xB8475A, [colors.orange] = 0xE8A15A, [colors.yellow] = 0xEBCB7A,
  [colors.blue] = 0x33557F, [colors.lightBlue] = 0x86B9EA, [colors.purple] = 0x6B5299,
  [colors.cyan] = 0x2F8088,
}
local FARBEN = { { "Blau", colors.blue }, { "Gruen", colors.green }, { "Rot", colors.red },
  { "Lila", colors.purple }, { "Tuerkis", colors.cyan } }

-- Symbole, 6 mal 7 Pixel
local SYMBOL = {
  musik = "..####/..####/..#..#/..#..#/.##.##/######/.#..#.",
  speicher = ".####./######/#....#/######/#....#/######/.####.",
  tanz = "##..##/##..##/..##../..##../##..##/##..##/......",
  fern = ".####./.#..#./.####./.#.##./.####./.##.#./.####.",
  atom = "#....#/.#..#./..##../######/..##../.#..#./#....#",
  sonne = "..##../.####./##..##/#....#/##..##/.####./..##..",
  schild = "######/#....#/#.##.#/#....#/######/..##../..##..",
  schilder = "######/######/....../######/######/..##../..##..",
  info = "..##../..##../....../.###../..##../..##../.####.",
  blitz = "...##./..##../.##.../.#####/...##./..##../.##...",
  farm = "..##../#.##.#/######/.####./#.##.#/######/..##..",
  person = "..##../.####./..##../######/..##../.#..#./.#..#.",
  kiste = "######/#....#/######/##..##/######/######/######",
  laden = "..##../..##../..##../######/.####./..##../######",
  zahnrad = "..##../#.##.#/.####./##..##/.####./#.##.#/..##..",
  ordner = "###.../######/#....#/#....#/#....#/######/......",
  netz = "..##../..##../..##../######/#....#/##..##/##..##",
  balken = "....##/....##/..####/..####/######/######/######",
  konsole = "#...../.#..../..#.../.#..../#...../....../..####",
  brief = "######/##..##/#.##.#/#....#/#....#/######/......",
  aus = "..##../#.##.#/#.##.#/#....#/#....#/.#..#./..##..",
  bombe = "...###/..#.../.####./######/######/######/.####.",
}

-- Script -> Titel, Symbol, Farbe, Beschreibung
local INFO = {
  tanzboden = { "Tanzboden", "tanz", colors.purple, "Boden, der auf die Musik reagiert" },
  musik_haupt = { "Musik", "musik", colors.purple, "Player mit Visualizer und Boxen" },
  musik_speicher = { "Musikspeicher", "speicher", colors.purple, "Haelt Musikdateien bereit" },
  musik_fernbedienung = { "Fernbedienung", "fern", colors.purple, "Musik per Funk steuern" },
  fissionreactor_mekansim = { "Fission", "atom", colors.orange, "Anzeige und Notabschaltung" },
  fusionreactor_mekanism = { "Fusion", "sonne", colors.orange, "Regelt den Fusionsreaktor" },
  schild_monitor = { "Raumschild", "schild", colors.cyan, "Schild ueber einer Tuer" },
  schilder_zentrale = { "Schilder", "schilder", colors.cyan, "Raumschilder per Funk aendern" },
  info_zentrale = { "Info", "info", colors.blue, "Uebersicht ueber alles" },
  energy_verbinder_info = { "Energie", "blitz", colors.orange, "Misst den Energiespeicher" },
  farm_haupt = { "Farmen", "farm", colors.green, "Farmen schalten" },
  player_detector = { "Detector", "person", colors.cyan, "Meldet, ob ein Spieler da ist" },
  lager_ae2 = { "Lager", "kiste", colors.green, "AE2-Lager mit Nachschub" },
}
-- Sicherheit geht vor: diese Scripts laufen nur allein, ohne BomberOS
local NUR_ALLEIN = { fissionreactor_mekansim = true, fusionreactor_mekanism = true }

local function infoVon(name) return INFO[name] or { name, "info", colors.blue, "Script aus dem Projekt" } end

-- ---------- Einstellungen ----------
-- apps = zusaetzliche Programme, monitor = Monitor -> Programm (sonst gehoert er dem Hauptprogramm)
local cfg = { apps = {}, monitor = {}, farbe = 1, start = "desktop", auto = false }
do
  local alt = textutils.unserialize(k.lesen(CFG_DATEI) or "")
  if type(alt) == "table" then
    for name, wert in pairs(cfg) do
      if type(alt[name]) == type(wert) then cfg[name] = alt[name] end
    end
  end
  if not FARBEN[cfg.farbe] then cfg.farbe = 1 end
  cfg.apps[k.haupt] = nil
end
local function sichern() k.schreiben(CFG_DATEI, textutils.serialize(cfg)) end
local function akzent() return FARBEN[cfg.farbe][2] end

-- ---------- Programme verwalten ----------
local bild = term.current()
local breite, hoehe = bild.getSize()
local apps = {}        -- alle Programme in der Reihenfolge der Taskleiste
local vorn             -- das Programm, das man gerade sieht
local auftraege = {}   -- wird nach jedem Ereignis ausgefuehrt, nie mitten in einem Programm
local ende             -- "ende" = zur Konsole, "absturz" = der Kern soll die alte Version nehmen
local hinweis, hinweisBis = nil, 0
local update = false
local leisteAlt = true      -- Taskleiste neu zeichnen

local function tun(aktion) auftraege[#auftraege + 1] = aktion end
local function melden(text) hinweis, hinweisBis, leisteAlt = text, os.clock() + 6, true end

local function finden(id)
  for i, app in ipairs(apps) do
    if app.id == id then return app, i end
  end
end

local function monitorErlaubt(app, name)
  local besitzer = cfg.monitor[name]
  return (besitzer and cfg.apps[besitzer] and besitzer or k.haupt) == app.id
end

-- Jedes Script bekommt seine eigenen Monitore. Funk hoeren auch die anderen Programme auf diesem Computer
local function umgebung(app)
  local p, r = {}, {}
  local function erlaubt(name)
    return peripheral.getType(name) ~= "monitor" or monitorErlaubt(app, name)
  end
  function p.getNames()
    local namen = {}
    for _, name in ipairs(peripheral.getNames()) do
      if erlaubt(name) then namen[#namen + 1] = name end
    end
    return namen
  end
  function p.isPresent(name) return peripheral.isPresent(name) and erlaubt(name) end
  function p.wrap(name)
    if erlaubt(name) then return peripheral.wrap(name) end
  end
  function p.find(typ, filter)
    if typ ~= "monitor" then return peripheral.find(typ, filter) end
    return peripheral.find(typ, function(name, geraet)
      return erlaubt(name) and (not filter or filter(name, geraet))
    end)
  end
  function r.broadcast(nachricht, protokoll)
    os.queueEvent("bomber_lokal", app.id, nachricht, protokoll)
    return rednet.broadcast(nachricht, protokoll)
  end
  return setmetatable({ BOMBER_OS = VERSION, bomber = k.schutz(), peripheral = setmetatable(p, { __index = peripheral }),
    rednet = setmetatable(r, { __index = rednet }) }, { __index = _ENV })
end

local function nachVorn(app)
  if vorn == app then return end
  leisteAlt = true
  if vorn and vorn.win then vorn.win.setVisible(false) end
  vorn = app
  app.win.setVisible(true)
end

local function extraMelden()  -- steht im Status fuer die Infozentrale
  leisteAlt = true
  for i = #k.extra, 1, -1 do k.extra[i] = nil end
  for _, app in ipairs(apps) do
    if app.co and app.art == "extra" then
      k.extra[#k.extra + 1] = { script = app.id, summe = app.summe }
    elseif app.art == "haupt" then
      k.hauptAus = not app.co
    end
  end
end

local function entfernen(app)
  local _, i = finden(app.id)
  if i then table.remove(apps, i) end
  app.co = nil
  if vorn == app then
    app.win.setVisible(false)
    vorn = nil
    nachVorn((finden("desktop")))
  end
end

local function zuEnde(app, fehler)
  app.co, app.filter = nil, nil
  local vonHand = fehler and tostring(fehler):find("Terminated", 1, true)
  if app.art == "system" then
    if fehler and not vonHand then melden(app.titel .. ": " .. tostring(fehler)) end
    if app.id == "desktop" then app.wieder = os.startTimer(0.5) else entfernen(app) end
    return
  end
  if fehler and not vonHand then
    app.fehler = tostring(fehler)
    if app.art == "haupt" and os.clock() - app.seit < 60
       and (fs.exists("updater_probe") or fs.exists("updater_schlecht")) then
      ende = "absturz"  -- der Kern holt die vorherige Version zurueck
      return
    end
    app.wieder = os.startTimer(3)
    if app.win then
      app.win.setBackgroundColor(colors.black)
      app.win.setTextColor(colors.orange)
      app.win.clear()
      app.win.setCursorPos(1, 2)
      local vorher = term.redirect(app.win)
      print("Abgestuerzt, Neustart in 3 Sekunden:")
      print(app.fehler)
      term.redirect(vorher)
      melden(app.titel .. " ist abgestuerzt")
    end
  elseif app.art ~= "dienst" then
    melden(app.titel .. " ist beendet")
    if vorn == app then nachVorn((finden("desktop"))) end
  end
  extraMelden()
end

local function weiter(app, event, ...)
  if not app.co or app.filter and app.filter ~= event and event ~= "terminate" then return end
  local vorher = term.redirect(app.term)
  local ok, antwort = coroutine.resume(app.co, event, ...)
  app.term = term.current()
  term.redirect(vorher)
  if not ok then zuEnde(app, antwort)
  elseif coroutine.status(app.co) == "dead" then zuEnde(app)
  else app.filter = antwort end
end

local function starten(app)
  local sichtbar = vorn == app
  if app.win then app.win.setVisible(false) end
  app.win = window.create(bild, 1, 1, breite, hoehe - 1, sichtbar)
  app.term, app.filter, app.fehler, app.wieder = app.win, nil, nil, nil
  app.seit = os.clock()
  local lauf = app.lauf
  app.co = coroutine.create(function() lauf(app) end)
  weiter(app)
  extraMelden()
end

local function scriptStarten(name, art)
  local app = finden(name)
  if not app then
    app = { id = name, art = art, titel = infoVon(name)[1] }
    app.lauf = function(selbst)
      local inhalt = k.lesen(name .. ".lua") or k.text[name]
      if not inhalt then error("Script ist nicht vorhanden", 0) end
      app.summe = k.pruefsumme(inhalt)
      local start, grund = load(inhalt, "@" .. name .. ".lua", "t", umgebung(selbst))
      if not start then error(grund, 0) end
      start()
    end
    apps[#apps + 1] = app
  end
  starten(app)
  return app
end

local function monitorLeeren(name)
  local mon = peripheral.wrap(name)
  if not mon then return end
  mon.setBackgroundColor(colors.black)
  mon.clear()
end

local function beenden(app)
  app.co, app.wieder = nil, nil
  if app.art == "system" then return entfernen(app) end
  for _, name in ipairs(peripheral.getNames()) do
    if peripheral.getType(name) == "monitor" and monitorErlaubt(app, name) then monitorLeeren(name) end
  end
  if vorn == app then nachVorn((finden("desktop"))) end
  extraMelden()
end

-- ---------- Bausteine fuer die eingebauten Programme ----------
local function kuerzen(text, b)
  text = tostring(text):gsub("%c", " ")
  return #text > b and text:sub(1, math.max(b - 2, 0)) .. ".." or text
end

local function titelleiste(ziel, titel, b)
  ziel.setBackgroundColor(akzent())
  ziel.setTextColor(colors.white)
  ziel.setCursorPos(1, 1)
  ziel.write((" "):rep(b))
  ziel.setCursorPos(2, 1)
  ziel.write(kuerzen(titel, b - 2))
  ziel.setBackgroundColor(colors.black)
end

-- Liste zum Anklicken. holen() liefert Zeilen { text, rechts, farbe, aktion }.
-- Gibt eine Aktion "zurueck" zurueck, schliesst sich die Liste. takt = neu zeichnen alle x Sekunden
local function menue(titel, holen, takt)
  local wahl, oben = 1, 0
  local timer = takt and os.startTimer(takt)
  while true do
    local liste = holen()
    local b, h = term.getSize()
    local platz = h - 2
    if not (liste[wahl] and liste[wahl].aktion) then
      wahl = 1
      for i = #liste, 1, -1 do
        if liste[i].aktion then wahl = i end
      end
    end
    oben = math.max(0, math.min(oben, #liste - platz))
    local win = window.create(term.current(), 1, 1, b, h, false)
    win.setBackgroundColor(colors.black)
    win.clear()
    titelleiste(win, "< " .. titel, b)
    for i = oben + 1, math.min(#liste, oben + platz) do
      local z = liste[i]
      win.setBackgroundColor(z.aktion and i == wahl and colors.gray or colors.black)
      win.setCursorPos(1, i - oben + 2)
      win.write((" "):rep(b))
      local rechts = kuerzen(z.rechts or "", math.floor(b / 2))
      win.setTextColor(z.farbe or z.aktion and colors.white or colors.lightGray)
      win.setCursorPos(2, i - oben + 2)
      win.write(kuerzen(z.text, b - 3 - #rechts))
      if #rechts > 0 then
        win.setTextColor(z.farbeRechts or colors.lightGray)
        win.setCursorPos(b - #rechts, i - oben + 2)
        win.write(rechts)
      end
    end
    win.setVisible(true)

    local event, a, x, y = os.pullEvent()
    local gewaehlt
    if event == "timer" and a == timer then
      timer = os.startTimer(takt)
    elseif event == "mouse_click" then
      if y == 1 then return end
      local i = y - 2 + oben
      if y > 2 and liste[i] and liste[i].aktion then wahl, gewaehlt = i, liste[i] end
    elseif event == "mouse_scroll" then
      oben = oben + a * 3
    elseif event == "key" then
      if a == keys.enter then
        gewaehlt = liste[wahl]
      elseif a == keys.backspace or a == keys.left then
        return
      elseif a == keys.up or a == keys.down then
        local schritt = a == keys.up and -1 or 1
        local i = wahl + schritt
        while liste[i] and not liste[i].aktion do i = i + schritt end
        if liste[i] and liste[wahl].aktion then
          wahl = i
          oben = math.max(math.min(oben, wahl - 1), wahl - platz)
        else
          oben = oben + schritt
        end
      end
    end
    if gewaehlt and gewaehlt.aktion then
      if gewaehlt.aktion() == "zurueck" then return end
      if takt then timer = os.startTimer(takt) end
    end
  end
end

local function frage(titel, ...)
  local zeilen, ja = {}, false
  for _, text in ipairs({ ... }) do zeilen[#zeilen + 1] = { text = text } end
  zeilen[#zeilen + 1] = { text = "" }
  zeilen[#zeilen + 1] = { text = "Nein, zurueck", aktion = function() return "zurueck" end }
  zeilen[#zeilen + 1] = { text = "Ja", farbe = colors.orange, aktion = function()
    ja = true
    return "zurueck"
  end }
  menue(titel, function() return zeilen end)
  return ja
end

local function sagen(titel, ...)
  local zeilen = {}
  for _, text in ipairs({ ... }) do zeilen[#zeilen + 1] = { text = text } end
  zeilen[#zeilen + 1] = { text = "" }
  zeilen[#zeilen + 1] = { text = "OK", aktion = function() return "zurueck" end }
  menue(titel, function() return zeilen end)
end

local function eingabe(titel, text, zeichen)
  term.setBackgroundColor(colors.black)
  term.clear()
  titelleiste(term, titel, (term.getSize()))
  term.setCursorPos(1, 3)
  print(text)
  write("> ")
  return read(zeichen)
end

local function umbrechen(text, b)
  local zeilen, zeile = {}, ""
  for wort in text:gmatch("%S+") do
    if #zeile + #wort + 1 > b and zeile ~= "" then
      zeilen[#zeilen + 1] = zeile
      zeile = "  " .. wort
    else
      zeile = zeile == "" and wort or zeile .. " " .. wort
    end
  end
  zeilen[#zeilen + 1] = zeile
  return zeilen
end

local function neuStarten()
  if fs.exists("updater_stand") and update then fs.delete("updater_stand") end
  os.reboot()
end

-- ---------- Eingebaute Programme ----------
local system = {}
local rechner = {}  -- andere Computer: ID -> { name, script, extra, letzte }

local function oeffnen(id)
  tun(function()
    local app = finden(id)
    if not app and system[id] then
      app = { id = id, art = "system", titel = system[id][1], lauf = system[id][4] }
      apps[#apps + 1] = app
      starten(app)
      if not app.co then return end
    elseif app and not app.co and not app.wieder then
      starten(app)
    end
    if app then nachVorn(app) end
  end)
end

local function monitoreWaehlen(app)
  menue("Monitore: " .. app.titel, function()
    local zeilen = { { text = "Antippen = Monitor zuteilen oder zurueckgeben" }, { text = "" } }
    for _, name in ipairs(peripheral.getNames()) do
      if peripheral.getType(name) == "monitor" then
        local meiner = monitorErlaubt(app, name)
        local besitzer = cfg.monitor[name]
        besitzer = besitzer and cfg.apps[besitzer] and besitzer or k.haupt
        zeilen[#zeilen + 1] = { text = name, rechts = infoVon(besitzer)[1],
          farbeRechts = meiner and colors.lime, aktion = function()
            local neu = not meiner and app.id or nil
            if neu == k.haupt then neu = nil end
            tun(function()
              cfg.monitor[name] = neu
              sichern()
              monitorLeeren(name)
              for _, id in ipairs({ besitzer, neu or k.haupt }) do
                local wer = finden(id)
                if wer and wer.co then starten(wer) end
              end
            end)
            os.queueEvent("bomber_neu")
          end }
      end
    end
    if #zeilen == 2 then zeilen[3] = { text = "Kein Monitor angeschlossen.", farbe = colors.orange } end
    zeilen[#zeilen + 1] = { text = "" }
    zeilen[#zeilen + 1] = { text = "Ohne Monitor laeuft es hier im Fenster." }
    return zeilen
  end, 1)
end

local function programmSeite(name)
  local info = infoVon(name)
  menue(info[1], function()
    local app = finden(name)
    local zeilen = { { text = info[4] }, { text = "Script: " .. name }, { text = "" } }
    local function neu(text, aktion, farbe) zeilen[#zeilen + 1] = { text = text, aktion = aktion, farbe = farbe } end
    if NUR_ALLEIN[name] then
      zeilen[#zeilen + 1] = { text = "Braucht einen eigenen Computer ohne BomberOS,", farbe = colors.orange }
      zeilen[#zeilen + 1] = { text = "damit den Reaktor nichts stoert.", farbe = colors.orange }
      return zeilen
    end
    if app then
      neu("Oeffnen", function() oeffnen(name) end)
      neu("Neu starten", function() tun(function() starten(app) end) end)
      neu("Monitore", function() monitoreWaehlen(app) end)
      if app.co then neu("Beenden", function() tun(function() beenden(app) end) end) end
    else
      neu("Installieren", function()
        local inhalt, grund = k.herunterladen(name .. ".lua")
        if not inhalt or not load(inhalt, "@" .. name, "t", {}) then
          return sagen("Fehler", "Download ging nicht:", grund or "Datei ist fehlerhaft")
        end
        if #inhalt - #(k.lesen(name .. ".lua") or "") + 4000 > fs.getFreeSpace("/") then
          return sagen("Fehler", "Zu wenig Platz auf diesem Computer.")
        end
        k.schreiben(name .. ".lua", inhalt)
        cfg.apps[name] = true
        sichern()
        tun(function() scriptStarten(name, "extra") end)
        melden(info[1] .. " ist installiert")
        return "zurueck"
      end, colors.lime)
    end
    if name == k.haupt then
      zeilen[#zeilen + 1] = { text = "" }
      zeilen[#zeilen + 1] = { text = "Das ist das Hauptprogramm dieses Computers." }
      return zeilen
    end
    if app then
      neu("Entfernen", function()
        if not frage(info[1] .. " entfernen?", "Einstellungen des Programms bleiben erhalten.") then return end
        tun(function()
          beenden(app)
          entfernen(app)
          cfg.apps[name] = nil
          for mon, besitzer in pairs(cfg.monitor) do
            if besitzer == name then cfg.monitor[mon] = nil end
          end
          sichern()
          if fs.exists(name .. ".lua") then fs.delete(name .. ".lua") end
        end)
        return "zurueck"
      end, colors.orange)
    end
    neu("Zum Hauptprogramm machen", function()
      if not frage("Hauptprogramm wechseln?", infoVon(k.haupt)[1] .. " wird durch " .. info[1] .. " ersetzt.",
        "Der Computer startet danach neu.") then return end
      cfg.apps[name] = nil
      for mon, besitzer in pairs(cfg.monitor) do
        if besitzer == name then cfg.monitor[mon] = nil end
      end
      sichern()
      k.schreiben("updater_wahl", name)
      os.reboot()
    end)
    return zeilen
  end, 1)
end

local function programme()
  print("Lade Liste...")
  local text, grund = k.herunterladen("liste.txt")
  if not text then return sagen("Programme", "Liste nicht ladbar:", tostring(grund)) end
  menue("Programme", function()
    local zeilen = {}
    for name in text:gmatch("[%w_%-]+") do
      local app = finden(name)
      zeilen[#zeilen + 1] = { text = infoVon(name)[1],
        rechts = NUR_ALLEIN[name] and "nur allein" or name == k.haupt and "Hauptprogramm"
          or app and "installiert" or "",
        farbeRechts = app and colors.lime, aktion = function() programmSeite(name) end }
    end
    return zeilen
  end, 2)
end

local function einstellungen()
  menue("Einstellungen", function()
    return {
      { text = "Name", rechts = os.getComputerLabel() or "Computer " .. ICH, aktion = function()
        local name = eingabe("Name", "Wie soll der Computer heissen?")
        if name:find("%S") then os.setComputerLabel(name:sub(1, 30)) end
      end },
      { text = "Farbe", rechts = FARBEN[cfg.farbe][1], aktion = function()
        cfg.farbe = cfg.farbe % #FARBEN + 1
        sichern()
      end },
      { text = "Nach dem Start zeigen", rechts = cfg.start == "haupt" and infoVon(k.haupt)[1] or "Desktop",
        aktion = function()
          cfg.start = cfg.start == "haupt" and "desktop" or "haupt"
          sichern()
        end },
      { text = "Updates", rechts = cfg.auto and "von selbst" or "nur melden", aktion = function()
        cfg.auto = not cfg.auto
        sichern()
      end },
      { text = "Passwort fuer Funkbefehle", rechts = k.passwort and "gesetzt" or "keins", aktion = function()
        local eins = eingabe("Passwort", "Muss auf allen Computern gleich sein. Leer = ausschalten.", "*")
        if eingabe("Passwort", "Bitte noch einmal:", "*") ~= eins then
          return sagen("Passwort", "Das war nicht gleich, nichts geaendert.")
        end
        if not frage("Passwort speichern?", eins == "" and "Der Schutz ist danach AUS: andere Spieler"
          or "Alle anderen Computer brauchen dasselbe.", eins == "" and "koennen dann Funkbefehle senden." or
          "Der Computer startet neu.") then return end
        k.schreiben("bomber_passwort", eins)
        os.reboot()
      end },
      { text = "" },
      { text = "BomberOS ausschalten", farbe = colors.orange, aktion = function()
        if not frage("BomberOS ausschalten?", "Danach laeuft nur noch " .. infoVon(k.haupt)[1] .. ".",
          "Wieder an: beim Start O druecken.") then return end
        fs.delete(AN_DATEI)
        os.reboot()
      end },
      { text = "" },
      { text = "BomberOS " .. VERSION .. ", Stand " .. k.stand:sub(1, 7) },
      { text = "Computer-ID " .. ICH .. ", " .. math.floor(fs.getFreeSpace("/") / 1024) .. " KB frei" },
    }
  end)
end

local function dateiSeite(pfad)
  menue(pfad, function()
    local zeilen = { { text = fs.getSize(pfad) .. " Bytes" }, { text = "" },
      { text = "Ansehen", aktion = function()
        if fs.getSize(pfad) > 100000 then return sagen(pfad, "Zu gross zum Ansehen.") end
        local text = {}
        for zeile in (k.lesen(pfad) or ""):gmatch("([^\n]*)\n?") do text[#text + 1] = { text = zeile } end
        menue(pfad, function() return text end)
      end } }
    if not fs.isReadOnly(pfad) then
      zeilen[#zeilen + 1] = { text = "Bearbeiten", aktion = function() shell.run("edit", "/" .. pfad) end }
      zeilen[#zeilen + 1] = { text = "Loeschen", farbe = colors.orange, aktion = function()
        if frage("Datei loeschen?", pfad, "Das geht nicht rueckgaengig zu machen.") then
          fs.delete(pfad)
          return "zurueck"
        end
      end }
    end
    return zeilen
  end)
end

local function dateien(pfad)
  menue(pfad == "" and "Dateien" or pfad, function()
    local ordner, rest = {}, {}
    for _, name in ipairs(fs.list(pfad)) do
      local ganz = fs.combine(pfad, name)
      if fs.isDir(ganz) then
        ordner[#ordner + 1] = { text = name .. "/", farbe = colors.lightBlue, aktion = function() dateien(ganz) end }
      else
        rest[#rest + 1] = { text = name, rechts = math.ceil(fs.getSize(ganz) / 1024) .. " KB",
          aktion = function() dateiSeite(ganz) end }
      end
    end
    for _, zeile in ipairs(rest) do ordner[#ordner + 1] = zeile end
    if #ordner == 0 then ordner[1] = { text = "Leer" } end
    return ordner
  end)
end

local function netzwerk()
  menue("Netzwerk", function()
    local ids, zeilen = {}, {}
    for id in pairs(rechner) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
      local r = rechner[id]
      local an = os.clock() - r.letzte < 16
      zeilen[#zeilen + 1] = { text = r.name or "Computer " .. id,
        rechts = infoVon(r.script)[1] .. (r.extra > 0 and " +" .. r.extra or "") .. (an and "  An" or "  Weg"),
        farbeRechts = an and colors.lime or colors.red, aktion = function()
          if r.script == "fissionreactor_mekansim" then
            return sagen("Netzwerk", "Der Reaktor-Computer laesst sich nur", "von Hand neu starten.")
          end
          if not frage("Neu starten?", r.name or "Computer " .. id) then return end
          rednet.broadcast(k.schutz().unterschreiben({ typ = "neustart", id = ICH, nr = os.epoch("utc"),
            ziele = { [id] = true } }), FUNK)
          melden("Neustart gesendet")
        end }
    end
    if #zeilen == 0 then
      zeilen = { { text = "Noch kein anderer Computer gehoert." }, { text = "Er braucht den Updater und ein Modem." } }
    end
    return zeilen
  end, 2)
end

local function aufgaben()
  menue("Aufgaben", function()
    local zeilen = {}
    for _, app in ipairs(apps) do
      if app.art ~= "dienst" and app.id ~= "desktop" then
        local minuten = math.floor((os.clock() - app.seit) / 60)
        zeilen[#zeilen + 1] = { text = app.titel,
          rechts = app.co and "laeuft " .. minuten .. " min" or app.fehler and "abgestuerzt" or "beendet",
          farbeRechts = app.co and colors.lime or app.fehler and colors.red, aktion = function()
            menue(app.titel, function()
              return {
                { text = "Nach vorn holen", aktion = function() oeffnen(app.id) end },
                { text = "Neu starten", aktion = function()
                  tun(function() starten(app) end)
                  return "zurueck"
                end },
                { text = "Beenden", farbe = colors.orange, aktion = function()
                  tun(function() beenden(app) end)
                  return "zurueck"
                end },
                { text = "" }, { text = app.fehler and "Letzter Fehler:" or "" }, { text = app.fehler or "" },
              }
            end)
          end }
      end
    end
    return zeilen
  end, 1)
end

local function neues()
  print("Lade...")
  local text, grund = k.herunterladen("NEUES.txt")
  if not text then return sagen("Neues", "Nicht ladbar:", tostring(grund)) end
  local zeilen = {}
  local b = term.getSize()
  for zeile in (text .. "\n"):gmatch("([^\n]*)\n") do
    for _, teil in ipairs(umbrechen(zeile, b - 3)) do
      zeilen[#zeilen + 1] = { text = teil, farbe = zeile:find("^%d") and colors.yellow or nil }
    end
  end
  menue("Neues", function() return zeilen end)
end

local function ausschalten()
  menue("Ausschalten", function()
    return {
      { text = "Neu starten", aktion = neuStarten },
      { text = "Ausschalten", farbe = colors.orange, aktion = function()
        if frage("Ausschalten?", "Dann laeuft hier nichts mehr, auch nicht", infoVon(k.haupt)[1] .. ".") then
          os.shutdown()
        end
      end },
      { text = "BomberOS beenden (Konsole)", aktion = function()
        if frage("BomberOS beenden?", "Alle Programme hier halten an.", "Zurueck mit dem Befehl: reboot") then
          ende = "ende"
        end
      end },
    }
  end)
end

system.programme = { "Programme", "laden", colors.blue, programme }
system.aufgaben = { "Aufgaben", "balken", colors.blue, aufgaben }
system.netzwerk = { "Netzwerk", "netz", colors.blue, netzwerk }
system.dateien = { "Dateien", "ordner", colors.orange, function() dateien("") end }
system.neues = { "Neues", "brief", colors.cyan, neues }
system.konsole = { "Konsole", "konsole", colors.gray, function() shell.run("shell") end }
system.einstellungen = { "Settings", "zahnrad", colors.gray, einstellungen }
system.aus = { "Power", "aus", colors.red, ausschalten }
local REIHENFOLGE = { "programme", "aufgaben", "netzwerk", "dateien", "neues", "konsole", "einstellungen", "aus" }

-- ---------- Desktop ----------
-- Ein Symbol ist 5 mal 3 Zeichen gross, jedes Zeichen besteht aus 2 mal 3 Pixeln
local function symbolZeichnen(ziel, x, y, symbol, farbe, hintergrund)
  local zeilen = {}
  for zeile in SYMBOL[symbol]:gmatch("[^/]+") do zeilen[#zeilen + 1] = zeile end
  local function pixel(px, py)  -- 0 = Hintergrund, 1 = Kachel, 2 = Symbol
    if (px == 1 or px == 10) and (py == 1 or py == 9) then return 0 end
    local zeile = zeilen[py - 1]
    return zeile and px > 2 and px < 9 and zeile:sub(px - 2, px - 2) == "#" and 2 or 1
  end
  local palette = { [0] = hintergrund, farbe, colors.white }
  for zy = 0, 2 do
    for zx = 0, 4 do
      local p, andere = {}, nil
      for i = 0, 5 do p[i] = pixel(zx * 2 + i % 2 + 1, zy * 3 + math.floor(i / 2) + 1) end
      local zeichen = 128
      for i = 0, 4 do
        if p[i] ~= p[5] then
          zeichen = zeichen + 2 ^ i
          andere = p[i]
        end
      end
      ziel.setCursorPos(x + zx, y + zy)
      ziel.setBackgroundColor(palette[p[5]])
      ziel.setTextColor(palette[andere or p[5]])
      ziel.write(string.char(zeichen))
    end
  end
end

local function sterne(ziel, b, h)
  ziel.setBackgroundColor(colors.black)
  ziel.clear()
  ziel.setTextColor(colors.gray)
  for i = 1, math.floor(b * h / 28) do
    ziel.setCursorPos(i * 37 % b + 1, i * 11 % (h - 1) + 2)
    ziel.write(i % 3 == 0 and "+" or ".")
  end
end

local hochgefahren = false
local function startbild()
  hochgefahren = true
  local b, h = term.getSize()
  local y = math.floor(h / 2) - 3
  sterne(term, b, h)
  symbolZeichnen(term, math.floor(b / 2) - 1, y, "bombe", akzent(), colors.black)
  local function mitte(zeile, text, farbe)
    term.setBackgroundColor(colors.black)
    term.setTextColor(farbe)
    term.setCursorPos(math.floor((b - #text) / 2) + 1, zeile)
    term.write(text)
  end
  mitte(y + 4, " B O M B E R  O S ", colors.white)
  local lang = 20
  for i = 1, lang do
    term.setCursorPos(math.floor((b - lang) / 2) + 1, y + 6)
    term.setBackgroundColor(akzent())
    term.write((" "):rep(i))
    term.setBackgroundColor(colors.gray)
    term.write((" "):rep(lang - i))
    sleep(0.05)
  end
end

local function desktop()
  if not hochgefahren then startbild() end
  local wahl, seite = 1, 1
  while true do
    local liste = { k.haupt }
    for _, app in ipairs(apps) do
      if app.art == "extra" then liste[#liste + 1] = app.id end
    end
    for _, id in ipairs(REIHENFOLGE) do liste[#liste + 1] = id end

    local b, h = term.getSize()
    local spalten = math.max(1, math.floor(b / 12))
    local reihen = math.max(1, math.floor((h - 1) / 5))
    local proSeite = spalten * reihen
    local seiten = math.ceil(#liste / proSeite)
    seite = math.max(1, math.min(seite, seiten))
    local zelle = math.floor(b / spalten)
    local oben = h - 1 - reihen * 5 >= 1 and 3 or 2

    local win = window.create(term.current(), 1, 1, b, h, false)
    sterne(win, b, h)
    titelleiste(win, "BomberOS  " .. (os.getComputerLabel() or "Computer " .. ICH), b)
    local datum = os.date("%d.%m.%Y")
    if b >= 40 then
      win.setBackgroundColor(akzent())
      win.setCursorPos(b - #datum, 1)
      win.write(datum)
    end
    if seiten > 1 then
      local text = "< " .. seite .. "/" .. seiten .. " >"
      win.setBackgroundColor(colors.black)
      win.setTextColor(colors.lightGray)
      win.setCursorPos(b - #text, h)
      win.write(text)
    end
    local knoepfe = {}
    for i = (seite - 1) * proSeite + 1, math.min(#liste, seite * proSeite) do
      local id = liste[i]
      local platz = (i - 1) % proSeite
      local x = platz % spalten * zelle + 1
      local y = math.floor(platz / spalten) * 5 + oben
      local info = system[id] or infoVon(id)
      local app = finden(id)
      symbolZeichnen(win, x + math.floor((zelle - 5) / 2), y, info[2], info[3], colors.black)
      local name = kuerzen(info[1], zelle - 2)
      win.setCursorPos(x + math.floor((zelle - #name) / 2), y + 3)
      win.setBackgroundColor(i == wahl and akzent() or colors.black)
      win.setTextColor(i == wahl and colors.white or app and app.fehler and colors.red or app and app.co and colors.lime
        or system[id] and colors.white or colors.lightGray)
      win.write(name)
      knoepfe[#knoepfe + 1] = { x = x, y = y, i = i, id = id }
    end
    win.setVisible(true)

    local timer = os.startTimer(1)
    local event, a, x, y = os.pullEvent()
    os.cancelTimer(timer)
    if event == "mouse_click" then
      if seiten > 1 and y == h and x > b - 8 then
        seite = seite + (x < b - 3 and -1 or 1)
      else
        for _, knopf in ipairs(knoepfe) do
          if x >= knopf.x and x < knopf.x + zelle and y >= knopf.y and y < knopf.y + 4 then
            wahl = knopf.i
            oeffnen(knopf.id)
          end
        end
      end
    elseif event == "mouse_scroll" then
      seite = seite + a
    elseif event == "key" then
      if a == keys.enter and liste[wahl] then
        oeffnen(liste[wahl])
      else
        local weit = a == keys.left and -1 or a == keys.right and 1 or a == keys.up and -spalten
          or a == keys.down and spalten
        if weit and liste[wahl + weit] then
          wahl = wahl + weit
          seite = math.ceil(wahl / proSeite)
        end
      end
    end
  end
end
system.desktop = { "Desktop", "info", colors.blue, desktop }

-- ---------- Taskleiste ----------
local knoepfe = {}

local function leisteZeichnen()
  knoepfe = {}
  local x = 1
  local function feld(text, hinten, vorne, aktion)
    bild.setBackgroundColor(hinten)
    bild.setTextColor(vorne)
    bild.write(text)
    if aktion then knoepfe[#knoepfe + 1] = { von = x, bis = x + #text - 1, aktion = aktion } end
    x = x + #text
  end
  bild.setCursorPos(1, hoehe)
  feld(breite < 40 and " B " or " Bomber ", akzent(), colors.white, function() oeffnen("desktop") end)
  local uhr = " " .. os.date("%H:%M") .. " "
  local neu = update and " UPDATE " or ""
  local platz = breite - #uhr - #neu - x + 1
  if hinweis and os.clock() < hinweisBis then
    local text = kuerzen(" " .. hinweis, platz)
    feld(text .. (" "):rep(platz - #text), colors.gray, colors.yellow)
  else
    hinweis = nil
    local offen = {}
    for _, app in ipairs(apps) do
      if app.id ~= "desktop" and app.art ~= "dienst" then offen[#offen + 1] = app end
    end
    -- Hoechstens so viele, dass jeder Name lesbar bleibt. Das sichtbare Programm ist immer dabei
    local anzahl = math.max(1, math.min(#offen, math.floor(platz / 7)))
    local weite = math.min(14, math.floor(platz / anzahl))
    local erstes = 1
    for i, app in ipairs(offen) do
      if app == vorn and i > anzahl then erstes = i - anzahl + 1 end
    end
    for i = erstes, math.min(#offen, erstes + anzahl - 1) do
      local app = offen[i]
      local text = " " .. app.titel:sub(1, weite - 2)
      feld(text .. (" "):rep(weite - #text), app == vorn and colors.black or colors.gray,
        app.fehler and colors.red or app.co and colors.white or colors.lightGray, function() oeffnen(app.id) end)
    end
    feld((" "):rep(breite - #uhr - #neu - x + 1), colors.gray, colors.white)
  end
  if update then feld(neu, colors.yellow, colors.black, neuStarten) end
  feld(uhr, colors.gray, colors.white)
  if vorn and vorn.win then vorn.win.restoreCursor() end
end

-- ---------- Dienste im Hintergrund ----------
local function netzDienst()
  while true do
    local _, _, n, protokoll = os.pullEvent("rednet_message")
    if protokoll == FUNK and type(n) == "table" and n.typ == "status" and type(n.id) == "number"
       and type(n.script) == "string" and n.id ~= ICH then
      rechner[n.id] = { script = n.script, name = type(n.name) == "string" and n.name or nil,
        extra = type(n.extra) == "table" and #n.extra or 0, letzte = os.clock() }
    end
  end
end

local function holen(adresse)
  local antwort = http and http.get(adresse)
  if not antwort then return nil end
  local inhalt = antwort.readAll():gsub("\r\n", "\n")
  antwort.close()
  return inhalt
end

-- Meldet nur, wenn sich etwas geaendert hat, das auf diesem Computer laeuft
local function updateDienst()
  local geprueft = k.stand
  while k.stand ~= "main" do
    sleep(30)
    local refs = holen("https://github.com/" .. PROJEKT .. "/info/refs?service=git-upload-pack")
    local nummer = refs and refs:match("(%x+) refs/heads/main")
    nummer = nummer and #nummer >= 40 and nummer:sub(-40)
    if nummer and nummer ~= geprueft and not update then
      local alles = true
      local meine = { bomber_os = k.osText }
      meine[k.haupt] = k.lesen(k.haupt .. ".lua")
      for name in pairs(cfg.apps) do meine[name] = k.lesen(name .. ".lua") end
      for name, alt in pairs(meine) do
        local neu = holen("https://raw.githubusercontent.com/" .. PROJEKT .. "/" .. nummer .. "/" .. name .. ".lua")
        if not neu then alles = false elseif neu ~= alt then update = true end
      end
      if alles then geprueft = nummer end
      if update then
        melden(cfg.auto and "Update da, Neustart..." or "Update da: auf UPDATE druecken")
        if cfg.auto then
          sleep(3)
          neuStarten()
        end
      end
    end
  end
  while true do os.pullEvent("bomber_nie") end
end

-- ---------- Los geht es ----------
if bild.isColor and bild.isColor() then
  for farbe, wert in pairs(DESIGN) do bild.setPaletteColor(farbe, wert) end
end
bild.setBackgroundColor(colors.black)
bild.clear()
bild.setCursorBlink(false)

-- Der Status an die Infozentrale geht auch an Programme auf diesem Computer
k.senden = function(nachricht)
  os.queueEvent("bomber_lokal", "melden", nachricht, FUNK)
  if rednet.isOpen() then rednet.broadcast(nachricht, FUNK) end
end

local uhr = os.startTimer(1)
local desk = { id = "desktop", art = "system", titel = "Desktop", lauf = desktop }
apps[1] = desk
vorn = desk
starten(desk)
for id, lauf in pairs({ melden = function() k.melden(k.haupt) end, netz = netzDienst, update = updateDienst }) do
  local app = { id = id, art = "dienst", titel = id, lauf = lauf }
  apps[#apps + 1] = app
  starten(app)
end
local haupt = scriptStarten(k.haupt, "haupt")
do
  local namen = {}
  for name in pairs(cfg.apps) do namen[#namen + 1] = name end
  table.sort(namen)
  for _, name in ipairs(namen) do
    if not NUR_ALLEIN[name] then scriptStarten(name, "extra") end
  end
end
if cfg.start == "haupt" then nachVorn(haupt) end
leisteZeichnen()

local NUR_VORN = { key = true, key_up = true, char = true, paste = true, mouse_click = true, mouse_up = true,
  mouse_drag = true, mouse_scroll = true, terminate = true, file_transfer = true }
local FUER_MONITOR = { monitor_touch = true, monitor_resize = true }

local function naechstes()
  local _, i = finden(vorn.id)
  for schritt = 1, #apps do
    local app = apps[(i + schritt - 1) % #apps + 1]
    if app.art ~= "dienst" then return nachVorn(app) end
  end
end

local function verteilen(event, a, b, c, ...)
  if event == "timer" and a == uhr then
    uhr = os.startTimer(1)
    leisteAlt = true
    return
  elseif event == "timer" then
    for _, app in ipairs({ table.unpack(apps) }) do
      if app.wieder == a then return starten(app) end
    end
  elseif event == "term_resize" then
    breite, hoehe = bild.getSize()
    leisteAlt = true
    for _, app in ipairs(apps) do app.win.reposition(1, 1, breite, hoehe - 1) end
  elseif event == "key" and a == keys.f1 then
    return nachVorn(desk)
  elseif event == "key" and a == keys.f2 then
    return naechstes()
  elseif event == "terminate" and vorn == desk then
    return melden("Beenden geht ueber Power")
  elseif event:sub(1, 6) == "mouse_" and c == hoehe then
    if event == "mouse_click" then
      for _, knopf in ipairs(knoepfe) do
        if b >= knopf.von and b <= knopf.bis then return knopf.aktion() end
      end
    end
    return
  end
  if NUR_VORN[event] then return weiter(vorn, event, a, b, c, ...) end
  local absender
  if event == "bomber_lokal" then
    absender, event, a = a, "rednet_message", ICH
  end
  for _, app in ipairs({ table.unpack(apps) }) do
    if app.id ~= absender and not (FUER_MONITOR[event] and not monitorErlaubt(app, a)) then
      weiter(app, event, a, b, c, ...)
      if ende then return end
    end
  end
end

while not ende do
  verteilen(os.pullEventRaw())
  while auftraege[1] and not ende do
    table.remove(auftraege, 1)()
    leisteAlt = true
  end
  if leisteAlt and not ende then
    leisteAlt = false
    leisteZeichnen()
  end
end

if vorn and vorn.win then vorn.win.setVisible(false) end
term.redirect(bild)
term.setBackgroundColor(colors.black)
term.setTextColor(colors.white)
term.clear()
term.setCursorPos(1, 1)
return ende

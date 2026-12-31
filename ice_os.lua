-- ICEOS: Desktop, Taskleiste und mehrere Programme gleichzeitig auf einem Computer
-- Gross: als Script "ice_os" gewaehlt, der Haupt-Computer. Er verwaltet alle anderen
-- Klein: laeuft neben einem anderen Script und laesst sich vom Haupt-Computer aus bedienen
-- Einstellungen stehen in "os_apps". k kommt vom Kern: haupt (nil = gross), stand, text, extra, adresse ...
local k = ...
local VERSION = "2.1"
local GROSS = k.haupt == nil
local PROJEKT = "iicescout/BomberComputer"
local CFG_DATEI, AN_DATEI, FUNK = "os_apps", "os_an", "bombernetz"
local ICH = os.getComputerID()
local WIR = "bomberos"  -- so heisst IceOS selbst, wenn ihm ein Monitor gehoert. Steht so in gespeicherten Einstellungen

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
  flocke = "#.##.#/..##../######/.#..#./######/..##../#.##.#",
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
-- Diese zeigen sich nur auf einem Monitor. Ohne Monitor bekommen sie ihr Fenster als Monitor vorgesetzt
local BRAUCHT_MONITOR = { info_zentrale = true, musik_haupt = true }
-- Sicherheit geht vor: diese Scripts laufen nur allein, ohne IceOS
local NUR_ALLEIN = { fissionreactor_mekansim = true, fusionreactor_mekanism = true }

local function infoVon(name) return INFO[name] or { name, "info", colors.blue, "Script aus dem Projekt" } end

-- ---------- Einstellungen ----------
-- apps = zusaetzliche Programme, monitor = Monitor -> Programm
-- Ohne Eintrag gehoert ein Monitor dem Hauptprogramm, beim Haupt-Computer IceOS
local cfg = { apps = {}, monitor = {}, farbe = 1, start = "desktop", auto = false }
do
  local alt = textutils.unserialize(k.lesen(CFG_DATEI) or "")
  if type(alt) == "table" then
    for name, wert in pairs(cfg) do
      if type(alt[name]) == type(wert) then cfg[name] = alt[name] end
    end
  end
  if not FARBEN[cfg.farbe] then cfg.farbe = 1 end
  if k.haupt then cfg.apps[k.haupt] = nil end
end
local function sichern()
  k.auto = cfg.auto  -- steht so auch im Status fuer den Haupt-Computer
  k.schreiben(CFG_DATEI, textutils.serialize(cfg))
end
k.auto = cfg.auto
local function akzent() return FARBEN[cfg.farbe][2] end

-- ---------- Programme verwalten ----------
local terminal = term.current()
local bild = terminal                 -- worauf IceOS gerade zeichnet
local breite, hoehe = bild.getSize()
local anzeige = "terminal"            -- "terminal", "fern" oder der Name eines Monitors
local gegenstelle                     -- wer uns gerade fernsteuert
local tastatur, gross = false, false  -- Bildschirm-Tastatur offen, Grossbuchstaben
local TASTATUR_HOCH = 5
local apps = {}        -- alle Programme in der Reihenfolge der Taskleiste
local vorn             -- das Programm, das man gerade sieht
local auftraege = {}   -- wird nach jedem Ereignis ausgefuehrt, nie mitten in einem Programm
local ende             -- "ende" = zur Konsole, "absturz" = der Kern soll die alte Version nehmen
local hinweis, hinweisBis = nil, 0
local update = false
local leisteAlt = true      -- Taskleiste neu zeichnen

local function tun(aktion) auftraege[#auftraege + 1] = aktion end
local function melden(text) hinweis, hinweisBis, leisteAlt = text, os.clock() + 4, true end

local function finden(id)
  for i, app in ipairs(apps) do
    if app.id == id then return app, i end
  end
end

local function besitzerVon(name)
  local wer = cfg.monitor[name]
  return wer and (wer == WIR or cfg.apps[wer]) and wer or k.haupt or WIR
end
local function monitorErlaubt(app, name) return besitzerVon(name) == app.id end

local function monitore()
  local namen = {}
  for _, name in ipairs(peripheral.getNames()) do
    if peripheral.getType(name) == "monitor" then namen[#namen + 1] = name end
  end
  return namen
end

local function eigenerMonitor(app)
  for _, name in ipairs(monitore()) do
    if monitorErlaubt(app, name) then return name end
  end
end

-- Programme ohne Monitor sehen ihr eigenes Fenster als Monitor
local function braucht(app) return BRAUCHT_MONITOR[app.id] and not eigenerMonitor(app) end

-- Jedes Script bekommt seine eigenen Monitore. Funk hoeren auch die anderen Programme auf diesem Computer
local function umgebung(app)
  local p, r = {}, {}
  local ersatz = setmetatable({ setTextScale = function() end, getTextScale = function() return 1 end },
    { __index = app.win })
  local function erlaubt(name)
    return peripheral.getType(name) ~= "monitor" or monitorErlaubt(app, name)
  end
  function p.getNames()
    local namen = {}
    for _, name in ipairs(peripheral.getNames()) do
      if erlaubt(name) then namen[#namen + 1] = name end
    end
    if braucht(app) then namen[#namen + 1] = "fenster" end
    return namen
  end
  function p.getName(geraet) return geraet == ersatz and "fenster" or peripheral.getName(geraet) end
  function p.getType(name)
    if name == ersatz or name == "fenster" then return "monitor" end
    return peripheral.getType(name)
  end
  function p.isPresent(name) return name == "fenster" or peripheral.isPresent(name) and erlaubt(name) end
  function p.wrap(name)
    if name == "fenster" then return ersatz end
    if erlaubt(name) then return peripheral.wrap(name) end
  end
  function p.find(typ, filter)
    if typ ~= "monitor" then return peripheral.find(typ, filter) end
    if braucht(app) then
      if not filter or filter("fenster", ersatz) then return ersatz end
      return
    end
    return peripheral.find(typ, function(name, geraet)
      return erlaubt(name) and (not filter or filter(name, geraet))
    end)
  end
  function r.broadcast(nachricht, protokoll)
    os.queueEvent("bomber_lokal", app.id, nachricht, protokoll)
    return rednet.broadcast(nachricht, protokoll)
  end
  return setmetatable({ ICE_OS = VERSION, bomber = k.schutz(), peripheral = setmetatable(p, { __index = peripheral }),
    rednet = setmetatable(r, { __index = rednet }) }, { __index = _ENV })
end

local function nachVorn(app)
  if vorn == app then return end
  leisteAlt = true
  if vorn and vorn.win then vorn.win.setVisible(false) end
  vorn = app
  app.win.setVisible(true)
  if BRAUCHT_MONITOR[app.id] and not braucht(app) then
    melden(app.titel .. " ist auf " .. eigenerMonitor(app) .. " zu sehen")
  end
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
  if app.zu then app.zu() end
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

local function appHoehe() return hoehe - 1 - (tastatur and TASTATUR_HOCH or 0) end

local function starten(app)
  local sichtbar = vorn == app
  if app.win then app.win.setVisible(false) end
  app.win = window.create(bild, 1, 1, breite, appHoehe(), sichtbar)
  app.term, app.filter, app.fehler, app.wieder = app.win, nil, nil, nil
  -- Was so ein Programm sonst am Computer anzeigt, wuerde seinen Monitor im Fenster uebermalen
  if braucht(app) then app.term = window.create(bild, 1, 1, breite, appHoehe(), false) end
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
  app.co, app.wieder, app.fehler, app.warnung = nil, nil, nil, nil
  if app.art == "system" then return entfernen(app) end
  for _, name in ipairs(monitore()) do
    if monitorErlaubt(app, name) then monitorLeeren(name) end
  end
  if vorn == app then nachVorn((finden("desktop"))) end
  extraMelden()
end

-- ---------- Bildschirm: Terminal, Monitor oder Fernzugriff ----------
-- Bedient wird immer nur einer, die anderen zeigen einen Hinweis. Antippen holt IceOS dorthin
local lokalBis = 0  -- so lange bleibt es am Terminal, obwohl ein Monitor da ist

local function palette(ziel)
  if not (ziel.isColor and ziel.isColor()) then return end
  for farbe, wert in pairs(DESIGN) do ziel.setPaletteColor(farbe, wert) end
end

local function hinweisZeigen(ziel)
  palette(ziel)
  ziel.setBackgroundColor(colors.black)
  ziel.clear()
  ziel.setCursorBlink(false)
  local b, h = ziel.getSize()
  local wo = anzeige == "fern" and "Wird ferngesteuert" or anzeige == "terminal" and "IceOS ist am Computer"
    or "IceOS ist am Monitor"
  for i, text in ipairs({ wo, "Tippen = hier bedienen" }) do
    ziel.setTextColor(i == 1 and colors.white or colors.lightGray)
    ziel.setCursorPos(math.max(1, math.floor((b - #text) / 2) + 1), math.floor(h / 2) + i - 1)
    ziel.write(text)
  end
end

-- Der groesste Monitor, der IceOS gehoert
local function osMonitor()
  local bester, flaeche = nil, 0
  for _, name in ipairs(monitore()) do
    if besitzerVon(name) == WIR then
      local mon = peripheral.wrap(name)
      local b, h = mon.getSize()
      local skala = mon.getTextScale and mon.getTextScale() or 1
      if b and b * h * skala * skala > flaeche then bester, flaeche = name, b * h * skala * skala end
    end
  end
  return bester
end

local function anpassen()  -- alle Fenster auf die Groesse des Bildschirms bringen
  breite, hoehe = bild.getSize()
  for _, app in ipairs(apps) do
    if app.win then app.win.reposition(1, 1, breite, appHoehe(), bild) end
  end
  if vorn and vorn.win then vorn.win.redraw() end
  leisteAlt = true
  os.queueEvent("bomber_groesse")
end

local function tastaturSetzen(an)
  if tastatur == an then return end
  tastatur, gross = an, false
  anpassen()
end

local function anzeigeSetzen(neu)
  if gegenstelle and neu ~= "fern" then
    gegenstelle.beenden()
    gegenstelle = nil
  end
  anzeige, tastatur = neu, false
  if neu == "terminal" then
    bild = terminal
  elseif neu == "fern" then
    bild = window.create(terminal, 1, 1, gegenstelle.b, gegenstelle.h, false)
  else
    bild = peripheral.wrap(neu)
    for _, skala in ipairs({ 2, 1.5, 1, 0.5 }) do  -- so gross wie moeglich, aber alles muss draufpassen
      bild.setTextScale(skala)
      local b, h = bild.getSize()
      if b >= 36 and h >= 17 then break end
    end
  end
  palette(bild)
  bild.setBackgroundColor(colors.black)
  bild.clear()
  bild.setCursorBlink(false)
  if neu ~= "terminal" then hinweisZeigen(terminal) end
  local mon = osMonitor()
  if mon and mon ~= neu then hinweisZeigen(peripheral.wrap(mon)) end
  anpassen()
end

-- Stimmt der Bildschirm noch? Monitore koennen dazukommen, abgebaut oder vergeben werden
local function anzeigePruefen()
  if anzeige == "fern" then return end
  local mon = osMonitor()
  if anzeige ~= "terminal" and anzeige ~= mon then
    anzeigeSetzen(mon or "terminal")
  elseif anzeige == "terminal" and mon and os.clock() >= lokalBis then
    anzeigeSetzen(mon)
  end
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
    titelleiste(win, "< " .. titel, #liste > platz and b - 8 or b)
    if #liste > platz then  -- am Monitor gibt es kein Mausrad
      win.setBackgroundColor(akzent())
      win.setTextColor(colors.white)
      win.setCursorPos(b - 7, 1)
      win.write(" \30   \31  ")
    end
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
      if y == 1 and #liste > platz and x > b - 8 then
        oben = oben + (x > b - 4 and 1 or -1) * math.max(1, platz - 2)
      elseif y == 1 then
        return
      end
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

-- Am Monitor geht die Bildschirm-Tastatur von allein auf
local function eingabe(titel, text, zeichen, vorgabe)
  local auf = anzeige ~= "terminal" and anzeige ~= "fern"
  if auf then tun(function() tastaturSetzen(true) end) end
  term.setBackgroundColor(colors.black)
  term.setTextColor(colors.white)
  term.clear()
  titelleiste(term, titel, (term.getSize()))
  term.setCursorPos(1, 3)
  print(text)
  write("> ")
  local antwort = read(zeichen, nil, nil, vorgabe)
  if auf then tun(function() tastaturSetzen(false) end) end
  return antwort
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
local RECHNER_DATEI = "os_rechner"
local rechner = {}  -- andere Computer: ID -> { name, script, extra, os, echt, letzte }. echt = gleiche Adresse
do
  local alt = textutils.unserialize(k.lesen(RECHNER_DATEI) or "")
  for id, r in pairs(type(alt) == "table" and alt or {}) do
    if type(id) == "number" and type(r) == "table" and type(r.script) == "string" then
      rechner[id] = { script = r.script, name = r.name, os = r.os, extra = 0, echt = true, letzte = -1000 }
    end
  end
end

local function rechnerSichern()
  local merken = {}
  for id, r in pairs(rechner) do
    if r.echt then merken[id] = { script = r.script, name = r.name, os = r.os } end
  end
  k.schreiben(RECHNER_DATEI, textutils.serialize(merken))
end

local function laeuft(r) return r ~= nil and os.clock() - r.letzte < 16 end
local function nameVon(id) return rechner[id] and rechner[id].name or "Computer " .. id end

local siegel = k.schutz()
local function funken(n)
  n.id, n.nr = ICH, k.nummer()
  rednet.broadcast(siegel.unterschreiben(n), FUNK)
end

-- Neustart fuer mehrere. Die Notabschaltung am Fission-Reaktor darf nie ausfallen
local function neustartSenden(ids, laden)
  local ziele, anzahl = {}, 0
  for _, id in ipairs(ids) do
    local r = rechner[id]
    if r and r.echt and laeuft(r) and r.script ~= "fissionreactor_mekansim" then
      ziele[id], anzahl = true, anzahl + 1
    end
  end
  if anzahl > 0 then funken({ typ = "neustart", ziele = ziele, update = laden or nil }) end
  melden((laden and "Update" or "Neustart") .. " an " .. anzahl .. " gesendet")
end

-- ---------- Gruppen: von Hand sortierte Teile des Netzwerks, nur auf dem Haupt-Computer ----------
local GRUPPEN_DATEI = "os_gruppen"
local gruppen = {}  -- { name, haupt = ID oder nil, ids = { ... } }, jeder Computer ist hoechstens in einer
do
  local alt, schon = textutils.unserialize(k.lesen(GRUPPEN_DATEI) or ""), {}
  for _, g in ipairs(type(alt) == "table" and alt or {}) do
    if type(g) == "table" and type(g.name) == "string" and type(g.ids) == "table" then
      local neu = { name = g.name, ids = {} }
      for _, id in ipairs(g.ids) do
        if type(id) == "number" and not schon[id] then
          schon[id] = true
          neu.ids[#neu.ids + 1] = id
          if g.haupt == id then neu.haupt = id end
        end
      end
      gruppen[#gruppen + 1] = neu
    end
  end
end
local function gruppenSichern() k.schreiben(GRUPPEN_DATEI, textutils.serialize(gruppen)) end

local function gruppeVon(id)
  for _, g in ipairs(gruppen) do
    for i, wer in ipairs(g.ids) do
      if wer == id then return g, i end
    end
  end
end

-- g = nil: der Computer gehoert danach zu keiner Gruppe
local function zuweisen(id, g)
  local alt, stelle = gruppeVon(id)
  if alt == g then return end
  if alt then
    table.remove(alt.ids, stelle)
    if alt.haupt == id then alt.haupt = nil end
  end
  if g then
    g.ids[#g.ids + 1] = id
    -- Eine Zentrale wird von allein zum Haupt der Gruppe
    local script = rechner[id] and rechner[id].script or ""
    if not g.haupt and (script:find("zentrale") or script:find("haupt")) then g.haupt = id end
  end
  gruppenSichern()
end

-- Erst der Haupt, dann die Subs in der Reihenfolge von Hand
local function mitglieder(g)
  local ids = { g.haupt }
  for _, id in ipairs(g.ids) do
    if id ~= g.haupt then ids[#ids + 1] = id end
  end
  return ids
end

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

-- wer = Name des Programms oder WIR
local function monitoreWaehlen(wer)
  local titel = wer == WIR and "IceOS" or infoVon(wer)[1]
  menue("Monitore: " .. titel, function()
    local zeilen = { { text = "Antippen = zuteilen oder zurueckgeben" }, { text = "" } }
    for _, name in ipairs(monitore()) do
      local besitzer = besitzerVon(name)
      zeilen[#zeilen + 1] = { text = name, rechts = besitzer == WIR and "IceOS" or infoVon(besitzer)[1],
        farbeRechts = besitzer == wer and colors.lime, aktion = function()
          tun(function()
            cfg.monitor[name] = besitzer ~= wer and wer or nil
            local neu = besitzerVon(name)
            if neu == besitzer then return end
            sichern()
            monitorLeeren(name)
            for _, id in ipairs({ besitzer, neu }) do
              local app = finden(id)
              if app and app.co then starten(app) end
            end
            anzeigePruefen()
          end)
          os.queueEvent("bomber_neu")
        end }
    end
    if #zeilen == 2 then zeilen[3] = { text = "Kein Monitor angeschlossen.", farbe = colors.orange } end
    zeilen[#zeilen + 1] = { text = "" }
    zeilen[#zeilen + 1] = { text = wer == WIR and "Der groesste davon zeigt IceOS." or "Ohne Monitor laeuft es im Fenster." }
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
      zeilen[#zeilen + 1] = { text = "Braucht einen eigenen Computer ohne IceOS,", farbe = colors.orange }
      zeilen[#zeilen + 1] = { text = "damit den Reaktor nichts stoert.", farbe = colors.orange }
      return zeilen
    end
    if app then
      neu("Oeffnen", function() oeffnen(name) end)
      neu("Neu starten", function() tun(function() starten(app) end) end)
      neu("Monitore", function() monitoreWaehlen(name) end)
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
    if GROSS then return zeilen end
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
    for name in text:gsub("ice_os", ""):gmatch("[%w_%-]+") do
      local app = finden(name)
      zeilen[#zeilen + 1] = { text = infoVon(name)[1],
        rechts = NUR_ALLEIN[name] and "nur allein" or name == k.haupt and "Hauptprogramm"
          or app and "installiert" or "",
        farbeRechts = app and colors.lime, aktion = function() programmSeite(name) end }
    end
    return zeilen
  end, 2)
end

-- ---------- Netzwerk-Adresse ----------
-- Prueft den Spielernamen am Player Detector, sonst bei Mojang. Gibt die richtige Schreibweise zurueck
local function spielerPruefen(name)
  local detector = peripheral.find("playerDetector") or peripheral.find("player_detector")
  local ok, online = pcall(function() return detector.getOnlinePlayers() end)
  for _, spieler in pairs(ok and type(online) == "table" and online or {}) do
    if tostring(spieler):lower() == name:lower() then return tostring(spieler) end
  end
  local antwort = http and http.get("https://api.mojang.com/users/profiles/minecraft/" .. name)
  if not antwort then return end
  local inhalt = textutils.unserializeJSON(antwort.readAll() or "")
  antwort.close()
  return type(inhalt) == "table" and type(inhalt.name) == "string" and inhalt.name or nil
end

local function adresseSpeichern(adresse)
  k.schreiben("bomber_adresse", adresse)
  if fs.exists("bomber_passwort") then fs.delete("bomber_passwort") end
  if not fs.exists("detector_spieler") then k.schreiben("detector_spieler", adresse:match("^[^.]+")) end
  os.reboot()
end

local function adresseErstellen(spieler)
  for _ = 1, os.epoch("utc") % 997 do math.random() end  -- der Zeitpunkt macht den Zufall unberechenbar
  local zahlen = {}
  for i = 1, 3 do zahlen[i] = math.random(1, 9999) end
  return spieler .. "." .. table.concat(zahlen, ".")
end

local function adresseEintippen()
  local text = eingabe("Adresse", "Adresse vom Haupt-Computer, gross und klein genau so:"):gsub("%s", "")
  if text == "" then return end
  if not text:find("^[%w_]+%.%d+%.%d+%.%d+$") then
    return sagen("Adresse", "Das ist keine Adresse.", "So sieht sie aus: Name.12.34.56")
  end
  adresseSpeichern(text)
end

local function einrichten()
  local fertig = false
  local function neuesNetz()
    local name = eingabe("Dein Spielername", "Genau wie in Minecraft, gross und klein beachten:"):gsub("%s", "")
    if not name:find("^[%w_]+$") or #name < 3 or #name > 16 then
      return sagen("Spielername", "Erlaubt sind 3 bis 16 Buchstaben,", "Zahlen und Unterstriche.")
    end
    local richtig = spielerPruefen(name)
    if not richtig then
      if not frage("Spieler nicht gefunden", "Heisst du wirklich genau so?", name) then return end
    elseif richtig ~= name then
      if not frage("Meintest du das?", "Du hast getippt: " .. name, "Richtig ist:     " .. richtig) then return end
      name = richtig
    end
    local adresse = adresseErstellen(name)
    sagen("Deine Netzwerk-Adresse", adresse, "", "Gib sie auf jedem anderen Computer ein.",
      "Behalte sie fuer dich: wer sie kennt,", "kann alles steuern. Sie steht spaeter", "auch in den Settings.")
    adresseSpeichern(adresse)
  end
  menue("Willkommen bei IceOS", function()
    return {
      { text = "Hier entsteht dein Haupt-Computer." }, { text = "" },
      { text = "Neues Netzwerk erstellen", farbe = colors.lime, aktion = neuesNetz },
      { text = "Ich habe schon eine Adresse", aktion = adresseEintippen },
      { text = "" },
      { text = "Spaeter", aktion = function() return "zurueck" end },
    }
  end)
end

local function adresseSeite()
  menue("Netzwerk-Adresse", function()
    local zeilen = {}
    if not k.adresse then
      zeilen[1] = { text = "Noch keine Adresse, also kein Netzwerk.", farbe = colors.orange }
    elseif anzeige == "fern" then  -- der Fernzugriff ist mithoerbar
      zeilen[1] = { text = "Wird beim Fernzugriff nicht angezeigt.", farbe = colors.orange }
    else
      zeilen[1] = { text = k.adresse, farbe = colors.lime }
    end
    zeilen[2] = { text = "Wer sie kennt, kann alles steuern." }
    zeilen[3] = { text = "" }
    if anzeige == "fern" then return zeilen end
    if GROSS then
      zeilen[#zeilen + 1] = { text = k.adresse and "Neue Adresse erstellen" or "Netzwerk erstellen", aktion = function()
        if not k.adresse then return einrichten() end
        if not frage("Neue Adresse?", "Du musst sie danach auf jedem", "Computer neu eingeben.") then return end
        local neu = adresseErstellen(k.spieler)
        sagen("Deine neue Adresse", neu)
        adresseSpeichern(neu)
      end }
    end
    zeilen[#zeilen + 1] = { text = "Andere Adresse eintippen", aktion = adresseEintippen }
    return zeilen
  end)
end

local function einstellungen()
  menue("Einstellungen", function()
    local zeilen = {
      { text = "Name", rechts = os.getComputerLabel() or "Computer " .. ICH, aktion = function()
        local name = eingabe("Name", "Wie soll der Computer heissen?", nil, os.getComputerLabel())
        if name:find("%S") then os.setComputerLabel(name:sub(1, 30)) end
      end },
      { text = "Netzwerk-Adresse", rechts = k.adresse and "vorhanden" or "keine",
        farbeRechts = not k.adresse and colors.orange, aktion = adresseSeite },
      { text = "Monitore fuer IceOS", rechts = osMonitor() or "keiner", aktion = function() monitoreWaehlen(WIR) end },
      { text = "Farbe", rechts = FARBEN[cfg.farbe][1], aktion = function()
        cfg.farbe = cfg.farbe % #FARBEN + 1
        sichern()
      end },
      { text = "Updates", rechts = cfg.auto and "von selbst" or "nur melden", aktion = function()
        cfg.auto = not cfg.auto
        sichern()
      end },
    }
    local function neu(zeile) zeilen[#zeilen + 1] = zeile end
    if not GROSS then
      neu({ text = "Nach dem Start zeigen", rechts = cfg.start == "haupt" and infoVon(k.haupt)[1] or "Desktop",
        aktion = function()
          cfg.start = cfg.start == "haupt" and "desktop" or "haupt"
          sichern()
        end })
      neu({ text = "" })
      neu({ text = "Zum Haupt-Computer machen", aktion = function()
        if not frage("Haupt-Computer?", "Von hier verwaltest du dann alle anderen.",
          infoVon(k.haupt)[1] .. " laeuft hier weiter.") then return end
        cfg.apps[k.haupt] = true
        for _, name in ipairs(monitore()) do cfg.monitor[name] = cfg.monitor[name] or k.haupt end
        sichern()
        k.schreiben("updater_wahl", "ice_os")
        os.reboot()
      end })
      neu({ text = "IceOS ausschalten", farbe = colors.orange, aktion = function()
        if not frage("IceOS ausschalten?", "Danach laeuft nur noch " .. infoVon(k.haupt)[1] .. ".",
          "Wieder an: beim Start O druecken.") then return end
        fs.delete(AN_DATEI)
        os.reboot()
      end })
    end
    neu({ text = "" })
    neu({ text = "IceOS " .. VERSION .. (GROSS and " Haupt-Computer" or " klein") .. ", Stand " .. k.stand:sub(1, 7) })
    neu({ text = "Computer-ID " .. ICH .. ", " .. math.floor(fs.getFreeSpace("/") / 1024) .. " KB frei" })
    return zeilen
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
      if anzeige == "fern" and (name == "bomber_adresse" or name == "bomber_passwort") then
        -- nicht ueber Funk zeigen
      elseif fs.isDir(ganz) then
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

-- ---------- Fernzugriff: Bildschirm eines anderen Computers ----------
local function fernsehen(id)
  local siegelHier = k.schutz()
  local letzte, folge = os.clock(), nil
  local b, h = term.getSize()
  local function senden(was, e) funken({ typ = "fern", ziel = id, was = was, e = e, b = b, h = h }) end
  local function text(zeile1, zeile2)
    term.setBackgroundColor(colors.black)
    term.setTextColor(colors.white)
    term.clear()
    term.setCursorPos(2, 2)
    term.write(zeile1)
    term.setCursorPos(2, 4)
    term.setTextColor(colors.lightGray)
    term.write(zeile2)
  end
  text("Verbinde mit " .. nameVon(id) .. "...", "Schliessen mit dem x unten")
  senden("auf")
  local timer, takt = os.startTimer(1), 0
  while true do
    local event, a, n, protokoll, d = os.pullEvent()
    if event == "timer" and a == timer then
      timer, takt = os.startTimer(1), takt + 1
      if os.clock() - letzte > 12 then
        text("Keine Antwort von " .. nameVon(id) .. ".", "Tippen zum Schliessen")
        repeat event = os.pullEvent() until event == "mouse_click" or event == "key"
        return
      end
      if folge == nil then senden("auf") elseif takt % 3 == 0 then senden("bleib") end
    elseif event == "term_resize" then
      b, h = term.getSize()
      senden("auf")
    elseif event == "rednet_message" and protokoll == FUNK and type(n) == "table" and n.typ == "fernbild"
       and n.ziel == ICH and n.id == id and siegelHier.pruefen(n) then
      letzte = os.clock()
      if n.ende then
        text(n.ende, "Tippen zum Schliessen")
        repeat event = os.pullEvent() until event == "mouse_click" or event == "key"
        return
      end
      if n.folge ~= 1 and n.folge ~= (folge or 0) + 1 then
        senden("neu")  -- ein Bild ging verloren, einmal alles schicken
      else
        folge = n.folge
        for farbe, wert in pairs(n.farben or {}) do term.setPaletteColor(farbe, wert) end
        term.setCursorBlink(false)
        for y, zeile in pairs(n.zeilen) do
          term.setCursorPos(1, y)
          term.blit(zeile[1], zeile[2], zeile[3])
        end
        term.setCursorPos(n.x, n.y)
        term.setTextColor(colors.white)
        term.setCursorBlink(n.blinkt)
      end
    elseif folge and (event == "mouse_click" or event == "mouse_scroll" or event == "mouse_up"
       or event == "mouse_drag") then
      senden("event", { event, a, n, protokoll })
    elseif folge and (event == "char" or event == "paste" or event == "key_up") then
      senden("event", { event, a })
    elseif folge and event == "key" then
      senden("event", { event, a, n })
    end
  end
end

local function fernOeffnen(id)
  if not k.geschuetzt then
    return sagen("Fernzugriff", "Dafuer braucht dieser Computer", "eine Netzwerk-Adresse (Settings).")
  end
  tun(function()
    local app = finden("fern" .. id)
    if not app then
      app = { id = "fern" .. id, art = "system", titel = nameVon(id), lauf = function() fernsehen(id) end,
        zu = function() funken({ typ = "fern", ziel = id, was = "zu" }) end }
      apps[#apps + 1] = app
      starten(app)
    end
    nachVorn(app)
  end)
end

-- ---------- Alle Computer im Netzwerk ----------
local function verwalten(id, befehl, wert)
  funken({ typ = "verwalten", ziel = id, befehl = befehl, wert = wert })
end

local function scriptListe(titel, aktion)
  local text, grund = k.herunterladen("liste.txt")
  if not text then return sagen(titel, "Liste nicht ladbar:", tostring(grund)) end
  menue(titel, function()
    local zeilen = {}
    for name in text:gmatch("[%w_%-]+") do
      if name ~= "ice_os" then
        zeilen[#zeilen + 1] = { text = infoVon(name)[1], rechts = name, aktion = function() return aktion(name) end }
      end
    end
    return zeilen
  end)
end

-- ---------- Raumschilder direkt einstellen ----------
local SCHILDNETZ = "schildnetz"
local schilder = {}  -- ID -> { text, farbe }, so wie das Schild es zuletzt gemeldet hat
local SCHILD_FARBEN = { { "Regenbogen", "rgb" }, { "Weiss", "white" }, { "Gelb", "yellow" }, { "Orange", "orange" },
  { "Rot", "red" }, { "Lila", "purple" }, { "Blau", "blue" }, { "Hellblau", "lightBlue" }, { "Tuerkis", "cyan" },
  { "Hellgruen", "lime" }, { "Gruen", "green" } }

local function schildFarbe(wert)
  for _, farbe in ipairs(SCHILD_FARBEN) do
    if farbe[2] == wert then return farbe[1] end
  end
  return tostring(wert or "?")
end

local function istSchild(id)
  local r = rechner[id]
  return r and r.echt and laeuft(r) and r.script == "schild_monitor"
end

-- text oder farbe = nil: bleibt, wie es ist
local function schildSenden(ids, text, farbe)
  local anzahl = 0
  for _, id in ipairs(ids) do
    local was = text or schilder[id] and schilder[id].text
    if istSchild(id) and was then
      rednet.send(id, siegel.unterschreiben({ typ = "aendern", text = was, farbe = farbe }), SCHILDNETZ)
      anzahl = anzahl + 1
    end
  end
  melden("An " .. anzahl .. (anzahl == 1 and " Schild" or " Schilder") .. " gesendet")
end

local function schildTextFragen(ids, alt)
  -- Einen Text nach dem anderen, sie wechseln sich dann auf dem Schild ab
  local alte, texte = {}, {}
  for text in (alt or ""):gmatch("[^|]+") do alte[#alte + 1] = text:match("^%s*(.-)%s*$") end
  while true do
    local nr = #texte + 1
    local text = eingabe("Schild-Text", "Text " .. nr .. (nr == 1 and " (leer = abbrechen):" or " (leer = fertig):"), nil, alte[nr])
    if not text:find("[^%s|]") then break end
    texte[nr] = text
  end
  if #texte > 0 then schildSenden(ids, table.concat(texte, " | ")) end
end

local function schildFarbeWaehlen(ids)
  menue("Schild-Farbe", function()
    local zeilen = {}
    for _, farbe in ipairs(SCHILD_FARBEN) do
      zeilen[#zeilen + 1] = { text = farbe[1], farbe = colors[farbe[2]], aktion = function()
        schildSenden(ids, nil, farbe[2])
        return "zurueck"
      end }
    end
    return zeilen
  end)
end

-- ---------- Gruppen verwalten ----------
local function programmVon(id)
  local r = rechner[id]
  if not r then return "?" end
  return (r.os == "gross" and "IceOS" or infoVon(r.script)[1]) .. (r.extra > 0 and " +" .. r.extra or "")
end

local function anVon(ids)
  local an = 0
  for _, id in ipairs(ids) do
    if laeuft(rechner[id]) then an = an + 1 end
  end
  return an .. " von " .. #ids .. " an", an == #ids and colors.lime or colors.orange
end

local function gruppenName(titel, alt)
  local name = eingabe(titel, "Name der Gruppe, zum Beispiel Schilder Computer:", nil, alt)
  name = name:gsub("[^\32-\126]", ""):match("^%s*(.-)%s*$")
  return name ~= "" and name:sub(1, 30) or nil
end

local function mitgliederWaehlen(g)
  menue(g.name, function()
    local ids, zeilen = {}, { { text = "Fertig", farbe = colors.lime, aktion = function() return "zurueck" end },
      { text = "Antippen = dazu oder wieder weg" } }
    for id, r in pairs(rechner) do
      if r.echt or gruppeVon(id) then ids[#ids + 1] = id end
    end
    table.sort(ids, function(a, b)
      if nameVon(a):lower() ~= nameVon(b):lower() then return nameVon(a):lower() < nameVon(b):lower() end
      return a < b
    end)
    for _, id in ipairs(ids) do
      local wo = gruppeVon(id)
      zeilen[#zeilen + 1] = { text = (wo == g and "[x] " or "[ ] ") .. nameVon(id),
        rechts = wo and wo ~= g and "in " .. wo.name or programmVon(id), farbe = wo == g and colors.lime or nil,
        aktion = function() zuweisen(id, wo ~= g and g or nil) end }
    end
    if #ids == 0 then zeilen[#zeilen + 1] = { text = "Noch kein Computer mit deiner Adresse." } end
    return zeilen
  end, 2)
end

local function gruppeErstellen()
  local name = gruppenName("Neue Gruppe")
  if not name then return end
  local g = { name = name, ids = {} }
  gruppen[#gruppen + 1] = g
  gruppenSichern()
  mitgliederWaehlen(g)
  return g
end

local function gruppeWaehlen(id)
  menue("Gruppe fuer " .. nameVon(id), function()
    local jetzt = gruppeVon(id)
    local zeilen = { { text = "Keine Gruppe", farbe = not jetzt and colors.lime or nil, aktion = function()
      zuweisen(id, nil)
      return "zurueck"
    end } }
    for _, g in ipairs(gruppen) do
      zeilen[#zeilen + 1] = { text = g.name, farbe = g == jetzt and colors.lime or nil, aktion = function()
        zuweisen(id, g)
        return "zurueck"
      end }
    end
    zeilen[#zeilen + 1] = { text = "" }
    zeilen[#zeilen + 1] = { text = "Neue Gruppe", aktion = function()
      local name = gruppenName("Neue Gruppe")
      if not name then return end
      gruppen[#gruppen + 1] = { name = name, ids = {} }
      zuweisen(id, gruppen[#gruppen])
      return "zurueck"
    end }
    return zeilen
  end)
end

-- Einstellungen, die fuer alle in der Gruppe auf einmal gelten
local function gruppeEinstellen(g)
  menue("Einstellungen " .. g.name, function()
    local kleine, reaktoren, schildIds = {}, false, {}
    local mitOs, mitAuto = 0, 0
    for _, id in ipairs(mitglieder(g)) do
      local r = rechner[id]
      if r and r.echt and laeuft(r) then
        if NUR_ALLEIN[r.script] then
          reaktoren = true
        elseif r.os ~= "gross" then
          kleine[#kleine + 1] = id
          if r.os then mitOs = mitOs + 1 end
          if r.auto then mitAuto = mitAuto + 1 end
        end
        if istSchild(id) then schildIds[#schildIds + 1] = id end
      end
    end
    local zeilen = {}
    local function neu(text, rechts, aktion) zeilen[#zeilen + 1] = { text = text, rechts = rechts, aktion = aktion } end
    local function osSetzen(an)
      if not frage(an and "IceOS einschalten?" or "IceOS ausschalten?", "Gilt fuer die ganze Gruppe.",
        "Die Computer starten dafuer neu.") then return end
      for _, id in ipairs(kleine) do
        if (rechner[id].os ~= nil) ~= an then verwalten(id, "os", an) end
      end
      melden("Gesendet")
    end
    if #kleine > 0 then
      local stand = mitOs .. " von " .. #kleine
      if mitOs < #kleine then neu("IceOS ueberall einschalten", stand, function() osSetzen(true) end) end
      if mitOs > 0 then neu("IceOS ueberall ausschalten", stand, function() osSetzen(false) end) end
      if mitOs > 0 then
        local an = mitAuto < mitOs
        neu("Updates von selbst", mitAuto .. " von " .. mitOs, function()
          for _, id in ipairs(kleine) do
            if rechner[id].os then verwalten(id, "auto", an) end
          end
          melden("Updates von selbst: " .. (an and "an" or "aus"))
        end)
      end
    end
    if #schildIds > 0 then
      neu("Schild-Farbe fuer alle", #schildIds .. " Schilder", function() schildFarbeWaehlen(schildIds) end)
      neu("Schild-Text fuer alle", #schildIds .. " Schilder", function() schildTextFragen(schildIds) end)
    end
    if #zeilen == 0 then zeilen[1] = { text = "Hier ist gerade nichts einzustellen." } end
    if reaktoren then zeilen[#zeilen + 1] = { text = "Reaktoren bleiben unberuehrt." } end
    return zeilen
  end, 1)
end

local function reihenfolge(g)
  menue("Reihenfolge", function()
    local zeilen = { { text = "Antippen = eins nach oben" } }
    for i, id in ipairs(g.ids) do
      if id ~= g.haupt then
        zeilen[#zeilen + 1] = { text = nameVon(id), aktion = function()
          local davor = i - 1
          if g.ids[davor] == g.haupt then davor = davor - 1 end
          if davor < 1 then return end
          table.insert(g.ids, davor, table.remove(g.ids, i))
          gruppenSichern()
        end }
      end
    end
    return zeilen
  end)
end

local rechnerSeite  -- die Seite eines Computers, kommt gleich

local function rechnerZeile(id, davor)
  local an = laeuft(rechner[id])
  return { text = davor .. nameVon(id), rechts = programmVon(id) .. (an and "  An" or "  Weg"),
    farbeRechts = an and colors.lime or colors.red, aktion = function() rechnerSeite(id) end }
end

local function gruppeSeite(g)
  menue(g.name, function()
    local ids = mitglieder(g)
    local text, farbe = anVon(ids)
    local zeilen = {}
    local function neu(was, aktion, f) zeilen[#zeilen + 1] = { text = was, aktion = aktion, farbe = f } end
    if #ids > 0 then
      neu("Alle updaten", function()
        if frage("Alle updaten?", g.name .. ": " .. text, "Sie laden alles neu und starten neu.") then
          neustartSenden(ids, true)
        end
      end, colors.lime)
      zeilen[1].rechts, zeilen[1].farbeRechts = text, farbe
      neu("Alle neu starten", function()
        if frage("Alle neu starten?", g.name .. ": " .. text) then neustartSenden(ids) end
      end)
      neu("Einstellungen fuer alle", function() gruppeEinstellen(g) end)
      neu("")
      for _, id in ipairs(ids) do
        zeilen[#zeilen + 1] = rechnerZeile(id, id == g.haupt and "Haupt " or "Sub   ")
      end
      neu("")
    end
    neu("Computer dazu oder weg", function() mitgliederWaehlen(g) end)
    if #ids > 0 then
      neu("Haupt festlegen", function()
        menue("Wer ist der Haupt?", function()
          local wahl = { { text = "Keiner", aktion = function()
            g.haupt = nil
            gruppenSichern()
            return "zurueck"
          end } }
          for _, id in ipairs(ids) do
            wahl[#wahl + 1] = { text = nameVon(id), farbe = id == g.haupt and colors.lime or nil, aktion = function()
              g.haupt = id
              gruppenSichern()
              return "zurueck"
            end }
          end
          return wahl
        end)
      end)
      neu("Reihenfolge", function() reihenfolge(g) end)
    end
    neu("Gruppe umbenennen", function()
      local name = gruppenName("Gruppe umbenennen", g.name)
      if not name then return end
      g.name = name
      gruppenSichern()
    end)
    if gruppen[1] ~= g then
      neu("Gruppe nach oben", function()
        for i, andere in ipairs(gruppen) do
          if andere == g and i > 1 then
            gruppen[i], gruppen[i - 1] = gruppen[i - 1], g
            break
          end
        end
        gruppenSichern()
        melden("Eins nach oben gerueckt")
      end)
    end
    neu("Gruppe aufloesen", function()
      if not frage("Gruppe aufloesen?", g.name, "Die Computer selbst bleiben unveraendert.") then return end
      for i, andere in ipairs(gruppen) do
        if andere == g then
          table.remove(gruppen, i)
          break
        end
      end
      gruppenSichern()
      return "zurueck"
    end, colors.orange)
    return zeilen
  end, 2)
end

function rechnerSeite(id)
  menue("Computer " .. id, function()
    local r = rechner[id]
    if not r then return { { text = "Vergessen." } } end
    local an, reaktor = laeuft(r), NUR_ALLEIN[r.script]
    local zeilen = {
      { text = nameVon(id), rechts = an and "An" or "Weg", farbeRechts = an and colors.lime or colors.red },
      { text = "Programm: " .. (r.os == "gross" and "IceOS Haupt-Computer" or infoVon(r.script)[1])
        .. (r.extra > 0 and " und " .. r.extra .. " weitere" or "") },
      { text = "" },
    }
    local function neu(text, aktion, farbe) zeilen[#zeilen + 1] = { text = text, aktion = aktion, farbe = farbe } end
    local gruppe = gruppeVon(id)
    if r.echt then
      neu("Gruppe", function() gruppeWaehlen(id) end)
      zeilen[#zeilen].rechts = gruppe and gruppe.name .. (gruppe.haupt == id and " (Haupt)" or " (Sub)") or "keine"
    end
    if not r.echt then
      zeilen[#zeilen + 1] = { text = "Hat eine andere oder keine Adresse.", farbe = colors.orange }
      zeilen[#zeilen + 1] = { text = "Dort beim Start A druecken und die" }
      zeilen[#zeilen + 1] = { text = "Adresse eingeben, dann geht hier mehr." }
    elseif an then
      if r.os then neu("Bildschirm oeffnen", function() fernOeffnen(id) end, colors.lime) end
      neu("Umbenennen", function()
        local name = eingabe("Umbenennen", "Neuer Name:", nil, r.name)
        if name:find("%S") then verwalten(id, "name", name) end
      end)
      if istSchild(id) and schilder[id] then
        neu("Schild-Text", function() schildTextFragen({ id }, schilder[id].text) end)
        zeilen[#zeilen].rechts = schilder[id].text
        neu("Schild-Farbe", function() schildFarbeWaehlen({ id }) end)
        zeilen[#zeilen].rechts = schildFarbe(schilder[id].farbe)
      end
      if r.os and r.os ~= "gross" then
        neu("Updates", function() verwalten(id, "auto", not r.auto) end)
        zeilen[#zeilen].rechts = r.auto and "von selbst" or "nur melden"
      end
      if r.script == "fissionreactor_mekansim" then
        zeilen[#zeilen + 1] = { text = "Neustart nur von Hand (Notabschaltung)." }
      else
        neu("Neu starten", function()
          if frage("Neu starten?", nameVon(id)) then neustartSenden({ id }) end
        end)
        neu("Updaten", function()
          if frage("Updaten?", nameVon(id), "Er laedt alles neu und startet neu.") then neustartSenden({ id }, true) end
        end)
      end
      if not reaktor and r.os ~= "gross" then
        neu("Anderes Programm", function()
          scriptListe("Programm fuer " .. nameVon(id), function(name)
            if not frage("Programm wechseln?", infoVon(r.script)[1] .. " wird durch " .. infoVon(name)[1],
              "ersetzt. Der Computer startet neu.") then return end
            verwalten(id, "script", name)
            return "zurueck"
          end)
        end)
        neu(r.os and "IceOS dort ausschalten" or "IceOS dort einschalten", function()
          if frage("Sicher?", "Der Computer startet dafuer neu.") then verwalten(id, "os", not r.os) end
        end)
      end
    end
    if not an then
      neu("Aus der Liste entfernen", function()
        rechner[id] = nil
        rechnerSichern()
        zuweisen(id, nil)
        return "zurueck"
      end, colors.orange)
    end
    return zeilen
  end, 1)
end

local SORTIERUNG = { "Name", "Programm", "ID" }
local function netzwerk()
  local nach = 1
  menue("Netzwerk", function()
    local ids, zeilen = {}, {}
    for id in pairs(rechner) do ids[#ids + 1] = id end
    local function wert(id)
      return nach == 1 and nameVon(id):lower() or nach == 2 and infoVon(rechner[id].script)[1] or ""
    end
    table.sort(ids, function(a, b)
      if rechner[a].echt ~= rechner[b].echt then return rechner[a].echt end
      if wert(a) ~= wert(b) then return wert(a) < wert(b) end
      return a < b
    end)
    if not k.geschuetzt then
      zeilen[1] = { text = "Ohne Adresse kein Netzwerk. Hier antippen.", farbe = colors.orange, aktion = adresseSeite }
    end
    for _, g in ipairs(gruppen) do
      local text, farbe = anVon(g.ids)
      zeilen[#zeilen + 1] = { text = "== " .. g.name .. " ==", farbe = colors.yellow, rechts = #g.ids > 0 and text or "leer",
        farbeRechts = #g.ids > 0 and farbe or nil, aktion = function() gruppeSeite(g) end }
      for _, id in ipairs(mitglieder(g)) do
        zeilen[#zeilen + 1] = rechnerZeile(id, id == g.haupt and "Haupt " or "Sub   ")
      end
      zeilen[#zeilen + 1] = { text = "" }
    end
    if k.geschuetzt then
      zeilen[#zeilen + 1] = { text = "Neue Gruppe erstellen", farbe = colors.lime, aktion = function()
        local g = gruppeErstellen()
        if g then gruppeSeite(g) end
      end }
    end
    zeilen[#zeilen + 1] = { text = #gruppen > 0 and "Ohne Gruppe, sortiert nach" or "Sortiert nach", rechts = SORTIERUNG[nach],
      aktion = function() nach = nach % #SORTIERUNG + 1 end }
    local fremd = false
    for _, id in ipairs(ids) do
      local r = rechner[id]
      if not gruppeVon(id) then
        if not r.echt and not fremd then
          fremd = true
          zeilen[#zeilen + 1] = { text = "" }
          zeilen[#zeilen + 1] = { text = "Ohne deine Adresse:", farbe = colors.yellow }
        end
        zeilen[#zeilen + 1] = rechnerZeile(id, "")
      end
    end
    zeilen[#zeilen + 1] = { text = "" }
    if #ids == 0 then
      zeilen[#zeilen + 1] = { text = "Noch kein anderer Computer gehoert." }
      zeilen[#zeilen + 1] = { text = "Er braucht den Updater und ein Modem." }
    elseif k.geschuetzt then
      zeilen[#zeilen + 1] = { text = "Alle neu starten und updaten", aktion = function()
        if not frage("Alle neu starten?", "Der Reaktor mit Notabschaltung bleibt an.") then return end
        neustartSenden(ids, true)
      end }
    end
    return zeilen
  end, 2)
end

-- Kleine Version: der Weg zum Haupt-Computer
local function hauptsystem()
  local gefunden = {}
  for id, r in pairs(rechner) do
    if r.os == "gross" and r.echt and laeuft(r) then gefunden[#gefunden + 1] = id end
  end
  if #gefunden == 1 then return fernOeffnen(gefunden[1]) end
  if #gefunden == 0 then
    return sagen("Haupt-Computer", k.geschuetzt and "Nicht gefunden. Er meldet sich alle 5 Sekunden."
      or "Dieser Computer hat noch keine Adresse.", k.geschuetzt and "Laeuft er, und hat er dieselbe Adresse?"
      or "Eingeben: Settings, Netzwerk-Adresse")
  end
  menue("Haupt-Computer", function()
    local zeilen = {}
    for _, id in ipairs(gefunden) do
      zeilen[#zeilen + 1] = { text = nameVon(id), aktion = function()
        fernOeffnen(id)
        return "zurueck"
      end }
    end
    return zeilen
  end)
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
        if frage("Ausschalten?", "Dann laeuft hier nichts mehr.") then
          os.shutdown()
        end
      end },
      { text = "IceOS beenden (Konsole)", aktion = function()
        if frage("IceOS beenden?", "Alle Programme hier halten an.", "Zurueck mit dem Befehl: reboot") then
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
system.hauptsystem = { "Hauptsystem", "flocke", colors.blue, hauptsystem }
local REIHENFOLGE = GROSS and { "netzwerk", "programme", "aufgaben", "dateien", "neues", "konsole", "einstellungen", "aus" }
  or { "hauptsystem", "programme", "einstellungen", "aus" }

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
  symbolZeichnen(term, math.floor(b / 2) - 1, y, "flocke", akzent(), colors.black)
  local function mitte(zeile, text, farbe)
    term.setBackgroundColor(colors.black)
    term.setTextColor(farbe)
    term.setCursorPos(math.floor((b - #text) / 2) + 1, zeile)
    term.write(text)
  end
  mitte(y + 4, " I C E  O S ", colors.white)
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
  if not hochgefahren then
    startbild()
    if GROSS and not k.adresse then einrichten() end
  end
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
    titelleiste(win, "IceOS  " .. (os.getComputerLabel() or "Computer " .. ICH), b)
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
      local name = kuerzen(info[1], zelle - 1)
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
local tasten = {}  -- Felder der Bildschirm-Tastatur: { x, b, y, event, wert }

local KLEIN_TASTEN = { "1234567890", "qwertzuiop", "asdfghjkl_", "yxcvbnm.,-" }
local GROSS_TASTEN = { "!\"/:;()=+?", "QWERTZUIOP", "ASDFGHJKL_", "YXCVBNM.,-" }

local function tastaturZeichnen()
  tasten = {}
  local kb = math.max(2, math.min(4, math.floor(breite / 13)))
  local links = math.max(1, math.floor((breite - kb * 13) / 2) + 1)
  local oben = hoehe - 1 - TASTATUR_HOCH
  bild.setBackgroundColor(colors.black)
  for y = 1, TASTATUR_HOCH do
    bild.setCursorPos(1, oben + y)
    bild.write((" "):rep(breite))
  end
  local function taste(x, y, b, text, event, wert, farbe)
    bild.setCursorPos(x, oben + y)
    bild.setBackgroundColor(farbe)
    bild.setTextColor(colors.white)
    local vor = math.floor((b - #text) / 2)
    bild.write((" "):rep(vor) .. text .. (" "):rep(b - #text - vor))
    tasten[#tasten + 1] = { x = x, b = b, y = oben + y, event = event, wert = wert }
  end
  for y, zeile in ipairs(gross and GROSS_TASTEN or KLEIN_TASTEN) do
    for i = 1, #zeile do
      local z = zeile:sub(i, i)
      taste(links + (i - 1) * kb, y, kb, z, "char", z, (i + y) % 2 == 0 and colors.gray or colors.black)
    end
  end
  local rechts = links + 10 * kb
  taste(rechts, 1, 3 * kb, "Weg", "key", keys.backspace, colors.red)
  taste(rechts, 2, 3 * kb, "Enter", "key", keys.enter, colors.green)
  taste(rechts, 3, 3 * kb, "hoch", "key", keys.up, colors.blue)
  taste(rechts, 4, 3 * kb, "runter", "key", keys.down, colors.blue)
  taste(links, 5, 3 * kb, "Gross", "gross", nil, gross and akzent() or colors.blue)
  taste(links + 3 * kb, 5, 7 * kb, "Leertaste", "char", " ", colors.gray)
  taste(rechts, 5, 3 * kb, "zu", "zu", nil, colors.red)
end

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
  -- Jedes Programm hat ein x. Scripts fragen nach: erst beim zweiten Druecken sind sie zu
  local function schliessen(app)
    if app.art == "system" or app.warnung and os.clock() < app.warnung then
      beenden(app)
    else
      app.warnung = os.clock() + 4
    end
  end
  feld(breite < 40 and " Ice " or " IceOS ", akzent(), colors.white, function() oeffnen("desktop") end)
  local uhr = " " .. os.date("%H:%M") .. " "
  local neu = update and " UPDATE " or ""
  local tasten = (tastatur or anzeige ~= "terminal" and anzeige ~= "fern") and " ABC " or ""
  uhr = tasten .. uhr
  local platz = breite - #uhr - #neu - x + 1
  if hinweis and os.clock() < hinweisBis then
    local text = kuerzen(" " .. hinweis, platz)
    feld(text .. (" "):rep(platz - #text), colors.gray, colors.yellow, function() hinweis = nil end)
  else
    hinweis = nil
    local offen = {}
    for _, app in ipairs(apps) do
      if app.id ~= "desktop" and app.art ~= "dienst" and (app.co or app.wieder) then offen[#offen + 1] = app end
    end
    -- Hoechstens so viele, dass jeder Name lesbar bleibt. Das sichtbare Programm ist immer dabei
    local anzahl = math.max(1, math.min(#offen, math.floor(platz / 9)))
    local weite = math.min(14, math.floor(platz / anzahl))
    local erstes = 1
    for i, app in ipairs(offen) do
      if app == vorn and i > anzahl then erstes = i - anzahl + 1 end
    end
    for i = erstes, math.min(#offen, erstes + anzahl - 1) do
      local app = offen[i]
      local text = " " .. app.titel:sub(1, weite - 4)
      local farbe = app == vorn and colors.black or colors.gray
      feld(text .. (" "):rep(weite - 3 - #text), farbe, app.fehler and colors.red or colors.white,
        function() oeffnen(app.id) end)
      local warnt = app.warnung and os.clock() < app.warnung
      feld(warnt and "zu?" or " x ", warnt and colors.red or farbe, warnt and colors.white or colors.lightGray,
        function() tun(function() schliessen(app) end) end)
    end
    feld((" "):rep(breite - #uhr - #neu - x + 1), colors.gray, colors.white)
  end
  if update then feld(neu, colors.yellow, colors.black, neuStarten) end
  if tasten ~= "" then
    feld(tasten, tastatur and akzent() or colors.gray, colors.white, function()
      tun(function() tastaturSetzen(not tastatur) end)
    end)
  end
  feld(uhr:sub(#tasten + 1), colors.gray, colors.white)
  if tastatur then tastaturZeichnen() end
  if vorn and vorn.win then vorn.win.restoreCursor() end
end

-- ---------- Dienste im Hintergrund ----------
local function netzDienst()
  local pruefer = k.schutz()
  while true do
    local _, von, n, protokoll = os.pullEvent("rednet_message")
    if protokoll == SCHILDNETZ and GROSS and type(n) == "table" and n.typ == "schild" and type(n.text) == "string" then
      schilder[von] = { text = n.text:gsub("[^\32-\126\160-\255]", ""), farbe = type(n.farbe) == "string" and n.farbe or nil }
    elseif protokoll == FUNK and k.geschuetzt and type(n) == "table" and n.typ == "verwalten" and n.ziel == ICH
       and n.befehl == "auto" and not GROSS and pruefer.pruefen(n) then
      cfg.auto = n.wert == true
      sichern()
    elseif protokoll == FUNK and type(n) == "table" and n.typ == "status" and type(n.id) == "number"
       and type(n.script) == "string" and n.id ~= ICH then
      local echt, grund = false, nil
      if k.geschuetzt then echt, grund = pruefer.pruefen(n) end
      local alt = rechner[n.id]
      -- Ein Fremder darf sich nicht als einer unserer Computer ausgeben
      if echt or grund ~= "doppelt" and not (alt and alt.echt and laeuft(alt)) then
        local neu = { script = n.script, name = type(n.name) == "string" and n.name:gsub("[^\32-\126]", "") or nil,
          os = (n.os == "gross" or n.os == "klein") and n.os or nil, echt = echt, auto = n.auto == true,
          extra = type(n.extra) == "table" and #n.extra or 0, letzte = os.clock() }
        rechner[n.id] = neu
        if echt and not (alt and alt.echt and alt.name == neu.name and alt.script == neu.script and alt.os == neu.os) then
          rechnerSichern()
        end
      end
    end
  end
end

-- ---------- Fernzugriff: jemand mit derselben Adresse bedient diesen Computer ----------
local eingabeVerteilen  -- Tasten und Maus, kommt weiter unten
local ERLAUBT = { mouse_click = "zahl", mouse_scroll = "zahl", mouse_up = "zahl", mouse_drag = "zahl",
  key = "taste", key_up = "taste", char = "text", paste = "text" }

local function ereignisPruefen(e)
  if type(e) ~= "table" then return false end
  local art = ERLAUBT[e[1]]
  if art == "zahl" then return type(e[2]) == "number" and type(e[3]) == "number" and type(e[4]) == "number" end
  if art == "taste" then return type(e[2]) == "number" end
  return art == "text" and type(e[2]) == "string"
end

local function bildSenden()
  local g = gegenstelle
  local zeilen, farben, etwas = {}, nil, false
  for y = 1, hoehe do
    local text, vorne, hinten = bild.getLine(y)
    local alles = text .. vorne .. hinten
    if g.zeilen[y] ~= alles then
      g.zeilen[y], zeilen[y], etwas = alles, { text, vorne, hinten }, true
    end
  end
  for i = 0, 15 do
    local farbe = 2 ^ i
    local wert = colors.packRGB(bild.getPaletteColor(farbe))
    if g.farben[farbe] ~= wert then
      farben = farben or {}
      g.farben[farbe], farben[farbe], etwas = wert, wert, true
    end
  end
  local x, y = bild.getCursorPos()
  local blinkt = bild.getCursorBlink()
  if x ~= g.x or y ~= g.y or blinkt ~= g.blinkt then g.x, g.y, g.blinkt, etwas = x, y, blinkt, true end
  if not etwas and os.clock() - g.gesendet < 3 then return end
  g.folge, g.gesendet = g.folge + 1, os.clock()
  funken({ typ = "fernbild", ziel = g.id, folge = g.folge, zeilen = zeilen, farben = farben, x = x, y = y, blinkt = blinkt })
end

local function fernDienst()
  local pruefer = k.schutz()
  local timer = os.startTimer(1)
  while true do
    local event, a, n, protokoll = os.pullEvent()
    if event == "timer" and a == timer then
      timer = os.startTimer(gegenstelle and 0.2 or 1)
      if gegenstelle and os.clock() - gegenstelle.letzte > 12 then
        tun(function() if gegenstelle then anzeigeSetzen(osMonitor() or "terminal") end end)
      elseif gegenstelle and anzeige == "fern" then
        bildSenden()
      end
    elseif event == "rednet_message" and protokoll == FUNK and k.geschuetzt and type(n) == "table"
       and n.typ == "fern" and n.ziel == ICH and type(n.id) == "number" and pruefer.pruefen(n) then
      local von = n.id
      local dran = gegenstelle and gegenstelle.id == von
      if dran then gegenstelle.letzte = os.clock() end
      if n.was == "auf" and type(n.b) == "number" and type(n.h) == "number" then
        local b, h = math.floor(n.b), math.floor(n.h)
        if finden("fern" .. von) then  -- sonst zeigen sich zwei Computer endlos gegenseitig
          funken({ typ = "fernbild", ziel = von, ende = "Der andere sieht gerade dir zu." })
        elseif b >= 20 and b <= 170 and h >= 10 and h <= 90 then
          tun(function()
            local wechsel = gegenstelle and gegenstelle.id ~= von
            if wechsel then gegenstelle.beenden() end
            gegenstelle = { id = von, b = b, h = h, letzte = os.clock(), gesendet = 0, folge = 0, zeilen = {}, farben = {},
              beenden = function() funken({ typ = "fernbild", ziel = von, ende = "Die Verbindung wurde dort beendet." }) end }
            anzeigeSetzen("fern")
          end)
          os.cancelTimer(timer)
          timer = os.startTimer(0.2)
        end
      elseif dran and n.was == "neu" then
        gegenstelle.zeilen, gegenstelle.farben, gegenstelle.folge = {}, {}, 0
      elseif dran and n.was == "zu" then
        tun(function()
          gegenstelle = nil
          anzeigeSetzen(osMonitor() or "terminal")
        end)
      elseif dran and n.was == "event" and ereignisPruefen(n.e) then
        local e = n.e
        tun(function() if anzeige == "fern" then eingabeVerteilen(e[1], e[2], e[3], e[4]) end end)
      end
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
      local meine = { ice_os = k.osText }
      if k.haupt then meine[k.haupt] = k.lesen(k.haupt .. ".lua") end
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
palette(bild)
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
for id, lauf in pairs({ melden = function() k.melden(k.haupt or "ice_os") end, netz = netzDienst, update = updateDienst,
    fern = fernDienst }) do
  local app = { id = id, art = "dienst", titel = id, lauf = lauf }
  apps[#apps + 1] = app
  starten(app)
end
local haupt = k.haupt and scriptStarten(k.haupt, "haupt")
do
  local namen = {}
  for name in pairs(cfg.apps) do namen[#namen + 1] = name end
  table.sort(namen)
  for _, name in ipairs(namen) do
    if not NUR_ALLEIN[name] then scriptStarten(name, "extra") end
  end
end
if haupt and cfg.start == "haupt" then nachVorn(haupt) end
anzeigePruefen()
leisteZeichnen()

local FUER_MONITOR = { monitor_touch = true, monitor_resize = true }

local function naechstes()
  local _, i = finden(vorn.id)
  for schritt = 1, #apps do
    local app = apps[(i + schritt - 1) % #apps + 1]
    if app.art ~= "dienst" then return nachVorn(app) end
  end
end

-- Maus und Tasten vom gerade benutzten Bildschirm, egal ob Terminal, Monitor oder Fernzugriff
local TASTEN = { key = true, key_up = true, char = true, paste = true, terminate = true, file_transfer = true }
local MAUS = { mouse_click = true, mouse_up = true, mouse_drag = true, mouse_scroll = true }

function eingabeVerteilen(event, a, x, y)
  leisteAlt = true
  if event == "key" and a == keys.f1 then return nachVorn(desk) end
  if event == "key" and a == keys.f2 then return naechstes() end
  if not MAUS[event] then return weiter(vorn, event, a, x, y) end
  if y >= hoehe then
    if event ~= "mouse_click" then return end
    for _, knopf in ipairs(knoepfe) do
      if x >= knopf.von and x <= knopf.bis then return knopf.aktion() end
    end
  elseif y > appHoehe() then
    if event ~= "mouse_click" then return end
    for _, t in ipairs(tasten) do
      if y == t.y and x >= t.x and x < t.x + t.b then
        if t.event == "gross" then gross = not gross
        elseif t.event == "zu" then tastaturSetzen(false)
        else
          weiter(vorn, t.event, t.wert, t.event == "key" and false or nil)
          if t.event == "key" then weiter(vorn, "key_up", t.wert) end
        end
        return
      end
    end
  elseif braucht(vorn) then
    if event == "mouse_click" then weiter(vorn, "monitor_touch", "fenster", x, y) end
  else
    weiter(vorn, event, a, x, y)
  end
end

local function verteilen(event, a, b, c, ...)
  if event == "timer" and a == uhr then
    uhr = os.startTimer(1)
    leisteAlt = true
    return anzeigePruefen()
  elseif event == "timer" then
    for _, app in ipairs({ table.unpack(apps) }) do
      if app.wieder == a then return starten(app) end
    end
  elseif event == "terminate" and vorn == desk then
    return melden("Beenden geht ueber Power")
  elseif MAUS[event] then
    if anzeige == "terminal" then
      lokalBis = os.clock() + 60
      return eingabeVerteilen(event, a, b, c)
    elseif event == "mouse_click" then
      lokalBis = os.clock() + 60
      return anzeigeSetzen("terminal")
    end
    return
  elseif TASTEN[event] then
    if anzeige == "fern" then return end  -- sonst tippen zwei gleichzeitig
    lokalBis = os.clock() + 60
    if event == "file_transfer" then return weiter(vorn, event, a, b, c, ...) end
    return eingabeVerteilen(event, a, b, c)
  elseif event == "monitor_touch" and besitzerVon(a) == WIR then
    if anzeige == a then
      eingabeVerteilen("mouse_click", 1, b, c)
      return eingabeVerteilen("mouse_up", 1, b, c)
    end
    lokalBis = 0
    if a == osMonitor() then anzeigeSetzen(a) end
    return
  elseif event == "term_resize" then
    if anzeige == "terminal" then anpassen() end
    return
  elseif event == "monitor_resize" and a == anzeige then
    local neuB, neuH = bild.getSize()
    if neuB ~= breite or neuH ~= hoehe then anzeigeSetzen(a) end
    return
  elseif event == "peripheral_detach" then
    if a == anzeige then anzeigePruefen() end
  end
  local absender
  if event == "bomber_lokal" then
    absender, event, a = a, "rednet_message", ICH
  elseif event == "bomber_groesse" then
    event = "term_resize"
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

if anzeige ~= "terminal" then anzeigeSetzen("terminal") end
if vorn and vorn.win then vorn.win.setVisible(false) end
term.redirect(terminal)
term.setBackgroundColor(colors.black)
term.setTextColor(colors.white)
term.clear()
term.setCursorPos(1, 1)
return ende

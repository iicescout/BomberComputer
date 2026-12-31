-- KERN DES UPDATERS, wird vom Starter (updater.lua) geladen
-- stand = Versionsnummer, gleich = true, wenn sich seit dem letzten Start nichts geaendert hat
local stand, gleich, lesen, schreiben, herunterladen = ...
local WAHL_DATEI = "updater_wahl"
local HAUPT_OS = "ice_os"  -- als Script gewaehlt: Haupt-Computer
local OS_AN = "os_an"         -- da, wenn neben dem Script die kleine Version von IceOS laeuft
-- Bei den Reaktoren darf nichts dazwischenkommen, sie laufen immer allein
local NUR_ALLEIN = { fissionreactor_mekansim = true, fusionreactor_mekanism = true }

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

local function auswaehlen()
  local liste, grund = herunterladen("liste.txt")
  if not liste then
    print("Liste nicht ladbar: " .. grund)
    return nil
  end
  local namen = {}
  for name in liste:gmatch("[%w_%-]+") do namen[#namen + 1] = name end
  while true do
    kopf("WAS SOLL DIESER COMPUTER SEIN?")
    for i, name in ipairs(namen) do print(i .. ") " .. name .. (name == HAUPT_OS and " (Haupt-Computer)" or "")) end
    write("Nummer: ")
    local name = namen[tonumber(read())]
    if name then
      schreiben(WAHL_DATEI, name)
      return name
    end
  end
end

-- ---------- Netzwerk-Adresse: Name.Zahl.Zahl.Zahl, erstellt der Haupt-Computer mit IceOS ----------
-- Sie ist zugleich der Schluessel: damit unterschreibt jeder Computer, gesendet wird sie nie
local ADRESSE_DATEI, PASSWORT_DATEI = "bomber_adresse", "bomber_passwort"
local adresse = lesen(ADRESSE_DATEI)
-- Ein Passwort von frueher gilt weiter, bis die Adresse eingetragen ist
local schluessel = adresse or lesen(PASSWORT_DATEI)
if schluessel == "" then schluessel = nil end
local spieler = adresse and adresse:match("^([%w_]+)%.")
local schutzCode

local function schutzLaden()
  if not schluessel then return end
  local datei = "bomber_schutz.lua"
  local alt = lesen(datei)
  local inhalt = gleich and alt or herunterladen(datei)
  if not inhalt or not load(inhalt, "@" .. datei, "t", {}) then inhalt = alt end
  if not inhalt then
    print("Schutz nicht ladbar, Funkbefehle sind gesperrt.")
    return
  end
  schutzCode = load(inhalt, "@" .. datei, "t", _ENV)
  _G.bomber = schutzCode(schluessel)
  -- Fuer Starts ohne Internet aufheben, wenn genug Platz ist
  if inhalt ~= alt and #inhalt - #(alt or "") + 1000 < fs.getFreeSpace("/") then schreiben(datei, inhalt) end
end

-- Fragt nach der Adresse und startet neu. Leer: nil
local function adresseFragen()
  while true do
    write("Adresse: ")
    local text = (read() or ""):gsub("%s", "")
    if text == "" then return end
    if text:find("^[%w_]+%.%d+%.%d+%.%d+$") then
      schreiben(ADRESSE_DATEI, text)
      if fs.exists(PASSWORT_DATEI) then fs.delete(PASSWORT_DATEI) end
      local script = lesen(WAHL_DATEI)
      -- Im Netzwerk laeuft die kleine Version, damit der Haupt-Computer alles verwalten kann
      if script ~= HAUPT_OS and not NUR_ALLEIN[script] then schreiben(OS_AN, "ja") end
      os.reboot()
      return true
    end
    print("So sieht sie aus: Name.12.34.56")
  end
end

local function adresseAendern()
  kopf("NETZWERK-ADRESSE")
  print("Steht am Haupt-Computer unter Settings.")
  print("Gross und klein genau so schreiben.")
  print("Leer lassen = ohne Netzwerk, dann gilt")
  print("jeder Funkbefehl als echt.")
  print("")
  -- Erst warten, bis A losgelassen ist, sonst landen weitere "a" in der Eingabe
  local timer = os.startTimer(2)
  repeat
    local event, a = os.pullEvent()
  until event == "key_up" or event == "timer" and a == timer
  if not adresseFragen() then
    for _, datei in ipairs({ ADRESSE_DATEI, PASSWORT_DATEI }) do
      if fs.exists(datei) then fs.delete(datei) end
    end
    os.reboot()
  end
end

-- ---------- Updates mit Rueckkehr zur alten Version ----------
local PROBE_DATEI = "updater_probe"        -- da, solange eine neue Version noch auf Probe laeuft
local SCHLECHT_DATEI = "updater_schlecht"  -- Pruefsumme einer Version, die abgestuerzt ist

-- Pruefsumme (Adler-32), daran erkennt die Infozentrale veraltete Scripts
local function pruefsumme(inhalt)
  local a, b = 1, 0
  for i = 1, #inhalt do
    a = (a + inhalt:byte(i)) % 65521
    b = (b + a) % 65521
  end
  return b * 65536 + a
end

local function probeBestanden(name)
  if fs.exists(PROBE_DATEI) then fs.delete(PROBE_DATEI) end
  if fs.exists(name .. ".alt") then fs.delete(name .. ".alt") end
end

-- Gibt true zurueck, wenn dieser Stand erledigt ist und nicht noch einmal geladen werden muss
local function aktualisieren(name)
  local datei = name .. ".lua"
  if gleich and fs.exists(datei) then
    print("Alles aktuell.")
    return true
  end
  print("Suche Update fuer " .. name .. "...")
  local neu, grund = herunterladen(datei)
  if not neu then
    print("Kein Update moeglich: " .. grund)
    return
  end
  local alt = lesen(datei)
  if neu == alt then
    print("Alles aktuell.")
    return true
  end
  if lesen(SCHLECHT_DATEI) == string.format("%.0f", pruefsumme(neu)) then
    print("Neue Version ist abgestuerzt, alte bleibt.")
    return true
  end
  -- Nur uebernehmen, wenn es ein vollstaendiges Lua-Programm ist
  local ok, fehler = load(neu, "@" .. datei, "t", {})
  if not ok or not neu:find("%S") then
    print("Neue Version ist fehlerhaft, alte bleibt:")
    print(fehler or "Datei ist leer")
    sleep(3)
    return
  end
  -- Die alte Version aufheben, falls die neue abstuerzt und genug Platz ist
  probeBestanden(name)
  local frei = fs.getFreeSpace("/")
  if #neu - #(alt or "") + 1000 > frei then
    print("Kein Platz fuer das Update!")
    sleep(3)
    return
  end
  if alt and #alt + #neu + 1000 < frei then
    schreiben(name .. ".alt", alt)
    schreiben(PROBE_DATEI, "ja")
  end
  schreiben(datei, neu)
  if fs.exists(SCHLECHT_DATEI) then fs.delete(SCHLECHT_DATEI) end
  print("Update installiert!")
  return true
end

-- ---------- IceOS: gross auf dem Haupt-Computer, klein neben jedem anderen Script ----------
local kontext  -- gemeinsame Daten mit IceOS, nil = laeuft ohne

-- Holt eine Datei, ohne Internet oder ohne Neues die gespeicherte. Zweiter Wert: auf dem neuesten Stand
local function besorgen(datei)
  local alt = lesen(datei)
  if gleich and alt then return alt, true end
  local neu = herunterladen(datei)
  if not neu or not neu:find("%S") or not load(neu, "@" .. datei, "t", {}) then return alt, false end
  if neu == alt then return neu, true end
  if #neu - #(alt or "") + 4000 > fs.getFreeSpace("/") then return neu, false end
  schreiben(datei, neu)
  return neu, true
end

-- Fortlaufende Nummer fuer Nachrichten, daran erkennt man schon weitergereichte
local letzteNummer = 0
local function nummer()
  letzteNummer = math.max(letzteNummer + 1, os.epoch("utc"))
  return letzteNummer
end

-- haupt = Script, neben dem die kleine Version laeuft. nil = Haupt-Computer
local function osLaden(haupt)
  local text, aktuell = lesen("ice_os.lua"), true
  if haupt then text, aktuell = besorgen("ice_os.lua") end
  local start = text and load(text, "@ice_os.lua", "t", _ENV)
  if not start then
    print("IceOS nicht ladbar, starte ohne.")
    return
  end
  kontext = { haupt = haupt, stand = stand, osText = text, text = {}, extra = {}, adresse = adresse, geschuetzt = schutzCode ~= nil,
    spieler = spieler, nummer = nummer,
    lesen = lesen, schreiben = schreiben, herunterladen = herunterladen, pruefsumme = pruefsumme,
    -- Eigene Pruefung je Programm, sonst gilt dieselbe Nachricht beim zweiten als wiederholt
    schutz = function()
      local neu = schutzCode and schutzCode(schluessel) or bomber
      neu.spieler = spieler
      return neu
    end }
  local cfg = textutils.unserialize(lesen("os_apps") or "")
  for name in pairs(type(cfg) == "table" and type(cfg.apps) == "table" and cfg.apps or {}) do
    local inhalt, neu = besorgen(name .. ".lua")
    kontext.text[name] = inhalt
    aktuell = aktuell and neu
  end
  -- Beim naechsten Start noch einmal versuchen
  if not aktuell and fs.exists("updater_stand") then fs.delete("updater_stand") end
  return start
end

-- ---------- Meldung an die Infozentrale ----------
local FUNK = "bombernetz"

-- Oeffnet alle Modems. true = dieser Computer verbindet Kabel und Funk
local function modemsOeffnen()
  local kabel, funk = false, false
  for _, modem in ipairs({ peripheral.find("modem") }) do
    rednet.open(peripheral.getName(modem))
    if modem.isWireless() then funk = true else kabel = true end
  end
  return kabel and funk
end

-- Befehle vom Haupt-Computer, gelten nur mit derselben Adresse. true = Status gleich neu senden
local function verwalten(n, script)
  if not schutzCode or not bomber.pruefen(n) then return end
  if n.befehl == "name" and type(n.wert) == "string" and n.wert:find("%S") then
    os.setComputerLabel(n.wert:gsub("[^\32-\126]", ""):sub(1, 30))
    return true
  elseif NUR_ALLEIN[script] or script == HAUPT_OS then
    return
  elseif n.befehl == "os" then
    if n.wert then schreiben(OS_AN, "ja") elseif fs.exists(OS_AN) then fs.delete(OS_AN) end
    os.reboot()
  elseif n.befehl == "script" and type(n.wert) == "string" and n.wert:find("^[%w_%-]+$") then
    schreiben(WAHL_DATEI, n.wert)
    os.reboot()
  end
end

-- Laeuft neben dem Script her, solange es laeuft
local function melden(script)
  local summe = pruefsumme(lesen(script .. ".lua") or "")
  local gesehen = {}  -- damit weitergereichte Nachrichten nicht im Kreis laufen
  local bruecke, timer, runden = false, os.startTimer(0), 0
  while true do
    local event, a, n, protokoll = os.pullEvent()
    if event == "timer" and a == timer then
      bruecke = modemsOeffnen()
      if kontext and not kontext.hauptAus then
        kontext.senden(bomber.unterschreiben({ typ = "status", id = os.getComputerID(), nr = nummer(),
          script = script, name = os.getComputerLabel(), summe = summe, extra = kontext.extra,
          os = kontext.haupt and "klein" or "gross", auto = kontext.auto }))
      elseif not kontext and rednet.isOpen() then
        rednet.broadcast(bomber.unterschreiben({ typ = "status", id = os.getComputerID(), nr = nummer(),
          script = script, name = os.getComputerLabel(), summe = summe }), FUNK)
      end
      runden = runden + 1
      if runden == 13 then probeBestanden(script) end  -- 60 Sekunden ohne Absturz
      timer = os.startTimer(5)
    elseif event == "rednet_message" and protokoll == FUNK and type(n) == "table"
       and type(n.id) == "number" and type(n.nr) == "number" and n.id ~= os.getComputerID() then
      local schluessel = tostring(n.typ) .. n.id
      if n.nr > (gesehen[schluessel] or 0) then
        gesehen[schluessel] = n.nr
        if bruecke then rednet.broadcast(n, FUNK) end  -- vom Kabel zum Funk und umgekehrt
        if n.typ == "neustart" and type(n.ziele) == "table" and n.ziele[os.getComputerID()]
           and script ~= "fissionreactor_mekansim" and bomber.pruefen(n) then  -- die Notabschaltung darf nicht ausfallen
          -- "Updaten" laedt alles neu, auch wenn der Stand schon stimmt
          if n.update and fs.exists("updater_stand") then fs.delete("updater_stand") end
          os.reboot()
        elseif n.typ == "verwalten" and n.ziel == os.getComputerID() and verwalten(n, script) then
          os.cancelTimer(timer)
          timer = os.startTimer(0)
        end
      end
    end
  end
end

kopf("ICEOS UPDATER")
print("Version: " .. stand:sub(1, 7))
schutzLaden()
bomber.spieler = spieler
-- IceOS hiess frueher BomberOS: gespeicherte Dateien und die Auswahl uebernehmen
if fs.exists("bomber_os.lua") then
  if fs.exists("ice_os.lua") then fs.delete("bomber_os.lua") else fs.move("bomber_os.lua", "ice_os.lua") end
end
if fs.exists("bomber_os.alt") then fs.delete("bomber_os.alt") end
local name = lesen(WAHL_DATEI)
if name == "bomber_os" then
  name = HAUPT_OS
  schreiben(WAHL_DATEI, name)
end
if not name then
  name = auswaehlen()
  if name and name ~= HAUPT_OS and not schluessel then
    print("Adresse vom Haupt-Computer eingeben.")
    print("Leer lassen = laeuft allein, ohne Netzwerk.")
    adresseFragen()
  end
end
if name then
  -- Den Stand mit Namen merken, damit ein anderes Script wieder geladen wird
  if aktualisieren(name) and stand ~= "main" then schreiben("updater_stand", stand .. " " .. name) end
  print("")
  if bomber.kennung then print("Kennung der Adresse: " .. bomber.kennung .. " (muss ueberall gleich sein)") end
  print("A = Adresse " .. (adresse and "aendern" or "eingeben") .. ", W = anderes Script")
  local darf, gedrueckt = not NUR_ALLEIN[name] and name ~= HAUPT_OS, false
  if darf then print("O = IceOS " .. (fs.exists(OS_AN) and "ausschalten" or "einschalten")) end
  local timer = os.startTimer(1.5)
  repeat
    local event, a = os.pullEvent()
    if event == "char" and a:lower() == "a" then adresseAendern() end
    if event == "char" and a:lower() == "w" then
      fs.delete(WAHL_DATEI)
      os.reboot()
    end
    if event == "char" and a:lower() == "o" and darf and not gedrueckt then
      gedrueckt = true  -- nur einmal, auch wenn die Taste gehalten wird
      if fs.exists(OS_AN) then fs.delete(OS_AN) else schreiben(OS_AN, "ja") end
      print("IceOS ist jetzt " .. (fs.exists(OS_AN) and "an." or "aus."))
    end
  until event == "timer" and a == timer
  local osStart = darf and fs.exists(OS_AN) and osLaden(name)

  if fs.exists(name .. ".lua") then
    local zurueckgekehrt = false
    local bildschirm = term.current()
    while true do
      local ok, beendet, start = true, false, os.clock()
      -- Der Waechter fuer Strg+T steht vorn, damit er das Beenden vor dem Script bemerkt
      if name == HAUPT_OS then osStart = osLaden() end  -- bei jedem Versuch neu, vielleicht ist die alte Version zurueck
      if osStart then
        kontext.melden = melden
        local lief, antwort = pcall(osStart, kontext)
        if lief then
          ok = antwort ~= "absturz"
        else
          -- IceOS selbst ist kaputt: ein Script daneben laeuft trotzdem weiter
          term.redirect(bildschirm)
          kopf("ICEOS IST ABGESTUERZT")
          print(antwort)
          osStart, kontext, ok = nil, nil, false
        end
      else
        parallel.waitForAny(
          function()
            os.pullEventRaw("terminate")
            beendet = true
          end,
          function() ok = shell.run(name .. ".lua") end,
          function() melden(name) end)
      end
      if beendet or ok then break end

      local schnell = os.clock() - start < 60
      if schnell and fs.exists(PROBE_DATEI) and fs.exists(name .. ".alt") then
        -- Die neue Version stuerzt gleich ab: merken und zurueck zur alten
        schreiben(SCHLECHT_DATEI, string.format("%.0f", pruefsumme(lesen(name .. ".lua"))))
        schreiben(name .. ".lua", lesen(name .. ".alt"))
        probeBestanden(name)
        zurueckgekehrt = true
        print("Neue Version stuerzt ab, zurueck zur alten.")
      elseif schnell and zurueckgekehrt and fs.exists(SCHLECHT_DATEI) then
        -- Die alte stuerzt genauso ab, also lag es nicht an der neuen Version
        fs.delete(SCHLECHT_DATEI)
        if fs.exists("updater_stand") then fs.delete("updater_stand") end
      end
      print("Abgestuerzt, Neustart in 3 Sekunden...")
      sleep(3)
    end
  else print("Script nicht vorhanden: " .. name) end
end

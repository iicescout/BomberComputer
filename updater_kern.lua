-- KERN DES UPDATERS, wird vom Starter (updater.lua) geladen
-- stand = Versionsnummer, gleich = true, wenn sich seit dem letzten Start nichts geaendert hat
local stand, gleich, lesen, schreiben, herunterladen = ...
local WAHL_DATEI = "updater_wahl"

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
    for i, name in ipairs(namen) do print(i .. ") " .. name) end
    write("Nummer: ")
    local name = namen[tonumber(read())]
    if name then
      schreiben(WAHL_DATEI, name)
      return name
    end
  end
end

-- ---------- Passwort: schuetzt Funkbefehle vor anderen Spielern ----------
local PASSWORT_DATEI = "bomber_passwort"
local passwort = lesen(PASSWORT_DATEI)
if passwort == "" then passwort = nil end

local schutzCode

local function schutzLaden()
  if not passwort then return end
  local datei = "bomber_schutz.lua"
  local alt = lesen(datei)
  local inhalt = gleich and alt or herunterladen(datei)
  if not inhalt or not load(inhalt, "@" .. datei, "t", {}) then inhalt = alt end
  if not inhalt then
    print("Schutz nicht ladbar, Funkbefehle sind gesperrt.")
    return
  end
  schutzCode = load(inhalt, "@" .. datei, "t", _ENV)
  _G.bomber = schutzCode(passwort)
  -- Fuer Starts ohne Internet aufheben, wenn genug Platz ist
  if inhalt ~= alt and #inhalt - #(alt or "") + 1000 < fs.getFreeSpace("/") then schreiben(datei, inhalt) end
end

local function passwortSetzen()
  kopf("PASSWORT")
  print("Muss auf allen Computern gleich sein.")
  print("Leer lassen = Schutz ausschalten.")
  print("")
  -- Erst warten, bis P losgelassen ist, sonst landen weitere "p" im Passwort
  local timer = os.startTimer(2)
  repeat
    local event, a = os.pullEvent()
  until event == "key_up" or event == "timer" and a == timer
  while true do
    write("Passwort: ")
    local eins = read("*")
    write("Noch einmal: ")
    if read("*") == eins then
      schreiben(PASSWORT_DATEI, eins)
      os.reboot()
      return
    end
    print("Das war nicht gleich, bitte neu:")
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

-- ---------- BomberOS (freiwillig): Desktop und mehrere Programme auf einem Computer ----------
local OS_AN = "os_an"
-- Bei den Reaktoren darf nichts dazwischenkommen, sie laufen immer allein
local NUR_ALLEIN = { fissionreactor_mekansim = true, fusionreactor_mekanism = true }
local kontext  -- gemeinsame Daten mit BomberOS, nil = laeuft ohne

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

local function osLaden(haupt)
  local text, aktuell = besorgen("bomber_os.lua")
  local start = text and load(text, "@bomber_os.lua", "t", _ENV)
  if not start then
    print("BomberOS nicht ladbar, starte ohne.")
    return
  end
  kontext = { haupt = haupt, stand = stand, osText = text, text = {}, extra = {}, passwort = passwort ~= nil,
    lesen = lesen, schreiben = schreiben, herunterladen = herunterladen, pruefsumme = pruefsumme,
    -- Eigene Pruefung je Programm, sonst gilt dieselbe Nachricht beim zweiten als wiederholt
    schutz = function() return schutzCode and schutzCode(passwort) or bomber end }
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
        kontext.senden(bomber.unterschreiben({ typ = "status", id = os.getComputerID(), nr = os.epoch("utc"),
          script = script, name = os.getComputerLabel(), summe = summe, extra = kontext.extra }))
      elseif not kontext and rednet.isOpen() then
        rednet.broadcast(bomber.unterschreiben({ typ = "status", id = os.getComputerID(), nr = os.epoch("utc"),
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
          os.reboot()
        end
      end
    end
  end
end

kopf("BOMBERCOMPUTER UPDATER")
print("Version: " .. stand:sub(1, 7))
schutzLaden()
local name = lesen(WAHL_DATEI) or auswaehlen()
if name then
  -- Den Stand mit Namen merken, damit ein anderes Script wieder geladen wird
  if aktualisieren(name) and stand ~= "main" then schreiben("updater_stand", stand .. " " .. name) end
  print("")
  if bomber.kennung then print("Passwort-Kennung: " .. bomber.kennung .. " (muss ueberall gleich sein)") end
  print("P = Passwort " .. (passwort and "aendern" or "setzen"))
  local darf, gedrueckt = not NUR_ALLEIN[name], false
  if darf then print("O = BomberOS " .. (fs.exists(OS_AN) and "ausschalten" or "einschalten")) end
  local timer = os.startTimer(1.5)
  repeat
    local event, a = os.pullEvent()
    if event == "char" and a:lower() == "p" then passwortSetzen() end
    if event == "char" and a:lower() == "o" and darf and not gedrueckt then
      gedrueckt = true  -- nur einmal, auch wenn die Taste gehalten wird
      if fs.exists(OS_AN) then fs.delete(OS_AN) else schreiben(OS_AN, "ja") end
      print("BomberOS ist jetzt " .. (fs.exists(OS_AN) and "an." or "aus."))
    end
  until event == "timer" and a == timer
  local osStart = darf and fs.exists(OS_AN) and osLaden(name)

  if fs.exists(name .. ".lua") then
    local zurueckgekehrt = false
    local bildschirm = term.current()
    while true do
      local ok, beendet, start = true, false, os.clock()
      -- Der Waechter fuer Strg+T steht vorn, damit er das Beenden vor dem Script bemerkt
      if osStart then
        kontext.melden = melden
        local lief, antwort = pcall(osStart, kontext)
        if lief then
          ok = antwort ~= "absturz"
        else
          -- BomberOS selbst ist kaputt: das Hauptprogramm laeuft trotzdem weiter
          term.redirect(bildschirm)
          kopf("BOMBEROS ABGESTUERZT, WEITER OHNE")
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

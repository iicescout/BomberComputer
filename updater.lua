-- UPDATER FUER ALLE COMPUTER (als startup.lua speichern)
-- Fragt beim ersten Start, welches Script dieser Computer ausfuehren soll.
-- Danach holt er bei jedem Start die neueste Version von GitHub.
local PROJEKT = "iicescout/BomberComputer"
local stand = "main"  -- wird durch die Nummer der neuesten Version ersetzt
local WAHL_DATEI = "updater_wahl"

local function lesen(datei)
  if not fs.exists(datei) then return nil end
  local f = fs.open(datei, "r")
  local inhalt = f.readAll()
  f.close()
  return inhalt
end

local function schreiben(datei, inhalt)
  local f = fs.open(datei, "w")
  f.write(inhalt)
  f.close()
end

-- GitHub liefert unter "main" bis zu 5 Minuten lang alte Dateien aus. Mit der
-- genauen Versionsnummer kommt immer die richtige. Klappt das nicht, bleibt "main".
local function standHolen()
  if not http then return end
  -- Dieselbe Abfrage, die auch git benutzt: ohne Limit und immer aktuell
  local antwort = http.get("https://github.com/" .. PROJEKT .. "/info/refs?service=git-upload-pack")
  if not antwort then return end
  local nummer = antwort.readAll():match("(%x+) refs/heads/main")
  antwort.close()
  if nummer and #nummer >= 40 then stand = nummer:sub(-40) end  -- davor steht noch die Laenge
end

local function herunterladen(datei)
  if not http then return nil, "HTTP ist auf dem Server aus" end
  local antwort, grund = http.get("https://raw.githubusercontent.com/" .. PROJEKT .. "/" .. stand .. "/" .. datei)
  if not antwort then return nil, grund or "keine Antwort" end
  local inhalt = antwort.readAll():gsub("\r\n", "\n")
  antwort.close()
  return inhalt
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

-- Ohne Passwort gilt jede Nachricht als echt
_G.bomber = {
  unterschreiben = function(n) return n end,
  pruefen = function() return passwort == nil, "falsch" end,
}

local function schutzLaden()
  if not passwort then return end
  local datei = "bomber_schutz.lua"
  local alt = lesen(datei)
  local inhalt = herunterladen(datei)
  if not inhalt or not load(inhalt, "@" .. datei, "t", {}) then inhalt = alt end
  if not inhalt then
    print("Schutz nicht ladbar, Funkbefehle sind gesperrt.")
    return
  end
  _G.bomber = load(inhalt, "@" .. datei, "t", _ENV)(passwort)
  -- Fuer Starts ohne Internet aufheben, wenn genug Platz ist
  if inhalt ~= alt and #inhalt - #(alt or "") + 1000 < fs.getFreeSpace("/") then schreiben(datei, inhalt) end
end

local function passwortSetzen()
  kopf("PASSWORT")
  print("Muss auf allen Computern gleich sein.")
  print("Leer lassen = Schutz ausschalten.")
  print("")
  write("Passwort: ")
  schreiben(PASSWORT_DATEI, read("*"))
  os.reboot()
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

local function aktualisieren(name)
  local datei = name .. ".lua"
  print("Suche Update fuer " .. name .. "...")
  local neu, grund = herunterladen(datei)
  if not neu then
    print("Kein Update moeglich: " .. grund)
    return
  end
  local alt = lesen(datei)
  if neu == alt then
    print("Alles aktuell.")
    return
  end
  if lesen(SCHLECHT_DATEI) == string.format("%.0f", pruefsumme(neu)) then
    print("Neue Version ist abgestuerzt, alte bleibt.")
    return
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
end

-- Der Updater haelt sich auch selbst aktuell
local function selbstAktualisieren()
  if shell.getRunningProgram() ~= "startup.lua" then return end
  local neu = herunterladen("updater.lua")
  if neu and neu:find("UPDATER FUER ALLE COMPUTER", 1, true) and load(neu, "@startup.lua", "t", {})
     and neu ~= lesen("startup.lua") and #neu - #lesen("startup.lua") + 500 < fs.getFreeSpace("/") then
    schreiben("startup.lua", neu)
    print("Updater erneuert.")
    -- Gleich mit dem neuen weitermachen, aber nur wenn er wirklich gespeichert ist
    if lesen("startup.lua") == neu then
      sleep(1)
      os.reboot()
    end
  end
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
      if rednet.isOpen() then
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
standHolen()
print("Version: " .. stand:sub(1, 7))
selbstAktualisieren()
schutzLaden()
local name = lesen(WAHL_DATEI) or auswaehlen()
if name then
  aktualisieren(name)
  print("")
  print("P = Passwort " .. (passwort and "aendern" or "setzen"))
  local timer = os.startTimer(2)
  repeat
    local event, a = os.pullEvent()
    if event == "char" and a:lower() == "p" then passwortSetzen() end
  until event == "timer" and a == timer

  if fs.exists(name .. ".lua") then
    local zurueckgekehrt = false
    while true do
      local ok, beendet, start = true, false, os.clock()
      -- Der Waechter fuer Strg+T steht vorn, damit er das Beenden vor dem Script bemerkt
      parallel.waitForAny(
        function()
          os.pullEventRaw("terminate")
          beendet = true
        end,
        function() ok = shell.run(name .. ".lua") end,
        function() melden(name) end)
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
      end
      print("Abgestuerzt, Neustart in 3 Sekunden...")
      sleep(3)
    end
  else print("Script nicht vorhanden: " .. name) end
end

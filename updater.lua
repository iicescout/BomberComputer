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

local function aktualisieren(name)
  local datei = name .. ".lua"
  print("Suche Update fuer " .. name .. "...")
  local neu, grund = herunterladen(datei)
  if not neu then
    print("Kein Update moeglich: " .. grund)
    return
  end
  if neu == lesen(datei) then
    print("Alles aktuell.")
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
  schreiben(datei, neu)
  print("Update installiert!")
end

-- Der Updater haelt sich auch selbst aktuell
local function selbstAktualisieren()
  if shell.getRunningProgram() ~= "startup.lua" then return end
  local neu = herunterladen("updater.lua")
  if neu and neu:find("UPDATER FUER ALLE COMPUTER", 1, true) and load(neu, "@startup.lua", "t", {})
     and neu ~= lesen("startup.lua") then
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

-- Pruefsumme (Adler-32), daran erkennt die Infozentrale veraltete Scripts
local function pruefsumme(inhalt)
  local a, b = 1, 0
  for i = 1, #inhalt do
    a = (a + inhalt:byte(i)) % 65521
    b = (b + a) % 65521
  end
  return b * 65536 + a
end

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
  local bruecke, timer = false, os.startTimer(0)
  while true do
    local event, a, n, protokoll = os.pullEvent()
    if event == "timer" and a == timer then
      bruecke = modemsOeffnen()
      if rednet.isOpen() then
        rednet.broadcast({ typ = "status", id = os.getComputerID(), nr = os.epoch("utc"), script = script,
          name = os.getComputerLabel(), summe = summe }, FUNK)
      end
      timer = os.startTimer(5)
    elseif event == "rednet_message" and protokoll == FUNK and type(n) == "table"
       and type(n.id) == "number" and type(n.nr) == "number" and n.id ~= os.getComputerID() then
      local schluessel = tostring(n.typ) .. n.id
      if n.nr > (gesehen[schluessel] or 0) then
        gesehen[schluessel] = n.nr
        if bruecke then rednet.broadcast(n, FUNK) end  -- vom Kabel zum Funk und umgekehrt
        if n.typ == "neustart" and type(n.ziele) == "table" and n.ziele[os.getComputerID()]
           and script ~= "fissionreactor_mekansim" then  -- die Notabschaltung darf nicht ausfallen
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
local name = lesen(WAHL_DATEI) or auswaehlen()
if name then
  aktualisieren(name)
  sleep(1)
  if fs.exists(name .. ".lua") then
    parallel.waitForAny(function() shell.run(name .. ".lua") end, function() melden(name) end)
  else print("Script nicht vorhanden: " .. name) end
end

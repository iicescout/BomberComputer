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
  local antwort = http.get("https://api.github.com/repos/" .. PROJEKT .. "/commits/main",
    { Accept = "application/vnd.github.sha" })
  if not antwort then return end
  local nummer = antwort.readAll():match("^%x+$")
  antwort.close()
  if nummer and #nummer == 40 then stand = nummer end
end

local function herunterladen(datei)
  if not http then return nil, "HTTP ist auf dem Server aus" end
  local antwort, grund = http.get("https://raw.githubusercontent.com/" .. PROJEKT .. "/" .. stand .. "/" .. datei)
  if not antwort then return nil, grund or "keine Antwort" end
  local inhalt = antwort.readAll():gsub("\r\n", "\n")
  antwort.close()
  return inhalt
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
    term.clear()
    term.setCursorPos(1, 1)
    print("Was soll dieser Computer sein?")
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

-- Der Updater haelt sich auch selbst aktuell (gilt ab dem naechsten Start)
local function selbstAktualisieren()
  if shell.getRunningProgram() ~= "startup.lua" then return end
  local neu = herunterladen("updater.lua")
  if neu and neu:find("UPDATER FUER ALLE COMPUTER", 1, true) and load(neu, "@startup.lua", "t", {})
     and neu ~= lesen("startup.lua") then
    schreiben("startup.lua", neu)
    print("Updater erneuert.")
  end
end

term.clear()
term.setCursorPos(1, 1)
standHolen()
print("Version: " .. stand:sub(1, 7))
selbstAktualisieren()
local name = lesen(WAHL_DATEI) or auswaehlen()
if name then
  aktualisieren(name)
  sleep(1)
  if fs.exists(name .. ".lua") then shell.run(name .. ".lua")
  else print("Script nicht vorhanden: " .. name) end
end

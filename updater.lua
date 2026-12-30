-- UPDATER FUER ALLE COMPUTER (als startup.lua speichern)
-- Kleiner Starter: holt den Kern (updater_kern.lua) und startet ihn. Der Kern fragt beim
-- ersten Mal, welches Script dieser Computer ausfuehren soll, und haelt es aktuell.
local PROJEKT = "iicescout/BomberComputer"
local KERN = "updater_kern.lua"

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

local function holen(adresse)
  if not http then return nil, "HTTP ist auf dem Server aus" end
  local antwort, grund = http.get(adresse)
  if not antwort then return nil, grund or "keine Antwort" end
  local inhalt = antwort.readAll():gsub("\r\n", "\n")
  antwort.close()
  return inhalt
end

-- Versionsnummer, dieselbe Abfrage wie bei git: ohne Limit und immer aktuell
local stand = "main"
local refs = holen("https://github.com/" .. PROJEKT .. "/info/refs?service=git-upload-pack")
local nummer = refs and refs:match("(%x+) refs/heads/main")
if nummer and #nummer >= 40 then stand = nummer:sub(-40) end

local function herunterladen(datei)
  return holen("https://raw.githubusercontent.com/" .. PROJEKT .. "/" .. stand .. "/" .. datei)
end

-- Ist seit dem letzten Start nichts Neues da, muss nichts geladen werden
local wahl = lesen("updater_wahl")
local gleich = wahl ~= nil and lesen("updater_stand") == stand .. " " .. wahl

-- Der Starter haelt sich auch selbst aktuell
if not gleich and shell.getRunningProgram() == "startup.lua" then
  local alt, neu = lesen("startup.lua"), herunterladen("updater.lua")
  if neu and neu ~= alt and neu:find("UPDATER FUER ALLE COMPUTER", 1, true)
     and load(neu, "@startup.lua", "t", {}) and #neu - #alt + 500 < fs.getFreeSpace("/") then
    schreiben("startup.lua", neu)
    print("Updater erneuert.")
    if lesen("startup.lua") == neu then
      sleep(1)
      os.reboot()
    end
  end
end

-- Ohne Netzwerk-Adresse gilt jede Nachricht als echt. Mit Adresse laedt der Kern die richtige Pruefung
local passwort = lesen("bomber_adresse") or lesen("bomber_passwort")  -- Passwort = von frueher
_G.bomber = {
  unterschreiben = function(n) return n end,
  pruefen = function() return passwort == nil or passwort == "", "falsch" end,
}

local kern = lesen(KERN)
if not (gleich and kern) then
  local neu = herunterladen(KERN)
  if neu and load(neu, "@" .. KERN, "t", {}) then
    if neu ~= kern then
      if #neu - #(kern or "") + 4000 < fs.getFreeSpace("/") then schreiben(KERN, neu)
      elseif kern then fs.delete(KERN) end  -- volle Speicher laden ihn bei jedem Start
    end
    kern = neu
  end
end

local start = kern and load(kern, "@" .. KERN, "t", _ENV)
if start then
  local ok, fehler = pcall(start, stand, gleich, lesen, schreiben, herunterladen)
  if ok or fehler == "Terminated" then return end
  print("Updater-Fehler: " .. tostring(fehler))
end
-- Notbetrieb ohne Kern: das vorhandene Script trotzdem am Laufen halten
while wahl and fs.exists(wahl .. ".lua") and not shell.run(wahl .. ".lua") do
  print("Neustart in 3 Sekunden...")
  sleep(3)
end

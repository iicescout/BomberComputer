-- SCHILDER-ZENTRALE: Raumnamen per Funk aendern
local PROTOKOLL = "schildnetz"

local FARBEN = {
  weiss = "white", orange = "orange", gelb = "yellow", hellgruen = "lime", gruen = "green",
  hellblau = "lightBlue", tuerkis = "cyan", blau = "blue", lila = "purple", rot = "red",
}

peripheral.find("modem", rednet.open)
if not rednet.isOpen() then error("Kein Modem gefunden!", 0) end

local schilder = {}  -- Computer-ID -> { text, farbe, zeit }
local tippt = false

local function liste()
  local ids = {}
  for id, s in pairs(schilder) do
    if os.clock() - s.zeit < 10 then ids[#ids + 1] = id end
  end
  table.sort(ids)
  return ids
end

local function zeichnen()
  if tippt then return end
  term.clear()
  term.setCursorPos(1, 1)
  print("=== Schilder-Zentrale ===")
  print("")
  local ids = liste()
  if #ids == 0 then print("Suche Schilder...") end
  for i, id in ipairs(ids) do
    if i > 9 then break end
    print(i .. ") " .. schilder[id].text .. "  (ID " .. id .. ")")
  end
  print("")
  print("Zahl druecken = Schild aendern")
end

local function empfangen()
  while true do
    local id, n = rednet.receive(PROTOKOLL)
    if type(n) == "table" and n.typ == "schild" and type(n.text) == "string" then
      schilder[id] = { text = n.text, farbe = n.farbe, zeit = os.clock() }
      zeichnen()
    end
  end
end

-- Fragt so lange, bis die Farbe gueltig ist. nil = Farbe bleibt gleich
local function farbeFragen()
  while true do
    write("Farbe (Enter = gleich): ")
    local wahl = read():lower():gsub("%s", "")
    if wahl == "" then return nil end
    if wahl == "rgb" or wahl:match("^#%x%x%x%x%x%x$") then return wahl end
    if FARBEN[wahl] then return FARBEN[wahl] end
    print("Diese Farbe kenne ich nicht: " .. wahl)
  end
end

-- Wartet bis zu 4 Sekunden, bis das Schild die neuen Werte zurueckmeldet
local function bestaetigt(id, text, farbe)
  for _ = 1, 20 do
    sleep(0.2)
    local s = schilder[id]
    if s.text == text and (not farbe or s.farbe == farbe) then return true end
  end
  return false
end

local function bedienen()
  while true do
    zeichnen()
    local _, zeichen = os.pullEvent("char")
    local id = liste()[tonumber(zeichen)]
    if id then
      tippt = true
      term.clear()
      term.setCursorPos(1, 1)
      print("Alter Name: " .. schilder[id].text)
      write("Neuer Name (Enter = gleich): ")
      local text = read()
      if not text:find("%S") then text = schilder[id].text end
      print("")
      print("weiss, orange, gelb, hellgruen, gruen,")
      print("hellblau, tuerkis, blau, lila, rot,")
      print("rgb = Regenbogen, #ff8800 = eigene Farbe")
      local farbe = farbeFragen()
      rednet.send(id, { typ = "aendern", text = text, farbe = farbe }, PROTOKOLL)
      print("Warte auf das Schild...")
      print(bestaetigt(id, text, farbe) and "Uebernommen!"
        or "Keine Antwort! Laeuft am Schild die neue Version?")
      sleep(2)
      tippt = false
    end
  end
end

parallel.waitForAny(empfangen, bedienen)

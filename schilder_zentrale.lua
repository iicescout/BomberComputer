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
local seite = 1
local PRO_SEITE = 9

-- Schutz durch die Netzwerk-Adresse. "bomber" kommt vom Updater, ohne Adresse gilt alles als echt
local function signiert(n) return bomber and bomber.unterschreiben(n) or n end


local function liste()
  local ids = {}
  for id, s in pairs(schilder) do
    if os.clock() - s.zeit < 10 then ids[#ids + 1] = id end
  end
  table.sort(ids)
  return ids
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

local function zeichnen()
  if tippt then return end
  kopf("SCHILDER-ZENTRALE")
  local ids = liste()
  if #ids == 0 then print("Suche Schilder...") end
  local seiten = math.max(1, math.ceil(#ids / PRO_SEITE))
  seite = math.min(seite, seiten)
  for i = 1, PRO_SEITE do
    local id = ids[(seite - 1) * PRO_SEITE + i]
    if id then
      local ende = "  (ID " .. id .. ")"
      local text, platz = schilder[id].text, term.getSize() - 4 - #ende
      if #text > platz then text = text:sub(1, platz - 2) .. ".." end
      print(i .. ") " .. text .. ende)
    end
  end
  print("")
  print("Zahl druecken = Schild aendern")
  if seiten > 1 then print("W = weiter   Seite " .. seite .. " von " .. seiten) end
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

-- Fragt einen Text nach dem anderen ab. Mehrere blendet das Schild im Wechsel ein und aus
local function textFragen(alt)
  print("Jetzt: " .. alt)
  print("Mehrere Texte wechseln sich ab.")
  print("")
  write("Text 1 (Enter = gleich): ")
  local texte = { read() }
  if not texte[1]:find("%S") then return alt end
  while true do
    write("Text " .. #texte + 1 .. " (Enter = fertig): ")
    local text = read()
    if not text:find("%S") then return table.concat(texte, " | ") end
    texte[#texte + 1] = text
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
    if zeichen:lower() == "w" then
      seite = seite % math.max(1, math.ceil(#liste() / PRO_SEITE)) + 1
    end
    local nr = tonumber(zeichen)
    local id = nr and nr > 0 and liste()[(seite - 1) * PRO_SEITE + nr]
    if id then
      tippt = true
      kopf("SCHILD AENDERN")
      local text = textFragen(schilder[id].text)
      print("")
      print("weiss, orange, gelb, hellgruen, gruen,")
      print("hellblau, tuerkis, blau, lila, rot,")
      print("rgb = Regenbogen, #ff8800 = eigene Farbe")
      local farbe = farbeFragen()
      rednet.send(id, signiert({ typ = "aendern", text = text, farbe = farbe }), PROTOKOLL)
      print("Warte auf das Schild...")
      print(bestaetigt(id, text, farbe) and "Uebernommen!"
        or "Keine Antwort! Laeuft am Schild die neue Version?")
      sleep(2)
      tippt = false
    end
  end
end

parallel.waitForAny(empfangen, bedienen)

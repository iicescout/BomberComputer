-- SPEICHER-COMPUTER am Energy Pylon (als startup.lua speichern)
-- ===== HIER ANPASSEN =====
-- Energy Detectors, mehrere so: { "energyDetector_0", "energyDetector_2" }
local INPUT  = { "energyDetector_1" }  -- in der Leitung ZUM Speicher
local OUTPUT = { "energyDetector_0" }  -- in der Leitung VOM Speicher weg
local EINHEIT = "FE"                   -- oder "RF" oder "OP", ist alles dasselbe
-- =========================

local PROTOKOLL = "farmnetz"
local DATEI = "speicher_stand"

peripheral.find("modem", rednet.open)
if not rednet.isOpen() then error("Kein Modem gefunden!", 0) end

-- Genaue Werte gibt es nur mit neueren Versionen von Draconic Evolution
local function speicherLesen()
  local p = peripheral.find("draconic_rf_storage")
  if p then
    local ok, w = pcall(function()
      local w = { voll = p.getEnergyStored(), max = p.getMaxEnergyStored() }
      if p.getInputPerTick and p.getOutputPerTick then
        w.rein, w.raus = p.getInputPerTick(), p.getOutputPerTick()
      end
      return w
    end)
    if ok then return w end
  end
  return { voll = 0, max = 0, unbekannt = true }
end

-- Summe aller Detectors, geglaettet ueber die letzten 5 Messungen
local function messer(liste)
  local verlauf = {}
  return function()
    local summe, gefunden = 0, false
    for _, name in ipairs(liste) do
      local ok, rate = pcall(peripheral.call, name, "getTransferRate")
      if ok and type(rate) == "number" then
        summe, gefunden = summe + rate, true
      end
    end
    if not gefunden then
      verlauf = {}
      return nil
    end
    table.insert(verlauf, summe)
    if #verlauf > 5 then table.remove(verlauf, 1) end
    local gesamt = 0
    for _, v in ipairs(verlauf) do gesamt = gesamt + v end
    return gesamt / #verlauf
  end
end

local inputLesen, outputLesen = messer(INPUT), messer(OUTPUT)

-- Mit Taste T vertauscht. Steht in einer Datei, damit Updates es nicht zuruecksetzen
local TAUSCH_DATEI = "speicher_tausch"
if fs.exists(TAUSCH_DATEI) then inputLesen, outputLesen = outputLesen, inputLesen end

local function tauschen()
  inputLesen, outputLesen = outputLesen, inputLesen
  if fs.exists(TAUSCH_DATEI) then fs.delete(TAUSCH_DATEI)
  else
    local f = fs.open(TAUSCH_DATEI, "w")
    f.write("ja")
    f.close()
  end
end

-- ---------- Mitgezaehlter Speicherstand ----------
local stand = nil      -- nil = es wurde noch kein Startwert eingegeben
local eingabe = false  -- true, solange der Startwert getippt wird

if fs.exists(DATEI) then
  local f = fs.open(DATEI, "r")
  stand = tonumber(f.readAll())
  f.close()
end

local function speichern()
  if not stand then return end
  local f = fs.open(DATEI, "w")
  f.write(string.format("%.0f", stand))
  f.close()
end

local FAKTOR = { tsd = 1e3, mio = 1e6, mrd = 1e9, bio = 1e12, brd = 1e15, trio = 1e18 }

-- Versteht "5,2 Bio", "5.2e12" und "5.200.000.000.000"
local function zahlLesen(text)
  text = text:lower():gsub("%s", "")
  local zahl, wort = text:match("^([%d.,]+)(%a+)$")
  if zahl and FAKTOR[wort] then
    local n = tonumber((zahl:gsub(",", ".")))
    return n and n * FAKTOR[wort]
  end
  if text:find("e") then return tonumber((text:gsub(",", "."))) end
  return tonumber((text:gsub("[.,]", "")))
end

local function rate(wert)
  return wert and string.format("%.0f ", wert) .. EINHEIT .. "/t" or "kein Detector"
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

local function messen()
  local letzte, runden = os.clock(), 0
  while true do
    local w = speicherLesen()
    w.rein = inputLesen() or w.rein
    w.raus = outputLesen() or w.raus
    w.fluss = (w.rein or 0) - (w.raus or 0)
    w.typ = "speicher"

    -- 20 Ticks pro Sekunde, nur zaehlen wenn beide Detectors da sind
    local jetzt = os.clock()
    if stand and w.rein and w.raus then
      stand = math.max(0, stand + w.fluss * (jetzt - letzte) * 20)
    end
    letzte = jetzt
    if w.unbekannt and stand then
      w.voll, w.unbekannt, w.geschaetzt = stand, nil, true
    end
    rednet.broadcast(w, PROTOKOLL)

    runden = runden + 1
    if runden % 10 == 0 then speichern() end

    if not eingabe then
      kopf("ENERGIESPEICHER")
      print("Gespeichert: " .. (w.unbekannt and "Startwert fehlt"
        or string.format("%.4g ", w.voll) .. EINHEIT))
      print("Input:  " .. rate(w.rein))
      print("Output: " .. rate(w.raus))
      print("")
      print("S = Speicherstand eingeben")
      print("T = Input und Output tauschen")
      print("")
      print("Gefundene Energy Detectors:")
      for _, name in ipairs(peripheral.getNames()) do
        if peripheral.getType(name) == "energyDetector" then print(" " .. name) end
      end
    end
    sleep(1)
  end
end

local function tasten()
  while true do
    local _, zeichen = os.pullEvent("char")
    if zeichen:lower() == "t" then tauschen()
    elseif zeichen:lower() == "s" then
      eingabe = true
      kopf("SPEICHERSTAND EINGEBEN")
      print("Wie viel zeigt der Energiekern an?")
      print("Beispiele: 5,2 Bio oder 5.2e12")
      print("(Tsd, Mio, Mrd, Bio, Brd, Trio)")
      write("> ")
      local n = zahlLesen(read())
      if n then
        stand = n
        speichern()
        print("Gespeichert!")
      else
        print("Das war keine gueltige Zahl.")
      end
      sleep(1.5)
      eingabe = false
    end
  end
end

parallel.waitForAny(messen, tasten)

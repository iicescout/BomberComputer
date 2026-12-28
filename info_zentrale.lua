-- INFO-COMPUTER mit Monitor 7 breit x 3 hoch (als startup.lua speichern)
-- ===== HIER ANPASSEN =====
local HAUPT_ID = nil  -- optional: nur diesem Hauptcomputer vertrauen, z.B. 2
local EINHEIT = "FE"  -- oder "RF" oder "OP", ist alles dasselbe
-- =========================

local PROTOKOLL = "farmnetz"
local REAKTOR_PROTOKOLL = "reaktornetz"
local TIMEOUT = 3
local REAKTOR_TIMEOUT = 6

peripheral.find("modem", rednet.open)
if not rednet.isOpen() then error("Kein Modem gefunden!", 0) end

local farmen = { an = {}, gesamt = 0, letzte = nil }
local speicher = nil
local funk = { wert = nil, letzte = 0 }  -- Speicherwerte vom Speicher-Computer
local reaktor = { wert = nil, letzte = 0 }  -- Werte vom Reaktor-Computer

-- ---------- Daten holen ----------
local function speicherLesen()
  for _, p in ipairs({ peripheral.find("draconic_rf_storage") }) do
    local ok, wert = pcall(function()
      local w = { voll = p.getEnergyStored(), max = p.getMaxEnergyStored(),
                  fluss = p.getTransferPerTick() }
      if p.getInputPerTick and p.getOutputPerTick then
        w.rein, w.raus = p.getInputPerTick(), p.getOutputPerTick()
      end
      return w
    end)
    if ok then return wert end
  end
  return nil
end

-- ---------- Text ----------
local EINHEITEN = { { 1e18, " Exa" }, { 1e15, " Peta" }, { 1e12, " Tera" },
                    { 1e9, " Giga" }, { 1e6, " M" }, { 1e3, " k" } }

local function zahl(n)
  for _, e in ipairs(EINHEITEN) do
    if math.abs(n) >= e[1] then
      return (string.format("%.2f", n / e[1]):gsub("%.", ",")) .. e[2]
    end
  end
  return string.format("%d", math.floor(n))
end

local function dauer(sekunden)
  local minuten = math.floor(sekunden / 60)
  if minuten < 1 then return "unter 1 Min" end
  if minuten < 60 then return minuten .. " Min" end
  local stunden = math.floor(minuten / 60)
  if stunden < 48 then return stunden .. " Std " .. minuten % 60 .. " Min" end
  return math.floor(stunden / 24) .. " Tage"
end

-- ---------- Zeichnen ----------
local function text(win, x, y, inhalt, farbe)
  win.setCursorPos(x, y)
  win.setBackgroundColor(colors.black)
  win.setTextColor(farbe or colors.white)
  win.write(inhalt)
end

-- Ueberschrift mit feiner Linie darunter
local function ueberschrift(win, x, breite, inhalt)
  text(win, x, 3, inhalt, colors.yellow)
  text(win, x, 4, ("\140"):rep(breite), colors.gray)
end

-- In Ordnung = Verbindung da, keine Notabschaltung und keine Gefahr.
-- Ein von Hand ausgeschalteter Reaktor ist auch in Ordnung.
local function reaktorOk()
  local w = reaktor.wert
  if not w or os.clock() - reaktor.letzte >= REAKTOR_TIMEOUT then return false end
  return not w.fehler and not w.notaus and not w.gesperrt
    and type(w.temp) == "number" and w.temp < 1200
end

local function farmenZeichnen(win, breite, h)
  ueberschrift(win, 2, breite - 2, "AKTIVE FARMEN")
  if reaktorOk() then text(win, 2, 6, "Fission Reactor I.O", colors.lime)
  else text(win, 2, 6, "Fission Reactor n.i.o", colors.red) end

  if not farmen.letzte or os.clock() - farmen.letzte >= TIMEOUT then
    text(win, 2, 9, "Keine Verbindung", colors.red)
    return
  end
  local anzahl = #farmen.an .. "/" .. farmen.gesamt
  text(win, breite - #anzahl, 3, anzahl, colors.white)
  if #farmen.an == 0 then
    text(win, 2, 9, "Keine Farm aktiv", colors.lightGray)
  end

  -- Bis 5 Farmen eine Spalte, darueber zwei. Ab 11 Farmen ohne Leerzeilen
  local spalten = #farmen.an > 5 and 2 or 1
  local abstand = #farmen.an > 10 and 1 or 2
  local spalte = math.floor((breite - 2) / spalten)
  local reihen = math.ceil(#farmen.an / spalten)
  for i, name in ipairs(farmen.an) do
    local x = 2 + math.floor((i - 1) / reihen) * spalte
    local y = 9 + (i - 1) % reihen * abstand
    if y <= h then
      text(win, x, y, "\7", colors.lime)
      text(win, x + 2, y, tostring(name):sub(1, spalte - 3))
    end
  end
end

local function speicherZeichnen(win, x, breite)
  ueberschrift(win, x, breite, "ENERGIESPEICHER")
  if not speicher then
    text(win, x, 6, "Nicht verbunden", colors.red)
    return
  end
  local s = speicher
  local function zeile(y, name, wert, farbe)
    text(win, x, y, name, colors.lightGray)
    text(win, x + 15, y, wert, farbe)
  end

  -- unbekannt = kein Fuellstand, geschaetzt = vom Speicher-Computer mitgezaehlt
  local bekannt = s.max > 0 and s.max < 9.2e18
  if s.unbekannt then
    zeile(6, "Gespeichert", "Startwert fehlt", colors.gray)
  else
    zeile(6, "Gespeichert", (s.geschaetzt and "ca. " or "") .. zahl(s.voll) .. " " .. EINHEIT,
      colors.lightBlue)
  end
  if bekannt then zeile(7, "Maximum", zahl(s.max) .. " " .. EINHEIT) end

  local function rate(y, name, wert, f)
    if wert then zeile(y, name, zahl(wert) .. " " .. EINHEIT .. "/t", f)
    else zeile(y, name, "kein Detector", colors.gray) end
  end
  rate(9, "Input", s.rein, colors.lime)
  rate(11, "Output", s.raus, colors.red)

  if s.rein and s.raus then
    text(win, x, 13, ("\140"):rep(breite), colors.gray)
    zeile(15, "Differenz", (s.fluss >= 0 and "+" or "") .. zahl(s.fluss) .. " " .. EINHEIT .. "/t",
      s.fluss >= 0 and colors.lime or colors.red)
    if s.voll > 0 and s.fluss < 0 then
      zeile(17, "Leer in", dauer(s.voll / -s.fluss / 20), colors.orange)
    elseif bekannt and s.fluss > 0 and s.voll < s.max then
      zeile(17, "Voll in", dauer((s.max - s.voll) / s.fluss / 20), colors.lime)
    end
  end
end

local function zeichnen()
  local ziel = peripheral.find("monitor")
  if ziel then ziel.setTextScale(1) else ziel = term.current() end
  local b, h = ziel.getSize()
  local win = window.create(ziel, 1, 1, b, h, false)
  win.setBackgroundColor(colors.black)
  win.clear()

  win.setBackgroundColor(colors.blue)
  win.setTextColor(colors.white)
  win.setCursorPos(1, 1)
  win.write((" "):rep(b))
  win.setCursorPos(math.floor((b - 12) / 2) + 1, 1)
  win.write("INFOZENTRALE")

  local links = math.floor(b * 0.42)
  farmenZeichnen(win, links, h)
  for y = 3, h - 1 do text(win, links + 1, y, "\149", colors.gray) end
  local x = links + 4
  speicherZeichnen(win, x, b - x)
  win.setVisible(true)
end

-- ---------- Ablauf ----------
local function empfangen()
  while true do
    local id, n, protokoll = rednet.receive()
    if type(n) ~= "table" then n = {} end
    if protokoll == REAKTOR_PROTOKOLL then
      if n.typ == "reaktor" and type(n.werte) == "table" then
        reaktor = { wert = n.werte, letzte = os.clock() }
      end
    elseif protokoll ~= PROTOKOLL then
      -- andere Funknetze ignorieren
    elseif n.typ == "farmen" and type(n.an) == "table"
       and (not HAUPT_ID or id == HAUPT_ID) then
      farmen = { an = n.an, gesamt = tonumber(n.gesamt) or 0, letzte = os.clock() }
    elseif n.typ == "speicher" and type(n.voll) == "number"
       and type(n.max) == "number" and type(n.fluss) == "number" then
      funk = { wert = n, letzte = os.clock() }
    end
  end
end

local function anzeigen()
  while true do
    speicher = speicherLesen()
    if not speicher and os.clock() - funk.letzte < TIMEOUT then speicher = funk.wert end
    zeichnen()
    sleep(1)
  end
end

parallel.waitForAny(empfangen, anzeigen)

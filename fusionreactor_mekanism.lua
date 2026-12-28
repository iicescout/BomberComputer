-- FUSIONSREAKTOR-REGLER fuer Better Fusion Reactor (Mekanism)
-- Computer direkt oder per Wired Modem an den Reactor Logic Adapter anschliessen
-- (am Port gibt es die noetigen Funktionen nicht), ein Monitor ist freiwillig.
-- Haelt die Reaktivitaet (CR) von selbst am Zielwert (TR).
-- ===== HIER ANPASSEN =====
local NAME = "FUSIONSREAKTOR"  -- Ueberschrift auf dem Monitor
local TOLERANZ = 1             -- ab diesem Abstand zwischen CR und TR wird nachgeregelt
local WARN_FEHLER = 50         -- Prozent Fehlerlevel (ER), ab dem gewarnt wird
-- =========================

-- Eine Aenderung laeuft im Mod ueber 100 Ticks, vorher nimmt er keine neue an
local WARTEN = 5.5

local daten = nil       -- letzte Werte
local meldung = nil     -- Problem beim Auslesen
local richtung = -1     -- zuletzt benutzte Richtung, 1 = hoch, -1 = runter
local aktion = "Warte"  -- was der Regler gerade macht

-- ---------- Reaktor ----------
local function reaktorFinden()
  for _, name in ipairs(peripheral.getNames()) do
    local p = peripheral.wrap(name)
    if p and p.getEfficiency and p.adjustReactivity then return p end
  end
  return nil
end

-- Der Mod verraet CR und TR nicht, aber aus der Effizienz folgt der genaue Abstand:
-- Effizienz = 22 / (Abstand / 100 + 0,2) - 10
local function abstandAus(effizienz)
  return math.max(0, math.min(100, 100 * (22 / (effizienz + 10) - 0.2)))
end

-- Fehlt eine Funktion in dieser Mod-Version, bleibt nur dieser eine Wert leer
local function wert(p, funktion)
  if not p[funktion] then return nil end
  local ok, w = pcall(p[funktion])
  return ok and tonumber(w) or nil
end

local function auslesen()
  local p = reaktorFinden()
  if not p then
    daten, meldung = nil, "Kein Logic Adapter gefunden"
    return
  end
  local ok, effizienz = pcall(p.getEfficiency)
  if not ok then
    daten, meldung = nil, "Reaktor nicht lesbar"
    return
  end
  meldung = nil
  daten = {
    effizienz = effizienz,
    an = effizienz > 0,  -- brennt er, sind es immer mindestens 8 Prozent
    abstand = effizienz > 0 and abstandAus(effizienz) or nil,
    fehler = wert(p, "getErrorLevel"),
    plasma = wert(p, "getPlasmaTemperature"),
    rate = wert(p, "getInjectionRate"),
    deuterium = wert(p, "getDeuteriumFilledPercentage"),
    tritium = wert(p, "getTritiumFilledPercentage"),
  }
end

-- ---------- Regler ----------
-- Der Abstand ist bekannt, die Richtung nicht. War sie falsch, geht es beim
-- naechsten Mal mit dem neu berechneten Abstand in die andere.
local function regeln()
  local nachgeregelt = false
  while true do
    local pause = 0.5
    local p = reaktorFinden()
    local ok, effizienz = false, nil
    if p then ok, effizienz = pcall(p.getEfficiency) end
    if not ok or effizienz <= 0 then
      aktion, nachgeregelt = "Warte auf Reaktor", false
    else
      local abstand = abstandAus(effizienz)
      if abstand <= TOLERANZ then
        aktion, nachgeregelt = "Haelt Zielwert", false
      else
        if nachgeregelt then richtung = -richtung end
        if pcall(p.adjustReactivity, richtung * abstand) then
          aktion = (richtung > 0 and "Hoch um " or "Runter um ") .. string.format("%.1f", abstand)
          nachgeregelt, pause = true, WARTEN
        else
          aktion, nachgeregelt = "Regeln fehlgeschlagen", false
        end
      end
    end
    sleep(pause)
  end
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
  for farbe, w in pairs(DESIGN) do ziel.setPaletteColor(farbe, w) end
end

-- Schlanker Knopf mit runden Ecken, 3 Zeilen hoch, der Rand ist ein Drittel Zeile dick
local function pille(text, x, y, breite, inhalt, farbe, rand)
  rand = rand or farbe
  local rechts, innen = x + breite - 1, breite - 2
  text(x, y, "\159", colors.black, rand)
  text(x + 1, y, ("\143"):rep(innen), colors.black, rand)
  text(rechts, y, "\144", rand, colors.black)
  text(x, y + 1, "\149", rand, farbe)
  text(x + 1, y + 1, (" "):rep(innen), colors.white, farbe)
  text(rechts, y + 1, "\149", farbe, rand)
  text(x, y + 2, "\130", rand, colors.black)
  text(x + 1, y + 2, ("\131"):rep(innen), rand, colors.black)
  text(rechts, y + 2, "\129", rand, colors.black)
  inhalt = inhalt:sub(1, innen)
  text(x + math.floor((breite - #inhalt) / 2), y + 1, inhalt, colors.white, farbe)
end

-- ---------- Anzeige ----------
local function komma(format, n) return (string.format(format, n):gsub("%.", ",")) end

local function grad(n)
  if n >= 1e9 then return komma("%.2f Mrd K", n / 1e9) end
  if n >= 1e6 then return komma("%.1f Mio K", n / 1e6) end
  return komma("%.0f K", n)
end

local function hochSchlecht(n, warnung, gefahr)
  return n >= gefahr and colors.red or n >= warnung and colors.orange or colors.lime
end
local function tiefSchlecht(n, warnung, gefahr)
  return n <= gefahr and colors.red or n <= warnung and colors.orange or colors.lime
end

local function warnung(d)
  if d.fehler and d.fehler >= WARN_FEHLER then return "FEHLERLEVEL HOCH!" end
  if d.deuterium and d.deuterium <= 0.05 then return "DEUTERIUM FAST LEER!" end
  if d.tritium and d.tritium <= 0.05 then return "TRITIUM FAST LEER!" end
  if not d.an then return "REAKTOR IST AUS" end
  return nil
end

local function zeichnen()
  local ziel = peripheral.find("monitor")
  if ziel then
    -- Groesste Schrift suchen, bei der alles draufpasst
    for stufe = 10, 1, -1 do
      ziel.setTextScale(stufe / 2)
      local b, h = ziel.getSize()
      if b >= 32 and h >= 18 then break end
    end
  else
    ziel = term.current()
  end
  designSetzen(ziel)
  local b, h = ziel.getSize()
  local win = window.create(ziel, 1, 1, b, h, false)

  local function text(x, y, inhalt, farbe, hinter)
    win.setCursorPos(x, y)
    win.setTextColor(farbe or colors.white)
    win.setBackgroundColor(hinter or colors.black)
    win.write(inhalt)
  end
  local function zeile(y, name, inhalt, farbe)
    text(2, y, name, colors.lightGray)
    text(17, y, inhalt or "-", inhalt and farbe or colors.lightGray)
  end

  win.setBackgroundColor(colors.black)
  win.clear()
  text(1, 1, (" "):rep(b), colors.white, colors.blue)
  text(math.max(1, math.floor((b - #NAME) / 2) + 1), 1, NAME, colors.white, colors.blue)

  local d = daten
  if not d then
    text(2, 3, meldung or "Starte...", colors.red)
  else
    zeile(3, "Status", d.an and "AN" or "AUS", d.an and colors.lime or colors.red)
    zeile(4, "Effizienz", komma("%.1f%%", d.effizienz), tiefSchlecht(d.effizienz, 80, 50))
    zeile(5, "Abstand", d.abstand and komma("%.1f", d.abstand), colors.lightBlue)
    zeile(6, "Fehlerlevel", d.fehler and komma("%.1f%%", d.fehler),
      d.fehler and hochSchlecht(d.fehler, 20, WARN_FEHLER))

    zeile(8, "Plasma", d.plasma and grad(d.plasma), colors.lightBlue)
    zeile(9, "Einspritzrate", d.rate and tostring(math.floor(d.rate)), colors.white)

    zeile(11, "Deuterium", d.deuterium and komma("%.1f%%", d.deuterium * 100),
      d.deuterium and tiefSchlecht(d.deuterium, 0.3, 0.05))
    zeile(12, "Tritium", d.tritium and komma("%.1f%%", d.tritium * 100),
      d.tritium and tiefSchlecht(d.tritium, 0.3, 0.05))
    zeile(13, "Regler", (aktion:gsub("%.", ",")), colors.yellow)

    local w = warnung(d)
    pille(text, 2, 15, b - 2, w or "Alles in Ordnung", w and colors.red or colors.green)
  end
  win.setVisible(true)
end

-- ---------- Ablauf ----------
local function anzeigen()
  while true do
    pcall(auslesen)
    pcall(zeichnen)  -- ein Anzeigefehler darf den Regler nicht stoppen
    sleep(1)
  end
end

parallel.waitForAny(regeln, anzeigen)

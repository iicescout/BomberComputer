-- FUSIONSREAKTOR-REGLER fuer Better Fusion Reactor (Mekanism)
-- Computer direkt oder per Wired Modem an den Reactor Logic Adapter anschliessen
-- (am Port gibt es die noetigen Funktionen nicht), ein Monitor ist freiwillig.
-- Haelt die Reaktivitaet (CR) von selbst am Zielwert (TR) und passt die
-- Einspritzrate an Brennstoff und Fehlerlevel (ER) an.
-- ===== HIER ANPASSEN =====
local NAME = "FUSIONSREAKTOR"  -- Ueberschrift auf dem Monitor
local TOLERANZ = 1             -- ab diesem Abstand zwischen CR und TR wird nachgeregelt
local WARN_FEHLER = 50         -- Prozent Fehlerlevel (ER), ab dem gewarnt wird
local RATE_AUTO = true         -- false = Einspritzrate nur anzeigen, nicht aendern
local RATE_MIN = 20            -- kleinste Einspritzrate
local RATE_MAX = 500           -- groesste Einspritzrate, mehr als 500 erlaubt der Mod nicht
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
local function wert(p, funktion, ...)
  if not p[funktion] then return nil end
  local ok, w = pcall(p[funktion], ...)
  return ok and tonumber(w) or nil
end

-- Mekanism rechnet in Joule, der Kurs steht in dessen Config (normal 1 J = 0,4 FE)
local function inFE(joule)
  if mekanismEnergyHelper then
    local ok, fe = pcall(mekanismEnergyHelper.joulesToFE, joule)
    if ok and tonumber(fe) then return tonumber(fe) end
  end
  return joule * 0.4
end

-- getProductionRate gilt fuer ein voll aufgeheiztes Gehaeuse, darum auf die jetzige
-- Temperatur umrechnen. Der Effizienz-Bonus darin kommt nur in der Anzeige des Mods
-- vor, nicht in der wirklich erzeugten Energie, und wird wieder herausgerechnet.
local function erzeugung(p, effizienz)
  local voll = wert(p, "getProductionRate")
  local jetzt, ziel = wert(p, "getCaseTemperature"), wert(p, "getMaxCasingTemperature", false)
  if not (voll and jetzt and ziel) or ziel <= 0 then return nil end
  return inFE(voll / ((effizienz / 50 + 2) / 3) * jetzt / ziel)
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
    erzeugt = erzeugung(p, effizienz),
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

-- ---------- Einspritzrate ----------
local RATE_PAUSE = 30     -- Sekunden zwischen zwei Erhoehungen, das Plasma reagiert langsam
local MERKEN = 1800       -- so lange gilt eine Rate, die zu hoch war, als Obergrenze
local ER_RUHIG = 8        -- nur erhoehen, wenn ER die ganze Zeit darunter blieb
local ER_HOCH = 15        -- ab hier senken
local ER_NOT = 30         -- ab hier sofort auf die kleinste Rate
local RUHE_PLASMA = 3.2e9 -- ruhigster Punkt, kaelter wird die Regelung wieder schwerer
local rateInfo = ""       -- Anzeige hinter der Rate

local function gerade(n) return math.max(RATE_MIN, math.min(RATE_MAX, math.floor(n / 2) * 2)) end

local function rateRegeln()
  local grenze, grenzeBis = RATE_MAX, 0
  local seit, fehlerSpitze, tankTief = os.clock(), 0, 1  -- seit der letzten Aenderung
  local gesenkt = -100

  while true do
    sleep(0.25)
    local p = reaktorFinden()
    local effizienz = p and wert(p, "getEfficiency")
    local rate = p and wert(p, "getInjectionRate")
    local fehler = p and wert(p, "getErrorLevel")
    local deuterium = p and wert(p, "getDeuteriumFilledPercentage")
    local tritium = p and wert(p, "getTritiumFilledPercentage")
    local jetzt = os.clock()

    local function setzen(neu, info)
      neu = gerade(neu)
      if neu ~= rate and not pcall(p.setInjectionRate, neu) then
        rateInfo = "Fehler"
        return
      end
      rateInfo = info
      seit, fehlerSpitze, tankTief = jetzt, 0, 1
    end
    local function senken(faktor, info)
      grenze, grenzeBis = math.max(RATE_MIN, rate * 0.94), jetzt + MERKEN
      gesenkt = jetzt
      setzen(rate * faktor, info)
    end

    if not (effizienz and rate and fehler and deuterium and tritium and p.setInjectionRate) then
      rateInfo = ""
    elseif effizienz <= 0 then
      -- Reaktor aus: Rate zum Zuenden in Ruhe lassen
      rateInfo = ""
      seit, fehlerSpitze, tankTief = jetzt, 0, 1
    else
      local tank = math.min(deuterium, tritium)
      fehlerSpitze, tankTief = math.max(fehlerSpitze, fehler), math.min(tankTief, tank)
      if jetzt >= grenzeBis then grenze = RATE_MAX end

      if rate < RATE_MIN or rate > RATE_MAX or rate % 2 ~= 0 then
        setzen(rate, "")
      elseif tank < 0.25 and rate > RATE_MIN then
        senken(0.6, "Tank leer")
      elseif tank < 0.5 and rate > RATE_MIN and jetzt - gesenkt >= 1 then
        senken(0.85, "Tank sinkt")
      elseif fehler >= ER_HOCH and rate > RATE_MIN and jetzt - gesenkt >= 10
             and (wert(p, "getPlasmaTemperature") or math.huge) > RUHE_PLASMA then
        senken(fehler >= ER_NOT and 0 or 0.75, "ER hoch")
      elseif jetzt - seit >= RATE_PAUSE then
        -- Bei hoher Rate fehlt im 1000-mB-Tank immer schon der Verbrauch eines Ticks
        if fehlerSpitze < ER_RUHIG and tankTief >= 0.9 - rate / 2000 then
          local neu = gerade(math.min(grenze, math.max(rate + 2, rate * 1.1)))
          if neu > rate then setzen(neu, "steigt") else setzen(rate, rate >= RATE_MAX and "Maximum" or "haelt") end
        else
          setzen(rate, "haelt")
        end
      end
    end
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

local function energie(n)
  if n >= 1e9 then return komma("%.2f Mrd FE/t", n / 1e9) end
  if n >= 1e6 then return komma("%.2f Mio FE/t", n / 1e6) end
  if n >= 1e4 then return komma("%.1f Tsd FE/t", n / 1e3) end
  return komma("%.0f FE/t", n)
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

    zeile(8, "Erzeugt", d.erzeugt and energie(d.erzeugt), colors.lime)
    zeile(9, "Plasma", d.plasma and grad(d.plasma), colors.lightBlue)
    zeile(10, "Einspritzrate", d.rate and math.floor(d.rate) .. " " .. rateInfo, colors.white)

    zeile(12, "Deuterium", d.deuterium and komma("%.1f%%", d.deuterium * 100),
      d.deuterium and tiefSchlecht(d.deuterium, 0.3, 0.05))
    zeile(13, "Tritium", d.tritium and komma("%.1f%%", d.tritium * 100),
      d.tritium and tiefSchlecht(d.tritium, 0.3, 0.05))
    zeile(14, "Regler", (aktion:gsub("%.", ",")), colors.yellow)

    local w = warnung(d)
    pille(text, 2, 16, b - 2, w or "Alles in Ordnung", w and colors.red or colors.green)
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

if RATE_AUTO then
  parallel.waitForAny(regeln, anzeigen, rateRegeln)
else
  parallel.waitForAny(regeln, anzeigen)
end

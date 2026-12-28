-- FISSION-REAKTOR MIT NOTABSCHALTUNG (als startup.lua speichern)
-- Derselbe Code fuer beide Computer:
--   am Logic Adapter: ueberwacht den Reaktor, schaltet ihn bei Gefahr ab, funkt die Werte
--   am Monitor:       zeigt die Werte an
-- ===== HIER ANPASSEN =====
local NAME = "FISSION REAKTOR"  -- Ueberschrift auf dem Monitor
-- Notabschaltung (wirkt nur am Computer beim Reaktor)
local MAX_TEMP     = 1100  -- Kelvin, ab 1200 nimmt der Reaktor Schaden
local MIN_KUEHLUNG = 25    -- Prozent Kuehlmittel
local MAX_ABFALL   = 90    -- Prozent Abfall
-- =========================

local PROTOKOLL = "reaktornetz"
local TIMEOUT = 5

peripheral.find("modem", rednet.open)

local daten = nil   -- letzte Werte
local letzte = nil  -- wann sie kamen
local eigener = false   -- true, wenn dieser Computer selbst an einem Reaktor steht
local reaktoren = {}    -- Werte per Funk: Computer-ID -> { werte, name, letzte }

-- Welcher Reaktor gerade gezeigt wird. Bei mehreren wechselt es alle 5 Sekunden,
-- gibt es irgendwo ein Problem, sind nur noch die betroffenen zu sehen
local function auswaehlen()
  if eigener then return daten, letzte end
  local alle, probleme = {}, {}
  for id, e in pairs(reaktoren) do
    e.id = id
    alle[#alle + 1] = e
    local w = e.werte
    if w.notaus or w.fehler or w.gesperrt or os.clock() - e.letzte >= TIMEOUT
       or type(w.temp) == "number" and w.temp >= 1000 then
      probleme[#probleme + 1] = e
    end
  end
  local liste = #probleme > 0 and probleme or alle
  if #liste == 0 then return nil end
  table.sort(liste, function(a, b) return a.id < b.id end)
  local e = liste[math.floor(os.clock() / 5) % #liste + 1]
  return e.werte, e.letzte, #alle > 1 and e.name or nil
end

-- Grund der letzten Notabschaltung, bleibt bis zum Neustart von Hand stehen
local DATEI = "reaktor_notaus"
local notaus = nil
if fs.exists(DATEI) then
  local f = fs.open(DATEI, "r")
  notaus = f.readAll()
  f.close()
end

-- ---------- Reaktor auslesen ----------
local function reaktorFinden()
  for _, name in ipairs(peripheral.getNames()) do
    local p = peripheral.wrap(name)
    if p and p.getDamagePercent and p.getBurnRate then return p end
    if p and p.isFormed and tostring(peripheral.getType(name)):lower():find("fission") then
      return p
    end
  end
  return nil
end

local function auslesen(p)
  local ok, w = pcall(function()
    return {
      an = p.getStatus(), gesperrt = p.isForceDisabled(),
      temp = p.getTemperature(), schaden = p.getDamagePercent(),
      brennrate = p.getActualBurnRate(), eingestellt = p.getBurnRate(),
      maxRate = p.getMaxBurnRate(), heizrate = p.getHeatingRate(),
      brennstoff = p.getFuelFilledPercentage(), kuehlung = p.getCoolantFilledPercentage(),
      heiss = p.getHeatedCoolantFilledPercentage(), abfall = p.getWasteFilledPercentage(),
    }
  end)
  if ok then return w end
  return { fehler = tostring(w) }
end

-- ---------- Notabschaltung ----------
local function gefahr(p)
  if p.getTemperature() >= MAX_TEMP then return "ZU HEISS" end
  if p.getCoolantFilledPercentage() * 100 <= MIN_KUEHLUNG then return "WENIG KUEHLMITTEL" end
  if p.getWasteFilledPercentage() * 100 >= MAX_ABFALL then return "ABFALL VOLL" end
  return nil
end

local function notausSetzen(grund)
  if notaus == grund then return end
  notaus = grund
  if grund then
    local f = fs.open(DATEI, "w")
    f.write(grund)
    f.close()
  else
    fs.delete(DATEI)
  end
end

-- Schaltet nur ab, niemals an. Laeuft der Reaktor wieder sicher, wurde er
-- von Hand gestartet und die Meldung verschwindet.
local function pruefen()
  local p = reaktorFinden()
  if not p or not p.getStatus() then return end
  local grund = gefahr(p)
  if grund then
    p.scram()
    notausSetzen(grund)
  else
    notausSetzen(nil)
  end
end

-- ---------- Anzeige ----------
local function zahl(n)
  local text = n >= 1e6 and string.format("%.2f Mio", n / 1e6)
    or n >= 1e4 and string.format("%.1f Tsd", n / 1e3)
    or string.format("%.1f", n)
  return (text:gsub("%.", ","))
end

local function prozent(n) return (string.format("%.1f%%", n * 100):gsub("%.", ",")) end

-- Gruen, orange oder rot, je nachdem ob ein hoher Wert schlecht ist
local function hochSchlecht(n, warnung, gefahr)
  return n >= gefahr and colors.red or n >= warnung and colors.orange or colors.lime
end
local function tiefSchlecht(n, warnung, gefahr)
  return n <= gefahr and colors.red or n <= warnung and colors.orange or colors.lime
end

local function warnung(d)
  if d.schaden > 0 and d.temp >= 1200 then return "GEFAHR: REAKTOR SCHMILZT!" end
  if d.temp >= 1200 then return "GEFAHR: ZU HEISS!" end
  if d.kuehlung <= 0.2 then return "GEFAHR: KAUM KUEHLUNG!" end
  if d.abfall >= 0.9 then return "GEFAHR: ABFALL VOLL!" end
  if d.heiss >= 0.9 then return "GEFAHR: DAMPF STAUT SICH!" end
  if d.gesperrt then return "REAKTOR GESPERRT" end
  if d.schaden > 0 then return "Reaktor ist beschaedigt" end
  return nil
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

local function zeichnen()
  local ziel = peripheral.find("monitor")
  if ziel then
    -- Groesste Schrift suchen, bei der alles draufpasst
    for stufe = 10, 1, -1 do
      ziel.setTextScale(stufe / 2)
      local b, h = ziel.getSize()
      if b >= 32 and h >= 19 then break end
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
  local function leiste(y, inhalt, hinter)
    text(1, y, (" "):rep(b), colors.white, hinter)
    text(math.max(1, math.floor((b - #inhalt) / 2) + 1), y, inhalt, colors.white, hinter)
  end
  local function zeile(y, name, wert, farbe)
    text(2, y, name, colors.lightGray)
    text(17, y, wert, farbe)
  end

  win.setBackgroundColor(colors.black)
  win.clear()
  local d, seit, name = auswaehlen()
  leiste(1, name and name:sub(1, b) or NAME, colors.blue)
  if not d or os.clock() - seit >= TIMEOUT then
    text(2, 3, "Keine Verbindung", colors.red)
  elseif d.fehler then
    text(2, 3, "Reaktor nicht lesbar:", colors.red)
    text(2, 4, d.fehler:sub(1, b - 2), colors.orange)
  else
    zeile(3, "Status", d.an and "AN" or "AUS", d.an and colors.lime or colors.red)
    zeile(4, "Temperatur", zahl(d.temp) .. " K", hochSchlecht(d.temp, 1000, 1200))
    zeile(5, "Schaden", d.schaden .. "%", hochSchlecht(d.schaden, 1, 25))

    zeile(7, "Brennrate", zahl(d.brennrate) .. " mB/t", colors.lightBlue)
    zeile(8, "Eingestellt", zahl(d.eingestellt) .. " / " .. zahl(d.maxRate))
    zeile(9, "Heizrate", zahl(d.heizrate) .. " mB/t", colors.lightBlue)

    zeile(11, "Brennstoff", prozent(d.brennstoff), tiefSchlecht(d.brennstoff, 0.2, 0.05))
    zeile(12, "Kuehlmittel", prozent(d.kuehlung), tiefSchlecht(d.kuehlung, 0.5, 0.2))
    zeile(13, "Dampf", prozent(d.heiss), hochSchlecht(d.heiss, 0.6, 0.9))
    zeile(14, "Abfall", prozent(d.abfall), hochSchlecht(d.abfall, 0.6, 0.9))

    local w = warnung(d)
    if d.notaus then
      pille(text, 2, 16, b - 2, "NOTAUS: " .. d.notaus, colors.red)
      text(math.max(1, math.floor((b - 21) / 2) + 1), 19, "Neustart nur von Hand", colors.orange)
    else
      pille(text, 2, 16, b - 2, w or "Alles in Ordnung", w and colors.red or colors.green)
    end
  end
  win.setVisible(true)
end

-- Schutz durch das gemeinsame Passwort. "bomber" kommt vom Updater, ohne Passwort gilt alles als echt
local function signiert(n) return bomber and bomber.unterschreiben(n) or n end
local function echt(n) return not bomber or (bomber.pruefen(n)) end

-- ---------- Ablauf ----------
local function waechter()
  while true do
    pcall(pruefen)
    sleep(0.2)
  end
end

local function lesen()
  while true do
    local gefunden, p = pcall(reaktorFinden)
    if gefunden and p then
      local w = auslesen(p)
      w.notaus = notaus
      daten, letzte, eigener = w, os.clock(), true
      if rednet.isOpen() then
        rednet.broadcast(signiert({ typ = "reaktor", werte = daten, name = os.getComputerLabel() }), PROTOKOLL)
      end
    end
    pcall(zeichnen)  -- ein Anzeigefehler darf den Waechter nicht stoppen
    sleep(1)
  end
end

local function empfangen()
  while true do
    local id, n = rednet.receive(PROTOKOLL)
    if type(n) == "table" and n.typ == "reaktor" and type(n.werte) == "table" and echt(n) then
      reaktoren[id] = { werte = n.werte, letzte = os.clock(),
        name = type(n.name) == "string" and n.name or "Reaktor " .. id }
    end
  end
end

parallel.waitForAny(waechter, lesen, empfangen)

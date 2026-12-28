-- MUSIK-FERNBEDIENUNG fuer (Advanced) Pocket Computer mit Funkmodem
local FERN = "musikfern"
local PIN_DATEI = "fern_pin"

peripheral.find("modem", rednet.open)
if not rednet.isOpen() then error("Kein Funkmodem gefunden!", 0) end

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

local pin
local function pinFragen(meldung)
  designSetzen(term)
  term.setBackgroundColor(colors.black)
  term.setTextColor(colors.white)
  term.clear()
  term.setCursorPos(1, 1)
  print(meldung)
  print("Die PIN steht auf dem Musik-Computer.")
  write("PIN: ")
  pin = read():gsub("%s", "")
  local f = fs.open(PIN_DATEI, "w")
  f.write(pin)
  f.close()
end

if fs.exists(PIN_DATEI) then
  local f = fs.open(PIN_DATEI, "r")
  pin = f.readAll()
  f.close()
else
  pinFragen("Musik-Fernbedienung")
end

local status, spieler, letzte = nil, nil, -100
local rollen = 0     -- wie weit die Liste gescrollt ist
local knoepfe = {}
local falsch = false
local gesperrtBis = -100  -- nach zu vielen falschen PINs
local sicher = -100  -- wann REBOOT zum ersten Mal gedrueckt wurde

local function zeit(s) return string.format("%d:%02d", math.floor(s / 60), math.floor(s) % 60) end

-- Schutz durch das gemeinsame Passwort. "bomber" kommt vom Updater, ohne Passwort gilt alles als echt
local function signiert(n) return bomber and bomber.unterschreiben(n) or n end

local function senden(befehl, wert)
  if spieler then rednet.send(spieler, signiert({ befehl = befehl, wert = wert, pin = pin }), FERN) end
end

local function zeichnen()
  designSetzen(term)
  local b, h = term.getSize()
  local win = window.create(term.current(), 1, 1, b, h, false)
  local function text(x, y, inhalt, farbe, hinter)
    win.setCursorPos(x, y)
    win.setTextColor(farbe or colors.white)
    win.setBackgroundColor(hinter or colors.black)
    win.write(inhalt)
  end
  knoepfe = {}
  local function knopf(x, y, breite, name, farbe, befehl, wert)
    text(x, y, (" "):rep(breite), nil, farbe)
    text(x + math.floor((breite - #name) / 2), y, name, colors.white, farbe)
    knoepfe[#knoepfe + 1] = { x = x, y = y, b = breite, befehl = befehl, wert = wert }
  end

  win.setBackgroundColor(colors.black)
  win.clear()
  text(1, 1, (" "):rep(b), nil, colors.blue)
  local s = status
  if not s or os.clock() - letzte > 6 then
    text(2, 1, "MUSIK", colors.white, colors.blue)
    text(2, 3, "Suche Musik-Computer...", colors.orange)
    win.setVisible(true)
    return
  end
  text(2, 1, s.pausiert and "PAUSE" or s.spielt and "JETZT LAEUFT" or "GESTOPPT", colors.white, colors.blue)
  if os.clock() < gesperrtBis then text(2, 3, "Gesperrt, 1 Minute warten", colors.red)
  else text(2, 3, s.titel:sub(1, b - 2), colors.yellow) end

  local pos = math.min(s.dauer, s.pos + (s.spielt and not s.pausiert and os.clock() - letzte or 0))
  local voll = s.dauer > 0 and math.floor((b - 2) * pos / s.dauer + 0.5) or 0
  text(2, 4, ("\140"):rep(voll), colors.lightBlue)
  text(2 + voll, 4, ("\140"):rep(b - 2 - voll), colors.gray)
  text(2, 5, zeit(pos) .. " / " .. zeit(s.dauer), colors.lightGray)

  local laeuft = s.spielt and not s.pausiert
  knopf(1, 7, 4, "|<", colors.gray, "b")
  knopf(6, 7, 4, "<<", colors.gray, "rueck")
  knopf(11, 7, 6, laeuft and "Pause" or "Start", laeuft and colors.orange or colors.green, "start")
  knopf(18, 7, 4, ">>", colors.gray, "vor")
  knopf(23, 7, 4, ">|", colors.gray, "n")
  knopf(1, 9, 8, "Stopp", s.spielt and colors.red or colors.gray, "s")
  knopf(10, 9, 8, "Zufall", s.zufall and colors.green or colors.gray, "zufall")
  knopf(19, 9, 8, "W:" .. s.wdh:upper(), s.wdh ~= "aus" and colors.green or colors.gray, "wdh")
  knopf(1, 11, 8, "Leiser", colors.blue, "-")
  text(12, 11, math.floor(s.laut * 100 + 0.5) .. "%")
  knopf(19, 11, 8, "Lauter", colors.blue, "+")

  text(2, 13, "LIEDER", colors.yellow)
  local fragt = os.clock() - sicher < 3
  knopf(18, 13, 9, fragt and "Sicher?" or "Reboot", fragt and colors.red or colors.gray, "reboot")
  local platz = h - 13
  rollen = math.max(0, math.min(rollen, #s.lieder - platz))
  for i = 1, platz do
    local lied = s.lieder[i + rollen]
    if lied then
      local y = 13 + i
      local farbe = i + rollen == s.auswahl and colors.lime or lied.ok and colors.white or colors.gray
      text(2, y, lied.titel:sub(1, b - 2), farbe)
      if lied.ok then
        knoepfe[#knoepfe + 1] = { x = 1, y = y, b = b, befehl = "lied", wert = lied.schluessel }
      end
    end
  end
  win.setVisible(true)
end

local TASTEN = { p = "start", s = "s", n = "n", b = "b", z = "zufall", w = "wdh", ["+"] = "+", ["-"] = "-" }

while true do
  if falsch then
    falsch = false
    pinFragen("Falsche PIN!")
  end
  zeichnen()
  local timer = os.startTimer(0.5)
  local event, a, x, y = os.pullEvent()
  os.cancelTimer(timer)
  if event == "rednet_message" and y == FERN and type(x) == "table" then
    if x.typ == "status" and type(x.lieder) == "table" then
      status, spieler, letzte = x, a, os.clock()
    elseif x.typ == "antwort" and a == spieler and not x.ok then
      if x.gesperrt then gesperrtBis = os.clock() + 10 else falsch = true end
    end
  elseif event == "mouse_click" then
    for _, k in ipairs(knoepfe) do
      if y == k.y and x >= k.x and x < k.x + k.b then
        if k.befehl ~= "reboot" then senden(k.befehl, k.wert)
        elseif os.clock() - sicher < 3 then  -- erst der zweite Tipp startet neu
          senden("neustart")
          sicher = -100
        else sicher = os.clock() end
      end
    end
  elseif event == "mouse_scroll" then rollen = rollen + a
  elseif event == "char" and TASTEN[a:lower()] then senden(TASTEN[a:lower()])
  elseif event == "key" and a == keys.right then senden("vor")
  elseif event == "key" and a == keys.left then senden("rueck")
  end
end

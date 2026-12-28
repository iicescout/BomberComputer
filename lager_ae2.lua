-- LAGERUEBERSICHT FUER AE2 (braucht die ME Bridge aus Advanced Peripherals)
-- Items waehlst du am Monitor aus, sie stehen danach in der Datei "lager_liste"
-- ===== HIER ANPASSEN =====
local HOECHSTENS = 1000  -- so viele Stueck stellt ein einzelner Auftrag hoechstens her
-- =========================

local FUNK = "lagernetz"
local LISTE_DATEI, AN_DATEI = "lager_liste", "lager_nachschub"

peripheral.find("modem", rednet.open)

local function bridge()
  return peripheral.find("meBridge") or peripheral.find("me_bridge")
end

-- Schutz durch das gemeinsame Passwort. "bomber" kommt vom Updater, ohne Passwort gilt alles als echt
local function signiert(n) return bomber and bomber.unterschreiben(n) or n end

-- ---------- Namen ----------
-- Mods, deren Kuerzel man nicht gut lesen kann. Alle anderen werden aus dem Kuerzel gebildet
local MODS = {
  ae2 = "AE2", advanced_ae = "Advanced AE", expatternprovider = "ExtendedAE", megacells = "MEGA Cells",
  appmek = "Applied Mekanistics", computercraft = "CC: Tweaked", advancedperipherals = "Advanced Peripherals",
  draconicevolution = "Draconic Evolution", enderio = "Ender IO", kubejs = "Modpack (KubeJS)",
  mekanismgenerators = "Mekanism Generators", mekanismtools = "Mekanism Tools", fluxnetworks = "Flux Networks",
  industrialforegoing = "Industrial Foregoing", immersiveengineering = "Immersive Engineering",
  rftoolsbase = "RFTools Base", rftoolsutility = "RFTools Utility", rftoolspower = "RFTools Power",
  rftoolsbuilder = "RFTools Builder", xnet = "XNet", refinedstorage = "Refined Storage",
  sophisticatedstorage = "Sophisticated Storage", sophisticatedbackpacks = "Sophisticated Backpacks",
  mysticalagriculture = "Mystical Agriculture", ironfurnaces = "Iron Furnaces", pneumaticcraft = "PneumaticCraft",
}

local function schreibweise(wort)  -- speed_addon_2 -> Speed Addon 2
  return (wort:gsub("[_%.]", " "):gsub("(%a)(%w*)", function(a, rest) return a:upper() .. rest end))
end

local function modVon(name)
  local kuerzel = tostring(name):match("^([^:]+):") or "?"
  return MODS[kuerzel] or schreibweise(kuerzel)
end

-- Manche Items haben auf dem Server keinen Namen, dann steht dort z.B. item.kubejs.speed_addon_2
local function sauber(titel)
  titel = tostring(titel):gsub("[^ -~]", "?")
  local rest = titel:match("^item%.[%w_%-]+%.(.+)$") or titel:match("^block%.[%w_%-]+%.(.+)$")
  return rest and schreibweise(rest) or titel
end

-- ---------- Beobachtete Items ----------
-- { name = "minecraft:glass", titel = "Glass", min = 100, nachschub = true }
local items = {}
if fs.exists(LISTE_DATEI) then
  local f = fs.open(LISTE_DATEI, "r")
  items = textutils.unserialize(f.readAll()) or {}
  f.close()
  for _, e in ipairs(items) do e.titel = sauber(e.titel) end
end
local nachschub = fs.exists(AN_DATEI)  -- Hauptschalter, am Anfang aus

local function sichern()
  local liste = {}
  for i, e in ipairs(items) do
    liste[i] = { name = e.name, titel = e.titel, min = e.min, nachschub = e.nachschub }
  end
  local f = fs.open(LISTE_DATEI, "w")
  f.write(textutils.serialize(liste))
  f.close()
end

local function nachschubSchalten()
  nachschub = not nachschub
  if nachschub then
    local f = fs.open(AN_DATEI, "w")
    f.write("an")
    f.close()
  else
    fs.delete(AN_DATEI)
  end
end

-- ---------- ME-Netzwerk ----------
local problem = "Verbinde..."  -- nil, wenn alles laeuft
local belegt = nil             -- wie voll das Lager ist, 0 bis 1

-- Warum ein Auftrag nicht startet. AE2 sagt es der ME Bridge nicht, also hier nachsehen
local function grundSuchen(me)
  local ok, cpus = pcall(me.getCraftingCPUs)
  if not ok or type(cpus) ~= "table" then return "AE2 hat den Auftrag nicht gestartet." end
  local anzahl, erlaubt = 0, 0
  for _, cpu in pairs(cpus) do
    anzahl = anzahl + 1
    if not tostring(cpu.selectionMode):upper():find("PLAYER") then erlaubt = erlaubt + 1 end
  end
  if anzahl == 0 then return "Keine Crafting CPU im Netzwerk gefunden." end
  if erlaubt == 0 then return "Die CPU nimmt nur Auftraege von Spielern an." end
  return "Zutaten fehlen, CPU ist da."
end

local WARTEN = 15   -- so lange darf AE2 rechnen, bis ein Auftrag als gescheitert gilt
local PAUSE = 120   -- Sekunden bis zum naechsten Versuch, wenn gar nichts ging

-- Bestand eines Items pruefen und wenn noetig Nachschub bestellen
local function itemPruefen(me, e)
  local filter = { name = e.name }
  local ding = me.getItem(filter)
  e.menge = ding and ding.amount or 0
  if e.summe then e.menge = e.summe end  -- mehrere Varianten, siehe variantenZaehlen
  e.ohnePattern = nil
  if e.min == 0 or e.menge >= e.min then
    e.zustand, e.auftrag, e.stueck, e.pauseBis = "gut", nil, nil, nil
    return
  end
  local jetzt = os.clock()
  local a = e.auftrag  -- letzter eigener Auftrag: { zeit, anzahl, menge, gesehen }
  if a and e.menge > a.menge then
    -- Es ist etwas dazugekommen. Schnelle CPUs sind fertig, bevor man sie arbeiten sieht
    e.auftrag, a = nil, nil
    e.stueck = math.min(HOECHSTENS, (e.stueck or HOECHSTENS) * 2)
  end
  if me.isItemCrafting(filter) then
    e.zustand = "baut"
    if a then a.gesehen = true end
    return
  end
  e.zustand = e.menge < e.min / 4 and "knapp" or "wenig"
  if not nachschub or not e.nachschub then return end
  if a and not a.gesehen then
    if jetzt - a.zeit < WARTEN then
      e.zustand = "baut"  -- AE2 rechnet noch
      return
    end
    -- Gescheitert, meistens reichen die Zutaten nicht: mit weniger versuchen
    e.stueck = math.floor(a.anzahl / 4)
    if e.stueck < 1 then
      e.stueck, e.pauseBis, e.grund = nil, jetzt + PAUSE, grundSuchen(me)
    end
  end
  e.auftrag = nil
  if e.pauseBis and jetzt < e.pauseBis then
    e.zustand = "geht nicht"
  elseif not me.isItemCraftable(filter) then
    e.ohnePattern = true  -- bleibt "wenig" oder "KNAPP", der Grund steht auf der Einzelseite
  else
    local anzahl = math.min(e.stueck or HOECHSTENS, HOECHSTENS, e.min - e.menge)
    local ok, fehler = me.craftItem({ name = e.name, count = anzahl })
    if ok then
      e.auftrag = { zeit = jetzt, anzahl = anzahl, menge = e.menge, gesehen = false }
      e.zustand = "baut"
    else
      e.pauseBis, e.grund = jetzt + PAUSE, "AE2 meldet: " .. tostring(fehler)
      e.zustand = "geht nicht"
    end
  end
end

local function knappe()
  local liste = {}
  for _, e in ipairs(items) do
    if e.zustand and e.zustand ~= "gut" and e.zustand ~= "baut" then liste[#liste + 1] = e.titel end
  end
  return liste
end

-- Verzauberte Werkzeuge oder Traenke liegen in vielen Varianten im Lager, getItem liefert nur
-- eine davon. Dafuer das ganze Lager lesen und zusammenzaehlen, weil das laenger dauert aber selten
local function variantenZaehlen(me)
  local ok, alle = pcall(me.listItems)
  if not ok or type(alle) ~= "table" then return end
  local anzahl, summe = {}, {}
  for _, ding in pairs(alle) do
    anzahl[ding.name] = (anzahl[ding.name] or 0) + 1
    summe[ding.name] = (summe[ding.name] or 0) + (ding.amount or 0)
  end
  for _, e in ipairs(items) do
    e.summe = (anzahl[e.name] or 0) > 1 and summe[e.name] or nil
  end
end

local function messen()
  local lagerZeit, funkZeit, variantenZeit = -100, -100, -100
  while true do
    local me = bridge()
    local ok, verbunden = false, nil
    if me then ok, verbunden = pcall(me.isConnected) end
    if not me then problem = "Keine ME Bridge gefunden"
    elseif not ok or not verbunden then problem = "ME-Netzwerk nicht verbunden"
    else
      problem = nil
      local mehrere, neu = false, false
      for _, e in ipairs(items) do
        mehrere = mehrere or e.summe ~= nil
        neu = neu or e.zustand == nil or e.menge == nil
      end
      if #items > 0 and (neu or os.clock() - variantenZeit >= (mehrere and 5 or 30)) then
        variantenZaehlen(me)
        variantenZeit = os.clock()
      end
      -- Alle Items gleichzeitig fragen, nacheinander wuerde jedes einen eigenen Tick brauchen
      local aufgaben = {}
      for i, e in ipairs(items) do
        aufgaben[i] = function()
          if not pcall(itemPruefen, me, e) then e.zustand = "Fehler" end
        end
      end
      for i = 1, #aufgaben, 50 do
        parallel.waitForAll(table.unpack(aufgaben, i, math.min(i + 49, #aufgaben)))
      end
      if os.clock() - lagerZeit >= 5 then
        local gut, benutzt, gesamt = pcall(function() return me.getUsedItemStorage(), me.getTotalItemStorage() end)
        belegt = gut and benutzt and gesamt and gesamt > 0 and benutzt / gesamt or nil
        lagerZeit = os.clock()
      end
    end
    os.queueEvent("lager_neu")
    if rednet.isOpen() and os.clock() - funkZeit >= 4 then
      rednet.broadcast(signiert({ typ = "lager", problem = problem, knapp = knappe(), anzahl = #items,
        belegt = belegt }), FUNK)
      funkZeit = os.clock()
    end
    -- Solange etwas fehlt oder gebaut wird, zweimal pro Sekunde nachsehen
    local spannend = false
    for _, e in ipairs(items) do spannend = spannend or e.zustand ~= "gut" end
    sleep(problem and 3 or spannend and 0.5 or 1)
  end
end

-- ---------- Auswahl neuer Items ----------
local vorrat = nil      -- alles im Netzwerk, wird aufgefrischt, solange die Auswahl offen ist
local sortieren = true  -- nur beim Oeffnen, sonst wuerden die Zeilen unter dem Finger verrutschen
local suche = ""

local function vorratLesen(abfragen)
  local me = bridge()
  if not me then return end
  local mengen, neue, bekannt = {}, {}, {}
  for _, e in ipairs(vorrat or {}) do bekannt[e.name] = true end
  for _, abfrage in ipairs(abfragen) do
    local ok, alle = pcall(me[abfrage])
    if not ok or type(alle) ~= "table" then return end
    local summe = {}
    for _, ding in pairs(alle) do
      summe[ding.name] = (summe[ding.name] or 0) + (ding.amount or 0)
      mengen[ding.name] = math.max(mengen[ding.name] or 0, summe[ding.name])
      if not bekannt[ding.name] then
        bekannt[ding.name] = true
        local titel = sauber(ding.displayName)
        neue[#neue + 1] = { name = ding.name, titel = titel,
          suchtext = (titel .. "\n" .. ding.name .. "\n" .. modVon(ding.name)):lower() }
      end
    end
  end
  local liste = vorrat or {}
  for _, e in ipairs(neue) do liste[#liste + 1] = e end
  for _, e in ipairs(liste) do e.menge = mengen[e.name] or 0 end
  if sortieren then
    table.sort(liste, function(a, b)
      if a.menge ~= b.menge then return a.menge > b.menge end
      if a.titel ~= b.titel then return a.titel < b.titel end
      return a.name < b.name
    end)
    sortieren = false
  end
  vorrat = liste
end

local function treffer()
  local schon, liste = {}, {}
  for _, e in ipairs(items) do schon[e.name] = true end
  local wort = suche:lower()
  for _, e in ipairs(vorrat or {}) do
    if not schon[e.name] and e.suchtext:find(wort, 1, true) then liste[#liste + 1] = e end
  end
  return liste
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

-- ---------- Anzeige ----------
local ansicht = "liste"  -- oder "item" oder "neu"
local gewaehlt = nil     -- Item auf der Einzelseite
local seite = 1
local knoepfe = {}
local sicherBis = -1     -- zum Entfernen zweimal tippen

local function zahl(n)
  if n >= 1e6 then return (string.format("%.1f Mio", n / 1e6):gsub("%.", ",")) end
  local text = string.format("%d", math.floor(n))
  while true do
    local neu, ersetzt = text:gsub("^(%d+)(%d%d%d)", "%1.%2", 1)
    text = neu
    if ersetzt == 0 then return text end
  end
end

local ZUSTAND = {
  gut = { "gut", colors.lime }, wenig = { "wenig", colors.yellow }, knapp = { "KNAPP", colors.red },
  baut = { "wird gebaut", colors.lightBlue }, ["geht nicht"] = { "geht nicht", colors.orange },
  Fehler = { "Fehler", colors.orange },
}

-- Probleme nach oben, sonst bleibt die Reihenfolge wie eingetragen
local RANG = { knapp = 1, ["geht nicht"] = 2, Fehler = 2, wenig = 3, baut = 4 }
local function sortiert()
  local liste = {}
  for i, e in ipairs(items) do liste[i] = { e = e, rang = RANG[e.zustand] or 5, nr = i } end
  table.sort(liste, function(a, b)
    if a.rang ~= b.rang then return a.rang < b.rang end
    return a.nr < b.nr
  end)
  for i, x in ipairs(liste) do liste[i] = x.e end
  return liste
end

local function zeichnen()
  local ziel = peripheral.find("monitor")
  if ziel then ziel.setTextScale(1) else ziel = term.current() end
  designSetzen(ziel)
  local b, h = ziel.getSize()
  local win = window.create(ziel, 1, 1, b, h, false)
  knoepfe = {}

  local function text(x, y, inhalt, farbe, hinter)
    win.setCursorPos(x, y)
    win.setTextColor(farbe or colors.white)
    win.setBackgroundColor(hinter or colors.black)
    win.write(inhalt)
  end
  local function flaeche(x, y, breite, hoehe, aktion)
    knoepfe[#knoepfe + 1] = { x = x, y = y, b = breite, h = hoehe, aktion = aktion }
  end
  local function knopf(x, y, breite, inhalt, farbe, aktion)
    text(x, y, (" "):rep(breite), nil, farbe)
    text(x + math.floor((breite - #inhalt) / 2), y, inhalt, colors.white, farbe)
    flaeche(x, y, breite, 1, aktion)
  end
  local function schlank(x, y, breite, inhalt, farbe, aktion)
    pille(text, x, y, breite, inhalt, farbe)
    flaeche(x, y, breite, 3, aktion)
  end
  local function titel(name)
    text(1, 1, (" "):rep(b), nil, colors.blue)
    text(math.floor((b - #name) / 2) + 1, 1, name, colors.white, colors.blue)
  end
  -- Schreibt Name und Mod. Auf breiten Monitoren stehen die Mods untereinander, sonst direkt dahinter
  local modSpalte = b >= 60 and math.floor(b * 0.42) or nil
  local function itemName(e, y, ende)
    local mod = modVon(e.name)
    if modSpalte then
      text(2, y, e.titel:sub(1, modSpalte - 3))
      text(modSpalte, y, mod:sub(1, math.max(0, ende - modSpalte + 1)), colors.lightGray)
    else
      local platz = ende - 1
      local name = e.titel:sub(1, math.max(platz - #mod - 1, math.floor(platz * 0.6)))
      text(2, y, name)
      text(3 + #name, y, mod:sub(1, math.max(0, platz - #name - 1)), colors.lightGray)
    end
  end
  local function blaettern(anzahl, proSeite)
    local seiten = math.max(1, math.ceil(anzahl / proSeite))
    seite = math.min(seite, seiten)
    if seiten > 1 then
      knopf(b - 13, h, 5, "<", colors.gray, function() seite = (seite - 2) % seiten + 1 end)
      text(b - 7, h, seite .. "/" .. seiten, colors.lightGray)
      knopf(b - 3, h, 4, ">", colors.gray, function() seite = seite % seiten + 1 end)
    end
  end

  win.setBackgroundColor(colors.black)
  win.clear()

  if ansicht == "liste" then
    titel("LAGER")
    knopf(1, 1, 10, "+ Item", colors.gray, function()
      ansicht, seite, suche, sortieren = "neu", 1, "", true
      os.queueEvent("lager_vorrat")
    end)
    if belegt then
      local info = math.floor(belegt * 100 + 0.5) .. "% voll"
      text(b - #info, 1, info, belegt > 0.9 and colors.orange or colors.white, colors.blue)
    end
    local spalte = b - 12  -- hier faengt der Zustand an
    text(2, 3, "Item", colors.yellow)
    if modSpalte then text(modSpalte, 3, "Mod", colors.yellow) end
    text(spalte - 8, 3, "Menge", colors.yellow)
    text(spalte + 1, 3, "Zustand", colors.yellow)
    text(2, 4, ("\140"):rep(b - 2), colors.gray)
    if problem then text(2, 6, problem, colors.red)
    elseif #items == 0 then text(2, 6, "Noch keine Items. Tippe oben auf + Item", colors.lightGray) end
    local platz = h - 7
    local geordnet = sortiert()
    blaettern(#items, platz)
    for zeile = 1, platz do
      local e = geordnet[(seite - 1) * platz + zeile]
      if e and not problem then
        local y = 4 + zeile
        local z = ZUSTAND[e.zustand] or { "...", colors.gray }
        local menge = e.menge and zahl(e.menge) or "..."
        if e.min == 0 and e.zustand == "gut" then z = { "-", colors.gray } end
        itemName(e, y, spalte - #menge - 5)
        text(spalte - 3 - #menge, y, menge)
        text(spalte + 1, y, z[1], z[2])
        flaeche(1, y, b, 1, function() ansicht, gewaehlt = "item", e end)
      end
    end
    text(2, h, "Nachschub", colors.lightGray)
    knopf(13, h, 7, nachschub and "An" or "Aus", nachschub and colors.green or colors.gray, nachschubSchalten)

  elseif ansicht == "item" then
    local e = gewaehlt
    titel("ITEM")
    knopf(1, 1, 10, "< Zurueck", colors.gray, function() ansicht = "liste" end)
    text(2, 2, (modVon(e.name) .. "  " .. e.name):sub(1, b - 2), colors.lightGray)
    text(2, 3, e.titel:sub(1, b - 2), colors.yellow)
    text(2, 4, "Im Lager: " .. (e.menge and zahl(e.menge) or "...") .. " Stueck", colors.lightGray)
    text(2, 6, "Mindestens " .. (e.min == 0 and "(keine Warnung)" or zahl(e.min)))
    local breite = math.floor((b - 2) / 6) - 1
    for i, stufe in ipairs({ -1000, -100, -10, 10, 100, 1000 }) do
      schlank(2 + (i - 1) * (breite + 1), 7, breite, (stufe > 0 and "+" or "") .. stufe,
        stufe > 0 and colors.blue or colors.gray, function()
          e.min = math.max(0, math.min(1000000, e.min + stufe))
          e.auftrag, e.stueck, e.pauseBis = nil, nil, nil
          sichern()
        end)
    end
    local halb = math.floor((b - 5) / 2)
    text(2, 11, "Nachschub")
    schlank(2, 12, halb, e.nachschub and "An" or "Aus", e.nachschub and colors.green or colors.gray, function()
      e.nachschub = not e.nachschub
      sichern()
    end)
    local fragt = os.clock() < sicherBis
    text(b - halb, 11, "Aus der Liste")
    schlank(b - halb, 12, halb, fragt and "Sicher? Nochmal" or "Entfernen", colors.red, function()
      if not fragt then
        sicherBis = os.clock() + 4
        return
      end
      for i, x in ipairs(items) do
        if x == e then table.remove(items, i) break end
      end
      sicherBis = -1
      sichern()
      ansicht = "liste"
    end)
    if e.nachschub and not nachschub then
      text(2, 16, "Der Nachschub ist insgesamt ausgeschaltet.", colors.orange)
    elseif e.zustand == "geht nicht" then
      text(2, 16, tostring(e.grund):sub(1, b - 2), colors.orange)
      if h > 17 then text(2, 17, "Naechster Versuch nach 2 Minuten.", colors.lightGray) end
    elseif e.ohnePattern then
      text(2, 16, "AE2 hat kein Pattern fuer dieses Item.", colors.orange)
    end

  else
    titel("ITEM AUSWAEHLEN")
    knopf(1, 1, 10, "< Zurueck", colors.gray, function() ansicht, seite = "liste", 1 end)
    text(2, 3, "Suche: " .. suche .. "_", colors.yellow)
    text(2, 4, ("(am Computer eintippen, Name oder Mod)"):sub(1, b - 2), colors.lightGray)
    if not vorrat then
      text(2, 6, problem or "Lager wird gelesen...", colors.orange)
    else
      local liste, platz = treffer(), h - 7
      if #liste == 0 then text(2, 6, "Nichts gefunden", colors.lightGray) end
      blaettern(#liste, platz)
      for zeile = 1, platz do
        local e = liste[(seite - 1) * platz + zeile]
        if e then
          local menge = zahl(e.menge)
          itemName(e, 5 + zeile, b - #menge - 3)
          text(b - #menge, 5 + zeile, menge, colors.lightGray)
          flaeche(1, 5 + zeile, b, 1, function()
            gewaehlt = { name = e.name, titel = e.titel, min = 0, nachschub = true, menge = e.menge }
            items[#items + 1] = gewaehlt
            sichern()
            ansicht, seite = "item", 1
          end)
        end
      end
    end
  end
  win.setVisible(true)

  if peripheral.find("monitor") then
    kopf("LAGER")
    print(problem or #items .. " Items, " .. #knappe() .. " davon knapp")
    print("Nachschub: " .. (nachschub and "An" or "Aus"))
    if ansicht == "neu" then
      print("")
      write("Suche: " .. suche)
    end
  end
end

-- ---------- Ablauf ----------
local function klick(x, y)
  for i = #knoepfe, 1, -1 do
    local k = knoepfe[i]
    if x >= k.x and x < k.x + k.b and y >= k.y and y < k.y + k.h then return k.aktion() end
  end
end

local function bedienen()
  zeichnen()
  while true do
    local event, a, x, y = os.pullEvent()
    local mon = peripheral.find("monitor")
    if event == "monitor_touch" and mon and peripheral.getName(mon) == a then klick(x, y)
    elseif event == "mouse_click" and not mon then klick(x, y)
    elseif event == "char" and ansicht == "neu" then suche, seite = (suche .. a):sub(1, 20), 1
    elseif event == "key" and a == keys.backspace and ansicht == "neu" then suche, seite = suche:sub(1, -2), 1
    elseif event ~= "lager_neu" then event = nil end
    if event then zeichnen() end
  end
end

-- Eigene Schleife, weil das Lesen des ganzen Lagers einen Moment dauert
local function auswahlLaden()
  local runde = 0
  while true do
    if ansicht == "neu" then
      -- Was herstellbar ist, aendert sich selten, deshalb nur jedes fuenfte Mal
      vorratLesen(runde % 5 == 0 and { "listItems", "listCraftableItems" } or { "listItems" })
      runde = runde + 1
      os.queueEvent("lager_neu")
      sleep(1)
    else
      runde = 0
      os.pullEvent("lager_vorrat")
    end
  end
end

parallel.waitForAny(messen, bedienen, auswahlLaden)

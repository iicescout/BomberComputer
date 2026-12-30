-- SCHUTZ FUER FUNKBEFEHLE, wird vom Updater geladen, wenn eine Netzwerk-Adresse eingetragen ist
-- Nachrichten bekommen ein Siegel (SHA-256), das ohne die Adresse niemand nachmachen kann
local passwort = ...

local K = {}
do  -- Konstanten fuer SHA-256 aus den ersten 64 Primzahlen
  local zahl = 2
  while #K < 64 do
    local prim = true
    for t = 2, math.floor(math.sqrt(zahl)) do
      if zahl % t == 0 then prim = false break end
    end
    if prim then K[#K + 1] = zahl end
    zahl = zahl + 1
  end
end
local START = {}
-- Die ersten 32 Bit der Nachkommastellen einer Wurzel, genau per Intervallsuche
local function nachkomma(zahl, hoch)
  local ganz = math.floor(zahl ^ (1 / hoch) + 1e-9)
  local rest = 0
  for bit = 31, 0, -1 do
    local versuch = rest + 2 ^ bit
    -- (ganz + versuch / 2^32) ^ hoch <= zahl, in zwei Haelften gerechnet, damit nichts gerundet wird
    local a, b = math.floor(versuch / 65536), versuch % 65536
    local links
    if hoch == 2 then
      -- 2*ganz*f + f^2 <= zahl - ganz^2
      local f1, f2 = a / 65536, b / 4294967296
      links = (2 * ganz * f1 - (zahl - ganz * ganz)) + f1 * f1 + 2 * ganz * f2 + 2 * f1 * f2 + f2 * f2
    else
      local f1, f2 = a / 65536, b / 4294967296
      local g2, g3 = 3 * ganz * ganz, 3 * ganz
      links = (g2 * f1 - (zahl - ganz ^ 3)) + g3 * f1 * f1 + f1 * f1 * f1
        + g2 * f2 + g3 * (2 * f1 * f2 + f2 * f2) + 3 * f1 * f1 * f2 + 3 * f1 * f2 * f2 + f2 * f2 * f2
    end
    if links <= 0 then rest = versuch end
  end
  return rest
end
for i = 1, 8 do START[i] = nachkomma(K[i], 2) end
for i = 1, 64 do K[i] = nachkomma(K[i], 3) end

local function sha256(text)
  local band, bxor, bnot, ror, shr = bit32.band, bit32.bxor, bit32.bnot, bit32.rrotate, bit32.rshift
  local laenge = #text * 8
  text = text .. "\128" .. ("\0"):rep((55 - #text) % 64)
  for i = 7, 0, -1 do text = text .. string.char(math.floor(laenge / 256 ^ i) % 256) end
  local h = {}
  for i = 1, 8 do h[i] = START[i] end
  for block = 1, #text, 64 do
    local w = {}
    for i = 0, 15 do
      local a, b, c, d = text:byte(block + i * 4, block + i * 4 + 3)
      w[i + 1] = a * 16777216 + b * 65536 + c * 256 + d
    end
    for i = 17, 64 do
      local x, y = w[i - 15], w[i - 2]
      w[i] = (w[i - 16] + bxor(ror(x, 7), ror(x, 18), shr(x, 3)) + w[i - 7]
        + bxor(ror(y, 17), ror(y, 19), shr(y, 10))) % 4294967296
    end
    local a, b, c, d, e, f, g, x = h[1], h[2], h[3], h[4], h[5], h[6], h[7], h[8]
    for i = 1, 64 do
      local t1 = x + bxor(ror(e, 6), ror(e, 11), ror(e, 25)) + bxor(band(e, f), band(bnot(e), g)) + K[i] + w[i]
      local t2 = bxor(ror(a, 2), ror(a, 13), ror(a, 22)) + bxor(band(a, b), band(a, c), band(b, c))
      x, g, f, e, d, c, b, a = g, f, e, (d + t1) % 4294967296, c, b, a, (t1 + t2) % 4294967296
    end
    local neu = { a, b, c, d, e, f, g, x }
    for i = 1, 8 do h[i] = (h[i] + neu[i]) % 4294967296 end
  end
  local teile = {}
  for i = 1, 8 do teile[i] = string.format("%08x", h[i]) end
  return table.concat(teile)
end

-- Schreibt eine Nachricht immer gleich auf, egal in welcher Reihenfolge die Felder liegen
local function aufschreiben(wert)
  if type(wert) == "number" then return string.format("%.10g", wert) end
  if type(wert) ~= "table" then return type(wert):sub(1, 1) .. #tostring(wert) .. ":" .. tostring(wert) end
  local teile = {}
  for name, inhalt in pairs(wert) do
    if name ~= "sig" then teile[#teile + 1] = aufschreiben(name) .. "=" .. aufschreiben(inhalt) end
  end
  table.sort(teile)
  return "{" .. table.concat(teile, ",") .. "}"
end

local function siegel(n) return sha256(passwort .. sha256(passwort .. aufschreiben(n))) end

local GUELTIG = 15000  -- Millisekunden, danach ist eine Nachricht verfallen
local benutzt = {}     -- schon gesehene Siegel, gegen das Wiederholen alter Nachrichten

return {
  passwort = true,
  -- Kurze Kennung zum Vergleichen: gleiches Passwort, gleiche Kennung
  kennung = sha256("kennung" .. passwort):sub(1, 3):upper(),
  unterschreiben = function(n)
    n.zeit = os.epoch("utc")
    n.sig = siegel(n)
    return n
  end,
  -- true = echt. Sonst false und der Grund: "falsch", "alt" oder "doppelt"
  pruefen = function(n)
    if type(n) ~= "table" or type(n.sig) ~= "string" or type(n.zeit) ~= "number" then return false, "falsch" end
    local jetzt = os.epoch("utc")
    if math.abs(jetzt - n.zeit) > GUELTIG then return false, "alt" end
    if benutzt[n.sig] then return false, "doppelt" end
    if siegel(n) ~= n.sig then return false, "falsch" end
    for sig, zeit in pairs(benutzt) do
      if jetzt - zeit > GUELTIG * 2 then benutzt[sig] = nil end
    end
    benutzt[n.sig] = n.zeit
    return true
  end,
}

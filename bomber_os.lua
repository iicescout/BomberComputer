-- BomberOS heisst jetzt IceOS (ice_os.lua). Diese Datei bringt nur alte Computer auf den neuen Namen
local f = fs.open("updater_wahl", "w")
f.write("ice_os")
f.close()
os.reboot()

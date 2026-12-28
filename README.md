# ComputerCraft-Scripts

Scripts für CC:Tweaked (Minecraft 1.20.1, Project Infinity).

## Einen Computer einrichten

```
wget https://raw.githubusercontent.com/iicescout/computercraft/main/updater.lua startup.lua
reboot
```

Beim ersten Start wählst du aus, welches Script der Computer ausführen soll.
Danach holt er sich bei jedem Neustart die neueste Version.
Zum Wechseln: `delete updater_wahl` und `reboot`.

| Script | Aufgabe |
|---|---|
| `tanzboden` | Tanzboden, der auf die Musik reagiert |
| `musik_haupt` | Musik-Player mit Visualizern und Boxen-Auswahl |
| `musik_speicher` | Zusatzcomputer, der Musikdateien für den Player bereithält |
| `fissionreactor_mekansim` | Anzeige und Notabschaltung für den Mekanism Fission Reactor |
| `schild_monitor` | Raumschild über einer Tür |
| `schilder_zentrale` | Raumschilder per Funk ändern |
| `info_zentrale` | Übersicht über Farmen, Reaktor und Energiespeicher |
| `energy_verbinder_info` | Misst den Energiespeicher und funkt die Werte |
| `farm_haupt` | Hauptcomputer: Farmen per Monitor schalten, gesperrt ohne Player Detector |
| `player_detector` | Meldet, ob ein Spieler online ist |

Eigene Einstellungen bleiben auf dem Computer und werden von Updates nicht überschrieben:
`farmen_config` (Farmen und Relays) und `detector_spieler` (Spielernamen).

Musikdateien sind hier nicht enthalten.

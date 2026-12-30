# BomberComputer

Scripts für CC:Tweaked (Minecraft 1.20.1, Project Infinity).

## Einen Computer einrichten

```
wget https://raw.githubusercontent.com/iicescout/BomberComputer/main/updater.lua startup.lua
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
| `musik_fernbedienung` | Player vom Pocket Computer aus steuern (Funkmodem nötig) |
| `fissionreactor_mekansim` | Anzeige und Notabschaltung für den Mekanism Fission Reactor |
| `fusionreactor_mekanism` | Regelt Reaktivität und Einspritzrate beim Fusionsreaktor (Better Fusion Reactor) von selbst |
| `schild_monitor` | Raumschild über einer Tür |
| `schilder_zentrale` | Raumschilder per Funk ändern |
| `info_zentrale` | Übersicht über Farmen, Reaktor und Energiespeicher |
| `energy_verbinder_info` | Misst den Energiespeicher und funkt die Werte |
| `farm_haupt` | Hauptcomputer: Farmen per Monitor schalten, gesperrt ohne Player Detector |
| `lager_ae2` | Lagerübersicht für AE2 mit Warnung und Nachschub (ME Bridge nötig) |
| `player_detector` | Meldet, ob ein Spieler online ist |

Eigene Einstellungen bleiben auf dem Computer und werden von Updates nicht überschrieben:
`farmen_config` (Farmen und Relays) und `detector_spieler` (Spielernamen).

## BomberOS (freiwillig)

Beim Start des Updaters `O` drücken, noch einmal `O` schaltet es wieder aus. Der Computer bekommt einen
Desktop mit Taskleiste und kann mehrere Scripts gleichzeitig ausführen, zum Beispiel `farm_haupt` und
`player_detector`. Unter „Programme“ lassen sich Scripts installieren und Monitore zuteilen.
`F1` zeigt den Desktop, `F2` das nächste Programm. Die beiden Reaktor-Scripts laufen immer ohne BomberOS.

## Ausfallsicherheit

Stürzt ein Script ab, startet der Updater es nach 3 Sekunden neu. Stürzt eine neue Version gleich nach
dem Update ab, kehrt er zur vorherigen zurück.

## Passwort für Funkbefehle (freiwillig)

Beim Start des Updaters `P` drücken und auf allen Computern dasselbe Passwort eingeben.
Danach nehmen sie Befehle wie Neustart oder Schildänderung nur noch voneinander an.

## Übersicht in der Infozentrale

Jeder Computer mit Updater und Modem meldet sich von selbst bei der `info_zentrale`.
Unter „Seiten“ zeigt sie jedes Script aus `liste.txt`: grün = an, rot mit grünem Rand = aus, rot = fehlt.
Ein Computer mit Kabel- und Funkmodem reicht die Meldungen zwischen beiden Netzen weiter.
Veraltete Computer lassen sich dort neu starten, der Reaktor-Computer nur von Hand.

## Musik nur, wenn jemand da ist

Einen Player Detector (Advanced Peripherals) per Wired Modem an den Musik-Computer anschließen
und in den Settings den Umkreis einstellen (8, 16, 32 oder 64 Blöcke).

## Eigene Lieder hinzufügen

1. Musikdatei am PC auf `konverter/Lied umwandeln.bat` ziehen (benötigt [uv](https://docs.astral.sh/uv)).
2. Die Teile aus `konverter/fertig` mit `import` auf den Musik-Computer oder die Speicher-Computer laden,
   höchstens 2 volle Teile (je 464 KB) pro Speicher-Computer.
3. Der Player findet das Lied von selbst.

Musikdateien sind hier nicht enthalten.

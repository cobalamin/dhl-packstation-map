# DHL Packstationen Deutschland – Interaktive Nummern-Karte

Interaktive Karte aller über OpenStreetMap erfassten DHL Packstationen, Poststationen und DeinFach-Automaten in Deutschland (10.605 nummerierte Standorte, Stand Dezember 2026).

## Features
- **Nummernsuche & Zoom:** Packstationsnummer (z. B. `129`, `101`, `701`) suchen, alle Treffer pulsierend hervorheben und direkt hinzoomen.
- **Verbindungs-Modi:** Nummern-Reihenfolge (`100 → 999`) im Filter, nach PLZ → Nummer, gleiche Nummer bundesweit verbinden oder deutschlandweiter „Chaos-Test“.
- **Filter & Schnell-Zoom:** Berlin, Hamburg, München, Köln, Frankfurt, Stuttgart, beliebiger PLZ-Präfix, Nummern-Bereich und klickbares Block-Histogramm.
- **Live-Statistik:** Stationen, eindeutige Nummern, Median-Abstand `N → N+1` und Ø-Sprung.
- **Kartenstile ohne API-Key:** Dunkel (Esri), OpenStreetMap (DE) und Straße (Esri).

## Datenquelle & Hinweis
Datenabruf via OpenStreetMap Overpass API (`ODbL`). Die 3-stelligen Nummern (`100–999`) sind bundesweit **nicht eindeutig** (z. B. `#701`: 332×, `#101`: 305×).

## Dateien
- `index.html` – Eigenständige interaktive Leaflet-Karte (eingebettete Daten)
- `packstations_berlin_sequenz.kml` – Beispiel-Export für Google My Maps (Berlin)
- `packstations_de.csv` / `packstations_de.geojson` – Vollständige Exporte
- `analyze.ps1` / `build_map.ps1` – Auswertungs- und Build-Skripte (PowerShell)

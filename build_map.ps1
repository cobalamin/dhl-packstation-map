$ErrorActionPreference = 'Stop'
$baseDir = "C:\Users\simon\.gemini\antigravity\scratch\dhl-packstation-map"
$inv = [System.Globalization.CultureInfo]::InvariantCulture

# Load clean CSV and build compact embedded array including brand code:
# [ref, lat, lon, plz, city, addr, brandCode]
# brandCode: 0 = DHL Packstation / DHL, 1 = Poststation, 2 = DeinFach
$rows = Import-Csv -LiteralPath (Join-Path $baseDir "packstations_de.csv") -Encoding UTF8
$compact = New-Object System.Collections.Generic.List[string]
$blockCounts = New-Object 'int[]' 10

foreach ($r in $rows) {
    if ([string]::IsNullOrWhiteSpace($r.ref)) { continue }
    $refNum = [int]$r.ref
    if ($refNum -lt 0 -or $refNum -gt 999) { continue }
    $lat = [Math]::Round([double]::Parse($r.lat, $inv), 5)
    $lon = [Math]::Round([double]::Parse($r.lon, $inv), 5)
    $b = $r.brand
    $bc = 0
    if ($b -match '(?i)poststation') { $bc = 1 }
    elseif ($b -match '(?i)deinfach') { $bc = 2 }

    $plzEsc = ($r.plz -replace '\\','\\\\' -replace '"','\"')
    $cityEsc = ($r.city -replace '\\','\\\\' -replace '"','\"')
    $addrEsc = ($r.addr -replace '\\','\\\\' -replace '"','\"')
    $compact.Add("[$refNum,$($lat.ToString($inv)),$($lon.ToString($inv)),`"$plzEsc`",`"$cityEsc`",`"$addrEsc`",$bc]")

    $bi = [int][Math]::Floor($refNum / 100)
    if ($bi -ge 0 -and $bi -le 9) { $blockCounts[$bi]++ }
}

$dataJs = "[" + ($compact -join ",") + "]"
$blocksJs = "[" + ($blockCounts -join ",") + "]"
Write-Host "Embedded numbered stations: $($compact.Count)"

$html = @'
<!DOCTYPE html>
<html lang="de">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1.0" />
<title>DHL Packstationen Deutschland – Nummern-Karte & Sequenz</title>
<link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css" />
<script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"></script>
<style>
  :root {
    --bg: #111827;
    --panel: rgba(17, 24, 39, 0.94);
    --border: rgba(255, 255, 255, 0.12);
    --text: #f3f4f6;
    --muted: #9ca3af;
    --accent: #ffcc00;
  }
  * { box-sizing: border-box; margin: 0; padding: 0; }
  html, body { height: 100%; font-family: system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; background: var(--bg); color: var(--text); overflow: hidden; }
  #map { position: absolute; inset: 0; z-index: 1; background: #1e2430; }
  .panel {
    position: absolute; top: 12px; left: 12px; z-index: 1000;
    width: 335px; max-height: calc(100vh - 24px); overflow-y: auto;
    background: var(--panel); backdrop-filter: blur(10px);
    border: 1px solid var(--border); border-radius: 12px;
    padding: 14px 16px; box-shadow: 0 12px 32px rgba(0,0,0,0.45);
    font-size: 13px; line-height: 1.4;
  }
  .panel h1 { font-size: 15px; font-weight: 700; display: flex; align-items: center; gap: 8px; margin-bottom: 2px; }
  .badge { background: var(--accent); color: #111; font-weight: 800; font-size: 10px; padding: 2px 6px; border-radius: 4px; letter-spacing: .3px; }
  .subtitle { font-size: 11.5px; color: var(--muted); margin-bottom: 12px; }
  .section { border-top: 1px solid var(--border); padding-top: 10px; margin-top: 10px; }
  .label { font-size: 11px; text-transform: uppercase; letter-spacing: .06em; color: var(--muted); font-weight: 600; margin-bottom: 6px; display: block; }
  select, input[type="text"], input[type="number"] {
    width: 100%; background: #1f2937; color: var(--text); border: 1px solid var(--border);
    border-radius: 7px; padding: 6px 8px; font-size: 12.5px; outline: none;
  }
  select:focus, input:focus { border-color: var(--accent); }
  .row { display: flex; gap: 6px; align-items: center; }
  .row > * { flex: 1; }
  .chips { display: flex; flex-wrap: wrap; gap: 5px; }
  .chip {
    background: #1f2937; color: var(--text); border: 1px solid var(--border);
    border-radius: 6px; padding: 4px 8px; font-size: 11.5px; cursor: pointer; transition: 0.15s;
  }
  .chip:hover { background: #374151; }
  .chip.active { background: var(--accent); color: #111; border-color: var(--accent); font-weight: 700; }
  .stats { display: grid; grid-template-columns: 1fr 1fr; gap: 6px; margin-top: 6px; }
  .stat { background: rgba(255,255,255,0.04); border: 1px solid var(--border); border-radius: 8px; padding: 7px 9px; }
  .stat .k { font-size: 10.5px; color: var(--muted); }
  .stat .v { font-size: 14px; font-weight: 700; margin-top: 1px; }
  .legend { display: grid; grid-template-columns: 1fr 1fr; gap: 4px 8px; font-size: 11.5px; }
  .leg-item { display: flex; align-items: center; gap: 6px; }
  .dot { width: 10px; height: 10px; border-radius: 50%; flex-shrink: 0; }
  .histo { display: flex; align-items: flex-end; gap: 3px; height: 46px; margin-top: 6px; padding-top: 4px; }
  .bar-wrap { flex: 1; display: flex; flex-direction: column; align-items: center; height: 100%; justify-content: flex-end; cursor: pointer; }
  .bar { width: 100%; border-radius: 2px 2px 0 0; min-height: 2px; transition: opacity .15s; }
  .bar-wrap:hover .bar { opacity: 0.75; }
  .bar-lbl { font-size: 9px; color: var(--muted); margin-top: 2px; }
  .note { font-size: 11px; color: var(--muted); margin-top: 6px; }
  .toggle-btn {
    position: absolute; top: 12px; left: 12px; z-index: 999; display: none;
    background: var(--panel); color: var(--text); border: 1px solid var(--border);
    border-radius: 8px; padding: 8px 12px; font-weight: 600; cursor: pointer;
  }
  .panel-close { float: right; background: none; border: none; color: var(--muted); cursor: pointer; font-size: 16px; line-height: 1; }
  .panel-close:hover { color: #fff; }
  .leaflet-popup-content-wrapper { background: #1f2937; color: #f3f4f6; border-radius: 10px; }
  .leaflet-popup-tip { background: #1f2937; }
  .checkbox-row { display: flex; align-items: center; gap: 7px; font-size: 12px; margin-top: 6px; cursor: pointer; }
  .checkbox-row input { width: auto; }
  .btn {
    background: #1f2937; color: var(--text); border: 1px solid var(--border);
    border-radius: 7px; padding: 6px 10px; font-size: 12px; cursor: pointer; font-weight: 600;
  }
  .btn:hover { background: #374151; }
  .btn-accent { background: var(--accent); color: #111; border-color: var(--accent); }
  .btn-accent:hover { background: #e6b800; }
  .search-info { font-size: 11px; color: var(--muted); margin-top: 5px; }
  .search-results {
    max-height: 140px; overflow-y: auto; margin-top: 5px;
    border: 1px solid var(--border); border-radius: 7px; background: rgba(0,0,0,0.28);
    display: none;
  }
  .search-item {
    padding: 5px 8px; font-size: 11.5px; cursor: pointer;
    border-bottom: 1px solid rgba(255,255,255,0.06); display: flex; justify-content: space-between; gap: 6px;
  }
  .search-item:last-child { border-bottom: none; }
  .search-item:hover { background: rgba(255,204,0,0.18); }
  .search-item b { color: var(--accent); }
  .search-item span { color: var(--muted); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .highlight-pulse {
    width: 24px; height: 24px; border-radius: 50%;
    border: 3px solid #ffcc00; background: rgba(255,204,0,0.28);
    box-shadow: 0 0 14px rgba(255,204,0,0.95);
    animation: hpulse 1.4s ease-out infinite;
    pointer-events: none;
  }
  @keyframes hpulse {
    0% { transform: scale(0.75); opacity: 1; }
    100% { transform: scale(2.1); opacity: 0; }
  }
  @media (max-width: 640px) {
    .panel { width: calc(100vw - 24px); max-height: 55vh; }
  }
</style>
</head>
<body>
<div id="map"></div>
<button class="toggle-btn" id="openBtn" onclick="document.getElementById('panel').style.display='block';this.style.display='none';">☰ Steuerung</button>

<div class="panel" id="panel">
  <button class="panel-close" title="Panel ausblenden" onclick="document.getElementById('panel').style.display='none';document.getElementById('openBtn').style.display='block';">×</button>
  <h1><span class="badge">DHL</span> Packstationen-Karte</h1>
  <div class="subtitle">10.605 nummerierte Standorte (OSM, Stand Dez 2026)</div>

  <div style="margin-bottom:4px;">
    <span class="label">Nummer suchen &amp; zoomen</span>
    <div class="row">
      <input type="text" id="searchRefInput" placeholder="z. B. 129, 8*, *8, 1*8" />
      <button class="btn btn-accent" style="flex:0 0 auto;" onclick="searchByNumber()">Suchen</button>
      <button class="btn" style="flex:0 0 auto;padding:6px 8px;" title="Suche zurücksetzen" onclick="clearSearch()">×</button>
    </div>
    <div class="search-info" id="searchInfo"></div>
    <div class="search-results" id="searchResults"></div>
  </div>

  <div class="section">
    <span class="label">Verbindungs-Modus</span>
    <select id="lineMode">
      <option value="none">Nur Punkte (keine Linien)</option>
      <option value="seq_filtered" selected>Nummern-Reihenfolge (100 → 999) im Filter</option>
      <option value="plz_seq">Nach PLZ → dann Nummer (lokale Kette)</option>
      <option value="single_ref">Gleiche Nummer verbinden (z. B. alle #101)</option>
      <option value="seq_all">⚠️ Deutschlandweit 100 → 999 (Chaos-Test)</option>
    </select>
    <div id="singleRefWrap" style="display:none; margin-top:6px;">
      <div class="row">
        <input type="number" id="singleRefInput" value="101" min="1" max="999" placeholder="Nummer z. B. 101" />
        <button class="btn" onclick="setSingleRef(101)">#101</button>
        <button class="btn" onclick="setSingleRef(701)">#701</button>
      </div>
    </div>
    <label class="checkbox-row">
      <input type="checkbox" id="onlyConsec" />
      Nur direkte Nachbarn (N → N+1) verbinden
    </label>
  </div>

  <div class="section">
    <span class="label">Region / PLZ-Präfix</span>
    <div class="chips" id="cityChips">
      <button class="chip active" data-plz="" data-view="51.16,10.45,6">Ganz DE</button>
      <button class="chip" data-plz="10,120,121,122,123,124,125,126,130,131,133,134,135,140,141" data-view="52.52,13.40,11">Berlin</button>
      <button class="chip" data-plz="20,2100,2102,2103,2104,2107,211,220,221,222,223,224,225,226,227" data-view="53.55,10.00,11">Hamburg</button>
      <button class="chip" data-plz="80,81" data-view="48.14,11.58,12">München</button>
      <button class="chip" data-plz="506,507,508,509,510,511" data-view="50.94,6.96,11">Köln</button>
      <button class="chip" data-plz="603,604,605,659" data-view="50.11,8.68,12">Frankfurt</button>
      <button class="chip" data-plz="701,703,704,705,706" data-view="48.78,9.18,12">Stuttgart</button>
    </div>
    <div class="row" style="margin-top:6px;">
      <input type="text" id="plzInput" placeholder="Eigener PLZ-Präfix (z. B. 40, 227, 803)" />
      <button class="btn" style="flex:0 0 auto;" onclick="applyFilters(true)">Los</button>
    </div>
  </div>

  <div class="section">
    <span class="label">Nummern-Bereich (Min / Max)</span>
    <div class="row">
      <input type="number" id="minRef" value="0" min="0" max="999" />
      <span style="flex:0 0 auto; color:var(--muted);">bis</span>
      <input type="number" id="maxRef" value="999" min="0" max="999" />
      <button class="btn" style="flex:0 0 auto;" onclick="resetRefs()">Alle</button>
    </div>
    <div class="histo" id="histo" title="Klick auf einen Block filtert ihn"></div>
  </div>

  <div class="section">
    <span class="label">Auswertung (aktueller Filter)</span>
    <div class="stats">
      <div class="stat"><div class="k">Stationen</div><div class="v" id="stCount">–</div></div>
      <div class="stat"><div class="k">Eindeutige Nr.</div><div class="v" id="stUniq">–</div></div>
      <div class="stat"><div class="k">Median N→N+1</div><div class="v" id="stMed">–</div></div>
      <div class="stat"><div class="k">Ø Sprung</div><div class="v" id="stAvg">–</div></div>
    </div>
  </div>

  <div class="section">
    <span class="label">Farblegende (Nummernblöcke)</span>
    <div class="legend">
      <div class="leg-item"><span class="dot" style="background:#ffffff;border:1px solid #6b7280"></span>0–99 (5 OSM-Sonderfälle)</div>
      <div class="leg-item"><span class="dot" style="background:#38bdf8"></span>100–199 (Hauptblock, 7.067)</div>
      <div class="leg-item"><span class="dot" style="background:#34d399"></span>200–299 (Packst., 2.210)</div>
      <div class="leg-item"><span class="dot" style="background:#fbbf24"></span>300–599 (Selten, 478)</div>
      <div class="leg-item"><span class="dot" style="background:#a78bfa"></span>600–699 (v. a. DeinFach)</div>
      <div class="leg-item"><span class="dot" style="background:#fb7185"></span>700–799 (v. a. Poststation)</div>
      <div class="leg-item"><span class="dot" style="background:#ef4444"></span>800–999 (Kaum genutzt, 43)</div>
    </div>
    <div class="note">
      <b>Tipp:</b> Im Modus „Ganz DE“ werden Linien standardmäßig erst ab Filter (oder per „Chaos-Test“) gezeichnet, da es keine eindeutige bundesweite Nummerierung gibt (z. B. 332× #701, 305× #101).
    </div>
  </div>
</div>

<script>
// [ref, lat, lon, plz, city, addr, brandCode]
const STATIONS = __DATA_JS__;
const BLOCK_COUNTS = __BLOCKS_JS__;
const BRAND_NAMES = ["DHL Packstation", "DHL Poststation", "DeinFach"];

function refColor(r) {
  if (r < 100) return "#ffffff";
  if (r < 200) return "#38bdf8";
  if (r < 300) return "#34d399";
  if (r < 600) return "#fbbf24";
  if (r < 700) return "#a78bfa";
  if (r < 800) return "#fb7185";
  return "#ef4444";
}

function haversine(lat1, lon1, lat2, lon2) {
  const R = 6371, toRad = Math.PI / 180;
  const dLat = (lat2 - lat1) * toRad, dLon = (lon2 - lon1) * toRad;
  const a = Math.sin(dLat/2)**2 + Math.cos(lat1*toRad)*Math.cos(lat2*toRad)*Math.sin(dLon/2)**2;
  return R * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

function median(arr) {
  if (!arr.length) return 0;
  const s = arr.slice().sort((a,b) => a - b);
  const m = Math.floor(s.length / 2);
  return s.length % 2 ? s[m] : (s[m-1] + s[m]) / 2;
}

const map = L.map("map", { preferCanvas: true, zoomControl: false }).setView([51.16, 10.45], 6);
L.control.zoom({ position: "bottomright" }).addTo(map);

// Keyless basemaps that work directly from file:// (no Referer or API key required)
const esriDarkBase = L.tileLayer("https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Dark_Gray_Base/MapServer/tile/{z}/{y}/{x}", {
  attribution: "Tiles &copy; Esri &mdash; Esri, DeLorme, NAVTEQ", maxZoom: 16
});
const esriDarkLabels = L.tileLayer("https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Dark_Gray_Reference/MapServer/tile/{z}/{y}/{x}", {
  maxZoom: 16
});
const esriDarkGroup = L.layerGroup([esriDarkBase, esriDarkLabels]).addTo(map);

const osmDeLayer = L.tileLayer("https://tile.openstreetmap.de/{z}/{x}/{y}.png", {
  attribution: "&copy; <a href=\"https://www.openstreetmap.org/copyright\">OpenStreetMap</a> contributors",
  maxZoom: 18
});

const esriStreetLayer = L.tileLayer("https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/{z}/{y}/{x}", {
  attribution: "Tiles &copy; Esri", maxZoom: 18
});

L.control.layers({
  "Dunkel (Esri)": esriDarkGroup,
  "OpenStreetMap (DE)": osmDeLayer,
  "Straße (Esri)": esriStreetLayer
}, null, { position: "topright" }).addTo(map);

const lineLayer = L.layerGroup().addTo(map);
const dotLayer = L.layerGroup().addTo(map);
const highlightLayer = L.layerGroup().addTo(map);
const canvasRenderer = L.canvas({ padding: 0.4 });

// Dynamic histogram helper
const histoEl = document.getElementById("histo");
const bColors = ["#ffffff","#38bdf8","#34d399","#fbbf24","#fbbf24","#fbbf24","#a78bfa","#fb7185","#ef4444","#ef4444"];
let lastFilteredForHisto = STATIONS;

function updateHistogram(stations, minR = 0, maxR = 999) {
  const counts = new Array(10).fill(0);
  for (const s of stations) {
    const bi = Math.floor(s[0] / 100);
    if (bi >= 0 && bi <= 9) counts[bi]++;
  }
  const maxB = Math.max(1, ...counts);
  histoEl.innerHTML = "";
  for (let i = 0; i <= 9; i++) {
    const bMin = i * 100, bMax = i * 100 + 99;
    const isActive = bMax >= minR && bMin <= maxR;
    const isOnlyThisBlock = minR === bMin && maxR === bMax;
    const wrap = document.createElement("div");
    wrap.className = "bar-wrap";
    wrap.title = `${bMin}–${bMax}: ${counts[i].toLocaleString("de-DE")} Stationen (Klick zum ${isOnlyThisBlock ? "Zurücksetzen" : "Filtern"})`;
    wrap.onclick = () => {
      if (isOnlyThisBlock) {
        document.getElementById("minRef").value = 0;
        document.getElementById("maxRef").value = 999;
      } else {
        document.getElementById("minRef").value = bMin;
        document.getElementById("maxRef").value = bMax;
      }
      applyFilters(false);
    };
    const bar = document.createElement("div");
    bar.className = "bar";
    bar.style.height = counts[i] > 0 ? Math.max(3, Math.round((counts[i] / maxB) * 34)) + "px" : "2px";
    bar.style.background = bColors[i];
    bar.style.opacity = counts[i] === 0 ? "0.15" : (isActive ? "1" : "0.28");
    const lbl = document.createElement("div");
    lbl.className = "bar-lbl";
    lbl.textContent = i + "xx";
    lbl.style.opacity = isActive ? "1" : "0.5";
    wrap.appendChild(bar);
    wrap.appendChild(lbl);
    histoEl.appendChild(wrap);
  }
}

let activePlzPrefixes = [];

document.querySelectorAll("#cityChips .chip").forEach(btn => {
  btn.addEventListener("click", () => {
    document.querySelectorAll("#cityChips .chip").forEach(c => c.classList.remove("active"));
    btn.classList.add("active");
    const p = btn.dataset.plz;
    activePlzPrefixes = p ? p.split(",") : [];
    document.getElementById("plzInput").value = p;
    const [lat, lon, z] = btn.dataset.view.split(",").map(Number);
    map.setView([lat, lon], z);
    applyFilters(false);
  });
});

document.getElementById("lineMode").addEventListener("change", () => {
  const m = document.getElementById("lineMode").value;
  document.getElementById("singleRefWrap").style.display = m === "single_ref" ? "block" : "none";
  applyFilters(false);
});
document.getElementById("onlyConsec").addEventListener("change", () => applyFilters(false));
document.getElementById("singleRefInput").addEventListener("input", () => applyFilters(false));
document.getElementById("minRef").addEventListener("change", () => applyFilters(false));
document.getElementById("maxRef").addEventListener("change", () => applyFilters(false));
document.getElementById("searchRefInput").addEventListener("keydown", e => {
  if (e.key === "Enter") searchByNumber();
});

function setSingleRef(n) {
  document.getElementById("singleRefInput").value = n;
  applyFilters(false);
}
function resetRefs() {
  document.getElementById("minRef").value = 0;
  document.getElementById("maxRef").value = 999;
  applyFilters(false);
}

function getColorForStep(i, total) {
  const t = total > 1 ? i / (total - 1) : 0;
  const hue = Math.round(195 + t * 155);
  return `hsl(${hue}, 90%, 60%)`;
}

function stationPopupHtml(s) {
  const [ref, lat, lon, plz, city, addr, bc] = s;
  return `<b>${BRAND_NAMES[bc] || "DHL"} #${ref}</b><br>` +
    `${plz ? plz + " " : ""}${city || ""}` +
    `${addr ? "<br>" + addr : ""}` +
    `<br><span style="color:#9ca3af;font-size:11px;">${lat.toFixed(5)}, ${lon.toFixed(5)}</span>`;
}

function addHighlightMarker(s, openPopup, withPulse = true) {
  const [, lat, lon] = s;
  if (withPulse) {
    L.marker([lat, lon], {
      interactive: false,
      icon: L.divIcon({ className: "", html: '<div class="highlight-pulse"></div>', iconSize: [24, 24], iconAnchor: [12, 12] })
    }).addTo(highlightLayer);
  }
  const ring = L.circleMarker([lat, lon], {
    renderer: canvasRenderer,
    radius: withPulse ? 9 : 6,
    fillColor: "#ffcc00",
    color: "#d40511",
    weight: withPulse ? 2.5 : 1.5,
    fillOpacity: 0.95
  }).bindPopup(stationPopupHtml(s)).addTo(highlightLayer);
  if (openPopup) ring.openPopup();
  return ring;
}

function focusStation(s) {
  highlightLayer.clearLayers();
  const marker = addHighlightMarker(s, false);
  map.flyTo([s[1], s[2]], Math.max(map.getZoom(), 14), { duration: 0.65 });
  setTimeout(() => marker.openPopup(), 250);
}

function clearSearch() {
  document.getElementById("searchRefInput").value = "";
  document.getElementById("searchInfo").textContent = "";
  const listEl = document.getElementById("searchResults");
  listEl.innerHTML = "";
  listEl.style.display = "none";
  highlightLayer.clearLayers();
  const minR = parseInt(document.getElementById("minRef").value, 10) || 0;
  const maxR = parseInt(document.getElementById("maxRef").value, 10) || 999;
  updateHistogram(lastFilteredForHisto, minR, maxR);
}

function searchByNumber() {
  const raw = document.getElementById("searchRefInput").value.trim();
  const infoEl = document.getElementById("searchInfo");
  const listEl = document.getElementById("searchResults");
  highlightLayer.clearLayers();
  listEl.innerHTML = "";
  listEl.style.display = "none";

  if (!raw) { infoEl.textContent = "Bitte eine Nummer eingeben (z. B. 129 oder 8*)."; return; }
  const isWildcard = raw.includes("*") || raw.includes("?");
  let matches = [];
  let displayQuery = raw;

  if (isWildcard) {
    if (!/^[0-9*?]+$/.test(raw)) {
      infoEl.textContent = "Nur Ziffern sowie * und ? erlaubt.";
      return;
    }
    const regexStr = "^" + raw.replace(/\*/g, ".*").replace(/\?/g, ".") + "$";
    const re = new RegExp(regexStr);
    matches = STATIONS.filter(s => re.test(String(s[0])));
  } else {
    if (!/^\d+$/.test(raw)) { infoEl.textContent = "Ungültige Nummer."; return; }
    const target = parseInt(raw, 10);
    displayQuery = String(target);
    matches = STATIONS.filter(s => s[0] === target);
  }

  if (matches.length === 0) {
    infoEl.textContent = `Keine Station für #${displayQuery} gefunden.`;
    return;
  }

  let scopedNote = "";
  if (activePlzPrefixes.length > 0) {
    const inFilter = matches.filter(s => s[3] && activePlzPrefixes.some(p => s[3].startsWith(p)));
    if (inFilter.length > 0) {
      matches = inFilter;
      scopedNote = " (im aktiven PLZ-Filter)";
    } else {
      scopedNote = " (nicht im PLZ-Filter – deutschlandweit)";
    }
  }

  let firstMarker = null;
  const maxPulse = 150;
  for (let i = 0; i < matches.length; i++) {
    const m = addHighlightMarker(matches[i], false, matches.length <= maxPulse);
    if (i === 0) firstMarker = m;
  }

  infoEl.textContent = `${matches.length} Treffer für #${displayQuery}${scopedNote}`;
  updateHistogram(matches, 0, 999);

  if (matches.length === 1) {
    map.flyTo([matches[0][1], matches[0][2]], 15, { duration: 0.65 });
    setTimeout(() => { if (firstMarker) firstMarker.openPopup(); }, 250);
  } else {
    const bounds = L.latLngBounds(matches.map(s => [s[1], s[2]]));
    map.fitBounds(bounds, { padding: [50, 50], maxZoom: 13 });

    const sorted = matches.slice().sort((a, b) => (a[3] || "zzzzz").localeCompare(b[3] || "zzzzz") || (a[4] || "").localeCompare(b[4] || ""));
    const limit = Math.min(sorted.length, 80);
    for (let i = 0; i < limit; i++) {
      const s = sorted[i];
      const item = document.createElement("div");
      item.className = "search-item";
      const loc = [s[3], s[4], s[5]].filter(Boolean).join(" ") || `${s[1].toFixed(3)}, ${s[2].toFixed(3)}`;
      item.innerHTML = `<b>#${s[0]}</b><span>${loc}</span>`;
      item.onclick = () => focusStation(s);
      listEl.appendChild(item);
    }
    if (sorted.length > limit) {
      const more = document.createElement("div");
      more.className = "search-item";
      more.style.cursor = "default";
      more.innerHTML = `<span>… und ${sorted.length - limit} weitere (PLZ-Filter nutzen)</span>`;
      listEl.appendChild(more);
    }
    listEl.style.display = "block";
  }
}

function applyFilters(fromInput) {
  if (fromInput) {
    const raw = document.getElementById("plzInput").value.trim();
    activePlzPrefixes = raw ? raw.split(",").map(s => s.trim()).filter(Boolean) : [];
    document.querySelectorAll("#cityChips .chip").forEach(c => c.classList.remove("active"));
  }
  const mode = document.getElementById("lineMode").value;
  const onlyConsec = document.getElementById("onlyConsec").checked;
  const minR = parseInt(document.getElementById("minRef").value, 10) || 0;
  const maxR = parseInt(document.getElementById("maxRef").value, 10) || 999;
  const singleRef = parseInt(document.getElementById("singleRefInput").value, 10) || 101;

  lineLayer.clearLayers();
  dotLayer.clearLayers();

  const regionStations = STATIONS.filter(s => {
    const ref = s[0], plz = s[3];
    if (mode === "single_ref") return ref === singleRef;
    if (activePlzPrefixes.length > 0) {
      if (!plz) return false;
      return activePlzPrefixes.some(pref => plz.startsWith(pref));
    }
    return true;
  });
  lastFilteredForHisto = regionStations;
  updateHistogram(regionStations, mode === "single_ref" ? 0 : minR, mode === "single_ref" ? 999 : maxR);

  const filtered = regionStations.filter(s => {
    if (mode === "single_ref") return true;
    return s[0] >= minR && s[0] <= maxR;
  });

  if (fromInput && filtered.length > 0) {
    const bounds = L.latLngBounds(filtered.map(s => [s[1], s[2]]));
    map.fitBounds(bounds, { padding: [30, 30], maxZoom: 13 });
  }

  let seq = [];
  if (mode === "seq_all") {
    seq = filtered.slice().sort((a, b) => a[0] - b[0] || (a[3] || "").localeCompare(b[3] || ""));
  } else if (mode === "seq_filtered" && (activePlzPrefixes.length > 0 || filtered.length <= 1200)) {
    seq = filtered.slice().sort((a, b) => a[0] - b[0] || (a[3] || "").localeCompare(b[3] || ""));
  } else if (mode === "plz_seq" && (activePlzPrefixes.length > 0 || filtered.length <= 2500)) {
    seq = filtered.slice().sort((a, b) => (a[3] || "zzzzz").localeCompare(b[3] || "zzzzz") || a[0] - b[0]);
  } else if (mode === "single_ref") {
    seq = filtered.slice().sort((a, b) => (a[3] || "zzzzz").localeCompare(b[3] || "zzzzz") || a[1] - b[1]);
  }

  const distsConsec = [];
  const distsAll = [];

  if (seq.length > 1) {
    const weight = seq.length > 2000 ? 0.6 : (seq.length > 400 ? 1.1 : 1.7);
    const opacity = seq.length > 2000 ? 0.14 : (seq.length > 400 ? 0.35 : 0.65);

    if (onlyConsec && (mode === "seq_filtered" || mode === "seq_all")) {
      for (let i = 0; i < seq.length - 1; i++) {
        const a = seq[i], b = seq[i + 1];
        if (b[0] - a[0] === 1) {
          const d = haversine(a[1], a[2], b[1], b[2]);
          distsConsec.push(d);
          distsAll.push(d);
          L.polyline([[a[1], a[2]], [b[1], b[2]]], {
            renderer: canvasRenderer,
            color: getColorForStep(i, seq.length),
            weight: weight + 0.4,
            opacity: Math.min(0.85, opacity + 0.15)
          }).addTo(lineLayer);
        }
      }
    } else if (seq.length <= 1500) {
      for (let i = 0; i < seq.length - 1; i++) {
        const a = seq[i], b = seq[i + 1];
        const d = haversine(a[1], a[2], b[1], b[2]);
        distsAll.push(d);
        if (b[0] - a[0] === 1) distsConsec.push(d);
        L.polyline([[a[1], a[2]], [b[1], b[2]]], {
          renderer: canvasRenderer,
          color: mode === "single_ref" ? "#ffcc00" : getColorForStep(i, seq.length),
          weight: weight,
          opacity: opacity
        }).addTo(lineLayer);
      }
    } else {
      const coords = seq.map(s => [s[1], s[2]]);
      for (let i = 0; i < seq.length - 1; i++) {
        const d = haversine(seq[i][1], seq[i][2], seq[i+1][1], seq[i+1][2]);
        distsAll.push(d);
        if (seq[i+1][0] - seq[i][0] === 1) distsConsec.push(d);
      }
      L.polyline(coords, {
        renderer: canvasRenderer,
        color: "#fbbf24",
        weight: weight,
        opacity: opacity
      }).addTo(lineLayer);
    }
  }

  const dotRadius = filtered.length > 3000 ? 2.6 : (filtered.length > 500 ? 4 : 5.5);
  for (const s of filtered) {
    const [ref, lat, lon] = s;
    const m = L.circleMarker([lat, lon], {
      renderer: canvasRenderer,
      radius: mode === "single_ref" ? 6 : dotRadius,
      fillColor: mode === "single_ref" ? "#ffcc00" : refColor(ref),
      color: "#0b0f19",
      weight: filtered.length > 3000 ? 0.3 : 0.8,
      fillOpacity: mode === "single_ref" ? 0.95 : 0.85
    });
    m.bindPopup(stationPopupHtml(s));
    m.addTo(dotLayer);
  }

  const uniqRefs = new Set(filtered.map(s => s[0])).size;
  document.getElementById("stCount").textContent = filtered.length.toLocaleString("de-DE");
  document.getElementById("stUniq").textContent = uniqRefs.toLocaleString("de-DE");
  if (distsConsec.length > 0) {
    document.getElementById("stMed").textContent = median(distsConsec).toFixed(1) + " km";
  } else {
    document.getElementById("stMed").textContent = "–";
  }
  if (distsAll.length > 0) {
    const avg = distsAll.reduce((a,b) => a + b, 0) / distsAll.length;
    document.getElementById("stAvg").textContent = avg.toFixed(1) + " km";
  } else {
    document.getElementById("stAvg").textContent = "–";
  }
}

applyFilters(false);
</script>
</body>
</html>
'@

$finalHtml = $html.Replace("__DATA_JS__", $dataJs).Replace("__BLOCKS_JS__", $blocksJs)
$outHtml = Join-Path $baseDir "index.html"
[System.IO.File]::WriteAllText($outHtml, $finalHtml, [System.Text.UTF8Encoding]::new($false))
Write-Host "Rebuilt interactive map: $outHtml ($([Math]::Round((Get-Item $outHtml).Length / 1KB, 1)) KB)"

$ErrorActionPreference = 'Stop'
$baseDir = "C:\Users\simon\.gemini\antigravity\scratch\dhl-packstation-map"
$inFile = Join-Path $baseDir "packstations_broad.psv"

$lines = Get-Content -LiteralPath $inFile -Encoding UTF8
Write-Host "Raw lines (incl header): $($lines.Count)"

function Get-HaversineKm([double]$lat1, [double]$lon1, [double]$lat2, [double]$lon2) {
    $R = 6371.0
    $dLat = ($lat2 - $lat1) * [Math]::PI / 180.0
    $dLon = ($lon2 - $lon1) * [Math]::PI / 180.0
    $a = [Math]::Sin($dLat / 2) * [Math]::Sin($dLat / 2) +
         [Math]::Cos($lat1 * [Math]::PI / 180.0) * [Math]::Cos($lat2 * [Math]::PI / 180.0) *
         [Math]::Sin($dLon / 2) * [Math]::Sin($dLon / 2)
    $c = 2 * [Math]::Atan2([Math]::Sqrt($a), [Math]::Sqrt(1 - $a))
    return $R * $c
}

function Get-Median($arr) {
    if ($arr.Count -eq 0) { return 0 }
    $sorted = $arr | Sort-Object
    $mid = [int][Math]::Floor($sorted.Count / 2)
    if ($sorted.Count % 2 -eq 1) { return $sorted[$mid] }
    return ($sorted[$mid - 1] + $sorted[$mid]) / 2.0
}

$seenIds = @{}
$all = New-Object System.Collections.Generic.List[object]
$header = $lines[0]
# @type|@id|@lat|@lon|ref|postal_code|addr:postcode|object:postcode|addr:city|object:city|name|brand|operator|object:street|object:housenumber|addr:street|addr:housenumber

$inv = [System.Globalization.CultureInfo]::InvariantCulture

for ($i = 1; $i -lt $lines.Count; $i++) {
    $line = $lines[$i]
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    $p = $line.Split('|')
    if ($p.Count -lt 13) { continue }
    $type = $p[0]
    $id = "$type/$($p[1])"
    if ($seenIds.ContainsKey($id)) { continue }
    $seenIds[$id] = $true

    $lat = 0.0; $lon = 0.0
    if (-not [double]::TryParse($p[2], [System.Globalization.NumberStyles]::Float, $inv, [ref]$lat)) { continue }
    if (-not [double]::TryParse($p[3], [System.Globalization.NumberStyles]::Float, $inv, [ref]$lon)) { continue }
    if ($lat -lt 47.0 -or $lat -gt 55.2 -or $lon -lt 5.5 -or $lon -gt 15.5) { continue }

    $refRaw = $p[4].Trim()
    $plz = if ($p[5].Trim()) { $p[5].Trim() } elseif ($p[6].Trim()) { $p[6].Trim() } elseif ($p[7].Trim()) { $p[7].Trim() } else { "" }
    $city = if ($p[8].Trim()) { $p[8].Trim() } elseif ($p[9].Trim()) { $p[9].Trim() } else { "" }
    $name = $p[10].Trim()
    $brand = $p[11].Trim()
    $operator = $p[12].Trim()
    $street = if ($p.Count -gt 13 -and $p[13].Trim()) { $p[13].Trim() } elseif ($p.Count -gt 15 -and $p[15].Trim()) { $p[15].Trim() } else { "" }
    $hnum = if ($p.Count -gt 14 -and $p[14].Trim()) { $p[14].Trim() } elseif ($p.Count -gt 16 -and $p[16].Trim()) { $p[16].Trim() } else { "" }

    # Normalize ref: extract digits if e.g. "Packstation 123" or "123"
    $refNum = -1
    if ($refRaw -match '^\d+$') {
        $refNum = [int]$refRaw
    } elseif ($refRaw -match '(?i)packstation\s*(\d+)') {
        $refNum = [int]$Matches[1]
    } elseif ($name -match '(?i)packstation\s*(\d+)') {
        $refNum = [int]$Matches[1]
    }

    # Normalize PLZ to 5 digits
    if ($plz -match '(\d{5})') {
        $plz = $Matches[1]
    } else {
        $plz = ""
    }

    $addr = if ($street) { "$street $hnum".Trim() } else { "" }

    $all.Add([PSCustomObject]@{
        id = $id
        lat = [Math]::Round($lat, 6)
        lon = [Math]::Round($lon, 6)
        ref = $refNum
        refRaw = $refRaw
        plz = $plz
        city = $city
        addr = $addr
        brand = $brand
        name = $name
    })
}

$withRef = $all | Where-Object { $_.ref -ge 0 }
$withRefAndPlz = $withRef | Where-Object { $_.plz -ne "" }
$standard3Digit = $withRef | Where-Object { $_.ref -ge 100 -and $_.ref -le 999 }
$under100 = $withRef | Where-Object { $_.ref -ge 0 -and $_.ref -lt 100 }
$over999 = $withRef | Where-Object { $_.ref -ge 1000 }

Write-Host "=== DATASET SUMMARY ==="
Write-Host "Total unique stations in Germany (OSM): $($all.Count)"
Write-Host "Stations with numeric ref (Packstation-Nr): $($withRef.Count)"
Write-Host "Stations with numeric ref AND 5-digit PLZ: $($withRefAndPlz.Count)"
Write-Host "  - ref 0..99: $($under100.Count)"
Write-Host "  - ref 100..999: $($standard3Digit.Count)"
Write-Host "  - ref >= 1000: $($over999.Count)"
if ($under100.Count -gt 0) {
    Write-Host "  Sample ref < 100: $(($under100 | Select-Object -First 10 | ForEach-Object { "$($_.ref) ($($_.plz) $($_.brand))" }) -join ', ')"
}
if ($over999.Count -gt 0) {
    Write-Host "  Sample ref >= 1000: $(($over999 | Select-Object -First 10 | ForEach-Object { "$($_.ref) ($($_.plz) $($_.brand))" }) -join ', ')"
}

# Ref frequency stats
$refGroups = $standard3Digit | Group-Object ref
$refCounts = $refGroups | ForEach-Object { $_.Count }
Write-Host "`n=== REF NUMBER REPETITION (100-999) ==="
Write-Host "Distinct 3-digit numbers present: $($refGroups.Count) / 900"
Write-Host "Min occurrences: $(($refCounts | Measure-Object -Minimum).Minimum)"
Write-Host "Max occurrences: $(($refCounts | Measure-Object -Maximum).Maximum)"
Write-Host "Avg occurrences: $([Math]::Round(($refCounts | Measure-Object -Average).Average, 2))"
Write-Host "Top 10 most common refs:"
$refGroups | Sort-Object Count -Descending | Select-Object -First 10 | ForEach-Object {
    Write-Host "  #$($_.Name): $($_.Count) stations"
}

# Check (PLZ, ref) uniqueness
$plzRefGroups = $withRefAndPlz | Group-Object { "$($_.plz)-$($_.ref)" }
$dupPlzRef = $plzRefGroups | Where-Object { $_.Count -gt 1 }
Write-Host "`nDuplicate (PLZ, ref) pairs: $($dupPlzRef.Count) (out of $($plzRefGroups.Count) unique)"
if ($dupPlzRef.Count -gt 0) {
    $dupPlzRef | Sort-Object Count -Descending | Select-Object -First 5 | ForEach-Object {
        Write-Host "  $($_.Name): $($_.Count)"
    }
}

# Check 2-digit PLZ prefix range clustering
Write-Host "`n=== CONSECUTIVE NUMBER DISTANCE ANALYSIS ==="
$consecDistsAll = New-Object System.Collections.Generic.List[double]
$randDistsAll = New-Object System.Collections.Generic.List[double]
$rng = New-Object System.Random 42

$byPlz2 = $withRefAndPlz | Where-Object { $_.ref -ge 100 -and $_.ref -le 999 } | Group-Object { $_.plz.Substring(0, 2) }
foreach ($g in $byPlz2) {
    $arr = $g.Group | Sort-Object ref
    if ($arr.Count -lt 5) { continue }
    for ($i = 0; $i -lt ($arr.Count - 1); $i++) {
        $a = $arr[$i]
        $b = $arr[$i + 1]
        if (($b.ref - $a.ref) -eq 1) {
            $d = Get-HaversineKm $a.lat $a.lon $b.lat $b.lon
            $consecDistsAll.Add($d)
            # random baseline pair in same PLZ2
            $r1 = $arr[$rng.Next(0, $arr.Count)]
            $r2 = $arr[$rng.Next(0, $arr.Count)]
            if ($r1.id -ne $r2.id) {
                $randDistsAll.Add((Get-HaversineKm $r1.lat $r1.lon $r2.lat $r2.lon))
            }
        }
    }
}
Write-Host "Within 2-digit PLZ region (pairs with diff == 1): n=$($consecDistsAll.Count)"
Write-Host "  Median consecutive distance: $([Math]::Round((Get-Median $consecDistsAll), 2)) km"
Write-Host "  Mean consecutive distance:   $([Math]::Round(($consecDistsAll | Measure-Object -Average).Average, 2)) km"
Write-Host "  Random baseline median:      $([Math]::Round((Get-Median $randDistsAll), 2)) km"
Write-Host "  Random baseline mean:        $([Math]::Round(($randDistsAll | Measure-Object -Average).Average, 2)) km"

# Same test within exact 5-digit PLZ
$consec5 = New-Object System.Collections.Generic.List[double]
$rand5 = New-Object System.Collections.Generic.List[double]
$byPlz5 = $withRefAndPlz | Where-Object { $_.ref -ge 100 -and $_.ref -le 999 } | Group-Object plz
foreach ($g in $byPlz5) {
    $arr = $g.Group | Sort-Object ref
    if ($arr.Count -lt 3) { continue }
    for ($i = 0; $i -lt ($arr.Count - 1); $i++) {
        if (($arr[$i+1].ref - $arr[$i].ref) -eq 1) {
            $consec5.Add((Get-HaversineKm $arr[$i].lat $arr[$i].lon $arr[$i+1].lat $arr[$i+1].lon))
            $r1 = $arr[$rng.Next(0, $arr.Count)]
            $r2 = $arr[$rng.Next(0, $arr.Count)]
            if ($r1.id -ne $r2.id) {
                $rand5.Add((Get-HaversineKm $r1.lat $r1.lon $r2.lat $r2.lon))
            }
        }
    }
}
Write-Host "`nWithin exact 5-digit PLZ (pairs with diff == 1): n=$($consec5.Count)"
Write-Host "  Median consecutive distance: $([Math]::Round((Get-Median $consec5), 2)) km"
Write-Host "  Mean consecutive distance:   $([Math]::Round(($consec5 | Measure-Object -Average).Average, 2)) km"
Write-Host "  Random baseline median:      $([Math]::Round((Get-Median $rand5), 2)) km"
Write-Host "  Random baseline mean:        $([Math]::Round(($rand5 | Measure-Object -Average).Average, 2)) km"

# Major cities breakdown
$cities = @(
    @{ Name = "Berlin (10-14)"; Pattern = '^(10|12|13|14)' },
    @{ Name = "Hamburg (20-22)"; Pattern = '^(20|21|22)' },
    @{ Name = "München (80-81)"; Pattern = '^(80|81)' },
    @{ Name = "Köln (50-51)"; Pattern = '^(50|51)' },
    @{ Name = "Frankfurt (60)"; Pattern = '^60' },
    @{ Name = "Stuttgart (70)"; Pattern = '^70' }
)
Write-Host "`n=== MAJOR CITY AREAS ==="
foreach ($c in $cities) {
    $sub = $withRefAndPlz | Where-Object { $_.plz -match $c.Pattern -and $_.ref -ge 100 -and $_.ref -le 999 }
    $uniqRefs = ($sub | Select-Object -ExpandProperty ref -Unique).Count
    $con = New-Object System.Collections.Generic.List[double]
    $rnd = New-Object System.Collections.Generic.List[double]
    $sortedSub = $sub | Sort-Object ref
    for ($i = 0; $i -lt ($sortedSub.Count - 1); $i++) {
        if (($sortedSub[$i+1].ref - $sortedSub[$i].ref) -eq 1) {
            $con.Add((Get-HaversineKm $sortedSub[$i].lat $sortedSub[$i].lon $sortedSub[$i+1].lat $sortedSub[$i+1].lon))
            $r1 = $sortedSub[$rng.Next(0, $sortedSub.Count)]
            $r2 = $sortedSub[$rng.Next(0, $sortedSub.Count)]
            if ($r1.id -ne $r2.id) {
                $rnd.Add((Get-HaversineKm $r1.lat $r1.lon $r2.lat $r2.lon))
            }
        }
    }
    Write-Host "  $($c.Name): $($sub.Count) stations, $uniqRefs distinct refs | diff=1 median=$([Math]::Round((Get-Median $con),2)) km vs random=$([Math]::Round((Get-Median $rnd),2)) km"
}

# Export CSV sorted by ref, then PLZ
$csvPath = Join-Path $baseDir "packstations_de.csv"
$sortedExport = $all | Sort-Object @{Expression={if ($_.ref -ge 0) {$_.ref} else {999999}}}, plz, id
$sortedExport | Select-Object @{N='ref';E={if ($_.ref -ge 0) {$_.ref} else {''}}}, plz, city, addr, lat, lon, brand, id |
    Export-Csv -LiteralPath $csvPath -NoTypeInformation -Encoding UTF8
Write-Host "`nExported CSV: $csvPath ($($sortedExport.Count) rows)"

# Export compact JSON for HTML map: [ref, lat, lon, plz, city, addr]
$compact = $all | ForEach-Object {
    @($_.ref, $_.lat, $_.lon, $_.plz, $_.city, $_.addr)
}
$jsonStr = ConvertTo-Json -InputObject $compact -Compress -Depth 3
$jsonPath = Join-Path $baseDir "stations_compact.json"
[System.IO.File]::WriteAllText($jsonPath, $jsonStr, [System.Text.UTF8Encoding]::new($false))
Write-Host "Exported compact JSON: $jsonPath ($([Math]::Round((Get-Item $jsonPath).Length / 1KB, 1)) KB)"

# Export GeoJSON
$sb = New-Object System.Text.StringBuilder
[void]$sb.Append('{"type":"FeatureCollection","features":[')
$first = $true
foreach ($s in $sortedExport) {
    if (-not $first) { [void]$sb.Append(',') }
    $first = $false
    $cityEsc = ($s.city -replace '\\','\\\\' -replace '"','\"')
    $addrEsc = ($s.addr -replace '\\','\\\\' -replace '"','\"')
    $brandEsc = ($s.brand -replace '\\','\\\\' -replace '"','\"')
    $refJson = if ($s.ref -ge 0) { $s.ref } else { 'null' }
    [void]$sb.Append("{`"type`":`"Feature`",`"geometry`":{`"type`":`"Point`",`"coordinates`":[$($s.lon.ToString($inv)),$($s.lat.ToString($inv))]},`"properties`":{`"ref`":$refJson,`"plz`":`"$($s.plz)`",`"city`":`"$cityEsc`",`"addr`":`"$addrEsc`",`"brand`":`"$brandEsc`",`"osm_id`":`"$($s.id)`"}}")
}
[void]$sb.Append(']}')
$geojsonPath = Join-Path $baseDir "packstations_de.geojson"
[System.IO.File]::WriteAllText($geojsonPath, $sb.ToString(), [System.Text.UTF8Encoding]::new($false))
Write-Host "Exported GeoJSON: $geojsonPath ($([Math]::Round((Get-Item $geojsonPath).Length / 1KB, 1)) KB)"

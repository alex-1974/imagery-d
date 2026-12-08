# Unabhängiger Kernreview imagery-d #246

Stand: 2026-12-08. Ergebnis: **keine reproduzierbaren, behebungsbedürftigen Findings im unten abgegrenzten Kernumfang**. Die neue `uint`-Zulassung des bestehenden Result-Konstruktionsadapters ist für die geprüften Compiler und Nutzungsformen qualifiziert. Das ist keine Freigabe beliebiger Result-Kopien/-Kompositionen oder eine vollständige Release-Qualifizierung.

## Identität und unveränderter Arbeitsbaum

Geprüfter Arbeitsbaum: `/home/alexander/Dokumente/ChatGPT/imagery-marker-watershed`.
Ausgangspunkt: `77424c8c47dbc22e022e9b8514ceea40a8a412d6`; anschließend Abgleich mit `4b4b452f8c3f70354a1b8aa106038f25d110fb44`.

Die Consumer verwenden eine eingefrorene Kopie unter `../../tests/watershed/review/snapshot/source`. SHA-256-Abgleich bestätigt identischen Inhalt der vier maßgeblichen Quelldateien am aktuellen HEAD:

| Datei | SHA-256 |
| --- | --- |
| `source/imagery/watershed.d` | `5f548a6e5fa44cd88851fa560c8a763a707e71bda93ecc69fee70c486f36977a` |
| `source/imagery/result.d` | `7d818505178eab08dff4ef7d03066ccae4c1f03976d5dfd723ec4bc8e098ec60` |
| `source/imagery/threshold.d` | `8098a3ff3d184a530c2dd395840346a1159179a51008db331e23eada9ca9f2d6` |
| `source/imagery/raster_ops.d` | `3bac7172725f0966ac6d5096b5cfb95af4bb9fa61f7541ec33efb8bbd0382170` |

Zwischen den beiden Commits hat `watershed.d` ausschließlich das angehängte dokumentierte Beispiel erhalten; die Funktion einschließlich Heap ist unverändert. Die aktuelle Template-Canary wurde zusätzlich separat übernommen und getestet. Quellstand/Hashes und Git-Abgleich liegen in `source-hashes.json`, `head-4b4b452-hashes.json` und `git-scope.txt` im Artefaktverzeichnis.

Alle eigenen Schreib- und Build-Vorgänge erfolgten unter `/tmp`. Keine Produktionsänderungen, Git-Mutationen, DDox-Builds, DUB-Aufrufe oder globalen DUB-Mutationen. Bereits vorhandene beziehungsweise parallel entstandene ungetrackte Build-Dateien wurden nicht entfernt oder verändert.

Gelesene Regeln: `AGENTS.md`, Workspace-README, die relevanten Qualitätsregeln (insbesondere Claims, Invarianten, Failure/.init, Compile-/Lifetime-Proben und enge Safety-Grenzen), die D-Praktiken zu Ownership, DIP1000 und wirksamen Compile-Proben, Design-/Repository-Regeln zu Bounds/Safety, TC-0020 sowie ADR0039 und `docs/result-ownership.md`. Es wurde keine Gleichheit mit `skimage.watershed_line` unterstellt.

## Unabhängige Methode und reproduzierbare Läufe

Der selbst geschriebene öffentliche Consumer `core.d` enthält einen Spezifikationsinterpreter mit append-only Discovery-Liste und **linearer Auswahl** des nächsten lebenden Eintrags. Gleichstände verbleiben beim früheren Listeneintrag. Er enthält keinen Heap und übernimmt keinen Code oder Ergebnisse aus dem Autor-Pythonoracle. Label, Validity und Ridge werden vollständig verglichen.

Pro Laufzeit-Compiler bestanden **88.948 Fälle**:

- 82.944 erschöpfende 2×2-Kombinationen: alle binären Elevationen, Marker aus `{0,7,uint.max}`, alle Verfügbarkeitsmasken, vier/acht Nachbarn und beide Linienregeln. Davon 16.384 erfolgreiche Rastervergleiche und 66.560 erwartete `invalidSample`-Fehler für inaktive Marker.
- 6.000 deterministisch erzeugte erfolgreiche Fälle mit Größen bis 9×8, vier Elevationstypen, zwei Quell-/Markerplanes, verschiedenen Marker-IDs, Masken, ROI-Offset (1,1), Padding, planar/interleaved sowie umgekehrter x-/y-Richtung. Generatorzustand: `0x1870a520246`.
- Vier zusätzliche erfolgreiche Vergleiche mit extremen endlichen double-Elevationen und beiden Regeln/Konnektivitäten.

Zusätzliche benannte Grenzfall-, Budget-, Cancel- und Measurement-Prüfungen sind nicht in diesem Fallzähler enthalten.

| Eigener Lauf | Ergebnis |
| --- | --- |
| DMD 2.111.0, optimierter Release-Consumer, DIP1000, Bounds an, `-de` | PASS, 88.948 Fälle plus benannte Prüfungen |
| LDC 1.43.0 / Frontend 2.113.0, optimierter Release-Consumer, DIP1000, Bounds an | PASS, gleicher Umfang |
| DMD 2.111.0 / DMD 2.113.0 / LDC 1.43.0, Compile-Proben | Erwartete positive und negative Ergebnisse |

LDCs öffentliche Consumer werden wegen der separaten `mir-core`-1.7.4-Deprecation `LLVM_version` ohne pauschales `-de` gebaut; die Logs enthalten keine `@safe`-Deprecation. Die isolierten Pack-/Canary-/Safety-Challenge-Proben laufen auch bei LDC **mit `-de`**. Ein zunächst mit pauschalem `-de` gescheiterter LDC-Public-Probelauf hatte ausschließlich diesen bekannten mir-core-Hinweis und wurde nicht als Safety-Finding gewertet.

Reproduktion auf dieser Maschine (alle Pfade und Compiler stehen explizit in den Scripts):

```sh
../../tests/watershed/review/build-run.sh dmd
../../tests/watershed/review/build-run.sh ldc
../../tests/watershed/review/probes.sh
../../tests/watershed/review/mutation-controls.sh
```

Abhängigkeiten werden ausschließlich aus bereits vorhandenen Quellen gelesen: raster-d 0.5.5, error-d 0.4.2, color-d 0.4.0, mir-algorithm 3.22.5, mir-core 1.7.4. `build-run.sh` verwendet DMD `-i -preview=dip1000 -boundscheck=on -de -O -release -inline`, beziehungsweise LDC `-i -preview=dip1000 -boundscheck=on -O2 -release -enable-inlining`. Keine Architektur-Sonderflags. Plattform: Linux x86-64, Intel i7-9750H. Dies sind Korrektheitsläufe, keine Laufzeitbenchmarks.

## Heap und Queue ≤ n

Geprüft: `watershed.d:47–71`, `:126–174`.

Der Kapazitätsbeweis ist geschlossen: zunächst werden sämtliche geschützten Marker mit Discovery-Bit 4 aufgenommen. Jeder weitere Push setzt dasselbe Bit unmittelbar vorher und setzt ein gültiges, bisher unentdecktes Pixel voraus. Das Bit wird weder beim Pop noch bei einer Ridge zurückgesetzt. Daher gibt es höchstens n Pushes insgesamt, also auch höchstens n gleichzeitig belegte Plätze. Eine Ridge wird weder erneut aufgenommen noch propagiert.

`pop` behandelt die Eintragszahlen null nach Entnahme, eins, gerade und ungerade korrekt. `at < count/2` erfasst genau die möglichen Eltern; `child+1 < count` schützt den rechten Kindzugriff. `push` erhält die Ordnung über Parent-Swaps. Endliche Messungen schließen NaN aus dem Komparator aus. Unique serials vermeiden unbestimmte Gleichstandsordnung.

Öffentliche Laufzeitprüfungen decken insbesondere einen voll mit **257 geschützten Markern** belegten Heap ab, einschließlich alternierender IDs und beider Linienregeln. Die Mutation `n → n-1` im Heap scheitert dort unter aktiven Bounds mit Index 256 / Länge 256. Die Mutation ist nur eine Testkontrolle, kein Fehler im Original.

## FIFO, Seed-Reihenfolge und Priorität

Geprüft: `watershed.d:53–54`, `:142–174`.

Seeds erhalten Serialnummern in Quell-ROI-Zeilenreihenfolge. Geringeres Flutniveau hat Vorrang; nur bei gleichem Niveau entscheidet die Serialnummer. Vierernachbarn werden N/W/O/S besucht, Achternachbarn in Zeilenreihenfolge. Neue Nachbarn übernehmen `max(parent.level, elevation)`. Die zuerst entdeckte Kandidatur bleibt bestehen; eine stärkere globale Metrik wird nicht angenommen.

Handgeschriebener Plateau-Kontrollfall: fünf Nullen mit Markern `[MAX,0,0,0,7]` ergeben ohne Linien `[MAX,MAX,MAX,7,7]` (`MAX = uint.max`). Damit ist die kleinere Labelnummer kein impliziter Tie-Breaker.

Gemischte Seedhöhen: Elevation `[100,0,0,0,-1]`, Marker `[7,0,0,0,MAX]` ergeben ohne Linien `[7,MAX,MAX,MAX,MAX]`. Der frühere hohe Seed bleibt geschützt; er erhält dadurch keine unzulässige globale Priorität.

Isolierte Gegenproben mit umgekehrter FIFO-Serialordnung beziehungsweise ohne weitergegebenes Flutmaximum werden erkannt. Insbesondere das fehlende Maximum erzeugt eine vollständige Rasterabweichung gegenüber dem unabhängigen Listeninterpreter.

## Definierte blockConflicts-Regel

Geprüft: `watershed.d:158–175` gegen ADR0039.

Nicht geschützte Kandidaten erhalten im Linienmodus ihr Label erst beim Pop. Ein anderer positiver Nachbar umfasst bereits zugewiesene normale Pixel **und sämtliche geschützten Seeds, auch vor deren Pop**. Noch wartende gewöhnliche Kandidaten haben Label null und verursachen keinen vorgezogenen Konflikt. Beim Konflikt bleiben Label null und Validity eins, Ridge wird eins; der Kandidat expandiert nicht. Seeds überspringen diese Sperre.

Der gemischte Höhenfall oben ergibt mit `blockConflicts` `[7,0,MAX,MAX,MAX]` und Ridge `[0,1,0,0,0]`. Der hohe Seed wird erst später gepoppt, muss aber bereits den Nachbarn sperren. Die Gegenprobe, geschützte Marker aus der Konfliktprüfung auszunehmen, wird erkannt.

Benachbarte gleiche oder verschiedene Marker bleiben erhalten; ein Separator zwischen benachbarten Seeds ist nicht vorgeschrieben. Unerreichte gültige Inseln behalten `(0,1,0)`. Taschen, variable Barrierenbreiten und Unterschiede zu anderen Watershed-Line-Verfahren sind nach diesem Vertrag zulässig. Keine Bewertung wurde aus einer angenommenen skimage-Gleichheit abgeleitet.

## Missing, Marker, uint.max und Threshold-Measurement

Geprüft: `watershed.d:122–139`, die vorhandenen `ThresholdInput`-/`ThresholdSignal`-/`ThresholdMissing`-Verträge und `threshold.d:216–254`.

Masken-/Marker-Geometrie und Markerplane werden vor Allocation/Snapshot geprüft. Ungültige Optionswerte werden zurückgewiesen. Nichtfinite oder im normalisierten Messbereich ungültige Samples werden ausgeschlossen beziehungsweise bei `reject` mit `invalidSample` abgelehnt. Positive Marker auf einem ausgeschlossenen Sample führen immer zum Fehler; sie werden nicht still verworfen. Unseeded, verfügbare und ausgeschlossene Zellen sind in den drei Ausgabeplanes unterscheidbar.

Ausgeführte Kontrollen: NaN, +Inf, -Inf jeweils mit exclude/reject und positiven Markern; maskierter Seed; vollständig maskierter Input; vollständig seedloser gültiger Input; falsche Masken-/Markerform; ungültige Markerplane und Options-Enums; leere/überlaufende ROI und leerer Input. Alle ergaben den erwarteten expliziten Status ohne Erfolgsowner.

`uint.max` bleibt ein reguläres positives Label. Der Pixelindex hat keine mit diesem Labelwert kollidierende Sentinelrolle. Indexcasts sind durch `n <= uint.max` geschützt; der größte benötigte Index ist n-1, Serialnummern passen in ulong.

Die Messung verwendet den bestehenden Threshold-Adapter direkt: raw lässt endliche floating Werte außerhalb [0,1] zu; normalized schließt solche Werte aus; beide deklarierten RGB-Luminanzmodi validieren ihre ausgewählten Kanäle. Selbst getestete Fälle umfassen vertauschte RGB-Kanäle, duplicate RGB-Kanäle, normalisierte floating Ausreißer und einen nicht deklarierten vierten NaN-Kanal. Dieser vierte Kanal beeinflusst die Verfügbarkeit nicht: es gibt keine implizite Alpha-Interpretation. Die Farbraumkoeffizienten selbst wurden nicht erneut numerisch qualifiziert.

## Budgets, Überlauf und Cancellation

Geprüft: `watershed.d:122–129`, `:145`, `:151`, `:177–189`, `raster_ops.d:78–125`.

Auf der geprüften x86-64-Plattform sind `FloodNode.sizeof == 24`, expliziter Workpayload 37*n und Resultpayload 12*n. Fünf Pixel bestehen exakt mit Resultbudget 60 / Workbudget 185 Bytes. 59 beziehungsweise 184 Bytes scheitern separat mit `budgetExceeded`; `.init`-Limits ebenfalls. Metadaten/GC-/Allocator-Overhead/RSS gehören ausdrücklich nicht zu diesen Grenzen.

Das zunächst ungeprüft aussehende `n=w*h` in Watershed ist durch das vorher erfolgreiche `preflight`-/`payload`-Produkt abgesichert. Ein öffentlicher zero-stride Broadcast-Import mit physisch nur einem Sample erlaubt die Prüfung riesiger logischer Domänen ohne große Allokation: `uint.max+1` Pixel ergeben `budgetExceeded`; `(2^32)×(2^32)` ergibt bereits `invalidRegion`. In beiden Fällen wird nicht einmal der Cancel-Callback erreicht. Die Grenze `n==uint.max` wurde nicht physisch allokiert.

Für einen 600×1-Fall wurden alle acht Callbackpositionen einzeln auf Abbruch gestellt: vor Scratch, Snapshot-Zeile, Seed-Zeile, vor Pops 0/256/512, Ausgabezeile, direkt vor Veröffentlichung. Jeder Lauf liefert ausschließlich `cancelled`; ausgewählte Eingabesamples bleiben stabil. Ein immer-false-Callback bestätigt acht Aufrufe. Eine geworfene Callback-Exception wird identisch weitergereicht. Es wird keine harte Echtzeit-Cancel-Garantie behauptet.

## Ownership und uint-POD-Erweiterung des Result-Packers

Der im Auftrag angesprochene private RasterResult-Pack heißt hier `imagery.result.rasterSuccess` mit lokalem `pack` (`result.d:68–94`). Diff gegen `77424c8^` bestätigt: ergänzt wurden nur der exakte Sampletyp `uint` in der Zulassung und ein uint-Factorytest. **Der trusted Body bleibt `return R.success(value);`**.

Die Safety-Begründung trägt auch für uint:

- `uint` ist ein unqualifizierter POD ohne Indirektionen oder eigene Hooks. `RasterLease!uint` erfüllt die raster-d-Samplebeschränkung.
- Das Lease speichert denselben `RasterBackingOwner` wie die bisherigen Typen; T führt keine zusätzlichen Ownerfelder oder benutzerdefinierten Copy-/Destruktorcode ein. Retain, Transfer, Release und Swap/Assignment bleiben derselbe Code.
- Die Zulassung umfasst nur die expliziten RasterLease-Sampletypen und ein Enum mit integralem Basistyp. Kein beliebiger Caller-Owner oder Hook wird in die Trustgrenze aufgenommen.
- Die Konstruktion erzeugt frischen getaggten Result-Speicher; der Adapter liest keine Pixel und erzeugt keinen gelösten Borrow. Der Compiler-/Phobos-Konstruktionsgrenzfall ist von der separat geprüften Payload-Sicherheit getrennt.

`pack_positive.d` befindet sich absichtlich im Package `imagery`, um die echte package-interne Funktion aufrufen zu können. Es prüft **tatsächlich kompilierte** uint-Copy, `move`, Packing, `value()`-Extraction und erneutes Retain in einer `@safe nothrow @nogc`-Funktion. Alle drei Probecompiler bestehen mit `-de` und DIP1000. `pack_negative.d` lehnt Integer statt Owner, string als Fehlerdomäne, `RasterLease!int` sowie einen FakeOwner mit Hooks ab.

Der öffentliche Laufzeitconsumer prüft darüber hinaus nichtleere uint-Owner: Result und sämtliche Eingabeowner werden freigegeben, danach wird der extrahierte Owner kopiert, bewegt und der Quellowner freigegeben. Der moved-from Owner ist inert; alle drei Ausgabeplanes bleiben vollständig lesbar. Das erfolgt in allen erfolgreichen Rastervergleichen unter beiden Laufzeit-Compilern. Die öffentlichen Positive-Proben kommen ohne Caller-Trust aus. Das Zurückgeben einer View auf einen lokalen Ausgabeowner wird mit DIP1000 gezielt wegen des Owner-Escapes abgelehnt; uint-Elevation scheitert an der API-Typbeschränkung.

Die isolierte `@safe`-Challenge ersetzt ausschließlich `@trusted` am lokalen Pack in einer separaten `/tmp/safe-challenge`-Kopie. DMD 2.113 und LDC 1.43 lehnen die echte uint-Instanziierung mit dem erwarteten Pfad `R.success` → `std.sumtype.Storage.values_1` ab. Das belegt die weiterhin benötigte Inferenzgrenze, **nicht allein die Korrektheit** des trusted Codes; dafür dienen die obige Argumentation und separaten Payload-/Lifetime-Prüfungen.

## Tatsächlich instanziierte positive/negative Canaries

Geprüft wurden sowohl die ursprüngliche Alias-Funktionsform als auch die aktuelle Templateform (`tests/api_contract/result_storage_canary.d:8–23`).

| Kontrolle | DMD 2.111 | DMD 2.113 | LDC 1.43 |
| --- | --- | --- | --- |
| Originale float+uint-Canary, streng `-de` | PASS | PASS | PASS |
| Aktuelle float+uint-Template-Canary, streng `-de` | PASS | PASS | PASS |
| Nur uint, erwartete Bedingung absichtlich invertiert, ursprüngliche Form | Compile-Fail | Compile-Fail | Compile-Fail |
| Nur uint, erwartete Bedingung absichtlich invertiert, aktuelle Form | Compile-Fail | Compile-Fail | Compile-Fail |

Die uint-only-Gegenproben entfernen den float-Aufruf, damit ein früherer float-Fehler nicht nur die Erreichbarkeit von uint verdeckt. Die Diagnostics nennen jeweils `verify!uint`; in der aktuellen Form ist die Instanziierung `static assert(verify!uint)`. Ein separates Alias-Sentinel mit `static assert(false)` scheitert ebenfalls tatsächlich am Alias. Kein äußerer `__traits(compiles)` verschluckt hier das Removal-Assert.

Unter DMD 2.111 erwartet die Canary den direkt safe upstream-Konstruktor; unter den beiden Frontends 2.113 dessen weiterhin unsichere Inferenz. Die Gegenproben prüfen beide Erwartungsrichtungen. Das bestehende Repository-Harness führt die strenge Constructor-Canary für DMD aus; LDC wurde hier zusätzlich isoliert streng getestet.

## Testkontrollen und Grenzen der Aussage

Die vier künstlichen Mutationen unter `mutations/` wurden ausschließlich mit dem öffentlichen Consumer gegen isolierte Modulkopien getestet. Alle kompilieren, alle werden zur Laufzeit erkannt (Exitstatus 1): `reverse_fifo`, `unbounded_lower_level`, `ignore_protected_conflicts`, `short_heap`. Detaillierte Abweichungen beziehungsweise Bounds-Diagnostic stehen in `mutant-*-run.log`. Diese Gegenproben sind **keine Findings im geprüften Original**.

Nicht übernommen: Autor-Pythonoracle, Autor-DDox-PASS oder parallele Sechs-Compiler-Läufe als unabhängige Evidenz. Nicht ausgeführt: vollständige Repository-/Release-Matrix, DDox, Quellarchive, Benchmarks/RSS, 32-Bit/andere Architekturen, forcierter malloc-/GC-Ausfall oder instrumentierter Exact-once-Free-Zähler. Failures nach korrupten, außerhalb des öffentlichen Rastervertrags konstruierten Views wurden nicht künstlich hergestellt. Allgemeine Kopie/Komposition ganzer ownerhaltiger Result-Carrier bleibt ausdrücklich außerhalb der TC-0020-Bridge-Qualifizierung.

Die gelesene Implementierung und die eigenen öffentlichen Proben zeigen innerhalb dieses Umfangs keinen Anlass, Queue, Policy oder die enge uint-Konstruktionsgrenze zu ändern.

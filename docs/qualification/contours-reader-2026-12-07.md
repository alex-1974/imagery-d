# Unabhängiger API-Leserreview imagery-d #244 / #220

Stand: 2026-12-07. Review-Arbeitsbaum: `/home/alexander/Dokumente/ChatGPT/imagery-ordered-contours`.

Die beschriebenen öffentlichen Familien waren mit einem selbst geschriebenen Consumer erfolgreich benutzbar. Alle vier angeforderten Debug-Kombinationen bestehen. Es bleiben zwei konkrete Ddoc-Verbesserungen mit Priorität P2 und eine Präzisierung mit P3. In den ausgeführten Consumerfällen wurde kein API-Verhaltensdefekt festgestellt. Dies ist eine unabhängige Readerprüfung mit kleinen überprüfbaren Beispielen, keine numerische Vollabnahme.

## Prüfrevision und Unabhängigkeit

Prüfrevision ist **`d542f063bc7aa147b3a96f8aed21a59ed2546702`**, Branch `codex/ordered-contours`, für den nachstehend benannten Source-/Dokumentumfang. Beim ersten Zugriff war HEAD noch `6718fea3879321d8963aeb56430080e6ac8816e9` mit uncommittierten Konturänderungen; während der Arbeit entstanden durch parallele Arbeit weitere Commits, zunächst bis `468deefe2f2dd83926a9fbf0e6eae48d1a990339`, zuletzt bis `d542f063…`. Die tatsächlich gelesenen und kompilierten Konturquellen sowie Guide, Ddoc-Stil und Paketkonfiguration sind bytegleich zur abschließend geprüften Revision. Es wird nicht behauptet, die Konturimplementierung von `6718fea…` ohne dessen damalige Arbeitsbaumänderungen getestet zu haben.

Ein Start-/Endmanifest mit SHA-256 umfasst 259 Dateien: damalige imagery-Quellen, Dokumente, lokale Workspace-Dokumente, Konfiguration und die 50 gelesenen Kontur-HTML-Seiten. Beim abschließenden Vergleich mit `d542f063…` hatte keine dieser Dateien Inhaltsdrift. Neue parallele Dateien außerhalb dieses Manifests sind keine Reader-Evidenz. Das Manifest selbst hat SHA-256 `06935df5d55f3719bd33e6e4f95a6cd4bc1d6ab542d0ca94a8cac2342b697552`.

| Datei | SHA-256; Inhalt entspricht Prüfrevision |
| --- | --- |
| `source/imagery/contours.d` | `0f9df31ff07f8c3e2ff05ceb18f5b0643cc123282bdc4e4eb229938dae3cba1c` |
| `source/imagery/contour_geometry.d` | `27ae37048ee4f60492053358276a755199c0a118e34ebe2c3643fae04d723231` |
| `docs/how-to/contours.md` | `dd4b5a4dc0e438cdce6784de6837f0c513df96642328312487566801a8203537` |
| `docs/DDOC-STYLE.md` | `bb96f76a45fd2f72a7b8345c690944a5fba5908751819d2c4c179d6a8a3430d9` |
| `dub.sdl` | `26a8c230d55a24aa41e77a8424e44405ae1f92b99aa270df2dcb27132f4a0a11` |

Der Consumer wurde nach Guide und öffentlichen Ddoc-Seiten geschrieben, unabhängig von Autorentests und deren Ergebnissen. Verwendet wurden ausschließlich öffentliche Imports und Aufrufe. Die Fixture-Erzeugung nutzt raster-ds öffentliche Ownership-/Importfunktionen; der alleinige `@trusted`-Bereich erzeugt diese Eingabedaten. Aufrufe und Prüfungen sind `@safe`. Ein gezieltes nachträgliches Gegenlesen von Source-Ddoc, Fehlerenum, Eingangsdeklarationen und insbesondere der Koordinatenzulassung dient der Lokalisierung von Readerlücken, nicht als Zahlenoracle. Das vom Auftraggeber später genannte `docs/qualification/contours-core-review-2026-12-07.md` wurde nicht als Evidenz gelesen oder übernommen.

Keine Implementierungsänderung, kein DDox-Build, keine Autorentest-Suite. Der gemeinsame Source wurde nur gelesen. Alle eigenen Schreiboperationen und Build-Artefakte liegen unter `/tmp`. Im Originalcheckout `/home/alexander/Dokumente/ChatGPT/imagery-d` wurde nichts geändert; dessen vor/nach erfasster Git-Status ist identisch. Git-Statusaufnahmen und Datei-Hashes sind zusätzliche Belege, keine Behauptung exklusiver Kontrolle über parallele Arbeit.

## Prüfung der Richtlinien und des öffentlichen Lesepfads

Gelesen: `AGENTS.md`, `docs/DDOC-STYLE.md`, anschließend `docs/how-to/contours.md` und der Hauptinhalt sämtlicher 48 Symbolseiten in `build/ddox/site/imagery/{contours,contour_geometry}/` sowie der beiden zugehörigen Modulseiten. Die lokalen `.workspace/`-Dokumente waren verfügbar. Relevant herangezogen wurden README/Abgrenzung und Dokumenthierarchie, ROADMAP/imagery-d und Dokumentationsgates, DESIGN_PRINCIPLES/Ownership und Komplexität, DLANG_PRACTICES/Compilervertrag, `.init` und externer Consumer, RESEARCH/Beleg- und Rasterabgrenzung, QUALITY_GATES/Claims, Fehler und Evidenzgrenzen, GIT_GITHUB_WORKFLOW/exakte Prüfrevision, REPOSITORY_STANDARD/öffentliche Ddoc sowie TOOLCHAIN_ISSUES/aktuelle Result- und DDox-Hinweise.

Die vorhandenen HTML-Dateien wurden direkt als generierte Referenz gelesen, einschließlich Beispiele, Parametertabellen und relevanter Linkziele. Es wurde kein neuer DDox-Lauf ausgelöst. Eine vollständige optische Browser-/CSS-/Assetprüfung oder ein Nachweis der ursprünglichen Generatorprovenienz gehört nicht zu diesem Review. Das gemeinsame How-to-/ContourSet-Beispiel wurde gelesen, aber nicht als mein Consumer ausgegeben oder als eigenes unabhängiges Programm wiederholt.

## Reader-Findings mit konkretem Textbeleg

### R1 – P2: Konkrete Fehlercodes fehlen auf den Extraktionsseiten

Beleg: `source/imagery/contours.d:321` und `contours/tryMaskContoursOwned.html`: **“Owned immutable geometry or an error without a partial value.”** Die Labelseite sagt **“Owned cell-edge rings, or error without a partial value.”** (`contours.d:345`); die Isolinienseite **“Owned immutable directed polylines, or error without a partial value.”** Ihr Parameter `options` nennt **“missing policy”**, der Guide (`docs/how-to/contours.md:103–105`) nur **“the request fails under reject”**. Die Exception-Regel ist hingegen explizit dokumentiert.

Readerauswirkung: Aus diesen Texten ist klar, dass ein fehlgeschlagenes Result keinen Teilsatz enthält. Für normale Consumer-Verzweigungen bleibt aber unklar, welchen konkreten Fehler die budgetierten, abbrechbaren und Missing-reject-Fälle liefern. Das generische RasterImageError-Enum erklärt Begriffe, ersetzt jedoch keine Zuordnung auf diesen Operationen; der Result-Rückgabetyp wird im vorhandenen HTML zudem ohne direkten Fehlerenum-Link gerendert.

Unabhängig beobachtet auf beiden Compilern: unzureichende Result-/Work-/Vertex-/Path-Caps → `RasterImageError.budgetExceeded`; positive Cancellationquery → `cancelled`; Isolinien-`ThresholdMissing.reject` mit NaN → `invalidSample`; falsche ROI → `invalidRegion`; eine zweiplanige externe Availability → `invalidMask`. Query-Exception propagiert separat.

Empfehlung: einen kurzen Fehlerabsatz für die gemeinsame Extraktionsfamilie ergänzen und von Label/Isolinien darauf verweisen; insbesondere `budgetExceeded`, `cancelled` und das Isolinien-`reject` → `invalidSample` nennen. Für invalidSource/invalidChannels und weitere Codes nur tatsächlich garantierte Zuordnungen aufnehmen. Keine Fehlerpriorität bei mehreren gleichzeitigen Problemen erfinden.

### R2 – P2: Adapterreferenz demonstriert ausschließlich den Fehlerfall; Consumer-Konfiguration bleibt implizit

Beleg: Das einzige an `trySimplifyContoursOwned` gerenderte Beispiel (`source/imagery/contour_geometry.d:95–102`, `contour_geometry/trySimplifyContoursOwned.html`) ruft **`ContourSet.init.trySimplifyContoursOwned(.5,ContourLimits.init)`** auf und prüft `invalidParameter`. Der Guide sagt bei Zeile 64–65 **“Choose imagery-d's geometry configuration”**; ein Consumer-Rezept mit `subConfigurations` wird nicht gezeigt. Das gemeinsame Guide-/ContourSet-Beispiel enthält zwar den bedingten Erfolgszweig, dieser ist also nicht generell undokumentiert.

Readerauswirkung: Wer direkt auf der Adapterreferenz landet, erhält keinen erfolgreichen Arbeitsablauf. Ein externer DUB-Consumer muss außerdem erkennen, dass die Konfiguration seiner imagery-d-Abhängigkeit gewählt werden muss; `--config=geometry` allein wählt zunächst seine eigene Paketkonfiguration. Das Fehlerbeispiel beweist wegen ungültigem Source und Nullcaps auch nicht, dass die optionale Aktivierung funktioniert.

Empfehlung: vor dem Negativbeispiel einen kleinen erfolgreichen Ablauf mit extrahiertem Satz und positiven Limits zeigen oder klar auf das gemeinsame Erfolgsbeispiel verlinken; dazu ein Consumer-Rezept mit **`"subConfigurations": {"imagery-d": "geometry"}`**. Das eigene retained `dub.json` demonstriert diese Wahl. Der Consumer verlangt im Geometry-Build ausdrücklich Erfolg und reduzierte Vertexzahl; im no-io-Build verlangt er den dokumentierten Disabled-Fehler.

### R3 – P3: Zulässige ROI-Koordinaten sind im Guide verkürzt und in der Referenz nicht konkret begrenzt

Beleg: Guide Zeile 78: **“Source spans end at 2^24; grid/edge indexing is bounded before allocation.”** Die Extraktionsreferenz beschreibt `roi` als **“Complete source-view analysis domain”** beziehungsweise **“Complete center-grid analysis domain”**, nennt aber diese Zahl nicht.

Readerauswirkung: “Source spans” lässt offen, ob die Größe des gesamten Source, nur Breite/Höhe der ROI oder deren absolute obere Grenze gemeint ist. Eine kleine ROI bei großem Offset könnte deshalb irrtümlich als zulässig verstanden werden.

Gezielter Sourcebeleg: `contours.d:193–195` und `:467` begrenzen Breite/Höhe und die Summen aus ROI-Ursprung und Ausdehnung. Empfehlung: für eine sonst gültige ROI ausdrücklich **`roi.x + roi.width <= 2^24`** und **`roi.y + roi.height <= 2^24`** nennen, dazu `invalidRegion` bei Überschreitung und getrennte Grid-/Edge-Indexlimits. In echten Prüfbedingungen Überlauf vermeiden. Dies ist ein Dokumentationsbefund durch Gegenlesen, kein ausgeführter Grenztest und kein Nachweis der maximalen praktisch verarbeitbaren Bildgröße.

## Sechs Readerfragen je öffentlicher Familie

### ContourSet

1. **Was?** Besitzt unveränderliche geordnete Geometrie, Pfaddeskriptoren und Source-Metadaten. Einstieg ist eine erfolgreiche Extraktion, kein öffentlicher Geometriebuilder.
2. **Eingaben/Einheiten/Rollen?** SourceRegion ist die analysierte ROI; geometry unterscheidet Pixelzellen, Skalarlinien und vereinfachte Geometrie; scalarLevel benutzt gewählte Messwerte, bei Zellen null.
3. **Ergebnis/Koordinaten?** `vertices` ist der gemeinsame Vertexspeicher, `paths` indexiert ihn. Koordinaten gehören zur übergebenen Source-View, y wächst nach unten.
4. **Fehler/.init/Missing?** `.init.isValid` ist falsch. Ein erfolgreich leerer Satz ist gültig und behält seine ROI. `isValid` ist keine Ring-/Polygonvalidierung.
5. **Ownership/Lifetime?** Immutable Arrays werden geteilt. Source-Owner, Result und eine Set-Kopie dürfen verschwinden. Im Consumer bleiben Set-Kopie und separat retained Arrays nach Sourcefreigabe und `GC.collect` lesbar.
6. **Ressourcen/Topologie?** `payloadBytes` zählt Arrays, nicht Metadaten oder RSS. Ein Satz übernimmt nur die modellabhängigen Topologieaussagen; erfolgreiche Extraktion bedeutet keine OGC-Gültigkeit.

### ContourPath

1. **Was?** Beschreibt einen zusammenhängenden geordneten Pfad mit Label, Hierarchie, Flaggen und aktuellen/originalen Metriken.
2. **Eingaben/Einheiten/Rollen?** `first/count` sind Indizes/Anzahl im Set; `parent` ist ein Pfadindex desselben Labels oder `size_t.max`; Länge in Pixeln, Fläche in Quadratpixeln, Bounds in Source-Koordinaten.
3. **Ergebnis/Koordinaten?** Slice ist `vertices[p.first..p.first+p.count]`; bei `closed` zählt der wiederholte erste Punkt mit. Offene Skalarpfade haben Fläche null und keinen Parent.
4. **Fehler/.init/Missing?** `.init` ist leer/nicht geschlossen, Parent fehlt, Bounds sind NaN, Metriken null und Validity `notChecked`. Missing-Grenzen werden durch `touchesUnavailable` von beobachtetem Hintergrund unterschieden.
5. **Ownership/Lifetime?** Deskriptor ist ein Wert; seine Indizes brauchen den zugehörigen Vertexspeicher. Die aus dem Set bezogenen Arrays sind immutable und retained, keine Source-Pixelborrows.
6. **Ressourcen/Topologie?** Closure zählt zum Vertexcap, Löcher zum Pathcap. `validity` ist individuelle Ringvalidierung. Nach Vereinfachung bleiben Parent/Label/Flaggen Provenienz, keine erneute Hierarchiezusage.

### ContourVertex

1. **Was?** Ein numerisches x/y-Paar der Geometrie.
2. **Eingaben/Einheiten/Rollen?** double, Pixelkoordinaten der Source-View; x horizontal, y nach unten. Keine CRS- oder physischen Spacing-Einheiten.
3. **Ergebnis/Koordinaten?** Zellränder liegen auf Halbkoordinaten; Skalarlinien benutzen interpolierte Zentrenkanten; Vereinfachung behält Source-Vertices.
4. **Fehler/.init/Missing?** Beide Komponenten sind bei `.init` NaN. Ein Vertex trägt keinen eigenen Missing-/Success-Status.
5. **Ownership/Lifetime?** Kopierbarer Wert; die immutable Vertexliste des Sets besitzt ihren Speicher unabhängig vom Raster.
6. **Ressourcen/Topologie?** Speicher pro Vertex zählt zu Payload/Caps. Koordinate allein garantiert keine gültige Topologie; konkrete Zulassungsgrenze siehe R3.

### Enums und IsolineOptions

1. **Was?** `ContourGeometry` benennt das Modell, `ContourValidity` individuelle Ringvalidierung; IsolineComparison/Connectivity und Options wählen Skalarlevel, Gleichheit, Sattelverbindung und Missing-Policy.
2. **Eingaben/Einheiten/Rollen?** level muss endlich sein und hat ThresholdInput-Einheiten. `greater`/`greaterEqual` behandeln exakte Gleichheit; four/eight entscheidet hohe diagonale Sättel, unabhängig von geometrischer Toleranz.
3. **Ergebnis/Koordinaten?** Enums ändern Interpretation/Konstruktion, kein CRS. `simplified` bedeutet verbundene Vertexteilmenge, `valid` ausschließlich validierten Einzelring.
4. **Fehler/.init/Missing?** Defaults: pixelCells, notChecked, greater, four; Options level null und exclude. Reject führt bei ungültiger Beobachtung im Consumer zu invalidSample; Fehlerzuordnung siehe R1.
5. **Ownership/Lifetime?** Options/Enums sind einfache Werte ohne Source-Retention.
6. **Ressourcen/Topologie?** Eight/four liefert eine explizite digitale Sattelregel, keine Polygonvalidität. Im Consumer sind beide Satteloptionen und beide Gleichheitsoptionen auf kleinen Fällen ausführbar; dies deckt nicht sämtliche Gleichheitsgraphen ab.

### ContourLimits

1. **Was?** Trennt Ergebnisbytes, dynamische Arbeitsbytes, Vertex-/Pfadanzahl und kooperativen Abbruch.
2. **Eingaben/Einheiten/Rollen?** Bytes beziehungsweise Anzahlen; Closing-Vertices und Löcher zählen mit. Optionaler Delegate wird synchron abgefragt.
3. **Ergebnis/Koordinaten?** Kein Geometrieergebnis; Limits steuern die Zulassung einer vollständigen Veröffentlichung.
4. **Fehler/.init/Missing?** Alle Caps sind bei `.init` null; Null ist nicht unbegrenzt. Consumer beobachtet budgetExceeded bei jedem einzeln unzureichenden Cap und cancelled bei Abbruch. Query-Exception propagiert.
5. **Ownership/Lifetime?** Query ist während des Aufrufs geborgt. Sources und alte Ergebnisse bleiben bestehen; kein Result enthält einen Teilsatz.
6. **Ressourcen/Topologie?** Explizite dynamische Payload ist begrenzt, RSS/Allocatoroverhead/Stack/Metadaten und alte Ergebnisse nicht. Cancellation ist kooperativ; der Provider ist nicht mitten im Einzelaufruf unterbrechbar. Keine Messung einer harten Prozessspeicherobergrenze durchgeführt.

### Maskenextraktion

1. **Was?** `tryMaskContoursOwned` extrahiert exakte geschlossene Pixelzellränder aller verfügbaren Nonzero-Zellen, synthetisches Label 1.
2. **Eingaben/Einheiten/Rollen?** Byte-View, vollständige ROI, explizite MaskInput-Planes und optional externe einplanige, sourcegroße Byte-Availability. Zweite Plane/Alpha wird nicht automatisch als Availability interpretiert; zero ist gültiger Hintergrund.
3. **Ergebnis/Koordinaten?** Halbpixelränder mit wiederholtem Abschluss; Vordergrund rechts, Außenschale positive und Loch negative Fläche. Der Consumer prüft die versetzte 4×4-Annulus-ROI mit Zellfläche 12 und Randlänge 24.
4. **Fehler/.init/Missing?** Missing wird ausgeschlossen; `touchesUnavailable` bleibt unterscheidbar. Erfolgreich leer ist gültig. Resultstatus und Exceptions sind getrennt; R1 ergänzt fehlende konkrete Fehlerzuordnung.
5. **Ownership/Lifetime?** Input muss während des synchronen Aufrufs stabil bleiben; Ausgabe besitzt immutable Daten ohne fortbestehenden Inputborrow.
6. **Ressourcen/Topologie?** Vollständige ROI ist die Domain, am Rand schließen Ringe. Vierverbundene Innenbereiche, achtverbundene Ausschlüsse, mögliche Vertexkontakte/weak rings; keine allgemeine Simple-Polygon-Zusage. Pixel-/Edgearbeit plus mögliche O(paths*edges)-Hierarchie; Caps/Query gelten.

### Labelextraktion

1. **Was?** `tryLabelContoursOwned` extrahiert Zellränder je positiver uint-ID und behält deren Label.
2. **Eingaben/Einheiten/Rollen?** uint-View, gewählte Plane, vollständige ROI, optionale sourcegroße Availability; null ist Hintergrund, nicht Missing.
3. **Ergebnis/Koordinaten?** Zellkoordinaten und Metriken wie Maske. Geteilte Labelgrenze erscheint gegenläufig doppelt. Im Consumer hat Label 11 ein Loch, das von Label 29 gefüllt ist; die Hierarchie von 29 bleibt eigenständig.
4. **Fehler/.init/Missing?** Verweist auf Maskenregeln; kein Teilergebnis, Fehlerdetails siehe R1. Verfügbarkeit ist unabhängig vom Labelwert.
5. **Ownership/Lifetime?** Source bleibt unverändert; Ausgabe lebt unabhängig von Sourceowner/Result.
6. **Ressourcen/Topologie?** Parent gehört nur zum gleichen Label; fremde Labels dürfen Löcher besetzen. Zelltopologie und globale ROI-/Ressourcengrenzen gelten wie für Masken, keine labelübergreifende Polygonvalidität.

### Isolinienextraktion

1. **Was?** `tryIsolinesOwned` erzeugt gerichtete Marching-Squares-Polylinien eines endlichen Levels.
2. **Eingaben/Einheiten/Rollen?** ubyte/ushort/float/double; ThresholdInput wählt raw/normalized Plane oder deklarierte straight-linear/sRGB-Luminanz. Keine automatische Alpha-/Farbinferenz. Level nutzt diese Messwerte, Missing-Policy ist explizit.
3. **Ergebnis/Koordinaten?** Linear interpolierte Zentrenkanten in Source-View-Pixeln, hoch rechts; offene oder geschlossene Pfade, Label 1, keine Parenthierarchie. Der Consumer prüft eine vertikale offene Linie in versetzter ROI für alle vier Typen, zusätzlich normalisierte Bytes und beide RGB-Luminanzsignale.
4. **Fehler/.init/Missing?** Exclude lässt ganze betroffene Vier-Ecken-Zellen weg; reject scheitert. NaN und eine einzeilige reject-Domain wurden geprüft. Ein konstanter Gleichheitsbereich liefert in beiden Vergleichsmodi keinen Pfad. Missing-Endpunktflag geprüft; Fehlercodes siehe R1.
5. **Ownership/Lifetime?** Source während des Calls stabil und unverändert, Ausgabe unabhängig retained. Keine fortbestehenden Pixelborrows.
6. **Ressourcen/Topologie?** Keine bilineare gekrümmte Levelmenge, keine erfundene Polygonhierarchie. Exakte Gleichheitsknoten und mehrdeutige Knoten haben dokumentierte Graphregeln; Approximation in binary64, keine globale Epsilon-Validierung. Lineare Grapharbeit, kooperative Checks, explizite Caps. Keine vollständige Gleichheits-/Sattelvollabnahme.

### Optionale geo-Adaptation

1. **Was?** `trySimplifyContoursOwned` reduziert Source-Vertices mittels veröffentlichtem geo-d Douglas–Peucker und validiert geschlossene Einzelringe.
2. **Eingaben/Einheiten/Rollen?** Gültiger extrahierter Satz, endliche nichtnegative Pixeltoleranz, neue Limits; imagery-d-Subkonfiguration geometry. Keine Georeferenzierung/CRS-Transformation.
3. **Ergebnis/Koordinaten?** Immutable vereinfachter Satz, Source-Koordinaten, Vertexteilmenge, Closure/Endpunkte und Source-Metriken bleiben; aktuelle Metriken neu. Geprüft: zwei Rechteckringe mit weniger Vertices, Originalwerte/Label/Parent behalten.
4. **Fehler/.init/Missing?** no-io liefert invalidParameter, Geometry-Consumer verlangt Erfolg. `.init`, negative Toleranz und erneute Vereinfachung werden abgewiesen. Degenerierte oder umgedrehte geschlossene Reduktionen fallen laut Dokumentation auf das Original zurück; dieser Fallback wurde nicht gezielt ausgelöst.
5. **Ownership/Lifetime?** Neue Ausgabe unabhängig immutable; Original bleibt unverändert; Kopien teilen ihren jeweils retained Speicher.
6. **Ressourcen/Topologie?** Staging/Providerworkspace explizit budgetiert, Worst Case quadratisch pro Pfad, Cancellation zwischen Provideraufrufen. Einzelring-valid bedeutet keine Loch-/Label-/Gesamtpolygonvalidität; positive Toleranz darf Beziehungen ändern. R2 betrifft den erfolgreichen Lesepfad, nicht einen festgestellten Funktionsdefekt.

## Prüfung des eigenen Consumers mit DMD und LDC

Retained Programm: `../../tests/documentation_review/contours/source/app.d` (SHA-256 `11bb4499eb4da3e1935f8a258ddcb5a30954c5e5e6e43315a9d178d0dfadc6a6`). DUB-Rezept: `../../tests/documentation_review/contours/dub.json`. imagery-d ist dort eine echte Path-Abhängigkeit nach `/home/alexander/Dokumente/ChatGPT/imagery-ordered-contours`; Source wurde weder kopiert noch umgeschrieben. Das Programm benutzt öffentliche Direktimports, keine Package-/Private-Symbole.

| Compiler | Frontend | imagery-d-Konfiguration | Build / Run | Ausgeführte eigene Checks |
| --- | --- | --- | --- | --- |
| DMD 2.111.0 | 2.111 | no-io | PASS / Exit 0 | 103 |
| LDC 1.43.0, LLVM 22.1.8 | 2.113 | no-io | PASS / Exit 0 | 103 |
| DMD 2.111.0 | 2.111 | geometry | PASS / Exit 0 | 123 |
| LDC 1.43.0, LLVM 22.1.8 | 2.113 | geometry | PASS / Exit 0 | 123 |

DUB 1.40.0, Linux x86_64. Exakte Compilerpfade: `/home/alexander/dlang/dmd-2.111.0/linux/bin64/dmd` und `/home/alexander/dlang/ldc-1.43.0/bin/ldc2`. Das systemweite `ldc2` wäre 1.42.0 gewesen und wurde ausdrücklich nicht für die Matrix verwendet. Debugflags und aktive Assertions sind in Compilerzeilen belegt, ohne Release-/Noboundsflags. `ImageryGeometry` ist nur in den Geometry-Zellen gesetzt; `imageio_io` ist in keiner Zelle aktiv. LDC meldet Deprecations aus mir-core (`LLVM_version`); Builds und Ausführungen bestehen dennoch. Keine neue Toolchainbehauptung aus diesen Meldungen abgeleitet.

Die Checks umfassen Defaults/NaN, immutable Retention nach Owner-/Result-Lebensende und GC, Zell-/Label-Hierarchie in versetzter ROI, Closure, Flags und Payloadzählung, explizite interne/externe Availability, alle vier knappen Caps, frühzeitige Cancellation und Query-Exception, vier Skalar-Datentypen, normalisierte Messwerte, beide RGB-Luminanzdeklarationen, Missing-exclude/reject, beide Connectivity-/Comparison-Auswahlen sowie Adapteraktivierung, Vertexreduktion, Source-Metriken und erneute Vereinfachungsablehnung. Die Zellfläche und Randlänge wurden aus der selbst gewählten Fixture abgezählt; Rampenkoordinaten ergeben sich direkt aus der linearen Eingabe. Dies sind überschaubare unabhängige Oracles, kein großes Referenzkorpus.

Die eigenen Erwartungen bestanden beim ersten ausgeführten Consumerlauf; es war keine API-Anpassung oder Toleranzlockerung nötig. Die Vorbereitungsrunde musste zusätzliche vorhandene Pakete in das private DUB_HOME kopieren, weil DUB bei der Auflösung auch Abhängigkeiten inaktiver Paketkonfigurationen berücksichtigt. Das war ein Isolations-/Resolverproblem vor der Kompilierung, kein Konturfehler. Es wurden keine Pakete aus dem Netz bezogen.

Reproduktion im retained Projekt, sofern Source und Compiler weiter verfügbar sind:

```bash
cd /tmp/imagery-contours-reader
python3 run-matrix.py
```

Der Runner baut die vier Kombinationen nacheinander. Allgemeine Buildform:

```bash
DUB_HOME=/tmp/imagery-contours-reader/dub-home \
  dub build --config=no-io \
  --compiler=/home/alexander/dlang/dmd-2.111.0/linux/bin64/dmd \
  --build=debug --combined --skip-registry=all --verbose
./imagery-contours-reader
```

Der Runner entfernt geerbte DFLAGS. Das private DUB_HOME enthält eigenständige Kopien der benötigten veröffentlichten Paketquellen aus dem vorhandenen lokalen Cache. `--combined` schreibt den kombinierten Build in dieses private Cacheverzeichnis. Es gab keinen DDox-Aufruf und keinen Build im globalen DUB-Cache oder im gemeinsamen Source. imagery-ds no-io/geometry-Abhängigkeiten wurden mit raster-d 0.5.5, color-d 0.4.0, error-d 0.4.2, geo-d 3.0.0 (nur geometry), euclid-core-d 0.1.2 sowie mir-algorithm 3.22.5 / mir-core 1.7.4 aufgelöst. Die vollständige Selection liegt im Projekt.

## Belege, Retention und Grenzen

Alle Belege bleiben in `../../tests/documentation_review/contours/evidence/`: vier Buildlogs, vier Runlogs, vier Compiler-spezifisch benannte Consumer-Binaries, `matrix.json` mit exakten Befehlen/Exitcodes, Versionausgaben, Anfangs-/Endmanifest, Revisionsidentität und Git-Statusaufnahmen sowie Textauszüge aller gelesenen Referenzseiten. Der Runner und der eigene Source bleiben ebenfalls liegen. `/tmp` ist Retention am angeforderten Ort, kein dauerhaftes Releasearchiv.

Die Referenz ist für typische Consumeraufgaben brauchbar; besonders hilfreich sind Source-View-Koordinaten, digitale statt OGC-Topologie, die Unterscheidung von `.init` und gültig leer, immutable Ownership sowie die ausdrücklichen Grenzen der Vereinfachung und des RSS-Budgets. Als bewusst vermiedene Fehlannahmen wurden ROI-lokaler Nullursprung, Label null als Missing, implizites Alpha, Nullcaps als unbegrenzt und `ContourValidity.valid` als Gesamtpolygonzertifikat geprüft beziehungsweise durch den Text ausgeschlossen. Dies sind keine behaupteten Implementierungsdefekte.

Nicht geleistet: numerische Vollabnahme, breiter Differential-/Oraclelauf, Exhaustion von Gleichheitsknoten, geschlossenen Isolinien und sämtlichen Sätteln, große/degenerierte/weak-ring Topologien, maximal große/strided Raster, adversariale Labelhierarchien, sehr große Toleranzen/Fallbackvalidierung, jede Failure-Priorität, Allocation-failure-Injektion, spätes Cancellation-Timing, Race-/Threadtests, harte RSS-/Laufzeitobergrenzen, DIP1000-/Compile-negative-Matrix, Releaseoptimierung, Standardkonfiguration oder Paketarchivprüfung. Separat vorhandene Autor- oder Kernreview-Ergebnisse erweitern diese eigene Evidenz nicht. Künftige Ddoc-/Guide-Korrekturen sind durch diesen Bericht nicht automatisch nachgeprüft.


## Gezielte Nachprüfung der drei Dokumentationskorrekturen – 2026-12-07

**Exakter Commit: `374a10ddeb418c002b08981a957429845e409ba7`** – `docs(contours): resolve reader error, configuration and coordinate findings` (Parent `d542f063bc7aa147b3a96f8aed21a59ed2546702`). **R1, R2 und R3 sind gezielt nachgeprüft und erledigt.** Die ursprünglichen Befunde und Compilerergebnisse oben bleiben als historische Evidenz ihres damaligen Stands erhalten.

### R1: Fehlercodes und fehlende Fehlerpriorität – bestätigt

Die aktualisierte Maskenreferenz ordnet Source-/ROI-/Plane-/Availabilityfehler sowie `budgetExceeded`, `cancelled` und `sampleFailure` konkret zu. Label verweist ausdrücklich auf diese konkreten Regeln einschließlich `invalidChannels` für die Plane. Die Isolinienreferenz nennt `invalidParameter` für Messung/Optionen/Level und `invalidSample` bei Missing-reject; gemeinsame Source-/ROI-/Availability-/Limit-/Abbruch-/Lesefehler verweist sie auf die Maskenfamilie. Die Adapterreferenz ergänzt ihre eigenen Fehlerzuordnungen. Der neue Guideabschnitt „Handle errors“ fasst diese Regeln zusammen. Eine Priorität gleichzeitig ungültiger Bedingungen wird ausdrücklich nicht versprochen; Allocation-/Query-Exceptions bleiben von Resultfehlern getrennt. Damit ist die im ursprünglichen R1 benannte Consumer-Verzweigung dokumentiert.

### R2: Erfolgsbeispiel und abhängige DUB-Konfiguration – bestätigt

Auf der aktualisierten Adapter-HTML-Seite steht nun vor dem Negativbeispiel ein ausdrücklicher Link „successful extraction and simplification example“ nach `../contours/ContourSet.html`. Das relative Ziel wurde aufgelöst, seine Existenz und das dort tatsächlich gerenderte Extraktions-/Adapterbeispiel mit positiven Limits und Erfolgszweig wurden geprüft. Zusätzlich nennt die Adapterseite `"subConfigurations": {"imagery-d": "geometry"}` und erklärt die Abgrenzung zur eigenen Consumer-Konfiguration.

Der Guide enthält ein vollständiges JSON-Consumerrezept mit imagery-d-Path-Abhängigkeit und genau dieser Subkonfiguration. Das JSON wurde erfolgreich geparst. Der Guide verlangt im aktivierten Consumer ausdrücklich `adapted.hasValue`, sodass der portable Disabled-Zweig keinen fehlgeschlagenen Geometry-Erfolg verdeckt. Damit ist der erfolgreiche Lesepfad erreichbar; die Beibehaltung des kleinen Negativbeispiels ist kein offener Befund.

### R3: ROI-Endpunkte und invalidRegion – bestätigt

Alle drei Extraktions-HTML-Seiten nennen bei `roi` ausdrücklich `x+width` und `y+height`, jeweils höchstens `2^24`. Der Guide nennt dieselben Grenzen als one-past endpoints `roi.x + roi.width` und `roi.y + roi.height`, erläutert den unzulässigen großen absoluten Offset und nennt `invalidRegion`. Er unterscheidet nun ausdrücklich die begrenzte ROI vom gegebenenfalls größeren vollständigen Source. Die gemeinsame Maskenfehlerregel enthält die Endpunktgrenze; Label/Isolinien verweisen für ROI-Fehler darauf. Damit ist die ursprüngliche Mehrdeutigkeit beseitigt.

### Umfang, Belege und unveränderte Grenzen der Nachprüfung

Gelesen wurden der vollständige Commitdiff der drei geänderten Dateien, die aktualisierten Guideabschnitte sowie die vorhandenen gerenderten Seiten `tryMaskContoursOwned`, `tryLabelContoursOwned`, `tryIsolinesOwned`, `trySimplifyContoursOwned` und das verlinkte `ContourSet`-Erfolgsbeispiel. Die HTML-Seiten lagen bereits mit den neuen Inhalten vor (Dateizeiten 2026-12-07 21:52:13 UTC). Es wurde kein eigener DDox-Build gestartet und keine Aussage über den Abschluss oder Gesamterfolg der fremden Buildpipeline abgeleitet. Quelltexte und Guide stimmen bytegenau mit dem genannten Commit überein.

Die beiden D-Quelldiffs ändern ausschließlich Ddoc-Blöcke; nach Entfernung dieser Blöcke sind die Dateien gegenüber dem Parent bytegleich. Funktionskörper und Signaturen sind somit im geprüften Commit unverändert. Wie angefordert wurden keine numerischen Retests oder weiteren Compiler-/Archivsuiten ausgeführt. Die bisherigen vier Consumerläufe bleiben Evidenz des unveränderten Funktionskerns; diese Nachprüfung erweitert sie ausschließlich um die drei Dokumentationskorrekturen. Sie ist weiterhin keine numerische Vollabnahme.

Neue Belege bleiben separat unter `../../tests/documentation_review/contours/evidence/followup-374a10ddeb41/`: gelesene HTML-Hauptinhalte, HTML-Hashes/Linkprüfung in `html-status.json` und Revisions-/Prüfangaben in `verification.json`. Der ursprüngliche Consumer, seine Matrix und seine ursprünglichen Manifeste bleiben erhalten. Geändert wurden nur dieser Berichtsanhang und neue `/tmp`-Belege; gemeinsamer Source und Originalcheckout wurden nicht verändert.

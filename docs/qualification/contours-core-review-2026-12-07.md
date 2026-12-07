# Unabhängiger Kernreview: geordnete Bildkonturen

Stand: 2026-12-07. Arbeitskopie `/home/alexander/Dokumente/ChatGPT/imagery-ordered-contours`, Git-HEAD `6718fea3879321d8963aeb56430080e6ac8816e9` **plus laufende, uncommittete Änderungen**. Der Review bezieht sich deshalb auf unten bezeichnete Dateisnapshots, nicht allein auf diesen Commit.

**Ergebnis: keine weiteren offenen, belegten Numerik-/Topologie-, Budget-, Cancel- oder Ownership-Fehler im geprüften Stand.** Zwei im Review unabhängig reproduzierte Gleichheitsfälle sind im laufenden Implementierungsstand bereits behoben und gezielt nachgeprüft. Insbesondere wird die inzwischen auch von den Referenztests gefundene Nullbyte-Division ausdrücklich **nicht als offener Fund** dupliziert. Das Ergebnis ist keine vollständige Korrektheits- oder Freigabezertifizierung.

## Prüfstand und reproduzierbare Evidenz

Schreibgeschützte Inspektion von `AGENTS.md`, einschlägigem Workspace-Kontext, ADR 0037, `source/imagery/contours.d`, verwendeten Measurement-/Hypot-Helfern und anschließend dem optionalen `source/imagery/contour_geometry.d`. Eigene kleine Programme verwenden öffentliche Imports und eigene Rasterfixtures; der CLI-/Skimage-Referenztreiber des Implementierers wurde weder übernommen noch ausgeführt.

Alle eigenen Dateien, Quellkopien, Programme und Logs liegen unter [contours-core-review-evidence](../../tests/contours/review). Insbesondere:

- [probe.d](../../tests/contours/review/probe.d): vollständige kleine Masken-/Isolinienkorpora und geometrische Invarianten.
- [contracts.d](../../tests/contours/review/contracts.d): Labelkorpus, exakte Budgetgrenzen, Abbruchzeitpunkte und Ownership.
- [edge-cases.d](../../tests/contours/review/edge-cases.d): Verschachtelung, Verfügbarkeit, numerische Randfälle und ROI-Koordinaten.
- [geometry.d](../../tests/contours/review/geometry.d): optionaler Adapter, Budgets, Abbruch, Rückfall und Ownership.
- [resolved.d](../../tests/contours/review/resolved.d): strikte/inklusive Punktdegeneration und wieder geschlossener Gleichheitsring.
- [build.py](../../tests/contours/review/build.py), [verify-reviewed.py](../../tests/contours/review/verify-reviewed.py): vollständige Compiler-/Importargumente und Wiederholung der abschließenden Prüfungen.

Abschließend verwendeter Kernsnapshot: [source-reviewed/imagery/contours.d](../../tests/contours/review/source-reviewed/imagery/contours.d), SHA-256 `0f9df31ff07f8c3e2ff05ceb18f5b0643cc123282bdc4e4eb229938dae3cba1c`. Dieser entsprach beim letzten Hashvergleich exakt der Arbeitskopie; enthalten sind Nullbyte-Korrektur, eindeutige Gleichheitsknoten-Verbindung und Drei-Punkte-Untergrenze.

Ausgeführter Adaptersnapshot: [source-reviewed/imagery/contour_geometry.d](../../tests/contours/review/source-reviewed/imagery/contour_geometry.d), SHA-256 `d8c6c3fed3dbad00d4a47ecc98e68d059d01aba71f51a6bb88e1ffcf6865bcf7`. Die danach hinzugekommene dokumentierte unittest-Prüfung wurde als Diff gelesen: ausschließlich angehängter Test, keine Änderung des Funktionskörpers. Die neuere Datei hat SHA-256 `27ae37048ee4f60492053358276a755199c0a118e34ebe2c3643fae04d723231` und ist separat als `contour_geometry-current.d` gesichert. Diese angehängte unittest wurde hier nicht ausgeführt.

Die vollständigen Manifeste und frühere Zustände sind erhalten: `source-sha256.json`, `source-followup-sha256.json`, `source-final-sha256.json`, `source-reviewed-sha256.json`. Die Bezeichnungen sind zeitliche Snapshots; für die abschließenden Logs ist ausschließlich `source-reviewed` maßgeblich.

## Bereits behobene Reproduktionen — keine offenen Findings

### Vollständig kollabierte Isolinie: frühere Division durch null

Minimaler öffentlicher Fall: 2×2-Raster vom Typ `double`, zeilenweise `[0, 1, 1, 1]`, rohe Measurement-Einheiten, Level 0, striktes `greater`, vierverbundene hohe Seite, großzügige `ContourLimits`.

Im ursprünglichen Snapshot `source/imagery/contours.d` mit SHA-256 `14ff77d8856840296ec2cd2da8e8a2f0d116364fdd4a7d08130660c86e1b500d` erzeugte der Graph eine nur punktförmige Kurve. Nach deren Weglassen blieben null Ergebnisbytes. Der Aufruf `contourBytes(work,1,bytes)` an damaliger Zeile 487 erreichte `size_t.max/item` mit `item==0` an Zeile 137. DMD 2.111.0 und LDC 1.43.0 endeten mit `SIGFPE`; der Debugger zeigte `contourBytes → tryIsolinesOwned → scalarChecks`.

Historischer Repro: [repro-zero-output.d](../../tests/contours/review/repro-zero-output.d); ursprüngliche Logs `repro-zero-dmd.log` und `repro-zero-ldc.log`. Die vollständige ursprüngliche Quelle bleibt im Unterverzeichnis `source/` erhalten und kann mit demselben Buildskript reproduziert werden.

**Nachprüfung:** Der aktuelle `item==0`-Frührücksprung in [contourBytes](../../tests/contours/review/source-reviewed/imagery/contours.d:180) ist enthalten. Der strikte obige Fall und der inklusive Gegenfall `[0,-1,-1,-1]` liefern auf beiden Compilern einen gültigen leeren `ContourSet`. Sie sind in `resolved.d` tatsächlich mit Ergebnisprüfungen ausgeführt. Die vom Implementierer erwähnte permanente Regression wurde nicht als eigene Evidenz ausgegeben.

### Gleichheitsknoten am Domainrand: früher fälschlich offene Kurve

Eigenständiger kleiner Fall, 3×3 `double`, roh, Level 0, `greater`, hohe Vierer-Konnektivität:

```text
 1  1  1
 1 -1  1
 1  0  1
```

Vor der Gleichheitsknoten-Verbindung lieferte die API diese Punkte:

```text
(1,2), (1.5,1), (1,0.5), (0.5,1), (1,2)
```

Obwohl die vier Segmente geschlossen waren und ihre direkte orientierte Fläche −0,75 betrug, war der Deskriptor `closed=false`, `hole=false`, `signedArea=sourceSignedArea=0`. Zwei verschiedene Kanten-IDs repräsentierten denselben Endpunkt `(1,2)`. Dies ist keine Toleranzfrage: alle beteiligten Koordinaten und die Fläche sind hier exakt binär darstellbar.

Repro: [repro-boundary-equality.d](../../tests/contours/review/repro-boundary-equality.d). Logs `repro-boundary-dmd.log` und `repro-boundary-ldc.log` belegen den Zwischenstand `source-followup` auf beiden Compilern.

**Nachprüfung:** Die bereits vom Implementierer hinzugefügte Wiederverwendung von `slots` verbindet eindeutige offene Ankunft/Abfahrt am selben Gitterknoten, [aktueller Block ab Zeile 528](../../tests/contours/review/source-reviewed/imagery/contours.d:528). Der Fall liefert jetzt `closed=true`, `hole=true`, `signedArea=sourceSignedArea=-0.75`, fünf gespeicherte Punkte und einen kanonischen Anfang. `resolved.d` prüft dies auf beiden Compilern. Mehrdeutige Kontakte bleiben entsprechend der ausdrücklich gewählten Regel getrennt. Auch dieser Fall ist somit **erledigt, nicht offen**.

## Unabhängige Numerik- und Topologieprüfungen

| Eigene Prüfung | Umfang je Compiler | Beobachtung |
| --- | --- | --- |
| Binärmasken | alle 512 möglichen 3×3-Masken | Erfolgreiche Extraktion; exakte Gesamtfläche und Summe der Umfänge gegen direkte Zellzählung/Nachbarschaftszählung; geschlossene Einheitskanten, wiederholte Schlusspunkte und Flächenvorzeichen konsistent |
| Labels | alle 19.683 möglichen 3×3-Belegungen mit Labels 0/1/2 | Pro positivem Label exakte Fläche und Umfang; vorhandene Parent-Verweise bleiben beim selben Label und gehen zu größerem Flächenbetrag |
| Skalare Isolinien | alle 19.683 Belegungen aus −1/0/1, je beide Vergleichs- und Konnektivitätsvarianten: 78.732 Aufrufe | Keine unerwarteten Result-Fehler; endliche Koordinaten im Domain, keine unmittelbar identischen Nachbarpunkte; keine ausgegebenen geschlossenen Pfade mit weniger als drei verschiedenen Punkten beobachtet |
| Verschachtelung | vier Ringe auf 7×7 | Flächen 49, −25, 9, −1; exakt die erwartete Parent-Kette |
| Numerische Randfälle | sieben analytische Rampen | Gegenläufige `double.max`, `double.min_normal`, kleinste Subnormalzahl und entsprechende Zwischenlevel: erwartete Schnitt-x-Werte 0,25/0,5/0,75, endliche Koordinaten und Länge 1 |
| Weitere Randfälle | konkrete kleine Fixtures | ROI-Offset bleibt in Source-Koordinaten; Verfügbarkeitsloch unterscheidet Domain- und Unknown-Kontakt; NaN bewirkt leere Exklusion bzw. `invalidSample` bei Reject |

Die Isolinienprüfung meldet auch nicht unmittelbar benachbarte Punktwiederholungen. Diese wurden **nicht pauschal als Fehler gewertet**: Gleichheits-/Mehrfachkontakte und nicht einfache Pfade sind hier möglich; Extraktion behauptet keine allgemeine Ringvalidität. Das Korpus ist ein Invariantencheck, keine unabhängige Referenzlösung sämtlicher Pfadtopologien.

## Budgetprüfung

Quellseitig stimmen die expliziten dynamischen Arrays mit der Zulassung überein: Zellkonturen verwenden `21*n` plus Edge-/Next-/Seen-Payload und Ergebnisstaging; Isolinien `17*n` plus 26 Bytes je Graphknoten und Ergebnisstaging. Die zusätzliche Gleichheits-Verbindung verwendet bestehende Slots erneut. Immutable Ergebnisarrays werden getrennt gegen das Ergebnisbudget zugelassen; alte Source-/Ergebnisdaten gehören nicht zum neuen Arbeitspayload.

Konkrete Grenzfälle auf beiden Compilern, `ContourVertex.sizeof=16`, `ContourPath.sizeof=104`:

| Fall | Exakte Ergebnisbytes | Zugelassene Arbeitsbytes | Ergebnis |
| --- | --- | --- | --- |
| Ein einzelnes Vordergrundpixel | 184 | 273 | Exakte Grenze erfolgreich; jeweils ein Byte weniger Ergebnis/Arbeit sowie ein Vertex/Pfad weniger werden mit `budgetExceeded` abgelehnt |
| Eine 2×2-Rampe, eine offene Linie | 136 | 256 | Dieselben vier Grenzprüfungen erfolgreich |
| geo-Adapter, 3×3-Ring mit Loch, Toleranz 0 | 368 | 1.000 | Dieselben vier Grenzprüfungen erfolgreich |

Die Budgetzahlen betreffen explizite Payloads, nicht RSS oder tatsächliche GC-Blockgrößen. Eine Heap-Instrumentierung zur Erfassung aller Allocator-Aufrufe wurde nicht vorgenommen.

## Cancel- und Ownership-Prüfung

Bei einer Maske mit Loch wurden alle 24 tatsächlich aufgerufenen Cancellation-Punkte einzeln aktiviert; bei der skalaren Rampe alle 13. Jeder Fall liefert `cancelled` statt eines Teilergebnisses. Exceptions aus dem Query propagieren in beiden Kernfamilien. Für den Adapter wurden alle vier Query-Zeitpunkte desselben kleinen Ring-/Loch-Falls analog geprüft.

Immutable Sets bzw. ihre öffentlich zurückgegebenen Vertex-/Pfadslices wurden unabhängig gehalten, Source-Leases und Result-Variablen zurückgesetzt und anschließend `GC.collect()` ausgeführt. Die erwarteten Daten blieben für Masken, skalare Kurven und vereinfachte Geometrie lesbar und unverändert. Damit wurde ein konkreter Source-/Result-Lebensdauerfall geprüft, kein allgemeiner Lifetime-Beweis erbracht.

## Optionaler geo-Adapter

Zusätzlich zur obigen Budgetprüfung wurde der Funktionskörper gelesen und mit den verwendeten veröffentlichten geo-d-Signaturen abgeglichen. Die volle Output-Stagingkapazität, zwei konvertierte Maximalpfadpuffer und `douglasPeuckerWorkspaceSize(longest)` werden zugelassen. Die benutzten Providerfunktionen deklarieren `@nogc`; die allgemeine, dynamisch arbeitende Polygonvalidierung wird nicht aufgerufen. Ergebnis-/Parent-Provenienz und immutable Kopie sind getrennt erkennbar.

Eigene kleine Ausführungen auf beiden Compilern bestätigen Toleranz-0-Metriken/Validität der zwei Ringe, Rückfall auf Originalgeometrie bei sehr großer Toleranz, erfolgreiches leeres Ergebnis mit Nullbudgets sowie gehaltene Ergebnisslices nach Reset und GC. Keine zusätzliche versteckte dynamische Arbeitsstruktur wurde im gelesenen Funktionskörper gefunden. Abbruch innerhalb eines einzelnen geo-d-Aufrufs wird ausdrücklich nicht versprochen und wurde nicht verlangt.

## Compiler, Befehle und Grenzen

Die zehn abschließenden Programm-/Compiler-Kombinationen gegen `source-reviewed` wurden jeweils vollständig kompiliert und ausgeführt; alle Logs enden mit `COMPILE_EXIT: 0` und `RUN_EXIT: 0`.

```sh
cd ../../tests/contours/review
python3 verify-reviewed.py /usr/bin/dmd dmd2111
python3 verify-reviewed.py /home/alexander/dlang/ldc-1.43.0/bin/ldc2 ldc143
```

DMD: 2.111.0. LDC: 1.43.0, Frontend 2.113.0, LLVM 22.1.8. Builds mit `-i -allinst`, normalen Assertions und Bounds Checks, ohne zusätzliche Optimierungsflags. Der Adapter wird explizit mit `ImageryGeometry` aktiviert. Lokale Registryquellen: raster-d 0.5.5, color-d 0.4.0, error-d 0.4.2, mir-algorithm 3.22.5, mir-core 1.7.4; für den Adapter geo-d 3.0.0 und euclid-core-d 0.1.2. LDC meldet die bekannten upstream `LLVM_version`-Deprecations aus mir-core; keine Buildfehler.

Nicht abgedeckt: vollständige Compiler-/Release-/DIP1000-/Architekturmatrix, 32-Bit-Arithmetik, sehr große Domains oder Allocator-OOM, beliebige Layouts, alle Missing-/Mehrfachkontaktkombinationen, vollständiger geometrischer Topologieoracle, allgemeine Toleranzfehler-/Performancequalifikation oder Heap-Profiling. Die vollständigen kleinen Kernkorpora verwenden `ubyte`, `uint` und `double`; `float`/`ushort` und Luminanz-Measurements wurden hier nicht als eigene Matrix qualifiziert. Cancellation prüft kooperatives Verhalten an vorhandenen Query-Stellen, keine Echtzeitlatenz.

Die vom Implementierer gemeldeten 1.476 Skimagefälle und 2.600 geo-Kontrollen einschließlich zwölf ungültiger Ringe bleiben dessen getrennte Evidenz. Ich habe sie weder erneut ausgeführt noch unabhängig zertifiziert. Der neue Guide und die Ddoc-Beispiele waren nicht Gegenstand einer separaten Dokumentationsabnahme.

Keine Sourceänderungen in der Arbeitskopie, keine DDox-/DUB-Builds, keine Shared-Package-Mutationen, keine externen Writes, keine Agentendelegation. Sämtliche eigenen Buildausgaben gehen nach `/tmp`; Veränderungen im Arbeitsverzeichnis während des Reviews stammen aus der parallel laufenden Implementierung. Sourceidentität und reproduzierbare Fälle sind deshalb anhand der gesicherten Snapshots und Hashes angegeben.

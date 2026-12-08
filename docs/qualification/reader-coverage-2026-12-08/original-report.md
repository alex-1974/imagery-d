# #220 – begrenzter Abschlussaudit der Readercoverage

**Ergebnis: Der aktuelle qualitative Review kann im familienbezogenen Umfang abgeschlossen werden. Alle 20 in #220 ausdrücklich genannten Tier-1-/Tier-2-Familien sind zugeordnet; nach gezielter Ergänzung bleibt keine konkrete Readercoverage-Lücke offen.** Keine Aussage über eine individuelle Vollprüfung von 1801 Deklarationen, Algorithmuskorrektheit, CI-Abschluss, Merge oder V1-Releasefreigabe.

Stand: 2026-12-08, Arbeitsbaum `/home/alexander/Dokumente/ChatGPT/imagery-marker-watershed`, unverändert beobachteter HEAD **`f653d8903a3b2428653c071f964307195b2d13cf`**. [Issue #220](https://github.com/alex-1974/imagery-d/issues/220) samt leerer Kommentarliste wurde über den GitHub-Connector gelesen und unter `/tmp/imagery-220-reader-coverage-evidence/issue-220.json` festgehalten. Kein GitHub-Schreibzugriff.

## Grundlage und Bedeutung von „unabhängig“

Maßgeblich sind aktuelle DDOC-STYLE und die ausdrückliche Autorisierung unabhängiger Prüfagenten durch den Nutzer. Die Belege sind unabhängig beauftragte KI-Leser unter demselben Operator, **keine menschliche oder organisationsunabhängige Begutachtung**. Author-Audits, Rendererzählungen und numerische Kernreviews wurden nicht als Readerreview gezählt.

Tier 1/2 bezeichnet hier die Prioritätsliste im Issue, nicht die gleichnamigen Workspace-Verteilungsebenen. Historische Vorschläge im Issue für pauschales `try`/No-throw/Output-preserved-Verhalten oder ein blindes Wortverbot sind nicht die aktuelle Prüfnorm. Entscheidend sind konkrete Fehler-, `out`-/`ref`-, Ownership- und Lifetimeverträge; etwa „candidate“ kann ein sinnvoller Domänenbegriff sein.

Belegkürzel:

- **M:** [mature-families.md](/home/alexander/Dokumente/ChatGPT/imagery-marker-watershed/docs/qualification/reader-review-2026-12-07/mature-families.md), 49 explizite Familienchecklisten, jeweils Q1–Q6; historischer Findingsatz F1–F9 mit abschließendem Korrekturaddendum.
- **O:** [owned-families.txt](/home/alexander/Dokumente/ChatGPT/imagery-marker-watershed/docs/qualification/reader-review-2026-12-07/owned-families.txt), explizite Checks für neuere Resize-/Convolution-/Transform-/Threshold-Familien und Maskergänzung.
- **MT:** [mask-topology.txt](/home/alexander/Dokumente/ChatGPT/imagery-marker-watershed/docs/qualification/reader-review-2026-12-07/mask-topology.txt), M1–M5, keine zweite unabhängige Abdeckung allein durch Wiederholung in O.
- **C:** [Original-Fixbestätigung](/home/alexander/Dokumente/ChatGPT/imagery-marker-watershed/docs/qualification/reader-review-2026-12-07/original-fix-confirmation.txt) und [Residualbestätigung](/home/alexander/Dokumente/ChatGPT/imagery-marker-watershed/docs/qualification/reader-review-2026-12-07/residual-confirmation.txt); insbesondere selbstständige Transformbeispiele, Maskenlokalität und erfolgreicher gemeinsamer MaskInput-Consumer. [README](/home/alexander/Dokumente/ChatGPT/imagery-marker-watershed/docs/qualification/reader-review-2026-12-07/README.md) beschreibt Autorisierung, Integration und Grenzen.
- **D1–D4:** unten dokumentierte aktuelle Ergänzung dieses Abschlussaudits, keine rückwirkend dem früheren Leser zugeschriebene Prüfung.

## Zuordnung aller ausdrücklich genannten Tier-1-/Tier-2-Familien

„Abgedeckt“ bedeutet sechs Fragen auf Familienebene mit den jeweiligen dokumentierten Grenzen, nicht jede Überladung numerisch getestet.

| Tier | Symbolfamilie aus #220 | Unabhängiger Sechs-Fragen-Beleg | Stand |
| --- | --- | --- | --- |
| 1 | Source | M/R14, ausdrücklich verlinkt; D1 | abgedeckt |
| 1 | Sample | M/R14 zusammengefasst, früherer Coreconsumer; jetzt ausdrücklich D1 | abgedeckt |
| 1 | Value | M/R14, ausdrücklich verlinkt; D1 | abgedeckt |
| 1 | Feature | M/R14/R15 zusammengefasst; jetzt ausdrücklich D1 | abgedeckt |
| 1 | Provenance | M/R14 zusammengefasst, früherer Coreconsumer; jetzt ausdrücklich D1 | abgedeckt |
| 1 | describeFeature | M/R14 Descriptorfamilie; jetzt ausdrücklich D2 | abgedeckt |
| 1 | resolveFeaturePlan | M/R14 nur mittelbar; jetzt ausdrücklich D2 | abgedeckt |
| 1 | FeatureRequests | M/R19 | abgedeckt |
| 1 | Float32FeatureWorker | M/R20, ausdrücklich verlinkt; D4 | abgedeckt |
| 1 | FeaturePlanes32 | M/R20 über öffentliche Exportfamilie; jetzt ausdrücklich D4 | abgedeckt |
| 1 | runFeatureView | M/R14 nur als Enginefamilie; jetzt ausdrücklich D3 | abgedeckt |
| 1 | Engine.runPlanar | M/R14 und Source-Consumer; jetzt ausdrücklich D3 | abgedeckt |
| 2 | hessianLineResponse | M/R23 | abgedeckt |
| 2 | structureTensor | M/R22 | abgedeckt |
| 2 | CostPath | M/R25 | abgedeckt |
| 2 | LazyCostPath | M/R26 | abgedeckt |
| 2 | rgbIndices | M/R17 | abgedeckt |
| 2 | tryRegionQuality | M/R24 | abgedeckt |
| 2 | tryRgbHistogramMatchingLut | M/R21, ursprüngliches F1 gezielt geschlossen | abgedeckt |
| 2 | resampleFeatureSource | M/R18 | abgedeckt |

Die echte Restlücke lag in der **nachvollziehbaren namentlichen Zuordnung** einiger Tier-1-Unterfamilien: R14/R20 enthielten sechs Fragen für Engine-/Workergruppen, nannten aber nicht jeden Issuenamen explizit. Das wurde nicht durch einen automatischen Namensvergleich als vermeintlicher neuer Implementierungsdefekt behandelt, sondern durch eigenes Nachlesen und D1–D4 geschlossen.

## Ergänzende aktuelle Sechs-Fragen-Prüfung

Zwölf tatsächliche HTML-Symbolseiten wurden vollständig im Hauptinhalt gelesen: Source, Sample, Value, Feature, Provenance, describeFeature, resolveFeaturePlan, runFeatureView mit gerenderten Überladungen, Engine.runPlanar mit Überladungen, Float32FeatureWorker, FeaturePlanes32 und Float32FeatureWorker.tryEvaluate. Text und Hashes liegen unter `/tmp/imagery-220-reader-coverage-evidence/pages/` und im Eingangsmanifest. Keine Neuprüfung sämtlicher Feature-Enum-Descriptoren oder aller Worker-Settings.

### D1 – Source / Sample / Value / Feature / Provenance

1. **Task:** synchroner Bildprovider, valide Messwerte und nachvollziehbare analytische Resultate; Feature wählt Messungen statt Objektklassen.
2. **Inputs/Einheiten/Rollen:** scalar versus encoded RGB8 ist explizit; Source.unit, Pixelgrid, Band, Revision und opaque Level unterscheiden sich; Descriptor liefert Kanal-/Winkeleinheiten.
3. **Ergebnis/.init/Fehler:** Source.init unbenutzbar, Sample/Value.init invalid, Provenance.init kein Laufnachweis; numerische und Richtungsvalidität sind getrennt. Feature.init ist luminance.
4. **Ownership/Lifetime:** Providerbacking bleibt erhalten; Reads sind synchron, Engineoutputs im Callback geborgt. Kopierte Werte/Provenance können retained werden; Cacheidentität braucht stabile Revision.
5. **Numerik versus Interna:** Encoding, Revision und Gültigkeit sind sichtbare Consumerpflichten; kein internes Algorithmuswissen erforderlich.
6. **Import/Consumer:** eigener öffentlicher Import und neuer Source-/Value-/Provenance-Consumer bestehen auf beiden Compilern.

### D2 – describeFeature / resolveFeaturePlan

1. **Task:** Kanal-/Domänenbeschreibung und geordnete, duplikatfreie Abhängigkeiten abfragen.
2. **Inputs/Einheiten/Rollen:** Feature bzw. während des Calls gelesene Auswahl; Einheiten stehen in Descriptorchannels, Plan ist kein Threadscheduler.
3. **Ergebnis/.init/Fehler:** Descriptor beziehungsweise Featureliste; unbekanntes Feature und Abhängigkeitszyklus werfen laut Vertrag Exception, kein allgemeines Try-Statusschema.
4. **Ownership/Lifetime:** Anfrage wird nur synchron gelesen; Rückgabewerte können behalten werden. Keine No-allocation-/No-throw-Behauptung.
5. **Numerik versus Interna:** feste fachliche Abhängigkeiten und Einheiten sind verständlich von interner Ausführung getrennt.
6. **Import/Consumer:** Descriptorunit, doppelte Anfrage und unbekanntes Feature im eigenen Consumer geprüft; kein Zyklusinjizieren in interne Tabellen.

### D3 – runFeatureView / Engine.runPlanar

1. **Task:** mehrere Messungen gemeinsam beziehungsweise kompakte Float32-Planes tileweise liefern.
2. **Inputs/Einheiten/Rollen:** Source-Pixelregion, Featureauswahl, Edge 1..256, explizite Einstellungen; Engine wird wiederverwendet und verändert.
3. **Ergebnis/.init/Fehler:** synchrone Sinkcallbacks statt Ownerresult. Ungültige Anfragen werfen; Reader-/Sinkexceptions propagieren und bereits gelieferte Tiles bleiben geliefert. Planar trennt mathematische Ungültigkeit, Float32-Overflow und Richtungsvalidität.
4. **Ownership/Lifetime:** Callbackdaten kopieren, wenn sie behalten werden sollen; keine allgemeine Rollbackgarantie. Inputstabilität und Cacheidentity bleiben Consumerpflicht.
5. **Numerik versus Interna:** Doubleberechnung versus kompaktes Float32-Ergebnis ist klar; kein neuer Genauigkeitsnachweis aus dieser Lektüre.
6. **Import/Consumer:** beide öffentlichen Einstiege laufen; Sinkdaten werden tatsächlich kopiert und danach gelesen. Nur luminance als unkomplizierter Rollenbeleg, keine Kernelvollmatrix.

### D4 – Float32FeatureWorker / FeaturePlanes32

1. **Task:** serialen Worker vorbereiten, dann mit wiederverwendetem Speicher auswerten.
2. **Inputs/Einheiten/Rollen:** Float-/Doublefenster plus erforderliches Halo, core fensterlokal, optionale Bytevalidity; prepared Kapazitäten 1..256, unterstützte Feature-/Domänenwahl beschrieben.
3. **Ergebnis/.init/Fehler:** Worker.init unprepared, Planes.init leer. Fehlgeschlagene Auswertung setzt den `out`-Record zurück, erhält aber vorherige Workerbuffer; Resultfehler sind von mathematischer/Orientierungs-/Rangevalidität getrennt.
4. **Ownership/Lifetime:** Output bleibt vom Worker geborgt, nicht vom Rasterinput; bis erfolgreicher Folgeauswertung/Prepare nutzen oder kopieren. Keine Input-/Outputaliasierung, Worker nicht kopieren oder parallel benutzen.
5. **Numerik versus Interna:** Float32-Quantisierung, Overflow und masks sind Consumersemantik; Scratchdetails begründen Ressourcen, kein pauschales Wortverbot.
6. **Import/Consumer:** frischer withPlane-/tryEvaluate-Consumer prüft Erfolg und danach eine zu große core-Region: neuer Outrecord leer, vorheriger Bufferinhalt unverändert. Kein Compile-negative-Lifetimebeweis.

Der eigene [Consumer](/tmp/imagery-220-reader-coverage-consumer/source/app.d) besteht als Debug-DUB-Path-Consumer mit imagery-d/no-io auf **DMD 2.111.0 und LDC 1.43.0**, jeweils Build-/Runexit 0. Vollständige Befehle und Logs: `/tmp/imagery-220-reader-coverage-evidence/consumer-results.json`, `supplement-*-{build,run}.log`. Privates DUB_HOME, `--combined --skip-registry=all`, Assertions aktiv, kein `-de`, keine globalen Cacheänderungen. Source-SHA-256: `32c51610b68b8e2918883ea5aa3151a2f5617cca98dfd1195daa2bc2286d9e74`. Dies sind Consumervertragsbelege, keine erneute Algorithmusqualifikation.

## Übrige Belege, offene Punkte und Abschlussgrenze

- **Tier 3:** die im Issue genannten Primitive/Presentation/Mosaic/RegionGraph/ColorSLIC-Familien sind in M/R02–R13 und R38–R49 erfasst; R34 delegiert Writerverträge ausdrücklich begrenzt an upstream. Die historischen neun Findings sind im Addendum geschlossen. Begrenzte L-Bewertungen und numerische Ausschlüsse bleiben sichtbar; kein blindes Wiederöffnen wegen historischer Wörter.
- **Neuere Owned- und Maskfamilien:** O/S1,R1–R4,C1–C3,T1–T4,H1–H4 und MT/M1–M5 haben explizite sechs Fragen; C schließt die konkreten Import-/Beispiel-/Origin-/Releaseklassifikationsresiduals. Die beiden Maskdarstellungen sind keine zwei verschiedenen unabhängigen Reviewerbelege.
- **Farbe:** [color-reader-2026-12-07.md](/home/alexander/Dokumente/ChatGPT/imagery-marker-watershed/docs/qualification/color-reader-2026-12-07.md) hat vier Familienchecks und schließt F1–F3 im Follow-up bei `02e3ea15…`; eigener öffentlicher Consumer und Guidecheck getrennt ausgewiesen.
- **Konturen:** [contours-reader-2026-12-07.md](/home/alexander/Dokumente/ChatGPT/imagery-marker-watershed/docs/qualification/contours-reader-2026-12-07.md) enthält die Familienchecks und schließt R1–R3 im Follow-up `374a10dd…`; ursprüngliche no-io/geometry-Consumer bleiben revisiongebundene Belege.
- **Watershed:** [watershed-reader-2026-12-08.md](/home/alexander/Dokumente/ChatGPT/imagery-marker-watershed/docs/qualification/watershed-reader-2026-12-08.md) und mein unverändert retained `/tmp/imagery-watershed-reader-review.md` schließen F1/F2/G1; Guidekorrektur `5d52e22e…`. Globale DIP1000-Buildfehler wurden ausdrücklich nicht als versprochener Consumervertrag oder Readerdefekt gezählt; isolierte Consumerprobes sind getrennt.

**Offene konkrete Coverage-Lücken: keine im hier abgeglichenen aktuellen Familienumfang.** Keine neuen Readerdefekte durch die gezielte Ergänzung gefunden. Die Empfehlung betrifft den qualitativen Review, nicht das automatische Schließen des GitHub-Issues und nicht die V1-Freigabe. Die Issuebehauptung aus November, dass noch gar kein unabhängiger Readerreview vorliege, beschreibt nach den autorisierten Dezemberbelegen nicht mehr diesen aktuellen Umfang. Neue #16-/Imageio-Arbeit ist gesondert zu prüfen, sobald sie öffentliche Verträge ändert.

22 Eingangsdateien sind mit SHA-256 manifestiert; zwischen Anfang und Schluss keine Inhaltsdrift. Eingangsmanifest-SHA-256: `600ac3b48705ac31f29e73729153708c84cb27e498c28098ef19b30d23695019`. Status des Review- und Produktivcheckouts blieb identisch; nur `/tmp` wurde beschrieben. Keine Implementierungsänderung, kein DDox-Build, keine PR276-CI- oder Archivqualifikation und keine Übernahme fremder numerischer Passzahlen. Historische Berichte zählen als explizite familienbezogene Reader-Evidenz mit ihren ursprünglichen Revisionen und Grenzen, nicht als heutiges individuelles Lesen aller 1801 Deklarationen.

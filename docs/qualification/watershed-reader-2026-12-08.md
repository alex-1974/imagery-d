# Unabhängiger erstmaliger Readerreview: Marker-Watershed #246 / #220

Datum: 2026-12-08. Prüfrevision: **`4b4b452f8c3f70354a1b8aa106038f25d110fb44`**. Arbeitsbaum: `/home/alexander/Dokumente/ChatGPT/imagery-marker-watershed`.

Der öffentliche Consumer lässt sich ohne Implementierungswissen erfolgreich verwenden. Die eigenen normalen Debug-Läufe bestehen mit DMD 2.111.0 und LDC 1.43.0 mit jeweils **604 ausgeführten Assertions**. Zusätzlich bestehen beide Compilerläufe mit DIP1000 am Consumer einschließlich seiner Template-Instanziierungen, gelinkt gegen normal kompilierte Bibliothekskörper. Vollständige Paketbuilds mit DIP1000 scheitern separat an vorhandenen Feature-/Window-Kernels. Dies wird ausdrücklich nicht als vollständiger DIP1000-PASS ausgegeben.

Es wurden **kein Watershed-Verhaltensdefekt in den geprüften Fällen**, ein **P2-Ddoc-Befund** und ein **P3-Ddoc-Befund** festgestellt. Eine allgemeine numerische, topologische oder algorithmische Vollabnahme wird nicht behauptet. Die 604 Assertions enthalten wiederholte Raster-/Planezugriffe und sind keine 604 unabhängigen Testfälle.

## Prüfumfang, Revision und Unabhängigkeit

Zuerst gelesen: AGENTS.md und docs/DDOC-STYLE.md, relevante Abschnitte aller neun verfügbaren kanonischen `.workspace/`-Dokumente, dann docs/how-to/watershed.md und die vorhandene gerenderte Referenz. Die Workspace-Aspekte waren Dokumenthierarchie und unabhängige Evidenz, DMD-/LDC-Vertrag, öffentliche Direktimports, `.init`, Ownership, Fehler-/Outputzustände, Ressourcenclaims und exakte Prüfrevision. Es wurde keine Workspace-Ausnahme erfunden oder benötigt.

Alle **13 öffentlichen Deklarationen** wurden gelesen: `tryMarkerWatershedOwned`; `WatershedOptions` und seine vier Felder `markerPlane`, `connectivity`, `missing`, `lines`; `WatershedLinePolicy` mit `none` und `blockConflicts`; `WatershedPlane` mit `label`, `validity`, `ridge`. Das ergibt acht Symbol-HTML-Dateien, da Enumwerte auf ihren Enumseiten stehen, zuzüglich `build/ddox/site/imagery/watershed.html`. Alle neun HTML-Hauptinhalte sind in den Belegen retained. Die unterschiedliche Zahl von Dateien und Deklarationen bedeutet keinen ausgelassenen Enumwert.

Das eigene Programm wurde nach Guide und öffentlichen Ddoc-Seiten geschrieben, ohne Autorentests, numerischen Autor-/Kernreview oder deren erwartete Arrays zu übernehmen. Es benutzt ausschließlich öffentliche Module und APIs. Die Fixture-Erzeugung ist der einzige `@trusted`-Bereich; die Aufrufe, Checks und Auswertung sind `@safe`. Der Raster-Ownership-Import folgt der schon bekannten öffentlichen raster-d-Konvention; das ist keine unabhängige Neuqualifikation von raster-d. Nach dem eigenen ersten erfolgreichen Lauf wurden Source-Ddoc und die betreffende private Typdeklaration gezielt zur Lokalisierung der Dokumentationsbefunde gegengelesen. Die Implementierung diente nicht als Ergebnisoracle.

Die Compilerprüfungen liefen für den Source-/Dokumentstand der genannten Prüfrevision. Beim abschließenden Snapshot hatte parallele Arbeit HEAD auf `588be1bb88cf22626e2d38487628e7984f7b3468` weitergeführt. Ein Start-/Endmanifest über 88 Dateien (imagery-Quellen, relevante Richtlinien, Guide, Konfiguration und die neun HTML-Dateien) zeigt weiterhin keine Inhaltsdrift. Die neue Revision wird deshalb für diesen bytegleichen Umfang festgehalten; zusätzliche Dateien oder Qualifizierungen dieses Commits werden nicht als eigene Evidenz übernommen. SHA-256 des Startmanifests: `b498483d258c59c3cddd26fea648c1d57d2f6f690744ceaca2a0503afc8673ad`.

| Datei | SHA-256 |
| --- | --- |
| source/imagery/watershed.d | `5f548a6e5fa44cd88851fa560c8a763a707e71bda93ecc69fee70c486f36977a` |
| docs/how-to/watershed.md | `30c114e98fe42c96c0aaee232b51907a55d207ec1c88761cc88dae26c4118a84` |
| dub.sdl | `a9055def4a1d81eaada779c752d02f61c93978b93ab9270131d9f04d49ffc2f0` |
| Eigenes source/app.d | `10f13ca480b94561e540e0e881e8add1eb61afb1d901c19eee01c14907c0849e` |

Es gab keine Sourceänderung, keinen DDox-Build und keine Autorentest-/Archivsuite. Alle eigenen Schreiboperationen und Objekt-/Cachepfade liegen unter `../../tests/documentation_review/watershed` beziehungsweise beim angeforderten Bericht. Der schmutzige Produktivcheckout `/home/alexander/Dokumente/ChatGPT/imagery-d` wurde unverändert gelassen; sein vor/nach erfasster Git-Status ist identisch. Auch der Review-Arbeitsbaum hat identischen vor/nach erfassten Status. Das ist keine Behauptung exklusiver Kontrolle über die parallelen Arbeiten des Auftraggebers.

## Konkrete Reader-Findings

### F1 – P2: Konkrete Fehlerzuordnung steht im Guide, fehlt weitgehend auf der Funktionsreferenz

Beleg: `source/imagery/watershed.d:87` und `watershed/tryMarkerWatershedOwned.html` beschreiben den Rückgabewert als **“Independent three-plane uint raster, or error with no partial owner.”** Ein konkreter Code wird dort für den Seed auf ausgeschlossenem Support genannt: **“A marker on an excluded observation fails invalidSample.”** Die übrige lange Funktionsreferenz enthält keine Zuordnung etwa von knappen Caps zu `budgetExceeded`, positiver Cancellationquery zu `cancelled`, falscher Markerplane zu `invalidChannels` oder allgemeinem Missing-reject zu `invalidSample`.

Demgegenüber ordnet `docs/how-to/watershed.md:110–118` diese Fälle bereits klar zu, einschließlich extent/options → `invalidParameter`, mask → `invalidMask`, allocation/import → `allocationFailed`, Exceptions und fehlender Priorität bei gleichzeitig ungültigen Bedingungen.

Readerauswirkung: Wer direkt auf der generierten Funktionsreferenz landet, kann die normale Fehlerverzweigung nicht allein daraus ableiten. Die Information existiert und muss nicht neu erfunden werden, ist aber nur über den getrennten Guide auffindbar. Die Referenz bietet keinen expliziten Link zum dortigen Fehlerabschnitt.

Empfehlung: den vorhandenen kompakten Guide-Fehlerabsatz in die Funktions-Ddoc übernehmen oder eindeutig auf den kanonischen Fehlerabschnitt verlinken. Besonders relevant sind `budgetExceeded`, `cancelled`, Markerplane und Missing-reject. Die im Guide bereits ausdrücklich ausgeschlossene Priorität gleichzeitig ungültiger Bedingungen beibehalten; Exceptions bleiben separat.

Eigene Laufbelege für die wesentlichen Consumer-Verzweigungen: exakte/zu kleine Bytecaps, sofortiger Queryabbruch, Query-Exception, falsche Markerplane, falsche Extents, falsche Availability-Planeanzahl, ungültige Policy, `.init`-Source, falsche ROI und NaN-reject. Kein Anspruch auf alle Codes, Allocation-failure-Injektion oder jede Fehlerpriorität.

### F2 – P3: Öffentliche Work-Budgetformel verwendet privaten Typ und unbenannte Plattform

Beleg: `watershed.d:106–108` und die gerenderte Funktionsseite: **“n*(13+FloodNode.sizeof)”**, gefolgt von **“37*n on the qualified platform”**. Der Guide (`docs/how-to/watershed.md:122–124`) wiederholt **“conservative 37*n explicit bytes on the qualified platform”**. `FloodNode` ist laut `watershed.d:47` privat und gehört nicht zu den 13 dokumentierten öffentlichen Deklarationen.

Readerauswirkung: Für den typischen qualifizierten Build ist 37*n verwendbar; das eigene kleine Beispiel besteht mit genau diesem Cap. Ein Consumer kann die allgemein wirkende Größenformel aber nicht aus öffentlicher API auswerten, und die referenzierte Plattform wird hier nicht benannt oder verlinkt. Gerade bei expliziten Bytebudgets bleiben ABI-/Plattformgrenzen dadurch unklar. Dies ist kein beobachteter Budgetfehler.

Empfehlung: in der öffentlichen Referenz die konkret qualifizierte Plattform/ABI nennen oder verlinken und die dort gültigen 37*n ohne notwendige Kenntnis eines privaten Typs erklären. Eine Aussage über andere Layouts nicht aus dieser Readerprüfung ableiten. Dafür ist keine Implementierungs- oder neue API-Änderung erforderlich.

## Sechs Readerfragen je öffentlicher Familie

### tryMarkerWatershedOwned / unabhängiger Ausgabeowner

1. **Task:** Floodet einen vollständigen Elevationsbereich von expliziten positiven uint-Markern. Automatische Minima/Markerwahl und das frühere approximate Feature-Watershed sind ausdrücklich andere Aufgaben.
2. **Inputs, Einheiten, Rollen:** Elevation als ubyte/ushort/float/double; ThresholdInput wählt raw/normalized Plane oder deklarierte straight-linear/sRGB-Luminanz. Marker sind eine getrennte uint-View mit voller Sourcebreite/-höhe; Null ist unseeded, positive Werte einschließlich uint.max sind unveränderte IDs. Optionales einplaniges sourcegroßes Bytevalidity ist Availability und Analysemaske, kein implizites Alpha. ROI und Planeauswahl sind explizit.
3. **Ergebnis, Koordinaten:** Neuer RasterLease!uint mit ROI-Breite/-Höhe und lokalem Ursprung null. Drei separate Planes: Label, Availability 0/1 und Ridge 0/1. Source-ROI/Gridoffset muss der Consumer extern erhalten. Ein versetzter ROI-Fall und mehrplanige Marker mit ignorierter Decoyplane sind erfolgreich geprüft.
4. **Errors, .init, Missing:** `.init` des Owners ist kein erfolgreicher Output; Erfolg wird über Result geprüft. Exclude trennt fehlende Zellen `(0,0,0)` von gültig unseeded `(0,1,0)`. Ridge ist `(0,1,1)`. Seed auf ausgeschlossener Beobachtung und reject mit NaN liefern invalidSample. F1 betrifft die Auffindbarkeit weiterer konkreter Codes, nicht einen abweichenden Laufbefund.
5. **Ownership/Lifetime:** Source, Marker und Maske bleiben während des Calls stabil und unverändert. Kein Borrow überlebt. Das eigene Ergebnis bleibt nach Rückkehr aus einer Funktion, Zerstörung aller Inputs/Resultcarrier und `GC.collect` lesbar. Ein neuer Outputowner überschreibt den alten nicht; eine explizite Outputänderung ändert Marker nicht.
6. **Bounds/Cancellation/Topologie:** n ist durch uint.max begrenzt; Outputpixelpayload 12*n, Workpayload konservativ 37*n auf der hier geprüften Linux-x86_64-Konfiguration. O(n log n), feste n-Queue, keine RSS-Grenze. Kooperative Checks laut Referenz pro Zeilen/256 Pops/vor Publication; eigene Early-Cancel-Prüfung ist kein Latenzbeweis. Komplette ROI ist global; unabhängige Viewporttiles und volle Abdeckung hinter Barrieren sind nicht zugesichert.

### WatershedOptions und seine vier Felder

1. **Task:** Wählt Markerplane, Vier-/Achtverbundenheit, Missing-Policy und optionale Konfliktbarrieren.
2. **Inputs/Einheiten/Rollen:** markerPlane ist ein uint-Planeindex; andere Markerplanes werden ignoriert. connectivity ist eine Nachbarschaftswahl ohne zusätzlichen metrischen Diagonalschrittpreis. missing nutzt ThresholdMissing; lines nutzt WatershedLinePolicy. Diese Werte haben keine physische Maßeinheit.
3. **Ergebnis/Koordinaten:** Options ist ein kopierbarer Steuerwert, kein Ergebnisraster. Die Wahl verändert Nachbarschaft/Queuebehandlung, nicht das ausgegebene Koordinatensystem. Ein diagonaler, durch NoData getrennter 2×2-Fall unterscheidet vier/eight nachvollziehbar.
4. **Errors/.init/Missing:** `.init`: markerPlane null, vier Nachbarn, exclude, none. Falsche Markerplane liefert im Consumer invalidChannels, ungültiger Linepolicy-Enum invalidParameter. Exclude/reject sind ausdrücklich gewählt und unabhängig vom Labelnullwert.
5. **Ownership/Lifetime:** Keine Pixel-/Callbackretention durch Options; einfache Werte werden übergeben. Source-Ownership liegt bei anderen Argumenten.
6. **Bounds/Cancel/Topologie:** Options ersetzt keine Limits und keinen Abbruchquery. Acht Nachbarn erzeugen keine physische Distanzgewichtung, lines keine universelle Einpixel-/Komplettabdeckungsgarantie.

### WatershedLinePolicy mit none / blockConflicts

1. **Task:** none teilt ohne Zero-Label-Ridges zu; blockConflicts konstruiert explizite prozedurale Konfliktbarrieren.
2. **Inputs/Einheiten/Rollen:** none weist beim Enqueue zu. blockConflicts weist beim Pop zu und blockiert einen Nichtmarker neben einem fremden bereits zugewiesenen/geschützten positiven Label. Die Kandidatenlabel folgen Floodhöhe und eindeutiger Einfügereihenfolge, nicht ID-Größe.
3. **Ergebnis/Koordinaten:** Auf einer selbst gewählten 1×5-Nullplateauzeile mit Endseeds 900 und 7 erwartet der Consumer aus den veröffentlichten Regeln: none → Labels `[900,900,900,7,7]`; blockConflicts → `[900,900,0,7,7]`, mittig `(0,1,1)`. Beide Erwartungen bestehen. Dies ist eine Handableitung des veröffentlichten Verfahrens, kein kopiertes Autorenarray.
4. **Errors/.init/Missing:** `.init` ist none. Barriere ist verfügbar und durch Ridgeplane markiert; sie ist weder NoData noch bloß unseeded. Ungültiger Enumwert wird als invalidParameter abgewiesen.
5. **Ownership/Lifetime:** Policy ist ein Wert ohne eigenen Speicher/Borrow. Jede Ausführung liefert ihren eigenen Owner; vorher retained Mitgliedschaften bleiben bestehen.
6. **Bounds/Cancel/Topologie:** Benachbarte geschützte Seeds einschließlich uint.max behalten ihre IDs; zwischen ihnen muss kein Trenner Platz finden. Barrieren expandieren nicht und können Taschen/variable Breiten erzeugen. Der Consumer behauptet ausdrücklich **keine skimage-watershed_line-Parität**, keinen universellen Einpixeltrenner und keine allgemeine digitale Topologieerhaltung.

### WatershedPlane mit label / validity / ridge

1. **Task:** Benennt die drei unabhängig auszuwertenden uint-Ausgabeplanes.
2. **Inputs/Einheiten/Rollen:** label bewahrt positive Marker-IDs; validity und ridge sind uint-Werte 0/1. Die Flags sind keine Marker-ID-Sentinels. Die qualifizierte Ausgabe hat 3×sizeof(uint)=12 Pixelbytes pro Zelle.
3. **Ergebnis/Koordinaten:** Alle Planes teilen die lokale Outputgeometrie. uint.max erscheint im Consumer als Label zusammen mit validity=1 und ridge=0. Die Planes werden einzeln über öffentliche trySample-Aufrufe gelesen.
4. **Errors/.init/Missing:** Enum `.init` ist label, ausdrücklich nicht validity. Label null allein kann Missing, unerreicht oder Ridge bedeuten; die anderen zwei Planes entscheiden. Der Consumer prüft alle drei Tupelklassen.
5. **Ownership/Lifetime:** Planeenum besitzt keinen Speicher. Zugehöriger Rasterowner hält die Pixel; Views werden synchron/geborgt benutzt. Der unabhängige Owner überlebt Inputs und Resultcarrier.
6. **Bounds/Cancel/Topologie:** Outputpayload zählt alle drei Planes auch bei wenig Seeds/Ridges. Ridgeplane meldet ausschließlich diese Policybarrieren, keine allgemeine Regionengrenze oder Polygonvalidität. Fehler liefern keinen partiellen Owner.

## Eigener Consumer und Prüffälle

Retained Source: `../../tests/documentation_review/watershed/source/app.d`. Rezept: `../../tests/documentation_review/watershed/dub.json`, mit Path-Abhängigkeit auf den Review-Arbeitsbaum und imagery-d-Subkonfiguration `no-io`. Kein internes/package Import und kein Ersatz der API durch nachgebauten Floodcode.

Die Distance-Kette verwendet zwei rechteckige 3×3-Loben mit einem zwei Pixel breiten Verbindungsstück in einem 8×5-Raster, ausdrücklich eine andere Fixture als das Guidebeispiel. Die öffentliche Distanceoperation erzeugt den Owner; eine kurzlebige Writable-View negiert nur DistancePlane.distance. Explizite Seeds liegen in Markerplane 1 und tragen 13 beziehungsweise uint.max. Plane 0 enthält Decoys 999. Die ursprüngliche Nonzero-Maske ist die Analysemaske. Geprüft sind geschützte Seeds, ausschließlich zulässige bewahrte IDs und vollständige verfügbare Abdeckung im Defaultmodus, nicht eine numerische Vollklassifikation des Distancefelds.

Weitere Fälle: die beschriebene 1×5-Plateaukonkurrenz; zwei direkt benachbarte geschützte Seeds; explizite Outputschreibbarkeit ohne Änderung der Marker; NaN-exclude/reject; gültige unseeded Komponente; Availability unabhängig vom Messwert; ignorierte Marker/NoData außerhalb ROI; Diagonalverbundenheit vier/eight; ROI `(1,1,3,1)` in größerem Source mit Outputlokalität; alle vier Elevationsdatentypen; normalisierte unsigned Messung und beide expliziten RGB-Luminanzsignale. Die Einseed-Messungsfälle sind Benutzbarkeits-/Rollenprüfungen, keine Genauigkeitsoracles für die Farbumrechnung.

Für n=3 besteht die Zulassung mit genau Result=36 und Work=111 Bytes. Bei Result=35 beziehungsweise Work=110 sowie `.init`-Limits scheitert sie mit budgetExceeded. Early-Cancellation liefert cancelled; eine eigene Query-Exception propagiert. Fehlerfälle für Markerplane, Policy, Markerextent, externe Planeanzahl, Source und ROI wurden einzeln geprüft. Ein bereits retained Owner bleibt danach lesbar. Das ist keine vollständige Allocation-/Rollback-/Peak-RSS-Prüfung.

## Compilerprüfung und DIP1000-Grenze

Linux x86_64, DUB 1.40.0. Verwendet wurden explizit `/home/alexander/dlang/dmd-2.111.0/linux/bin64/dmd` und `/home/alexander/dlang/ldc-1.43.0/bin/ldc2` (DMD-Frontend 2.113.0, LLVM 22.1.8); nicht das anders versionierte systemweite ldc2. Debugflags, aktive Assertions, fehlende Releaseflags und DIP1000-Flags sind in Logs/JSON belegt. imageio_io ist in keiner Zelle aktiv.

| Compiler | Prüfung | Ergebnis |
| --- | --- | --- |
| DMD 2.111.0 | DUB no-io, vollständiger kombinierter Normal-Debug-Build + Consumerlauf | PASS, Exit 0, 604 Assertions |
| LDC 1.43.0 | DUB no-io, vollständiger kombinierter Normal-Debug-Build + Consumerlauf | PASS, Exit 0, 604 Assertions |
| DMD 2.111.0 | Vollständiger kombinierter Paketbuild mit `-preview=dip1000` | FAIL beim Kompilieren; kein Lauf |
| LDC 1.43.0 | Vollständiger kombinierter Paketbuild mit `--preview=dip1000` | FAIL beim Kompilieren; kein Lauf |
| DMD 2.111.0 | Consumer und seine Template-Instanziierungen mit DIP1000; Bibliothekskörper normal Debug; Link + Lauf | PASS, Exit 0, 604 Assertions |
| LDC 1.43.0 | Gleiche getrennte Consumer-DIP1000-Prüfung | PASS, Exit 0, 604 Assertions |

Die vollständigen DIP1000-Fehler beginnen in `imagery/analysis/window_kernels.d:198` mit **“scope variable read calling non-scope member function TileReader.opCall() is not allowed in a @safe function”**. Die Diagnose verweist auf `imagery/analysis/feature_regions.d:534`; weitere gleichartige Fehler folgen. Beide Compiler stoppen am Fehlerlimit. Die ersten Diagnosen betreffen andere Feature-/Window-Kernelpfade, nicht eine fehlgeschlagene Watershed-Assertion. Daraus wird weder ein neuer Compilerbug noch eine vollständige Fehlerfreiheit aller Watershed-Lifetimes abgeleitet.

**Nachfrage zu DUB-Exit 2, unabhängig nachgeprüft:** `evidence/matrix.json` enthält für `dmd-standard` und `ldc-standard` jeweils Build-/Runexit 0; nur `dmd-dip1000` und `ldc-dip1000` enthalten Buildexit 2. Die jeweilige Compilerdiagnose ist der genannte Scope-Fehler. Globales Preview auf sämtliche kompilierten Abhängigkeiten wurde nicht als versprochener Consumervertrag vorausgesetzt. Dieser zusätzliche, fehlgeschlagene Prüfversuch ist deshalb **kein Watershed-Readerfinding und kein Korrekturauftrag**. Die isolierten Consumerprobes sind die relevanten positiven DIP1000-Belege.

Es wurde **kein pauschales `-de`** oder entsprechendes LDC-Flag hinzugefügt. Die nachgeprüften Standard-/isolierten Consumerlogs enthalten bei LDC ausschließlich `LLVM_version`-Deprecations aus mir-core; keine als Safety-/Scope-/Escape-Diagnostics erkannten Deprecations. Diese Meldungen wurden nicht zu einem Watershedfehler umgedeutet. Der konkrete Logabgleich bleibt in `evidence/matrix-failure-assessment.json`. Er ersetzt keine allgemeine Sicherheitsqualifizierung. Die vom Auftraggeber genannten sechs Compiler-/v3-/Archiv- und Kernreview-Ergebnisse wurden für dieses Urteil nicht übernommen.

Die zusätzliche Consumerprüfung kompiliert dieselbe unveränderte app.d separat mit DIP1000 und den aufgelösten öffentlichen Imports; die normalen Debug-Compilerrezepte ohne app.d erzeugen getrennte Bibliotheksobjekte. Danach werden beide Objekte gelinkt und alle eigenen Assertions ausgeführt. Es wurden keine Sicherheitsattribute entfernt, keine Checks deaktiviert und keine Libraryquellen verändert. Das qualifiziert diesen positiven Consumer-/Templateaufrufpfad, **nicht das gesamte Paket mit DIP1000** und keine Compile-negative-Borrowgarantie. Die fehlgeschlagenen vollständigen Builds bleiben retained und werden nicht vom Runner verschwiegen. LDC meldet außerdem bekannte Deprecations aus mir-core (`LLVM_version`); sie verhindern die erfolgreichen Läufe nicht.

## Reproduktion, Retention und Isolierung

```bash
cd ../../tests/documentation_review/watershed
python3 run-matrix.py
python3 run-consumer-dip.py
```

Der erste Runner erzeugt die zwei erfolgreichen Standardzellen und die zwei vollständigen DIP1000-Buildversuche; der zweite erzeugt die getrennten positiven Consumer-DIP1000-Läufe. Der vollständige DIP-Build bleibt im ersten `matrix.json` als FAIL verzeichnet. Exakte Befehle/Exitcodes stehen in `evidence/matrix.json` beziehungsweise `evidence/consumer-dip-matrix.json`.

Alle DUB-Aufrufe setzen `DUB_HOME=../../tests/documentation_review/watershed/dub-home`, nutzen `--combined --skip-registry=all --verbose --build=debug` und entfernen im Runner geerbte DFLAGS. Die benötigten veröffentlichten Paketquellen wurden als eigenständige Kopien aus dem vorhandenen lokalen Cache übernommen; keine Registrydownloads und keine globalen Cachebuilds. Alle manuellen Compiler-/Linkeroutputs haben ausdrücklich private `/tmp`-Objekt-/Binarypfade. imagery-d bleibt eine tatsächliche Path-Abhängigkeit auf den gemeinsamen, nur gelesenen Source.

Aufgelöste Kernabhängigkeiten: raster-d 0.5.5, color-d 0.4.0, error-d 0.4.2, mir-algorithm 3.22.5 und mir-core 1.7.4. Die vollständige Selection enthält auch zur Resolvervorbereitung kopierte Abhängigkeiten anderer Konfigurationen; diese bedeuten keine aktivierte Image-I/O-/Geometry-Konfiguration.

Retained bleiben Source, DUB-Rezept/Selection, beide Runner und unter `evidence/`: Build-/Runlogs, erfolgreiche Consumerbinaries, Objektdateien, Compiler-/DUB-Versionausgaben, beide Matrixdateien, alle neun HTML-Textauszüge, Start-/Endmanifest, Revisionsidentität sowie Git-Statusaufnahmen. `/tmp` ist der angeforderte Retentionsort, kein dauerhaftes Releasearchiv.

## Grenzen der eigenen Aussage

Keine Ausführung der Autoren-, Oracle-, Archiv-, Performance-, Release- oder DDox-Suiten; kein Browser-/CSS-/Assetaudit und keine unabhängige Generatorprovenienzprüfung. Keine Vollabnahme der Distanznumerik, RGB-Luminanzgenauigkeit, aller Elevationsreihenfolgen, Plateaus, Labelumbenennungen, Achtverbundenheit oder Konfliktbarrierentopologien. Kein Vergleich mit skimage/OpenCV und ausdrücklich keine watershed_line-Paritätsbehauptung. Die kleinen eigenen Erwartungen stammen aus abgezählten Rasterrollen und den veröffentlichten Floodregeln.

Nicht geprüft: uint.max Pixelanzahl, sehr große/strided/überlappende Fremdviews, harte Speicher-/Zeitgrenzen, Worst-Case-Queueverhalten, spätes Cancellation-Timing zwischen Pops/Publication, Allocation-/Readfailure-Injektion, nebenläufige Mutation, alle Fehlerprioritäten oder ein Compile-negative-Lifetimebeweis. Die erfolgreichen DIP1000-Consumerläufe ersetzen den fehlgeschlagenen vollständigen Paketbuild nicht. Künftige parallel vorgenommene Korrekturen erweitern diese revisiongebundene Evidenz erst nach ausdrücklicher Nachprüfung.


## Gezielte Nachprüfung F1/F2 – 2026-12-08

**Commit: `f2ac00941a2c7d81526b1d93a12ec3f16eb5fcf4`** – `docs(watershed): clarify error mapping and qualified queue payload`, Parent `588be1bb88cf22626e2d38487628e7984f7b3468`. **Die ursprünglichen Findings F1 und F2 sind behoben.** Der ursprüngliche Bericht und seine Compiler-/Runbelege bleiben unverändert als historische Evidenz erhalten.

### F1: Fehlerzuordnung der Funktionsreferenz – bestätigt

Source-Ddoc und aktualisierte Funktions-HTML-Seite nennen jetzt alle konkreten Fehlercodes: invalidSource, invalidRegion, invalidMask, invalidParameter, invalidChannels, invalidSample, budgetExceeded, cancelled, sampleFailure und allocationFailed. Die Referenz unterscheidet Marker-/Availability-Lesefehler (`sampleFailure`) von fehlgeschlagenen Elevationsmessungen (Missing-Policy), nennt Missing-reject und positive Seeds auf ausgeschlossenem Support und verspricht keine Priorität gleichzeitig ungültiger Bedingungen. Exceptions und fehlender partieller Owner bleiben separat beschrieben. Damit ist der zuvor ausschließlich im Guide zugängliche Fehlervertrag nun direkt auf der öffentlichen Funktionsreferenz lesbar.

### F2: Öffentlich verständliche Work-Payload und ABI-Grenze – bestätigt

Die öffentliche Funktionsreferenz verwendet `FloodNode.sizeof` nicht mehr. Sie beschreibt n double observations, n uint labels, n byte flags und n Queue-Einträge; für Linux x86-64 mit den benannten Bereichen DMD 2.111–2.113/LDC 1.41–1.43 nennt sie 24 Byte pro Queue-Eintrag und insgesamt 37*n Arbeitsbytes. Andere ABIs sind ausdrücklich nicht durch diesen Koeffizienten qualifiziert. Der Guide nennt dieselbe Plattform, Compilerbereiche und Zahlen und grenzt andere ABIs entsprechend ab. Die weiterhin vorhandene private Typdeklaration im Implementierungsteil ist kein öffentliches Readerhindernis mehr.

Die angegebenen Compilerbereiche wurden als Dokumentationsinhalt nachgeprüft, nicht durch neue eigene Compilerläufe qualifiziert. Meine unabhängigen positiven Laufbelege bleiben auf DMD 2.111.0/LDC 1.43.0 und den oben beschriebenen Consumerumfang begrenzt.

### Zusätzlicher P3-Guidehinweis G1 – Präzisierung, kein offener ursprünglicher F1/F2-Befund

Der Guide enthält im Fehlerabschnitt weiterhin den allgemeineren Satzteil **“failed checked reads sampleFailure”**. Die neue Funktionsreferenz unterscheidet präziser **“marker/availability reads”** und **“Failed elevation measurements follow the missing policy.”** Empfehlung: diese Unterscheidung auch im Guide ausdrücklich übernehmen, damit „checked reads“ nicht als Aussage über Elevationslesefehler missverstanden wird. Der gezielt gegengelesene Snapshotpfad liefert sampleFailure bei Marker-/Availability-trySample-Fehlern; ein Fehlschlag von measurement folgt Missing-Policy beziehungsweise scheitert mit invalidSample bei positivem Marker/reject. Dies ist ein statisch belegter Präzisierungshinweis, kein neu ausgeführter Readfailure-Injektionstest und kein festgestellter numerischer Defekt.

### Revisionsbindung, HTML und unveränderte Prüflimits

Der Commitdiff der zwei geänderten Dateien und die vollständige aktualisierte Funktionsreferenz wurden gezielt gelesen. Beide Arbeitsbaumdateien stimmen bytegenau mit dem genannten Commit überein. Nach Entfernung der Ddoc-Blöcke ist watershed.d gegenüber dem Parent bytegleich; Signaturen und Funktionskörper sind unverändert. Wie angefordert wurden keine numerischen Retests oder eigenen DDox-Builds ausgeführt. Die aktualisierte HTML-Datei lag bereits vor (Dateizeit 2026-12-08 09:04:21 UTC); daraus wird kein unabhängiger Gesamterfolg der fremden Buildpipeline abgeleitet.

| Geprüfter Inhalt | SHA-256 |
| --- | --- |
| source/imagery/watershed.d im Korrekturcommit | `a1ccf3dca02ecb7d45e46685a408fc2e53a5c8759d7250f5cf2e459426318647` |
| docs/how-to/watershed.md im Korrekturcommit | `a9a8165479c516393aec861723c998a36104ae0d746cad620f5601353efd8647` |
| Vorhandene aktualisierte tryMarkerWatershedOwned.html | `4e53b9fb78ae94420a74a2df58c0021a58ea4c4eba8354b311987b576c3d4a3d` |

Neue Belege stehen separat unter `../../tests/documentation_review/watershed/evidence/followup-f2ac00941a2c/` (HTML-Hauptinhalt, Hashes und Prüfangaben). Source, Consumer, ursprüngliche Matrix und Produktivcheckout wurden nicht verändert. Diese Nachprüfung bestätigt Dokumentationskorrekturen und erweitert die ursprüngliche numerische/algorithmische Aussage nicht.


## Abschließende gezielte Guidebestätigung G1 nach Rebase – 2026-12-08

**G1 ist behoben** durch `5d52e22efa240920b360e0712782a674ad8c1b19` – `docs(watershed): distinguish availability reads from missing measurements`. Der Fehlerabschnitt nennt jetzt ausdrücklich **“failed marker/availability reads sampleFailure”** und **“Failed elevation measurements follow the selected missing policy.”** Damit entspricht die Guide-Passage der bereits nachgeprüften Funktionsreferenz. F1, F2 und G1 sind für den hier belegten Dokumentumfang geschlossen.

Die Guide-Datei im Arbeitsbaum ist bytegleich mit diesem Korrekturcommit und dem abschließend beobachteten HEAD **`55df9d2ee7dc9c04620586add39ccb1a68f78da3`**. Guide-SHA-256: **`8f56d240ab54484b34cfbb54bf28e3a140c29a084ceef5359474e85da963f3f5`**. Der gezielt gelesene Commitdiff ändert ausschließlich die beanstandete Formulierung im Fehlerabschnitt.

Der Rebase war beim Snapshot beendet: keine rebase-merge-/rebase-apply-Metadaten, keine Konfliktmarker in der geprüften Guide-Datei. Der neue develop-Basispunkt **`11d1793dc85b876987000e5db381432430505470`** ist nachweislich Vorfahr des beobachteten HEAD. Die vollständige watershed.d ist bytegleich mit der vorher nachgeprüften F1/F2-Fassung aus `f2ac00941a2c7d81526b1d93a12ec3f16eb5fcf4`; SHA-256 weiterhin `a1ccf3dca02ecb7d45e46685a408fc2e53a5c8759d7250f5cf2e459426318647`. Die Rebase- und späteren Qualifikationscommits erweitern meine eigene numerische Evidenz nicht.

Wie angefordert: ausschließlich gezielte Source-/Guide- und Revisionsprüfung, **kein Compiler-, Numerik- oder DDox-Lauf**, keine erneute HTML-Prüfung. Keine Änderungen an gemeinsamem Source oder Produktivcheckout. Neue Schlussbelege einschließlich Guidekopie, Commit-/Hash-/Rebaseprüfung liegen unter `../../tests/documentation_review/watershed/evidence/closure-5d52e22efa24/`.

Die Retention ist abschließend aktualisiert: Dieser Bericht, `../../tests/documentation_review/watershed/source/app.d`, DUB-Rezept/Selection, Runner und sämtliche ursprünglichen erfolgreichen sowie fehlgeschlagenen Prüfbelege bleiben erhalten. Consumer-SHA-256 unverändert `10f13ca480b94561e540e0e881e8add1eb61afb1d901c19eee01c14907c0849e`. Die vorherigen Berichtsabschnitte wurden nicht überschrieben; ihre jeweiligen Revisions- und Scopegrenzen bleiben gültig. Der unabhängige Readerreview ist damit abgeschlossen.

# Unabhängiger Folge-Review zu imagery-d #74

Stand: 2026-12-08. Gegenstand: Research-Probe in `/home/alexander/Dokumente/ChatGPT/imagery-retained-accounting`. **Geprüfter und ausgeführter Endstand: `ac1df5d385d20e0b2619133a419f73ac476d5e0a`.** Die Conclusions des vorigen Reviews wurden nicht ungeprüft übernommen.

**Ergebnis: ADAPT für das ausdrücklich geschlossene serielle Protokoll und DEFER für Production sowie exakte allgemeine Raw-Lease-Residenz sind jetzt begründbar.** Der neue Borrower-Fix hält bei reentrantem `close()` sowohl echte Pixel-Ownership als auch Charge bis zum Ende von `withView`. Dafür bestehen eigene Gegenproben einschließlich verschachtelter Borrows, Exception-Unwinding und Wiederbelegung desselben Slots. Kein verbleibender Minimalblocker für diese eng formulierte Forschungsentscheidung gefunden. Keine Production-API, allgemeine Fremdlease-Exklusivität oder vollständige Speicherobergrenze ist damit qualifiziert.

Eine konkrete verbleibende Bezeichnungsgrenze: Die `*PayloadBytes`-Getter enthalten bei nichtnull `retainedMetadata` auch diesen Zuschlag. Sie sind nur im tatsächlich geprüften Null-Metadaten-Protokoll reine Payload-Bytezähler. Die Anwendbarkeit von `adoptCompleted` bleibt zusätzlich an unverifizierte Provenienz- und Größenbedingungen gebunden; eigene ausführbare Gegenbeispiele bestätigen diese Grenze.

## Prüfung 1: Quellenstand und unabhängige Ausführung

Gelesen wurden Root-AGENTS, relevante Workspace-Regeln zu Ownership, Provenienz, Borrowing, Copy/Move, `.init`, Claims und negativen Compile-Fixtures sowie die **aktuellen** Generation-, Budget-, App-, Witness- und Verifier-Quellen. Der alte `reviewer/`-Ergebnisbestand wurde nicht als bestandene neue Matrix gezählt.

Historischer Vergleich: `acbd52fa8e44229bc517d2bc5767e4272991f87b`, dort `experiments/m3_rgba_layer_compositing/smoke/source/owned_generation_delivery.d` und `owned_payload_budget.d`. Der Budgetmodulinhalt stimmt mit der übernommenen Datei überein. Generation wurde um die hier geprüften Getter, `withView` und anschließend Borrower-Teilnahme ergänzt. Historische Benchmark-/CI-Aussagen wurden nicht neu zertifiziert.

Versionsgrenzen dieses Reviews:

- Ausgangspunkt `5cc1fb3966400ce6a119bb520a67dc400e7defaf`: `withView` ohne eigenen Retain/Borrower.
- `713bfdbe8060fb4c457e46d092244d40221c9d41`: Borrower-Fix. Die damalige App enthielt noch einen nur werfenden Callback, den D als `void delegate` inferierte; dieser Zwischenstand war deshalb kein vollständiger bestandener Runtime-Beleg.
- `ac1df5d385d20e0b2619133a419f73ac476d5e0a`: korrigierte Callback-Typisierung; dieser Stand wurde aus Git nach `/tmp/imagery-retained-followup/snapshot` extrahiert und unverändert kompiliert. Keine Vermischung parallel veränderter Arbeitsbaumdateien.

Die Reentranzlücke hatte ich vor der User-Nachricht bereits aus dem Quelltext abgeleitet und eine eigene Gegenprobe vorbereitet. Sie war bis dahin wegen einer fehlenden Importpfadangabe in meinem ersten Runner noch nicht erfolgreich ausführbar. Das ist eine unabhängige Analyse des alten Standes, **kein** behaupteter früherer Laufzeitnachweis. Der Befund ist durch den nun geprüften Fix erledigt und wird nicht als offen dupliziert.

Ich habe den Repository-Verifier gelesen, aber nicht gestartet: Er verwendet `dub describe`. Stattdessen verwendet der eigene [Runner](/tmp/imagery-retained-followup/verify.py) explizite Importpfade zu bereits vorhandenen Packages und schreibt sämtliche Outputs nach `/tmp`. DMD: `-de -preview=dip1000`; LDC: `-preview=dip1000`, entsprechend dem Repository-Skript ohne globales `-de`. Release zusätzlich `-O -release -boundscheck=on`, DMD zusätzlich `-inline`.

| Lokaler Compiler | Basis-App Debug/Release | Eigene Runtime-Gegenproben Debug/Release | Drei beabsichtigte Compile-Ablehnungen + positive Borrow-Kontrolle |
|---|---|---|---|
| DMD 2.111.0 | PASS / PASS | PASS / PASS | PASS |
| DMD 2.112.1 | PASS / PASS | PASS / PASS | PASS |
| DMD 2.113.0 | PASS / PASS | PASS / PASS | PASS |
| LDC 1.41.0, FE 2.111.0, LLVM 20.1.5 | PASS / PASS | PASS / PASS | PASS |
| LDC 1.42.0, FE 2.112.1, LLVM 21.1.8 | PASS / PASS | PASS / PASS | PASS |
| LDC 1.43.0, FE 2.113.0, LLVM 22.1.8 | PASS / PASS | PASS / PASS | PASS |

Gezählt: 12 Basis-Runs, 12 eigene Runs, 18 Compile-Ablehnungen, 6 positive Compile-Kontrollen; einschließlich C-/Executable-Builds **78/78 erwartete Ergebnisse**. Negativdiagnosen und Laufzeitmarker wurden zusätzlich geprüft, nicht nur Exitcodes. LDC 1.43 meldet die vorhandene mir-core-Deprecation `LLVM_version`; kein festgestellter `@safe`-Deprecation-Befund. Eine vollständig deprecationfreie LDC-Strict-Matrix wird nicht behauptet.

Packages: raster-d **0.5.5**, color-d **0.4.0**, error-d **0.4.2**, mir-algorithm **3.22.5**, mir-core **1.7.4**, ergänzender Importpfad euclid-core-d **0.1.2**. Diese Versionen wurden aus lokalen Manifests/Importpfaden bestimmt; kein Download oder DUB-Resolve. Linux x86-64; Compiler-/Hostausgaben unter [versions.json](/tmp/imagery-retained-followup/versions.json).

## Prüfung 2: Frische Producer-Grenze und Fremdlease-Aliase

Die [neue App](/home/alexander/Dokumente/ChatGPT/imagery-retained-accounting/tests/retained_accounting/generation/app.d:17) erzeugt wirklich frische 64-B-malloc-Payloads, initialisiert alle 16 `SRgba8`-Samples und importiert sie mit öffentlichem `tryAdoptMallocResource` und `tryImportOwnedRaster`. Der resultierende Lease hat Region 4×4 und Layout `(0,16,4)`. `put` reserviert zuerst und räumt bei einer werfenden fehlgeschlagenen Veröffentlichung den lokalen Owner vor Reservation-Abbruch ab. Nach erfolgreicher Adoption ist die Producer-Variable leer. Für **diese** Quelle ist ein Payload pro Generation bekannt; es wird kein Fremdrefcount gelesen und kein zweiter Rasterowner implementiert.

[adoptCompleted](/home/alexander/Dokumente/ChatGPT/imagery-retained-accounting/tests/retained_accounting/generation/owned_generation_delivery.d:281) prüft dagegen allgemein nur die passende Pending-ID, leeren Cache-Slot und genau eine Plane des Inputs. Es prüft weder vorherige Aliasfreiheit noch Allokationsgröße/Planübereinstimmung. Das `@safe`-Attribut beweist diese Eigenschaften nicht.

Eigene aktuelle Gegenproben, jeweils in allen zwölf Zellen:

1. **Versteckter Raw-Lease:** Vor Adoption `auto hidden = owner`; Cache evicten und letzte bekannte Delivery schließen. Danach `charged == 0`, während `free(tag) == 0` und `hidden` weiterhin lesbar ist. Erst das Leeren von `hidden` erreicht `free`.
2. **Frisch, aber falsch dimensioniert:** Ein echter frisch importierter 8×8-Owner mit 256 B wird unter dem 4×4-Plan mit 64 B retained Charge angenommen. Der resultierende Frame ist nachweislich 8×8. Frische allein reicht also nicht; der kontrollierte Producer muss auch die reservierte Größe/Layout-Semantik erfüllen.

Beide Gegenbeispiele sind **Grenznachweise außerhalb der behaupteten frischen 4×4-Pipeline**, keine unerkannte Regression dieser Pipeline. Sie müssen die allgemeine Nutzung von `adoptCompleted` weiterhin ausdrücklich ausschließen. Für einen später allgemein zugänglichen Einstieg wäre konstruktionskontrollierte Provenienz/Größenbindung oder eine konservative Fremdressourcenregel erforderlich. Dieser Review fordert dafür weder Refcount- noch Callback-API.

Der lokale raster-d-Quelltext wurde erneut geprüft: `tryAdoptResourceEntryAssumeOwned` ist weiterhin `package(raster)`; öffentlicher malloc-Import installiert den internen malloc-Deleter. Keine neue Fähigkeit zum Einhängen eines eigenen Callbacks wurde benutzt oder unterstellt.

## Prüfung 3: Metadatenlebensdauer, unabhängige Consumer und reale Freigabe

[GenerationAccounting](/home/alexander/Dokumente/ChatGPT/imagery-retained-accounting/tests/retained_accounting/generation/owned_generation_delivery.d:29) ist ein GC-Objekt mit genau drei Records und ausschließlich Kontrollmetadaten. Cache und jede Delivery halten eine Klassenreferenz; jede Delivery hält zusätzlich ihren eigenen echten `RasterLease`. Die Generation-ID ist unabhängig vom wiederbelegbaren Cache-Slot. Anders als in der früheren Stack-Registry-Probe enthalten die Handles keine Pointer auf beim Cache-Ende ungültige Stack-Records.

Die Basis-App beweist nun tatsächlich A/B/C im gleichen Slot, zwei A-Subscriber, Retain eines bereits evicteten A, Move, doppelte Close-/stale Abweisungen und fortgesetztes vollständiges Frame-Lesen nach Cache-Objekt-Ende. `ledger = null` vor Scope-Ende verhindert die absichtliche zusätzliche Audit-Referenz. Danach wird `GC.collect()` aufgerufen und die drei Frames bleiben lesbar.

Das ist strukturell durch die Metadatenreferenzen der Handles abgesichert. Ein konservativer GC kann daneben zufällige alte Stackwerte als Roots sehen; `GC.collect()` allein beweist weder das Nichtvorhandensein jedes zufälligen Roots noch spätere tatsächliche Metadaten-Deallokation. Die entscheidende Eigentumsbeziehung ist im Code vorhanden und wurde nicht bloß aus dem Collect-Ergebnis geraten.

Zusätzlich von mir ausgeführt:

- Cache mit **noch belegtem** Eintrag verlässt seinen Scope; eine Delivery überlebt ohne Audit-Referenz, besteht GC und Frame-Read und wird anschließend **ohne explizites `close`** automatisch zerstört. Genau dann folgt ein Payload-`free`.
- Cache ohne Subscriber verlässt mit belegtem Eintrag seinen Scope; sein Destruktor gibt das Payload genau einmal frei.

Damit ist auch die automatische Destruktorroute separat qualifiziert; die Basis-App schließt ihre finalen Subscriber überwiegend explizit.

Die C-Witness zählt markierte Pointer erst nach Rückkehr aus dem echten `free`; sie ersetzt keine Ownership-Policy. Die Basis-App markiert im korrigierten Stand **Tags 8–16**, also neun Payloads; die eigenen Prozesse verwenden davon getrennt Tags 16–24. Sie verwendet keine privaten Raster-Control-Blöcke. Beobachtet ist physisches Payload-Release an libc, **nicht** OS-Seitenrückgabe, RSS-Abnahme oder komplette Metadatenfreigabe.

## Prüfung 4: Wirksamkeit des Borrower-Fixes und negative `withView`-Escapes

Der aktuelle [withView-Pfad](/home/alexander/Dokumente/ChatGPT/imagery-retained-accounting/tests/retained_accounting/generation/owned_generation_delivery.d:191) hat die erforderlichen beiden Schutzteile:

1. `held = lease_` hält einen echten lokalen raster-d-Retain.
2. Der Record erhält eine separate `borrowers`-Teilnahme; `maybeRefund` wartet zusätzlich auf `borrowers == 0`.

Die `scope(exit)`-Reihenfolge ist korrekt: **zuerst `held` leeren**, danach Borrower reduzieren und erst dann möglicherweise rückbuchen. Die lokale `accounting`-Referenz und die feste Record-Tabelle halten das Accounting-Ziel während des Callbacks stabil. Der Record bleibt wegen seines Borrowers belegt und kann nicht als neue Generation recycelt werden. Ein lokaler Lease ohne Borrower hätte nur den Pixel-UAF behoben, aber vorzeitige Rückbuchung weiter erlaubt; genau diese unvollständige Reparatur wurde vermieden.

Eigene ausgeführte Zusatzfolgen:

| Folge | Während noch benötigtem Borrow | Nach letztem Borrow-Ende |
|---|---|---|
| Letzte Delivery im Callback schließen, GC, nochmals Frame lesen | Charge 64, borrowed 64, delivered 0, `free=0`; Read korrekt | Charge/borrowed 0, `free=1` |
| Inneres `withView`, darin letzte Delivery schließen; innerer Return, äußerer Read, danach Exception | Beide echten Retains/Teilnahmen halten dieselbe Generation; kein doppeltes 64-B-Charging; äußerer Read weiter korrekt | Scope-Unwind bereinigt beide Ebenen; einmalige Freigabe/Rückbuchung |
| Im Callback ursprüngliche Delivery schließen; neue Generation im selben Slot produzieren und **denselben Handle** neu befüllen; Callback gibt false zurück | Alte borrowed Generation und neue delivered Generation getrennt, Charge 128, beide Payloads ungefreit | Alte Generation frei, neue weiter 64 B charged; deren späteres Close gibt sie frei |

Auch die im Repository ergänzte Close+Exception-Probe besteht. Der Reentranzfehler des Ausgangsstands ist am geprüften Endstand **behoben**. Für diese seriellen Folgen habe ich keinen weiteren Borrower-Lifetime-Blocker gefunden.

[borrow_escape.d](/home/alexander/Dokumente/ChatGPT/imagery-retained-accounting/tests/retained_accounting/generation/borrow_escape.d:8) scheitert unter allen sechs Compilern konkret an `assigning scope variable view to escaped with longer lifetime`. Das ist der beabsichtigte DIP1000-Grund, keine fehlende Abhängigkeit oder zufälliger Linkfehler. Eine eigene eng verwandte [Positivkontrolle](/tmp/imagery-retained-followup/borrow_positive.d) konsumiert den Frame nur im Callback und kompiliert auf allen sechs. `raw_escape` scheitert konkret am privaten `lease_`, `copy_negative` an deaktiviertem Postblit.

Die negativen Tests qualifizieren diese konkreten Formen bei aktiviertem DIP1000. Sie sind kein universeller Beweis für jede denkbare Delegate-/Container-/Adapter-Escape-Form und keine Freigabe beliebiger heapgespeicherter Ownership. Die nun separat geprüfte Reentranz zeigt gerade, warum ein Compile-Negativtest allein keine vollständige Borrow-Lifetime-Garantie war.

## Prüfung 5: Glaubwürdige Charges, Mengen und Kosten

Die korrekte Mengenbeziehung im geschlossenen Protokoll lautet nun:

`retained generations = cache-held ∪ subscriber-held ∪ borrower-held`

Cache-, Delivered- und Borrowed-Zähler überlappen. Ihre Summe wäre falsch; jeder Getter zählt eine betroffene Generation einmal, nicht pro Handle oder verschachteltem Borrow. Reservations sind eine getrennte Phase. Im beendeten Übergang entspricht `charged` der Summe der Reservations und der retained Generation-Charges.

Mit den **tatsächlich verwendeten** `peakMetadata = retainedMetadata = 0` sind die beobachteten Payload-Zahlen stimmig: A mit zwei Subscribern 64 B; A/B/C zusammen 192 B; Close nur eines A-Subscribers ändert A-Charge nicht; ein nur vom Callback gepinnter A-Frame bleibt borrowed/retained 64 B, obwohl delivered/cache bereits null sind. Die 127/128-Grenze qualifiziert die 128-B-**Reservierungspolitik**.

Wichtige Einschränkungen:

- **Nichtnull Metadaten:** `deliveredCharge = retainedPayloadBytes + retainedMetadata`, und die `*PayloadBytes`-Getter summieren `deliveredCharge`. Die eigene Probe mit 64-B-Payload und 4 B retained Metadata liefert folgerichtig **68** aus Cache/Delivered/Retained-`PayloadBytes`. Das sind Charges einschließlich Zuschlag, keine reinen Payloadgrößen. Für den Null-Zuschlag-Proof kein Blocker; für allgemeine reine Payload-Claims müssen separate Felder/Getter oder andere Namen verwendet werden. Dasselbe Grundproblem gilt für den Borrowed-Getter.
- **Reserviert ist nicht allokiert:** `fresh` erzeugt direkt 64 B gepackten Output und keinen zusätzlichen vierplanigen Scratch. 128 B ist daher ein geprüftes Policy-/Arithmetikbudget, kein beobachteter tatsächlicher 128-B-Allokationspeak eines realen Compositors. Die Probe belegt weder malloc-Reservierung noch dessen Verfügbarkeit noch native Failure-Rollback aller Importstufen.
- **Metadaten liegen außerhalb dieses Payloadbudgets:** In allen zwölf Basis-Runs wurden 256 B `GC.stats.allocatedInCurrentThread` bei Cache-/Accounting-Konstruktion beobachtet, `GenerationDelivery.sizeof = 24 B`, `GenerationCache.sizeof = 56 B`; der separate 20.000-malige Deliver/Close-Loop hatte jeweils **0 zusätzliche Thread-GC-Bytes**. Das schließt keinen gesamten nativen/Allocator-/GC-Overhead ein und garantiert keine zeitnahe GC-Metadatenfreigabe. Ein Cache mit Capacity 128 hat deshalb keinen belegten 128-B-Gesamtspeicherbedarf.

Die Kostenmessung ist als lokale Research-Beobachtung brauchbar: drei Warm-up-, fünf gemessene Runden à 20.000 Operationen, laufzeitwirksame Sample-/Checksum-Prüfung, separater Formatierungs-freier GC-Loop. Die Modi umfassen jeweils Acquire/Read/Release, nicht isoliert einen nackten Retain. Raw-Kopie verwendet ein separates Payload mit gleichen Samples; keine allgemeine Gleichsetzung der semantischen Arbeit.

Exemplarische **lokale** Release-Mediane aus dieser unabhängigen Ausführung, ns je kombinierter Operation:

| Compiler | Raw copy/read/release | Cache-deliver/read/close | Explicit-retain/read/close |
|---|---:|---:|---:|
| DMD 2.111.0 | 50.595 | 106.680 | 72.105 |
| DMD 2.112.1 | 51.290 | 104.130 | 74.785 |
| DMD 2.113.0 | 38.335 | 84.920 | 57.520 |
| LDC 1.41.0 | 3.665 | 16.875 | 18.335 |
| LDC 1.42.0 | 3.665 | 17.525 | 15.130 |
| LDC 1.43.0 | 3.675 | 20.500 | 16.400 |

Diese Zahlen sind **kein stabiler Performancevergleich oder XPS-Release-Gate**: Compilerläufe wurden teilweise gleichzeitig ausgeführt, Modireihenfolge ist fest statt rotiert, die fünf Zeiten werden zur Ausgabe sortiert, und es fehlen kontrollierte Host-/Prozesswiederholungen. Daraus leite ich keine Performance-Neutralität, exakten Overheadquotienten oder universelle Regression ab. Die Kosten existieren sichtbar und der begrenzte GC-Befund ist separat belegt. `withView`-/Borrower-Overhead selbst wird durch die drei Sample-Pfade nicht separat vermessen.

## Prüfung 6: Welche Forschungsfrage ist beantwortet, was bleibt minimal erforderlich?

Folgende eng gefasste Entscheidung kann #74 jetzt nachvollziehbar beantworten:

> **ADAPT:** Für frisch selbst produzierte, vollständig bekannte SRgba8-Payloads kann imagery eine serielle, geschlossene Delivery-Grenze mit voneinander unabhängig haltbaren move-only Handles, Cache-Eviction und exakter Rückbuchung der bekannten Payload-Charge aufbauen. Echte raster-d-Leases bleiben die alleinige Raster-Ownership. Cache-, Subscriber- und vorübergehende Callback-Borrow-Teilnahmen werden getrennt geführt; Rückbuchung erfolgt erst nach deren letzten tatsächlichen Lease-Drops. Dafür wird weder ein öffentlicher Refcount-Snapshot noch ein eigener Release-Callback benötigt.
>
> **DEFER:** Production-Aufnahme, allgemein zugängliche Adoption beliebiger Leases, frei ausgegebene Raw-Leases mit exakter letzter Fremdfreigabe, Thread-Sicherheit und All-in-Residenz bleiben unqualifiziert.

**Für genau diese Research-Disposition fehlt nach dem Fix kein weiterer zwingender Minimalversuch.** Sie sollte allerdings den geprüften Commit, Null-Metadaten-Zuschläge und die Producer-/Größenbindung ausdrücklich nennen. Der zunächst fehlende minimale Reentranznachweis liegt nun inklusive zusätzlicher unabhängiger Varianten vor.

Die folgenden weitergehenden Aussagen hätten jeweils einen noch fehlenden konkreten Nachweis; sie sollten als spätere Integrations-/Produktionsarbeit geführt werden, nicht stillschweigend in das bestandene Research-Ergebnis hineinrutschen:

| Weitergehender Claim | Noch nötiger kleinster spezifischer Nachweis/Vertrag |
|---|---|
| Reine Payload-Getter auch bei Metadata-Zuschlägen | Getter gegen bekannte 64 B + nichtnull Zuschlag prüfen und Payload vom Charge trennen oder Benennung einschränken. Das Gegenbeispiel liegt bereits vor. |
| Sicherer allgemeiner `adoptCompleted` | Größen-/Provenienzbindung an eine kontrollierte Producer-Capability; Tests mit versteckter Kopie, falscher Größe und gleicher physischer Ressource in mehreren Generationen. Der aktuelle Eingang kann dies nicht beweisen. |
| Tatsächlicher Owned-Compositor-Peak / vollständige Failure-Semantik | Reale Scratch-/Output-Koexistenz und gezielte Allokations-/Importfehler vor/nach Commit; explizite Disposition/Cleanup-/Charge-Traces. Error-Level Control-Block-OOM getrennt von recoverable Result-Fehlern. |
| Vollständiger Request-Cancel-Vertrag | Tatsächlicher Publish-vs-Cancel-Ordnungspunkt mit genau einem terminalen Ergebnis und Classified-Failure-Callbacks. Die aktuellen manuellen Abort/Close-Folgen belegen Cleanup-Reihenfolgen, keinen allgemeinen Scheduler. |
| Production-Threading, Container/Result-Komposition oder robuste Performance | Reale vorgesehene Speicher-/Synchronisationswege und repräsentativer Consumer auf kontrolliertem Messhost; nicht aus Stack-RAII/Thread-GC-Messung ableiten. |

Das ist ein Abschluss der **begrenzten Machbarkeitsfrage mit dokumentierter Defer-Entscheidung**, kein automatischer Issue-Close, Merge oder API-Promoting. Ich habe keine GitHub-Mutation vorgenommen.

## Prüfung 7: Artefakte und Reproduktion

- [Unveränderter getesteter Source-Snapshot](/tmp/imagery-retained-followup/snapshot/owned_generation_delivery.d), [Snapshot-App](/tmp/imagery-retained-followup/snapshot/app.d).
- [Eigene Runtime-Fixtures](/tmp/imagery-retained-followup/targeted.d), [positive Borrow-Kontrolle](/tmp/imagery-retained-followup/borrow_positive.d).
- [Vollständige Matrix/Kommandos](/tmp/imagery-retained-followup/results.json), [separate Diagnose-/Markerprüfung](/tmp/imagery-retained-followup/diagnostic-audit.json), [Source-Identität](/tmp/imagery-retained-followup/source-identity.json), [Compiler-/Hostversionen](/tmp/imagery-retained-followup/versions.json).
- Je Compiler liegen Build-/Run-/Compile-Logs und ausgeführte Binaries in einem eigenen Unterverzeichnis. Vorläufige Setup-/Zwischenstand-Fehlläufe sind separat archiviert und in keinem PASS-Zähler enthalten.

Reproduktion ausschließlich unter `/tmp`, ohne DUB:

```sh
python3 /tmp/imagery-retained-followup/verify.py
```

Der Runner ist auf den genannten Commit gepinnt. Keine Sourceänderungen, keine DDox-Builds, keine DUB-Aufrufe oder globalen DUB-Mutationen. Der gelesene Arbeitsbaum hatte vor und nach den Prüfungen ausschließlich das bereits vorhandene ungetrackte `dub.selections.json`; parallel vom User vorgenommene Research-Commits wurden separat berücksichtigt. Alle von mir geschriebenen Fixtures, Snapshots, Logs und Berichte liegen unter `/tmp`.

## Anhang: Gezielter Namens-/Zuschlagsabgleich am 2026-12-08

Geprüfter neuer Stand: **`86a7b3cdba885385fb79e7dcc56db0ba04824f0e`**. Dieser Anhang erledigt die oben für `ac1df5d` dokumentierte Accessor-Bezeichnungsgrenze; die übrigen Grenzen und die Research-Disposition bleiben bestehen.

Die fünf Beobachter heißen jetzt `cacheChargeBytes`, `deliveredChargeBytes`, `borrowedChargeBytes`, `reservedChargeBytes` und `retainedChargeBytes`. Das bezeichnet die vorhandene Rechnung einschließlich deklarierter Buchungszuschläge korrekt. Der Kommentar erklärt Zuschläge und überlappende Mengen; die neue Fixture grenzt sie ausdrücklich von Allocator-Messung/RSS ab. Nach Abgleich ohne Kommentare/Whitespace ist der Generation-Code gegenüber `ac1df5d` ausschließlich umbenannt; der Ownership-/Borrower-/Refund-Pfad ist identisch. `owned_payload_budget.d` einschließlich `OwnedPayloadPlan.retainedPayloadBytes` ist unverändert. Dort bleibt der Payload-Name sachlich richtig.

Die neue Funktion `surchargeIsNotPixels` wurde aus dem unveränderten Source-Snapshot in einer eigenen `/tmp`-Main **allein** ausgeführt: DMD **2.111.0 Release**, `-de -preview=dip1000 -O -release -boundscheck=on -inline`, vorhandene lokale Importpfade, echter Free-Witness. **PASS**:

- Reservation: **160 = 128 Payload-Plan-Peak + 32 deklarierter Peak-Zuschlag**.
- Nach Publication: Cache-Charge **80**, Delivered-Charge **80**, Retained-Union **80 = 64 Payload-Bytes + 16 Retained-Zuschlag**; die überlappenden Cache-/Delivered-Werte werden nicht addiert.
- Nach Eviction und erstem Subscriber-Close: weiter **80** retained und Tag 17 noch ungefreit.
- Nach letztem Close: Charge **0**, Tag 17 genau einmal tatsächlich freigegeben. Die zugehörige Producer-Allokation umfasst unverändert **64 B**, also 16 SRgba8-Samples; der Zuschlag erzeugt keine zusätzliche Pixelallokation.

Eine kleine verbleibende Wortlautpräzisierung im Fixture-Kommentar: `64 requested pixels` sollte `64 requested pixel bytes` heißen. Gemeint sind 64 Bytes, **nicht 64 Pixel**. Code, Zahlen und Charge-Namen sind korrekt; dieser Wortlaut ist kein Protokollblocker.

**Die Accessor-Semantik ist damit passend benannt und der Nichtnull-Zuschlagsfall gezielt bestätigt.** Keine Wiederholung der Sechs-Compiler-Matrix und keine Übertragung ihres früheren PASS auf den neuen Commit: Dieser Nachweis umfasst ausdrücklich nur den Namens-/Semantikvergleich und den einzelnen DMD-2.111-Release-Fall. Belege: [Snapshot und Commands/Hashes](/tmp/imagery-retained-followup/charge-names/result.json), [Run-Log](/tmp/imagery-retained-followup/charge-names/step2.log), [ausgeführte reduzierte Main](/tmp/imagery-retained-followup/charge-names/surcharge_app.d). Keine Repository-Sourceänderung, kein DDox und kein DUB-Aufruf.

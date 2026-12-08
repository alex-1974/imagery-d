# Unabhängige Machbarkeits-/Vertragsprüfung: imagery-d #74

Stand: 2026-12-07. Auftrag: read-only Review; ausschließlich isolierte Versuche unter `/tmp/imagery-retained-review`. Keine Produktionsänderung, kein DDox-Build, kein DUB-Aufruf und keine Änderung globaler DUB-Einstellungen oder des Package-Caches.

**Die wörtliche Hauptfrage ist für die geprüfte raster-d-Version 0.5.5 mit Nein zu beantworten:** Es gibt keinen öffentlichen Weg, einen eigenen Release-Callback in `OwnedByteResource` zu installieren. Der dafür erforderliche Adoptionseinstieg und die Callback-Metadaten sind `package(raster)`. Das wurde durch echte externe Compile-Negativtests unter DMD und LDC bestätigt.

**Eine engere, geschlossene Delivery-Lösung ist dagegen machbar:** frische eigene Producer-Allokation über `tryAdoptMallocResource`, ausschließlich bekannte Cache-/Subscriber-Leases, unabhängig lebende move-only Delivery-Handles und Rückbuchung nach dem letzten kontrollierten Release. Ein eigener Callback oder ein öffentlicher Fremdrefcount ist dafür nicht notwendig. Die lokale Probe belegt zwei Subscriber, Eviction, getrennte A/B-Charges und tatsächliche Payload-`free`-Aufrufe. Sie ist kein Produktions-API- oder vollständiger Budgetnachweis. Ein unregistrierter zusätzlicher Lease widerlegt die gleiche Rückbuchungsregel sofort, sobald die Provenienzgrenze geöffnet wird.

## Prüfung 1: Issue, historische Evidenz und Workspace-Vertrag

Die [GitHub-Issue #74](https://github.com/alex-1974/imagery-d/issues/74) und alle 51 Kommentare wurden über den GitHub-Connector read-only abgerufen; Issue-Beschreibung und für Ownership/Delivery relevante Kommentare wurden ausgewertet. Im gelesenen Snapshot: offen, zuletzt aktualisiert am 2026-11-23. Die aktuelle Beschreibung verlangt die Trennung von Cache-Charge, bekannten Delivered-Charges, tatsächlicher Ressourcenlebensdauer und konservativer Obergrenze; sie verlangt keinen öffentlichen Refcount. Ihr aktueller Baseline-Pin ist 0.5.5, während historische Abschnitte und Versuche auf 0.2.0 beruhen. Snapshot und Kommentare liegen im Versuchsverzeichnis.

Die verlangte [historische Vertragsnotiz](https://github.com/alex-1974/imagery-d/blob/47add6dce02b04d2071e06e62c4955c78967dc8d/docs/research/m3-rgba-closed-lease-retention-contract.md) wurde tatsächlich mit `git show` aus `/home/alexander/Dokumente/ChatGPT/imagery-open-issues` gelesen, nicht aus einem möglicherweise veränderten Arbeitsbaum. Commit: `47add6dce02b04d2071e06e62c4955c78967dc8d`, 2026-10-14. Sie beweist private Cache-/Subscriber-Slots und beschränkt ihre Aussage ausdrücklich auf kontrollierte Leases. Insbesondere liefert sie keinen eigenen öffentlichen Release-Callback und keine allgemeine Beobachtung fremder Owner.

Spätere Kommentare dokumentieren bereits stärkere historische Versuche: [unabhängige move-only Handles](https://github.com/alex-1974/imagery-d/issues/74#issuecomment-6167500236), [mehrere Generationen](https://github.com/alex-1974/imagery-d/issues/74#issuecomment-6185849820), [serielle Cancellation](https://github.com/alex-1974/imagery-d/issues/74#issuecomment-6186264748) und [native Allokationsereignisse](https://github.com/alex-1974/imagery-d/issues/74#issuecomment-6188839087). Diese Aussagen wurden als Issue-Evidenz gelesen; die dort genannten Archive, Benchmarks und historischen CI-Läufe wurden in diesem Review **nicht** erneut ausgeführt oder unabhängig revalidiert. Die neue lokale Probe ist davon getrennt und verwendet 0.5.5.

Auch [raster-d #250](https://github.com/alex-1974/raster-d/issues/250) und seine beiden Kommentare wurden gelesen. Die [korrigierte Abschlussentscheidung](https://github.com/alex-1974/raster-d/issues/250#issuecomment-6436094025) verwirft/vertagt einen öffentlichen Refcount-Snapshot. Sie unterscheidet ihn ausdrücklich von einer echten Lifecycle-Benachrichtigung.

Gelesen wurden die Root-AGENTS beider imagery-Checkouts, Workspace-README und relevante Abschnitte aus ROADMAP, DESIGN_PRINCIPLES, DLANG_PRACTICES, RESEARCH, QUALITY_GATES, GIT_GITHUB_WORKFLOW, REPOSITORY_STANDARD und TOOLCHAIN_ISSUES. Wesentlich: Ownership nicht duplizieren; `const`/Writable nicht mit Exklusivität verwechseln; fremde Borrow-Pointer nicht durch No-op-Deleter als Owner verkleiden; `.init`, `ref`/`out`, Move/Kopie und negative Borrow-Fälle prüfen; Claims nur im belegten Umfang formulieren. Die D-Copy-Caveats sowie TC-0020 bis TC-0022 verbieten die Übertragung einfacher Handle-Proben auf beliebige Container-/Result-Kompositionen.

Das aktuelle [M2-ADR](/home/alexander/Dokumente/ChatGPT/imagery-d/docs/adr/0003-source-cache-pipeline-architecture.md) wurde insbesondere in §§13, 18, 23–24 und 30 geprüft: eigener Custom-Deleter-Import ist nur eine mögliche zukünftige Erweiterung; Eviction entfernt nur den Cache-Retain; Subscriber-Cancel und Production-Cancel sind verschieden; bereits gelieferte Ergebnisse anderer Subscriber bleiben gültig; ein Backing wird nicht wegen mehrerer Retains mehrfach belastet.

## Prüfung 2: Tatsächliche öffentliche APIs von raster-d 0.5.5

Geprüfte Quelle: `/home/alexander/.dub/packages/raster-d/0.5.5/raster-d`, `dub.json` nennt Version `0.5.5`. Es ist kein Git-Checkout; eine unverifizierte Tag-/Commitidentität wird nicht behauptet. Die gelesenen Dateien sind zusätzlich mit SHA-256 im Versuchsverzeichnis erfasst.

| API / Symbol | Tatsächlicher Vertrag und Sichtbarkeit |
|---|---|
| `OwnedByteResource` | Öffentlich, move-only (`@disable this(this)`), genau eine Release-Verpflichtung; Destruktor `@trusted nothrow @nogc`; öffentlich beobachtbar: `ownsResource`, `byteLength`. [Quelle](/home/alexander/.dub/packages/raster-d/0.5.5/raster-d/source/raster/owned_resource.d:35) |
| `bool tryAdoptMallocResource(void* base, size_t byteLength, ref OwnedByteResource owned) @system nothrow @nogc` | Öffentlich. Erfordert eigene vollständig gültige malloc/free-kompatible und schreibbare Allokation. Null-Basis oder belegter Token werden abgewiesen. Installiert intern **fest** `releaseMallocResource`, mit `releaseContext = null`; kein Callback-Parameter. [Quelle](/home/alexander/.dub/packages/raster-d/0.5.5/raster-d/source/raster/owned_resource.d:368) |
| `tryAdoptResourceEntryAssumeOwned(ResourceEntry, ref OwnedByteResource)` | **`package(raster)`**, kein öffentlicher Ausweg. [Quelle](/home/alexander/.dub/packages/raster-d/0.5.5/raster-d/source/raster/owned_resource.d:273) |
| `ReleaseFn`, `ResourceEntry`, `ResourceAccess` | **`package(raster)`**. Die interne Callback-Signatur lautet `void function(void* context, void* base, size_t byteLength) nothrow @nogc`. Das Vorhandensein im Quelltext macht sie nicht öffentlich. [Quelle](/home/alexander/.dub/packages/raster-d/0.5.5/raster-d/source/raster/resource.d:20) |
| `OwnedByteResource.resourceAccess`, `.resourceBase`, `.relinquishResource` | Ebenfalls **`package(raster)`**; Zugriffsspezifikation ab Zeile 159. Kein öffentliches Umbiegen des Tokens. [Quelle](/home/alexander/.dub/packages/raster-d/0.5.5/raster-d/source/raster/owned_resource.d:159) |
| `OwnedRasterImportResult tryImportOwnedRaster(T)(ref OwnedByteResource resource, scope const(PlaneByteLayout)[] planes, Region2D residentRegion, ref RasterLease!T lease) @safe` | Öffentlich. Output muss leer sein. Erfolg disarmiert Token und überträgt Ownership; Pre-Commit-Fehler erhält Token/Output; regulärer Post-Commit-Fehler meldet freigegebene Ressource. Nicht `nothrow` und nicht `@nogc` deklariert. [Quelle](/home/alexander/.dub/packages/raster-d/0.5.5/raster-d/source/raster/import_owned.d:429) |
| `OwnedRasterResourceDisposition` | Öffentlich: `unchanged`, `transferredToLease`, `releasedAfterCommit`; Import-Disposition, kein späteres Last-Release-Event. `OwnedRasterImportResult.init` ist Fehler. [Quelle](/home/alexander/.dub/packages/raster-d/0.5.5/raster-d/source/raster/import_owned.d:95) |
| `RasterLease!T` | Öffentlich; Kopie hält dasselbe Backing. Nichtatomarer Retain; keine implizite Thread-Synchronisation. [Quelle](/home/alexander/.dub/packages/raster-d/0.5.5/raster-d/source/raster/backing.d:556) |
| `RasterLease.view()` | Öffentlich, `return @trusted nothrow @nogc`; nichtbesitzender Read-only-Borrow, an Lease gebunden. `.init` liefert inert View. [Quelle](/home/alexander/.dub/packages/raster-d/0.5.5/raster-d/source/raster/backing.d:657) |
| `RasterLease.tryWritableView(out bool success)` | Öffentlich, `return @trusted nothrow @nogc`; Writable ist ausdrücklich keine Einzigartigkeit, Exklusivität oder No-alias-Garantie. [Quelle](/home/alexander/.dub/packages/raster-d/0.5.5/raster-d/source/raster/backing.d:719) |
| `RasterLease.hasBacking`, `.tryPhysicalResourceBytes` | **`package(raster)`**. Weder Fremdrefcount noch öffentlich nutzbare allgemeine physische Byteabfrage. [Quelle](/home/alexander/.dub/packages/raster-d/0.5.5/raster-d/source/raster/backing.d:586) |

Die Package-Root-Exporte bestätigen nur `OwnedByteResource`/`tryAdoptMallocResource` und den beschriebenen Import, keinen Callback-Einstieg. Ein Scan der Adoption-/Release-Verwendungen in den übrigen Source-Modulen ergab keinen alternativen öffentlichen Callback-Fabrikpfad. Die externe Negativprobe verwendet `module review.callback_negative`, **nicht** einen vorgetäuschten Modulnamen unter `raster.*`.

Intern ruft `RasterBacking.~this` die registrierten Resource-Release-Funktionen auf und gibt anschließend Descriptor-/Resource-Metadaten frei. Das ist Quellvertragsprüfung, kein Zugriff des Testprogramms auf private Control-Blöcke. Der interne malloc-Callback ruft `free(base)` auf. Der Control-Block wird erst danach freigegeben. Daher wäre ein hypothetischer Payload-Callback noch kein Ereignis „sämtliche Metadaten ebenfalls freigegeben“.

## Prüfung 3: Serielle, geschlossene Provenienz-/Handle-Grenze

Ein tragfähiger Entwurf braucht folgende explizite Grenzen:

1. **Nur frische Producer-Ressourcen aufnehmen.** Größen-/Overflow-Prüfung und Reservierung vor Allokation; genau eine neue Allokations-ID/Generation, bekannter angeforderter Byteumfang, keine noch lebende fremde Ressource als angeblich exklusiv adoptieren. Bei bereits fremd besessenem Input entweder kopieren und die Kopie als neues Payload separat belasten oder nur konservativ reservieren. Ein unbekannter Input bleibt unbekannt.
2. **Physische Ownership vollständig raster-d überlassen.** Token einmal öffentlich importieren. Producer-Temporaries durch Move/Destruktion ausräumen, bevor „nur Cache und Subscriber existieren“ gelten darf. Cache und jedes Delivery halten echte `RasterLease!T`; Accounting-Metadaten implementieren keinen RasterBacking und keinen Raster-Refcount.
3. **Delivery als unabhängig haltbaren Wert ausgeben.** Implizite Kopie deaktivieren; optional `tryRetain(ref emptyOutput)` als explizite Transaktion mit weiterer echter RasterLease. Move überträgt die bestehende Teilnahme. Read-only-Zugriff über Sample-Kopie oder qualifizierten leasegebundenen Borrow. Keine rohe Lease, Pointer, Writable-Capability oder frei speicherbare interne Closure exportieren. Das ist langfristige Delivery, nicht ein Ersatz durch ausschließlich synchrone Cache-Callbacks.
4. **Accounting-Metadaten stabil halten.** Generation-ID und Teilnehmer-IDs unabhängig vom Cache-Slot; Slot-Reuse darf die alte Generation nicht umetikettieren. Ein stabiler Kontrollrecord darf ausschließlich Metadaten halten und z.B. durch eine von Cache/Handles gehaltene Metadatenreferenz leben. Er darf nicht beim Cache-Destruktor verschwinden. Dafür fallen echte Metadatenkosten an. Stack-Pointer auf Records sind nur unter ausdrücklicher übergeordneter Lebensdauer zulässig.
5. **Seriell abschließen.** Cache-Eviction droppt nur seinen echten Lease. Handle-`close` disarmiert den Handle, droppt seinen echten Lease, entfernt danach seine bekannte Accounting-Teilnahme und bucht nur beim Ende aller bekannten Retains und Producer-Temporaries zurück. Destruktor verwendet denselben Pfad. Keine Reentranz in halbfertige Zustände. Cancel/Publication haben einen seriellen Ordnungspunkt; Cancel eines Requests widerruft keinen bereits gelieferten fremden Handle.

Die Teilnahmezählung ist damit eine Buchführung über vollständig kontrollierte API-Handlungen, **kein Messwert von raster-d**. Die Schlussfolgerung „letzter tatsächlicher Owner“ folgt nur aus Provenienz plus vollständigem Handle-Abschluss. Sie gilt weder für eine beliebig hereingereichte Lease noch nach irgendeinem Owner-Export.

Die lokale Probe implementiert bewusst einen kleineren Ausschnitt: drei feste Records, bis zu zwei Subscriber je Record, move-only Handles, Sample-Zugriff und stabile übergeordnete Registry auf dem Stack. Handles überleben Producer-Funktionen und die Entfernung aller Cache-Retains. **Nicht implementiert/belegt** sind eine nach Cache-Objektzerstörung selbsttragende Metadatenlebensdauer, explizites Retain aus einem bereits evicteten Handle oder eine vollständige öffentliche `@safe`-Factory. Registry darf in dieser Probe weder vor Handles sterben noch mit lebenden Handles verschoben werden. Die wenigen `@safe`-Methoden/Nega­tivproben machen diese Systemgrenze nicht automatisch sicher. Der Entwurf oben benennt die zusätzlich erforderliche stabile Metadatengrenze; die historischen Kommentare berichten verwandte Lösungen, ohne hier neu qualifiziert zu sein.

## Prüfung 4: Beweisbare Zähler und tatsächlich ausgeführte Gegenproben

Für jede selbst produzierte Generation `g` ist `P[g]` die bekannte angeforderte Allokationsgröße, nicht aus `width*height` erschlossene Gesamtresidenz. `C[g]` bezeichnet einen bekannten Cache-Retain, `S[g]` die Menge aktiver bekannter Delivery-Teilnahmen und `T[g]` kontrollierte in-flight/temporäre Retains.

| Größe | Was exakt bezeichnet werden kann |
|---|---|
| Cache-Charge | Summe `P[g]` für Generationen mit Cache-Mitgliedschaft; keine Aussage über alleinige Ownership. |
| Delivered-Charge | Summe `P[g]` für Generationen mit mindestens einem bekannten Delivery; getrennt von der Anzahl ihrer Handles. |
| Retained-Payload-Charge | Summe `P[g]` über die **Vereinigung** der durch `C`, `S` oder `T` gehaltenen Generationen; Cache+Delivered nicht unbereinigt addieren. |
| Reservierung | Separat noch nicht committedes Produktionsbudget einschließlich tatsächlich erforderlicher Scratch-/Übergangsressourcen; erst bei bereinigtem Übergang in Retained-Charge überführen. |
| Physische Payload-Freigabe | Im Versuch: `free` erreichte den exakt zuvor markierten Allokationspointer und kehrte zurück. Ohne öffentlichen Callback kein direktes Production-Event für fremde Backings. |
| Gesamtresidenz / RSS | Nicht bestimmt: Allocator-Overhead, Fragmentierung, raster-Metadaten, GC, andere Threads, fremde Backings und OS-Residenz sind nicht aus diesen Zählern ableitbar. |

Ein C-Linker-Wrapper `--wrap=free` beobachtet ausschließlich Testereignisse. Er ersetzt keine Release-Policy, gibt jeden Pointer an das echte `free` weiter und zählt nur acht vorher markierte Payload-Allokationen. Das Testprogramm verwendet für Ownership ausschließlich öffentliche raster-d APIs; der Wrapper ist **separate native Testinstrumentierung**, kein öffentlich angebotener OwnedByteResource-Callback. Keine symbolische Refcount-Introspektion, kein eigener Rasterowner, kein Schreiben nach `raster.*`.

Ausgeführte deterministische A/B-Teilfolge mit 4×4 RGBA-POD-Payloads à 64 B:

| Ereignis | Retained-Payload-Charge | Beobachtete A-/B-Payload-Frees |
|---|---:|---|
| A produzieren, zwei Subscriber liefern | 64 B | 0 / 0 |
| A evicten; beide vollständig lesen | 64 B | 0 / 0 |
| B produzieren und liefern; alle Cache-Retains entfernen | 128 B | 0 / 0 |
| Subscriber A1 schließen; A2 liest weiter | 128 B | 0 / 0 |
| A2 bewegen und schließen | 64 B | 1 / 0 |
| Letzter B-Handle verlässt Scope | 0 B | 1 / 1 |

Außerdem bestanden: doppelte Close-/Eviction-Abweisung, belegter Delivery-Output, verweigerte Slot-Neubelegung bei lebender Generation, Reuse nach Release, `.init`-Handle, Pre-Commit-Layoutfehler mit unverändert armed Token, Nonempty-Import-Output mit erhaltener alter Lease und unverändertem Kandidatentoken sowie Null-Adoption ohne Tokenverlust.

Gefährliche Annahmen wurden konkret falsifiziert:

- **„Letzter bekannter Lease reicht auch bei offener Grenze.“** Zusätzliche unregistrierte öffentliche Lease-Kopie hält das Payload nach Drop des kontrollierten Owners weiter. `free` folgt erst beim Drop der zusätzlichen Kopie.
- **„Writable/Read-only beweist Exklusivität/Unveränderlichkeit.“** Während zwei echte Leases leben, gelingt `tryWritableView`; eine Änderung darüber ist im Read-only-View des anderen Owners sichtbar.
- **„Leere Geometrie bedeutet keine physische Ressource.“** Erfolgreicher Import einer 64-B-Allokation mit Region 0×0 hat `view.empty == true`, hält aber weiter die Ressource und eine Plane. Erst Lease-Drop ruft `free` auf. `.empty` eignet sich nicht als Freigabesignal oder allgemeiner Test auf leeren Import-Output.
- **„Eigenen Release-Callback kann imagery öffentlich setzen.“** Beide Compiler weisen den externen Zugriff auf Adoption und Resource-Typen als nicht sichtbar ab; der öffentliche malloc-Import-Kontrolltest kompiliert.
- **„Move-only-Handle darf implizit kopiert oder seine Lease herausgereicht werden.“** Jeweils separate externe Compile-Negativfixtures werden abgewiesen. Die DIP1000-Probe verbietet zusätzlich einen aus einem lokalen/by-value Lease zurückgegebenen Borrow; der lokale `scope`-Kontrollfall kompiliert. Das qualifiziert nur diese konkreten Formen.

Gemessene statische Größen auf dieser x86-64-Konfiguration: `Delivery.sizeof = 24 B`, Registry mit drei Records `72 B`. Kein per-Delivery Heap-Objekt in dieser Probe. Das sind Typgrößen, **keine gemessenen gesamten Allokationskosten oder Budgetobergrenzen**. Keine Latenz-, XPS- oder All-in-Memory-Behauptung.

## Prüfung 5: Konkret notwendige weitere Consumer-/Failure-/Alias-/Copy-/Canceltests

Die folgenden Gates sind vor einer Produktionsaufnahme erforderlich; soweit oben nicht ausdrücklich ausgeführt, bleiben sie **offen**:

| Testgruppe | Konkrete Anforderungen |
|---|---|
| Unabhängige Consumer | Wirkliches `SRgba8` aus dem vorgesehenen Producer; zwei voneinander getrennte Consumer überleben Producer und Cache-**Objekt**; jeder hat eigene RAII/Close-Reihenfolge. A/B/C in demselben Cache-Slot bei weiter lebenden alten Generationen, zusätzlicher Slot und gemeinsames Budget. Explizites Retain aus evictetem Delivery. Metadaten überleben Cache auch ohne globalen Owner. |
| Budget/Identität | Exakte Kapazitätsgrenze und ein Byte darunter; ablehnen vor teurer Arbeit und unveränderte Outputs/Charges. Peak umfasst A+B plus Scratch/neues Payload. Ein Backing bei mehreren Handles/Planes nur einmal, Padding/Stride/ROI nicht wegzählen. Unterschiedliche frische Allokationen nicht wegen gleichen Inhalts oder recycelter Adresse vereinigen. Generation-/Subscriber-ID-Reuse, stale ID und ID-Overflow. |
| Native Failure | Erste Producer- und Scratch-Allokation, temporäre Import-Descriptors vor Commit sowie Resource-/Descriptor-Tabelle nach Commit gezielt scheitern lassen. Jede Fehlerstufe auf Token, Output, Pending-Charge und markierte tatsächliche Frees prüfen. `unchanged` nicht rückwirkend als bereits freigegeben behandeln; `releasedAfterCommit` nicht erneut freigeben. Publikationsfehler nach erfolgreichem Import muss lokale Lease vor Rückbuchung droppen. |
| Error-Level OOM | Control-Block-Allocation gesondert im Subprozess testen. `construction.d` dokumentiert sie ausdrücklich als Error-Level und nicht als zurückgegebenen Importfehler; `backing.d` ruft `onOutOfMemoryError`. Kein pauschales „alle OOM liefern Result/releasedAfterCommit“. Abort und Error-Unwind nicht als dieselbe recoverable Failure-Semantik behandeln. |
| Provenienz/Alias | Fremde frei kopierte Lease darf nicht als exklusiv adoptierbar gelten; Rohborrow mit No-op-Release verboten. Nach Producer-Import verbliebene Result-/Tuple-/Closure-/Cache-Temporaries aufdecken. Direkten Owner-/Pointer-/Writable-Export und Borrow-Escapes über neue Adapter negativ testen. Read-only Consumer neben Schreibalias bleibt ein verbotener Producer-/Exportfall, keine Compiler-Garantie. |
| Copy/Move/Destruction | Explizites Retain in leeren/belegten Output, Retain-Fehler-Rollback, Return-by-value/NRVO, Pass-by-value, Move nach evict, Move in belegtes Ziel, Self-Move und wiederholtes Close. Tatsächlich vorgesehene Array-/AA-/Optional-/Result-Speicherwege separat testen; keine generische Freigabe aus der einfachen Stackprobe ableiten. Heap-/GC-gespeicherte Handles benötigen definiertes explizites Close oder qualifizierte Ownership, keine zeitnahe GC-Finalisierung versprechen. |
| Cancel/Unsubscribe | Cancel vor Import, nach Import vor Publication, unmittelbar vor/nach serialisiertem Publish; pro Request genau ein terminales Ergebnis. Cancel eines Subscribers lässt andere und gemeinsame Production bei weiterer Nachfrage bestehen. Nach Publication ist Request-Cancel kein Widerruf von bereits gelieferten Handles. Subscriber-Abmeldung, doppelte Cancel-/Close-Folge, alle Interessenten weg, Publish-Failure und spätes Complete müssen deterministische Cleanup-/Charge-Spuren haben. |
| Metadaten/Threads/Kosten | Accounting-Objekt darf bei Cache-Destroy, Registry-Move oder Slot-Reallocation keine Handle-Pointer invalidieren. Reentranz separat prüfen. Entweder Threadwechsel verbieten oder jede reale Lease-Kopie/-Zerstörung gemeinsam mit Ledger-Aktionen nachweisbar serialisieren; `shared` genügt nicht. Unterstützte vollständige Compiler-/Build-Matrix, Borrow-Negative, reale Metadatenallokationen und getrennte Retain/Release-/Cache-Hit-Kosten messen. |

Ein eigener Callback würde bei einer zukünftigen öffentlichen Fähigkeit zusätzlich gültigen Context bis zum letzten Release, Kontextfreigabe genau einmal, keine Stack-/Cache-Dangling-Pointer, `nothrow @nogc`, nichtwerfenden Ledger-Update, keine Retain-Zyklen/Reentranz und klare Payload-vs-Metadaten-Reihenfolge verlangen. Ein Callback um frisch erzeugte eigene Ressourcen wäre kein allgemeiner Observer für beliebige bereits existierende fremde Leases.

## Prüfung 6: Versionen, Reproduktion und Entscheidung

Ausgeführt auf Linux x86-64, Kernel `6.17.0-22-generic`:

- DMD `2.111.0` aus `/usr/bin/dmd`.
- LDC `1.42.0`, Frontend `2.112.1`, LLVM `19.1.7`, aus `/usr/bin/ldc2`.
- C-Compiler `cc (Ubuntu 15.3.0-4ubuntu1) 15.3.0`.
- raster-d Source-Version `0.5.5`; Probe nutzt selektive Imports und direkte Compiler-`-i`-Übersetzung. Keine DUB-Auflösung und keine Mir-/color-d-Build-Abhängigkeit dieses reduzierten RGBA-POD-Tests.
- Je Compiler Debug und optimierter Release; `-de -preview=dip1000`, Release zusätzlich `-O -release -boundscheck=on`, DMD zusätzlich `-inline`. Laufzeitprüfungen verwenden `enforce`, bleiben also im Release wirksam.

Ergebnis: **4/4 ausführbare Laufzeitproben bestanden**, jede mit acht genau einmal beobachteten markierten Payload-Frees; **8/8 erwartete Compile-Ablehnungen** und **4/4 Compile-Positivkontrollen**. Alle 21 Einträge des Skripts einschließlich C-/Executable-Builds erfüllen ihre Erwartung. Keine vollständige unterstützte Sechs-Compiler-Matrix oder Separatbibliotheks-Qualifikation behauptet.

Reproduktion:

```sh
python3 ../../tests/retained_accounting/reviewer/run_checks.py
```

[Testergebnisse und vollständige Compiler-Kommandos](../../tests/retained_accounting/reviewer/results.json), [Versuchscode](../../tests/retained_accounting/reviewer/closed_delivery.d), [Test-Linker-Wrapper](../../tests/retained_accounting/reviewer/free_witness.c), [Runner](../../tests/retained_accounting/reviewer/run_checks.py), [historische Notiz](../../tests/retained_accounting/reviewer/historical-contract.md). Einzelne Build-/Run-/Compile-Logs stehen daneben. SHA-256/Versions- und Source-Provenienz werden in `provenance.json` und `SHA256SUMS` abgelegt.

Entscheidung:

- **REJECT für die konkrete Annahme „eigener OwnedByteResource-Release-Callback mit ausschließlich öffentlichen 0.5.5 APIs“.** Dokumentierter, extern reproduzierter API-Blocker; kein Zugriff über vorgetäuschte Package-Mitgliedschaft, Struct-Layout-Tricks oder fremde Owner nötig/zulässig.
- **ADAPT / machbar für den kontrollierten seriellen Delivery-Vertrag.** Physische raster-Ownership bleibt original, mindestens zwei langlebige Handles und korrekte Payload-Rückbuchung sind in der geschlossenen Teilmenge belegbar. Es braucht keinen öffentlichen Refcount-Snapshot. Die noch offenen Consumer-/Metadaten-/Failure-/Kosten-Gates verhindern eine Produktionsaufnahme allein aufgrund dieses Reviews.
- **DEFER für exakte allgemeine Fremdlease-Residenz und All-in-Speicherbudget.** Falls freie rohe Lease-Ausgabe fachlich notwendig bleibt: konservative Reservierung ausdrücklich als Obergrenze ausweisen. Falls eine echte Freigabebenachrichtigung für solche Fälle erforderlich wird, kleinsten eigenen Lifecycle-/Adoptions-Vertrag separat begründen; hier wurde kein fremdes Issue eröffnet oder Code geändert.

Die schmutzigen Arbeitsbäume wurden nicht bereinigt, gestasht, umgeschaltet oder beschrieben. Gelesene HEADs: imagery-d `fee03dcd648eed913999b60127ae7d90cc4719ec`, imagery-open-issues `6e3f85688de8aa70d8ef92fe4785893ada554b8b`. Alle von diesem Review erzeugten Dateien und Compileroutputs befinden sich unter `/tmp`. Parallel laufende Arbeiten wurden nicht als eigene Änderungen behandelt.

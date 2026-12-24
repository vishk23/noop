# Code-Health-Bericht 2026-12-08

Stand: `feature/ui-night-polish` @ `d36712c1e` (enthält `origin/main` @ `62751fbe5` und 33 Commits des
13.1-Zweigs), gemessen mit `Tools/code_health.py --ref HEAD` (Methodenversion 2). Vergleich mit dem Bericht vom
2026-10-14 (55 Tage); die Methode ist gleich, die Swift-Zahlen sind also vergleichbar. Seit dem 2026-10-24 ist
Android zurück und das Skript misst kein Kotlin; die Kotlin-Zahlen in diesem Bericht sind einmalig gemessen.

## Kurzfazit

Seit dem 2026-10-14 ist der Swift-Code um 120.709 Codezeilen gewachsen (knapp die Hälfte mehr) bei dreimal so
vielen eigenen Commits im Fenster, dazu kommen 199.567 Kotlin-Codezeilen außerhalb der Messung; entsprechend
stiegen die Dateien ab 1.000 Codezeilen von 33 auf 45, die Testlücken von 24 auf 39 Dateien und die Beobachter von
`Repository` von 106 auf 216. Der Umzug der Tagesanalyse in `StrandCore` hat gewirkt (`Repository` schrumpfte von
2.848 auf 2.182 Codezeilen), doch die Kerngrenze verläuft jetzt auch über 210 symbolische Links auf App-Dateien,
die der lokale Testlauf für Android nicht sieht; auf beiden Seiten liegt noch Logik außerhalb des Kerns
(Trend-Rechnung in Kotlin, das Eintragen von Essen zweimal, „wie üblich“ nur in einer iOS-View). Die
wertvollsten nächsten Schritte sind klein: den Android-Auslöser in `Tools/local-tests.sh` erweitern, AgeLess nur
für die neueste Woche lesen und Watch-Einträge erst nach dem Speichern quittieren.

## Top 10 Baustellen (Nutzen ÷ Aufwand)

### 1. Der lokale Testlauf baut Android nicht, wenn sich geteilter Kern-Code unter `Strand/` ändert

- **Fundstelle:** `Tools/local-tests.sh:43` (Android nur für `android/*`, `project.yml`, `Tools/parity_cases/*` und
  `Packages/*`); dagegen `.github/workflows/android.yml:26` und `:42` mit `Strand/**`, weil der Kern App-Dateien
  über Links in `Packages/NoopCoreJNI/Sources/NoopCore/Shared/` mitkompiliert.
- **Messwert:** Einmalig gemessen: 210 Links, davon 126 auf `Strand/AI`, 62 auf `Strand/Data`, 7 auf
  `Strand/Screens`, 5 auf `Strand/Hevy` und 4 auf `Strand/Forge`. Von den 183 Commits seit dem 2026-11-08, die eine
  dieser Dateien ändern, enthielten 21 keinen Pfad, der den Android-Lauf (und `swift test` in `NoopCoreJNI`)
  auslöst. Ob der jeweilige Push insgesamt einen Android-Lauf hatte, ist nicht geprüft: das Skript wertet den
  ganzen Bereich seit dem letzten Stempel, ein anderer Commit im selben Push kann ihn ausgelöst haben.
  `Tools/test_pre_push_local_tests.py` prüft diesen Fall nicht.
- **Warum ein Problem:** Bugrisiko. Eine Änderung an `Strand/AI/AICoach.swift` ist für Android eine Kernänderung
  (eigener Swift-Compiler für Android, anderes Foundation), bekommt lokal aber einen grünen Stempel ohne
  Android-Build. Das ist genau die Lage, die `AGENT_RULES.md` unter „Readout and CI invariants“ ausschließt: ein
  Gate, das die Änderung nicht sieht, die es ungültig macht. Bemerkt würde der Bruch erst von `android.yml`, sofern
  die Actions laufen.
- **Erster Schritt:** In der `case`-Weiche alle Ziele der Links als Android-Auslöser werten (die Liste aus
  `git ls-tree` über `Shared/` lesen statt sie abzuschreiben) und `NoopCoreJNI` dann in `PACKAGES` aufnehmen; ein
  Fall in `test_pre_push_local_tests.py`, der eine geänderte, verlinkte `Strand/AI`-Datei ohne Android-Stempel
  abweist.
- **Aufwand:** S.

### 2. AgeLess liest die ganze Historie in 34 Abfragen, auch wo nur die neueste Woche gezeigt wird (offen seit 2026-10-14)

- **Fundstelle:** `Strand/Data/HealthspanSnapshot.swift:89` (`load`); Aufrufer, die nur `.weeks.last` nutzen:
  `StrandiOS/Forge/ForgeHealthView.swift:139` und `StrandiOS/Forge/ForgeTodayWidgets.swift:1862`. Weitere
  Aufrufer: `ForgeAgeLessView.swift:60`, `HealthspanSection.swift:93`, `RhythmAgeViews.swift:617` und für Android
  `Packages/NoopCoreJNI/Sources/NoopCore/CoreAgeLess.swift:66`.
- **Messwert:** Einmalig gezählt: eine Abfrage für die Tage, je neun für Fenster, 30-Tage-Werte und Mengen, sechs
  für Tempo, Abdeckung und VO₂max- und Körperfett-Angaben, jede über die ganze Historie und nacheinander; danach
  `HealthspanEngine.compute` für jede gespeicherte Woche. Auf der Gesundheitsseite läuft das bei jedem
  `refreshSeq`-Takt (`.task(id:)` in `ForgeHealthView.swift:137`).
- **Warum ein Problem:** Performance. Die Rechnung des Kerns ist gespeichert, die Anzeige rechnet sie für alle
  Wochen erneut, um eine zu zeigen. Wie lange das auf dem iPhone dauert, ist nicht gemessen.
- **Erster Schritt:** Eine Funktion `latestWeek`, die nur den neuesten Tag der neun Eingabereihen liest; das
  Muster gibt es schon in `latestInputs` (`HealthspanSnapshot.swift:75`). Die beiden `.weeks.last`-Aufrufer
  wechseln darauf. Das gemeinsame Lesen aller `hs_`-Schlüssel in einer Abfrage bleibt der zweite Schritt.
- **Aufwand:** S.

### 3. Watch-Einträge werden als gespeichert vermerkt, bevor sie gespeichert sind

- **Fundstelle:** `Strand/Data/WatchWriteApplier.swift:60` (`registry.record` vor dem Schreiben), `:77`
  (`_ = await repo.logWeight(…)`, Ergebnis verworfen), `:85` (immer `.applied`).
- **Messwert:** Einmalig geprüft: `logWeight` gibt bei fehlendem Store oder fehlgeschlagenem `upsert` `nil` zurück
  (`Strand/Data/WeightSeries.swift:100`), `saveMood` schluckt Fehler mit `try?` (`Strand/Data/MoodStore.swift:40`).
  Kein Test erwähnt `WatchWriteApplier` (251 Zeilen, unter der Schwelle des Skripts).
- **Warum ein Problem:** Bugrisiko für Daten des Trägers. Scheitert das Schreiben, quittiert das iPhone den Eintrag
  trotzdem, die Uhr sendet ihn nie wieder und der Eintrag ist still verloren.
- **Erster Schritt:** Ein Test mit eigenem `UserDefaults` und einem Store, der das Schreiben verweigert (das
  Muster `WhoopStore.readOnly` ist im Projekt bekannt). Danach die Kennung erst nach erfolgreichem Schreiben
  vermerken.
- **Aufwand:** S.

### 4. Android-Trends rechnet „hat es sich bewegt“ und „im eigenen Bereich“ selbst

- **Fundstelle:** `android/app/src/main/java/com/noop/ui/forge/ForgeTrends.kt:496` (Chip: Teilung der Punkte nach
  Anzahl, ab vier Punkten, mit dem Kommentar `TrendsView.periodChange`), `:97` (`TrendStats.of`: Teilung nach Datum
  ohne Abdeckungsregel), `:694` (eigene Kopie von `rangeVerdict`, aufgerufen in `:668`). Auf derselben Plattform
  nutzt `android/app/src/main/java/com/noop/ui/HealthScreen.kt:2167` schon die Kernoperation
  `forge.rangeVerdict` (`Packages/NoopCoreJNI/Sources/NoopCore/CoreCall.swift:691`).
- **Messwert:** Einmalig gelesen. iOS liest beides aus `TrendWindow` und `MetricDetailTrend` in
  `StrandAnalytics` (`StrandiOS/Forge/ForgeTrendsView.swift:394`, `Strand/Screens/TrendsView.swift:173`).
- **Warum ein Problem:** Bugrisiko. Zwei Anzeigen einer Tatsache können sich widersprechen, genau der Fall der
  Entscheidung vom 2026-11-15 („The Trends tab had three answers to ‚did it move‘“). Die Android-Kopie folgt der
  dort ersetzten Regel. Siehe offene Frage 4.
- **Erster Schritt:** `rangeVerdict` in `ForgeTrends.kt` durch `CoreForgeDisplay.rangeVerdict` ersetzen (die
  Kernoperation gibt es schon); danach eine Operation für `TrendWindow.change`, die Chip und Zusammenfassung lesen.
- **Aufwand:** S bis M.

### 5. Der Forge-Today lädt dieselben Daten in einem Durchlauf mehrfach

- **Fundstelle:** `StrandiOS/Forge/ForgeTodayView.swift:2049` (`load`, 215 Zeilen): Trainings bei `:2084` (drei
  Tage) und `:2100` (120 Tage), Gewichte bei `:2087` und `:2097`, alle EKG-Lesungen bei `:2128` für einen
  Drei-Tage-Filter und `:2260` startet `load` nach dem Speichern der Momentum-Worte ein zweites Mal. Ausgelöst wird
  `load` von `.task(id: reloadKey)` (`:277`) und zusätzlich bei jeder Rückkehr in den Vordergrund ohne die
  300-ms-Wartezeit (`:284`).
- **Messwert:** Einmalig gelesen. Über die Tabs hinweg liest jede Seite dieselbe Reihe `sleep_performance` mit
  eigenem Fenster: Today 30 Tage (`ForgeTodayView.swift:2059`), Gesundheit 14 (`ForgeHealthView.swift:314`), Schlaf
  400 (`ForgeSleepView.swift:162`), Trends die ganze Historie bei jedem `refreshSeq` (`ForgeTrendsView.swift:79`).
  Auf Android liest `ForgeTrends.kt:138` die ganze Historie von fünf Kennzahlen bei jedem Öffnen
  (`LaunchedEffect(Unit)`) und dafür nie bei neuen Daten.
- **Warum ein Problem:** Performance. Das erweitert den Plan „Rechnen nur bei Bedarf“ vom 2026-12-03 (dort:
  Kacheln einzeln, Workouts in mehreren Fenstern allgemein, `ForgeFood.kt`, `ForgeTabCache`) um die konkreten
  Doppellesungen innerhalb eines Durchlaufs und um die Trends-Seite beider Plattformen.
- **Erster Schritt:** In `load` die Trainings einmal für 120 Tage lesen und die drei Tage daraus schneiden, die
  Gewichte einmal für 60 Tage, die EKG-Lesungen mit einer Untergrenze. Das ist mit Schritt D des Plans vereinbar
  und braucht keinen Änderungszähler.
- **Aufwand:** S.

### 6. `CoreCall.perform`: eine Funktion mit 250 Operationen und ohne Namensprüfung

- **Fundstelle:** `Packages/NoopCoreJNI/Sources/NoopCore/CoreCall.swift:19` bis `:1419`; unbekannte Operationen
  enden in `{"error":"unknownOp"}` und `CoreMath.call` gibt dann `null` zurück
  (`android/app/src/main/java/com/noop/core/CoreMath.kt:22`), worauf der Kotlin-Aufrufer selbst rechnet oder
  nichts zeigt.
- **Messwert:** 1.264 Codezeilen, 170 eigene Commits in 60 Tagen, Hotspot Nr. 2 (Anhang). Einmalig gemessen: eine
  Funktion von 1.403 Zeilen mit 250 `case`-Namen; alle 404 Operationsnamen, die Kotlin heute nennt, gibt es im Kern.
- **Warum ein Problem:** Merge-Aufwand und Bugrisiko. Parallel arbeitende Agenten treffen sich in dieser einen
  Funktion. Ein umbenannter oder vertippter Name fällt nicht auf, sondern schaltet still auf den Kotlin-Ersatz.
- **Erster Schritt:** Ein Test in `Tools/`, der jeden Namen aus `SwiftCore.call("…")` und `call("…")` im
  Android-Code gegen die `case`-Namen unter `Packages/NoopCoreJNI/Sources` prüft. Danach `perform` nach Präfix in
  Bereichsdateien verteilen, wie es `CoreFood.swift` und `CoreCoach.swift` schon mit eigenem `switch` tun. Die Datei
  gehört allein dem Fork, das Schneiden kostet keinen upstream-Merge.
- **Aufwand:** S (Test) bis M (Aufteilung).

### 7. Essen eintragen: zwei Abläufe für einen gespeicherten Eintrag

- **Fundstelle:** iOS `StrandiOS/Forge/Food/ForgeFoodModel.swift:680` (`log`), Android
  `android/app/src/main/java/com/noop/ui/forge/ForgeFood.kt:1266` bis `:1274` (in einem Compose-Lambda) und `:369`,
  Kern `Packages/NoopCoreJNI/Sources/NoopCore/CoreFood.swift:152` (`food.logCart`).
- **Messwert:** Einmalig gelesen: iOS speichert einen Warenkorb mit Rezept als Herkunft `.recipe`
  (`ForgeFoodModel.swift:694`), Android übergibt keine Herkunft, der Kern setzt dann `.search`. iOS trägt
  `photoId` mit, `food.logCart` kennt das Feld nicht. `ForgeFoodModel` hat 728 Codezeilen und keinen Test (Anhang,
  Testlücken). Ob und wo die gespeicherte Herkunft gelesen wird, ist nicht geprüft.
- **Warum ein Problem:** Bugrisiko und Regelbruch „Logic lives in the core“. Die Reihenfolge (Online-Treffer als
  eigenes Lebensmittel sichern, Ergänzung durch den Coach, Herkunftsregel, Gesundheits-Sync) steht zweimal und die
  beiden Fassungen schreiben schon heute verschiedene Werte in dieselbe Tabelle.
- **Erster Schritt:** Die Herkunftsregel und das Foto in `food.logCart` aufnehmen und mit einem Test in
  `NoopCoreTests` festhalten; danach ruft `ForgeFoodModel.log` dieselbe Kernfunktion.
- **Aufwand:** M.

### 8. `TrainingHubView.swift` hält 30 Typen in einer Datei

- **Fundstelle:** `Strand/Screens/TrainingHubView.swift`, darin `NativeWorkoutLoggerView` (`:1453` bis `:3278`),
  der Scheibenrechner (`:3646`), der Routinen-Editor (`:3973`) und weitere 27 Typen.
- **Messwert:** 4.091 Codezeilen (2026-10-14: 2.638), Hotspot Nr. 3, 49 eigene Commits in 60 Tagen;
  `NativeWorkoutLoggerView` 1.582 Codezeilen ohne Testerwähnung (Anhang). Die Datei gibt es upstream nicht.
- **Warum ein Problem:** KI-Bearbeitbarkeit. Wer am Logger arbeitet, lädt den Routinen-Editor und den
  Scheibenrechner mit und parallele Arbeiten an Training treffen sich in einer Datei.
- **Erster Schritt:** Logger und Scheibenrechner unverändert in eigene Dateien ziehen; private Typen werden dabei
  `fileprivate` in ihrer neuen Datei.
- **Aufwand:** S bis M.

### 9. 5/MG-Karte und 82 `@AppStorage` in `SettingsPageContent` (offen seit 2026-10-10)

- **Fundstelle:** `Strand/Screens/SettingsView.swift:52` (`SettingsPageContent`), `:2977` (`fiveMGCard`, 258
  Zeilen), `:3746` (`aboutCard`, 257 Zeilen), `:701` (`profileCard`, 252 Zeilen).
- **Messwert:** Datei 4.738 Codezeilen (2026-10-14: 3.648), Hotspot Nr. 1 mit 73 eigenen Commits in 60 Tagen;
  `SettingsPageContent` 4.024 Codezeilen ohne Testerwähnung (Anhang). Einmalig gemessen: 314 Diff-Blöcke gegen
  upstream (2026-10-14: 226, 2026-10-10: 183), 82 `@AppStorage` in einem Typ.
- **Warum ein Problem:** Merge-Aufwand und KI-Bearbeitbarkeit. Die Datei gehört upstream (3.474 Zeilen dort), der
  Fork entfernt sich mit jedem Umbau weiter. Das Neuzeichnen ist schon gut eingegrenzt (siehe „Gut gelöst“); das
  Problem ist die Größe, nicht die Darstellung.
- **Erster Schritt:** Wie in den beiden vorigen Berichten eine eigene View `FiveMGSettingsCard` mit eigenem
  Zustand. Dazu der Test aus der Baustelle 9 vom 2026-10-14 (jeder `@AppStorage`-Schlüssel hat genau eine
  Einstellungsseite, Entscheidung „Every control has one page“ vom 2026-10-14), der weiterhin fehlt.
- **Aufwand:** M.

### 10. `AICoachEngine` wächst wieder (offen seit 2026-10-10)

- **Fundstelle:** `Strand/AI/AICoach.swift`, Abschnitt „Conversational logging + deep-data tools“ (`:2197` bis
  `:3274`), `send` (`:1796`, 200 Zeilen).
- **Messwert:** Datei 3.465 Codezeilen (2026-10-14: 3.117), Typ über 21 Dateien 5.401 (2026-10-14: 4.721),
  Hotspot Nr. 5. Einmalig gezählt: der Abschnitt hat etwa 1.078 Zeilen. Die Datei ist über einen Link Teil des
  Android-Kerns.
- **Warum ein Problem:** KI-Bearbeitbarkeit. Der Schnitt vom Oktober ist durch neues Wachstum aufgezehrt. Die
  Entscheidung vom 2026-11-15 sagt dazu: „wants splitting, but as a pure move on today's file“; die Empfehlung
  folgt ihr.
- **Erster Schritt:** Den genannten Abschnitt unverändert nach `AICoach+LoggingTools.swift` ziehen und den Link in
  `NoopCoreJNI/Sources/NoopCore/Shared/` im selben Commit anlegen (sonst fehlt er Android; siehe Baustelle 1).
- **Aufwand:** M.

## Offene Fragen an den Maintainer

1. **Methode, offen seit 2026-10-14, neu gefasst:** Im vorigen Bericht stand die Frage, ob noch nicht gemergte
   upstream-Dateien getrennt zählen sollen. Der Sync ist inzwischen vollständig (Merge-Base = `upstream/main`
   `2a1de7609`). Die zwei verbleibenden Fälle „modify/delete (nicht bewusst)“ sind Umzüge:
   `Strand/Collect/Backfiller.swift` und sein Test liegen seit `b728fda01` (2026-10-24) in `Packages/StrandCore`.
   Soll das Skript Umzüge als solche erkennen? upstream-Änderungen an diesen Dateien müssen von Hand in das Paket
   übertragen werden, das ist echte Reibung, aber keine Löschung.
2. **Methode, neu:** Das Skript misst nur Swift und `DELIBERATE_DELETIONS` (`Tools/code_health.py`) begründet
   `android/` noch mit der Zeile vom 2026-07-23, die am 2026-10-24 („Android returns on a shared Swift core“)
   aufgehoben wurde. Folgen heute: 199.567 Kotlin-Codezeilen in 854 Dateien stehen in keinem Trend und 137 der
   175 Treffer „Doku-Drift Fork“ sind Kotlin-Namen, die es gibt (109 davon in
   `docs/fork/android/SETTINGS-PARITY.md`). Soll eine Methodenversion 3 Kotlin mitmessen? Das wäre eine eigene,
   freizugebende Aufgabe und macht den nächsten Trend nicht vergleichbar.
3. **Kotlin-Analytik neben dem Kern:** `AGENT_RULES.md` sagt „Logic lives in the core, never in Kotlin … A missing
   Android feature is answered by moving its logic into the core, not by writing a Kotlin version.“
   `docs/fork/android/CORE-ONLY-PLAN.md` hält die Entscheidung vom 2026-11-01 fest: „test the Kotlin copies against
   Swift and move only what differs“ und `docs/fork/android/STATUS.md` die vom 2026-11-15, die Ersatzzweige als
   Netz zu behalten. Der Code: `com.noop.analytics` hat 128 Dateien mit 17.661 Codezeilen, davon 122 Dateien mit
   14.877 Codezeilen ohne jeden Aufruf in den Kern (einmalig gemessen), gesichert durch 41 Orakeldateien in
   `android/app/src/test/resources/core_parity/`. Gilt die Regel für neue Logik und die Kopien bleiben als
   Bestand, oder sollen sie nach und nach weg?
4. **Trends auf Android:** Die Entscheidung vom 2026-11-15 macht `TrendWindow` zum „one resolver for half-over-half
   change“. `ForgeTrends.kt:496` rechnet weiter nach der dort ersetzten Regel (siehe Baustelle 4). Drift, oder
   galt die Entscheidung bewusst nur für Apple?
5. **„Wie üblich“ nur auf iOS:** `StrandiOS/Forge/ForgeTodayView.swift:2100` bis `:2104` rechnet den Median der
   Effort-Werte je Sportart über 120 Tage in der View, `:1180` (`versusUsual`) zeigt „über/unter üblich“. Android
   hat dafür keinen Text und keine Rechnung (einmalig gesucht). `AGENT_RULES.md`: „Android ends 1:1 with iOS“ und
   „Logic lives in the core“. Lücke oder bewusst nur iOS?

## Gut gelöst

- **Tagesanalyse im Paket:** `DailyAnalysis` liegt mit 2.791 Codezeilen in `Packages/StrandCore` und ist mit
  `swift test` erreichbar, der Backfiller mit vier Testdateien ebenso; `Strand/Data/IntelligenceEngine.swift` hat
  nur noch 70 Zeilen, `Repository` ist um 666 Codezeilen geschrumpft (Anhang).
- **Room ist weg:** Android speichert nur noch über den generierten `CoreWhoopDao` (`STATUS.md`, geprüft am
  2026-11-15), Kotlin-Kopien rufen erst den Kern (`CoreMath.kt:8` bis `:13` beschreibt das Muster) und sind durch 41
  Orakeldateien an die Swift-Antworten gebunden.
- **Ein Resolver für eine Tatsache:** `TrendWindow` und `MetricDetailTrend` auf Apple, `LiveEffortScore` für den
  laufenden Effort auf beiden Plattformen (Entscheidungen vom 2026-11-14 und 2026-11-15).
- **Einstellungen zeichnen sich nicht bei jedem Puls neu:** `SettingsView.swift:22` bis `:29` und `:52`:
  `SettingsPageContent` ist `Equatable` und liest `LiveState` nur über `SettingsLiveGate`.
- **Schritt A des Plans „Rechnen nur bei Bedarf“ hat begonnen:** die Schreibregel des Stress-Check-ins im Kern
  (`1f46f5baa`), Android hält den Stand im Speicher (`3e424294e`), die Locale wird einmal gebaut (`d36712c1e`).
- **Baustellen vom 2026-10-14 erledigt:** Baustelle 1 (Doku-Verweise, `aec57c684`), Baustelle 5 teilweise (die
  Stufenlogik der Langzeitziele liegt für beide Plattformen in `CoreLongTermGoals.swift`, `8a4bfa626`;
  `LongTermGoalSetupView` von 986 auf 746 Codezeilen), Baustelle 7 (upstream vollständig gemergt), Baustelle 8 (die
  Analysefunktion lebt nicht mehr im App-Target).
- **Risikomarker:** weiterhin kein `as!` und fünf `fatalError`.

## Hinweise zur Messung

- **Ref:** gemessen auf dem 13.1-Zweig (`--ref HEAD`), nicht auf `main`, weil die Arbeit dort steht
  (`docs/fork/STATE.md`). `origin/main` ist darin enthalten. Das 60-Tage-Fenster endet am 2026-12-08.
- **Reibung scheinbar gesunken:** „geänderte Dateien mit upstream-Aktivität“ fällt von 297 auf 62, weil upstream
  seit dem 2026-10-25 keinen Commit hat (25 im Fenster), nicht weil der Fork näher läge. „bewusst entfernt“ fällt
  von 890 auf 10, weil `android/` wieder existiert. Die Diff-Blöcke der Hotspots gegen upstream sind gestiegen
  (`SettingsView` 226 auf 314, `AICoach.swift` 156).
- **Doku-Drift:** Der Anstieg von 25 auf 175 ist zum größten Teil ein Methodenartefakt (offene Frage 2). Auch unter
  den übrigen 38 sind Fehlalarme, etwa `docs/fork/DETAILS.md:225` (Linktext `../ATTRIBUTION.md`, das Ziel
  `../../ATTRIBUTION.md` stimmt) und `docs/FORK_GUIDE.md:97` (ein alter Name, als solcher erklärt).
- **Dateizahl:** Von den 971 neuen Swift-Dateien sind 210 Links in `Packages/NoopCoreJNI` auf App-Dateien. Das
  Skript liest ihren Inhalt als Pfadtext, zählt sie also als Datei mit einer Codezeile; doppelt gezählt wird nichts.
- **`try!` von 0 auf 4:** alle vier bauen reguläre Ausdrücke aus festen Mustern
  (`Packages/StrandImport/Sources/StrandImport/LabReferenceRanges.swift:88`, `:93`, `:97`,
  `NutritionLabelParser.swift:115`). Ein Absturz ist nur bei einem Tippfehler im Muster möglich.
- **Einmalige Messungen:** Kotlin-Zahlen (Codezeilen = nicht leere Zeilen außerhalb von Kommentaren, ohne
  `src/test` und `src/androidTest`), die Link-Auswertung, die Commit-Zählung zu Baustelle 1, Funktionslängen
  (Klammerzählung über physische Zeilen, nicht mit den Codezeilen im Anhang vergleichbar) und alle Fundstellen aus
  dem Lesen. Größte Kotlin-Dateien: `WhoopBleClient.kt` 6.928 Codezeilen (upstream 13.153 Zeilen, 144
  Diff-Blöcke, also upstream-eigen und nicht zum Schneiden empfohlen), `ClassicTodayScreen.kt` 5.333,
  `SettingsScreen.kt` 3.396. Kotlin-Hotspots nach derselben Formel: `WhoopBleClient.kt` (6.928 × 40),
  `AppViewModel.kt` (2.350 × 67), `ForgeTraining.kt` (1.465 × 70), `ForgeToday.kt` (991 × 101).
- **Nicht gemessen:** Laufzeiten auf dem Gerät. Alle Performance-Punkte beruhen auf gelesenem Code.
- Testlücken bedeuten „kein Test erwähnt den Typ“, nicht „ungetestet“.

## Anhang: Rohzahlen

Gemessen mit `Tools/code_health.py`, Methodenversion 2, auf `HEAD` @ `d36712c1e` (Commit-Datum 2026-12-08T13:20:20+01:00). Fenster: 60 Tage bis zu diesem Datum. Codezeilen = Zeilen mit Code außerhalb von Kommentaren; die Zuordnung zu Typen ist eine Heuristik (siehe Skriptkopf).

### Trend

Vergleich mit 2026-10-14 (`055364bf8`).

| Kennzahl | vorher | jetzt | Δ |
|---|---|---|---|
| Produkt-Swift-Dateien | 1204 | 2175 | +971 |
| Codezeilen gesamt | 247564 | 368273 | +120709 |
| Dateien ab 500 Codezeilen | 100 | 140 | +40 |
| Dateien ab 1000 Codezeilen | 33 | 45 | +12 |
| Größte Datei (Codezeilen) | 3993 | 4738 | +745 |
| Typen ab 500 Codezeilen | 55 | 82 | +27 |
| Größter Typ (Codezeilen) | 6428 | 8681 | +2253 |
| Eigene Commits im Fenster | 573 | 1931 | +1358 |
| Hotspot-Score Top 10 (Summe) | 969665 | 1739720 | +770055 |
| ObservableObject-Klassen | 76 | 97 | +21 |
| @Published gesamt | 528 | 637 | +109 |
| @Observable-Klassen | 3 | 11 | +8 |
| Max. Beobachter eines ObservableObject | 106 | 216 | +110 |
| Testlücken (Dateien) | 24 | 39 | +15 |
| Testlücken (Typen) | 25 | 40 | +15 |
| try! | 0 | 4 | +4 |
| as! | 0 | 0 | ±0 |
| fatalError | 5 | 5 | ±0 |
| Doku-Drift Fork | 25 | 175 | +150 |
| Doku-Drift upstream | 74 | 74 | ±0 |
| Doku-Drift bewusst entfernt (nur gezählt) | 171 | 315 | +144 |
| Reibung: geänderte Dateien mit upstream-Aktivität | 297 | 62 | -235 |
| Reibung: modify/delete (nicht bewusst) | 22 | 2 | -20 |
| Reibung: modify/delete (bewusst entfernt) | 890 | 10 | -880 |

### 1a. Größte Dateien

| Datei | Codezeilen | Zeilen |
|---|---|---|
| `Strand/Screens/SettingsView.swift` | 4738 | 5961 |
| `Strand/BLE/BLEManager.swift` | 4451 | 8688 |
| `Strand/Screens/TrainingHubView.swift` | 4091 | 4571 |
| `Strand/Screens/TodayView.swift` | 3751 | 6235 |
| `Strand/AI/AICoach.swift` | 3465 | 5268 |
| `StrandiOS/Health/HealthKitBridge.swift` | 2913 | 4128 |
| `Strand/Liquid/LiquidTodayView.swift` | 2909 | 4206 |
| `Packages/StrandCore/Sources/StrandCore/DailyAnalysis.swift` | 2791 | 5113 |
| `Strand/System/AppChangelog.swift` | 2733 | 2751 |
| `Strand/Screens/CoachSettingsView.swift` | 2688 | 3210 |
| `Strand/App/AppModel.swift` | 2342 | 3818 |
| `Strand/Data/Repository.swift` | 2182 | 4062 |
| `StrandiOS/Forge/ForgeTodayView.swift` | 2101 | 2538 |
| `Strand/Screens/SleepView.swift` | 1941 | 2834 |
| `Strand/Screens/MetricExplorerView.swift` | 1932 | 2712 |
| `Strand/BLE/OuraLiveSource.swift` | 1919 | 3554 |
| `Strand/Screens/TrainingLoadView.swift` | 1837 | 2190 |
| `Packages/StrandAnalytics/Sources/StrandAnalytics/SleepStager.swift` | 1811 | 3428 |
| `Strand/Screens/WorkoutsView.swift` | 1792 | 2411 |
| `StrandiOS/Forge/ForgeTodayWidgets.swift` | 1692 | 2205 |
| `Strand/Onboarding/OnboardingWizard.swift` | 1586 | 1937 |
| `Strand/Screens/DevicesView.swift` | 1522 | 2072 |
| `Packages/WhoopStore/Sources/WhoopStore/Database.swift` | 1498 | 2407 |
| `Strand/Screens/AddDeviceWizard.swift` | 1464 | 1846 |
| `Strand/Screens/TrainingPlanBoard.swift` | 1413 | 1612 |

### 1b. Größte Typen (alle Extensions summiert)

| Typ | Art | Codezeilen | Zeilen | Blöcke | Dateien | Hauptdatei |
|---|---|---|---|---|---|---|
| `WhoopStore` | actor | 8681 | 11936 | 64 | 58 | `Packages/WhoopStore/Sources/WhoopStore/WhoopStore.swift` |
| `AICoachEngine` | class | 5401 | 7638 | 24 | 21 | `Strand/AI/AICoach.swift` |
| `BLEManager` | class | 4244 | 8127 | 3 | 1 | `Strand/BLE/BLEManager.swift` |
| `SettingsPageContent` | struct | 4024 | 5028 | 1 | 1 | `Strand/Screens/SettingsView.swift` |
| `Repository` | class | 3609 | 6165 | 29 | 25 | `Strand/Data/Repository.swift` |
| `TodayView` | struct | 3232 | 5398 | 1 | 1 | `Strand/Screens/TodayView.swift` |
| `DailyAnalysis` | class | 3169 | 5569 | 7 | 7 | `Packages/StrandCore/Sources/StrandCore/DailyAnalysis.swift` |
| `HealthKitBridge` | class | 2898 | 4106 | 1 | 1 | `StrandiOS/Health/HealthKitBridge.swift` |
| `AppChangelog` | enum | 2732 | 2746 | 1 | 1 | `Strand/System/AppChangelog.swift` |
| `CoachSettingsView` | struct | 2668 | 3179 | 1 | 1 | `Strand/Screens/CoachSettingsView.swift` |
| `AppModel` | class | 2455 | 3960 | 4 | 4 | `Strand/App/AppModel.swift` |
| `LiquidTodayView` | struct | 2343 | 3371 | 2 | 1 | `Strand/Liquid/LiquidTodayView.swift` |
| `SleepStager` | enum | 1887 | 3541 | 5 | 4 | `Packages/StrandAnalytics/Sources/StrandAnalytics/SleepStager.swift` |
| `ForgeTodayView` | struct | 1870 | 2249 | 1 | 1 | `StrandiOS/Forge/ForgeTodayView.swift` |
| `OuraLiveSource` | class | 1844 | 3365 | 4 | 2 | `Strand/BLE/OuraLiveSource.swift` |
| `TrainingLoadView` | struct | 1625 | 1907 | 1 | 1 | `Strand/Screens/TrainingLoadView.swift` |
| `StrengthView` | struct | 1616 | 2015 | 2 | 2 | `Strand/Screens/StrengthView.swift` |
| `NativeWorkoutLoggerView` | struct | 1582 | 1811 | 1 | 1 | `Strand/Screens/TrainingHubView.swift` |
| `WorkoutsView` | struct | 1566 | 2124 | 1 | 1 | `Strand/Screens/WorkoutsView.swift` |
| `CoreCall` | enum | 1258 | 1426 | 1 | 1 | `Packages/NoopCoreJNI/Sources/NoopCore/CoreCall.swift` |
| `AddDeviceWizard` | struct | 1246 | 1568 | 1 | 1 | `Strand/Screens/AddDeviceWizard.swift` |
| `CoachView` | struct | 1202 | 1673 | 1 | 1 | `Strand/Screens/CoachView.swift` |
| `SleepView` | struct | 1190 | 1820 | 1 | 1 | `Strand/Screens/SleepView.swift` |
| `CoachTool` | enum | 1042 | 1135 | 3 | 3 | `Strand/AI/CoachTools.swift` |
| `MetricDetailView` | struct | 1037 | 1501 | 1 | 1 | `Strand/Screens/MetricExplorerView.swift` |

### 2. Hotspots (Codezeilen × eigene Commits in 60 Tagen)

| Datei | Codezeilen | Commits | Score |
|---|---|---|---|
| `Strand/Screens/SettingsView.swift` | 4738 | 73 | 345874 |
| `Packages/NoopCoreJNI/Sources/NoopCore/CoreCall.swift` | 1264 | 170 | 214880 |
| `Strand/Screens/TrainingHubView.swift` | 4091 | 49 | 200459 |
| `StrandiOS/Forge/ForgeTodayView.swift` | 2101 | 86 | 180686 |
| `Strand/AI/AICoach.swift` | 3465 | 47 | 162855 |
| `StrandiOS/Forge/ForgeTodayWidgets.swift` | 1692 | 92 | 155664 |
| `Strand/Data/Repository.swift` | 2182 | 67 | 146194 |
| `Packages/StrandCore/Sources/StrandCore/DailyAnalysis.swift` | 2791 | 46 | 128386 |
| `Strand/BLE/BLEManager.swift` | 4451 | 26 | 115726 |
| `Strand/App/AppModel.swift` | 2342 | 38 | 88996 |
| `StrandiOS/App/RootTabView.swift` | 1330 | 60 | 79800 |
| `Strand/Screens/TodayView.swift` | 3751 | 19 | 71269 |
| `StrandiOS/Health/HealthKitBridge.swift` | 2913 | 23 | 66999 |
| `Strand/Screens/TrainingLoadView.swift` | 1837 | 34 | 62458 |
| `Strand/Liquid/LiquidTodayView.swift` | 2909 | 19 | 55271 |
| `Strand/Screens/MetricExplorerView.swift` | 1932 | 27 | 52164 |
| `Strand/Screens/SleepView.swift` | 1941 | 24 | 46584 |
| `Packages/WhoopStore/Sources/WhoopStore/Database.swift` | 1498 | 24 | 35952 |
| `Packages/NoopCoreJNI/Sources/NoopCore/CoreCoach.swift` | 919 | 38 | 34922 |
| `Strand/System/AppChangelog.swift` | 2733 | 12 | 32796 |
| `Strand/Screens/TrainingFlagshipText.swift` | 837 | 34 | 28458 |
| `Packages/NoopCoreJNI/Sources/NoopCore/CorePlans.swift` | 1105 | 25 | 27625 |
| `StrandiOS/App/StrandiOSApp.swift` | 697 | 38 | 26486 |
| `Strand/Screens/DevicesView.swift` | 1522 | 15 | 22830 |
| `StrandiOS/Forge/ForgeTrainingFlagship.swift` | 1030 | 22 | 22660 |

### 3a. ObservableObject: Fan-out

Beobachter = verschiedene Typen mit `@ObservedObject`, `@StateObject` oder `@EnvironmentObject` auf diese Klasse. Sortiert nach Beobachter × @Published.

| Klasse | @Published | Beobachter | Stellen | Codezeilen | Datei |
|---|---|---|---|---|---|
| `LiveState` | 66 | 72 | 72 | 504 | `Strand/BLE/LiveState.swift` |
| `Repository` | 17 | 216 | 216 | 3609 | `Strand/Data/Repository.swift` |
| `AppModel` | 37 | 83 | 83 | 2455 | `Strand/App/AppModel.swift` |
| `ProfileStore` | 22 | 56 | 56 | 230 | `Strand/Data/Profile.swift` |
| `AICoachEngine` | 34 | 30 | 30 | 5401 | `Strand/AI/AICoach.swift` |
| `PlanBuilderState` | 30 | 14 | 14 | 269 | `Strand/Screens/TrainingPlanBoard.swift` |
| `NavRouter` | 10 | 37 | 37 | 90 | `Strand/App/NavRouter.swift` |
| `ActiveSessionController` | 12 | 19 | 19 | 532 | `Strand/App/ActiveSessionController.swift` |
| `StrengthModel` | 42 | 5 | 5 | 306 | `Strand/Screens/StrengthModel.swift` |
| `TrainingHubModel` | 14 | 11 | 11 | 415 | `Strand/Screens/TrainingHubModel.swift` |
| `JournalBookModel` | 9 | 9 | 9 | 116 | `Strand/Screens/Journal/JournalBookModel.swift` |
| `HealthKitBridge` | 13 | 6 | 6 | 2898 | `StrandiOS/Health/HealthKitBridge.swift` |
| `BehaviorStore` | 24 | 3 | 3 | 97 | `Strand/Data/BehaviorStore.swift` |
| `ProjectReportModel` | 12 | 4 | 4 | 113 | `Strand/Screens/ProjectReportViews.swift` |
| `EnergyPlanModel` | 15 | 3 | 3 | 114 | `Strand/Screens/EnergyPlanModel.swift` |
| `RoadmapModel` | 10 | 4 | 4 | 68 | `Strand/Screens/RoadmapView.swift` |
| `NativeWorkoutSessionModel` | 6 | 6 | 6 | 700 | `Strand/Screens/NativeWorkoutSessionModel.swift` |
| `CardioModel` | 26 | 1 | 1 | 201 | `Strand/Screens/CardioModel.swift` |
| `TrainingLoadModel` | 25 | 1 | 1 | 187 | `Strand/Screens/TrainingLoadView.swift` |
| `LiftSessionController` | 8 | 3 | 3 | 412 | `Strand/Data/LiftSessionController.swift` |
| `BodyModel` | 6 | 4 | 4 | 94 | `Strand/Screens/BodyModel.swift` |
| `BiofeedbackController` | 11 | 2 | 2 | 198 | `Strand/Screens/BiofeedbackController.swift` |
| `SleepNightEditor` | 5 | 4 | 4 | 86 | `Strand/Screens/SleepNightEditing.swift` |
| `OuraLiveSource` | 7 | 2 | 2 | 1844 | `Strand/BLE/OuraLiveSource.swift` |
| `UpdateStore` | 2 | 7 | 7 | 148 | `Strand/Data/UpdateStore.swift` |
| `BLEManager` | 4 | 3 | 3 | 4244 | `Strand/BLE/BLEManager.swift` |
| `LogBuilder` | 3 | 4 | 4 | 87 | `Strand/System/LogBuilder.swift` |
| `TestCentreReport` | 3 | 3 | 3 | 86 | `Strand/System/TestCentreReport.swift` |
| `FTMSSource` | 4 | 2 | 2 | 239 | `Strand/BLE/FTMSSource.swift` |
| `HuamiHRSource` | 4 | 2 | 2 | 297 | `Strand/BLE/HuamiHRSource.swift` |
| `InactivityPrefs` | 7 | 1 | 1 | 76 | `Strand/Data/InactivityPrefs.swift` |
| `GpsWorkoutRecorder` | 6 | 1 | 1 | 445 | `Strand/App/GpsWorkoutRecorder.swift` |
| `NotificationSettingsStore` | 6 | 1 | 1 | 89 | `Strand/Data/NotificationSettingsStore.swift` |
| `InsightsHubViewModel` | 3 | 2 | 2 | 168 | `Strand/Screens/InsightsHubView.swift` |
| `StandardHRSource` | 3 | 2 | 2 | 346 | `Strand/BLE/StandardHRSource.swift` |
| `TrainingProgressModel` | 3 | 2 | 2 | 30 | `Strand/Screens/TrainingProgressView.swift` |
| `StrengthLiveEffort` | 2 | 3 | 3 | 33 | `Strand/Screens/WorkoutLogger/WorkoutLoggerComponents.swift` |
| `HevyConnectModel` | 5 | 1 | 1 | 161 | `Strand/Hevy/HevyConnectModel.swift` |
| `LiveSessionRunner` | 4 | 1 | 1 | 156 | `Strand/App/LiveSessionRunner.swift` |
| `MuscleAnalyticsModel` | 4 | 1 | 1 | 23 | `Strand/Screens/MuscleAnalyticsModel.swift` |
| `TrainingHistoryModel` | 4 | 1 | 1 | 66 | `Strand/Screens/TrainingHistoryModel.swift` |
| `WatchSessionBridge` | 4 | 1 | 1 | 755 | `Strand/Data/WatchSessionBridge.swift` |
| `WeightTrackerModel` | 4 | 1 | 1 | 26 | `Strand/Screens/WeightDetailView.swift` |
| `DeviceRegistry` | 2 | 2 | 2 | 81 | `Strand/Data/DeviceRegistry.swift` |
| `CoachVoiceInput` | 3 | 1 | 1 | 171 | `StrandiOS/App/CoachVoiceInput.swift` |
| `ForgeCycleLoader` | 3 | 1 | 1 | 28 | `StrandiOS/Forge/ForgeCycleFertile.swift` |
| `HrBroadcaster` | 3 | 1 | 1 | 130 | `Strand/BLE/HrBroadcaster.swift` |
| `OuraConnectModel` | 3 | 1 | 1 | 71 | `Strand/Oura/OuraConnectModel.swift` |
| `EcgReadingController` | 1 | 3 | 3 | 108 | `Strand/BLE/EcgReadingController.swift` |
| `StressNudgeCenter` | 1 | 2 | 2 | 12 | `Strand/Screens/StressCheckInCard.swift` |
| `WatchHeartRateFeed` | 1 | 2 | 2 | 12 | `Strand/App/ActiveSessionController.swift` |
| `HomeScreenQuickActionSceneDelegate` | 1 | 1 | 1 | 49 | `StrandiOS/System/HomeScreenQuickActions.swift` |
| `LiquidPullModel` | 1 | 1 | 1 | 3 | `Strand/Liquid/LiquidTodayView.swift` |
| `MenuBarReadingSource` | 1 | 1 | 1 | 15 | `Strand/MenuBar/MenuBarContent.swift` |
| `PeriodStartsLoader` | 1 | 1 | 1 | 15 | `Strand/Screens/SkinTempCardsView.swift` |
| `RawDataSessionStore` | 1 | 1 | 1 | 206 | `Strand/Collect/RawDataSessionStore.swift` |
| `UpdateChecker` | 1 | 1 | 1 | 51 | `Strand/System/UpdateChecker.swift` |
| `AppModelOwner` | 0 | 1 | 1 | 3 | `Strand/App/StrandApp.swift` |
| `BreathTonePlayer` | 0 | 1 | 1 | 73 | `Strand/Screens/BreathingView.swift` |
| `ControllerBox` | 0 | 1 | 1 | 12 | `Strand/Screens/BreathingView.swift` |
| `SettingsLiveGate` | 0 | 1 | 1 | 19 | `Strand/Screens/SettingsLiveFacts.swift` |
| `SleepPresentationStore` | 0 | 1 | 1 | 84 | `Strand/Screens/SleepPresentationStore.swift` |
| `StrandiOSServices` | 0 | 1 | 1 | 10 | `StrandiOS/App/StrandiOSApp.swift` |
| `GoalOnboardingDraft` | 12 | 0 | 0 | 81 | `Strand/AI/GoalOnboardingDraft.swift` |
| `GoalTrackingModel` | 8 | 0 | 0 | 195 | `Strand/AI/GoalTrackingModel.swift` |
| `CoachSemanticMemory` | 6 | 0 | 0 | 739 | `Strand/AI/CoachSemanticMemory.swift` |
| `CoachUsageLog` | 5 | 0 | 0 | 144 | `Strand/AI/CoachUsageLog.swift` |
| `BackgroundImageStore` | 4 | 0 | 0 | 127 | `Strand/System/BackgroundImageStore.swift` |
| `ActivitySuggestionCenter` | 3 | 0 | 0 | 126 | `Strand/Data/ActivitySuggestionCenter.swift` |
| `ExerciseMediaStore` | 3 | 0 | 0 | 311 | `Strand/Data/ExerciseMediaStore.swift` |
| `MomentumStore` | 3 | 0 | 0 | 12 | `Strand/Data/MomentumStore.swift` |
| `NoopMotionState` | 3 | 0 | 0 | 56 | `Packages/StrandDesign/Sources/StrandDesign/NoopMotion.swift` |
| `CaffeineLogStore` | 2 | 0 | 0 | 64 | `Strand/Data/CaffeineLog.swift` |
| `CoachPlanStore` | 2 | 0 | 0 | 298 | `Strand/AI/CoachPlanStore.swift` |
| `ForgeConnectedRefresh` | 2 | 0 | 0 | 134 | `StrandiOS/Forge/ForgeConnectedRefresh.swift` |
| `GoalActionStore` | 2 | 0 | 0 | 84 | `Strand/AI/GoalActions.swift` |
| `GoalContributionStore` | 2 | 0 | 0 | 49 | `Strand/AI/GoalActions.swift` |
| `PeriodGoalStore` | 2 | 0 | 0 | 183 | `Strand/AI/PeriodGoal.swift` |
| `RawDonationRecorder` | 2 | 0 | 0 | 87 | `Strand/Collect/RawDonationRecorder.swift` |
| `CoachGoalSetupProposalStore` | 1 | 0 | 0 | 45 | `Strand/AI/CoachGoalSetupProposal.swift` |
| `CoachGoalStore` | 1 | 0 | 0 | 309 | `Strand/AI/CoachGoal.swift` |
| `CoachIdentityStore` | 1 | 0 | 0 | 68 | `Strand/AI/CoachIdentity.swift` |
| `CoachMemory` | 1 | 0 | 0 | 573 | `Strand/AI/CoachMemory.swift` |
| `ForgeTodayWidgetStore` | 1 | 0 | 0 | 104 | `StrandiOS/Forge/ForgeTodayWidgets.swift` |
| `ForgeVitalTileStore` | 1 | 0 | 0 | 24 | `StrandiOS/Forge/ForgeHealthTiles.swift` |
| `ForgeVitalsReadout` | 1 | 0 | 0 | 183 | `StrandiOS/Forge/ForgeVitalsReadout.swift` |
| `GoalCountingCorrections` | 1 | 0 | 0 | 35 | `Strand/AI/PeriodGoal.swift` |
| `HevyRoutineProposalStore` | 1 | 0 | 0 | 49 | `Strand/AI/HevyRoutineProposal.swift` |
| `HevyWorkoutProposalStore` | 1 | 0 | 0 | 42 | `Strand/AI/HevyWorkoutProposal.swift` |
| `JournalCatalogStore` | 1 | 0 | 0 | 241 | `Strand/Data/JournalCatalog.swift` |
| `LiquidWake` | 1 | 0 | 0 | 8 | `Strand/Liquid/LiquidCore.swift` |
| `LongTermGoalTipStore` | 1 | 0 | 0 | 58 | `Strand/AI/LongTermGoalCoach.swift` |
| `OnboardingAmbience` | 1 | 0 | 0 | 88 | `Strand/Onboarding/OnboardingAmbience.swift` |
| `ProjectSharingState` | 1 | 0 | 0 | 9 | `Strand/Screens/ProjectReportViews.swift` |
| `SourceCoordinator` | 1 | 0 | 0 | 293 | `Strand/BLE/SourceCoordinator.swift` |
| `YesterdayCheckCenter` | 1 | 0 | 0 | 6 | `Strand/Data/YesterdayCheckCenter.swift` |
| `ExerciseMediaRegistry` | 0 | 0 | 0 | 17 | `Strand/Data/ExerciseMediaProvider.swift` |

### 3b. @Observable-Klassen

`var` = gespeicherte `var`-Properties auf oberster Ebene (Schätzung der beobachtbaren Fläche). Spalten zählen `@Environment(T.self)`, `@Bindable`, `@State` und einfache Properties in Views.

| Klasse | var (Schätzung) | Beobachter | Environment | Bindable | State | Property | Datei |
|---|---|---|---|---|---|---|---|
| `WatchLink` | 12 | 42 | 41 | 0 | 1 | 0 | `NOOPWatch/WatchLink.swift` |
| `ForgeFoodModel` | 38 | 19 | 0 | 1 | 1 | 17 | `StrandiOS/Forge/Food/ForgeFoodModel.swift` |
| `WatchWorkoutSession` | 19 | 13 | 13 | 0 | 0 | 0 | `NOOPWatch/Train/WatchWorkoutSession.swift` |
| `WatchStrengthSessionModel` | 14 | 12 | 0 | 0 | 0 | 12 | `NOOPWatch/Train/WatchStrengthSessionModel.swift` |
| `WatchLiveHR` | 2 | 5 | 2 | 0 | 1 | 2 | `NOOPWatch/WatchLiveHR.swift` |
| `WatchSportOptionsStore` | 1 | 4 | 0 | 0 | 0 | 4 | `NOOPWatch/Train/WatchSportOptions.swift` |
| `FoodPacksModel` | 6 | 3 | 0 | 0 | 2 | 1 | `StrandiOS/Forge/Food/FoodPacksModel.swift` |
| `FoodSearchModel` | 9 | 2 | 0 | 0 | 2 | 0 | `StrandiOS/Forge/Food/FoodSearchModel.swift` |
| `WatchSportListStore` | 3 | 2 | 0 | 0 | 0 | 2 | `NOOPWatch/Train/WatchSportListStore.swift` |
| `WatchTrainingLauncher` | 1 | 1 | 0 | 0 | 0 | 1 | `NOOPWatch/Train/WatchTrainingLauncher.swift` |
| `WatchBreatheRequest` | 1 | 0 | 0 | 0 | 0 | 0 | `NOOPWatch/WatchBreatheView.swift` |

### 4. Größte SwiftUI-Views

| View | Codezeilen | Zeilen | Dateien | Hauptdatei |
|---|---|---|---|---|
| `SettingsPageContent` | 4024 | 5028 | 1 | `Strand/Screens/SettingsView.swift` |
| `TodayView` | 3232 | 5398 | 1 | `Strand/Screens/TodayView.swift` |
| `CoachSettingsView` | 2668 | 3179 | 1 | `Strand/Screens/CoachSettingsView.swift` |
| `LiquidTodayView` | 2343 | 3371 | 1 | `Strand/Liquid/LiquidTodayView.swift` |
| `ForgeTodayView` | 1870 | 2249 | 1 | `StrandiOS/Forge/ForgeTodayView.swift` |
| `TrainingLoadView` | 1625 | 1907 | 1 | `Strand/Screens/TrainingLoadView.swift` |
| `StrengthView` | 1616 | 2015 | 2 | `Strand/Screens/StrengthView.swift` |
| `NativeWorkoutLoggerView` | 1582 | 1811 | 1 | `Strand/Screens/TrainingHubView.swift` |
| `WorkoutsView` | 1566 | 2124 | 1 | `Strand/Screens/WorkoutsView.swift` |
| `AddDeviceWizard` | 1246 | 1568 | 1 | `Strand/Screens/AddDeviceWizard.swift` |
| `CoachView` | 1202 | 1673 | 1 | `Strand/Screens/CoachView.swift` |
| `SleepView` | 1190 | 1820 | 1 | `Strand/Screens/SleepView.swift` |
| `MetricDetailView` | 1037 | 1501 | 1 | `Strand/Screens/MetricExplorerView.swift` |
| `CardioView` | 1020 | 1212 | 1 | `Strand/Screens/CardioView.swift` |
| `BodyView` | 964 | 1172 | 2 | `Strand/Screens/BodyView.swift` |
| `RootTabView` | 945 | 1320 | 1 | `StrandiOS/App/RootTabView.swift` |
| `OverviewDashboardView` | 942 | 1169 | 1 | `Strand/Screens/OverviewDashboardView.swift` |
| `InsightsView` | 936 | 1289 | 1 | `Strand/Screens/InsightsView.swift` |
| `AppleHealthView` | 935 | 1162 | 1 | `Strand/Screens/AppleHealthView.swift` |
| `WorkoutDetailView` | 886 | 1082 | 1 | `Strand/Screens/WorkoutDetailView.swift` |
| `EnergyPlanView` | 831 | 967 | 1 | `Strand/Screens/EnergyPlanView.swift` |
| `DataSourcesView` | 830 | 1024 | 1 | `Strand/Screens/DataSourcesView.swift` |
| `BreathingContent` | 813 | 980 | 1 | `Strand/Screens/BreathingView.swift` |
| `PeriodGoalDetailView` | 793 | 889 | 1 | `Strand/Screens/Goals/PeriodGoalDetailView.swift` |
| `GoalsOverviewView` | 790 | 875 | 1 | `Strand/Screens/Goals/GoalsOverviewView.swift` |

### 5. Upstream-Reibung

Gesamte Abweichung `upstream/main` (`2a1de7609`) gegen `HEAD`, gekreuzt mit upstream-Commits im selben Fenster. 25 upstream-Commits im Fenster. Merge-Base `2a1de7609` (2026-10-25).

**Im Fork geänderte Dateien, die upstream weiter ändert**

| Datei | upstream-Commits | Diff-Zeilen zu upstream | eigene Commits |
|---|---|---|---|
| `Strand/BLE/BLEManager.swift` | 4 | 1585 | 26 |
| `android/app/build.gradle.kts` | 3 | 318 | 19 |
| `project.yml` | 3 | 230 | 19 |
| `docs/ANALYTICS.md` | 2 | 989 | 6 |
| `Packages/StrandAnalytics/Sources/StrandAnalytics/StrainScorer.swift` | 2 | 500 | 9 |
| `android/app/src/main/java/com/noop/ble/Backfiller.kt` | 2 | 68 | 5 |
| `Packages/WhoopProtocol/Sources/WhoopProtocol/Interpreter.swift` | 2 | 53 | 3 |
| `Packages/WhoopProtocol/Sources/WhoopProtocol/Whoop5Ecg.swift` | 2 | 12 | 1 |
| `android/app/src/main/java/com/noop/analytics/StrainScorer.kt` | 2 | 6 | 3 |
| `Strand/BLE/ClientHelloOutcome.swift` | 2 | 1 | 0 |
| `StrandTests/ClientHelloOutcomeTests.swift` | 2 | 1 | 0 |
| `Strand/Resources/Localizable.xcstrings` | 1 | 866107 | 331 |
| `Packages/WhoopStore/Tests/WhoopStoreTests/Resources/schema_oracle.json` | 1 | 9054 | 24 |
| `android/app/src/main/res/values-de/strings.xml` | 1 | 6830 | 380 |
| `android/app/src/main/res/values-ru/strings.xml` | 1 | 6499 | 362 |
| `android/app/src/main/res/values-pl/strings.xml` | 1 | 6418 | 362 |
| `android/app/src/main/res/values/strings.xml` | 1 | 6363 | 375 |
| `android/app/src/main/res/values-es/strings.xml` | 1 | 6315 | 363 |
| `android/app/src/main/res/values-fr/strings.xml` | 1 | 6297 | 363 |
| `android/app/src/main/res/values-it/strings.xml` | 1 | 6290 | 363 |
| `android/app/src/main/res/values-pt-rPT/strings.xml` | 1 | 6285 | 362 |
| `android/app/src/main/res/values-zh/strings.xml` | 1 | 6232 | 363 |
| `Strand/Data/IntelligenceEngine.swift` | 1 | 3622 | 20 |
| `Strand/Screens/TodayView.swift` | 1 | 2267 | 19 |
| `Strand/Screens/SleepView.swift` | 1 | 1696 | 24 |

**Im Fork gelöscht, upstream ändert weiter (modify/delete)**

| Datei | upstream-Commits |
|---|---|
| `Strand/Collect/Backfiller.swift` | 2 |
| `StrandTests/BackfillerHexDumpBudgetTests.swift` | 1 |

Bewusst entfernt, nur gezählt:

| Pfad | Dateien mit upstream-Commits | Entscheidung |
|---|---|---|
| `Tools/parity_` | 3 | 2026-07-23 Cross-platform parity contract is retired |
| `android/` | 7 | 2026-07-23 iOS/macOS-only; stop necessarily tracking upstream |

### 6. Testlücken (ab 500 Codezeilen, Name in keiner Testdatei)

**Typen**

| Typ | Art | Codezeilen | Hauptdatei |
|---|---|---|---|
| `SettingsPageContent` | struct | 4024 | `Strand/Screens/SettingsView.swift` |
| `AppChangelog` | enum | 2732 | `Strand/System/AppChangelog.swift` |
| `CoachSettingsView` | struct | 2668 | `Strand/Screens/CoachSettingsView.swift` |
| `ForgeTodayView` | struct | 1870 | `StrandiOS/Forge/ForgeTodayView.swift` |
| `StrengthView` | struct | 1616 | `Strand/Screens/StrengthView.swift` |
| `NativeWorkoutLoggerView` | struct | 1582 | `Strand/Screens/TrainingHubView.swift` |
| `AddDeviceWizard` | struct | 1246 | `Strand/Screens/AddDeviceWizard.swift` |
| `CoachView` | struct | 1202 | `Strand/Screens/CoachView.swift` |
| `MetricDetailView` | struct | 1037 | `Strand/Screens/MetricExplorerView.swift` |
| `CardioView` | struct | 1020 | `Strand/Screens/CardioView.swift` |
| `RootTabView` | struct | 945 | `StrandiOS/App/RootTabView.swift` |
| `OverviewDashboardView` | struct | 942 | `Strand/Screens/OverviewDashboardView.swift` |
| `AppleHealthView` | struct | 935 | `Strand/Screens/AppleHealthView.swift` |
| `AppleDemoSeeder` | enum | 885 | `Strand/Data/AppleDemoSeeder.swift` |
| `EnergyPlanView` | struct | 831 | `Strand/Screens/EnergyPlanView.swift` |
| `DataSourcesView` | struct | 830 | `Strand/Screens/DataSourcesView.swift` |
| `BreathingContent` | struct | 813 | `Strand/Screens/BreathingView.swift` |
| `PeriodGoalDetailView` | struct | 793 | `Strand/Screens/Goals/PeriodGoalDetailView.swift` |
| `GoalsOverviewView` | struct | 790 | `Strand/Screens/Goals/GoalsOverviewView.swift` |
| `TestCentreView` | struct | 770 | `Strand/Screens/TestCentreView.swift` |
| `WatchSessionBridge` | class | 755 | `Strand/Data/WatchSessionBridge.swift` |
| `LongTermGoalSetupView` | struct | 746 | `Strand/Screens/Goals/LongTermGoalSetupView.swift` |
| `ForgeFoodModel` | class | 728 | `StrandiOS/Forge/Food/ForgeFoodModel.swift` |
| `AutomationsView` | struct | 727 | `Strand/Screens/AutomationsView.swift` |
| `JourneyView` | struct | 720 | `Strand/Screens/JourneyView.swift` |
| `ForgeTrendsView` | struct | 694 | `StrandiOS/Forge/ForgeTrendsView.swift` |
| `TrainingHubView` | struct | 679 | `Strand/Screens/TrainingHubView.swift` |
| `LabBookView` | struct | 674 | `Strand/Screens/LabBookView.swift` |
| `LiftSessionView` | struct | 668 | `Strand/Screens/LiftSessionView.swift` |
| `BackupSyncView` | struct | 660 | `Strand/Screens/BackupSyncView.swift` |
| `StressView` | struct | 654 | `Strand/Screens/StressView.swift` |
| `WeightDetailView` | struct | 646 | `Strand/Screens/WeightDetailView.swift` |
| `DietPlannerView` | struct | 607 | `StrandiOS/Forge/Food/Plan/DietPlannerView.swift` |
| `WatchWorkoutSession` | class | 602 | `NOOPWatch/Train/WatchWorkoutSession.swift` |
| `WatchStrengthSessionModel` | class | 576 | `NOOPWatch/Train/WatchStrengthSessionModel.swift` |
| `XiaomiBandView` | struct | 551 | `Strand/Screens/XiaomiBandView.swift` |
| `ForgeEnergyView` | struct | 543 | `StrandiOS/Forge/ForgeEnergyView.swift` |
| `StrengthSessionDetailView` | struct | 540 | `Strand/Screens/StrengthSessionDetailView.swift` |
| `DevicesContent` | struct | 521 | `Strand/Screens/DevicesView.swift` |
| `StageDetailView` | struct | 504 | `Strand/Screens/StagesCard.swift` |

**Dateien** (keiner der dort deklarierten Typnamen kommt in Tests vor)

| Datei | Codezeilen |
|---|---|
| `Strand/Screens/CoachSettingsView.swift` | 2688 |
| `Strand/Screens/StrengthView.swift` | 1388 |
| `Strand/Screens/CoachView.swift` | 1271 |
| `Strand/Screens/HealthView.swift` | 1266 |
| `Strand/Screens/TrainingExerciseLibraryView.swift` | 1076 |
| `Strand/Screens/CardioView.swift` | 1067 |
| `Strand/Screens/TestCentreView.swift` | 1052 |
| `StrandiOS/Forge/ForgeTrainingFlagship.swift` | 1030 |
| `Strand/Screens/AppleHealthView.swift` | 1021 |
| `Strand/Screens/SkinTempCardsView.swift` | 889 |
| `Strand/Screens/EcgReadingViews.swift` | 884 |
| `Strand/Screens/WeightDetailView.swift` | 874 |
| `NOOPWatch/Train/WatchStrengthViews.swift` | 866 |
| `Strand/Screens/DataSourcesView.swift` | 839 |
| `Strand/Screens/AutomationsView.swift` | 812 |
| `Strand/Data/WatchSessionBridge.swift` | 767 |
| `Strand/Screens/BackupSyncView.swift` | 743 |
| `StrandiOS/Forge/ForgeEnergyView.swift` | 738 |
| `Strand/Screens/JourneyView.swift` | 723 |
| `StrandiOS/Forge/ForgeTrendsView.swift` | 700 |
| `StrandiOS/App/StrandiOSApp.swift` | 697 |
| `Strand/Screens/CoachPlanView.swift` | 679 |
| `Strand/Screens/LiftSessionView.swift` | 671 |
| `Strand/Liquid/LiquidPrimitives.swift` | 660 |
| `StrandiOS/Forge/Food/ForgeFoodModel.swift` | 638 |
| `Strand/Screens/Goals/GoalsSupportViews.swift` | 622 |
| `Strand/Screens/Journal/JournalSheets.swift` | 610 |
| `Strand/Screens/HydrationView.swift` | 578 |
| `Strand/Screens/ScreenScaffold.swift` | 574 |
| `Strand/Screens/XiaomiBandView.swift` | 559 |
| `StrandiOS/Forge/ForgeSleepView.swift` | 558 |
| `NOOPWatch/Train/WatchTrainingView.swift` | 554 |
| `Strand/Screens/StrengthSessionDetailView.swift` | 546 |
| `Strand/Screens/RhythmAgeViews.swift` | 542 |
| `StrandiOS/Forge/ForgeHealthView.swift` | 524 |
| `Strand/Screens/FullDayChartView.swift` | 519 |
| `Strand/Screens/StagesCard.swift` | 518 |
| `Strand/Screens/CoupledView.swift` | 517 |
| `Strand/Forge/ForgeExplainerDrawings.swift` | 503 |

### 7. Risikomarker

| Datei | try! | as! | fatalError | Summe |
|---|---|---|---|---|
| `Packages/StrandImport/Sources/StrandImport/LabReferenceRanges.swift` | 3 | 0 | 0 | 3 |
| `Packages/WhoopProtocol/Sources/WhoopProtocol/Schema.swift` | 0 | 0 | 3 | 3 |
| `Packages/StrandImport/Sources/StrandImport/NutritionLabelParser.swift` | 1 | 0 | 0 | 1 |
| `Strand/Screens/FullDayChartView.swift` | 0 | 0 | 1 | 1 |
| `Strand/Screens/KeyboardDismiss.swift` | 0 | 0 | 1 | 1 |

### 8. Doku-Drift (Backticks in `docs/`, ohne CHANGELOG, releases, code-health und decisions.md)

`missing` = existiert weder im Fork noch upstream; `deleted-in-fork` = existiert nur upstream. Nur gezählt: Android-Verweise (Fork-Doku 171, upstream-Doku 141) und Verweise auf andere bewusst entfernte Pfade (Fork-Doku 0, upstream-Doku 3).

**Fork-Doku** (175)

| Fundstelle | Verweis | Art | Befund |
|---|---|---|---|
| `docs/FORK_GUIDE.md:97` | `publish-ios-beta.yml` | file | missing |
| `docs/FORK_GUIDE.md:333` | `PROJECT_MEMORY.md` | file | missing |
| `docs/fork/COACH.md:1050` | `CoachEntryMode` | type | missing |
| `docs/fork/DETAILS.md:225` | `../ATTRIBUTION.md` | file | missing |
| `docs/fork/EXERCISE_CONTENT_AND_MEDIA.md:5` | `NOTICE.md` | file | missing |
| `docs/fork/THIRD_PARTY_NOTICES.md:10` | `NOTICE.md` | file | missing |
| `docs/fork/THIRD_PARTY_NOTICES.md:25` | `LICENSE.txt` | file | missing |
| `docs/fork/THIRD_PARTY_NOTICES.md:25` | `NOTICE.txt` | file | missing |
| `docs/fork/TRAINING_LOAD_PLAN.md:721` | `coach-plans.json` | file | missing |
| `docs/fork/android/FORGE-PARITY.md:106` | `ForgeEditableLayoutList` | type | missing |
| `docs/fork/android/FORGE-PARITY.md:109` | `RestWord` | type | missing |
| `docs/fork/android/FORGE-PARITY.md:197` | `MoreDest` | type | missing |
| `docs/fork/android/FORGE-PARITY.md:205` | `FocusAreaPage` | type | missing |
| `docs/fork/android/FORGE-PARITY.md:231` | `ClassicScoreRing` | type | missing |
| `docs/fork/android/FORGE-PARITY.md:244` | `MiniMusclePreview` | type | missing |
| `docs/fork/android/INVENTORY.md:22` | `IntelligenceEngine+Healthspan.swift` | file | missing |
| `docs/fork/android/INVENTORY.md:23` | `IntelligenceEngine+RhythmAge.swift` | file | missing |
| `docs/fork/android/INVENTORY.md:24` | `MaxHRPeakSeries.swift` | file | missing |
| `docs/fork/android/PARITY-2026-12-05.md:58` | `ForgeNightDetailCard` | type | missing |
| `docs/fork/android/PARITY-2026-12-05.md:92` | `MomentumSection` | type | missing |
| `docs/fork/android/PARITY-PLAN.md:33` | `HostedPalette` | type | missing |
| `docs/fork/android/PARITY-PLAN.md:33` | `LocalHostedChrome` | type | missing |
| `docs/fork/android/PARITY-PLAN.md:84` | `RealDataParityTests` | type | missing |
| `docs/fork/android/PARITY-PLAN.md:109` | `ForgeGoalsPage` | type | missing |
| `docs/fork/android/PARITY-PLAN.md:117` | `StrandCoach` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:17` | `NewDesignHub` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:84` | `ForgeSettingsPage` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:84` | `ForgeSettingsSub` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:84` | `HostedPage` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:84` | `SubScreen` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:85` | `ProfileSection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:85` | `GoalsSettingsSection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:85` | `TrainingSettingsSection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:85` | `LanguageUnitsSection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:85` | `AppearanceSection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:85` | `TodayCardsSection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:85` | `BackgroundCard` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:85` | `CalculationsSection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:85` | `DataBackupSection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:85` | `StepsSourceCard` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:85` | `HelpSection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:85` | `LabSection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:85` | `AboutSection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:85` | `SettingRow` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:85` | `LinkRow` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:85` | `HubRow` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:92` | `AllSettings` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:161` | `ForgeSettingsSub.ExerciseMedia` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:161` | `ForgeExerciseMediaSettings` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:163` | `ForgeSettingsSub.TestCentre` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:165` | `ForgeSettingsSub.BackupSync` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:170` | `ForgeSettingsSub.DataSources` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:172` | `ForgeSettingsSub.Limitations` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:203` | `StrapSettingsPage` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:204` | `DevicesSourcesSettings` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:204` | `ForgeDevicesSourcesPage` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:210` | `ForgeSettingsSub.ScoringGuide` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:210` | `ForgeSettingsSub.HowScores` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:210` | `HowScoresPage` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:211` | `ForgeSettingsPage.tint()` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:213` | `ForgeSettingsPage.subtitleRes` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:217` | `ProjectHubSection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:221` | `ProjectSharingCard` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:222` | `ForgeSettingsSub.ProjectRoadmap` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:222` | `RoadmapPlanSection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:223` | `ForgeSettingsSub.ProjectProblems` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:223` | `ProblemsSection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:224` | `ForgeSettingsSub.ProjectWishes` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:224` | `WishesSection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:225` | `ForgeSettingsSub.RawDonation` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:225` | `RawDonationSection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:231` | `ProfileHead` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:237` | `ProfileStepper` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:244` | `ForgeSettingsSub.HrZones` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:254` | `GoalNotificationsCard` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:265` | `StrapConnectionSettings` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:265` | `ForgeSettingsSub.StrapConnection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:272` | `BatteryRecordingSettings` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:273` | `HeartRateSharingSettings` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:273` | `ForgeSettingsSub.HeartRateSharing` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:275` | `ForgeSettingsSub.StepsCalibration` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:285` | `StrapActionsSection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:285` | `NotificationsSection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:286` | `NapDetection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:287` | `ForgeSettingsSub.NapDetection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:288` | `ForgeSettingsSub.WristAlerts` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:289` | `ForgeSettingsSub.Rhythm` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:289` | `AutomationsScope.All` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:296` | `MomentsStore` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:299` | `HrCeilingMonitor` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:312` | `InactivityCard` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:314` | `CyclePagePrefs` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:318` | `TrainingLoadWorker` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:327` | `TrainingStepPrefs.weightIncrementKg` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:332` | `RestTimerPrefs` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:338` | `RestTimerPrefs.STRAP_DOUBLE_TAP` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:358` | `DashboardStyleSection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:368` | `CoachFeatureCard` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:369` | `CoachSettingsPages` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:369` | `CoachSettingsSection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:370` | `CoachBackgroundModelsCard` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:370` | `CoachUsageCard` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:371` | `ForgeGoalsPage` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:372` | `CoachSharedSettingsCards` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:372` | `CoachTodayCard` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:372` | `CoachIdentityRow` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:372` | `MorningSuggestionSwitch` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:372` | `CoachRemindersCard` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:373` | `CoachNavRow` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:389` | `WeekStartPrefs` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:401` | `MenuPicker` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:401` | `ThemePresetChoice` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:405` | `ForgeColorWell` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:415` | `TodaySurfacePrefs` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:415` | `LocalTodaySurface` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:415` | `ForgeCard` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:416` | `BackgroundPhotoControls` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:416` | `ForgeSceneBackdrop` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:423` | `CoachBreathPrefs` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:433` | `ScoreRepairSection` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:436` | `ForgeSettingsSub.Charge` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:450` | `ForgeSettingsSub.Storage` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:450` | `StorageSettingsPage` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:451` | `StepsSourceCard()` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:457` | `ForgeSettingsSub.HowNoopWorks` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:458` | `ScoringGuide` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:486` | `TestCentreSettingsPage` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:486` | `ForgeSettingsSub.ClassicTestCentre` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:487` | `BackupSyncSettingsPage` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:495` | `AcknowledgementsPage` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:504` | `ForgeSettingsSub.WhatsNew` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:506` | `ForgeSettingsSub.Acknowledgements` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:525` | `ForgeSettingsSub.AllSettings` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:531` | `ForgeSettingsSub.SelfHostedPush` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:537` | `ForgeUi.retireClassicScreens` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:540` | `ForgeSettingsSub.HealthWellness` | type | missing |
| `docs/fork/android/SETTINGS-PARITY.md:647` | `ForgeAccent` | type | missing |
| `docs/fork/android/STATUS.md:18` | `SettingsPageHead` | type | missing |
| `docs/fork/android/STATUS.md:18` | `ForgeSettingsPage.tint()` | type | missing |
| `docs/fork/android/STATUS.md:30` | `GoalNoticeActionReceiver` | type | missing |
| `docs/fork/android/STATUS.md:31` | `HostedPalette` | type | missing |
| `docs/fork/android/STATUS.md:32` | `TodayLayoutDefaults` | type | missing |
| `docs/fork/android/STATUS.md:32` | `ForgeTodayCustomization` | type | missing |
| `docs/fork/android/STATUS.md:32` | `ForgeSleepCustomization` | type | missing |
| `docs/fork/android/STATUS.md:65` | `ForgeGoalsPage` | type | missing |
| `docs/fork/android/STATUS.md:84` | `DashboardStylePrefs.STYLES` | type | missing |
| `docs/fork/android/STATUS.md:127` | `android-swift-core.yml` | file | missing |
| `docs/fork/android/STATUS.md:154` | `ForgeOverlayHost` | type | missing |
| `docs/fork/android/STATUS.md:155` | `LocalHostedChrome` | type | missing |
| `docs/fork/android/STATUS.md:275` | `PageTitle` | type | missing |
| `docs/fork/android/STATUS.md:284` | `DexFile.openDexFileNative` | type | missing |
| `docs/fork/android/STATUS.md:290` | `HardwareRenderer` | type | missing |
| `docs/fork/android/STATUS.md:297` | `StringFormatInvalid` | type | missing |
| `docs/fork/android/STATUS.md:297` | `StringFormatCount` | type | missing |
| `docs/fork/android/STATUS.md:298` | `MissingQuantity` | type | missing |
| `docs/fork/android/STATUS.md:322` | `StatementAuthorizer.swift` | file | missing |
| `docs/fork/android/STATUS.md:358` | `NoopSpike` | type | missing |
| `docs/fork/old-screens-readiness.md:84` | `NewDesignHub` | type | missing |
| `docs/fork/old-screens-readiness.md:86` | `AllSettings` | type | missing |
| `docs/fork/old-screens-readiness.md:87` | `LocalHostedChrome` | type | missing |
| `docs/fork/old-screens-readiness.md:88` | `PageTitle` | type | missing |
| `docs/fork/old-screens-readiness.md:98` | `ForgeSettingsSub` | type | missing |
| `docs/fork/opengym-integration.md:266` | `NOTICE.md` | file | missing |
| `docs/fork/redesign-prompts.md:11` | `noop-redesign-briefing.md` | file | missing |
| `docs/fork/redesign-prompts.md:11` | `docs/redesign-briefing.md` | file | missing |
| `docs/fork/redesign-prompts.md:12` | `noop-ringe-kacheln.html` | file | missing |
| `docs/fork/redesign-prompts.md:12` | `docs/design/mockup-today.html` | file | missing |
| `docs/fork/redesign-prompts.md:13` | `docs/redesign-prompts.md` | file | missing |
| `docs/fork/redesign-prompts.md:54` | `docs/ui-inventory.md` | file | missing |
| `docs/fork/redesign-prompts.md:54` | `docs/ui-findings.md` | file | missing |
| `docs/fork/redesign-prompts.md:69` | `docs/decisions.md` | file | missing |
| `docs/fork/research/openstrap-ecg-adaptation.md:161` | `AppState` | type | missing |
| `docs/fork/research/sideload-folder-picker.md:161` | `ResignAppOperation.swift` | file | missing |
| `docs/fork/today-ui-fixes-2026-10-03.md:24` | `AdaptiveHeaderLayout` | type | missing |
| `docs/fork/today-ui-fixes-2026-10-03.md:32` | `AdaptiveHeaderLayoutTests` | type | missing |

**upstream-Doku** (74)

| Fundstelle | Verweis | Art | Befund |
|---|---|---|---|
| `docs/BLE_REVERSE_ENGINEERING.md:114` | `WhoopPacket.framed_packet` | type | missing |
| `docs/BUILD.md:79` | `GRDB.swift` | file | missing |
| `docs/BUILD.md:425` | `setup-android-sdk.sh` | file | missing |
| `docs/CONTRIBUTING.md:186` | `parity-governance.yml` | file | deleted-in-fork |
| `docs/CONTRIBUTING.md:677` | `GRDB.swift` | file | missing |
| `docs/DEVICE_DRIVER_ARCHITECTURE.md:24` | `XxxHRSource` | type | missing |
| `docs/OURA_PROTOCOL.md:10` | `docs/horizon-ring3-protocol-cheatsheet.md` | file | missing |
| `docs/OURA_PROTOCOL.md:11` | `docs/ring-5-observations.md` | file | missing |
| `docs/OURA_PROTOCOL.md:12` | `docs/ring-features.md` | file | missing |
| `docs/OURA_PROTOCOL.md:13` | `docs/spo2-calibration.md` | file | missing |
| `docs/OURA_PROTOCOL.md:14` | `docs/.../heartbeat_replication_guide.md` | file | missing |
| `docs/OURA_PROTOCOL.md:14` | `heartbeat_complete_flow.md` | file | missing |
| `docs/OURA_PROTOCOL.md:19` | `docs/apk-findings.md` | file | missing |
| `docs/OURA_PROTOCOL.md:19` | `docs/protocol-notes.md` | file | missing |
| `docs/OURA_PROTOCOL.md:24` | `event_data_definition.md` | file | missing |
| `docs/OURA_PROTOCOL.md:333` | `CheckSleepAnalysis` | type | missing |
| `docs/OURA_PROTOCOL.md:687` | `EcoreWrapper.nativeCalculateSpO2Simple` | type | missing |
| `docs/OURA_PROTOCOL.md:762` | `RepNumericRangeError` | type | missing |
| `docs/OURA_PROTOCOL.md:947` | `Acm2g50Hz` | type | missing |
| `docs/OURA_PROTOCOL.md:1061` | `FeatureDefinitions.ActivityRealSteps` | type | missing |
| `docs/OURA_PROTOCOL.md:1221` | `unvalidated-events.md` | file | missing |
| `docs/OURA_PROTOCOL.md:1296` | `ring-features.md` | file | missing |
| `docs/PRIVACY_SECURITY.md:212` | `ThisDeviceOnly` | type | missing |
| `docs/PRIVACY_SECURITY.md:241` | `DownloadManager` | type | missing |
| `docs/PRIVACY_SECURITY.md:271` | `Packages/StrandCore/ProjectFeed.swift` | file | missing |
| `docs/RAW_DATA_CAPTURE.md:97` | `meta.json` | file | missing |
| `docs/RAW_DATA_CAPTURE.md:99` | `imu-coverage.json` | file | missing |
| `docs/WHOOP5_DEEP_DATA.md:127` | `capture.json` | file | missing |
| `docs/superpowers/plans/2026-06-27-oura-live-api-import-2-network-auth.md:870` | `OuraSecrets.xcconfig` | file | missing |
| `docs/superpowers/plans/2026-06-29-oura-local-ble-architecture.md:5` | `OuraProbeSource` | type | missing |
| `docs/superpowers/plans/2026-06-29-oura-local-ble-architecture.md:26` | `InstallKey` | type | missing |
| `docs/superpowers/plans/2026-06-29-oura-local-ble-architecture.md:86` | `Packages/WhoopStore/.../OuraStreamMapping.swift` | file | missing |
| `docs/superpowers/plans/2026-07-10-android-sleep-stage-timeline.md:13` | `StageLegend` | type | missing |
| `docs/superpowers/specs/2026-06-12-windows-port-design.md:69` | `WindowsBleClient` | type | missing |
| `docs/superpowers/specs/2026-06-16-light-theme-design.md:16` | `LocalPalette` | type | missing |
| `docs/superpowers/specs/2026-06-16-light-theme-design.md:16` | `PaletteTheme` | type | missing |
| `docs/superpowers/specs/2026-06-19-v5-haptic-biofeedback-design.md:201` | `BehaviorSettings` | type | missing |
| `docs/superpowers/specs/2026-06-19-v5-health-records-design.md:96` | `AppleClinicalRecordsImporter.swift` | file | missing |
| `docs/superpowers/specs/2026-06-19-v5-insights-correlation-engine-design.md:74` | `DisconnectDetector` | type | missing |
| `docs/superpowers/specs/2026-06-19-v5-insights-correlation-engine-design.md:188` | `DamageForecast.swift` | file | missing |
| `docs/superpowers/specs/2026-06-19-v5-insights-correlation-engine-design.md:189` | `DisconnectDetector.swift` | file | missing |
| `docs/superpowers/specs/2026-06-19-v5-insights-correlation-engine-design.md:192` | `DamageForecastTests` | type | missing |
| `docs/superpowers/specs/2026-06-19-v5-insights-correlation-engine-design.md:192` | `DisconnectDetectorTests` | type | missing |
| `docs/superpowers/specs/2026-06-19-v5-local-multi-device-fusion-design.md:62` | `Packages/StrandAnalytics/.../DayOwnerResolver.swift` | file | missing |
| `docs/superpowers/specs/2026-06-19-v5-local-multi-device-fusion-design.md:304` | `reference_noop_build_test_env.md` | file | missing |
| `docs/superpowers/specs/2026-06-19-v5-raw-signal-ai-coach-design.md:80` | `CoachToolKit` | type | missing |
| `docs/superpowers/specs/2026-06-19-v5-raw-signal-ai-coach-design.md:223` | `CoachToolPlanner` | type | missing |
| `docs/superpowers/specs/2026-06-19-v5-rhythm-screening-design.md:64` | `RhythmWindowResult` | type | missing |
| `docs/superpowers/specs/2026-06-19-v5-rhythm-screening-design.md:191` | `RhythmService` | type | missing |
| `docs/superpowers/specs/2026-06-19-v5-rhythm-screening-design.md:201` | `RhythmState` | type | missing |
| `docs/superpowers/specs/2026-06-19-v5-skin-temp-suite-design.md:116` | `CyclePhase` | type | missing |
| `docs/superpowers/specs/2026-06-19-v5-skin-temp-suite-design.md:118` | `IllnessSignal` | type | missing |
| `docs/superpowers/specs/2026-06-19-v5-umbrella-design.md:26` | `docs/superpowers/specs/2026-06-15-multi-source-bands-and-age-engine-design.md` | file | missing |
| `docs/superpowers/specs/2026-06-19-v5-umbrella-design.md:27` | `docs/superpowers/specs/2026-06-12-noop-mind-mental-health-design.md` | file | missing |
| `docs/superpowers/specs/2026-06-19-v5-umbrella-design.md:28` | `docs/superpowers/specs/2026-06-12-noop-third-party-imports-design.md` | file | missing |
| `docs/superpowers/specs/2026-06-19-v5-umbrella-design.md:29` | `docs/superpowers/specs/2026-06-10-gps-workout-activities-design.md` | file | missing |
| `docs/superpowers/specs/2026-06-19-v5-umbrella-design.md:137` | `Packages/StrandDesign/.../Palette.swift` | file | missing |
| `docs/superpowers/specs/2026-06-19-v5-umbrella-design.md:269` | `AboutLegalView` | type | missing |
| `docs/superpowers/specs/2026-06-19-v5-umbrella-design.md:343` | `AboutLegalScreen` | type | missing |
| `docs/superpowers/specs/2026-06-19-v5-umbrella-design.md:376` | `AboutLegalView.swift` | file | missing |
| `docs/superpowers/specs/2026-06-19-v5-umbrella-design.md:377` | `LegalContent` | type | missing |
| `docs/superpowers/specs/2026-06-27-oura-live-api-import-design.md:72` | `openapi-1.35.json` | file | missing |
| `docs/superpowers/specs/2026-06-27-oura-live-api-import-design.md:140` | `Packages/WhoopStore/.../Database.swift` | file | missing |
| `docs/superpowers/specs/2026-06-27-oura-live-api-import-design.md:141` | `Packages/StrandImport/.../ImportModels.swift` | file | missing |
| `docs/superpowers/specs/2026-06-27-oura-live-api-import-design.md:267` | `PublicSample` | type | missing |
| `docs/superpowers/specs/2026-06-27-oura-live-api-import-design.md:363` | `StrandOura` | type | missing |
| `docs/superpowers/specs/2026-06-27-oura-live-api-import-design.md:378` | `OuraAuth.swift` | file | missing |
| `docs/superpowers/specs/2026-06-27-oura-live-api-import-design.md:379` | `OuraEnvironment.swift` | file | missing |
| `docs/superpowers/specs/2026-06-27-oura-live-api-import-design.md:384` | `OuraSecrets.xcconfig` | file | missing |
| `docs/superpowers/specs/2026-06-29-oura-onboarding-ux.md:3` | `Strand/BLE/OuraProbeSource.swift` | file | missing |
| `docs/superpowers/specs/2026-07-04-live-sessions-design.md:82` | `SessionState` | type | missing |
| `docs/superpowers/specs/2026-07-04-live-sessions-design.md:82` | `CoachCue` | type | missing |
| `docs/superpowers/specs/2026-07-04-live-sessions-design.md:84` | `LiveSession` | type | missing |
| `docs/superpowers/specs/2026-07-10-android-sleep-stage-timeline-design.md:12` | `StageLegend` | type | missing |

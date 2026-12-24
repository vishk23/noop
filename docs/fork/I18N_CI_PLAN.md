# Übersetzungen und Testläufe – Untersuchung und Plan

Stand: 2026-12-09 · Branch: `claude/practical-allen-32lq19` · Status: **auf dem Branch umgesetzt, nicht auf `main`.**
Was umgesetzt, was geprüft und was offen ist, steht in §0. Die Untersuchung ab §1 beschreibt den Stand vom 2026-12-08.

Zwei Fragen des Owners:
1. **Übersetzungen:** Warum tauchen in Deutsch, Spanisch und den anderen Sprachen englische Wörter auf, und wie lässt sich
   das dauerhaft absichern?
2. **Testläufe:** Läuft alles, was laufen sollte? Fehlt etwas, wird etwas ohne Grund ausgelassen, oder ist etwas
   fahrlässig?

Alle Zahlen ab §1 stammen aus dem Baum `a679621` (2026-12-08). Die Messskripte stehen in §7.

---

## 0. Umsetzungsstand (2026-12-09)

Die Entscheidungen E1 bis E7 (§6) sind so getroffen:
- E1: Echos werden pro Schlüssel geprüft.
- E2: Die Score-Namen bleiben standardmäßig englisch.
- E3: Der Android-Bildschirm-Job startet nur von Hand, bis ein erster Lauf grün ist.
- E4: Der iOS-Scan und die iOS-Tests sind vor jedem Release Pflicht.
- E5: Agenten übersetzen, Deutsch sieht der Owner durch.
- E6: Kein traditionelles Chinesisch auf Android.
- E7: Die Kotlin-Kopien werden mit dem Kern-Umzug gelöscht.

| Paket | Commit | Was jetzt gilt |
|---|---|---|
| Q0, Q6 | `6d85e1b` | Jede Test-Suite steht in einem Lauf. `Tools/test_inventory.py` prüft das und schreibt [`TEST_MATRIX.md`](TEST_MATRIX.md). `NoopCoreJNI` steht in der Paket-Matrix. `local-tests.sh` testet auch die abhängigen Pakete und die iOS-Tests. `pre-push` lehnt einen Push auf `main` ab, solange CI fehlt, noch läuft oder rot ist. Auslassen geht nur mit Begründung im Commit: `Local-tests: skipped (<Grund>)` oder `Main-CI: overridden (<Grund>)`. Release- und Testing-Build warten auf `core-linux` und Android-CI. Zwei Tests, die immer übersprungen wurden, sind entfernt. |
| Q3 | `62cb78b` | `Tools/core-linux.sh` und `core-linux.yml` testen alle Kernpakete unter Linux: 13 Pakete, 8151 Tests, 0 Fehler, 5 übersprungen. `GoalPreferenceImageTests` vergleicht mit einer festen Apple-Tabelle; ein zusätzlicher Test prüft auf Apple-Geräten gegen das echte Foundation. Die Android-Kern-Tabelle kennt Pluralformen. |
| Q1, Q5 | `b498fdf` | Das Übersetzungs-Gate prüft jeden Schlüssel in jeder angebotenen Sprache. Eine Übersetzung, die dem Englischen gleicht, fällt durch. Ausnahmen müssen benannt sein: im Glossar (112 Begriffe), in der Allowlist mit Begründung oder im Rückstand, der nur schrumpfen darf. Das Gate prüft auch die Kernpakete; 252 bekannte Fundstellen stehen in `Tools/i18n_core_baseline.json`. 684 verwaiste Einträge sind gelöscht. Vor einem Release läuft `--strict`. |
| Q2 | `a4da29d`, `ea74d66` | Der Rückstand ist abgebaut, von 2791 auf 0. Die deutschen Übersetzungen sieht der Owner noch durch. |
| Q4 | `b731331`, `ea74d66` | 140 Seiten haben eine feste ID (`docs/fork/pages.json`). Die Erfassung scrollt jede Seite bis zum Ende, fotografiert sie und liest den Text aus. `Tools/i18n_screen_scan.py` findet englischen Text darin. `/screen-review` lässt Haiku die Fotos auf Darstellungsfehler prüfen. Debug-Builds auf Android haben die Pseudo-Sprache `en-XA`. Android-Lint prüft in CI fehlende Übersetzungen, Pluralformen und Platzhalter. |
| Fehler | `b6f4831` | Android: Die Ziel-Einstellungen landen jetzt dort, wo die Ziele sie lesen (§0.1). |

### 0.1 Nebenbei gefundener Fehler

Auf Android hatten die Ziel-Einstellungen keine Wirkung, und zwar Ziel-Limits, Ruhetage, Motivation und Schrittziel.
Die Einstellungsseiten schrieben sie in den UserDefaults des Kerns. Die Ziele lesen sie aber aus dem gespeicherten
Ziel-Abbild in der Datenbank. Der Fehler kam am 2026-12-06 mit `29f0d5c` hinein und war in keinem Release.

Seit der Korrektur gilt:
- Die Ziel-Schlüssel liegen auf Android nur noch im Ziel-Abbild.
- Werte, die ein früherer Build in die UserDefaults geschrieben hat, werden übernommen, wo das Abbild keinen Wert hat.
- Das Schrittziel hat einen einzigen Speicher für Einstellungen, Kacheln und Ziel-Abgleich.
- Apple ist unverändert.

### 0.2 Hier geprüft, nicht geprüft

**Geprüft auf Linux:**
- alle Kernpakete (siehe Q3);
- die `Tools/`-Tests und `i18n_audit.py --strict`;
- Android ohne Swift-Kern (`-Pnoop.swiftCore=false`, JDK 17): Kompilieren, die Unit-Tests beider Varianten mit je
  6843 Tests sowie Lint mit 0 Befunden. Drei Fehler in `StrapLogArchiveTest` treten auch auf dem unveränderten Baum
  auf, weil der Lauf als root `setWritable(false)` ignoriert.

**Nicht geprüft:**
- alles, was einen Mac braucht: Apple-Builds, `StrandTests`, `NOOPiOSTests`, das neue Target `NOOPiOSUITests`
  (nie kompiliert) und der Darwin-Teil von `GoalPreferenceImageTests`;
- eine APK mit dem Swift-Kern, Emulator und Geräte;
- die neuen und geänderten Workflows auf GitHub.

Vor einem Push auf `main` läuft `Tools/local-tests.sh` einmal auf dem Mac. Das Format des Prüfstempels hat sich
geändert, ein alter Stempel gilt nicht mehr.

### 0.3 Offen

- Der Owner sieht die deutschen Übersetzungen durch. Unsichere Stellen haben die Übersetzungs-Agenten gemeldet,
  etwa „Still“ → „Ruhig“, die Theme-Namen Frosted und Mint, italienisch „Record“.
- Watch und Complications zeigen „Ladung/Anstrengung/Ruhe“. Nach E2 sollten dort die englischen Score-Namen stehen.
- Der Schalter „Score-Namen in meiner Sprache“ wirkt nur auf Deutsch. Für die anderen acht Sprachen fehlen die Namen
  in `ScoreNames.xcstrings`.
- Q5 läuft weiter: Die 252 Kern-Fundstellen werden schrittweise übersetzbar gemacht.
- `core-linux.yml` legt einen SwiftPM-Cache von rund 8 GB an. Beim ersten Lauf auf GitHub ist zu prüfen, ob das
  Cache-Limit reicht.
- Android-Momentum nimmt das Schrittziel nur aus dem täglichen Schrittziel der Ziele, Apple liest zusätzlich das
  Schrittziel aus den Einstellungen. Diese Lücke bestand schon vor der Korrektur.
- `android-screens.yml` wird auf Push umgestellt, sobald ein erster Lauf von Hand grün war. Die Pfadliste dafür
  steht im Workflow als Kommentar.

---

## 1. Kurzfassung

**Übersetzungen.**
- Die Kataloge sind zu 100 % „vollständig“. Trotzdem sind im Hauptkatalog **476 Übersetzungen** (Schlüssel × Sprache, nur
  aktive Schlüssel) wörtlich englisch und als „übersetzt“ markiert, zum Beispiel:
  - „Plan needs your check“;
  - „Show all %lld actions“;
  - „Possible workout found for %@“.
- Die CI-Prüfung lässt das zu, weil sie bestehende Fälle nur **zählt** und eine Obergrenze hält.
- Sie verlangt Vollständigkeit nur für **5 der 9 Sprachen**. Italienisch, Russisch und beide Chinesisch laufen nur über
  eine weiche Grenze.
- Sie durchsucht den **gemeinsamen Kern nicht**. Dort entsteht aber Text, den beide Apps zeigen.
- **Kein automatischer Lauf** zeigt je einen Bildschirm in einer anderen Sprache als Englisch. Was zur Laufzeit englisch
  bleibt, sieht deshalb nur, wer die App benutzt.

**Testläufe.**
- Die Grundlage ist solide (Zahlen gerundet): rund 6800 Android-JVM-Tests, 4300 StrandTests, 8100 Tests in den
  Paket-Suites und 775 Python-Tests.
- Es gibt aber Suites, die **nie** laufen:
  - die 42 iOS-Tests (`NOOPiOSTests`, unter anderem der Schutz gegen falsches Zurückschreiben nach Apple Health);
  - die zwei Gerätetests des Android-Kerns.
- **Der Android-Kern selbst (`NoopCoreJNI`, 554 Tests) läuft in keiner CI.** Lokal läuft er nur, wenn eine Datei direkt in
  seinem Ordner geändert wurde. Er läuft nicht, wenn sich eines der sieben Pakete ändert, aus denen er besteht. Er läuft
  auch nicht bei Änderungen an den 208 App-Dateien, die in ihn verlinkt sind.
- Ein Probelauf zeigt: Er lässt sich auf Linux testen. Nach vier kleinen Änderungen bestehen 539 der 554 Tests, einer
  ist übersprungen. Die 14 gescheiterten Prüfungen stehen alle in einem Test, der die Foundation der Plattform als
  Maßstab nimmt (§4.4).
- Mehrere Lücken haben einen dokumentierten Grund: macOS-Runner sind teuer und knapp, und GitHub hatte die Actions
  pausiert.
- Sechs haben **keinen erkennbaren Grund**. Sie sind entstanden, weil neue Suites nirgends eingetragen wurden.
  Absicht oder Fahrlässigkeit ist nirgends zu erkennen. Einige Lücken decken aber echte Risiken nicht ab: Datenverlust,
  Apple Health, den Android-Kern.

**Vorschlag in vier Punkten.**
1. Übersetzungen werden pro Schlüssel und Sprache geprüft, in allen neun Sprachen und auch im Kern.
2. Ein Lauf liest jede Seite in jeder Sprache vom Bildschirm und meldet jedes sichtbare englische Wort.
3. Jede Test-Suite muss in einem Lauf eingetragen sein; ein Test prüft das.
4. Der Kern wird auf einem billigen Linux-Runner bei jedem Push getestet.

---

## 2. Übersetzungen: Ausgangslage

### 2.1 Was es heute gibt

- **Sprachen:** Englisch plus neun Zielsprachen (de, es, fr, it, pt-PT, pl, ru, zh-Hans, zh-Hant), eine Liste in
  `AppLanguageCatalog` (StrandCore).
  - Android bietet acht davon an.
  - zh-Hant fehlt auf Android bewusst, weil es keine `values-b+zh+Hant` gibt (`AppLanguage.kt`).
- **iOS:** acht String Catalogs. Der große ist `Strand/Resources/Localizable.xcstrings` mit 12 922 Schlüsseln.
- **Android:** `res/values*/strings.xml`, 8884 übersetzbare Einträge.
- **Kern auf Android:** `CoreLocalization` übersetzt Text, den der Swift-Kern schreibt. Grundlage ist eine Tabelle je
  Sprache, die der Build aus dem iOS-Katalog erzeugt (`buildCoreLocalization` in `android/app/build.gradle.kts`).
- **Prüfung:** `Tools/i18n_audit.py --ci` in `i18n-coverage.yml`, bei jedem PR und jedem Push auf `main`. Sie prüft:
  - hart codierte UI-Literale in Kotlin und in den Apple-App-Ordnern (Diff gegen die Basis, Bestand in einer Baseline);
  - Vollständigkeit der **Fokus-Sprachen de, es, fr, pt-PT, pl**;
  - die übrigen Sprachen gegen eine Obergrenze (heute 52 bekannte Lücken);
  - „Echos“: Übersetzungen, die wörtlich dem englischen Schlüssel gleichen, gegen eine Obergrenze je Katalog und Sprache
    (heute 673);
  - Formatplatzhalter und Leerzeichen am Rand.
- Dazu kommen Einzeltests, zum Beispiel `test_home_i18n.py`, `test_steps_i18n.py` und `GermanLocalizationTest.kt`.

### 2.2 Messung

**iOS-Hauptkatalog** (`Strand/Resources/Localizable.xcstrings`). Echo heißt: Wert gleich englischem Schlüssel, Status
„translated“, mindestens zwei echte Wörter. Gezählt nach der Regel des Audits.

| Sprache | fehlt | Echos | davon ≥ 3 Wörter |
|---|---|---|---|
| de | 0 | 64 | 46 |
| es | 0 | 92 | 63 |
| fr | 0 | 87 | 58 |
| it | 0 | 85 | 59 |
| pt-PT | 0 | 83 | 58 |
| pl | 0 | 13 | 3 |
| ru | 0 | 79 | 58 |
| zh-Hans | 0 | 80 | 57 |
| zh-Hant | 0 | 79 | 57 |

- Von den 662 Echos im Hauptkatalog gehören **476 zu aktiven Schlüsseln**. 186 gehören zu Schlüsseln, die Xcode als
  `stale` markiert, also zu Code, der nicht mehr existiert.
- Beispiele auf Deutsch, alle aktiv und wörtlich englisch:
  - „This date has passed, but nothing has been assumed.“
  - „Plan needs your check“
  - „Link activity“
  - „Show all %lld actions“
  - „Please review the draft.“
  - „Goal-week tracking is loading.“
  - „This week %lld/%lld“
  - „Possible workout found for %@“
  - „%@ is still open“
  - „Daily actions“
  - „No draft waiting“
- Nicht gezählt sind Echos in Pluralformen, Echos aus einem Wort und Echos gegen einen englischen Wert, der vom Schlüssel
  abweicht. Das Audit sieht diese drei Fälle nicht (§2.3, Ü3).

**Android** (`res/values-*/strings.xml` gegen `values/`):

| Ordner | fehlt | davon `__native` | Echos (≥ 2 Wörter) |
|---|---|---|---|
| values-de | 1 | 0 | 37 |
| values-es | 187 | 187 | 65 |
| values-fr | 187 | 187 | 39 |
| values-it | 187 | 187 | 71 |
| values-pl | 187 | 187 | 46 |
| values-pt-rPT | 187 | 187 | 29 |
| values-ru | 240 | 187 | 37 |
| values-zh | 187 | 187 | 43 |

- Die 187 `__native`-Einträge sind die Score-Namen in der App-Sprache. Es gibt sie nur auf Deutsch (§2.3, Ü7).
- In Russisch fehlen dazu etwa zehn echte Texte, unter anderem `forge_lg_warmup_badge`, `forge_ef_rpe` und
  `forge_tl_method_sources`. Die übrigen fehlenden sind reine Formatstrings.
- Ein fehlender Android-String fällt **ohne Warnung auf Englisch** zurück (`values/`). Android Lint, das das als
  `MissingTranslation` meldet, läuft in keinem Job.

**Kern:**
- 1479 `String(localized:)`-Texte in den Paketen außer StrandDesign. 1477 davon haben einen Katalogeintrag, 7 haben
  Pluralformen.
- Die Android-Tabelle übernimmt nur einfache Einträge (`stringUnit`), keine Pluralformen. Diese 7 Texte bleiben auf
  Android in **jeder** Sprache englisch.
- Daneben stehen in den Kernpaketen rund **1600 englische Sätze als einfache Strings** (Heuristik: groß geschrieben, mindestens drei Wörter, keine Logzeile).
  Viele davon sind korrekt:
  - Coach-Prompts für das Sprachmodell;
  - eigene Sprachtabellen wie im Journal;
  - Zustände, die die UI übersetzt. `SkinTempCardsView` übersetzt zum Beispiel die Zyklus-Hinweise an der Grenze.
- Ob ein bestimmter Satz den Bildschirm erreicht, lässt sich statisch nicht sicher sagen. Genau dafür ist der Laufzeit-Scan
  in §3.3 gedacht.

### 2.3 Befunde

| # | Befund | Folge | Schwere |
|---|---|---|---|
| Ü1 | **476 aktive Echos** stehen als „translated“ im Katalog. Das Audit hält nur ihre Anzahl je Katalog und Sprache unter einer Obergrenze. | Englische Sätze in allen Sprachen. Wird ein Echo behoben und eines neu eingeführt, bleibt die Zahl gleich, und das Gate merkt den Tausch nicht. | hoch |
| Ü2 | **Nur 5 von 9 Sprachen** sind hart geprüft (`LANGS` in `i18n_audit.py`). it, ru, zh-Hans und zh-Hant laufen über eine weiche Obergrenze. | Neue Lücken in vier Sprachen fallen erst auf, wenn die Obergrenze überschritten wird. | hoch |
| Ü3 | **Echo-Prüfung zu eng.** Sie vergleicht nur mit dem Schlüssel, nicht mit dem englischen Wert. Pluralformen und Platzhalter-Varianten prüft sie nicht, ein einzelnes Wort ignoriert sie. | „Settings“ oder „Open“ unübersetzt fällt nicht auf. Ebenso wenig ein Plural „%lld workouts“. | mittel |
| Ü4 | **Der Kern wird nicht durchsucht.** `CATALOGS` im Audit deckt `Strand`, `StrandiOS`, `StrandiOSShared`, die Uhr, die Widgets und StrandDesign ab. StrandCore, StrandAnalytics, StrandTraining, StrandImport und die eigenen Dateien von `NoopCoreJNI` fehlen; nur dessen nach `Strand/` verlinkte Dateien werden über `Strand/` mitgeprüft. | Text aus dem Kern ohne Katalogeintrag erscheint auf beiden Plattformen englisch, und keine Prüfung sieht ihn. | hoch |
| Ü5 | **Android-Kern verliert Pluralformen.** `buildCoreLocalization` liest nur `stringUnit`. | 7 Kerntexte bleiben auf Android immer englisch. Jeder neue Plural im Kern kommt dazu. | mittel |
| Ü6 | **Android-Lücken fallen still auf Englisch zurück.** Lint läuft nicht; das Audit prüft die Vollständigkeit nur für die Fokus-Sprachen. | Russisch fehlen etwa zehn Texte, die auf Englisch erscheinen. | mittel |
| Ü7 | **Score-Namen in der App-Sprache gibt es nur auf Deutsch.** `ScoreNames.xcstrings` enthält nur `de`; Android hat `__native` nur in `values-de`. | In den anderen Sprachen wirkt der Schalter „Namen in App-Sprache“ nicht. Recovery, Strain und Sleep bleiben englisch, laut 049de67 der gewollte Standard. Für Nutzer sieht das wie fehlende Übersetzung aus. | Entscheidung (E2) |
| Ü8 | **Kein Lauf zeigt eine Seite in einer anderen Sprache.** Android-Unit-Tests sind fest auf `en-US` gestellt (`build.gradle.kts`), StrandTests auf `en/US`. Nur `NOOPiOSTests` laufen auf Deutsch, und die laufen nie (T4). | Alles, was erst zur Laufzeit englisch wird, findet nur der Mensch: zusammengesetzte Strings, `Text(String)` mit Kern-Text, ein fehlender Android-Schlüssel. | hoch |
| Ü9 | **186 veraltete Schlüssel** (`stale`) liegen im Hauptkatalog und zählen in die Echo-Grenze. | Die Grenze ist höher als nötig und verdeckt echte Echos. | niedrig |
| Ü10 | **Score-Begriffe sind nur im Audit-Code festgelegt.** `TRAVELLING_TERMS` und `BRAND_PHRASES` sind eine Liste in Python, kein Glossar je Sprache. | Ob „Strap“, „Trend“ oder „Tracker“ übersetzt werden soll, entscheidet jeder Übersetzungslauf neu. | niedrig |

### 2.4 Wege, auf denen Englisch auf den Bildschirm kommt

| Weg | Beispiel | Wird heute gefunden? |
|---|---|---|
| Katalogwert ist der englische Text (Echo) | „Plan needs your check“ | nur als Zähler (Ü1) |
| Katalogwert fehlt in einer Nicht-Fokus-Sprache | neue Zeile ohne it/ru/zh | erst über der Obergrenze (Ü2) |
| Android-Schlüssel fehlt in `values-xx` | `forge_lg_warmup_badge` in ru | nur in Fokus-Sprachen (Ü6) |
| Kern schreibt Text ohne Katalogeintrag | ein `return "…"` in StrandAnalytics | nein (Ü4) |
| Kern-Plural auf Android | 7 Texte | nein (Ü5) |
| Zur Laufzeit zusammengesetzter Text oder `Text(String)` mit englischem Inhalt | Kern-Zustand als Satz | nein (Ü8) |
| Absicht: Score-Namen, Marken, Einheiten | Recovery, WHOOP, bpm | gewollt (Ü7, E2) |

---

## 3. Übersetzungen: Absicherung

Drei Schichten. Jede fängt, was die vorige nicht sehen kann.

### 3.1 Schicht 1 – Kataloge streng prüfen (statisch, Sekunden, bei jedem Push)

1. **Alle angebotenen Sprachen, eine Quelle.**
   - `i18n_audit.py` liest die Sprachen aus `AppLanguageCatalog.swift` (wie `gen_app_languages.py`), statt `LANGS` von Hand zu pflegen.
   - Jede angebotene Sprache ist hart geprüft. Die weiche Obergrenze für Nicht-Fokus-Sprachen entfällt.
   - Für Android gilt dasselbe für jede Sprache, die die Android-Auswahl anbietet.
2. **Echos pro Schlüssel statt Zähler.**
   - Eine Datei `Tools/i18n_allow.json` nennt jeden erlaubten Gleichlaut mit Katalog, Schlüssel, Sprache und Grund
     (Marke, Einheit, Fachbegriff, Owner-Entscheidung).
   - Alles andere ist ein Fehler, auch ein einzelnes Wort.
   - Verglichen wird mit dem **englischen Wert**. Geprüft werden auch alle Pluralformen und Varianten.
   - Der Tausch „eins behoben, eins neu“ fällt damit auf.
3. **Glossar statt Python-Liste.**
   - `docs/fork/i18n/glossary.json` legt fest, welche Begriffe in welcher Sprache wie heißen oder englisch bleiben: Charge,
     Effort, Rest, Strap, HRV, die Markennamen.
   - Das Audit liest daraus die erlaubten Gleichlaute.
   - Ein Test prüft die Einheitlichkeit: Wo der englische Text „Strap“ enthält, steht im Deutschen überall derselbe
     Begriff.
4. **Veraltete Schlüssel entfernen.** Die 186 `stale`-Einträge raus. Ein Test verbietet `stale` im Katalog, damit die Prüfung über das spricht, was die App zeigt.
5. **Kern einbeziehen.**
   - Das Audit durchsucht auch `Packages/StrandCore`, `StrandAnalytics`, `StrandTraining`, `StrandImport` und
     `NoopCoreJNI` (mit `Shared/`).
   - Regel für den Kern: Text, der angezeigt werden kann, ist `String(localized:)` mit Katalogeintrag in allen Sprachen,
     oder ein Zustand, den die UI übersetzt.
   - Ausgenommen sind ausgewiesene Coach-Prompts, Logzeilen und Fehlermeldungen für Entwickler. Sie werden über eine
     Markierung erkannt, etwa ein `// i18n: prompt` am Dateianfang oder eine Liste.
   - Der Bestand kommt in eine Liste, die nur kleiner werden darf. Diese Liste ist **pro Fundstelle**, nicht als Zahl.
6. **Android-Kern-Tabelle vollständig.**
   - `buildCoreLocalization` übernimmt Pluralformen (`variations.plural`), und `CoreLocalization` wählt die Form nach der
     Pluralregel der Sprache.
   - zh-Hant kommt dazu, sobald Android es anbietet (E6).
   - Ein Swift-Test in `NoopCoreJNI` prüft, dass jeder `String(localized:)`-Schlüssel des Kerns in jeder Sprache einen Wert hat (Skript `core_keys.py` aus §7 als Test).
7. **Android Lint, gezielt.**
   - `lintFullDebug` läuft mit nur diesen Prüfungen als Fehler: `MissingTranslation`, `ExtraTranslation`,
     `StringFormatMatches`, `StringFormatInvalid`, `MissingQuantity`.
   - Ein falscher Platzhalter in einer Übersetzung ist ein Absturz zur Laufzeit. Lint findet das, das Audit nur teilweise.

### 3.2 Schicht 2 – Pseudo-Sprache (findet hart codierten Text, bevor übersetzt wird)

- **Android:**
  - `isPseudoLocalesEnabled = true` im Debug-Build.
  - In `en-XA` erscheint jeder Ressourcen-Text verfremdet („[Ŝéţţîñĝš one two]“).
  - Der Build erzeugt dazu eine Kern-Tabelle `xa.l10n` in derselben Verfremdung.
  - Was im Lauf **nicht** verfremdet ist, kommt aus keiner Ressource: hart codiert oder zusammengesetzt.
- **iOS:**
  - Startargumente der Xcode-Pseudosprachen, `-NSAccentuateLocalizedStrings YES` oder `-NSDoubleLocalizedStrings YES`, dazu `-NSShowNonLocalizedStrings YES`.
  - Das letzte protokolliert jeden Schlüssel, der in keiner Tabelle steht.
- **Vorteil:** Der Lauf braucht keine fertigen Übersetzungen. Er findet Lücken also schon in dem Commit, der den Text
  einführt.

### 3.3 Schicht 3 – Sichtbares Englisch auf dem Bildschirm (Laufzeit)

Die stärkste Prüfung, weil sie unabhängig vom Weg ist, über den der Text entsteht.

- **Gemeinsames Werkzeug** `Tools/i18n_screen_scan.py`:
  - Liest je Seite eine Liste der sichtbaren Texte.
  - Bildet die Menge aller englischen Quelltexte: `values/strings.xml`, die englischen Katalogwerte und die Schlüssel der
    Kern-Tabelle.
  - Ein sichtbarer Text in Sprache X gilt als Fund, wenn er einem englischen Quelltext gleicht oder ein englisches Wort
    aus der Quellmenge enthält, das in X anders heißt.
  - Ausgenommen ist nur, was das Glossar erlaubt.
  - Ausgabe: Seite, Text, vermutete Herkunft (Katalog, Android, Kern).
- **Android:**
  - Emulator-Job auf `ubuntu` mit KVM.
  - Demo-Konto; alle Seiten über die vorhandenen Demo-Routen (`demo_tab` / `demo_route`, wie `Tools/parity_shots.sh`).
  - Je Sprache ein Durchlauf mit `uiautomator dump`, Sprache per `adb shell cmd locale` oder App-Einstellung.
  - Derselbe Job führt die zwei Gerätetests des Kerns aus (T2).
- **iOS:**
  - Ein UI-Test-Target `NOOPiOSUITests` startet die App je Sprache mit `-AppleLanguages` und den Demo-Routen.
  - Es sammelt die Beschriftungen aller sichtbaren Elemente als JSON und übergibt sie dem gemeinsamen Werkzeug.
  - Läuft lokal auf einem benannten Simulator (macOS-Runner sind knapp) und ist Pflicht vor jedem Release.
- **Umfang:** etwa 40 Seiten × 9 Sprachen. Auf Android sind das grob 15–25 Minuten. Der erste Lauf liefert die
  Arbeitsliste, danach ist er ein Gate.

### 3.4 Arbeitsweise

- Neuer Text kommt mit allen neun Übersetzungen in denselben Commit. Schicht 1 erzwingt das.
- Übersetzt wird mit dem Glossar. Ein Agent darf übersetzen (Modellwahl nach `AGENT_RULES.md`: Sonnet/Haiku für geänderte Schlüssel). Deutsch sieht der Owner bei Bedarf durch.
- Vor jedem Release:
  - `i18n_audit.py --strict` über den ganzen Baum;
  - der Laufzeit-Scan auf beiden Plattformen.

---

## 4. Testläufe: Ausgangslage

### 4.1 Was wo läuft

| Suite | Tests | bei Push/PR (CI) | `local-tests.sh` vor Push | vor Release | nie |
|---|---|---|---|---|---|
| Android JVM (`testFullDebugUnitTest`) | 6831 | ja (Pfade `android/**`, `Packages/**`, `Strand/**`, …) | ja, wenn `android/`, `Packages/` o. ä. geändert | nein (Release-Workflows bauen nur) | – |
| Android JVM Demo-Flavor (`testDemoDebugUnitTest`) | (Teilmenge) | nein | nein | nein | **ja** |
| Android Gerätetests (`androidTest`, Kern über JNI) | 2 | nur gebaut | nur gebaut | nein | **ja** (nur `Tools/android-core-replay.sh` von Hand) |
| Android Lint | – | nein | nein | nein | **ja** |
| StrandTests (macOS) | 4295 | nur PR (`app-build.yml`) | ja, bei App- oder Paketänderung | ja (`fork-release.yml` → `app-build`) | – |
| NOOPiOSTests (iOS, Deutsch) | 42 | nein (iOS nur gebaut) | nein (iOS nur gebaut) | nein | **ja** |
| Pakete (`swift test`, 14 im Matrix-Job) | ≈ 8100 | nein (`swift-packages.yml` nur auf Knopfdruck) | nur das geänderte Paket | nur `publish-ios-release.yml` | – |
| `NoopCoreJNI` (Android-Kern) | 554 (409 eigene, 145 aus 11 verlinkten StrandTests-Dateien) | **nein** (fehlt auch in der Matrix) | nur bei Änderung in `Packages/NoopCoreJNI/` | nein | fast immer |
| Tools-Swift-Pakete (SleepBench u. a.) | – | nur Knopfdruck | nein | `publish-ios-release` | – |
| Tools-Python | 775 | ja, jeder Push, Mindestzahl 200 | – | – | – |
| i18n-Audit, Source Hygiene | – | ja, jeder Push | – | – | – |

### 4.2 Befunde

| # | Befund | Beleg | Grund dokumentiert? | Risiko |
|---|---|---|---|---|
| T1 | **Der Android-Kern wird in keiner CI getestet.** Lokal läuft er nur, wenn eine Datei in `Packages/NoopCoreJNI/` geändert wurde. Er läuft nicht bei Änderungen an seinen sieben Abhängigkeiten (WhoopStore, StrandAnalytics, StrandCore, …) und nicht bei den **208 App-Dateien**, die per Symlink in ihn kompiliert werden (`Sources/NoopCore/Shared`, darunter der ganze Coach). | `swift-packages.yml` Matrix ohne NoopCoreJNI; `local-tests.sh` wählt Pakete nach geändertem Pfad | nein, die Matrix-Liste wurde nie ergänzt | **hoch**: Android rechnet alles im Kern |
| T2 | **Kern auf dem Gerät läuft nie.** `assembleFullDebugAndroidTest` wird gebaut, aber nicht ausgeführt. Einer der beiden Tests spielt Strap-Daten durch JNI in den Kern des installierten APK, der andere prüft die Datenbank-Brücke (`CoreDaoBridgeTest`). | `android.yml`, `Tools/android-core-replay.sh` | teilweise: Emulator ist teuer | hoch |
| T3 | **Android-JVM-Tests prüfen die Kotlin-Kopien, nicht den Kern.** `CoreParityTest` vergleicht Kotlin mit Swift-Orakeln. Der JVM-Test kann die Android-`.so` nicht laden. | `CoreParityTest.kt` | ja, Übergang laut CORE-ONLY-PLAN | mittel: sagt nichts über den Kern-Weg |
| T4 | **Die 42 iOS-Tests laufen nirgends.** Die iOS-Spur in `app-build.yml` und `local-tests.sh` baut nur. Darunter: `WeightWriteBackGuardTests`, `HealthKitOriginFilterTests`, `HealthLockedStoreTests`, `HealthLegacySweepTests`. | `project.yml` Schema `NOOPiOS` mit `NOOPiOSTests`, nie mit `test` aufgerufen | nein | **hoch**: Apple-Health-Schreibschutz ungeprüft |
| T5 | **Paket-Tests nur für das geänderte Paket.** Ändert man WhoopStore, laufen dessen 1023 Tests. Nicht laufen: StrandAnalytics (3715), StrandImport, StrandCore (807), StrandWatchLink und NoopCoreJNI (554), obwohl alle darauf aufbauen. | `local-tests.sh` Schleife über `PACKAGES` | nein | mittel (StrandTests decken einen Teil ab) |
| T6 | **`local-tests.sh` baut Android nicht bei Änderungen unter `Strand/`.** `android.yml` nennt `Strand/**` ausdrücklich als Eingabe des Kerns. Der Kopf von `local-tests.sh` behauptet, dieselbe Liste zu nutzen, aber `Strand/*` fehlt im Android-Fall. | `local-tests.sh` Zeile 44 gegen `android.yml` | nein, Liste auseinandergelaufen | mittel: CI fängt es erst nach dem Push |
| T7 | **14 ausgeschlossene Android-Tests, davon 7 Einträge ins Leere.** 4 der 10 Klassen gibt es nicht mehr (`SchemaOracleTest`, `TodayWorkoutTapTest`, `SleepStageRowOrderTest`, `HrEmptyMessageTest`). Ein künftiger Test mit diesem Namen wäre still ausgeschlossen. `OuraInterruptedDrainCursorTest` ist als ganze Klasse ausgeschlossen, damit auch seine **Kotlin-Hälften**, die einen Doppel-Speicher-Fehler bewachen. Der Kommentar „its Kotlin-only neighbours still run“ stimmt hier nicht. | `forkRetiredParityTests` in `build.gradle.kts` | teils (Parität aufgegeben), teils veraltet | mittel |
| T8 | **Keine Testzählung in CI.** Gradle und `swift test` geben keine Zahl aus und laden keinen Bericht hoch. Nur Python prüft eine Mindestzahl. Wird eine Suite durch einen Ausschluss oder einen kaputten Filter kleiner, merkt es niemand. | Log `android.yml` Lauf 47892291298: nur „BUILD SUCCESSFUL“ | nein | mittel |
| T9 | **`pre-push` prüft nur auf rote Läufe.** Gibt es zum Ziel-Commit keine fertigen Läufe (deaktiviert, wartend, nicht registriert), lässt er den Push durch. Das widerspricht der eigenen Regel in `AGENTS.md`: „Never gate a CI poll on failures == 0“. Die Notausgänge `NOOP_SKIP_LOCAL_TESTS` und `NOOP_ALLOW_RED_MAIN` hinterlassen keine Spur im Commit. | `.githooks/pre-push` | nein | mittel |
| T10 | **Release-Gates unvollständig.** | `fork-release.yml`, `publish-ios-release.yml`, `fork-testing-build.yml` | teils (Kosten) | mittel |
| | • `fork-release` verlangt nur `app-build`: StrandTests und den iOS-Build. Keine Paket-Tests, kein Android, kein Kern, kein vollständiges i18n-Audit. | | | |
| | • `publish-ios-release` verlangt die Paket-Tests, aber ohne NoopCoreJNI. | | | |
| | • Der Testing-Build verlangt nichts. | | | |
| T11 | **Alle Tests laufen auf Englisch** (Android fest `en-US`, StrandTests `en/US`). | `build.gradle.kts`, `project.yml` | ja, für stabile Zahlenformate | gehört zu Ü8 |
| T12 | **Übersprungene Tests:** 30 `XCTSkip`, 26 `assume` in Kotlin, 7 in Python. | Liste in §7 | ja, außer bei den zwei Dauer-Skips | niedrig |
| | • Fast alle sind begründet: echte Daten per Umgebungsvariable, nur auf iOS, Datei fehlt im Checkout. | | | |
| | • Zwei überspringen **immer** („parity retired“: `SchemaOracleTests`, `RawDataCollectorParityTests`) und sind toter Code. | | | |
| | • Einer hängt von der Uhrzeit ab (`CoreLiveEffortTests`, vor 01:00 übersprungen). | | | |
| | • Die Kotlin-`assume`, die Quellpfade suchen, würden bei einem verschobenen Pfad still überspringen. `SystemInitiatedConnectTest` warnt selbst davor. | | | |
| T13 | **Tools-Swift-Pakete teils ohne Lauf.** `ChartStyleOracle` und `EnergyBench` stehen in keiner Matrix; `ActivityBench`, `SleepBench`, `SleepPSG` und `MemoryBench` nur auf Knopfdruck. | `swift-packages.yml` | teils | niedrig |

### 4.3 Bewertung: begründet, unbegründet, fahrlässig?

- **Begründet** (dokumentierte Entscheidung, Kosten gegen Nutzen):
  - macOS-Jobs nicht bei jedem Push (Runner teuer und knapp, Actions waren 2026-10-08 pausiert);
  - Tests auf Englisch;
  - echte Daten nur lokal;
  - aufgegebene Paritätstests.
- **Unbegründet** (kein Grund im Code oder in `decisions.md`; die Suites wurden schlicht nie eingetragen):
  - T1 (NoopCoreJNI fehlt in Matrix und lokaler Auswahl);
  - T4 (iOS-Tests);
  - T5 (abhängige Pakete);
  - T6 (Liste auseinandergelaufen);
  - T7 (tote Ausschlüsse, Kotlin-Hälften);
  - T8 (keine Zählung).
- **Fahrlässig** im Sinne von „wissentlich ein Risiko liegen lassen“: dafür gibt es keinen Hinweis. Die Lücken entstanden
  durch Wachstum, nicht durch Wegsehen.
- **Aber:** T1 und T4 lassen genau die Stellen ungeprüft, an denen ein Fehler Daten kostet:
  - Android rechnet und speichert alles im Kern.
  - Der iOS-Schutz verhindert falsches Zurückschreiben nach Apple Health.
- Diese beiden haben Vorrang.

**Grundursache:** Keine Stelle sagt, welche Suite wo laufen muss. Eine neue Suite oder ein neues Paket entsteht, ohne dass
etwas verlangt, sie in einen Lauf einzutragen. Die eigene Regel „A gate must be able to fail on the change that caused it“
greift hier nicht, weil es für „Suite läuft nirgends“ kein Gate gibt.

### 4.4 Ergebnis eines Probelaufs

Am 2026-12-08 wurde `swift test` in `Packages/NoopCoreJNI` auf Linux ausprobiert (x86-64, Swift 6.4.1,
Snapshot-SQLite nach `docs/BUILD.md`). Jede Änderung unten galt nur für den Probelauf und ist nicht eingecheckt.

1. **Ohne Änderung baut es nicht.** `String(localized:)` ist für den Kern nur unter `#if os(Android)` nachgebildet
   (`AndroidLocalizationShim.swift`). Unter Linux fehlt die Nachbildung: 134 Fehler „extraneous argument label
   'localized:'“, 46 „no exact matches“ und zwei Folgefehler.
2. **Mit `#if os(Android) || os(Linux)` bleibt ein Fehler.** `getrusage(RUSAGE_SELF, …)` in `CoreAnalysis.swift`: unter
   glibc ist `RUSAGE_SELF` ein Enum, unter Bionic eine Zahl.
3. **Mit beiden Änderungen baut der Kern; zwei Testdateien bauen nicht.** `CoreGoalEditorTests` und das verlinkte
   `StrandTests/GoalCatalogModelTests` sind `@MainActor`-Klassen mit synchronem `setUp`/`tearDown`. Apples XCTest erlaubt
   das, das Linux-XCTest nicht. Die `async throws`-Form, die `CoachPlanTableTests` schon nutzt, baut auf beiden.
4. **Mit allen vier Änderungen laufen alle 554 Tests:** 539 bestehen, einer ist übersprungen, 14 Prüfungen scheitern.
   Die Testausführung dauert knapp drei Minuten, ohne den Bau.
   - Alle 14 Fehlschläge stehen in einem Test: `GoalPreferenceImageTests.testTypedReadsMatchFoundationDefaults`.
   - Der Test vergleicht `GoalPreferenceImage` mit dem `UserDefaults` der laufenden Plattform. Unter Linux liest
     Foundation Texte wie `"42"`, `"y"`, `"1.0"`, `" 1 "` oder `"1e2"` als `true` bzw. als Zahl. Das Abbild liest sie als
     `false` bzw. `0`.
   - Ob das Abbild Apples Verhalten trifft, zeigt erst ein Lauf auf macOS. Die Suite läuft in keiner CI, also hat das
     bisher nichts geprüft.
   - **Offene Frage für Android:** Android benutzt dieselbe Foundation wie Linux. Wo der Kern dort Werte über
     Foundation-`UserDefaults` liest statt über das Abbild, könnten Texte anders gelesen werden als auf iOS. Das ist zu
     prüfen, bevor man es einen Fehler nennt.

**Folgerung:** Der Android-Kern ist auf Linux testbar. Vier kleine Änderungen machen ihn baubar:
- die Nachbildung von `String(localized:)` auch unter Linux;
- `getrusage` für glibc;
- zweimal `setUp`/`tearDown` in der `async`-Form.

Danach bleibt ein Test, dessen Vergleich die Plattform-Foundation als Maßstab nimmt. Der Vorschlag: einmal auf macOS
die erwarteten Werte ausgeben und als feste Tabelle in den Test schreiben. So prüft der Test auf jeder Plattform
dasselbe, nach dem Orakel-Muster aus `AGENTS.md`. Der Rest ist grün. Das macht Maßnahme 2 realistisch.

---

## 5. Testläufe: Maßnahmen

1. **Test-Inventar mit Gate (die Grundursache).**
   - `Tools/test_inventory.py` listet jede Test-Suite: Pakete mit `testTarget`, Xcode-Test-Targets aus `project.yml`,
     Android `test`/`androidTest`, Tools-Pakete, Python.
   - Es nennt für jede, in welchem Lauf sie läuft: Workflow und Job, `local-tests.sh`, Release.
   - Ein Python-Test schlägt fehl, wenn eine Suite in keinem Lauf steht oder ein Eintrag auf nichts zeigt.
   - Er schlägt auch fehl, wenn ein Ausschluss in `build.gradle.kts` keinen existierenden Test trifft.
   - Ergebnis als `docs/fork/TEST_MATRIX.md`, erzeugt, nicht von Hand.
2. **Kern auf Linux bei jedem Push (billig).**
   - Neuer Job `core-linux.yml` auf `ubuntu`, mit der Snapshot-SQLite aus `docs/BUILD.md`.
   - Er führt `swift test` aus für WhoopProtocol, OuraProtocol, PolarProtocol, WhoopStore, StrandAnalytics, StrandImport,
     StrandCore, StrandTraining, MuscleMap, StrandUtterance, StrandWatchLink, SemanticMemory, NoopLocalAccess und
     **NoopCoreJNI**.
   - Pfade: `Packages/**`, `Strand/**` (wegen der Symlinks), `Tools/parity_cases/**`.
   - Die Darwin-only-Teile bleiben dem macOS-Lauf.
   - Damit laufen rund 8200 Tests bei jedem Push, ohne macOS-Kosten.
   - Voraussetzung (§4.4):
     - die vier kleinen Änderungen, damit NoopCoreJNI unter Linux baut;
     - `GoalPreferenceImageTests` mit fester Erwartungstabelle statt Plattform-Foundation.
   - Die übrigen Pakete außer NoopCoreJNI sind in diesem Probelauf nicht einzeln getestet worden. Gebaut wurden ihre
     Bibliotheken als Abhängigkeiten des Kerns, ihre Testziele nicht. Laut `docs/BUILD.md` laufen StrandAnalytics,
     WhoopStore, StrandImport und NoopLocalAccess auf Linux. Für die anderen ist der erste Lauf des Jobs der Nachweis.
3. **`swift-packages.yml`:** NoopCoreJNI in die Matrix.
4. **`local-tests.sh`:**
   - Pakete samt **allen abhängigen Paketen** testen; der Abhängigkeitsgraph wird aus den `Package.swift` gelesen.
   - NoopCoreJNI immer, wenn eine seiner Abhängigkeiten oder eine verlinkte `Strand/`-Datei geändert wurde.
   - Den Android-Fall um `Strand/*` ergänzen. Die Pfadliste wird aus `android.yml` gelesen, nicht doppelt gepflegt.
   - iOS: `xcodebuild test -scheme NOOPiOS` auf einem benannten Simulator, damit die 42 iOS-Tests laufen.
5. **Android-Emulator-Job** (§3.3):
   - führt `connectedFullDebugAndroidTest` aus, also die zwei Kern-Tests;
   - führt `Tools/android_smoke_flow.py` aus;
   - macht den Bildschirm-Scan in allen Sprachen.
   - Zeitpunkt: bei Push auf `main` mit Pfadfilter oder nächtlich (E3).
6. **Gradle:**
   - `testDemoDebugUnitTest` dazu;
   - `lintFullDebug` mit den Übersetzungsprüfungen (§3.1, Punkt 7);
   - Testberichte als Artefakt hochladen;
   - eine Mindestzahl je Suite prüfen, wie bei Python.
7. **Ausschlüsse aufräumen:**
   - die 7 toten Einträge entfernen;
   - `OuraInterruptedDrainCursorTest` so teilen, dass die Kotlin-Hälften wieder laufen;
   - die zwei Dauer-Skips löschen oder in eine Doku-Notiz verwandeln.
8. **`pre-push`:**
   - Verlangt für den Ziel-Commit die erwarteten Läufe: Liste aus dem Inventar, Mindestanzahl, keiner offen oder wartend.
     „Keine Läufe“ ist ein eigener Befund, nicht grün. Das ist die Regel aus `AGENTS.md`.
   - Ein benutzter Notausgang schreibt eine Zeile `Local-tests: skipped (<Grund>)` in die Commit-Nachricht oder in eine
     Datei, die `STATE.md` aufführt.
9. **Release-Gate:**
   - `fork-release.yml` verlangt zusätzlich:
     - `core-linux` (inklusive NoopCoreJNI) grün auf dem Release-Commit;
     - Android CI grün;
     - `i18n_audit.py --strict`.
   - Den iOS-Bildschirm-Scan und die iOS-Tests bestätigt der lokale Lauf per Stempel, wie heute `local-tests.sh`.

---

## 6. Pakete und Entscheidungen

### Pakete

| Paket | Inhalt | Aufwand | Wirkung |
|---|---|---|---|
| **Q0 – sofort** | T6, T7, NoopCoreJNI in die Matrix (Maßnahme 3), `local-tests.sh` mit Abhängigen und iOS-Tests (4), stale-Schlüssel raus (Ü9), russische Android-Lücken, Plurale in der Android-Kern-Tabelle (Ü5) | klein | schließt die unbegründeten Lücken |
| **Q1 – Übersetzungs-Gate** | Alle Sprachen aus dem Katalog (Ü2), Echo pro Schlüssel mit Allowlist und Glossar (Ü1, Ü3, Ü10), Android Lint (Ü6) | mittel | keine neuen englischen Texte mehr |
| **Q2 – Rückstand übersetzen** | 476 aktive Echos × Sprache plus Android-Echos, mit Glossar; Deutsch vom Owner durchgesehen | mittel (Agent) | sichtbar weniger Englisch |
| **Q3 – Kern-Linux-CI** | Linux-Bau des Kerns und feste Tabelle in `GoalPreferenceImageTests` (§4.4), `core-linux.yml` (Maßnahme 2), Test-Inventar mit Gate (1), Zählung (6) | mittel | Kern bei jedem Push geprüft |
| **Q4 – Laufzeit-Scan** | Gemeinsames Scan-Werkzeug, Android-Emulator-Job mit Gerätetests, iOS-UI-Test-Target, Pseudo-Sprache (§3.2, §3.3, Maßnahme 5) | groß | findet jeden Weg zu englischem Text |
| **Q5 – Kern-Texte** | Audit über die Kernpakete mit Liste pro Fundstelle; Text aus dem Kern schrittweise auf `String(localized:)` oder übersetzte Zustände (§3.1, Punkt 5) | mittel, laufend | Englisch aus dem Kern verschwindet |
| **Q6 – Gates** | `pre-push` (8), Release-Gate (9) | klein | nichts geht ungeprüft raus |

Reihenfolge: Q0 → Q1 → Q3 → Q2 → Q4 → Q5/Q6. Q1 zuerst, damit der Rückstand aus Q2 nicht wieder wächst, während er
abgebaut wird.

### Entscheidungen für den Owner

| # | Frage | Empfehlung |
|---|---|---|
| E1 | Echos pro Schlüssel mit Begründung statt Obergrenze je Katalog? | Ja. Nur so fällt ein Tausch auf, und der Rückstand ist eine Liste, keine Zahl. |
| E2 | Score-Namen: Sollen Recovery, Strain und Sleep in allen Sprachen standardmäßig englisch bleiben (heute so)? Soll der Schalter „in App-Sprache“ für alle neun Sprachen kommen (heute nur Deutsch)? | Schalter für alle Sprachen übersetzen. Der Standard bleibt deine Entscheidung. Heute wirkt der Schalter in acht Sprachen nicht. |
| E3 | Android-Emulator-Job bei jedem Push auf `main` (rund 20–30 min Ubuntu) oder nächtlich? | Bei Push, mit Pfadfilter; Ubuntu-Minuten sind billig. |
| E4 | iOS-Bildschirm-Scan und iOS-Tests als Pflicht vor jedem Release (lokal)? | Ja. |
| E5 | Wer übersetzt den Rückstand? | Agent mit Glossar (Sonnet), Deutsch durch dich, die anderen Sprachen per Stichprobe. |
| E6 | Traditionelles Chinesisch auf Android anbieten? | Erst nach Q2; dann über dieselbe Tabelle. |
| E7 | Kotlin-Kopien, die nur noch `CoreParityTest` prüft (T3): behalten oder mit dem Kern-Umzug löschen? | Mit dem Umzug löschen; bis dahin bleibt der Test. |

---

## 7. Messung nachvollziehen

Die Skripte liegen in `Tools/i18n/measure/` (lesend, ändern nichts):

| Skript | Was es zählt |
|---|---|
| `catalog_stats.py` | fehlende Einträge, Status und Echos je Katalog und Sprache |
| `android_stats.py` | fehlende Android-Strings und Echos je `values-*`-Ordner |
| `core_keys.py` | `String(localized:)` im Kern gegen den Katalog, Pluralformen |
| `echo_breakdown.py` | Echos nach Regel des Audits, aktiv gegen `stale`, Beispiele |

Übersprungene Tests:
- `grep -rn "XCTSkip" Packages StrandTests StrandiOSTests`
- `grep -rnE "@Ignore|assumeTrue" android/app/src/test android/app/src/androidTest`
- `grep -rnE "skipTest|skipUnless" Tools`

Testzahlen: `grep -rhE 'func test|@Test'` je Ordner (Näherung, zählt auch `@Test` in Swift Testing).

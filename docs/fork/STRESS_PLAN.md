# Stress – Untersuchung und Umbauplan

Stand: 2026-12-08 · Branch: `claude/practical-allen-32lq19` · Status: **Vorschlag, nichts davon ist umgesetzt.**
Offene Entscheidungen des Owners stehen in §8.

Der Plan fasst drei Untersuchungen zusammen:
- eine Bestandsaufnahme aller Stress-Oberflächen auf iOS, macOS, Android, Widget und Uhr;
- eine Literaturrecherche zu Messung, Herstellerverfahren und Darstellung (§2);
- eine Messung des heutigen Algorithmus und eines Kandidaten auf zwei öffentlichen PhysioNet-Datensätzen
  ([`Tools/StressBench`](../../Tools/StressBench/README.md)).

Optik: [`design/mockup-stress.html`](design/mockup-stress.html), gerechnet aus einem echten Datensatz-Tag.

---

## 1. Ausgangslage – was gemessen und gefunden wurde

### 1.1 Was es heute gibt

Vier Teile auf einer gemeinsamen 0–3-Skala (Details in `docs/ANALYTICS.md`, Abschnitt Stress):

| Teil | Quelle | Was es misst |
|---|---|---|
| Tageswert „Stress“ | `StressMath` (StrandCore), gespeichert unter `stress` | Ruhepuls der letzten Nacht hoch + HRV der letzten Nacht tief gegen Mittelwert/SD der 30 Tage davor, logistisch auf 0–3 |
| Tagesverlauf | `DaytimeStress` (StrandAnalytics) | Stundenmittel des Pulses (06–22 Uhr). Standard: der Tag ist seine eigene Basis (unteres Quartil der Stunden). Labs-Schalter: persönliche Basis (P10 + 15 bpm). Stunden mit ≥ 30 % Bewegung entfallen. |
| Baevsky-Index, LF/HF | `StressIndex`, `HRVFreqDomain` | beschreibend, ohne Basis |
| Check-in-Hinweis | `StressOnsetDetector` | RMSSD über 60 Schläge fällt unter 0,6 × langsames Mittel, still, 60 s gehalten |

### 1.2 Befunde

| # | Befund | Beleg | Schwere |
|---|---|---|---|
| B1 | **Der Standard-Tagesverlauf ist selbstbezüglich.** Jeder Tag wird gegen sein eigenes unteres Quartil und die Streuung seiner eigenen Stunden gemessen. Ein ruhiger Tag zeigt deshalb immer „hohe“ Stunden, ein durchgehend angespannter Tag wirkt normal. | MMASH: **144 von 253 bewerteten Wachstunden (57 %) stehen auf „hoch“** an einem gewöhnlichen Tag von 22 gesunden Männern; beim Sitzen 73 %, Essen 52 %, Bildschirm 50 % (StressBench §3) | hoch |
| B2 | **Die Stunde ist zu grob.** Eine Belastung von wenigen Minuten verschwindet im Stundenmittel; eine Stunde mit kurzem Gang fällt ganz weg. | Labor: Kopfrechnen gegen Ruhe AUC 0,93–0,94 in 1-Minuten-Fenstern, in Stunden nicht trennbar (StressBench §1) | hoch |
| B3 | **Die Bewegungserkennung übersieht langsames Gehen.** \|Δg\| > 0,2 g auf dem 1-Hz-Schwerkraftvektor war für zügiges Gehen kalibriert. | Laufband: 2 % der Gehminuten erkannt; Median-Regel pro Minute 85 %, `dynAccel`-ähnlich 70 % (StressBench §2) | hoch |
| B4 | **Vorhandene Bewegungsdaten bleiben ungenutzt.** WHOOP 5.0 bankt Schrittzähler, Aktivitätsklasse still/gehen/laufen (`StepSample.activityClass`) und `dynAccel`. Stress liest nichts davon, auch erkannte oder eingetragene Workouts nicht. | `Streams.swift:310–360` | mittel |
| B5 | **Nachwirkung von Bewegung ist eine starre Stunde.** Nach einer bewegten Stunde entfällt die nächste ganz, solange der Puls 8 bpm über der Basis liegt. Ein Erholungsmodell (Abklingen über Minuten) fehlt. | `DaytimeStress.postActivityShadowBPM` | mittel |
| B6 | **HRV ist tagsüber ganz abgeschaltet** statt nur in schlechten Fenstern. RMSSD wird nicht logarithmiert; die Streuung ist SD statt robust. | `daytimeRMSSDScoringEnabled = false` | mittel |
| B7 | **Der Tageswert „Stress“ ist ein Nachtwert.** Er misst Ruhepuls und HRV der vergangenen Nacht, also Erholung (das Spiegelbild von Charge), und zeigt ihn als Stress des laufenden Tages. Basis ist Mittelwert/SD (nicht robust), HRV nicht logarithmiert. | `StressMath.proxyRows` | hoch (Bedeutung) |
| B8 | **Erholung fehlt als Begriff.** Es gibt nur „mehr oder weniger Stress“, keine Erholungsphasen am Tag, keine Bilanz. Schlaf ist fest 22–06 Uhr ausgeschlossen statt über die erkannten Schlafphasen. | `wakingStartHour/EndHour` | mittel |
| B9 | **Kein Tagesgang.** Der Puls ist abends und nach dem Essen anders als vormittags; eine Basis für alle Tageszeiten liest das als Anspannung. | – | niedrig |
| B10 | **Elf widersprüchliche Doppelanzeigen.** Unter anderem: | Bestandsaufnahme, Einzelheiten in §1.3 | hoch (Regel „Two readouts“) |
| | • zwei Zählungen „Minuten hoch“: Stunden × 60 gegen überlappende Halbstunden × 30 | | |
| | • „X von 3“ heißt auf der Seite Nachtwert, im Widget und auf der Uhr letzter Stundenpunkt | | |
| | • vier Wortsätze (LOW/MEDIUM/HIGH, calm/some/high, Calm/Moderate/High, Low/Medium/High) | | |
| | • „Calm time“ als Anteil von 30 Tagen gegen „% of today calm“ als Anteil von Stunden | | |
| | • Widget, Uhr und Coach immer tagesbezogen, Seite und Today je nach Schalter | | |
| B11 | **Android-Fehler:** Die Forge-Dashboards zeigen unter dem Label „Stress“ den Effort-Wert. | `ForgeDashboards.kt:491` `DashboardCard.STRESS -> day?.effort` | hoch (falscher Wert) |
| B12 | **Gespeicherte Reihe mischt Formeln.** WHOOP-Import und Demo schreiben `clamp(1,5 + 0,6·zRHR − 0,6·zHRV)` gegen die ganze Import-Historie; NOOP-Tage die Logistik gegen 30 Tage. Beides steht in einer Trendlinie. | `WhoopImporter.swift:147–161` | mittel |
| B13 | **Handeln ist versteckt.** Die Check-in-Karte und „Calm me · 3 min“ gibt es nur im Atem-Screen; die Spezifikation sah beides auf der Stress-Seite vor. Der Journal-Eintrag „Stress“ ist nicht mit dem gemessenen Stress verknüpft. | `BreathingView.swift:194`, Spec v5-haptic §L3 | mittel |
| B14 | **Farbe verletzt die Designregel 4.** Die Forge-Stressrampe beginnt mit Charge-Grün; Kartenfarben wechseln je Oberfläche (effortColor, accent, stressColor, metricRose, metricCyan). | `StressView.swift:1051–1075` | niedrig |
| B15 | **Kein Score folgt der berichteten Stimmung**, weder der heutige noch der Kandidat. Das deckt sich mit der Literatur (§2.3) und betrifft vor allem Wortwahl und Erwartung, nicht einen bestimmten Algorithmus. | MMASH, PANAS innerhalb der Person: r zwischen −0,16 und +0,04 | Rahmen |

Das funktioniert bereits gut und bleibt:
- Stress gilt als Proxy, nie als Diagnose.
- Fehlende Daten werden nicht erfunden.
- Der Check-in-Hinweis ist standardmäßig aus, mit Sperrzeit, Ruhezeiten und Haltebedingung.
- Die persönliche Basis läuft über `Baselines.foldHistory`.
- Teure Berechnungen sind per Fingerprint gegated.
- Seit Parity-Plan 1.3 rechnet Android über den Kern.

### 1.3 Doppelanzeigen im Einzelnen

1. **„Minuten hoch“ zweimal gezählt.** `DaytimeStress.highStressMinutes` zählt Stunden × 60. `DayHeartSummary` zählt Halbstundenpunkte × 30, und die überlappen.
2. **Hero, Widget und Uhr meinen Verschiedenes.** Der Hero zeigt den Nachtwert, Widget und Uhr den letzten Tagespunkt. Die Uhr prüft nicht, wie alt der Punkt ist.
3. **„avg“ zweimal berechnet.** Die Seite nimmt den Stundenmittelwert, das Widget den Mittelwert der Gleitpunkte.
4. **Vier Wortsätze für die Bänder.**
5. **„Calm“ zweimal definiert.** Einmal als Anteil von 30 Tagen, einmal als Anteil der heutigen Stunden.
6. **Bewertungsbasis je Oberfläche.** Widget und Uhr bewerten immer gegen den Tag selbst, ebenso der Coach, dieser zusätzlich ohne Bewegungsfilter. Seite und Today folgen dem Schalter.
7. **Gemischte Formeln** in der gespeicherten Reihe (B12).
8. **Zahlenformate.**
   - Android klassisch zeigt eine ganze Zahl, iOS „X.X / 3“.
   - Focus zeigt „/3“, die Kacheln ein Wort.
9. **Android-Dashboards zeigen Effort** (B11).
10. **Kartenfarben je Oberfläche** (B14).
11. **Kachel-Ziel unterschiedlich.** Die iOS-Kachel öffnet den Metrik-Explorer, Android die Stress-Seite.

---

## 2. Evidenz

Der Abschnitt trennt drei Arten von Belegen:
- **Studien**, möglichst Metaanalysen;
- **Herstellerangaben**: Sie zeigen, wie andere es bauen, belegen aber nicht, dass es stimmt;
- **eigene Messungen** aus `Tools/StressBench`: auf zwei kleinen Datensätzen, die Schwellen in-sample gewählt.

Die Tabelle in §2.6 fasst zusammen, wie stark jede Aussage trägt und was der Plan daraus macht. Quellen in §2.7.

### 2.1 Was Puls und HRV über akute Belastung sagen

**Akute geistige Belastung senkt die HRV und hebt den Puls; das ist gut belegt.**
- Castaldo et al. 2015 (Metaanalyse, 12 Studien, 758 gesunde Erwachsene): Unter akuter geistiger Belastung sinken mittleres RR, SDNN (dort SDRR), RMSSD, pNN50 und HF-Leistung.
- Kim et al. 2018 (Übersicht, 37 Arbeiten): Der häufigste Befund ist eine niedrige parasympathische Aktivität. Die Autoren halten zugleich fest, dass es **keinen anerkannten Standard für die Stressbewertung** gibt.
- Eigene Messung (Non-EEG, 20 Personen): Kopfrechnen gegen Ruhe trennt der Zusatzpuls in 1-Minuten-Fenstern mit AUC 0,93–0,94. Einen Horrorfilm trennt er nicht (0,47–0,54); der Puls sinkt beim passiven Zuschauen eher.
- **Folge:** Puls und HRV sehen aktive Belastung (Denken, Reden, Zeitdruck). Sie sehen nicht jedes Gefühl, und das muss die Seite sagen.

**LF/HF und Baevsky taugen nicht als Wertungsgrundlage.**
- In Castaldo steigt LF/HF nur in der gepoolten Analyse signifikant. In 6 von 7 Einzelstudien, die es berichten, war der Anstieg nicht signifikant.
- Billman 2013 begründet, warum LF/HF das sympathovagale Gleichgewicht nicht abbildet: Die LF-Leistung spiegelt beide Äste des Nervensystems und den Baroreflex, nicht den Sympathikus allein, und beide Bänder hängen von der Atmung ab.
- Für den Baevsky-Index enthielten die gefundenen Übersichten keine Validierung an Handgelenks-PPG im Alltag.
- **Folge:** Beide bleiben als beschreibende Werte unter „Fortgeschritten“ und fließen nicht in die Wertung ein (§5.2, §11).

**Bewegung ist der größte Störfaktor, und sie lässt sich nur teilweise herausrechnen.**
- Brouwer et al. 2018: Dass ein „nicht-metabolischer Puls“ nach bisherigen Verfahren Emotion abbildet, ist nur schwach belegt. Am aussichtsreichsten sei, Art und Stärke der Aktivität aus dem Beschleunigungssensor zu schätzen und den erwarteten Puls daraus abzuleiten.
- Verkuil et al. 2016 (32 Personen, 24 h, stündliche Smartphone-Abfrage):
  - Eine kurze Kalibrierung bestimmt je Person, wie Bewegung die RMSSD senkt.
  - Abschnitte von mindestens 7,5 Minuten mit zusätzlicher, nicht durch Bewegung erklärter HRV-Senkung hingen mit Grübeln, Anspannung und weniger positiver Stimmung zusammen.
  - Mit der Zahl belastender Ereignisse hingen sie nicht zusammen.
- **Folge:**
  - Der Kandidat rechnet gegen einen *erwarteten* Puls mit persönlicher Bewegungssteigung (§4.2, Schritt 4).
  - Er wertet erst Läufe ab 15 Minuten als Spitze.
  - Die Bewegungsschwellen stammen aus StressBench und gelten bis zum Strap-Replay als unbestätigt.

**Haltung und Essen heben den Puls ohne Belastung.**
- Hnatkova et al. 2019 (351 gesunde Erwachsene, Holter): Liegen → Sitzen hebt den Puls um etwa 10 bpm, Liegen → Stehen um etwa 30 bpm.
- Nach dem Essen steigt das Herzzeitvolumen über Puls und Schlagvolumen. Die Spitze liegt 30–60 Minuten nach der Mahlzeit, nach großen Mahlzeiten hält der Anstieg länger an (Waaler et al. 1991, sehr kleine Studie).
- **Folge:**
  - Die Basis ist der Ruhepuls *im Wachsein* (überwiegend Sitzen), nicht der Schlafpuls und kein P10 über den ganzen Tag.
  - Eine Basis aus den niedrigsten Stunden liegt nahe am Liegen; Sitzen steht dann schon dicht an der Schwelle. Das passt dazu, dass die persönliche Linse heute Sitzen zu 31 % „hoch“ liest.
  - Der Boden von 5 bpm in der Streuung und die Basis nach Tageszeit (§4.2) fangen Haltung und Essen auf.
  - Eigene Messung: Essen liest der Kandidat zu 5 % hoch, das heutige Standardverfahren zu 52 %.

**HRV vom Handgelenk ist in Ruhe brauchbar, in Bewegung nicht.**
- Rehman et al. 2024 (25 Personen, 10 Tage Alltag, PPG gegen EKG):
  - Im Schlaf ist der Puls auf < 1 Schlag genau, die HRV auf 6–15 ms.
  - Bei Aktivität ist der relative HRV-Fehler 14–51 % größer als in Ruhe.
  - Haltung, Fensterlänge und der Anteil brauchbarer Daten bestimmen die Genauigkeit.
- **Folge:** Der Vagalanteil zählt nur in stillen Fenstern mit ≥ 80 % sauberen Schlägen und wird zuerst nur protokolliert (§4.2, Schritt 6). Der Rest beruht auf dem Puls, der robuster ist.

**Ein Tag als eigene Basis hat keine Grundlage.**
- Keine gefundene Studie und kein Hersteller misst Tagesstress gegen den Tag selbst. Alle messen gegen einen persönlichen Bezug von außerhalb des Tages:
  - Firstbeat: persönliche Ruhe- und Maximalwerte (Ruhepuls, Maximalpuls, Atemfrequenz);
  - Polar: 28 Tage;
  - WHOOP: 14 Tage;
  - Oura: erst nach mehreren Tagen Tragen.
- Eigene Messung: Die Tagesbasis liest 57 % der Wachstunden eines gewöhnlichen Tags als „hoch“ (B1).
- **Folge:** Die persönliche Basis wird Standard (D3). Im Kaltstart zählt der stille P20 des Tages mit Boden, nie das Quartil.

### 2.2 Erholung und Bilanz

**Hersteller trennen Aktivierung, Erholung und Bewegung; unabhängig belegt ist das nur schwach.**
- **Firstbeat** (Whitepaper 2014):
  - Zustände: Stress, Erholung, körperliche Aktivität und Nachwirkung von Aktivität.
  - Abschnitte mit mehr als 75 % Artefakten gelten als „nicht erkannt“.
  - Stress heißt: Puls über und HRV unter dem individuellen Ruhezustand.
  - Berichtete Zusammenhänge:
    - Cortisol nach dem Aufwachen mit Stress und Entspannung im Schlaf r = 0,40–0,50 (Klinikpersonal);
    - Arbeitsaufwand mit Tages-HRV und Entspannungszeit r = −0,66 / −0,54.
  - Das sind vom Hersteller zusammengestellte, kleine Studien.
- **Polar Nightly Recharge** (Whitepaper 2019):
  - Wertet die ersten Stunden des Schlafs aus, mit Puls, RMSSD und Atemfrequenz gegen 28 Tage.
  - Skala −10 bis +10, üblich −2 bis +2.
  - Polar trennt also die **nächtliche Erholung** klar von der Tagesbelastung.
- **Oura Daytime Stress:**
  - Rechnet aus Puls, HRV, Temperatur und Bewegung, nur bei wenig Bewegung.
  - Vier Zonen: Stressed, Engaged, Relaxed, Restored.
  - Eine Validierung hat nur Oura selbst veröffentlicht.
- **WHOOP Stress Monitor:** Puls und HRV gegen 14 Tage, Bewegung berücksichtigt; 0–1 niedrig, 1–2 „aufmerksam“, 2–3 „stark aktiviert“.
- **Folge:**
  - Stress und Erholung gehören in ein Band (§3, Regel 2).
  - Der Nachtwert wird als „Letzte Nacht“ geführt, nicht als Tagesstress (B7, §4.3).
  - Fenster mit Bewegung, Schlaf oder ohne Signal haben eigene Zustände, wie bei Firstbeat.
  - Eine Wochenzahl („Resilienz“) baut der Plan nicht, solange nur Herstellerbelege vorliegen (D7).

### 2.3 Wie gut Messung und Erleben übereinstimmen

**Im Alltag stimmen getragener Stress und berichteter Stress kaum überein.**
- Siepe et al. 2025 (781 Studierende, Garmin Vivosmart 4, 3 Monate, bis zu 352 Abfragen je Person):
  - Schlaf stimmt robust überein, Müdigkeit schwächer.
  - **Stress überlappt bei den meisten Personen nicht.**
- Rosenbach et al. 2025 (Labor, Garmin und Polar):
  - Der Garmin-Stresswert trennte Belastung von Ruhe.
  - Der Puls war aber das stärkste Korrelat des berichteten Stresses, und der Garmin-Wert fügte kaum Vorhersagekraft hinzu.
- Smets et al. 2018 (1002 Büroangestellte, 5 Tage):
  - Gruppen mit schlechter selbst berichteter Gesundheit und hohen Depressions-, Angst- und Stresswerten zeigten **abgeschwächte** physiologische Reaktionen.
  - Ein niedriger Messwert heißt also nicht „nicht gestresst“.
- Eigene Messung (MMASH): Innerhalb der Person liegt die Korrelation zwischen Score und negativer Stimmung (PANAS) für jedes Verfahren zwischen −0,16 und +0,04 (B15).

**Rückmeldung verändert die Wahrnehmung, und Hinweise können ängstigen.**
- Eine Laborstudie ([In Sync](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC4471249/)): Wer seinen Puls angezeigt bekam, schätzte seinen Stress näher am Puls ein. Rückmeldung richtet die Wahrnehmung also aus. Das kann helfen (Markieren) oder eine Erwartung erzeugen.
- Rosman et al. 2024 (172 Personen mit Vorhofflimmern, 83 mit Wearable, gematcht, beobachtend):
  - Nutzer beobachteten ihre Symptome mehr und machten sich mehr Sorgen um die Behandlung.
  - 20 % reagierten auf Rhythmus-Hinweise mit Angst und meldeten sich jedes Mal bei der Ärztin oder dem Arzt.
  - Ob das Gerät die Sorge auslöst oder Besorgte eher Geräte kaufen, bleibt offen.
- Eine Studie, die falsche Stress-Rückmeldung gezielt prüft, fand die Recherche nicht. Die Lücke ist benannt, nicht gefüllt.
- **Folge:**
  - Die Seite sagt „Aktivierung deines Körpers“, nicht „Stress“ im Sinne von Erleben.
  - Keine Zahl mit Kommastelle (D1).
  - Markieren und eine optionale Abendfrage machen die Abweichung sichtbar statt sie zu bewerten (§6.3).
  - Hinweise sind standardmäßig aus, höchstens zwei am Tag, und „Stimmt nicht“ verschiebt die Schwelle (§4.4).

### 2.4 Wortwahl: Aktivierung ist nicht schlecht

**Wie man Aktivierung deutet, verändert die Reaktion darauf.**
- Crum, Salovey & Achor 2013 (3 Studien): Wer Stress als förderlich ansieht, zeigte eine gemäßigte Cortisolreaktion und wollte unter Belastung eher Rückmeldung.
- Jamieson, Nock & Mendes 2012: Wer Erregung vorher als nützlich umdeutete, hatte unter Belastung ein günstigeres Herz-Kreislauf-Muster (höhere Herzleistung, geringerer Gefäßwiderstand) und weniger Aufmerksamkeitsverzerrung. Spätere Wiederholungen fielen gemischt aus.
- Beide Studien betreffen Belastung im Labor, nicht Texte in einer App. Die Übertragung ist eine begründete Annahme.
- **Folge:**
  - „Erhöht“ statt „Angespannt“ (D4).
  - Kein Alarmrot.
  - Erhöhte Phasen beim Arbeiten heißen „aktiviert“ und werden nicht als Fehler dargestellt.
  - Der Hinweis bietet eine Atempause an, statt eine Diagnose zu stellen.

### 2.5 Was hilft, wenn die Aktivierung hoch ist

**Langsames Atmen und HRV-Biofeedback senken berichteten Stress mit mittlerer bis großer Wirkung.**
- Goessl, Curtiss & Hofmann 2017 (Metaanalyse, 24 Studien, 484 Personen): berichteter Stress und Angst vorher/nachher g = 0,81, gegen Kontrollen g = 0,83.
- Lehrer et al. 2020 (Metaanalyse): kleine bis mittlere Effekte auf Angst, Depression, Ärger und Leistung.
- Balban et al. 2023 (randomisiert, 111 Personen, 5 min am Tag, 1 Monat):
  - Zyklisches Seufzen (doppeltes Einatmen, langes Ausatmen) steigerte die positive Stimmung am stärksten.
  - Die Atemfrequenz in Ruhe sank, der Puls änderte sich nicht.
- **Folge:**
  - „Atempause · 3 min“ an jeder Stelle, wo Aktivierung gezeigt wird (§6.2).
  - Vorher/nachher wird als eigene Beobachtung gezeigt, nicht als Wirkversprechen.

**Kurze Pausen helfen gegen Ermüdung, kaum gegen Leistungseinbußen.**
- Albulescu et al. 2022 (Metaanalyse, 22 Stichproben, 2335 Personen, Pausen ≤ 10 min): Frische d = 0,36, Müdigkeit d = 0,35; Leistung insgesamt nicht signifikant.
- **Folge:** Der Hinweis kann „kurz aufstehen“ als zweite Handlung anbieten. Er verspricht keine bessere Leistung.

**Hinweise im richtigen Moment brauchen klare Regeln.**
- Nahum-Shani et al. 2018 beschreiben sechs Bausteine für Hinweise im richtigen Moment:
  - ein Fernziel;
  - Nahziele;
  - Entscheidungspunkte;
  - Handlungsoptionen;
  - Variablen, auf die zugeschnitten wird;
  - Entscheidungsregeln.
- Belastung durch zu viele Hinweise gilt dort als eigener Faktor. Das Beispiel SitCoach unterdrückt eine Nachricht, wenn in den letzten zwei Stunden schon eine kam.
- **Folge** (§4.4):
  - Entscheidungspunkte sind die 5-Minuten-Fenster.
  - Zugeschnitten wird auf Zustand und Bewegung.
  - Die Regeln: höchstens 2 am Tag, mindestens 90 Minuten Abstand, Ruhezeiten.
  - Die Antworten „Atmen / Später / War Bewegung / Stimmt nicht“ sind die Nahziele, die der Replay misst.

### 2.6 Stärke der Evidenz

| Aussage | Beleg | Stärke | Was der Plan daraus macht |
|---|---|---|---|
| Akute geistige Belastung senkt HRV und hebt den Puls | Castaldo 2015, Kim 2018; eigene AUC 0,93 | **stark** (Metaanalysen, Labor) | Puls als Hauptsignal, Vagalanteil als Zusatz |
| Passive Emotion zeigt sich im Puls kaum | eigene Messung (Film AUC ≈ 0,5) | schwach (ein Datensatz) | Seite sagt, was sie nicht sieht |
| LF/HF misst kein sympathovagales Gleichgewicht | Billman 2013; Castaldo (6 von 7 Einzelstudien n. s.) | mittel bis stark | nicht in der Wertung |
| Bewegung verfälscht den Puls; erwarteter Puls aus Bewegung ist der beste Weg | Brouwer 2018, Verkuil 2016 | mittel (Übersicht, kleine Studie) | erwarteter Puls, Bewegungslast, Läufe ≥ 15 min |
| Haltung (+10/+30 bpm) und Essen heben den Puls | Hnatkova 2019; Waaler et al. 1991 | stark (Haltung), schwach (Essen) | Wach-Basis im Sitzen, Boden 5 bpm, Basis nach Tageszeit |
| PPG-HRV ist in Bewegung deutlich ungenauer | Rehman 2024 | mittel | Vagalanteil nur still und sauber, zuerst nur protokolliert |
| Mehrtägige persönliche Basis statt Tagesbasis | alle Hersteller; eigene Messung 57 % „hoch“ | mittel (Konsens, eigene Messung) | persönliche Basis als Standard |
| Stress und Erholung als Bilanz | Firstbeat, Polar, Oura, WHOOP | schwach (Herstellerangaben) | Darstellung ja, Wochen-Urteil nein |
| Gemessener und erlebter Stress stimmen kaum überein | Siepe 2025, Rosenbach 2025, Smets 2018; eigene Messung | **stark** (große Feldstudie, Replikation) | „Aktivierung, nicht Stimmung“; Markieren; keine Kommazahl |
| Gesundheits-Hinweise können Sorgen verstärken | Rosman 2024 | schwach bis mittel (beobachtend, andere Gruppe) | Hinweise aus, gedeckelt, mit „Stimmt nicht“ |
| Deutung von Erregung verändert die Reaktion | Crum 2013, Jamieson 2012 | mittel (Labor, gemischte Wiederholungen) | neutrale Wörter, kein Alarmrot |
| Langsames Atmen senkt berichteten Stress | Goessl 2017, Lehrer 2020, Balban 2023 | **stark** (Metaanalysen, RCT) | Atempause als Haupthandlung |
| Kurze Pausen gegen Ermüdung | Albulescu 2022 | mittel | zweite Handlung, ohne Leistungsversprechen |
| Hinweise brauchen Regeln gegen Überlastung | Nahum-Shani 2018 | Rahmenwerk, kein Wirknachweis | Deckel, Abstand, Rückmeldung |

### 2.7 Quellen

Studien:
- Castaldo R. et al. (2015). Acute mental stress assessment via short term HRV analysis in healthy adults: a systematic review with meta-analysis. *Biomed Signal Process Control* 18:370–377. [doi:10.1016/j.bspc.2015.02.012](https://doi.org/10.1016/j.bspc.2015.02.012)
- Kim H.-G. et al. (2018). Stress and heart rate variability: a meta-analysis and review of the literature. *Psychiatry Investig* 15(3):235–245. [PMC5900369](https://pmc.ncbi.nlm.nih.gov/articles/PMC5900369)
- Billman G. E. (2013). The LF/HF ratio does not accurately measure cardiac sympatho-vagal balance. *Front Physiol* 4:26. [doi:10.3389/fphys.2013.00026](https://doi.org/10.3389/fphys.2013.00026)
- Brouwer A.-M. et al. (2018). Improving real-life estimates of emotion based on heart rate: a perspective on taking metabolic heart rate into account. *Front Hum Neurosci* 12:284. [doi:10.3389/fnhum.2018.00284](https://doi.org/10.3389/fnhum.2018.00284)
- Verkuil B. et al. (2016). Prolonged non-metabolic heart rate variability reduction as a physiological marker of psychological stress in daily life. *Ann Behav Med* 50(5):704–714. [doi:10.1007/s12160-016-9795-7](https://doi.org/10.1007/s12160-016-9795-7)
- Hnatkova K. et al. (2019). Sex differences in heart rate responses to postural provocations. *Int J Cardiol*. [PMC6926477](https://pmc.ncbi.nlm.nih.gov/articles/PMC6926477)
- Waaler B. A. et al. (1991). The effect of meal size on postprandial increase in cardiac output. [PubMed 1877363](https://pubmed.ncbi.nlm.nih.gov/1877363/)
- Rehman R. Z. U. et al. (2024). Assessment of physiological signals from photoplethysmography sensors compared to an electrocardiogram sensor: a validation study in daily life. *Sensors* 24:6826. [doi:10.3390/s24216826](https://doi.org/10.3390/s24216826)
- Siepe B. S. et al. (2025). Associations between ecological momentary assessment and passive sensor data in a large student sample. *J Psychopathol Clin Sci* 134(8):912–925. [doi:10.1037/abn0001013](https://doi.org/10.1037/abn0001013)
- Rosenbach et al. (2025). Assessing stress level scores against wearables-driven physiological measurements. *Stress and Health*. [Eintrag](https://cris.haifa.ac.il/en/publications/assessing-stress-level-scores-against-wearables-driven-physiologi/), [Preprint](https://sciety.org/articles/activity/10.1101/2025.01.06.630177)
- Smets E. et al. (2018). Large-scale wearable data reveal digital phenotypes for daily-life stress detection. *npj Digit Med* 1:67. [doi:10.1038/s41746-018-0074-9](https://doi.org/10.1038/s41746-018-0074-9)
- In Sync: the effect of physiology feedback on the match between heart rate and self-reported stress. [PMC4471249](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC4471249/)
- Rosman L. et al. (2024). Wearable devices, health care use, and psychological well-being in patients with atrial fibrillation. *J Am Heart Assoc* 13(15):e033750. [PubMed 39011944](https://pubmed.ncbi.nlm.nih.gov/39011944/)
- Crum A. J., Salovey P., Achor S. (2013). Rethinking stress: the role of mindsets in determining the stress response. *J Pers Soc Psychol* 104(4):716–733. [PubMed 23437923](https://pubmed.ncbi.nlm.nih.gov/23437923/)
- Jamieson J. P., Nock M. K., Mendes W. B. (2012). Mind over matter: reappraising arousal improves cardiovascular and cognitive responses to stress. *J Exp Psychol Gen* 141(3):417–422. [PMC3410434](https://pmc.ncbi.nlm.nih.gov/articles/PMC3410434)
- Goessl V. C., Curtiss J. E., Hofmann S. G. (2017). The effect of heart rate variability biofeedback training on stress and anxiety: a meta-analysis. *Psychol Med*. [open.bu.edu](https://open.bu.edu/handle/2144/26911)
- Lehrer P. et al. (2020). Heart rate variability biofeedback improves emotional and physical health and performance: a systematic review and meta analysis. *Appl Psychophysiol Biofeedback* 45(3):109–129. [PubMed 32385728](https://pubmed.ncbi.nlm.nih.gov/32385728/)
- Balban M. Y. et al. (2023). Brief structured respiration practices enhance mood and reduce physiological arousal. *Cell Rep Med* 4(1):100895. [PubMed 36630953](https://pubmed.ncbi.nlm.nih.gov/36630953/)
- Albulescu P. et al. (2022). "Give me a break!" A systematic review and meta-analysis on the efficacy of micro-breaks for increasing well-being and performance. *PLOS ONE*. [PubMed 36044424](https://pubmed.ncbi.nlm.nih.gov/36044424/)
- Nahum-Shani I. et al. (2018). Just-in-time adaptive interventions (JITAIs) in mobile health: key components and design principles for ongoing health behavior support. *Ann Behav Med* 52(6):446–462. [PMC5364076](https://pmc.ncbi.nlm.nih.gov/articles/PMC5364076)

Hersteller (Verfahren, keine unabhängige Validierung):
- Firstbeat Technologies (2014). Stress and recovery analysis method based on 24-hour heart rate variability. [Whitepaper](https://assets.firstbeat.com/firstbeat/uploads/2015/11/Stress-and-recovery_white-paper_20145.pdf)
- Polar (2019). Polar Nightly Recharge. [Whitepaper](https://polar.com/img/static/whitepapers/pdf/polar-nightly-recharge-white-paper.pdf)
- Oura: [Inside the ring: Daytime Stress](https://ouraring.com/blog/inside-the-ring-daytime-stress/), [Daytime Stress feature](https://ouraring.com/blog/daytime-stress-feature/)
- WHOOP: [Introducing Stress Monitor](https://www.whoop.com/ca/en/thelocker/introducing-stress-monitor-a-new-way-to-monitor-manage-stress/)

Datensätze:
- Birjandtalab J. et al. (2016). Non-EEG dataset for assessment of neurological status. [PhysioNet](https://physionet.org/content/noneeg/1.0.0/)
- Rossi A. et al. (2020). MMASH: multilevel monitoring of activity and sleep in healthy people. [PhysioNet](https://physionet.org/content/mmash/1.0.0/)


---

## 3. Zielbild

**Stress zeigt, wann der Körper über seinem erwarteten Ruhezustand aktiviert war und wann er sich erholt hat.**
- Minutengenau, gegen die eigene Basis.
- Bewegung, Schlaf und Datenlücken sind sichtbar ausgenommen.
- An jeder Stelle steht eine Handlung bereit: atmen, markieren, nachsehen.

Daraus folgen fünf Grundregeln:

1. **Aktivierung, nicht Stimmung.** Jeder Text sagt „dein Körper“, nicht „du bist gestresst“ (§2.3, §2.4).
2. **Erholung gehört dazu.** Es gibt keinen Stress-Wert ohne den Erholungs-Gegenpart (§2.2).
3. **Eine Rechnung, ein Zähler, ein Wortsatz.** Der Kern liefert Zustände und Minuten; jede Oberfläche liest dieselbe
   Funktion (Regel „Two readouts of one fact“ in `AGENTS.md`).
4. **Ehrlich über Lücken.** Was nicht bewertet wurde, wird gezeigt und begründet.
5. **Ruhig gestaltet.** Kein Alarmrot für Alltag, keine Push-Nachricht ohne Zustimmung, nie mehr als zwei Hinweise am Tag.

---

## 4. Algorithmus „Stress v2“ (Kern, beide Plattformen)

Neu in `StrandAnalytics`, rein und ohne Datenbank. Android erreicht ihn über `NoopCoreJNI` (`CoreStress`).
Kotlin rechnet nichts davon nach. Der Prototyp in `Tools/StressBench/stress_proto.py` (`candidate`, `calibrate`)
ist die Referenz für die ersten Tests.

### 4.1 Eingaben

| Eingabe | Quelle | Wofür |
|---|---|---|
| Puls 1 Hz | `hrSample` (Union) | Hauptsignal |
| R-R | `rrInterval` | Vagalanteil (lnRMSSD), nur in Fenstern mit guter Qualität |
| Schrittzähler und Aktivitätsklasse (5.0) | `stepSample.counter`, `activityClass` | Bewegung pro Minute |
| `dynAccel` (5.0) | `gravitySample.dynAccel` | Bewegung pro Minute, bevorzugt vor \|Δg\| |
| Schwerkraftvektor (4.0 und 5.0) | `gravitySample` | Bewegung pro Minute (Rückfall) |
| Schlafsitzungen | `sleepSession` / Stager | Schlaf statt fester 22–06 Uhr |
| Workouts | erkannt + eingetragen | als Bewegung ausnehmen |

### 4.2 Schritte

1. **Minutenmerkmale.**
   - Puls: Mittelwert der Minute, nur bei mindestens 60 % Abdeckung.
   - Bewegung: Eine Minute gilt als bewegt, wenn eine der Bedingungen zutrifft:
     - Schritte ≥ 20/min;
     - Aktivitätsklasse überwiegend gehen/laufen;
     - `dynAccel`-Median > 0,06 g;
     - sonst \|Δg\|-Median > 0,05 g.
   - Alle Schwellen sind Startwerte (StressBench §2) und werden am echten Strap nachkalibriert (P1-Replay).
2. **Bewegungslast mit Abklingen.**
   - Ein exponentielles Mittel der bewegten Minuten (τ = 4 min) bildet die „Nachwirkung“ ab.
   - Ein Fenster ist **Bewegung**, wenn mindestens 30 % seiner Minuten bewegt sind oder die Last ≥ 0,35 beträgt.
   - Ein Workout macht das Fenster immer zur Bewegung.
   - Das ersetzt die starre Schattenstunde (B5).
3. **Fenster: 5 Minuten**, auf festem Raster (288 pro Tag).
   - Gezählt wird nur auf diesem Raster; jede Minute zählt genau einmal (B10).
   - „Jetzt“ ist das letzte vollständige Fenster, höchstens 10 Minuten alt.
4. **Erwarteter Puls** = persönlicher Ruhepuls im Wachsein für diese Tageszeit + Steigung × max(0, Bewegungslast − 0,05).
   - Ruhepuls wach: P20 der stillen, wachen Fenster der letzten 28 Tage, getrennt nach Vormittag, Nachmittag und Abend, sobald je Block ≥ 7 Tage vorliegen (B9).
   - Die Steigung wird robust je Person geschätzt (Median-Regression).
   - Die Totzone 0,05 verhindert, dass Gestik beim Reden oder Rechnen die Anspannung wegrechnet (StressBench: ohne Totzone sank die AUC für Kopfrechnen von 0,94 auf 0,85).
5. **Zusatzpuls** = Puls − erwarteter Puls; z_HR = Zusatzpuls / max(MAD, 5 bpm).
   - Der Boden von 5 bpm sorgt dafür, dass „hoch“ bei reinem Pulssignal mindestens 15 bpm über dem erwarteten Wert liegt.
   - Das entspricht der Marge, die der bisherige Oura-Vergleich fand (`baselineRelativeHighMarginBPM`).
6. **Vagalanteil**, nur in Fenstern ohne bewegte Minute mit ≥ 80 % sauberen Schlägen und ≥ 60 Schlägen:
   - z_V = (Median − ln RMSSD) / max(MAD, 0,15), Referenz aus den stillen Wachfenstern der 28 Tage.
   - Kombination: raw = (0,6·z_HR + 0,4·z_V) / √(0,6² + 0,4²); ohne Vagalanteil raw = z_HR.
   - Der Vagalanteil startet **nur protokolliert** (B6). Er geht erst in die Wertung ein, wenn der Replay zeigt, dass er die Falsch-Hoch-Rate nicht erhöht und genug Fenster erreicht.
7. **Zustände.**

   | Zustand | Bedingung |
   |---|---|
   | Erholung | raw ≤ −0,5 |
   | Ruhig | raw < 1,5 |
   | Erhöht | raw < 3,0 |
   | Hoch | raw ≥ 3,0 |
   | Bewegung, Schlaf, kein Signal | eigene Zustände, nie „ruhig“ |

   Die Schwellen sind auf MMASH gewählt (13 % / 56 % / 23 % / 8 %) und werden am echten Datensatz nachgeprüft.
8. **Kaltstart (< 7 Tage Basis).**
   - Gerechnet wird mit dem P20 der stillen Fenster des laufenden Tages, mit demselben 5-bpm-Boden.
   - Nie mit dem alten Quartil-Verfahren (B1).
   - Sichtbar als „Persönliche Basis: 4 von 28 Tagen“.
9. **Tagesbilanz (ein Zähler).** Pro Tag:
   - Minuten je Zustand;
   - Spitzen: zusammenhängende Läufe erhöht/hoch mit höchstens einem ruhigen Fenster Lücke, mindestens 15 min, mindestens ein hohes Fenster;
   - längste Hoch-Strecke;
   - bewertete Wachzeit;
   - Erholung im Schlaf: Schlaffenster mit raw ≤ −0,5 gegen die Wachbasis. Das ist eine Darstellung, kein zweiter Nachtwert.

### 4.3 Was mit dem Tageswert passiert (B7)

- Der Nachtwert (Ruhepuls/HRV gegen 30 Tage) misst Erholung. Er verlässt den Hero der Stress-Seite und erscheint als Karte „Letzte Nacht“ mit Verweis auf Charge.
- Die gespeicherte Tagesreihe wird zur **Tagesbilanz**: neue Schlüssel `stress_min_elevated`, `stress_min_high`, `stress_min_recovery`, `stress_min_scored`.
- Trends, Ziele („Weniger Stress“: 7-Tage-Mittel der erhöhten + hohen Minuten) und Coach lesen nur diese.
- Was mit den alten `stress`-Zeilen geschieht, entscheidet der Owner (D2).

### 4.4 Live-Hinweis (ersetzt die Regel im `StressOnsetDetector`)

- **Auslöser.** Dieselben Fenster wie oben. In den letzten 20 Minuten mindestens 15 Minuten erhöht oder hoch, davon mindestens 5 hoch, und keine bewegte Minute.
- **Grenzen.** Höchstens 2 pro Tag, mindestens 90 Minuten Abstand. Ruhezeiten wie heute. Standard aus; angeboten erst nach 14 Tagen Basis.
- **Rückmeldung.** Antworten auf jeden Hinweis: „Atmen“, „Später“, „War Bewegung“, „Stimmt nicht“.
  - Bei 3 von 5 „Stimmt nicht“ steigt die persönliche Schwelle um 0,25 z, höchstens dreimal.
  - Die Antworten werden lokal gespeichert und im Replay als Etiketten genutzt.

### 4.5 Rezept

- `Analysis migration required: yes`. Eine abgeleitete Reihe kommt hinzu, und die Bedeutung des gespeicherten Stress-Werts ändert sich.
- Ein neuer `RebuildStep` (`stressDays`) rechnet jeden Tag mit rohen Strap-Daten neu und hat einen Test.
- AI-40 ist unveröffentlicht und gehört zu 13.1. Landet Stress v2 nach 13.1, ist es **AI-41**.
- Rohdaten bleiben unangetastet. Eingetragene Werte werden nie ersetzt.

---

## 5. Darstellung

Mockup: [`design/mockup-stress.html`](design/mockup-stress.html). Es zeigt einen echten Tag aus MMASH, mit dem Kandidaten gerechnet, dunkel und hell.

### 5.1 Ein Wortsatz, eine Farbfamilie

| Zustand | Deutsch | Englisch | Farbe (dunkel / hell) | Lage im Band |
|---|---|---|---|---|
| Erholung | Erholung | Restoring | Türkis `#3CC8C0` / `#0E9E95` | unter der Linie |
| Ruhig | Ruhig | Calm | Neutralgrau `#56605C` / `#A9AFAC` | klein, um die Linie |
| Erhöht | Erhöht | Elevated | Bernstein `#F2A93B` / `#C47A06` | über der Linie |
| Hoch | Hoch | High | Koralle `#FF5F3D` / `#E0431F` | über der Linie, höher |
| Bewegung | Bewegung | Moving | schraffiert, neutral | über der Linie, flach |
| Schlaf | Schlaf | Asleep | Nachtblau-Band | Hintergrund |

- Kein Charge-Grün, kein Effort-Blau, kein Rest-Violett (Designregel 4).
- Höhe und Farbe tragen dieselbe Information. Das Band bleibt bei Farbfehlsichtigkeit und in Graustufen lesbar.
- Große Wörter und Zahlen stehen in `ink` (Regel 3).
- Die Wörter kommen aus einer Kern-Tabelle (`StressState`), mit den App-Übersetzungen.

### 5.2 Stress-Seite (oben nach unten)

1. **Jetzt.**
   - Zustand als Wort, Punkt in Zustandsfarbe, Skala mit vier Feldern.
   - Begründung in einem Satz, zum Beispiel „Puls +13 über deinem Ruhewert im Sitzen, kaum Bewegung · seit 15:00“.
   - Knöpfe „Atempause · 3 min“ und „Was war los?“.
   - Keine Dezimalzahl.
2. **Tagesband 00–24 Uhr**: Anspannung nach oben, Erholung nach unten, Bewegung schraffiert, Schlaf als Band.
   - Antippen eines Abschnitts zeigt Zeit, Zustand, Zusatzpuls und Bewegung.
   - Langes Drücken markiert ihn (§6.3).
3. **Bilanz bis jetzt.**
   - Ein Balken mit vier Feldern; darunter die Minuten je Zustand.
   - Darunter das Nicht-Bewertete: Schlaf, Bewegung, ohne Signal.
4. **Spitzen heute**: Liste der Läufe mit Zeit, Minuten hoch/erhöht, Pulsspitze und Markier-Chip.
5. **7 Tage**: Belastung (erhöht + hoch) über der Linie, Erholung am Tag darunter. Tippen öffnet den Tag.
6. **Letzte Nacht**: Erholung im Schlaf; HRV und Ruhepuls gegen üblich, mit Verweis auf Charge.
7. **So gemessen**: bewertete Wachzeit, ausgenommene Bewegung, Stand der persönlichen Basis, Stand des HRV-Anteils, Hinweis „Körperliche Aktivierung, nicht deine Stimmung, keine Diagnose“.
8. **Fortgeschritten**: Baevsky-Index und LF/HF, eingeklappt.
   - Diese Werte sind beschreibend und fließen nicht in die Wertung ein (§2.1).
   - Sie bleiben für Interessierte erhalten, verlieren aber den prominenten Platz.

### 5.3 Heute, Widget, Uhr

- **Kleine Kachel**: Zustand jetzt als Wort, Mini-Band, „seit 15:00“. Antippen öffnet die Stress-Seite, auf beiden Plattformen.
- **Zweispaltig**: „55 % ruhig oder in Erholung“.
- **Breite Karte**: Tagesband bis jetzt und der aktuelle Zustand.
- **Pulskarte „Your day“**: „Stress jetzt“ aus demselben Resolver.
- **Widget (mittel)**: Zustand und Band. Hat der Hintergrund-Publisher keine persönliche Basis, sagt das Widget „Kalibrierung“, statt tagesbezogen zu rechnen.
- **Uhr**: Zustand jetzt, mit Alterssperre (älter als 10 min: „zuletzt 14:20“). Komplikation als Wort und Ring-Bogen in Zustandsfarbe.

---

## 6. Einbindung in die App

### 6.1 Navigation

- Stress bleibt unter Gesundheit und ist über die Heute-Kachel, die Pulskarte und die Suche erreichbar.
- Die Focus-Seite „Mind and stress“ verlinkt das Tagesband statt einer Zahl „/3“.

### 6.2 Atmen

- „Atempause · 3 min“ startet die Resonanzatmung (`BreathingView`, vorhandenes Tempo) direkt aus Jetzt, aus einer Spitze und aus dem Hinweis.
- Danach zeigt die App „Puls vorher/nachher, HRV vorher/nachher“ aus den R-R der Sitzung. Das ist eine Rückmeldung über die eigene Wirkung, ohne Versprechen.
- Die Check-in-Karte wandert auf die Stress-Seite (B13).

### 6.3 Markieren und Journal

- **Kategorien.** Jede Spitze lässt sich markieren: Arbeit/Meeting, Pendeln, Konflikt, Sorge/Grübeln, Kaffee, Alkohol, Krank, Hitze, Sport, Sonstiges, „Stimmt nicht“.
- **Speicherung.** Markierungen landen als Journal-Einträge mit Zeitspanne und verknüpfen den Journal-Eintrag „Stress“ mit dem Gemessenen (B13).
- **Auswertung.** Ab etwa 10 Markierungen derselben Art sagt die Seite vorsichtig „trat oft zusammen auf mit …“, nie „verursacht durch“.
- **Abendfrage (optional).** „Wie angespannt warst du heute?“ (1–5) neben der gemessenen Bilanz.
  - Die Abweichung wird nicht bewertet, sondern sichtbar gemacht (§2.3).
  - Die Antworten sind Etiketten für den Replay.

### 6.4 Coach

- Ein Werkzeug `get_stress_day(date)` liefert die Tagesbilanz und die Spitzen aus dem Kern. Es ersetzt die tagesbezogene Rechnung ohne Bewegungsfilter in `AICoach.stressIndexLine`.
- Der Systemtext verlangt die Sprache „Aktivierung“ und verbietet Diagnosen.

### 6.5 Trends und Ziele

- **Trends**: erhöhte + hohe Minuten pro Tag und Erholungsminuten, als zwei Reihen.
- **Ziel „Weniger Stress“**: misst das 7-Tage-Mittel der erhöhten + hohen Minuten gegen den eigenen Ausgangswert.

### 6.6 Benachrichtigungen

Keine ohne Zustimmung. Der Live-Hinweis (§4.4) ist eine In-App-Karte mit einem kurzen Vibrieren. Push gibt es nur, wenn der Nutzer ihn ausdrücklich einschaltet.

---

## 7. Pakete

### P0 – Fehler und Widersprüche, die sofort gehen (ohne Rezept)

1. **Android-Dashboards (B11):** Stress statt Effort anzeigen, mit Test.
2. **iOS-Kachel** öffnet die Stress-Seite statt des Metrik-Explorers.
3. **Uhr „Now“** mit Alterssperre, wie `DayHeartSummary.stressNowWindowSeconds`.
4. **Ein Zähler „Minuten hoch“:** `DayHeartSummary` liest `DaytimeStress.highStressMinutes` statt selbst zu zählen.
5. **Ein Wortsatz** für die heutigen drei Bänder (bis P2 ihn ersetzt).
6. **Coach** übergibt Schwerkraft und die gewählte Basis.

### P1 – Kern „Stress v2“ hinter einem Labs-Schalter

1. **Kern.** Minutenmerkmale, Bewegungslast, Schlaf aus dem Stager, persönliche Basis nach Tageszeit, Zusatzpuls, Zustände, Tagesbilanz und Spitzen, alles in `StrandAnalytics`.
2. **Vagalanteil** wird nur protokolliert.
3. **Durchreichen:** über `CoreStress` (JNI) und `StressDayCurve`.
4. **Tests:** Paritäts-Orakel in `core_parity`.
5. **Replay-Werkzeug** `Tools/StressBench/replay` gegen echte Stores (Kopie, lokal). Es misst:
   - Anteil je Zustand;
   - Falsch-Hoch in Minuten mit Schritten;
   - Falsch-Hoch nach Workouts und im Schlaf;
   - Abdeckung;
   - Korrelation mit importierten Oura-Stresswerten, wo vorhanden.
6. **Abnahme** (Zahlen für den Owner-Store, vor P2):
   - ≤ 5 % der Minuten mit ≥ 20 Schritten als hoch;
   - Median-Tag 45–75 % ruhig oder in Erholung;
   - keine schlechtere Oura-Korrelation als heute (r ≈ 0,6).

### P2 – Neue Stress-Seite, Heute, Widget, Uhr (iOS und Android gleichzeitig)

- Inhalt: §5, nach Mockup, mit Fotorunde auf beiden Plattformen.
- Daten: Die gespeicherte Tagesbilanz bekommt einen eigenen `RebuildStep` (AI-41).
- Labs-Schalter: Der Schalter „Persönliche Stressbasis“ entfällt, denn die persönliche Basis wird Standard.

### P3 – Handeln: Atmen, Markieren, Live-Hinweis mit Rückmeldung

§4.4, §6.2, §6.3. Der alte Detektor bleibt als Fallback, bis der neue auf echten Daten ≤ 2 Hinweise am Tag bei ≥ 50 % „Stimmt“ erreicht.

### P4 – Woche, Trends, Ziele, Coach

§6.4, §6.5. Optional eine Wochenbilanz „Belastung und Erholung“ (§2.2): Sie hängt davon ab, ob die Evidenz dafür reicht. Bis dahin gibt es sie nur als Darstellung, ohne Urteil.

---

## 8. Entscheidungen für den Owner

| # | Frage | Empfehlung |
|---|---|---|
| D1 | Skala: weiter 0–3 als Zahl, 0–100, oder nur Zustände plus Minuten? | Zustände plus Minuten. Eine Zahl suggeriert eine Genauigkeit, die das Signal nicht hat (§2.3); die Minuten sind nachprüfbar. |
| D2 | Alte `stress`-Zeilen (Nachtwert 0–3)? | Für Export und Coach-Historie behalten, nicht mehr als „Stress“ zeigen. Trends beginnen mit der neuen Reihe ab dem Rebuild. Der Rebuild rechnet alle Tage mit Rohdaten nach, also auch die Vergangenheit. |
| D3 | Persönliche Basis Standard, Labs-Schalter weg? | Ja (B1). |
| D4 | Wortsatz „Erholung · Ruhig · Erhöht · Hoch“? | Ja; Alternative „Angespannt“ statt „Erhöht“ klingt nach Stimmung (§2.4). |
| D5 | Live-Hinweis: weiter nur In-App, Push nur nach ausdrücklichem Einschalten? | Ja. |
| D6 | Abendfrage zur eigenen Einschätzung? | Ja, optional und standardmäßig aus. |
| D7 | Wochenwert „Resilienz“ wie bei Oura? | Erst nach P4 und nur mit eigener Evidenzprüfung. |

---

## 9. Verifikation (jedes Paket)

- **StressBench** (`eval_noneeg.py`, `eval_motion.py`, `eval_mmash.py`) läuft unverändert weiter. Der Swift-Kern muss auf denselben Eingaben dieselben Zustände liefern wie `stress_proto.candidate` (Orakel aus dem Python-Prototyp, wie beim Paritätsmuster).
- **Replay** auf dem Owner-Store mit den Abnahmezahlen aus P1.
- **Tests:** `swift test` in StrandAnalytics und StrandCore; Android über `Tools/local-tests.sh`.
- **Gerät:** Fotorunde iOS/Android.
- **Strap:** Bewegungsschwellen und Live-Hinweis lassen sich nur am Strap prüfen. Sie gelten bis dahin als unbestätigt.

## 10. Risiken

- **Bewegungsschwellen.** Sie stammen nicht von WHOOP-Daten. Falsch gesetzt, kehrt B3 zurück (zu wenig erkannt) oder es werden Gesten weggerechnet.
- **Zu viel Ruhe.** Der Kandidat kann zu ruhig ausfallen, und eine Seite, die nie etwas zeigt, verliert Vertrauen. Die Abnahme verlangt deshalb eine Spanne, nicht ein Minimum.
- **Wechsel der Bedeutung.** Nutzer kennen „2,1 von 3“. Die Release-Notes erklären den Wechsel, und die Seite zeigt eine Woche lang einen Hinweis.
- **Rechenzeit.** Das Minutenraster über 28 Tage Basis ist teurer als heute. Gegenmittel: Tagesbilanzen werden gespeichert, die Basis aus gespeicherten Tageswerten gefaltet (wie #2107).

## 11. Nicht tun

- Keinen eigenen Kotlin-Rechenweg.
- Keine Diagnose- oder Stimmungs-Sprache („du bist gestresst“, „Angst“, „Burnout“).
- Kein Push-Hinweis als Standard.
- Keine Erklärung aus der Korrelation von Markierungen („Meetings stressen dich“).
- LF/HF oder Baevsky nicht in die Wertung nehmen (§2.1).
- Kein Stresswert während Bewegung oder Schlaf.

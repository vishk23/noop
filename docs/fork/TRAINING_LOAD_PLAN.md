# Training Load – Umbau- und Erweiterungsplan

Stand: 2026-09-24 · Branch: `claude/training-load-optimization-cfb32e` · Status: **beschlossen; P1–P6 und P8 (als Messinstrument) umgesetzt** (offen: Jahresvergleich, P7; Laufzeitprüfung des Backfills und P8-Validierung am echten iPhone-Datensatz) · **Phase 2 beschlossen 2026-11-28** (§8), Schritte 1 bis 5 gebaut, Abnahmewoche offen

Dieser Plan fasst die Untersuchung von Training Load zusammen (Code-Review, Messung gegen die echte
`StrandAnalytics`-Logik, Abgleich mit dem Polar-Whitepaper) und die in vier Grilling-Runden getroffenen
Entscheidungen (§5). Daraus folgen einzelne, je für sich lieferbare Pakete (§4), einschließlich der
Langzeit-Historie über Monate und Jahre, für die Lastwerte dauerhaft gespeichert werden müssen (§3).

---

## 1. Ausgangslage – was gemessen wurde

Alle Zahlen stammen aus einem temporären Test gegen die echten Funktionen (danach entfernt).

| # | Befund | Messung | Schwere |
|---|---|---|---|
| B1 | **Zwei Einstufungssysteme auf einem Screen.** Hero/Pille/Ring lesen die persönlichen Bänder (`TrainingLoadLanes.relativeStatus`: ±15/30 %, ab 8 Wochen Median ± MAD). 8-Wochen-Streifen und Überlastungswarnung lesen `TrainingStatusModel` mit 0,8/1,0/1,3. `TrainingStatusModel.statement()` (9-Fall-Matrix + Tests) wird seit dem Redesign `8e0ea74b9` nirgends mehr gezeigt. | −17 %: Hero „Below usual“, Streifen *maintaining*; +8 %: *usual* vs *productive*; +32 %: *Well above* vs *overreaching* | hoch |
| B2 | **Polar-Schwellen passen nach der Entkopplung nicht mehr.** Polar rechnet Tolerance über die letzten 28 Tage *inklusive* akuter Woche (gekoppelt). NOOP hat am 13.09. entkoppelt, die Schwellen aber behalten. Gekoppelt = 4u/(u+3). | Polar 1,3 ≙ entkoppelt **1,44**; Polar 0,8 ≙ **0,75** | hoch |
| B3 | **Kein Schutz bei geringer Last.** Polar zeigt unter WHO-Mindestaktivität „Productive“ statt „Overreaching“ und verlangt ≥ 3 Einheiten in 28 Tagen. NOOP hat nichts davon. | 1 → 2 lockere Einheiten/Woche = Verhältnis 2,0 → *overreaching* / „Well above usual“ | hoch |
| B4 | **Der unvollständige heutige Tag zählt voll mit.** | Tägliches Training: morgens −14 %, abends 0 %. *Korrektur bei der Umsetzung:* Bei Training jeden 2. Tag schwankt die Prozentzahl auch mit Tagesabschluss um ±14 % (3 oder 4 Einheiten in 7 Tagen); dort halten der breitere „Usual“-Bereich und die Hysterese die Stufe stabil (Test `testAlternateDayTrainingKeepsOneBand`) | hoch |
| B5 | **Das Lastsignal in Readiness ist praktisch blind.** Gekoppelte Fenster, log-Effort, `compactMap` staucht Kalendertage. Der Coach bekommt nur diese Zahl (`AICoach.readinessBlock`). | Last ×0,5 → 0,89; ×2 → 1,10; ×3 → 1,16 – immer Flag *good* | hoch |
| B6 | **„Effort over time“ (CTL/ATL/TSB) rechnet auf log-Effort.** Außerdem ist der Cache-Kommentar falsch: Bei τ = 42 hat Tag −42 noch 37 % Gewicht. | 14 Tage doppelte Last: ATL +12 % (Effort) statt +86 % (TRIMP) | mittel |
| B7 | **Effort (Tages-Strain) bewertet Zonen nach %HRR mit Edwards-Gewichten**, lockere Belastung zählt null. Die Cardio-Lane ist davon *nicht* betroffen (`edwardsTrainingLoad` = klassisches Edwards auf %HRmax). Zwei Rechenwege heißen also beide „Edwards“ und rechnen verschieden. | 60 min bei 118 bpm: Effort-Gewicht 0, Cardio-Lane 120 TRIMP | mittel |
| B8 | **Die Cardio-Lane ist eine Stufenfunktion**, Polar rechnet mit stetiger Banister-TRIMP. Ohne Profil gilt HRmax = 190 für alle. | 1 bpm an einer Zonengrenze = eine ganze Gewichtsstufe | niedrig–mittel |
| B9 | **Langzeit ist nicht darstellbar.** Cardio-TRIMP wird bei jedem Öffnen aus Roh-HR berechnet (Budget 300 Einheiten). Training Load liest 150 Tage. `hrSample` wird nie gelöscht (~52 MB/Tag), die Backup-Wiederherstellung endet bei 2 GB. | siehe §3 | hoch (strukturell) |
| B10 | **VO₂max-Quelle kann veraltet sein und als Nachweis zirkulär.** Apple gewinnt ab 4 Messungen in 8 Wochen, egal wie alt die letzte ist. NOOPs Schätzung ist entweder Nes 2011 (Aktivitätsindex aus Effort → die Last fließt selbst ein) oder Uth 2004 (nur Ruhepuls). | Nes: 3 Tage × Effort 45 → 5 Tage × Effort 75 = **+2,0 ml/kg/min** bei gleichem Ruhepuls (Schwelle 1,5 → „steigt“). Uth: Ruhepuls 55 → 52 = +2,9 | hoch |

Das funktioniert bereits gut und bleibt: drei getrennte Einheiten, keine Mischzahl; entkoppelte Fenster;
„unbekannt ≠ Ruhetag“; Anpassung getrennt von der Last; persönliche MAD-Bänder; Wartezeiten vor
„detraining“; die Überlastungswarnung ist bewusst keine Diagnose.

---

## 2. Zielbild

```
                ┌──────────────────────── gespeichert (neu) ────────────────────────┐
Roh-HR / HK-Minuten-HR ──► Session-Load-Ledger (Cardio, pro Einheit: TRIMP, Methode,
                           Quelle, Abdeckung, HRmax/Ruhepuls von damals, Fingerprint)
                └───────────────────────────────────────────────────────────────────┘
                                         │  + Sätze (dauerhaft) + sRPE (dauerhaft)
                                         ▼
               LaneSeries (rein, StrandAnalytics): Tagesreihe je Lane
               Wert | Ruhetag (0) | unbekannt (nil)
                                         │
                                         ▼
               LaneEngine (rein, StrandAnalytics) – EINE Einstufung
               Band · Low-Load-Schutz · Hysterese · Tagesabschluss · Urteil (Q27)
               Spielraum · Prognose · Langzeit-Aggregation
                                         │
     ┌──────────────┬───────────────┬────┴─────────┬──────────────┬───────────────┐
 Training Load   Strength/Cardio  Readiness-     Verlauf        Coach-Tool     VO₂max-
 (Hero, Streifen, Screens         Lastsignal     (Monate/Jahre) training_load  Resolver
  Warnung, Satz)                                                               (app-weit)
```

Grundsätze:
1. **Eine Rechenlogik, viele Anzeigen.** Keine Oberfläche stuft eine Last selbst ein.
2. **Teure oder vergängliche Rohdaten werden einmal in Werte übersetzt und gespeichert**, zusammen mit
   Methode und Eingaben.
3. **Einheiten bleiben getrennt**, auch im Verlauf: Lanes stehen nebeneinander, nie summiert.
4. **Herkunft ist sichtbar**: Band-Trace, Apple-Minuten, Durchschnittspuls (geschätzt).
5. **Kein Urteil ohne Leistungsnachweis**, und kein Nachweis, der die Last selbst mitrechnet.

---

## 3. Langzeitdaten – was vorhanden ist und was fehlt

| Lane | Rohdaten | Reicht zurück bis | Dauerhaft? | Problem für Langzeit |
|---|---|---|---|---|
| Kraft | Sätze (native Tabellen v61+, Hevy, Importe) | ganze Historie | ja | keines – beim Lesen günstig |
| Session Load | `trainingSessionRating` (v62) + Dauer | erste Bewertung | ja | Bewertungsquote |
| Cardio | Band-HR (`hrSample`, ab 2026-07-13); Apple-Minuten-HR (`workoutHeartRateBucket`, bis 10 J.); `workout.avgHr` | Band: Wochen; Apple: Jahre, lückenhaft | Rohdaten ja, **Last nein** | wird bei jedem Öffnen neu berechnet; lässt sich nicht mehr berechnen, falls Roh-HR je gelöscht wird |
| VO₂max | `appleDaily.vo2max`, NOOP-Wochenschätzung | Jahre | ja | Quellenwahl (B10) |
| e1RM | aus Sätzen | ganze Historie | ja | keines |

**Warum die Cardio-Last gespeichert wird:** Leistung (tausende Einheiten statt Budget 300), Speicher und
Backup (Roh-HR wächst um ~19 GB/Jahr, die Wiederherstellung endet bei 2 GB; eine künftige Löschregel für
Roh-HR darf keine Trainingshistorie kosten), historische Richtigkeit (HRmax und Ruhepuls von damals),
Nachvollziehbarkeit.

**Quellen-Rangfolge pro Einheit** (nie zusammengestückelt): Band-Trace → Apple-Minuten-HR →
*nur für den Verlauf*: Schätzung aus Durchschnittspuls (Banister 1991, markiert) → sonst unbekannt.

---

## 4. Pakete

Jedes Paket ist ein Commit auf diesem Branch. Der Push auf `main` erfolgt erst nach Freigabe (Q10).
Jedes beantwortet `Analysis migration required`. App-Target-Swift wird für **Strand und NOOPiOS**
gebaut (Q26). Kein Kotlin-Zwilling (Apple-only-Fork), das wird jeweils vermerkt.

Reihenfolge (Q9): **P1 → P3 → P2 → P5 → P4 → P6**, später P7, P8 und der Jahresvergleich.

### P1 – Eine Einstufung für den ganzen Screen + VO₂max-Resolver

Geliefert in zwei Commits: **P1a** (Einstufung, Schutzregeln, Urteil, Kopfsatz, Streifen, Warnung) und **P1b** (VO₂max-Resolver, Cardio-Nachweis).
Nachtrag zu P1a (Q32, Q33): Nicht bewertbare Tage fallen aus beiden Fenstern heraus, solange ≥ 5 von 7 und ≥ ¾ der Basis bekannt sind (Session Load bleibt „ganz oder gar nicht“); der persönliche Bereich hat die Grenzen „deutlich höher“ zwischen +15 % und +44 %, „unter üblich“ frühestens bei −10 %.

- `LaneEngine` in `StrandAnalytics`: Bänder, Low-Load-Schutz, Tagesabschluss, Hysterese, Urteilstabelle.
  `TrainingLoadLanes.relativeStatus` wandert ins Package.
- **Bänder** (Q11, Q21): bis 8 Wochen Below < −25 % · Usual −25…+15 % · Above +15…+44 % · Well above > +44 %
  (Außengrenzen aus Polar, auf entkoppelte Fenster umgerechnet; +15 % ist NOOPs eigene Wahl). Ab 8 Wochen
  persönlich (Median ± MAD der Wochensummen), „Well above“ aber spätestens ab +44 %.
- **Low-Load-Schutz** (Q3, Q22): kein Band unter 3 Einheiten in der 28-Tage-Basis. Unter 150
  Cardio-Minuten pro Woche bzw. 2 Krafttagen pro Woche (Mittel der Basis) höchstens „Above“.
- **Tagesabschluss** (Q2): Das Fenster endet heute nur, wenn heute schon Last angefallen ist, sonst gestern.
- **Hysterese** (Q8): Ein Band wird erst verlassen, wenn die Grenze um ≥ 5 Prozentpunkte überschritten ist.
- **Eine Skala** (Q1): Hero, Streifen und Warnung zeigen Bänder. Urteile gibt es nur im Kopfsatz
  (Tabelle Q27), `statement()` wird darauf neu aufgebaut und wieder angezeigt.
- **Überlastungswarnung**: „Well above“ an 3 Wochenenden in Folge **und** nachlassende Leistung **und**
  angespannte Erholung.
- **VO₂max-Resolver, app-weit** (Q28, Q30): NOOP-Schätzung als Hauptwert, darunter „Apple Watch zuletzt:
  X · vor N Wochen“. Gilt für Training Load, Cardio, Metric Explorer, Fitness Age und Coach.
- **Cardio-Nachweis** (Q29): Apple-VO₂max nur, wenn frisch (≥ 4 Messungen in 8 Wochen und die letzte
  ≤ 14 Tage alt) → sonst Herzfrequenz-Effizienz der Hauptsportart → sonst kein Nachweis. NOOPs
  VO₂max-Schätzung zählt nie als Nachweis.
- Demo-Modus-Override an die neuen Bänder anpassen; `decisions.md` richtigstellen („Polar unverändert“).
- **Migration: nein** (Anzeige wird beim Lesen berechnet).

### P2 – Readiness und Coach (Q6, Q18)
Geliefert: Readiness liest `Repository.readinessLoadContext` (aus denselben `LaneEngine`-Readings und Lesetagen wie der Screen, nach jedem Refresh neu gelesen). „Deutlich höher“ plus ein schlechtes Erholungssignal ergibt weiterhin *run down* (vorher: ACWR-Spike). Monotonie = `TrainingLoad.distribution` der Lane, Warnung ab 2,0 nur bei mindestens „wie üblich“. Coach-Tool `get_training_load` (Consent-Gruppe *workouts*); der Readiness-Block zeigt eine Zeile pro Lane statt der ACWR.
- Das Readiness-Lastsignal liest die `LaneEngine`: *watch*, sobald Kraft **oder** Cardio „Well above usual“
  steht und der Low-Load-Schutz nicht greift. Ohne Lane-Kontext entfällt das Signal. Session Load
  zählt nicht.
- Monotonie in Readiness und in `TrainingLoad.distribution` einheitlich definieren.
- Coach-Tool `training_load` (Lanes, Band, Urteil, Abdeckung; ab P6 auch Spielraum und Prognose);
  die ACWR-Zeile in `readinessBlock()` wird ersetzt. Nur sichtbar, wenn der Coach eingeschaltet ist.
- **Migration: nein** (die Readiness-Stufe wird nirgends gespeichert, geprüft).

### P3 – Session-Load-Ledger für Cardio (Q5, Q15, Q16, Q17)
```
trainingSessionLoad (Migration v70 + Test)
  sessionKey TEXT, method TEXT, methodVersion INT, startTs INT, endTs INT, trimp REAL,
  hrSource TEXT (noop_band | healthkit_workout | avg_hr), coveredMinutes INT, possibleMinutes INT,
  hrmaxUsed REAL, restingHrUsed REAL NULL, inputFingerprint TEXT, computedAtTs INT
  PRIMARY KEY (sessionKey, method, methodVersion) · INDEX (startTs)
```
- Schreiben nach Import, nach Band-Einheiten und nach der Workout-Erkennung. Nachberechnen in kleinen
  Portionen bei offener App **und** nachts über `RescoreBackgroundScheduler`, die neuesten Einheiten zuerst,
  fortsetzbar mit eigenem Cursor.
- `cardioLoads(for:)` liest zuerst das Ledger. Das Budget von 300 gilt nur noch für das Nachberechnen.
- HRmax von damals bleibt gespeichert. Nach einer HRmax-Änderung gibt es unter „Methode“ einen Button
  „Historie neu berechnen“, der nur dort wirkt, wo Rohdaten liegen (Q15).
- Bei Formelwechsel wird ersetzt, wo Rohdaten vorhanden sind. Die alte Zeile bleibt nur dort, wo Rohdaten
  fehlen, markiert (Q16).
- Gleichheitstest: Ledger-Ergebnis = heutiges On-Read-Ergebnis.
- **Migration:** Schema ja; Analyse nein (gleiches Ergebnis).

### P4 – Cardio-Lane auf Banister (Q4, Q13, Q14)
Geliefert als Analyse-Rezept **AI-9** (die Rezeptversion heißt seit diesem Stand „AI-n“ und liegt unter `noopai:analysisRecipeVersion`, damit sie nie mit einem späteren upstream-Zähler kollidiert). Ruhepuls: Median ±3 Tage, sonst ±30 Tage, sonst alle gelesenen Tage, sonst 60. Ledger-Methode `banister-hrr`; die Migration füllt das Ledger über die ganze Historie und bewertet keinen Tag neu (Effort unverändert). Alte `edwards-hrmax`-Zeilen bleiben stehen, werden aber nicht mehr gelesen – zwei Skalen dürfen in einer Lane nicht gemischt werden (präzisiert Q16). Durchschnittspuls-Schätzungen werden als `avg_hr` gespeichert und nur im Verlauf als heller Aufsatz gezeigt. Die klassische %HRmax-Edwards-Funktion ist entfernt; „Edwards“ bezeichnet damit nur noch den Effort-Rechenweg (B7). Nebenbei behoben: Der Ledger-Nachlauf endete nie, solange eine frische, nicht bepreisbare Einheit existierte.
- Banister-TRIMP (stetig, mit Ruhepuls = Median `restingHr` ±3 Tage). b = 1,92 (männlich), 1,67 (weiblich),
  **1,795 (nonbinary / Standard)**. Effort bleibt unverändert; sein %HRR-Rechenweg bekommt einen
  eigenen Namen statt „Edwards“.
- Schätzung aus Durchschnittspuls für alte Workouts ohne Trace, **nur im Verlauf**, markiert als
  „geschätzt“. Die aktuelle Einstufung nutzt nur gemessene Verläufe.
- Umstellung über `method`/`methodVersion`, Neuberechnung durch den P3-Mechanismus.
- **Migration: ja** – `currentAnalysisRecipeVersion` hochsetzen, Regressionstests, Hinweis in den Release Notes.

### P5 – Verlauf (Q7, Q19, Q20, Q23, Q24)
Geliefert: `TrainingHistory` (StrandAnalytics) + `TrainingHistoryView`. Langzeitniveau = Mittel der bekannten Tageslast über 42 Tage × erfasste Tage der Periode (mind. 21 bekannte Tage). Band je Periode = `LaneEngine`-Reading am letzten erfassten Tag. Noch nicht bepreiste Cardio-Einheiten zählen als unbekannt (schraffiert), bis der P3-Backfill sie erreicht. Die Karte „Effort over time“ ist entfernt; `TrainingLoadEngine`/`evaluateWithTrainingLoad` bleiben im Package, werden in der App aber nicht mehr gelesen.
- Eigener Screen **Verlauf**, erreichbar aus Training Load, Trends (anstelle der Karte „Effort over time“,
  die entfällt), Kraft und Cardio, jeweils auf die passende Lane gefiltert.
- Zeiträume 3 M · 1 J · 5 J · Alles plus **Sprung zu einem Datum**. Auflösung Tage bis 3 M, Wochen bis 2 J,
  darüber Monate.
- Pro Lane (Kraft, Cardio, Session Load): Balken pro Periode mit schraffierten Lücken, Langzeitniveau
  (42-Tage-Linie derselben Lane), Band-Verlauf als Farbstreifen, Anpassung darüber (e1RM der 3 meisttrainierten
  Übungen, austauschbar und gespeichert; VO₂max aus dem Resolver). Bei Session Load steht die
  Bewertungsquote dabei.
- **Migration: nein.**

### P6 – Erweiterungen (Q25), in dieser Reihenfolge
Geliefert: Spielraum (Bisektion gegen `relativeLoad` + `LaneEngine.thresholds`, abgerundet) und Prognose (`LaneEngine` mit Hysterese über fortgeschriebene Ruhetage, max. 21 Tage) als Karte „Spielraum heute“ und im Coach-Tool; Bewertungsquote auch auf der Session-Load-Kachel (Erinnerung nach der Einheit bestand bereits); `estimate_session_effort` ordnet eine geplante Einheit gegen den Cardio-Spielraum ein; Band pro Muskelgruppe auf dem Kraft-Screen; Mitteilung in den Automationen, standardmäßig aus, einmal pro Hochphase.
1. Wochen-Spielraum (persönliche Obergrenze − letzte 6 Tage)
2. Prognose (Fortschreiben mit Ruhetagen: „wieder im üblichen Bereich am …“)
3. Bewertungsquote Session Load + Erinnerung nach der Einheit
4. Coach prüft geplante Einheiten gegen den Spielraum
5. Kraft-Band pro Muskelgruppe
6. Mitteilung beim Überschreiten der Obergrenze (standardmäßig aus, nur mit eingeschaltetem Coach bzw.
   ausdrücklich aktiviert)

**Migration: nein.**

### Später
- **Jahresvergleich** im Verlauf (dieses gegen letztes Jahr, kumuliert).
- **P7 Aufbewahrung von Roh-HR** (Größe, 2-GB-Backup-Grenze). Braucht P3.
- **P8 Trainingsbasierter NOOP-VO₂max** (Q31) aus Läufen und Gehstrecken, über das Verhältnis von Puls zu
  Tempo. Zuerst nur messen und protokollieren bzw. experimentell (standardmäßig aus). Als Nachweis erst,
  wenn gezeigt ist, dass er veränderten Eingaben folgt (CLAUDE.md-Regel zu abgeleiteten Signalen).

---

## 5. Beschlossene Entscheidungen

| # | Frage | Entscheidung |
|---|---|---|
| Q1 | Skala | Last überall relativ (Below / Usual / Above / Well above). Urteile nur im Kopfsatz |
| Q2 | Laufender Tag | Fenster endet heute nur mit Last, sonst gestern |
| Q3 | Wenig Training | ≥ 3 Einheiten in 28 Tagen; unter WHO-Mindestmenge höchstens „Above“ |
| Q4 | Cardio-Formel | Banister fest für die Lane, Effort unverändert |
| Q5 | Speicherung | Ledger nur für Cardio |
| Q6 | Readiness | Lastsignal auf Lanes umstellen, kein Dauer-*good* |
| Q7 | Trends-Karte | entfällt, Link zum Verlauf |
| Q8 | Grenzstabilität | 5 Prozentpunkte Hysterese |
| Q9 | Reihenfolge | P1 → P3 → P2 → P5 → P4 → P6 |
| Q10 | Lieferung | ein Commit pro Paket auf dem Branch, Push auf main nach Freigabe |
| Q11 | Bänder bis 8 Wochen | −25 % / +15 % / +44 % |
| Q12 | Urteile | für beide Lanes gleich: Band + Nachweis + Erholung; ohne Nachweis nur Beschreibung |
| Q13 | Banister nonbinary | b = 1,795 |
| Q14 | Durchschnittspuls-Schätzung | ja, nur im Verlauf, markiert |
| Q15 | HRmax-Änderung | Historie bleibt; Neuberechnung per Button |
| Q16 | Formelwechsel | ersetzen, wo Rohdaten da sind, sonst alte Zeile markiert behalten |
| Q17 | Nachberechnen | Portionen bei offener App + nachts, neueste zuerst |
| Q18 | Readiness-Lanes | Kraft und Cardio |
| Q19 | Ort des Verlaufs | eigener Screen, Einstieg aus 4 Stellen, gefiltert |
| Q20 | Verlauf v1 | Zeiträume + Datumssprung, Balken, Langzeitniveau, Bänder, Anpassung; Jahresvergleich später |
| Q21 | Persönliche Bänder | „Well above“ spätestens ab +44 % |
| Q22 | WHO-Messung | Cardio-Minuten bzw. Krafttage pro Woche, ohne Pulsverlauf |
| Q23 | e1RM im Verlauf | Top 3 automatisch, austauschbar, gespeichert |
| Q24 | Lanes im Verlauf | Kraft, Cardio, Session Load (mit Bewertungsquote) |
| Q25 | Erweiterungen | Spielraum → Prognose → Bewertungsquote → Coach-Planprüfung → Muskelgruppen → Mitteilung |
| Q26 | Plattformen | iOS und macOS gemeinsam |
| Q27 | Urteilstabelle | siehe unten |
| Q28 | VO₂max-Anzeige | NOOP als Hauptwert, Apple mit Datum darunter |
| Q29 | Cardio-Nachweis | Apple frisch → Herzfrequenz-Effizienz → kein Nachweis; NOOP-Schätzung nie |
| Q30 | VO₂max-Resolver | app-weit, einer |
| Q31 | Trainingsbasierter NOOP-VO₂max | späteres Paket P8, erst nach Validierung als Nachweis |
| Q32 | Mindestbreite persönlicher Bereich | „deutlich höher“ frühestens +15 %, „unter üblich“ frühestens −10 % |
| Q33 | Unbekannte Tage im Vergleich | aus beiden Fenstern entfernen, solange ≥ 5/7 und ≥ ¾ der Basis bekannt; sonst kein Vergleich |
| Q34 | Methode trainingsbasierte VO₂max | ACSM-Gleichungen + %HRR ≙ %VO₂R, Durchschnitt pro Einheit, Steigung flach angenommen und benannt; Höhe erfassen als späterer Ausbau |
| Q35 | Welche Einheiten | Laufen > 8 km/h, Gehen 3–6 km/h, ≥ 20 min, mit Distanz, gemessener Pulsverlauf, 40–85 % HRR |
| Q36 | Anzeige/Speicherung | beim Lesen berechnet, Wochen-Median, Schalter Einstellungen › Experimentell (aus), kein Nachweis |
| Q37 | Validierungsregel | ≥ 8 Wochen-Paare mit Apple (±7 Tage), MAE ≤ 3,5 ml/kg/min, Richtung ≥ 70 %; synthetisch mehrere Werte wiederfinden |

### Q27 – Urteilstabelle (Kraft: e1RM, Cardio: Nachweis nach Q29)

| Band ＼ Anpassung | steigt | unklar | fällt | kein Nachweis |
|---|---|---|---|---|
| **Below** | hält | hält → *detraining* ab 21 Tagen (Kraft) / 14 Tagen (Cardio) | *detraining* | „weniger als üblich“, ab 21/14 Tagen *detraining* |
| **Usual** | *productive* | hält | *unproductive* | „wie üblich“ |
| **Above** | *productive* | hält | *unproductive* | „mehr als üblich“ |
| **Well above** | Erholung gut → *productive*, sonst *overreaching* | Erholung gut → *unproductive*, sonst *overreaching* | *overreaching* | Erholung angespannt → *overreaching*, sonst „deutlich mehr als üblich“ |

Nach einer Hochphase gilt *recovering* statt *detraining*. Der Low-Load-Schutz deckelt auf „Above“.

### Abgeleitete Festlegungen
- **Herzfrequenz-Effizienz:** Die Hauptsportart ist die häufigste Ausdauersportart mit Distanz im
  8-Wochen-Fenster. Verglichen wird nur exakt dasselbe Sport-Label. Nötig sind ≥ 4 Einheiten und
  dieselbe Theil–Sen-Übereinstimmungsregel wie beim e1RM, plus eine Mindeständerung von 3 % über den
  Zeitraum (NOOPs eigene Wahl, im Screen so benannt).
- **Fitness Age** bleibt bei Nes mit Aktivitätsindex (dort so definiert).
- Coach-Tool und Mitteilung erscheinen nur mit eingeschaltetem Coach.
- Jede Entscheidung bekommt einen Eintrag in `decisions.md` mit „Analysis migration required“.

---

## 6. Verifikation (jedes Paket)

- `swift test` in `Packages/StrandAnalytics` bzw. `Packages/WhoopStore`.
- `xcodegen generate` + `xcodebuild` für **Strand** (macOS) und **NOOPiOS**. Für iOS muss vorher
  `Vendor/Nomic` im Worktree verlinkt sein.
- Nachberechnen und Verlauf am echten Datensatz prüfen (iPhone-DB-Pull): Laufzeit über 10 Jahre,
  Speicherzuwachs, Gleichheitstest P3.
- `doc_comment_lint` beachten; Build-Änderungen an `Localizable.xcstrings` vor Commits zurücksetzen,
  neue Strings per Xcode-Build.

## 7. Risiken

| Risiko | Gegenmaßnahme |
|---|---|
| Nachberechnen über Jahre bremst den Start | niedrige Priorität, Portionen, neueste zuerst, fortsetzbar |
| Ledger und On-Read laufen auseinander | Gleichheitstest in P3; Fingerprint mit Datenrevision |
| Neue Bänder und Urteile ändern gewohnte Anzeigen | Release Note; Methodenerklärung im Screen |
| Lückenhafte alte Apple-HR sieht aus wie wenig Training | Abdeckung pro Periode, schraffierte Lücken |
| Herzfrequenz-Effizienz verrauscht (Hitze, Gelände) | Mindeständerung 3 %, gleiche Sportart, Theil–Sen-Übereinstimmung, sonst kein Nachweis |

---

## 8. Phase 2 (2026-11-28): Rat statt Rückblick

Beschlossen in fünf Grilling-Runden am 2026-11-28 (43 Fragen, Q1 bis Q43). Leitfrage: Wie sagt die
Trainingsbelastung jedem Menschen morgens in einem Satz, was die Woche verlangt hat, ob es für das eigene Ziel
genug war und was heute sinnvoll ist? Für schwere wie leichte Menschen, Einsteiger wie Trainierte, mit und
ohne Coach, mit und ohne Ernährungslog.

### 8.1 Befunde im Code

| # | Art | Befund |
|---|---|---|
| 1 | Fehler | Deutlich über üblich mit unklarem Leistungsnachweis bei guter Erholung hieß „unproduktiv“. Beim Gehen ist der Nachweis fast immer unklar. **Behoben in Schritt 1.** |
| 2 | Fehler | Unbekannte Erholung (weniger als vier Nächte mit Erholungswerten) zählte in der Zeile „deutlich über üblich“ wie angespannte; die Spalte ohne Nachweis las sie wie „hält“. **Behoben in Schritt 1.** |
| 3 | Lücke | Die Trainingsbelastung liest kein Ziel, keinen Ernährungsplan, kein Wochenziel. |
| 4 | Doppelt | Das Effort-Ziel auf Today kommt allein aus Charge (`CoupledView.optimalStrainRange`, Kotlin-Kopie in `CoupledLogic.kt`) und kennt die Woche nicht. Der Coach hat in seinen Anweisungen eine eigene Regel vom Readiness-Urteil zur Vorgabe, die Vorschlagsknöpfe (`CoachSuggestions`) eigene Charge-Grenzen. Drei Regeln für eine Aussage. |
| 5 | Lücke | Cardio-Nachweis nur aus frischem Apple-VO₂max oder Schlägen pro Kilometer in der häufigsten Sportart; erkannte Gehrunden ohne GPS haben keinen. |
| 6 | Lücke | Übungen mit Körpergewicht haben keine geschätzte Maximalkraft und fallen aus dem Kraftnachweis. |
| 7 | Lücke | Bewertungen der Härte fließen nur in Session Load und den Zyklusvergleich. Bei erkannten Einheiten kommt die Bewertungsmitteilung vermutlich zu spät (Fenster 30 Minuten plus 15 Minuten Kulanz), auf echten Daten fehlen Bewertungen fast ganz. |
| 8 | Lücke | Die Pulserholung nach hartem Ende wird je Einheit gemessen, die Trainingsbelastung liest sie nicht. |
| 9 | Lücke | Das Krankheitssignal (`IllnessSignalEngine`) liest weder Urteil noch Spielraum. |
| 10 | Hinweis | Der Kopf von `TrainingLoad.swift` nannte für Cardio noch Edwards. **Behoben in Schritt 1.** |

Auf echten Daten (Kopie vom 2026-11-27, nur gelesen): Die meisten Einheiten sind erkannte Gehrunden ohne
Strecke; der Strap speichert Schritte etwa jede Sekunde, die Schrittfrequenz pro Minute ist also vorhanden; gut
die Hälfte der erkannten Gehrunden endet hart genug für die Pulserholung; GPS-Aufzeichnungen tragen
Kilometerabschnitte mit Zeit und Höhe, sind aber selten.

### 8.2 Grundregeln

1. Fehlt ein Nachweis, ist das kein Misserfolg. „Unbekannt“ wird nie wie „schlecht“ gelesen.
2. Zwei Fragen, getrennt beantwortet: „zu viel?“ gegen das eigene Übliche, „genug?“ gegen das eigene Ziel oder
   die WHO-Empfehlung. Nie eine gemeinsame Zahl.
3. Eine Quelle für den Morgen im Kern. Today, Effort-Ziel, Trainingstab, Coach und Mitteilung zeigen nur sie.
4. Intensität am eigenen Herz: Anteil der Spanne zwischen Ruhe- und Maximalpuls. Wo der Puls nichts aussagt,
   zählen Dauer und Bewertung, offen benannt.
5. Alltagseinheiten (Minuten, Sätze, Tage); Belastungspunkte bleiben in der Tiefe.
6. Fehlende Daten machen den Rat nie mutiger und aus einem normalen Tag keine Pause.

### 8.3 Bausteine

**A Ehrliches Urteil.** Tabelle korrigiert (Schritt 1). Neue Wörter: Produktiv „Bringt Fortschritt“, Erhaltend
„Hält dein Niveau“, Unproduktiv „Kein Fortschritt sichtbar“, Überlastend „Auf Dauer zu viel“, Abbauend „Form
lässt nach“, Erholend „Erholungsphase“, dazu ein Satz je Ziel („Trägt dein Abnehmen“). Erfolg je Ziel:

| Ziel | Cardio gilt als Erfolg | Kraft gilt als Erfolg | „Genug“ |
|---|---|---|---|
| Abnehmen | Zielminuten in mindestens drei der letzten vier Wochen, Erholung nicht angespannt | Maximalkraft höchstens 5 % unter dem Stand von vor sechs Wochen | 250 bis 300 Minuten, zwei Krafttage |
| Zunehmen, Muskelaufbau | WHO-Minimum gehalten | Maximalkraft steigt | 150 Minuten, zwei bis drei Krafttage |
| Halten | Leistung wie bisher | wie bisher | WHO |
| Ausdauer, Laufen, Fitness | VO₂max, Puls bei gleicher Belastung oder Pulserholung besser | wie bisher | Wochenziel des Ziels |
| Kraft, harte Sätze | WHO-Minimum gehalten | Maximalkraft, bei Körpergewicht Wiederholungen | Zielsätze oder Zielminuten |
| Regelmäßigkeit, Aktivität | Einheiten, Minuten oder aktive Tage gegen das Ziel | | das Ziel |
| nur Beweggrund oder kein Ziel | WHO-Minuten, Ruhepuls als Hintergrund | wie bisher | WHO |

Das Ziel kommt automatisch aus Ernährungsplan und Gewichtsziel, Trainingsziele gelten für ihre Spur; ein
Schwerpunkt (Abnehmen, Fitness, Kraft, Gesundheit) ist wählbar. Gewicht ist nie Cardio-Nachweis. Bewertungen
heben ein unklares Urteil auf „Hält dein Niveau“ (mindestens vier vergleichbare bewertete Einheiten, über sechs
Wochen mindestens ein Punkt leichter), nie allein auf Fortschritt. Ein neues Ziel bekommt zwei Wochen nur eine
Beschreibung. Hinweis „Pensum oder Defizit prüfen“ bei mehr als 5 % Kraftverlust, mehr als 1 % Gewichtsverlust
pro Woche und angespannter Erholung, nie als medizinische Aussage.

**B Nie leer.** „Genug?“ ab dem ersten Tag nach WHO (150 bis 300 Minuten moderat oder 75 bis 150 hoch, hohe
doppelt, zwei Krafttage; moderat 40 bis 59 % der Pulsspanne, hoch ab 60 %), je Ziel angehoben, WHO als
Untergrenze. Alltagsminuten über 40 % außerhalb von Einheiten zählen schon jetzt, nur mit Schritten im selben
Zeitraum; Effort bleibt dabei unverändert, der zweite Effort-Schritt übernimmt später dieselbe Minutenregel.
Der Zielwert erscheint unter „Deine Woche“, ein eigenes Wochenziel geht vor. Profileinstellung „Mein Puls zeigt
meine Belastung nicht richtig“ (Standard aus, nennt nie ein Medikament). Einheiten ohne Puls erscheinen als
„ohne Puls“ und zählen mit Bewertung ab 4 als moderat. Randfälle: unter 18 kein Erwachsenenziel, ab 65 Hinweis
auf Gleichgewicht und Kraft, Schwimmen nach Dauer und Bewertung, Schwangerschaft auf der Erklärseite benannt,
Rollstuhl vorerst über Pulsminuten.

**C Rat am Morgen.** Vier Lagen: Gas geben, Normal, Locker, Schonen (Push, Steady, Easy, Rest), mit Grund,
Angeboten und Effort-Ziel. Die erste Regel, die greift, entscheidet: (1) Krankheitssignal oder Zielpause wegen
Krankheit oder Schmerz: Schonen; (2) angespannte Erholung bei einer Spur deutlich über üblich: Schonen; (3)
Charge unter 34: Locker; (4) eine Spur deutlich über üblich: Locker für diese Spur; (5) Plan für heute, bei
Charge 34 bis 66 kürzer oder lockerer; (6) Woche hinter dem Ziel bei Charge ab 67, Erholung nicht angespannt:
Gas geben; (7) sonst Normal. Das Effort-Ziel bleibt das Band aus Charge, gedeckelt durch Regel 1 bis 4. Der Rat
steht fest, sobald Charge da ist („wartet auf die Nacht“ davor, „ohne Nacht“ ohne Messung, dann nie Gas geben),
nach einer Einheit „Erledigt“ mit Restspielraum. Mitteilung nur auf Wunsch. „Trotzdem trainieren“ geht immer.

**D Angebote.** Spielraum in Minuten der eigenen typischen Einheit (Median der Belastung pro Minute dieser
Sportart) und harten Sätzen für Muskelgruppen mit Luft; abgerundet auf 5 Minuten, keines unter 10, Startangebot
30 Minuten zügiges Gehen. „Was wäre wenn“ zeigt die Woche danach. Die nächste harte Einheit lässt sich auf Tippen
verschieben.

**E Bessere Nachweise.** Leiter: frischer Apple-VO₂max, Puls bei gleicher Schrittfrequenz (Schritt 4),
Pulserholung im Verlauf (Schritt 4), Puls bei gleichem Tempo aus GPS (später), Schläge pro Kilometer, Bewertung
bei gleicher Belastung (schwach). Ruhepuls nur Hintergrund. Prüfregel, vorher im Code festgelegt: Ein
künstlicher Test erkennt mehrere eingebaute Veränderungen; über mindestens acht Wochenvergleiche zeigt der Wert
in mindestens 70 % der Fälle in dieselbe Richtung wie ein unabhängiger Wert (Apple-VO₂max, GPS-Tempo-Puls oder
Ruhepuls), beim Owner und bei einem Tester. Bis dahin nur im Labor. Gewichtsverlust senkt den Puls bei gleicher
Belastung; das heißt „Alltagsfitness“, nicht VO₂max.

**F Coach.** Die App entscheidet, der Coach erklärt und plant. Effort-Ziel, Coach-Anweisungen und
Vorschlagsknöpfe lesen den Rat; das Readiness-Urteil bleibt seine Grundlage. Ist der Morgenbrief an, beginnt er
mit dem Rat, eine eigene Mitteilung entfällt. Geplante Einheit (vom Coach oder aus der Routine) und Angebote
stehen in einer Liste. Widerspricht der Plan, gewinnt der Rat; Tauschen oder Kürzen auf Tippen. Coach-Vorschläge
gegen den Rat werden markiert, nicht gesperrt. Ohne Schlüssel funktioniert alles außer Gespräch, geschriebenem
Brief und erstellten Wochenplänen.

**G Ernährung.** Ernährung erklärt das Urteil, entscheidet es nicht („gegessen über Plan“ statt „Cardio bringt
nichts“). Eine Sicherheitsregel: vollständige Tage mehr als 500 kcal unter Plan oder unter 1.200 kcal bei hoch
belasteter Woche: kein Gas geben, ruhiger Hinweis, nie Lob für wenig Essen. Food-Seite und Trainingsbelastung
lesen eine Kraftrechnung über sechs Wochen (heute rechnet `DietAdvice` über vier). Protein unter 80 % des Ziels
erscheint als möglicher Grund für sinkende Kraft. Nur vollständig markierte Tage zählen. Ohne Log kein
Unterschied, keine Aufforderung. Der Coach plant weiter keine Ernährung.

### 8.4 Entscheidungen

| Q | Entscheidung |
|---|---|
| Q1 | Tabellenkorrektur vorab mit den Review-Korrekturen der Energie- und Gewichtsseite |
| Q2 | Alltagssätze statt Fachwörter, dazu ein Satz je Ziel |
| Q3 | Ziel automatisch aus Plan und Gewichtsziel, Schwerpunkt wählbar |
| Q4 | Vier Lagen am Morgen |
| Q5 | Rat auf Today und oben im Trainingstab aus einer Quelle, dazu im Coach |
| Q6 | „Genug“ je Ziel, WHO als Untergrenze |
| Q7 | Profileinstellung für Puls, der die Belastung nicht zeigt |
| Q8 | Einheiten ohne Puls mit Bewertung ab 4 als moderat, markiert |
| Q9 | Mehrere Ziele für eine Spur: Schwerpunkt, sonst nächstes Zieldatum |
| Q10 | Kraft im Defizit gehalten bis 5 % Rückgang in sechs Wochen |
| Q11 | Bewertungen als Zünglein, nie allein Fortschritt |
| Q12 | Erkannte Einheiten: Bewertung bis drei Stunden nach dem Ende, sonst im Morgenrat, höchstens einmal |
| Q13 | Körpergewichtsübungen zählen über die Wiederholungen |
| Q14 | Effort-Ziel folgt dem Rat |
| Q15 | Rat fest für den Tag, nach einer Einheit „Erledigt“ |
| Q16 | Morgenmitteilung nur auf Wunsch |
| Q17 | Verschieben im Plan nur auf Tippen |
| Q18 | „Gas geben“ nur bei Charge ab 67, Erholung nicht angespannt, Woche hinter dem Ziel |
| Q19 | Zuerst Schrittfrequenz-Puls und Pulserholung, GPS-Tempo später |
| Q20 | Alltagsminuten für „genug“ jetzt, nur mit Schritten, Effort unverändert |
| Q21 | Randfälle wie in 8.3 B |
| Q22 | Regelreihenfolge wie in 8.3 C |
| Q23 | Die App entscheidet, der Coach erklärt |
| Q24 | Effort-Ziel, Coach-Anweisungen und Vorschlagsknöpfe lesen den Rat |
| Q25 | Eine Morgenmitteilung; mit Brief beginnt er mit dem Rat |
| Q26 | Geplante Einheit und Angebote in einer Liste |
| Q27 | Bei Widerspruch gewinnt der Rat |
| Q28 | Coach-Vorschläge gegen den Rat markiert, nicht gesperrt |
| Q29 | Ohne Schlüssel alles außer Gespräch, Brief und Wochenplänen |
| Q30 | Abnahme: eine Woche alt und neu nebeneinander auf dem iPhone des Owners, ein Tester ohne Coach auf Android |
| Q31 | Fünf Schritte (8.5), ab Schritt 2 ein eigener Zweig |
| Q32 | Namen der Lagen wie in 8.3 C |
| Q33 | „Genug“ erscheint unter „Deine Woche“, eigenes Wochenziel geht vor |
| Q34 | Gebaut in der echten App, iPhone zuerst, Android am Ende im Vergleich |
| Q35 | Prüfregel für neue Nachweise wie in 8.3 E |
| Q36 | Dieses Kapitel; je Schritt ein Eintrag in `decisions.md` |
| Q37 | Ernährung erklärt, entscheidet nicht |
| Q38 | Sicherheitsregel bei deutlich zu wenig Essen |
| Q39 | Eine Kraftrechnung über sechs Wochen für Food-Seite und Trainingsbelastung |
| Q40 | Protein unter 80 % als möglicher Grund für sinkende Kraft |
| Q41 | Nur vollständig markierte Tage |
| Q42 | Ohne Ernährungslog kein Unterschied, keine Aufforderung |
| Q43 | Der Coach plant keine Ernährung, nennt aber die Hinweise |

### 8.5 Reihenfolge

1. **Tabellenkorrektur** (Befund 1, 2, 10). Umgesetzt 2026-11-28. Analysis migration required: no.
2. **Urteil nach Ziel:** neue Wörter, Schwerpunkt, „genug?“ mit Alltagsminuten und „Deine Woche“,
   Körpergewichtsübungen, Bewertungsabfrage für erkannte Einheiten, Krankheitssignal, Ernährung als Erklärung mit
   einer Kraftrechnung. Eigener Zweig. Analysis migration required: yes (AI-39, die Alltagsminuten als vier
   neue Tagesreihen). Gebaut 2026-11-28.
3. **Rat am Morgen:** eine Kette für Effort-Ziel, Coach und Vorschlagsknöpfe, Angebote, Plan anpassen,
   Mitteilung, Sicherheitsregel beim Essen; Today liest das Effort-Ziel auf beiden Plattformen aus dem Kern, die
   Kotlin-Kopie bleibt nur als Rückfall, bis der Rat geladen ist. Analysis migration
   required: no. Gebaut 2026-11-28.
4. **Messinstrumente im Labor:** Puls bei gleicher Schrittfrequenz, Pulserholung, mit Prüfregel. Analysis
   migration required: no (Labor, Standard aus). Gebaut 2026-11-28.
5. **Später:** Puls bei gleichem Tempo aus GPS (gebaut 2026-11-28 als drittes Labor-Instrument); der zweite
   Effort-Schritt übernimmt die Minutenregel (offen, eigenes Projekt). Analysis migration required: yes.

Abnahme vor dem Release (Q30): kein „unproduktiv“ wegen fehlendem Nachweis, kein Widerspruch zwischen Ring,
Rat und Coach, auf jeder Karte eine Aussage.

### 8.6 Offen zu prüfen

- Welche Zelle der Urteilstabelle auf den echten Daten greift (braucht die Rechnung der App auf der Kopie).
- Warum die Bewertungsmitteilung bei erkannten Gehrunden nicht kommt (Erkennungszeit gegen das Fenster).
- Ob 5 % in sechs Wochen die richtige Grenze für „Kraft gehalten“ ist (Studien zu Krafttraining im Defizit).
- Ob die WHO-Minuten aus dem Strap nahe an den Trainingsminuten der Apple Watch liegen (eine Woche nebeneinander).

### 8.7 Nicht tun

Keine gemeinsame Zahl für Kraft und Cardio. Gewicht nie als Nachweis. Kein Körperfett von Waagen. Keine
medizinischen Aussagen. NOOPs eigener VO₂max bleibt kein Nachweis. Nichts sperren, nichts mahnen. Ernährung
entscheidet den Rat nie, außer der einen Sicherheitsregel. Keine Kotlin-Zwillinge.

---

## 9. Phase 3 (2026-11-30): Training als Aushängeschild

Beschlossen in einer Grilling-Sitzung am 2026-11-30 (66 Fragen, hier Q1 bis Q66 dieser Phase, nicht zu
verwechseln mit §5 und §8). Grundlage waren Recherchen zu Lastmodellen, Kraft- und Laufprogrammen, Fitness-Scores,
persönlichen Zusammenhängen, Psychologie, Zyklus und Konkurrenz (WHOOP, Garmin, Apple, Oura, Polar,
Strava, TrainingPeaks, Hevy, Fitbod, RP, Runna, COROS), dazu Bestandsaufnahmen im Code. Zitate stehen in den
Unterabschnitten nur, wo sie eine Zahl tragen; vor jeder Anzeige in der App wird die Quelle erneut geprüft.

Leitidee: zwei getrennte Spuren (Kraft, Ausdauer), ein Plan statt zwei, ehrliche Aussagen statt schöner Zahlen,
jede Änderung mit Begründung. Wofür andere eine Zahl zeigen, zeigt Forge, was sie bedeutet und wie sicher sie ist.

### 9.1 Befunde, die diese Phase auslösen

| # | Art | Befund |
|---|---|---|
| 1 | Doppelt | Zwei Planer, die sich nicht kennen: Der Coach plant Tage mit Absicht (`PlanProposal`) und schreibt Kraftroutinen nur zu Hevy; NOOP-Programme (`TrainingProgram`, `PlanBuilder`) kann er weder lesen noch entwerfen. Der Diätplan liest Trainingstage nur aus den Coach-Tagen (`DietTrainingPlan`). |
| 2 | Lücke | Der Rat am Morgen liest den geplanten Plan, die Progression liest den Rat nie. Krankheit pausiert keinen Block. |
| 3 | Doppelt | Fünf VO₂max-Lesarten (`vo2max_est` als Überschrift, `HealthspanVO2`, `JurcaFitness`, `ExerciseVO2max`, Apple) und vier Alter (Fitness-, Körper-, AgeLess-, Rhythmus-Alter). Die Cardio-Seite zeigt eine Schätzung, die AgeLess ablehnt. |
| 4 | Doppelt | Vier Signifikanz-Regeln (EffectRanker BH q 0,10; Coach-Analyse Bonferroni; „Was korreliert“ und Vergleich feste r-Grenzen). Keine speichert Ergebnisse. |
| 5 | Fehler | Die Zyklusphase des Coaches (`AICoach.cyclePhaseNights`) verwirft wegen falscher Grenzen jede Nacht; der Coach sieht nie eine Phase. |
| 6 | Doppelt | Fünf Stellen berechnen die Zyklusphase; Momentum nennt an Periodentagen eine andere Phase als die Zyklusseite; Android hat einen Kotlin-Rückfall (`CyclePhaseEngine.kt`) mit anderer Methode; drei Sichtbarkeitsregeln. |
| 7 | Lücke | Krankheitssignal, Charge und Rat kennen den Zyklus nicht: Temperatur und Ruhepuls der zweiten Zyklushälfte können wie ein Infekt aussehen. |
| 8 | Lücke | Nur 6 Kraftvorlagen, A/B-Wechsel nicht darstellbar; Tausch ohne Vorschlag; 54 von 1.324 Übungen mit geprüfter Anatomie; kein Kraftziel; Blockbericht ohne Kraftnachweis. |
| 9 | Lücke | Laufen: keine Tempozonen, keine Prognose, kein Laufkalender, Phasen-Workouts ohne Ziele; Android schreibt keine Splits und hat weder Phasen-Workouts noch Pacer. |
| 10 | Lücke | Ruhezeiten für Mitteilungen sind aus und fest 22 bis 7 Uhr, nicht an das gemessene Schlaffenster gekoppelt. |

### 9.2 Grundregeln (zusätzlich zu §8.2)

1. Eine Quelle je Tatsache: ein Plan, eine VO₂max, ein Alter, eine Zyklusphase, eine Signifikanz-Regel.
2. Unbekannt ist nie schlecht; jede Aussage nennt, wie sicher sie ist, und wird zurückgenommen, wenn sie nicht mehr hält.
3. Vergleich mit sich selbst vor Vergleich mit anderen. Eine Bevölkerungsnorm nur, wo sie gemessen und belegt ist.
4. Anbieten statt befehlen. Still ändert das System nur, was der Plan selbst angekündigt hat (die gewählte
   Progressionsregel); alles andere ist ein Vorschlag mit einem Satz Grund und Rückgängig.
5. Kein Rot für Versäumnisse, kein Zählen verpasster Einheiten, keine verlierbaren Serien. Die Rückkehr wird
   belohnt.
6. Sicherheitsgrenzen sind nicht verhandelbar, auch bei dringenden Zielen.
7. Keine Behauptung, die App verhindere Verletzungen, verbessere Ergebnisse durch HRV-Steuerung, messe
   VO₂max oder liefere den optimalen Plan.

### 9.3 Pakete

**Paket 0, Aufräumen (Voraussetzung).** Eine VO₂max: gemessen (Labor, sonst Apple Watch mit dem Hinweis, dass
sie eher niedrig liest); die Schätzung aus Ruhepuls und Taille nur noch im Labor (Q31). Fitness- und Körper-Alter
gehen im Fitness-Profil auf, AgeLess ist das eine Alter, Rhythmus-Alter bleibt Labor (Q32). Eine Signifikanz-Regel
im Kern für Insights, Vergleich, „Was korreliert“, Coach (Q53). Zyklus: eine Phase (Periode zuerst, dann
gemessene Verschiebung, dann Engine) für Momentum, Dashboards, Widget und Coach; Kotlin-Rückfall entfernt, ohne
Phase „nicht verfügbar“; eine Sichtbarkeitsregel (weiblich, oder nicht-binär mit weiblichen Formeln, Tracking an)
(Q54, Q59).

**Paket 1, Trainingsbelastung in einem Blick (Q1 bis Q13, Q43, Q43b).**
- Oben die Woche als Kalender: je Tag zwei schmale Bänder, Kraft in Türkis, Ausdauer in Herz-Pink (Q2), dahinter
  die Zone „üblich“, dazu ein Ring „genug“ gegen das Ziel, sonst WHO, offen benannt (Q3). Dieselbe Woche wie die
  Wochenleiste im Trainingstab, aus einer Quelle.
- Darunter ein Satz „heute noch“ aus dem Spielraum, in Minuten und Sätzen; dann drei Ebenen: Jetzt, Wirkung, Methode.
- Gehen: Der Puls in der eigenen Spanne entscheidet, ob Gehen Training ist (ab etwa 40 % der Spanne zur Ausdauerlast);
  Schrittfrequenz nur ohne Puls, als geschätzt markiert. Die Minuten zählen immer für „genug“. Gewicht wirkt im
  Energieverbrauch und in der Gelenkbelastung des Laufplaners, nicht als eigener Lastfaktor (Q43, Q43b).
- Kein Urteil vor dem eigenen Üblichen: „Ich lerne dich kennen, Tag n von 28“ (Q10).
- Phasen (Aufbau, Spitze, ruhige Woche) nur beschreibend; Rat zum Verringern nur bei einem Zieltermin (Q7).
- „Wirkt es?“: Urteil erst bei zwei übereinstimmenden Markern über mindestens vier Wochen, sonst „braucht noch
  etwa n Wochen“; Ausdauer beim Gehen bleibt vorerst unklar (Q9). Formkurve Kraft aus geschätzter Maximalkraft.
- Kraft „genug“: harte Sätze je Muskelgruppe und Woche, indirekte zählen halb; Körperkarte „kürzlich trainiert“
  ohne Erholungsprozent (Q8).
- Muskelkater-Abfrage am nächsten Tag (abschaltbar, an) (Q11); Härte nach erkannten Einheiten in drei Stufen,
  beim Krafttraining bleibt RPE (Q12). Keine feste Steigerungsgrenze, nur „ungewöhnlich viel für dich“ (Q13).

**Paket 2, ein Plan: Kraftplaner (Q14 bis Q29, Q45, Q46, Q61 bis Q63).**
- Baukasten vollständig ohne Coach; der Coach liest und entwirft NOOP-Pläne, seine Entwürfe werden im Baukasten
  bestätigt; seine Tagesvorschläge werden Teil desselben Plans; der Diätplan liest dessen Trainingstage; Hevy ist
  ein Export (Q14, Q19). Ort: die bestehende Planseite im Trainingstab (Q15).
- Erfahrungsstufe einmal gefragt, aus Daten nachjustiert (Q16).
- Progression: Anfänger Steigerung je Einheit, nach zwei verfehlten Einheiten doppelte Progression;
  Fortgeschrittene doppelte Progression mit über den Block sinkendem RIR; Profis RPE und Maximalkraft. Entlastung
  nur bei Bedarf (zwei Einheiten mit Leistungsabfall oder zwei Wochen RPE plus 1 bei gleichem Gewicht): 40 bis 50 %
  weniger Sätze für eine Woche, nie Pause. Jede Gewichtsänderung trägt ihren Grund (Q20).
- Volumen: harte Sätze je Muskel und Woche, Anfänger 6 bis 10, Fortgeschrittene 10 bis 16, Profis 12 bis 20 für
  Schwerpunkte; Obergrenze nach Zeit je Einheit (Q21).
- Aussehen: drei Wege zum Start (Fragebogen, Vorlagen, frei); Wochenraster, Block mit Entlastung, Balken je Muskel
  gegen das Ziel, Körperkarte, Übungskarten mit Bild, Zielsatz und „letztes Mal“ (Q22). Etwa 12 Vorlagen mit A/B-
  Wechsel und Quellenangabe, darunter Minimum 2 × 30 Minuten, Zuhause, ab 60 (Q23).
- Rückmeldung: Muskelkater (Q11) und „Gelenk tut weh“ je Übung mit Tauschvorschlag; keine Pump-Abfrage (Q24).
  Tausch nach Bewegungsmuster und Muskel; geprüfte Anatomie zuerst für die häufigsten 200 Übungen (Q25).
- Kraftziele (geschätzte Maximalkraft, Wiederholungen bei Gewicht) mit Blockausrichtung und ehrlicher Prognose (Q26).
- Blockbericht: Maximalkraft vorher und nachher je Hauptübung, Sätze je Muskel, Treue, ehrliches „unklar“, Vorschlag
  für den nächsten Block (Q27).
- Krankheit pausiert den Block, Wiedereinstiegswoche mit etwa 60 % der Sätze (Q28).
- Morgen-Rat ändert die heutige Einheit nur als Angebot (Q18). Training außerhalb des Plans wird erkannt und
  angerechnet (ersetzt oder zusätzlich, Rückfrage nur wenn unklar) (Q62). „Heute auslassen“ fragt den Grund und
  reagiert darauf (Muskelkater: Muskelgruppe später; erschöpft: locker; keine Zeit: Kurzversion; krank: Pause);
  häufige Auslassungen führen zu einem Anpassungsvorschlag, nie zu Mahnungen (Q63).
- Zwei geführte Abläufe: Erstellen (Ziel, Dringlichkeit, Stufe, Tage und Zeit, Ausrüstung, Vorschlag, Feinschliff,
  Wenn-dann-Plan, Start) und Erarbeiten (Wochenrückblick in zwei Sätzen, Blockbericht mit weitermachen, anpassen
  oder neues Ziel; erreichte Ziele mit Feier und Zielleiter) (Q46). Dringlichkeit je Ziel: langfristig oder mit
  Datum und wichtig; sie bestimmt Ton, Tempo und Nachhaken, nicht die Sicherheitsgrenzen (Q61).
- Motivation: echte Fortschritte feiern, keine Serien, kein Mahnen (Q17).
- Android im laufenden Training gleichgezogen: Tausch, Supersätze, Drop- und Rest-Pause-Sätze, Aufwärmen, Werte
  übernehmen (Q29).

**Paket 3, Laufplaner (Q35 bis Q42).**
- Anker aus eigenen Daten: Wettkampf oder Test der letzten 8 Wochen, sonst beste anhaltende GPS-Leistung, sonst
  gemessene VO₂max; verfällt langsam nach 6 Wochen ohne harte Leistung; ohne Anker nur nach Puls und Gefühl.
  Lockere Läufe als Pulsobergrenze (Q35).
- Die Pulszonen der App bleiben die eine Quelle; neu sind Tempozonen aus dem Anker (Q36).
- Stufen: Einsteiger Gehen und Laufen im Wechsel an drei Tagen, Stufe weiter nur nach zwei leichten Einheiten ohne
  Schmerz, keine Intervalle in den ersten 8 Wochen; Freizeit mindestens 80 % locker, ein bis zwei harte Einheiten;
  Ambitioniert bis 7 Tage, Phasen auf einen Wettkampf, zwei Wochen Verringern vorher (Q37).
- Schutzregeln: kein Lauf über 110 % des längsten Laufs der letzten 30 Tage; Woche plus etwa 10 %, nie über 20 %;
  jede 4. Woche leichter, Einsteiger jede 3.; immer als Begründung, nie als Verletzungsversprechen (Q38).
- Anpassung: harte Einheit als locker angeboten bei zwei Warnzeichen; verpasster lockerer Lauf entfällt,
  Schlüssellauf rückt binnen 48 h nach; über 7 Tage Pause Woche wiederholen, über 14 Tage zwei Wochen zurück;
  Tempi nur nach neuem Anker schneller; selbst verschieben immer möglich (Q39).
- Prognosen 5 km bis Halbmarathon mit Spanne, Marathon mit Umfangskorrektur und Hinweis; ohne Anker keine (Q40).
- Workout-Baukasten: Ziel je Phase (Tempo, Zone, Puls), Wiederholungsblöcke, Sprache und Strap-Vibration beim
  Wechsel, auch auf Android (Q41). Android schreibt Splits und Zeitleiste, bekommt Phasen und Pacer (Q42).

**Paket 4, Fitness-Profil (Q30, Q33, Q34).** Vier Dimensionen mit eigenem Vergleich und eigener Sicherheit:
Ausdauer (Bevölkerungsvergleich nur bei gemessener VO₂max), Kraft (nur gegen die eigene Geschichte),
Alltagsbewegung (Schritte und Minuten gegen altersgerechte Spannen), Körper optional (Taille zu Größe). Überschrift
„n von 4 im grünen Bereich“, keine Gewichte, keine Gesamtzahl. Ort: AgeLess-Seite „Deine Fitness“ und eine
Today-Kachel. Freiwillige Tests alle sechs bis acht Wochen: 6-Minuten-Gehtest, Aufstehtest, Liegestütze, nur gegen
sich selbst verglichen.

**Paket 5, „Was wirkt bei dir“ (Q50 bis Q52).** Täglich im Kern gerechnet und gespeichert, ohne Abfrage. Leistung
gegen den eigenen Trend (Maximalkraft gegen den Verlauf der Übung ohne die Einheit selbst; Puls bei gleichem Tempo
gegen 56 Tage), nur Faktoren von vor der Einheit, Krankheit und Entlastung ausgeschlossen, Schrumpfen zur
Studienlage wie `DoseResponseEngine`. Erste Paare: Alkohol am Vorabend und Erholung; Schlaf und Puls bei gleichem
Tempo; drei Tage Schlafschuld und Maximalkraft; Koffein und Wiederholungen bei gleichem Gewicht; Kohlenhydrate und
Durchhalten bei langen Einheiten; Schlaf und empfundene Härte. Protein als „wirkt über Wochen“ im Blockbericht.
Erster Eindruck ab etwa 20 Einheiten (mindestens 8 je Seite) mit Spanne; „bei dir deutlich“ ab etwa 40, wenn die
Spanne nach Mehrfachtest-Korrektur die Null ausschließt und vier Wochen hält; Rücknahme, wenn es nicht mehr hält.
Spätes Training und Schlaf nur als persönliche Beobachtung (Q66).

**Paket 6, Zyklus richtig verbunden (Q55 bis Q58, Q60).** Zyklusphase zum Cloud-Coach nur mit eigener,
ausdrücklicher Einwilligung, standardmäßig aus. Krankheitssignal: in erkannter oder eingetragener zweiter
Zyklushälfte eine Stufe herunter mit „wahrscheinlich dein Zyklus“, nur wenn allein Temperatur und Ruhepuls
anschlagen; nie bei HRV und Atmung zusätzlich, nie ab Fieber-Größe (etwa 0,8 °C über normal); Android-Berechnung
in den Kern. Charge erklärt die zweite Zyklushälfte (Ausgleich der Grundlinie später im Labor). Profilangabe
„hormonelle Verhütung, Wechseljahre oder unregelmäßig“ schaltet die Phasen-Logik ab; nie ein angenommener
28-Tage-Zyklus. Energieplan: nur ein Hunger-Hinweis, keine Zahlenänderung. Kraft, Planer, Schlafbedarf, AgeLess
und Kalorienzahlen hängen nicht vom Zyklus ab.

**Paket 7, Rhythmus und Mitteilungen (Q64, Q65).** Beim Erstellen einmal gefragt: „nur das Nötigste“, „normal“
oder „bleib dran“ (bei dringenden Zielen vorausgewählt); jede Art einzeln abschaltbar; höchstens drei
Trainings-Mitteilungen am Tag; nach einer ignorierten eine zweite mit kleinerem Angebot, dann Ruhe. Alles richtet
sich nach dem gemessenen Schlaffenster: in den letzten zwei Stunden davor keine Trainingsaufforderung und keine
Essenserinnerung (die eine Sicherheitsregel als „morgen früh“), offene Wochenziele wandern in den Plan für morgen.
Ruhezeiten standardmäßig an das Schlaffenster gekoppelt, eigene Zeiten möglich.

**Quer durch alles (Q44, Q47 bis Q49).** Verbindungen: Morgen-Rat und Einheit, Krankheit und Block, Diät und Plan,
Zyklus nur als Hinweis, AgeLess-Hebel zur Minimum-Vorlage, Wochenbericht mit Trainingsabschnitt, Momentum mit
Bestleistungen und Planfortschritt, Today, Widget und Sperrbildschirm mit der heutigen Einheit, Watch mit dem
nächsten Zielsatz und der nächsten Laufphase, Diät hält das Volumen, relative Kraft nur gegen sich selbst,
Zielleiter. Zwei Modi, Einfach (vorausgewählt für Einsteiger und Geher) und Ausführlich, mit „Mehr Details“ je
Karte; nach etwa vier Wochen einmal das Angebot, nie automatischer Wechsel; beide lesen dieselben Daten.
Texte nach §9.2: anbieten, ein Grund, mehr auf Tipp, Einsteiger mit offenen Zielen, Fortgeschrittene mit harten,
Wenn-dann-Pläne am Ende der Erstellung.

### 9.4 Rezept, Releases und Bauweise

Gilt in der Fassung von 9.7 (Q77): Release A „zum Lieben“, B Fortgeschrittene und Planer-Tiefe, C Fitness-Profil
und „Was wirkt“. Nur die Gehen-Regel der Ausdauerlast braucht in A einen Rezept-Schritt; sie reitet auf AI-39,
solange kein Testbuild mit AI-39 erschienen ist (ein Testbuild zählt als ausgeliefert), sonst AI-40. Phase und
Zyklus-Kontext werden beim Lesen gerechnet, nicht gespeichert. Sätze je Muskel und die Kraft-Formkurve bleiben
beim Lesen abgeleitet (kein Schritt in B). „Was wirkt“ wird in C gespeichert und braucht einen eigenen
`RebuildStep` mit Test plus Neuberechnung je Tag, wenn ein Eingabewert (Tagebuch, Alkohol, Koffein) sich ändert.
**Geändert 2026-12-01:** „Was wirkt“ wird beim Lesen gerechnet, nicht gespeichert (`WhatWorksFeed`, `WhatWorks`).
Seine Eingaben sind schon gespeicherte Tageswerte, Tagebuch-Antworten und Kraftverläufe, keine Rohdaten; so zeigt
eine Tagebuch-Änderung sofort, ohne `RebuildStep` und ohne Rezept-Schritt. Gespeichert wird erst, wenn das Lesen
auf einem Gerät messbar zu langsam ist. Gebaut sind sieben Paare: Alkohol am Vorabend und Charge, drei kurze
Nächte und Kraft, kurze Nacht und empfundene Härte, Koffein und Kraft (die geschätzte Maximalkraft ist Gewicht und
Wiederholungen des besten Satzes, also dieselbe Größe wie „Wiederholungen bei gleichem Gewicht“), Training ab 20 Uhr
und Schlaf (nur Beobachtung, Q66), kurze Nacht und Herzschläge pro Kilometer (Puls beim tatsächlich gelaufenen Tempo,
je Sportart gegen 56 Tage), Kohlenhydrate in den vier Stunden vor einer Einheit ab einer Stunde und deren
Herzschläge pro Kilometer (die Uhrzeit ist die des Eintrags). Leichtere Wochen (unter 60 % der vier Wochen davor)
fallen aus den Kraftpaaren; die gezeigte Zahl schrumpft mit der Pseudo-Anzahl von `DoseResponseEngine` zur Null
(Q75). Jede Prüfung bereinigt die Werte vorher um den eigenen Wochentag und den Vorwert, nur mit den Einheiten bis
zum jeweiligen Prüftag (`WhatWorksFeed.adjusted`). Offen: Protein „wirkt über Wochen“ im Blockbericht.
Jede neue Einstellung kommt im selben Schritt in die `BackupSettings`-Liste.

Bauweise je Paket in Runden: Kern mit Tests (nur das betroffene Paket per `swift test`), Oberfläche iOS und
Android vollständig, dann ein iOS-Build, ein Android-Build, ein Simulator mit Demodaten, alle Seiten in einem
Durchgang, Befunde in einem Zug ändern, wieder ein Build; voller `Tools/local-tests.sh` erst am Paketende, dann
Push. Build-Ordner im Scratchpad, am Ende gelöscht. Android wird am Ende jedes Pakets neben iOS angesehen.

### 9.5 Nicht tun

Keine Gesamtzahl für Fitness, keine Gewichte ohne Beleg, kein Kraftvergleich mit anderen. Keine
Verletzungsversprechen, keine HRV-Steuerung als Leistungsversprechen, keine Prozentangaben zur Muskelerholung,
keine Zyklus-Planung für Kraft. Kein Protein-Effekt über Nacht. Keine stillen großen Planänderungen, kein
automatischer Moduswechsel, keine verlierbaren Serien, keine Aufforderungen kurz vor dem Schlaf. Kein drittes
Lastband für Gehen, keine dritte Wahrheit für Pläne, Phasen oder VO₂max. Keine Kotlin-Zwillinge.

### 9.6 Offen

- Quellen jeder in der App gezeigten Zahl vor dem Bau erneut prüfen (einige Recherchezitate waren unbestätigt,
  darunter die Richtung der Apple-VO₂max-Abweichung, Stutz 2019 und Goom 2019).
- Simulation der Fehlerquote des Statistikmodells bei 20 und 40 Einheiten, bevor Paket 5 gebaut wird. **Erledigt
  2026-12-01** (`Tools/what_works_simulation.py`, 4000 simulierte Personen je Fall, sechs Faktoren je Person, Faktor in
  etwa 40 % der Einheiten, Welch-Test je Paar, Benjamini-Hochberg q 0,10, mindestens 8 Einheiten je Seite): Ohne echten
  Effekt sieht bei 20 wie bei 40 Einheiten etwa 9 % der Personen mindestens einen falschen „deutlichen“ Befund, mit
  der Bedingung „hält vier Wochen“ (deutlich bei 40, 43, 46 und 49 Einheiten) 4,4 %. Ein mittlerer echter Effekt
  (d = 0,5) wird bei 40 Einheiten nur in 19 % gefunden (15 % mit Halten), ein großer (d = 0,8) in etwa der Hälfte.
  Folgen für Paket 5: „bei dir deutlich“ nur mit der Halte-Bedingung; der erste Eindruck ab 20 Einheiten bleibt eine
  Spanne ohne „deutlich“; der Text sagt offen, dass meist „noch unklar“ herauskommt.
- Wörter und Bildsprache werden in der echten App entworfen, nicht als HTML.

### 9.7 Nach der kritischen Prüfung (2026-11-30, Q67 bis Q77)

Drei unabhängige Prüfungen (Wissenschaft und Sicherheit, Architektur, Produkt und Psychologie) haben §9 gelesen
und gegen Code und Studien geprüft. Die folgenden Entscheidungen gehen vor, wo sie §9.3 widersprechen.

- **Q67 Sicherheitsschicht.** Notfall-Weg: Brustschmerz, Schwindel, Herzrasen, Atemnot, Ohnmacht oder eine
  geschwollene schmerzhafte Wade stoppen Rat, Steigerung und Tests und zeigen einen Arzt-Hinweis; „Mir geht es
  nicht gut“ ist jederzeit erreichbar. Kurzer Gesundheits-Check beim Erstellen eines Plans (bekannte Herz-,
  Stoffwechsel- oder Nierenerkrankung, Beschwerden). Zustände Schwangerschaft und Wochenbett (keine Steigerung,
  kein Tempo-Ziel, kein Defizit-Rat, Warnzeichen sichtbar, Wiedereinstieg nach dem Wochenbett mit Hinweis auf
  Freigabe) und unter 18 (keine Ambitioniert-Stufe, keine Maximalkraft-Ziele). Defizit plus viel Training plus
  ausbleibende Periode: keine Feiern, kein Defizit-Rat, behutsamer Hinweis auf Fachleute.
- **Q68 Puls, der nicht stimmt.** Neutrale Frage nach Medikamenten, die den Puls verändern; bei Ja laufen Gehen,
  Zonen und „Gas geben“ über empfundene Härte und Schrittfrequenz. Zusätzlich erkennt die App einen deutlichen
  Abstand zwischen Tages- und Nacht-Ruhepuls. Kein Medikamentenname wird gespeichert oder gezeigt.
- **Q69 Gehen.** Ersetzt die Formulierung in Paket 1: Minuten ab 40 % der Spanne zählen für WHO-Minuten und Last,
  je Minute (die vorhandene Konstante `ActiveMinutes.moderateReserve`), keine Kante je Einheit; darunter „leichte
  Bewegung“, gefeiert, aber keine WHO-Minute. Nur-Schrittfrequenz geht nie in die Bänder. Neu ein **Gehplan** als
  dritter Weg (Minuten, dann zügiger Block, dann Steigung; Fortschritt „gleicher Weg, niedrigerer Puls“ oder
  „längerer Weg, gleiche Mühe“; Laufen nur auf Wunsch; Rad, Schwimmen und Crosstrainer gleichwertig).
- **Q70 Zyklus und Infekt.** Ersetzt Q56: Abzug des eigenen gemessenen Anstiegs aus zwei bis drei früheren Zyklen
  statt pauschaler Herabstufung; keine Herabstufung darüber, über die erwartete Periode hinaus oder ohne
  Zyklusgeschichte; keine „Fieber“-Grenze aus Hauttemperatur.
- **Q71 Mitteilungen.** Dringlichkeit ändert Ton und Tempo, nie die Zahl der Mitteilungen. „Bleib dran“ nur
  selbst gewählt, nie vorausgewählt; die zweite Erinnerung nach einer ignorierten nur in „bleib dran“. Bei
  Abnehmzielen erhöht Dringlichkeit nie den Druck. „Ignoriert“ heißt: bis zu einer Uhrzeit nicht geöffnet.
- **Q72 Weniger Fragen.** Muskelkater und Härte werden „Wie war gestern?“ (im einfachen Modus aus);
  Dringlichkeit nur bei gesetztem Datum; Auslass-Grund optional mit „kein Grund nötig“; Einsteiger statt RIR
  „Wie viele hättest du noch geschafft: viele, ein paar, keine?“; Wenn-dann-Plan als optionaler letzter Schritt.
- **Q73 Was fehlte.** Wiedereinstieg nach jeder Pause ab 7 Tagen (Übliches eingefroren, Willkommen, leichte Woche);
  „Pause oder Urlaub“ ohne Begründung; nach Krankheit erst fieber- und beschwerdefrei weiter, in allen Planern.
  Körperteil-Markierung („Knie schonen“) für Kraft, Laufen, Gehen und Rat, mit Enddatum; bei zwei Wochen
  wiederholtem Schmerz der Hinweis, es ansehen zu lassen. Ausrüstungsprofile und „heute andere Ausrüstung“. Ein
  Wochen-Planer für Kraft und Ausdauer: keine schweren Beine 24 bis 48 Stunden vor Schlüsselläufen, gemeinsames
  Zeitbudget, Verringern vor dem Wettkampf auch beim Krafttraining; zwei Ziele sichtbar nebeneinander; an Tagen mit
  langem Lauf ein kleineres Defizit.
- **Q74 Fitness-Profil.** Ersetzt die Überschrift „n von 4“: Die stärkste Veränderung führt („Ausdauer: besser als
  vor 8 Wochen“); „Körper“ standardmäßig aus und nie in der Überschrift. Ort: Trainingstab, AgeLess verlinkt.
  Tests mit Gegenanzeigen, „bei Schwindel abbrechen“ und einer Variante ab 60.
- **Q75 Statistik.** Ein gemeinsames Modell für „Wirkt es?“ und „Was wirkt“ mit vorsichtiger Vorannahme, Anpassung
  an Blockwoche, Wochentag und Vorwert, Trend nur aus der Vergangenheit, Auswertung an festen wöchentlichen
  Terminen; mindestens ein Marker nicht aus dem Puls, Änderung über der kleinsten messbaren Änderung des Markers;
  Schwellen wie §8.3 E. Entlastung erst bei einem Abfall über dem eigenen Rauschen über mindestens drei Einheiten,
  nicht durch den erwarteten Kraftverlust einer Diät (§8). Lauf-Wochengrenzen sind Gewohnheit, die 110-%-Regel ist
  die eigentliche Schutzregel; für Einsteiger in Zeit statt Strecke und mit Untergrenze nach langer Pause.
- **Q76 Technik.** Ersetzt den Weg zu Q19: neue Tabelle für geplante Tage (Routine, Coach, Laufplan, Gehplan) mit
  Migration und Test und ein Kern-Leser `PlannedWeek`; `coach-plans.json` wird beim Update und bei jeder
  Wiederherstellung eines alten Backups idempotent übernommen; `DietTrainingPlan` liest Familie und Absicht statt
  Wörtern. VO₂max: zuerst nur die Anzeige der Schätzung entfernen, Rechnung im Labor, gespeicherte Kacheln werden
  tolerant umgemappt, kein Export der Schätzung an Health Connect; Kern-Leser `MeasuredVO2`. Eine Quelle im Kern je
  für Trainingswoche (Kalender und Wochenleiste, mit Wochenbeginn), WHO-Minuten, Sätze je Muskel, Kraftverlauf,
  Schlaffenster, Ruhezeiten und Mitteilungs-Budget; LaneEngines frühe Schätzung folgt der Kennlernphase; die
  beschreibende Phase erweitert `highPhase`. Kotlin-Zwillinge (Vergleich, Zyklusphase, Krankheitssignal,
  Fitness-Alter) entfallen. Die Aufzeichnung (Zeitleiste, Splits) wandert in den Kern, damit Android Splits,
  Phasen und Pacer bekommt.
- **Q77 Releases.** A „zum Lieben“: Sicherheitsschicht, Aufräumen, Trainingsbelastung in einem Blick, Gehplan,
  einfacher Kraftplan (6 Vorlagen, Scheibenrechnung, Aufwärmen, „letztes Mal“, Tausch), einfacher Laufplan,
  Wiedereinstieg und Pause, Momente zum Feiern und Startzustände, Mitteilungen am Schlaffenster, iOS und Android
  gleich auch im laufenden Training. B: Fortgeschrittene und Profis, Wochen-Planer für beides, ambitionierter
  Laufplan mit Prognosen, Coach-Werkzeuge für NOOP-Pläne, Aufzeichnung im Kern. C: Fitness-Profil und „Was wirkt“.

Ohne eigene Frage übernommen: Hitze schaltet Läufe auf Puls und empfundene Härte; höchstens drei Tipps je Satz beim
Loggen; ein Plan aus einer Vorlage in unter 60 Sekunden; geführte Intervalle auf der Watch; ein Katalog der
Momente zum Feiern (erste Einheit, erste volle Woche, erste „genug“-Woche, Rückkehr, Bestleistungen auch bei
Wiederholungen, „gleicher Weg, niedrigerer Puls“, Blockende, Zielleiter) und der Startzustände je Karte; mildere
Urteilssätze („Noch kein Fortschritt messbar, oft dauert das 4 bis 6 Wochen“), nach einer Pause nie „Form lässt
nach“; keine Stufen-Wörter wie „Einsteiger“ in sichtbaren Texten.

### 9.8 VO₂max für alle (2026-11-30, Q78)

Rangfolge des einen VO₂max-Werts (`MeasuredVO2`): Laborwert, dann ein Test mit dem Strap (1-Meilen-Gehtest nach
Rockport mit GPS-Zeit und Endpuls, oder 12-Minuten-Lauf bzw. ein Wettkampf über die Laufformel; nicht älter als
etwa drei Monate), dann eine Uhr (Apple Health oder Health Connect: Garmin, Samsung, Fitbit, Pixel Watch). Ohne
alles steht „noch keine Messung“ mit dem Angebot des Gehtests. Der Test wird alle sechs bis acht Wochen angeboten,
ersetzt den 6-Minuten-Gehtest aus Q34 und ist zugleich der Anker des Laufplaners (Q35). Keine Ruhepuls-Schätzung als
Ersatz. Gegenanzeigen und Abbruch bei Schwindel wie Q74; Formel und Genauigkeit vor dem Bau gegen die
Originalarbeit prüfen.

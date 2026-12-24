# Journal catalogue: entries and their sources

Research for the journal's large catalogue (decision of 2026-12-07 in `docs/fork/decisions.md`). Each entry
names where it comes from: an item of a published instrument, or a paper on sleep, recovery, heart rate
variability (HRV), resting heart rate or mood. The wording shown in the app is NOOP's own plain wording; no
questionnaire text is copied. The source stays internal (a comment at the entry); screens never show it.

Rules for an entry to get in (owner, 2026-12-07):

- it has a published instrument item or a paper behind it, read as far as its abstract at least;
- it is answered in seconds;
- no other entry covers it, and the strap or a connected source does not already measure it;
- a shortcut (an espresso, a beer) is a preset of an entry, never an entry of its own.

The catalogue holds **118 entries**: the 77 already in `JournalBehaviourCatalog` and 41 new ones. That is
below the 120 to 150 aimed for, because every candidate without a source that could be checked was left out
(listed at the end).

## Instruments used

| Short name | Instrument | What it gave the catalogue |
|---|---|---|
| CSD | Consensus Sleep Diary, Carney et al. 2012, *Sleep* 35(2):287–302, doi 10.5665/sleep.1642 ([PMC3250369](https://pmc.ncbi.nlm.nih.gov/articles/PMC3250369)) | Expanded version: caffeine, alcohol, naps, medication or substances taken for sleep, felt sleep quality |
| SHI | Sleep Hygiene Index, Mastin et al. 2006, *J Behav Med* 29(3):223–227, doi 10.1007/s10865-006-9047-6 | 13 behaviours: long naps, irregular times, hard exercise within an hour of bed, alcohol, tobacco or caffeine within four hours of bed, something activating before bed, going to bed upset, using the bed for other things, an uncomfortable bed or room (too bright, warm, cold, noisy), important work before bed, worrying in bed |
| Hooper | Hooper and Mackinnon 1995, *Med Sci Sports Exerc* ([PubMed 7898325](https://pubmed.ncbi.nlm.nih.gov/7898325/)); McLean et al. 2010, *Int J Sports Physiol Perform* | Daily wellness ratings used in sport: tiredness, sleep quality, muscle soreness, stress, mood |

Hooper's stress and mood ratings are the day check's tension and mood scales already. The three remaining
ratings become the new felt scales below.

## Evidence marks

- **I**: an item of one of the instruments above
- **R**: systematic review or meta-analysis
- **T**: randomised or controlled trial
- **L**: laboratory study, small sample
- **O**: observational or survey study
- **W**: study of wearable data (resting heart rate, HRV from a band or watch)
- **–**: an entry from the wearer's own WHOOP export, kept because imported days use it; no source checked

Status: **new** or **kept** (already in the catalogue). Kind: logged (amount, time, duration), asked (yes or
no), derived (worked out from another entry's times, asked when they are missing), scale (1 to 5).

## Drinks

| Id | Status | Kind | Source | What the source shows |
|---|---|---|---|---|
| caffeine | kept | logged mg, time | R: Gardiner et al. 2023, *Sleep Med Rev* 69; I: CSD, SHI | Caffeine shortens total sleep by about 45 minutes and lengthens falling asleep by about 9 minutes |
| caffeine_late | kept | derived | I: SHI (within four hours of bed); R: Gardiner 2023 | Timing matters as much as dose |
| alcohol | kept | logged drinks, time | O: Pietilä et al. 2018, *JMIR Ment Health* (n = 4098); R: Ebrahim et al. 2013, *Alcohol Clin Exp Res* ([PubMed 23347102](https://pubmed.ncbi.nlm.nih.gov/23347102/)); I: CSD, SHI | HRV during sleep falls with the dose; the first dream sleep comes later at every dose |
| alcohol_late | **new** | derived from alcohol's last time | I: SHI (within four hours of bed); R: Ebrahim 2013 | The effect falls in the first half of the night, so the hour matters |
| enough_water | kept | asked (water goal) | – | |

Presets stay presets: cup of coffee, espresso, tea, cola, energy drink; a pre-workout drink is added as a
caffeine preset (200 mg), not an entry.

## Food

| Id | Status | Kind | Source | What the source shows |
|---|---|---|---|---|
| breakfast, lunch, dinner | kept | asked (food log) | – | Meal timing context for late_meal and meals_daytime |
| late_meal | kept | derived (food log) | – | Kept from NOOP's starter questions |
| meals_daytime | kept | asked | – | |
| snacks | kept | asked | – | |
| cravings | kept | asked | – | |
| intermittent_fasting | kept | asked | – | |
| keto | kept | asked, mostly same | – | |
| fruit_veg, fibre, dairy, meat, added_sugar, avoided_processed, counted_calories | kept | asked (food log) | – | |
| protein, fat, carbs | kept | logged g (food log) | – | |
| takeout | kept | asked | – | Found in the English WHOOP export (ryanbr/noop#631) |
| fatty_fish | **new** | asked (food log) | T: Hansen et al. 2014, *J Clin Sleep Med* 10(5):567–575 ([PMC4013386](https://pmc.ncbi.nlm.nih.gov/articles/PMC4013386)) | Fatty fish meals over months: better daily functioning; falling asleep slowed only in the group without fish; HRV tracked both |

## Supplements

| Id | Status | Kind | Source | What the source shows |
|---|---|---|---|---|
| magnesium | kept | logged mg | R: Mah and Pitre 2021, *BMC Complement Med Ther* ([PMC8053283](https://pmc.ncbi.nlm.nih.gov/articles/PMC8053283)) | About 17 minutes faster falling asleep in older adults; low quality evidence |
| melatonin | kept | logged mg, time | I: CSD (taken for sleep); O: jet lag review below | |
| glycine | **new** | logged g, time | T: Yamadera et al. 2007, *Sleep Biol Rhythms* 5:126–131 | 3 g before bed: better felt sleep, faster to sleep and to deep sleep |
| l_theanine | **new** | logged mg, time | R: Bulman et al. 2025, *Sleep Med Rev* (19 studies, n = 897) | Small gain in felt sleep quality; pure theanine little studied |
| valerian | **new** | logged mg, time | R: Bent et al. 2006, *Am J Med* 119(12):1005–1012 ([PMC4394901](https://pmc.ncbi.nlm.nih.gov/articles/PMC4394901)) | May improve felt sleep quality; trials weak, publication bias |
| iron | **new** | logged mg | T: Vaucher et al. 2012, *CMAJ* 184(11):1247–1254 ([PMC3414597](https://pmc.ncbi.nlm.nih.gov/articles/PMC3414597)) | In tired menstruating women with low ferritin, fatigue fell about 19 points more than with placebo |
| zinc, vitamin_d, multivitamin, fish_oil, creatine, probiotic, ashwagandha, rhodiola, cbd | kept | logged | – | From the wearer's export; the effects pages say "collecting" until the wearer's own data speak |

## Medication

Coach-private by default (owner decision).

| Id | Status | Kind | Source | What the source shows |
|---|---|---|---|---|
| adhd_medication | kept | logged mg, time | – | |
| pain_relief | kept | logged mg, time | – | |
| sleep_medication | **new** | logged, time | I: CSD (expanded: medication or substance taken to sleep) | The diary asks it because it changes every sleep figure of that night |

## Sleep and evening

| Id | Status | Kind | Source | What the source shows |
|---|---|---|---|---|
| screen_in_bed | kept | asked | L: Chang et al. 2015, *PNAS* 112(4):1232–1237 ([PubMed 25535358](https://pubmed.ncbi.nlm.nih.gov/25535358/)); I: SHI | A glowing e-reader before bed: later to sleep, less melatonin, later body clock, less alert next morning |
| read_in_bed | kept | asked | I: SHI (bed used for other things) | Also in the Spanish WHOOP export |
| busy_late | **new** | asked | I: SHI (activating things or important work before bed) | Work, study, gaming or chores right before bed |
| todo_list | **new** | asked | L: Scullin et al. 2018, *J Exp Psychol Gen* | Writing tomorrow's to-do list before bed: faster to sleep than writing down what was done |
| warm_bath | **new** | asked | R: Haghayegh et al. 2019, *Sleep Med Rev* 46 | A warm bath or shower one to two hours before bed: about 10 minutes faster to sleep |
| bright_light_evening | **new** | asked | L: Gooley et al. 2011, *J Clin Endocrinol Metab* 96(3):E463–472 ([PMC3047226](https://pmc.ncbi.nlm.nih.gov/articles/PMC3047226)) | Ordinary room light before bed delayed melatonin in 99 % and shortened it by about 90 minutes |
| light_while_sleeping | **new** | asked | L: Mason et al. 2022, *PNAS* ([PMC8944904](https://pmc.ncbi.nlm.nih.gov/articles/PMC8944904)); I: SHI | Room light during sleep: higher night heart rate, lower HRV, less deep and dream sleep |
| bedroom_warm | **new** | asked | R: Okamoto-Mizuno and Mizuno 2012, *J Physiol Anthropol* 31:14 ([PMC3427038](https://pmc.ncbi.nlm.nih.gov/articles/PMC3427038/)); I: SHI | Heat raises waking and cuts deep and dream sleep; humid heat more so; cold changes little |
| noisy_night | **new** | asked | R: Basner and McGuire 2018, *Int J Environ Res Public Health* 15(3):519 (WHO review); I: SHI | Night traffic noise: more awakenings, lighter sleep; it does not fully wear off |
| sleep_sounds | kept | asked | – | Sound played on purpose (white noise); not the same as noisy_night |
| earplugs | kept | asked | L: Hu et al. 2010, *Crit Care* 14:R66 ([PMC2887188](https://pmc.ncbi.nlm.nih.gov/articles/PMC2887188)) | Earplugs and an eye mask under noise and light: more dream sleep, fewer arousals |
| sleep_mask | **new** | asked | L: Hu 2010 | As above |
| shared_bed | kept | asked | L: Drews et al. 2020, *Front Psychiatry* 11:583 ([PMC7330166](https://pmc.ncbi.nlm.nih.gov/articles/PMC7330166)) | Couples sharing a bed: about 10 % more and steadier dream sleep, more limb movement |
| pet_in_bed | **new** | asked | O: Patel et al. 2017, *Mayo Clin Proc* | A dog on the bed lowered sleep efficiency; in the room it did not |
| slept_elsewhere | **new** | asked | L: Tamaki et al. 2016, *Curr Biol* 26(9):1190–1194 ([PubMed 27112296](https://pubmed.ncbi.nlm.nih.gov/27112296/)) | First night in a new place: one half of the brain sleeps lighter and wakes more easily |
| sexual_activity | kept | asked (Apple Health) | O: Lastella et al. 2019, *Front Public Health* 7:33 ([PubMed 30886838](https://pubmed.ncbi.nlm.nih.gov/30886838/)) | People report better and faster sleep after sex with orgasm (self-report only) |

## Movement and recovery

| Id | Status | Kind | Source | What the source shows |
|---|---|---|---|---|
| zone2, stretching, sauna, cold_exposure, hyperbaric | kept | logged min | – | stretching now also covers yoga |
| strength_training | **new** | logged min (workouts) | R: Kovacevic et al. 2018, *Sleep Med Rev* 39:52–68 | Regular strength training improves sleep, sleep quality most |
| late_workout | **new** | derived from workouts | I: SHI (exercise within an hour of bed); R: Stutz et al. 2019, *Sports Med* 49(2) | Evening exercise is fine, except vigorous exercise ending within an hour of bed. The strap's workouts carry no common intensity scale, so any workout ending that close counts and the effects show whether it matters |
| massage | **new** | logged min | R: Davis et al. 2020, *BMJ Open Sport Exerc Med* 6:e000614 ([PMC7228568](https://pmc.ncbi.nlm.nih.gov/articles/PMC7228568)) | Small reduction of muscle soreness, small gain in flexibility, no performance gain; covers foam rolling |
| meditation | kept | logged min (mindfulness) | – | |
| breathing | kept | logged min (NOOP breathing) | Hypothesis paper: Lehrer and Gevirtz 2014, *Front Psychol* 5:756 ([PMC4104929](https://pmc.ncbi.nlm.nih.gov/articles/PMC4104929)) | Slow breathing near six breaths a minute gives the largest heart rate swings |
| outdoors | kept | logged min (daylight) | O: Burns et al. 2021, *J Affect Disord* (UK Biobank, > 400 000) ([PMC8892387](https://pmc.ncbi.nlm.nih.gov/articles/PMC8892387)) | Each hour outdoors: less low mood, easier getting up, less tiredness, fewer insomnia symptoms |
| morning_light | kept | asked (daylight) | O: Burns 2021 | |
| nap | kept | logged min, time (strap) | I: CSD, SHI | |
| nap_long | **new** | derived from nap | I: SHI (naps of two hours or more) | A long nap is a sleep hygiene item; the nap's lateness is read by the effects' timing comparison |

## Body and health

| Id | Status | Kind | Source | What the source shows |
|---|---|---|---|---|
| sick | kept | asked | W: Radin et al. 2020, *Lancet Digit Health* 2(2):e85–e93 ([PMC8048388](https://pmc.ncbi.nlm.nih.gov/articles/PMC8048388)) | Illness raises resting heart rate and changes sleep; the effects pass leaves sick days out |
| vaccination | **new** | asked | W: Quer et al. 2022, *npj Digit Med* 5:49 ([PMC9019018](https://pmc.ncbi.nlm.nih.gov/articles/PMC9019018)) | Resting heart rate rises the day after, peaks on day two, normal by day four to six |
| pain | **new** | asked | R: Finan et al. 2013, *J Pain* 14(12):1539–1552 ([PMC4046588](https://pmc.ncbi.nlm.nih.gov/articles/PMC4046588)) | Poor sleep predicts next-day pain more than pain predicts poor sleep; both ways count |
| allergy_symptoms | **new** | asked | O: Léger et al. 2006, *Arch Intern Med* 166(16):1744–1748 ([PubMed 16983053](https://pubmed.ncbi.nlm.nih.gov/16983053/)) | Hay fever impairs every part of sleep, the more severe the more so |
| headache, migraine | kept | asked | – | Found in the English WHOOP export |
| bloating, palpitations | kept | asked | – | |

## Cycle

New category content. Proposed: suggested only to wearers who track their cycle in NOOP or mention it.

| Id | Status | Kind | Source | What the source shows |
|---|---|---|---|---|
| period | **new** | asked (Apple Health / Health Connect menstrual flow) | R: Baker and Lee 2018, *Sleep Med Clin* 13:283–294; R: Schmalenberger et al. 2019 | HRV falls from the first to the second half of the cycle (d = −0.39); sleep complaints rise before and during the period |
| period_pain | **new** | asked | R: Baker and Lee 2018 | Painful cramps go with worse sleep |
| pms_symptoms | **new** | asked | R: Baker and Lee 2018 | Premenstrual symptoms go with worse sleep |
| hormonal_contraception | **new** | asked, mostly same | R: Schmalenberger 2019 | The cycle's HRV pattern is described for naturally cycling women, so the effects pass must know who is not |
| hot_flushes | **new** | asked | O: Kravitz et al. 2008, *Sleep* 31(7):979–990 ([PMC2491500](https://pmc.ncbi.nlm.nih.gov/articles/PMC2491500)) | More days with hot flushes, more trouble sleeping through the menopausal transition |

## Mind and mood

Coach-private by default (owner decision).

| Id | Status | Kind | Source | What the source shows |
|---|---|---|---|---|
| mood, tension, energy | kept | scale (day check) | I: Hooper (mood, stress) | The day check stays at these three |
| went_to_bed_upset | **new** | asked | I: SHI | Going to bed stressed, angry or upset |
| worried_in_bed | **new** | asked | I: SHI | Lying in bed thinking, planning or worrying |
| work_pressure | **new** | asked | R: Järvelin-Pasanen et al. 2018, *Ind Health* 56(6):500–511 ([PMC6258751](https://pmc.ncbi.nlm.nih.gov/articles/PMC6258751)) | Work stress goes with lower HRV. A circumstance (a deadline, a conflict), not a feeling, so it does not double the tension scale |
| emotionally_stable, motivated, goal_progress, challenges, learned_something, gratitude, wrote_thoughts, therapy | kept | asked | – | wrote_thoughts also in the Spanish WHOOP export |
| life_in_control, optimism, enough_resources | kept | asked, mostly same | – | |

## Felt scales (outcomes, outside the day check)

Owner decision 10: chosen like any entry, rated 1 to 5 in the morning, never prefilled, and read by the effects
pass as outcomes only, never as a cause of the same morning's charge.

| Id | Status | Source |
|---|---|---|
| sleep_quality_felt | **new** | I: CSD (quality of sleep), Hooper (sleep quality) |
| muscle_soreness | **new** | I: Hooper (muscle soreness) |
| tiredness | **new** | I: Hooper (fatigue) |

## Life and surroundings

| Id | Status | Kind | Source | What the source shows |
|---|---|---|---|---|
| social_contact, social_life, home_office, single | kept | asked | – | |
| travel | kept | asked | – | Car or train travel, from the English WHOOP export |
| jet_lag | **new** | asked | Opinion: Roach and Sargent 2019, *Front Physiol* 10:927 ([PMC6684967](https://pmc.ncbi.nlm.nih.gov/articles/PMC6684967)) with the Clinical Evidence review it cites | Worse with more time zones and eastward; separate from travel because it shifts the body clock |
| high_altitude | **new** | asked | R: Patrician et al. 2024, *J Physiol*; L: Insalaco et al. 2016, *Sleep Breath* | At altitude resting heart rate rises, HRV in sleep falls, breathing turns periodic; it settles with time |
| day_off | **new** | asked | O: Wittmann et al. 2006, *Chronobiol Int* 23(1–2):497–509 ([PubMed 16687322](https://pubmed.ncbi.nlm.nih.gov/16687322/)) | The gap between work and free days (social jet lag) tracks sleep quality and wellbeing; also a better confounder than the weekend |
| night_shift | **new** | asked | R: Åkerstedt 1998, *Sleep Med Rev* 2(2):117–128 | Night and early shifts cut and lighten sleep; the effect lingers into days off |

## Substances

Filed under `other`. cannabis is coach-private by default.

| Id | Status | Kind | Source | What the source shows |
|---|---|---|---|---|
| nicotine | **new** | logged, time | O: Jaehne et al. 2012; I: SHI (tobacco within four hours of bed) | Smokers take longer to fall asleep and sleep shorter |
| cannabis | **new** | asked, time | R: Kesner and Lovinger 2020, *Front Mol Neurosci* 13:125 ([PMC7388834](https://pmc.ncbi.nlm.nih.gov/articles/PMC7388834)) | Sleep effect wears off with regular use; stopping disturbs sleep for weeks |

## Start set for new wearers

The day check plus nine entries, chosen for strong sources and because they explain the most nights:

caffeine, alcohol, late_meal, screen_in_bed, outdoors, sick, travel, sleep_quality_felt, muscle_soreness.

Existing wearers keep their set; new entries start off and the "New in the catalogue" hint appears once.

## Left out

| Candidate | Why |
|---|---|
| Bed and wake time regularity, staying in bed long, steps, strain, night wakings | The strap measures them |
| Spicy dinner | The only paper (Edwards 1992) could not be read beyond its title |
| Tart cherry, kiwi, vitamin B12, collagen, electrolytes | No sleep, HRV or mood source beyond single small studies |
| Woken by a child or pet | No source checked; a wearer can add it as an own entry |
| Weather | Needs an online service with location (plan section 7) |
| Gaming, chores, studying late as separate entries | One entry, busy_late, as the Sleep Hygiene Index has it |
| Yoga, foam rolling as separate entries | Covered by stretching and massage |

## What the code needs

- 41 new ids in `JournalBehaviourCatalog` with names in all ten languages (`JournalBehaviourNames`), the
  three felt scales with step words and emoji, and a source comment at each entry.
- `JournalBehaviourCatalog.feltScales` beside `dayCheck`; the effects pass treats both as outcomes, and the
  day check stays at three.
- New derivations: `lateAlcohol` (last drink within four hours of sleep onset, the SHI window),
  `lateWorkout` (a workout ending within an hour of sleep onset), `longNap` (two hours or more).
- New auto source: menstrual flow (Apple Health, Health Connect); strength workouts and massage from workouts.
- Per-entry coach privacy for cannabis; cycle joins medication and mind as private by default; the computed
  suggestions skip medication, mind, cycle and substances.
- Vaccination and jet lag days leave the effects comparisons like sick and travel days (vaccination also the
  day after).
- Caffeine preset `pre_workout` (200 mg).
- Every id permanent, as before; the catalogue test counts 118.

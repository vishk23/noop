import Foundation

/// The words of one spoken language the reader understands. Each language is a plain table; the reader
/// merges the tables of every built-in language (the locale's own first), so a German sentence with an
/// English drink name, or the reverse, still reads. A new language is a new table in `builtIn`.
///
/// Every entry is folded the same way the sentence is (lower case, no diacritics, "ß" as "ss") when the
/// tables are merged, so the tables can be written in natural spelling.
public struct UtteranceLanguage: Sendable {
    /// ISO language code ("de", "en").
    public var code: String
    /// Whole words that are numbers ("zwei", "twenty"). Compound German numbers are parsed separately.
    var numberWords: [String: Double] = [:]
    /// "hundred", "tausend".
    var scales: [String: Double] = [:]
    /// Words meaning one half ("half", "halbe").
    var halves: Set<String> = []
    /// Indefinite articles that also count as one ("a", "ein").
    var articles: Set<String> = []
    /// True when the language glues numbers into one word ("zweihundertfünfzig", "zweieinhalb").
    var compoundNumbers = false
    /// Joins number words ("two hundred and fifty", "two and a half") and otherwise splits clauses.
    var connectors: Set<String> = []
    /// "point", "komma": the spoken decimal separator.
    var decimalWords: Set<String> = []
    /// Words that end one entry and start the next ("plus", "dann").
    var separators: Set<String> = []
    var negations: Set<String> = []
    var yesWords: Set<String> = []
    var noWords: Set<String> = []
    /// Volume unit to millilitres.
    var volumeUnits: [String: Double] = [:]
    /// A vessel to its usual millilitres ("Glas" 250, "Flasche" 500).
    var containers: [String: Double] = [:]
    /// Words that only size a drink ("große", "small").
    var sizeWords: Set<String> = []
    var waterWords: Set<String> = []
    /// Caffeine itself ("Koffein"), for an amount in mg.
    var caffeineWords: Set<String> = []
    /// The generic coffee word, read as the wearer's own coffee drink when no drink name matched.
    var coffeeWords: Set<String> = []
    var milligramUnits: Set<String> = []
    /// Body-weight unit to kilograms.
    var weightUnits: [String: Double] = [:]
    /// Words that make a bare number a body weight ("wiege", "weigh").
    var weighWords: Set<String> = []
    /// Words that make a word or a number a mood ("Stimmung", "feel").
    var moodCues: Set<String> = []
    /// Mood words and phrases to 1...5.
    var moodWords: [String: Int] = [:]
    /// Between sets and reps ("x", "mal", "sets of").
    var setConnectors: Set<String> = []
    var repWords: Set<String> = []
    /// Before the load of a set ("mit", "at").
    var loadPrepositions: Set<String> = []
    /// "bodyweight", "ohne Gewicht": a set without added load.
    var bodyweightWords: Set<String> = []
    /// Time unit to seconds.
    var timeUnits: [String: Double] = [:]
    var restWords: Set<String> = []
    /// Words between a cue and its number that carry nothing ("ist", "is").
    var linkWords: Set<String> = []
    /// Words that carry no entry of their own; anything else left over lowers the confidence.
    var fillers: Set<String> = []
    /// Journal topics: a question that mentions all words of one trigger is also answered by the synonyms.
    var journalConcepts: [String: (triggers: [[String]], synonyms: [String])] = [:]
    /// Names a status id (the phone's ActivityStatus states) is also called by.
    var statusSynonyms: [String: [String]] = [:]
    /// Drink names in this language and their English twins, matched both ways.
    var drinkTranslations: [(english: String, local: String)] = []
    /// Question openings stripped from a journal question to find its topic ("did you", "hast du").
    var questionOpenings: [String] = []

    public static let builtIn: [UtteranceLanguage] = [.english, .german]
}

// MARK: - English

extension UtteranceLanguage {
    public static let english: UtteranceLanguage = {
        var l = UtteranceLanguage(code: "en")
        let units = ["one": 1.0, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8,
                     "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14,
                     "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19,
                     "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70,
                     "eighty": 80, "ninety": 90, "zero": 0, "couple": 2]
        l.numberWords = units
        l.scales = ["hundred": 100, "thousand": 1000]
        l.halves = ["half"]
        l.articles = ["a", "an"]
        l.connectors = ["and"]
        l.decimalWords = ["point", "dot"]
        l.separators = ["plus", "then", "also", "but"]
        l.negations = ["no", "not", "never", "without", "didnt", "dont", "havent", "hadnt", "none", "zero"]
        l.yesWords = ["yes", "yeah", "yep"]
        l.noWords = ["no", "nope"]
        l.volumeUnits = ["ml": 1, "milliliter": 1, "millilitre": 1, "milliliters": 1, "millilitres": 1,
                         "cl": 10, "centiliter": 10, "centilitre": 10, "dl": 100, "deciliter": 100,
                         "l": 1000, "liter": 1000, "litre": 1000, "liters": 1000, "litres": 1000,
                         "oz": 29.5735, "ounce": 29.5735, "ounces": 29.5735]
        l.containers = ["glass": 250, "glasses": 250, "bottle": 500, "bottles": 500, "cup": 250, "cups": 250,
                        "mug": 300, "mugs": 300, "can": 330, "cans": 330, "shot": 30, "shots": 30]
        l.sizeWords = ["large", "small", "big", "little", "full", "of", "tall", "short"]
        l.waterWords = ["water", "waters", "sparkling water", "mineral water", "tap water"]
        l.caffeineWords = ["caffeine"]
        l.coffeeWords = ["coffee", "coffees"]
        l.milligramUnits = ["mg", "milligram", "milligrams", "milligramme", "milligrammes"]
        l.weightUnits = ["kg": 1, "kilo": 1, "kilos": 1, "kilogram": 1, "kilograms": 1, "kilogramme": 1,
                         "lb": 0.45359237, "lbs": 0.45359237, "pound": 0.45359237, "pounds": 0.45359237]
        l.weighWords = ["weigh", "weighs", "weighed", "weight", "bodyweight", "body weight", "scale"]
        l.moodCues = ["mood", "feel", "feeling", "felt", "im", "am", "doing", "mood is", "spirits"]
        l.moodWords = ["awful": 1, "terrible": 1, "miserable": 1, "horrible": 1, "very bad": 1, "really bad": 1,
                       "bad": 2, "low": 2, "down": 2, "sad": 2, "not great": 2, "meh": 3,
                       "okay": 3, "ok": 3, "so so": 3, "alright": 3, "fine": 3, "neutral": 3, "average": 3,
                       "good": 4, "happy": 4, "pretty good": 4, "well": 4,
                       "great": 5, "excellent": 5, "amazing": 5, "fantastic": 5, "wonderful": 5,
                       "very good": 5, "really good": 5, "awesome": 5]
        l.setConnectors = ["x", "times", "by", "sets of", "set of", "sets", "sets x"]
        l.repWords = ["reps", "rep", "repetitions", "repetition", "repeats"]
        l.loadPrepositions = ["at", "with", "of", "using"]
        l.bodyweightWords = ["bodyweight", "body weight", "no weight"]
        l.timeUnits = ["s": 1, "sec": 1, "secs": 1, "second": 1, "seconds": 1,
                       "min": 60, "mins": 60, "minute": 60, "minutes": 60]
        l.restWords = ["rest", "break", "pause", "recovery"]
        l.linkWords = ["is", "of", "at", "a", "about", "around", "out", "to"]
        l.fillers = ["i", "ive", "have", "had", "has", "just", "drank", "drink", "drinking", "today", "now",
                     "please", "the", "some", "my", "log", "add", "record", "about", "around", "roughly",
                     "approximately", "approx", "got", "get", "took", "take", "me", "it", "its", "is", "was",
                     "am", "im", "with", "of", "for", "this", "morning", "evening", "afternoon", "tonight",
                     "after", "before", "just", "glass", "cup", "that", "so", "very", "really", "pretty",
                     "feel", "feeling", "felt", "mood", "set", "status", "to", "in", "on", "at", "be",
                     "yes", "no", "out", "lunch", "breakfast", "dinner", "having", "another", "more"]
        l.journalConcepts = [
            "alcohol": ([["alcohol"], ["alcoholic"], ["beer"], ["wine"]],
                        ["alcohol", "beer", "beers", "wine", "booze", "cocktail", "cocktails", "drinks"]),
            "lateCaffeine": ([["caffeine", "late"], ["coffee", "late"]],
                             ["late caffeine", "caffeine late", "late coffee", "coffee late"]),
            "screen": ([["screen"], ["phone", "bed"]],
                       ["screen", "screen in bed", "phone in bed", "screens"]),
            "lateMeal": ([["eat", "bedtime"], ["late", "meal"], ["eat", "late"]],
                         ["ate late", "late meal", "late dinner", "ate close to bedtime", "late snack"]),
            "stress": ([["stressed"], ["stress"]], ["stressed", "stress", "stressful"]),
            "sauna": ([["sauna"]], ["sauna"]),
            "shareBed": ([["share", "bed"], ["shared", "bed"]],
                         ["shared bed", "shared my bed", "share bed", "shared the bed"]),
            "sick": ([["sick"], ["ill"]], ["felt sick", "feel sick", "felt ill", "feel ill", "unwell"]),
            "magnesium": ([["magnesium"]], ["magnesium"]),
            "read": ([["read"]], ["read", "reading", "a book"]),
            "meditation": ([["meditate"], ["meditation"], ["meditated"]],
                           ["meditate", "meditated", "meditation"]),
        ]
        l.statusSynonyms = [
            "sick": ["sick", "ill", "got a cold", "have a cold"],
            "injured": ["injured", "hurt", "injury"],
            "onBreak": ["on break", "on a break", "taking a break", "training break", "off training"],
            "active": ["active", "back to training", "training normally", "back to normal"],
        ]
        l.questionOpenings = ["did you", "do you", "have you", "were you", "are you", "was there", "any"]
        return l
    }()
}

// MARK: - German

extension UtteranceLanguage {
    public static let german: UtteranceLanguage = {
        var l = UtteranceLanguage(code: "de")
        l.numberWords = ["eins": 1, "zwei": 2, "zwo": 2, "drei": 3, "vier": 4, "fünf": 5, "sechs": 6,
                         "sieben": 7, "acht": 8, "neun": 9, "zehn": 10, "elf": 11, "zwölf": 12,
                         "dreizehn": 13, "vierzehn": 14, "fünfzehn": 15, "sechzehn": 16, "siebzehn": 17,
                         "achtzehn": 18, "neunzehn": 19, "zwanzig": 20, "dreißig": 30, "vierzig": 40,
                         "fünfzig": 50, "sechzig": 60, "siebzig": 70, "achtzig": 80, "neunzig": 90,
                         "null": 0, "anderthalb": 1.5, "eineinhalb": 1.5, "einhalb": 0.5, "paar": 2]
        l.scales = ["hundert": 100, "tausend": 1000]
        l.halves = ["halb", "halbe", "halben", "halber", "halbes", "halbem"]
        l.articles = ["ein", "eine", "einen", "einem", "einer", "eines"]
        l.compoundNumbers = true
        l.connectors = ["und"]
        l.decimalWords = ["komma", "punkt"]
        l.separators = ["plus", "sowie", "dann", "danach", "außerdem", "ausserdem", "aber"]
        l.negations = ["kein", "keine", "keinen", "keiner", "keinem", "keines", "nicht", "nie", "ohne",
                       "niemals", "nichts"]
        l.yesWords = ["ja", "jawohl", "jep"]
        l.noWords = ["nein", "nö", "ne"]
        l.volumeUnits = ["milliliter": 1, "millilitern": 1, "zentiliter": 10, "deziliter": 100,
                         "liter": 1000, "litern": 1000, "literflasche": 1000]
        l.containers = ["glas": 250, "gläser": 250, "glaeser": 250, "flasche": 500, "flaschen": 500,
                        "tasse": 250, "tassen": 250, "becher": 300, "dose": 330, "dosen": 330, "shot": 30,
                        "kanne": 1000, "kännchen": 300]
        l.sizeWords = ["große", "großes", "großen", "großer", "kleine", "kleines", "kleinen", "kleiner",
                       "volle", "volles", "vollen", "voller", "halbvolle"]
        l.waterWords = ["wasser", "sprudel", "mineralwasser", "leitungswasser", "sprudelwasser", "stilles wasser"]
        l.caffeineWords = ["koffein", "coffein"]
        l.coffeeWords = ["kaffee", "kaffees"]
        l.milligramUnits = ["milligramm"]
        l.weightUnits = ["kilogramm": 1, "kilo": 1, "kilos": 1, "pfund": 0.5]
        l.weighWords = ["wiege", "wiegen", "wog", "gewicht", "körpergewicht", "waage", "wiegt"]
        l.moodCues = ["stimmung", "laune", "fühle", "fühl", "fühlt", "gefühlt", "geht", "gehts", "bin",
                      "gelaunt", "stimmung ist"]
        l.moodWords = ["miserabel": 1, "schrecklich": 1, "furchtbar": 1, "sehr schlecht": 1, "mies": 2,
                       "schlecht": 2, "traurig": 2, "niedergeschlagen": 2, "nicht so gut": 2,
                       "geht so": 3, "okay": 3, "ok": 3, "mittel": 3, "mittelmäßig": 3, "neutral": 3,
                       "durchwachsen": 3, "gut": 4, "froh": 4, "fröhlich": 4, "ganz gut": 4, "zufrieden": 4,
                       "glücklich": 5, "super": 5, "großartig": 5, "fantastisch": 5, "ausgezeichnet": 5,
                       "sehr gut": 5, "toll": 5, "prima": 4, "spitze": 5, "bestens": 5]
        l.setConnectors = ["mal", "sätze", "sätze à", "sätze zu", "sätze je", "sätze mit", "sätze von",
                           "satz", "serien", "serien à", "x"]
        l.repWords = ["wiederholungen", "wiederholung", "wdh", "wh"]
        l.loadPrepositions = ["mit", "bei", "auf", "à", "a"]
        l.bodyweightWords = ["körpergewicht", "ohne gewicht", "eigengewicht"]
        l.timeUnits = ["sekunden": 1, "sekunde": 1, "sek": 1, "minuten": 60, "minute": 60]
        l.restWords = ["pause", "satzpause", "erholung", "ausruhen"]
        l.linkWords = ["ist", "bei", "von", "auf", "eine", "etwa", "so", "zu"]
        l.fillers = ["ich", "habe", "hab", "hatte", "hatten", "gerade", "eben", "heute", "jetzt", "noch",
                     "schon", "bitte", "trag", "trage", "getrunken", "trinke", "trank", "notiere", "notier",
                     "logge", "log", "eintragen", "mir", "mich", "es", "ist", "war", "bin", "geht", "gehts",
                     "etwa", "ungefähr", "ca", "circa", "so", "mit", "von", "zum", "zur", "morgen", "früh",
                     "abend", "nachmittag", "mittag", "nach", "vor", "dem", "der", "die", "das", "den",
                     "des", "mal", "auch", "einfach", "gut", "status", "stimmung", "laune", "fühle", "sehr",
                     "ja", "nein", "noch", "zu", "und", "ein", "frühstück", "mittagessen", "abendessen",
                     "gerne", "wieder", "nochmal", "weiteren", "weitere", "weiterer", "ganz"]
        l.journalConcepts = [
            "alcohol": ([["alkohol"], ["bier"], ["wein"]],
                        ["alkohol", "bier", "biere", "wein", "sekt", "schnaps", "cocktail", "alkoholisches"]),
            "lateCaffeine": ([["koffein", "spät"], ["kaffee", "spät"]],
                             ["spätes koffein", "koffein spät", "kaffee spät", "später kaffee",
                              "spät kaffee", "spät koffein"]),
            "screen": ([["bildschirm"], ["handy", "bett"]],
                       ["bildschirm", "handy im bett", "bildschirm im bett", "am handy"]),
            "lateMeal": ([["essen", "schlafen"], ["spät", "gegessen"], ["gegessen", "bett"]],
                         ["spät gegessen", "spät essen", "spätes essen", "spät noch gegessen"]),
            "stress": ([["gestresst"], ["stress"]], ["gestresst", "stress", "stressig"]),
            "sauna": ([["sauna"]], ["sauna", "saunagang"]),
            "shareBed": ([["bett", "geteilt"], ["bett", "teilen"]],
                         ["bett geteilt", "nicht allein geschlafen", "zu zweit geschlafen"]),
            "sick": ([["krank"]], ["krank gefühlt", "unwohl", "kränklich"]),
            "magnesium": ([["magnesium"]], ["magnesium"]),
            "read": ([["gelesen"], ["lesen"]], ["gelesen", "lesen", "buch gelesen"]),
            "meditation": ([["meditiert"], ["meditation"], ["meditieren"]],
                           ["meditiert", "meditation", "meditieren"]),
        ]
        l.statusSynonyms = [
            "sick": ["krank", "erkältet", "krankgeschrieben", "grippe"],
            "injured": ["verletzt", "verletzung"],
            "onBreak": ["trainingspause", "auszeit", "pausiere"],
            "active": ["aktiv", "wieder fit", "normales training", "trainiere wieder"],
        ]
        l.drinkTranslations = [
            ("coffee", "kaffee"), ("tea", "tee"), ("green tea", "grüner tee"), ("green tea", "grüntee"),
            ("black tea", "schwarzer tee"), ("black tea", "schwarztee"), ("double espresso", "doppelter espresso"),
            ("double espresso", "doppio"), ("filter coffee", "filterkaffee"), ("energy drink", "energydrink"),
            ("energy drink", "energy"), ("cola", "coke"), ("espresso", "espressi"), ("iced coffee", "eiskaffee"),
            ("decaf", "entkoffeiniert"),
        ]
        l.questionOpenings = ["hast du", "hattest du", "bist du", "warst du", "habe ich", "hast du heute",
                              "hast du dich", "irgendwelche"]
        return l
    }()
}

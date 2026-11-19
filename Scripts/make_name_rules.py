#!/usr/bin/env python3
"""Shared/name-rules.json: the words nicknames and names may not contain, for the app (NameRules.swift) and the server
(server/src/names.js), which normalise a name the same way before they look.

Usage: python3 -I Scripts/make_name_rules.py <folder with LDNOOBW language files: en, de, es, ...>

Sources: LDNOOBW "List of Dirty, Naughty, Obscene, and Otherwise Bad Words" (CC BY 4.0,
https://github.com/LDNOOBW/List-of-Dirty-Naughty-Obscene-and-Otherwise-Bad-Words), Latin-script languages; plus the
romanised words below, written for BOKKI Filter (Korean, Japanese, Chinese, Hindi, Tagalog and others typed in English
letters). Every word is folded to a-z the way a name is: lower case, accents off, digits read as letters (leet).
"""
import json
import re
import sys
import unicodedata
from pathlib import Path

LEET = {"0": "o", "1": "i", "3": "e", "4": "a", "5": "s", "7": "t", "8": "b", "9": "g", "@": "a", "$": "s", "!": "i", "|": "i"}
FOLD = {"ı": "i", "ø": "o", "æ": "ae", "œ": "oe", "ß": "ss", "ł": "l", "đ": "d", "ð": "d", "þ": "th"}
LANGUAGES = ["en", "cs", "da", "de", "eo", "es", "fi", "fil", "fr", "hu", "it", "nl", "no", "pl", "pt", "sv", "tr"]

# Matched only as a whole part of a name (between _ . or the ends): they sit inside ordinary words (class, cocktail,
# Pakistan, grape, title). Every other word is matched anywhere.
WHOLE = {
    "anal", "anus", "ass", "bbw", "butt", "cock", "coon", "cum", "dick", "fag", "mong", "paki", "poof", "poon", "quim", "rape",
    "scat", "sex", "sexo", "spic", "suck", "tit", "tits", "xx", "xxx", "jot", "baka", "kuso", "lund", "puta", "boji", "jaji",
    "nyeon", "saekki", "sb", "gandu", "homo", "kike", "nude", "hore", "cul", "con", "pute", "culo", "fica", "figa", "merda",
    "kurwa", "piss", "crap", "damn", "bitch", "slag", "twat", "milf", "porn", "orgy", "smut", "wank", "jizz", "clit", "boob",
}

ROMANISED = [
    # Korean
    "sibal", "ssibal", "shibal", "sibbal", "ssibbal", "sival", "ssival", "shibbal", "ssipal", "sipal", "gaesaekki", "gaesaeki",
    "gaesekki", "gesaekki", "gesekki", "saekki", "byeongsin", "byeongshin", "byungsin", "byungshin", "jiral", "jirral", "jirarl",
    "jot", "jotbap", "jotgat", "nyeon", "michinnom", "michinnyeon", "michinnum", "jjokbari", "jonna", "jonnar", "boji", "jaji",
    "nigimi", "nieomi", "niemi", "eomichang", "ssangnom", "ssangnyeon", "dwaejyeo", "kkeojyeo", "geojiggap",
    # Japanese
    "kusoyaro", "kusottare", "kuso", "baka", "bakayaro", "chikusho", "temee", "kisama", "yariman", "manko", "chinko", "chinpo",
    "shinejap", "gaijinkuso",
    # Chinese (pinyin)
    "caonima", "caonimabi", "shabi", "tamade", "wocao", "woricao", "jiba", "biaozi", "hundan", "wangbadan", "wangba", "sb",
    "qunima", "gunima", "diaosi",
    # Hindi and Urdu
    "chutiya", "chutia", "bhenchod", "behenchod", "bhencho", "madarchod", "maderchod", "bhosdike", "bhosdi", "gandu", "lund",
    "randi", "harami", "haramzada", "kutta", "kamina",
    # Tagalog, Indonesian, Malay, Vietnamese
    "putangina", "tangina", "pukinangina", "gago", "tarantado", "bangsat", "anjing", "kontol", "memek", "ngentot", "babi",
    "pukimak", "lancau", "duma", "dumamay", "dume", "dcm", "vcl", "concac", "dit",
    # Arabic, Persian, Russian, Thai typed in English letters
    "sharmouta", "sharmuta", "kos", "kosomak", "kuskhtak", "ayir", "zebi", "kir", "kooni", "jende", "suka", "blyat", "blyad",
    "pizdec", "pizda", "huy", "hui", "ebat", "mudak", "kuay", "hee", "yed",
    # Slurs and hate
    "nazi", "hitler", "heil", "kkk", "nigga", "nigger", "negro", "chink", "gook", "jap", "wetback", "tranny", "retard",
    "isis", "jihad",
]
# Short romanised words that are common syllables elsewhere: only whole.
WHOLE |= {"kos", "kir", "huy", "hui", "hee", "yed", "dit", "duma", "dume", "dcm", "vcl", "babi", "suka", "ayir", "zebi",
          "kutta", "jap", "heil", "isis", "gago", "kooni", "jende", "kuay", "jiba", "wangba", "anjing", "harami", "kamina"}

# Words that are also places, given names or syllables of other words: only whole.
WHOLE |= {"randi", "marica", "marhat", "guro", "ecchi", "ebat", "temee", "negro", "bimbo", "mong", "tanga", "pano", "bobo",
          "duma", "kamina", "hui", "kut"}

# Names that would match a word above and are fine.
ALLOW = ["scunthorpe", "therapist", "shitake", "shiitake", "kshitij", "cocktail", "peacock", "hancock", "dickens", "sussex",
         "essex", "middlesex", "analysis", "analyst", "cassandra", "assassin", "passion", "classic", "titan", "titanic",
         "grape", "drape", "scrape", "spice", "spicy", "button", "butter", "raccoon", "tycoon", "document", "cucumber",
         "pakistan", "mongolia", "among", "spoon", "scatter", "kosmos", "kirk", "kira", "hitlist"]

RESERVED_ANYWHERE = ["admin", "bokki", "official", "moderator", "support", "appstore", "apple", "anthropic", "claude"]
RESERVED_WHOLE = ["mod", "mods", "staff", "root", "system", "help", "team", "null", "undefined", "anonymous", "deleted",
                  "owner", "dev", "test", "server", "api", "www"]


# List entries that are everyday words or given names in English or the language itself, left out.
DROP = {"tanga", "pano", "bobo", "duma", "kamina", "hui", "regina", "amador", "gotten", "gerber", "bander", "aranha", "ariano", "aborto", "belino", "brinca", "concha", "drogas",
        "tirare", "pallit", "kloten", "bekken", "sadico", "comer", "anita", "franc", "folle", "balle", "barom", "corno", "burro",
        "bitte", "gerbe", "regina", "fittig", "amciga", "amcigi", "girlon", "idiota", "toeter", "wippen", "poppen", "piesen",
        "padulo", "nainti", "paskoa", "tavara", "pipari"}


def fold(word: str) -> str:
    word = "".join(FOLD.get(c, c) for c in word.lower())
    word = unicodedata.normalize("NFKD", word)
    word = "".join(c for c in word if not unicodedata.combining(c))
    word = "".join(LEET.get(c, c) for c in word)
    return re.sub(r"[^a-z]", "", word)


def main() -> None:
    folder = Path(sys.argv[1])
    anywhere: set[str] = set()
    whole: set[str] = set()
    for language in LANGUAGES:
        for line in (folder / f"{language}.txt").read_text(encoding="utf-8").splitlines():
            if not line.strip() or not line.isascii() and fold(line) == "":
                continue
            word = fold(line)
            if len(word) < 2 or word in DROP or (language != "en" and len(word) <= 3):
                continue
            # Short words of other languages are common syllables in English names.
            if word in WHOLE or len(word) <= (3 if language == "en" else 5):
                whole.add(word)
            else:
                anywhere.add(word)
    for word in ROMANISED:
        (whole if word in WHOLE or len(word) <= 3 else anywhere).add(fold(word))
    whole -= anywhere
    allow = sorted({fold(w) for w in ALLOW})
    out = {
        "version": 1,
        "source": "LDNOOBW (CC BY 4.0) Latin-script lists and BOKKI Filter's romanised words. Made by Scripts/make_name_rules.py.",
        "leet": LEET,
        "fold": FOLD,
        "anywhere": sorted(anywhere),
        "whole": sorted(whole),
        "allow": allow,
        "reservedAnywhere": sorted(fold(w) for w in RESERVED_ANYWHERE),
        "reservedWhole": sorted(fold(w) for w in RESERVED_WHOLE),
    }
    path = Path(__file__).resolve().parent.parent / "Shared" / "name-rules.json"
    path.write_text(json.dumps(out, ensure_ascii=False, indent=0) + "\n", encoding="utf-8")
    print(f"{len(anywhere)} anywhere, {len(whole)} whole, {len(allow)} allowed -> {path}")


if __name__ == "__main__":
    main()

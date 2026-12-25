"""The names on a hoarder's shelves: thousands of them, none of a real title.

A library this size cannot come from a catalogue: asking for five thousand
titles at every build is rude, and an answer that changes makes another house.
So the names are made here, always the same ones, in the scripts a big library
really holds. What a screen gets wrong is mostly in a name, so the ones that are
known to be trouble are written out, one by one, in [ODD].
"""

from __future__ import annotations

import random
import re
from collections.abc import Iterator

#: Two halves for each language, and how they are joined. The number is the
#: language's in both arrs, which agree on these and not on the rest: where a
#: script's own is not among them, the title is filed under English.
_WORDS: tuple[tuple[int, str, tuple[str, ...], tuple[str, ...]], ...] = (
    (1, "The {} {}", ("Silent", "Last", "Crimson", "Hollow", "Second", "Paper",
                      "Midnight", "Broken", "Golden", "Distant", "Iron", "Quiet"),
     ("Harbor", "Orchard", "Witness", "Machine", "Winter", "Promise", "Garden",
      "Signal", "Kingdom", "Passenger", "Letter", "Horizon", "Tenant")),
    (1, "{} of {}", ("Daughters", "Shadows", "Echoes", "A History", "Children",
                     "The Keeper", "Rivers", "The End"),
     ("Ash", "Salt", "Marlow Street", "the North", "Tomorrow", "Glass",
      "the Long Summer", "Nobody", "Saint Elmo")),
    (5, "{} {}", ("Il giardino", "La notte", "L'ultima estate", "Il silenzio",
                  "La casa", "Le stagioni"),
     ("dei limoni", "in fondo al mare", "di mio padre", "sul mare", "senza finestre",
      "della città", "che verrà")),
    (4, "{} {}", ("Der Himmel", "Das Schweigen", "Die Rückkehr", "Der Schatten",
                  "Die Straße"),
     ("über Lübeck", "der Bäume", "des Königs", "im Übermorgen", "nach Süden",
      "aus Glas")),
    (2, "{} {}", ("L'été", "La forêt", "Le garçon", "Une nuit", "Les fenêtres"),
     ("de l'autre côté", "sous la neige", "à Besançon", "sans étoiles", "du château",
      "d'à côté")),
    (3, "{} {}", ("El corazón", "La señora", "Los años", "Un niño", "La montaña"),
     ("del río", "de la mañana", "sin dueño", "y el león", "sin regreso")),
    (8, "{}{}", ("夏の", "最後の", "静かな", "東京", "雪と", "名もなき"),
     ("約束", "図書館", "物語", "海岸線", "列車", "夜明け", "庭")),
    (10, "{}{}", ("长安的", "消失的", "无声", "北方的", "红色"),
     ("灯火", "河流", "证人", "来信", "花园", "冬天")),
    (21, "{} {}", ("푸른", "마지막", "조용한", "서울의", "잊혀진"),
     ("바다", "편지", "정원", "겨울", "약속", "밤")),
    (11, "{} {}", ("Последний", "Тихий", "Северный", "Забытый", "Стеклянный"),
     ("поезд", "берег", "город", "сад", "свидетель", "рассвет")),
    (1, "{} {}", ("حديقة", "رسالة", "بيت", "طريق"),
     ("الليمون", "الشتاء", "الغريب", "البحر", "الصمت")),
    (1, "{} {}", ("הגן", "הלילה", "המכתב", "הבית"),
     ("האחרון", "השקט", "האבוד", "הישן")),
    (1, "{} {}", ("Ο κήπος", "Η νύχτα", "Το γράμμα", "Ο δρόμος"),
     ("της θάλασσας", "του χειμώνα", "της σιωπής", "του ξένου")),
    (1, "{}{}", ("บ้าน", "จดหมาย", "สวน", "คืน"),
     ("แห่งความเงียบ", "ริมทะเล", "สุดท้าย", "ในฤดูหนาว")),
    (1, "{} {}", ("आख़िरी", "ख़ामोश", "लाल", "बेनाम"),
     ("शहर", "चिट्ठी", "समंदर", "बाग़ीचा", "वादा")),
)

#: How often each of the rows above comes up: a shelf is mostly in English.
_WEIGHTS = (26, 16, 7, 6, 6, 5, 9, 5, 5, 5, 2, 2, 2, 2, 2)

LONGEST = (
    "The Improbable and Largely Unverified Account of How the Entire Village of "
    "Saint-Rémy-en-Bouzemont-Saint-Genest-et-Isson Lost Its Only Bridge, Found "
    "Three Others, and Refused Every One of Them on Principle: Part Two, "
    "the Extended Anniversary Edition with the Lost Reel"
)

#: Trouble, by name. Each is a title of the house, in this order, before the
#: made ones: a test can ask for any of them.
ODD: tuple[str, ...] = (
    LONGEST,
    # No space to break a line at.
    "Donaudampfschifffahrtsgesellschaftskapitänswitwenrentenauszahlungsstelle",
    "東京都千代田区丸の内一丁目九番一号東京駅八重洲北口改札前午前五時四十八分発始発列車を待つ人々の物語",
    # From right to left, alone and with Latin inside it.
    "الطريق الطويل إلى المدينة التي لم يعد يذكرها أحد",
    "בית מספר 7 (Director's Cut) והגן האבוד",
    # One sign, and only signs.
    "M",
    "9",
    "?",
    "…",
    "1917.2",
    # What a page, a query or a path could take for its own.
    "<b>Bold</b> & \"Quoted\" 'Movie' \\ 100% / Half",
    "null",
    "Untitled Sequel",
    # Marks that are one letter in several pieces, and pictures.
    "Cre\u0300me Bru\u0302le\u0301e: Une Ze\u0301brure",
    "Ẕ̸̢a̷l̶g̵o̴ ̸R̷i̵s̶i̴n̷g̸",
    "👩‍👩‍👧‍👦 Family Night 🎬🍿",
    "Ａ　Ｆｕｌｌｗｉｄｔｈ　Ｔｉｔｌｅ",
    "Tiếng Việt: Ngày Xửa Ngày Xưa Ở Đường Nguyễn Huệ",
)


def titles(seed: int, odd: tuple[str, ...] = ODD) -> Iterator[tuple[str, int]]:
    """Names for ever, with their language: the odd ones, then the made ones.

    Names repeat, as remakes do: the year tells them apart, not the title.
    """
    draw = random.Random(seed)
    yield from ((title, 1) for title in odd)
    while True:
        language, shape, first, second = draw.choices(_WORDS, _WEIGHTS)[0]
        title = shape.format(draw.choice(first), draw.choice(second))
        if draw.random() < 0.12:
            title += draw.choice((" II", " 3", ": Origins", " (Extended)", " Redux"))
        yield title, language


def clean(title: str) -> str:
    """The title as the arrs compare it: letters and digits, and nothing else."""
    return re.sub(r"[\W_]+", "", title.lower()) or title


def sorted_as(title: str) -> str:
    return re.sub(r"^(the|a|an) ", "", title.lower())


def in_a_path(title: str) -> str:
    """The title as a folder: no sign a file system refuses, and not too long."""
    name = re.sub(r'[<>:"/\\|?*\x00-\x1f]', "", title).strip(" .") or "Untitled"
    # A name is measured in bytes, and a letter can be four of them.
    while len(name.encode()) > 150:
        name = name[:-1]
    return name.strip(" .")


def release(title: str, tail: str) -> str:
    """The title as somebody names a release of it."""
    name = re.sub(r"\W+", ".", in_a_path(title)).strip(".")
    return f"{name or 'Untitled'}.{tail}"

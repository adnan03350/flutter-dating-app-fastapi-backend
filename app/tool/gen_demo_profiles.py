"""Generates DEVELOPMENT-ONLY fictional demo profiles -> assets/demo/profiles.json (deterministic).

Every person here is fictional. Portraits for the first 16 come from AI-generated sample images supplied by the
project owner (cropped into assets/demo/photos); the rest use generated gradient avatars. Nothing here is ever
sent to the backend or inserted into a database.

    python tool/gen_demo_profiles.py
"""
import json
import random
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
PHOTOS = ROOT / "assets" / "demo" / "photos"
rng = random.Random(20261013)

INTERESTS = ["travel", "hiking", "cooking", "music", "fitness", "reading", "art", "gaming", "photography", "movies",
             "dancing", "yoga", "coffee", "pets", "tech", "fashion"]
VALUES = ["honesty", "kindness", "ambition", "family", "adventure", "humor", "faith", "growth"]
INTENTIONS = ["serious_relationship", "long_term_partner", "casual_dating", "friendship", "open_to_marriage", "still_exploring"]
LIFE = {"smoking": ["Never", "Socially"], "drinking": ["Never", "Socially", "Regularly"], "fitness": ["Sometimes", "Often", "Daily"],
        "pets": ["None", "Dog", "Cat"], "children": ["Want someday", "Don't want", "Have"]}
PROMPTS = [("A perfect first date is…", ["a long walk and the best coffee in town", "cooking something ambitious together", "a tiny live-music bar", "a sunrise hike and breakfast after"]),
           ("I'm weirdly good at…", ["finding the best street food in any city", "remembering song lyrics from 2009", "parallel parking on the first try", "making playlists for every mood"]),
           ("The way to my heart is…", ["thoughtful little surprises", "being honest even when it's awkward", "a shared sense of humour", "showing up on time and being kind"])]
BIO = ["{a} by day, {b} fan by night. Looking for someone who {c}.", "Big on {a} and {b}. Happiest when {c}.",
       "Part-time dreamer, full-time {a} enthusiast. Hoping to meet someone who {c}.", "{a}, {b}, and good conversation. I {c}."]
TAIL = ["laughs easily", "is curious about the world", "values honesty", "likes spontaneous plans", "enjoys slow Sundays", "can plan a great weekend"]

# (name, age-ish, city, gender identities, photo) — first 16 correspond to the supplied sample portraits.
PHOTO_PEOPLE = [
    ("Sophia", "New York, USA", ["woman"], "sophia"), ("Emma", "London, UK", ["woman"], "emma"),
    ("Isabella", "Toronto, Canada", ["woman"], "isabella"), ("Mia", "Sydney, Australia", ["woman"], "mia"),
    ("Olivia", "Los Angeles, USA", ["woman"], "olivia"), ("Ava", "Berlin, Germany", ["woman"], "ava"),
    ("Lily", "Paris, France", ["woman"], "lily"), ("Chloe", "Dubai, UAE", ["woman"], "chloe"),
    ("Arjun", "Mumbai, India", ["man"], "arjun"), ("David", "New York, USA", ["man"], "david"),
    ("Liam", "London, UK", ["man"], "liam"), ("Noah", "Sydney, Australia", ["man"], "noah"),
    ("Ethan", "Toronto, Canada", ["man"], "ethan"), ("Lucas", "Berlin, Germany", ["man"], "lucas"),
    ("Mateo", "Madrid, Spain", ["man"], "mateo"), ("Daniel", "Los Angeles, USA", ["man"], "daniel"),
]
OTHER = [
    ("Zara", "Karachi, Pakistan", ["woman"]), ("Hannah", "Dublin, Ireland", ["woman"]), ("Priya", "Bengaluru, India", ["woman"]),
    ("Nora", "Oslo, Norway", ["woman"]), ("Camila", "Mexico City, Mexico", ["woman"]), ("Yuki", "Tokyo, Japan", ["woman"]),
    ("Amara", "Lagos, Nigeria", ["woman"]), ("Elena", "Rome, Italy", ["woman"]),
    ("Omar", "Cairo, Egypt", ["man"]), ("Felix", "Vienna, Austria", ["man"]), ("Rohan", "Delhi, India", ["man"]),
    ("Gabriel", "Lisbon, Portugal", ["man"]), ("Hamza", "Lahore, Pakistan", ["man"]), ("Sven", "Stockholm, Sweden", ["man"]),
    ("Kenji", "Osaka, Japan", ["man"]), ("Tomás", "Buenos Aires, Argentina", ["man"]),
    ("Sam", "Brooklyn, USA", ["non_binary"]), ("River", "Portland, USA", ["non_binary"]), ("Alex", "Amsterdam, Netherlands", ["non_binary"]),
    ("Jules", "Montréal, Canada", ["non_binary"]), ("Quinn", "Melbourne, Australia", ["non_binary"]),
    ("Maya", "Cape Town, South Africa", ["woman", "transgender"]), ("Leila", "Istanbul, Turkey", ["woman", "transgender"]),
    ("Theo", "Manchester, UK", ["man", "transgender"]),
]


def tighter(src: Path, dst: Path):
    im = Image.open(src)
    w, h = im.size
    box = (int(w * 0.14), int(h * 0.02), int(w * 0.86), int(h * 0.74))
    im.crop(box).resize((w, int(w * (box[3] - box[1]) / (box[2] - box[0]))), Image.LANCZOS).save(dst, quality=92)


def person(i, name, city, gender, photo):
    r = random.Random(i * 7919)
    interests = r.sample(INTERESTS, r.randint(3, 6))
    interested = {"woman": [["man"], ["man", "woman"], ["woman"]], "man": [["woman"], ["woman", "man"], ["man"]]}.get(
        gender[0] if "transgender" not in gender else gender[0], [["everyone"]])
    interested = r.choice(interested) if gender[0] != "non_binary" else r.choice([["everyone"], ["non_binary", "woman"], ["non_binary", "man"]])
    if i % 9 == 4:
        interested = ["everyone"]
    photos = []
    if photo:
        photos.append(f"assets/demo/photos/{photo}.jpg")
        if i % 4 == 0:  # a few get a second (tighter) crop of the same portrait for carousel testing
            tighter(PHOTOS / f"{photo}.jpg", PHOTOS / f"{photo}_2.jpg")
            photos.append(f"assets/demo/photos/{photo}_2.jpg")
    prompts = [{"question": q, "answer": r.choice(a)} for q, a in r.sample(PROMPTS, 2)]
    bio = r.choice(BIO).format(a=interests[0], b=interests[1], c=r.choice(TAIL))
    return {
        "id": -(1001 + i), "demo": True, "display_name": name, "age": r.randint(21, 38), "city": city,
        "bio": bio, "gender_identities": gender, "interested_in": interested,
        "age_min": 21, "age_max": r.choice([35, 40, 45, 99]),
        "relationship_intention": r.choice(INTENTIONS), "interests": interests,
        "values": r.sample(VALUES, r.randint(2, 4)),
        "lifestyle": {k: r.choice(v) for k, v in r.sample(list(LIFE.items()), 3)},
        "prompts": prompts, "photos": photos, "distance_km": round(r.uniform(0.8, 90), 1),
        "offset": [round(r.uniform(-1, 1), 3), round(r.uniform(-1, 1), 3)],
        "active_hours_ago": r.choice([0, 1, 2, 5, 24, 72, 200]),
        "personality": {"love_language": r.choice(["Words", "Quality time", "Gifts", "Acts of service", "Touch"]),
                        "energy": r.choice(["Introvert", "Ambivert", "Extrovert"])},
        "visibility": {"gender": "public" if i % 3 else "hidden", "orientation": "hidden", "pronouns": "hidden"},
        "verified": False,
    }


people = [(n, c, g, p) for n, c, g, p in PHOTO_PEOPLE] + [(n, c, g, None) for n, c, g in OTHER]
out = [person(i, *p) for i, p in enumerate(people)]
(ROOT / "assets" / "demo" / "profiles.json").write_text(json.dumps({
    "_notice": "DEVELOPMENT ONLY. Every profile is fictional. Never ship enabled in production; never send to a backend.",
    "profiles": out}, indent=1, ensure_ascii=False), encoding="utf-8")
print(len(out), "profiles;", sum(1 for p in out if p["photos"]), "with photos;", sum(len(p["photos"]) > 1 for p in out), "with 2 photos")

"""Build the offline score index from FuelEconomy.gov's vehicles.csv.zip.

Usage: python3 Tools/build_performance.py /path/to/vehicles.csv.zip
The app never calls this script or the source website at runtime.
"""
import csv
import io
import json
import re
import statistics
import sys
import zipfile
from collections import Counter, defaultdict
from pathlib import Path

RESOURCES = Path(__file__).resolve().parents[1] / "App" / "Resources"
# Original game-rating templates, in tenths out of ten.
TEMPLATES = {
    "car": (56, 51, 67, 27, 49), "small": (49, 48, 69, 24, 40),
    "sport": (81, 79, 85, 19, 49), "suv": (55, 51, 54, 65, 75),
    "pickup": (49, 47, 45, 72, 88), "van": (45, 42, 49, 35, 70),
    "electric": (66, 77, 71, 27, 56), "electricSUV": (62, 71, 61, 55, 73)
}
CHINESE_TYPES = {
    "suv": "宋|宋 PLUS|唐|元|元 PLUS|S6|M5|M7|M8|M9|L6|L7|L8|L9",
    "electricSUV": "YU7|ES6|ES7|ES8|EC6|EC7|G6|G9|C10|C11|C16|7X|i8|i6|N7|N8",
    "electric": "SU7|汉|秦|秦 PLUS|秦 L|海豹|ET5|ET5T|ET7|ET9|P5|P7|P7i|C01|001|007|Z9",
    "small": "海鸥|海豚|T03", "van": "MEGA|009|D9|X9"
}
SEGMENTS = {model.casefold(): kind for kind, names in CHINESE_TYPES.items() for model in names.split("|")}
CHINESE_MAKES = {"AITO", "BYD", "Denza", "Leapmotor", "Li Auto", "NIO", "XPeng", "Xiaomi", "Zeekr"}
SPORT_MAKES = {"Ferrari", "Bugatti", "Lamborghini", "Koenigsegg", "Pagani", "McLaren", "Aston Martin"}
FIELDS = ("speed", "acceleration", "road", "offRoad", "strength")


def key(text):
    return re.sub(r"[\W_]+", " ", text.casefold()).strip()


# Body styles for common series whose names differ between markets.
STYLE_EXAMPLES = {
    "suv": "GLA|GLB|GLC|GLE|GLS|GLK|G-Class|Maybach GLS|Wrangler Rubicon 392|Qashqai|Patrol|Pajero|Land Cruiser Prado|Touareg|T-Cross|T-Roc|X6M|Q2|Q7|Song S7|Emgrand X7|Gx7|Haval H3|Haval H5|C3 Aircross|C5 Aircross|GLC Coupe|Countryman|DS 7|3008|4008|5008|C-HR|Kodiaq|Kamiq|Tivoli|Duster",
    "pickup": "F-150|F-150 Raptor|Super Duty|Fengjun 6|Wingle 5|Amarok|1500 REV|2500/3500|3500",
    "small": "Polo|Up!|Aygo|Picanto|F0|Swift Sport|Alto|Panda|Corsa|A1|Clio|C1|C3|A290|Giulietta|Ypsilon",
    "sport": "NSX Type S|A110|Civic Type R|GT-R Nismo|GR86|MX-5 Miata|Camaro ZL1|Mustang Shelby GT500|Elise S3|Exige S3|RS5|RS6 Avant|RS7|GT Black Series|C63|E63|Golf GTI|X Bow|Challenger SRT Hellcat|CT5-V Blackwing|Giulia Quadrifoglio|GT 4-Door|Roadster",
    "electricSUV": "R2|e-tron SUV|Eletre|ID.5|EQA|Enyaq iV",
    "electric": "ID.3|Born|Zoe|Cyberster|Megane E-Tech",
    "van": "Alphard|Previa|Carnival|Gl8|Sharan|Touran|Transporter|Vito|Viano|G10|S Max|2 Series Active Tourer"
}
COMMON_STYLES = {key(name): kind for kind, names in STYLE_EXAMPLES.items() for name in names.split("|")}


def body_type(make, model, vclass):
    vclass = vclass.lower()
    if "pickup" in vclass:
        return "pickup"
    if "van" in vclass:
        return "van"
    if "utility" in vclass or "special purpose" in vclass:
        return "suv"
    if make in CHINESE_MAKES and model.casefold() in SEGMENTS:
        return SEGMENTS[model.casefold()]
    if make in SPORT_MAKES or "two seaters" in vclass:
        return "sport"
    if key(model) in COMMON_STYLES:
        return COMMON_STYLES[key(model)]
    if not vclass and make in {"Haval", "Land Rover", "Jeep"}:
        return "suv"
    if not vclass and make in {"TVR", "Mercedes-AMG"}:
        return "suv" if model == "G63" else "sport"
    if "compact" in vclass:
        return "small"
    return "car"


def rate(make, model, matches):
    vehicle_class = Counter(row["VClass"] for row in matches).most_common(1)
    kind = body_type(make, model, vehicle_class[0][0] if vehicle_class else "")
    speed, acceleration, road, off_road, strength = TEMPLATES[kind]
    if matches:
        electric = sum(row["fuelType1"] == "Electricity" for row in matches) / len(matches)
        all_wheel = sum("4-Wheel" in row["drive"] or "All-Wheel" in row["drive"] for row in matches) / len(matches)
        liters = [float(row["displ"]) for row in matches if row["displ"]]
        engine = max(-1, min(4, statistics.median(liters) - 2)) if liters else 0
        speed += engine * 4 + electric * 4
        acceleration += engine * 5 + electric * 17 + all_wheel * 3
        road += all_wheel * 3
        off_road += all_wheel * 12
        strength += engine * 1.5
    return dict(zip(FIELDS, (int(max(0, min(100, round(value)))) for value in (speed, acceleration, road, off_road, strength))),
                basis="archive" if matches else "segment" if kind != "car" else "generic")


def main(archive):
    classes = json.loads((RESOURCES / "class_mapping.json").read_text())
    dictionary = json.loads((RESOURCES / "zh_catalog.json").read_text())
    entries = dictionary["models"]
    labels = {(e["make"], key(alias)): e["name"] for e in entries for alias in [e["name"], *e["aliases"]]}
    makes = defaultdict(list)
    with zipfile.ZipFile(archive) as zipped, zipped.open("vehicles.csv") as source:
        for row in csv.DictReader(io.TextIOWrapper(source, encoding="utf-8-sig")):
            row["_model"] = key(row["model"])
            makes[key(row["make"])].append(row)

    def match(make, names, start=0, end=9999):
        # Only whole model names or model-name prefixes followed by a trim token.
        names = {key(re.sub(r"\s*\([^)]*\)$", "", n)) for n in names} - {""}
        return [r for r in makes[key(make)] if start <= int(r["year"]) <= end and
                any(r["_model"] == n or r["_model"].startswith(n + " ") for n in names)]

    by_class = {}
    aliases = defaultdict(set)
    for row in classes:
        make, name = row["make"], row["model"]
        if make == "_background":
            continue
        series = labels.get((make, key(name)), name)
        aliases[make, series].add(name)
        rows = match(make, [name], row["year_start"] or 0, row["year_end"] or 9999)
        by_class[row["class_name"]] = rate(make, series, rows)
    for entry in entries:
        aliases[entry["make"], entry["name"]].update([entry["name"], *entry["aliases"]])
    by_series = defaultdict(dict)
    for (make, name), candidates in sorted(aliases.items()):
        by_series[make][name] = rate(make, name, match(make, candidates))
    output = {"byClass": by_class, "bySeries": by_series}
    (RESOURCES / "performance.json").write_text(json.dumps(output, ensure_ascii=False, separators=(",", ":")) + "\n")
    print("Model-generations:", len(by_class), Counter(v["basis"] for v in by_class.values()))
    print("Model series:", len(aliases))


if __name__ == "__main__":
    main(sys.argv[1])

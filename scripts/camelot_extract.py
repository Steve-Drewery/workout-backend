import argparse
import json
import re
import sys
from typing import Dict, List, Optional

import camelot


NUMBER_RANGE_PATTERN = re.compile(r"\d+(?:\.\d+)?(?:\s*(?:to|-)\s*\d+(?:\.\d+)?)?")
SINGLE_NUMBER_PATTERN = re.compile(r"\d+(?:\.\d+)?")


def sanitize_cell(value) -> str:
    if value is None:
        return ""
    text = str(value)
    text = text.replace("\r\n", "\n").replace("\r", "\n")
    parts = [part.strip() for part in text.split("\n")]
    return "\n".join(part for part in parts if part)


def parse_range(value: Optional[str], integer: bool) -> Optional[Dict[str, float]]:
    if not value:
        return None
    numbers = SINGLE_NUMBER_PATTERN.findall(value)
    if not numbers:
        return None
    if integer:
        values = [int(float(n)) for n in numbers]
    else:
        values = [float(n) for n in numbers]
    return {"min": min(values), "max": max(values)}


def parse_rpe(value: Optional[str]) -> Optional[float]:
    if not value:
        return None
    try:
        numeric = float(value)
    except ValueError:
        return None
    if numeric <= 0 or numeric > 10:
        return None
    return int(numeric) if numeric.is_integer() else numeric


def parse_fallback_row(text: str) -> Dict[str, Optional[str]]:
    # Attempt to split combined row (all data in first column)
    pattern = re.compile(
        r"^(?P<name>.+?)"
        r"(?:\s+(?P<weight>\d+(?:\.\d+)?(?:\s*(?:to|-)\s*\d+(?:\.\d+)?)?))?"
        r"\s+(?P<sets>\d+(?:\s*(?:to|-)\s*\d+)?)"
        r"\s+(?P<reps>\d+(?:\s*(?:to|-)\s*\d+)?)"
        r"\s+(?P<rpe>\d+(?:\.\d+)?)"
        r"(?:\s+(?P<notes>.*))?$"
    )
    match = pattern.match(text.strip())
    if not match:
        return {}
    return match.groupdict()


def parse_exercise_row(name: str, weight_val: str, sets_val: str, reps_val: str, rpe_val: str, notes_val: str) -> Optional[Dict]:
    if not any([weight_val, sets_val, reps_val, rpe_val]) and re.search(r"\d", name):
        fallback = parse_fallback_row(name)
        if fallback:
            name = fallback.get("name", "").strip()
            weight_val = fallback.get("weight", "") or weight_val
            sets_val = fallback.get("sets", "") or sets_val
            reps_val = fallback.get("reps", "") or reps_val
            rpe_val = fallback.get("rpe", "") or rpe_val
            notes_val = fallback.get("notes", "") or notes_val

    weight_range = parse_range(weight_val, integer=False)
    sets_range = parse_range(sets_val, integer=True)
    reps_range = parse_range(reps_val, integer=True)
    rpe_value = parse_rpe(rpe_val)
    notes = notes_val.strip() if notes_val else None

    if not any([sets_range, reps_range, weight_range, rpe_value, notes]):
        return None

    sets_min = sets_range["min"] if sets_range else None
    sets_max = sets_range["max"] if sets_range else None
    reps_min = reps_range["min"] if reps_range else None
    reps_max = reps_range["max"] if reps_range else None
    weight_min = weight_range["min"] if weight_range else None
    weight_max = weight_range["max"] if weight_range else None

    return {
        "name": name.strip(),
        "sets": sets_max,
        "sets_min": sets_min,
        "sets_max": sets_max,
        "reps": reps_max,
        "reps_min": reps_min,
        "reps_max": reps_max,
        "weight": weight_max,
        "weight_min": weight_min,
        "rpe": rpe_value,
        "notes": notes,
    }


def extract_tables(pdf_path: str, pages: str, flavor_preference: str):
    flavors: List[str]
    if flavor_preference == "auto":
        flavors = ["lattice", "stream"]
    else:
        flavors = [flavor_preference]

    for flavor in flavors:
        try:
            tables = camelot.read_pdf(pdf_path, pages=pages, flavor=flavor, strip_text="\n")
        except Exception:
            tables = []

        if getattr(tables, "n", 0) > 0:
            return tables
    return []


def build_structure(tables) -> Dict:
    result = {"weeks": []}
    current_week = None
    current_day = None

    for table in tables or []:
        for raw_row in table.df.values.tolist():
            row = [sanitize_cell(cell) for cell in raw_row]
            if all(not cell for cell in row):
                continue

            name = row[0]

            # Check for "Deload" as a special week identifier
            # Assign it the next sequential week number to maintain PDF order
            if re.match(r"^deload\s*$", name, re.IGNORECASE):
                # Find the highest week number and add 1 for Deload
                max_week = max([wk["week"] for wk in result["weeks"]], default=0)
                week_num = max_week + 1
                current_week = next((wk for wk in result["weeks"] if wk.get("name") == "Deload"), None)
                if not current_week:
                    current_week = {"week": week_num, "days": [], "name": "Deload"}
                    result["weeks"].append(current_week)
                current_day = None
                continue

            week_match = re.match(r"^week\s*(\d+)", name, re.IGNORECASE)
            if week_match:
                week_num = int(week_match.group(1))
                current_week = next((wk for wk in result["weeks"] if wk["week"] == week_num), None)
                if not current_week:
                    current_week = {"week": week_num, "days": []}
                    result["weeks"].append(current_week)
                current_day = None
                continue

            day_match = re.match(r"^day\s*(\d+)", name, re.IGNORECASE)
            if day_match:
                day_num = int(day_match.group(1))
                if current_week is None:
                    continue
                current_day = next((dy for dy in current_week["days"] if dy["day"] == day_num), None)
                if not current_day:
                    current_day = {"day": day_num, "exercises": []}
                    current_week["days"].append(current_day)
                continue

            if not current_week or not current_day:
                continue

            if name.lower() in {"weight", "sets", "reps", "rpe", "notes"}:
                continue

            exercise = parse_exercise_row(
                name,
                row[1] if len(row) > 1 else "",
                row[2] if len(row) > 2 else "",
                row[3] if len(row) > 3 else "",
                row[4] if len(row) > 4 else "",
                row[5] if len(row) > 5 else "",
            )

            if exercise:
                current_day["exercises"].append(exercise)

    return result


def main():
    parser = argparse.ArgumentParser(description="Extract tables from PDF using Camelot.")
    parser.add_argument("pdf_path", help="Path to PDF file")
    parser.add_argument("--pages", default="all", help="Page range (Camelot format, default: all)")
    parser.add_argument(
        "--flavor",
        default="auto",
        choices=["auto", "lattice", "stream"],
        help="Camelot flavor to use (default: auto)",
    )

    args = parser.parse_args()

    tables = extract_tables(args.pdf_path, args.pages, args.flavor)
    structure = build_structure(tables)
    json.dump(structure, sys.stdout)


if __name__ == "__main__":
    main()


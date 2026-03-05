import json
from copy import deepcopy
from pathlib import Path


IN_PATH = Path(r"e:\Code\workout\workout-api\data\workout_plan_3blocks_15weeks_input.json")


DELOAD_WEEKS = {5, 10, 15}


LIFTS = {
    "Squat": {"one_rm": 105.0, "w1_first": 75.0, "w1_second": 62.5},
    "Bench": {"one_rm": 105.0, "w1_first": 75.0, "w1_second": 62.5},
    "Deadlift": {"one_rm": 150.0, "w1_first": 102.5, "w1_second": 87.5},
}


def round_to_2_5(x: float) -> float:
    # nearest 2.5kg (banker's rounding behavior is fine here because 1.25 boundaries
    # won't occur with these inputs; still, use round() on quotient).
    return round(x / 2.5) * 2.5


# Fixed 2.5 kg per week (user: "only be increasing by 2.5 each week")
STEP_KG = 2.5


def step_for(lift_name: str) -> float:
    return STEP_KG


def raw_week1_weights(lift_name: str) -> tuple[float, float]:
    return LIFTS[lift_name]["w1_first"], LIFTS[lift_name]["w1_second"]


def raw_weight_for_week(lift_name: str, week: int) -> tuple[float, float | None]:
    """
    Returns (first_raw, second_raw_or_none).

    Rules:
    - Weeks 5/10/15 are deload weeks => no second weight.
    - Block starts: week 6 starts at week 4 weights; week 11 starts at week 9 weights.
    - Within each block, weekly increment = 2.5 kg (both waves); rounded to nearest 2.5 kg.
    - Deload week weight = 80% of the *prior heavy week* (week 4 / 9 / 14) raw weight.
    """
    st = step_for(lift_name)
    w1_first, w1_second = raw_week1_weights(lift_name)

    # Helper: raw weights for the last heavy week of a block (week 4, 9, 14)
    def raw_for_heavy_week(heavy_week: int) -> tuple[float, float]:
        if heavy_week == 4:
            k = 3  # w1 + 3 steps
            return w1_first + k * st, w1_second + k * st
        if heavy_week == 9:
            # week 6 == week 4, then +3 steps to week 9
            base4_first, base4_second = raw_for_heavy_week(4)
            return base4_first + 3 * st, base4_second + 3 * st
        if heavy_week == 14:
            base9_first, base9_second = raw_for_heavy_week(9)
            return base9_first + 3 * st, base9_second + 3 * st
        raise ValueError(f"Unexpected heavy_week {heavy_week}")

    if week in DELOAD_WEEKS:
        heavy_week = {5: 4, 10: 9, 15: 14}[week]
        heavy_first, _heavy_second = raw_for_heavy_week(heavy_week)
        return heavy_first * 0.8, None

    if 1 <= week <= 4:
        k = week - 1
        return w1_first + k * st, w1_second + k * st

    if 6 <= week <= 9:
        base4_first, base4_second = raw_for_heavy_week(4)
        k = week - 6
        return base4_first + k * st, base4_second + k * st

    if 11 <= week <= 14:
        base9_first, base9_second = raw_for_heavy_week(9)
        k = week - 11
        return base9_first + k * st, base9_second + k * st

    raise ValueError(f"Week {week} not in expected ranges (1-15, excluding deload handling)")


def planned_weights(lift_name: str, week: int) -> tuple[float, float | None]:
    first_raw, second_raw = raw_weight_for_week(lift_name, week)
    first = round_to_2_5(first_raw)
    second = round_to_2_5(second_raw) if second_raw is not None else None
    return first, second


def enforce_lift_entries(exercises: list[dict], lift_name: str, week: int) -> list[dict]:
    first_w, second_w = planned_weights(lift_name, week)
    deload = week in DELOAD_WEEKS

    # Find all entries with this lift name
    indices = [i for i, e in enumerate(exercises) if e.get("name") == lift_name]
    if not indices:
        # Nothing to do; keep original list
        return exercises

    first_idx = indices[0]
    first_entry = exercises[first_idx]
    first_entry["target_weight"] = first_w
    first_entry["weight_unit"] = first_entry.get("weight_unit") or "kg"
    # Keep other keys (sets/reps/rpe/notes) as-is.

    if deload:
        # Remove any additional lift entries beyond the first
        out = []
        seen = 0
        for e in exercises:
            if e.get("name") == lift_name:
                seen += 1
                if seen == 1:
                    out.append(e)
                else:
                    continue
            else:
                out.append(e)
        return out

    # Non-deload: ensure second entry immediately after first
    second_entry = None

    if first_idx + 1 < len(exercises) and exercises[first_idx + 1].get("name") == lift_name:
        second_entry = exercises[first_idx + 1]
    else:
        # Try to reuse another existing lift entry later
        reuse_idx = next((i for i in indices[1:] if i > first_idx), None)
        if reuse_idx is not None:
            second_entry = exercises.pop(reuse_idx)
            exercises.insert(first_idx + 1, second_entry)
        else:
            second_entry = deepcopy(first_entry)
            exercises.insert(first_idx + 1, second_entry)

    second_entry["target_weight"] = second_w
    second_entry["weight_unit"] = second_entry.get("weight_unit") or "kg"

    # Remove any additional lift entries beyond these two
    out = []
    seen = 0
    for e in exercises:
        if e.get("name") == lift_name:
            seen += 1
            if seen <= 2:
                out.append(e)
            else:
                continue
        else:
            out.append(e)
    return out


def main() -> None:
    data = json.loads(IN_PATH.read_text(encoding="utf-8"))

    weeks = data.get("plan_data", {}).get("weeks", [])
    for week_obj in weeks:
        week_num = week_obj.get("week_number")
        if not isinstance(week_num, int):
            continue

        days = week_obj.get("days") or []
        for day_obj in days:
            exs = day_obj.get("exercises")
            if not isinstance(exs, list):
                continue

            # Enforce for each lift on any day it appears
            for lift_name in ("Squat", "Bench", "Deadlift"):
                if any(e.get("name") == lift_name for e in exs if isinstance(e, dict)):
                    exs = enforce_lift_entries(exs, lift_name, week_num)
            day_obj["exercises"] = exs

    IN_PATH.write_text(json.dumps(data, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()


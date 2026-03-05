"""
Validate main-lift data in workout_plan_3blocks_15weeks_input.json:
- Second set weight must be less than first set weight (when two entries).
- Non-deload weeks: exactly 2 entries per main lift; deload weeks 5/10/15: exactly 1.
- Progression: +2.5 kg per week within block; week 6 = week 4, week 11 = week 9; deload at 80% of prior heavy.
"""
import json
from pathlib import Path

IN_PATH = Path(r"e:\Code\workout\workout-api\data\workout_plan_3blocks_15weeks_input.json")
DELOAD_WEEKS = {5, 10, 15}
MAIN_LIFTS = ("Squat", "Bench", "Deadlift")

# Expected (first, second or None) per lift per week (from rectify logic with STEP_KG=2.5)
def expected_weights():
    w1 = {"Squat": (75, 62.5), "Bench": (75, 62.5), "Deadlift": (102.5, 87.5)}
    step = 2.5
    out = {}
    for lift in MAIN_LIFTS:
        f, s = w1[lift]
        for week in range(1, 16):
            if week in DELOAD_WEEKS:
                # 80% of prior heavy week first weight
                if week == 5:
                    hf = f + 3 * step
                elif week == 10:
                    hf = f + 6 * step
                else:
                    hf = f + 9 * step
                out[(lift, week)] = (round(hf * 0.8 / 2.5) * 2.5, None)
            elif 1 <= week <= 4:
                k = week - 1
                out[(lift, week)] = (f + k * step, s + k * step)
            elif 6 <= week <= 9:
                base_f, base_s = f + 3 * step, s + 3 * step
                k = week - 6
                out[(lift, week)] = (base_f + k * step, base_s + k * step)
            else:  # 11-14
                base_f, base_s = f + 6 * step, s + 6 * step
                k = week - 11
                out[(lift, week)] = (base_f + k * step, base_s + k * step)
    return out


def main():
    data = json.loads(IN_PATH.read_text(encoding="utf-8"))
    expected = expected_weights()
    weeks = data.get("plan_data", {}).get("weeks", [])
    errors = []

    for week_obj in weeks:
        week_num = week_obj.get("week_number")
        if not isinstance(week_num, int):
            continue
        days = week_obj.get("days") or []
        for day_obj in days:
            day_num = day_obj.get("day_number")
            exs = day_obj.get("exercises") or []
            for lift in MAIN_LIFTS:
                entries = [(i, e) for i, e in enumerate(exs) if isinstance(e, dict) and e.get("name") == lift]
                if not entries:
                    continue
                exp_first, exp_second = expected[(lift, week_num)]
                deload = week_num in DELOAD_WEEKS
                if deload:
                    if len(entries) != 1:
                        errors.append(f"Week {week_num} Day {day_num} {lift}: expected 1 entry (deload), got {len(entries)}")
                    w = entries[0][1].get("target_weight")
                    if w is not None and abs(w - exp_first) > 0.01:
                        errors.append(f"Week {week_num} Day {day_num} {lift}: weight {w} expected {exp_first}")
                else:
                    if len(entries) != 2:
                        errors.append(f"Week {week_num} Day {day_num} {lift}: expected 2 entries, got {len(entries)}")
                    if len(entries) >= 1:
                        w1 = entries[0][1].get("target_weight")
                        if w1 is not None and abs(w1 - exp_first) > 0.01:
                            errors.append(f"Week {week_num} Day {day_num} {lift} 1st: weight {w1} expected {exp_first}")
                    if len(entries) >= 2:
                        w2 = entries[1][1].get("target_weight")
                        if w2 is not None and abs(w2 - exp_second) > 0.01:
                            errors.append(f"Week {week_num} Day {day_num} {lift} 2nd: weight {w2} expected {exp_second}")
                        if w2 is not None and entries[0][1].get("target_weight") is not None and w2 >= entries[0][1].get("target_weight"):
                            errors.append(f"Week {week_num} Day {day_num} {lift}: 2nd weight ({w2}) must be < 1st")

    if errors:
        for e in errors:
            print(e)
        print(f"\nTotal: {len(errors)} irregularities.")
    else:
        print("No irregularities found. All main-lift weights and structure are correct.")


if __name__ == "__main__":
    main()

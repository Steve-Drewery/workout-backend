#!/usr/bin/env ruby
# Generates workout plan JSON: 3 blocks × 5 weeks × 5 workouts per week (15 weeks total).
# Run: ruby data/generate_plan_json.rb > data/workout_plan_3blocks_15weeks_input.json

def ex(name, sets:, reps:, rpe: nil, target_weight: nil, notes: nil)
  h = { "name" => name, "sets" => sets, "reps" => reps, "weight_unit" => "kg" }
  h["rpe"] = rpe if rpe
  h["target_weight"] = target_weight if target_weight
  h["notes"] = notes if notes
  h
end

# Day 1 = Squat, Day 2 = Bench, Day 3 = Back, Day 4 = Deadlift, Day 5 = OHP/Arms
# Second wave (same exercise, lower load) as separate exercise when sq_load2 / bench_load2 / dl_load2 given.
def day1_squat(sq_sets:, sq_reps:, sq_load: nil, sq_load2: nil, sq_sets2: nil, sq_reps2: nil, hack_s: 2, hack_r: 6, hack_rpe: 7, bht_s: 3, bht_r: 8, bht_rpe: 7, ffe_s: 2, ffe_r: 8, ffe_rpe: 7, sleg_s: 3, sleg_r: 12, sleg_rpe: 7, suitcase_notes: "Distance: 30m")
  arr = [
    ex("Squat", sets: sq_sets, reps: sq_reps, target_weight: sq_load, rpe: nil),
  ]
  arr << ex("Squat", sets: sq_sets2 || sq_sets, reps: sq_reps2 || sq_reps, target_weight: sq_load2, rpe: nil) if sq_load2
  arr.concat([
    ex("Hack Squat", sets: hack_s, reps: hack_r, rpe: hack_rpe),
    ex("Barbell Hip Thrust", sets: bht_s, reps: bht_r, rpe: bht_rpe),
    ex("FFE Split Squat", sets: ffe_s, reps: ffe_r, rpe: ffe_rpe),
    ex("Single Leg Leg Extensions", sets: sleg_s, reps: sleg_r, rpe: sleg_rpe),
    ex("Suitcase Carry", sets: 3, reps: 1, notes: suitcase_notes)
  ])
  arr
end

def day2_bench(bench_s:, bench_r:, bench_load: nil, bench_load2: nil, bench_s2: nil, bench_r2: nil, inc_s: 2, inc_r: 8, inc_rpe: 7, mach_s: 2, mach_r: 6, mach_rpe: 8, mach_s2: nil, mach_r2: nil, mach_rpe2: nil, dips_s: 2, dips_r: 8, dips_rpe: 6, fly_s: 2, fly_r: 15, fly_rpe: 7, oh_s: 3, oh_r: 12, oh_rpe: 7)
  arr = [
    ex("Bench", sets: bench_s, reps: bench_r, target_weight: bench_load),
  ]
  arr << ex("Bench", sets: bench_s2 || bench_s, reps: bench_r2 || bench_r, target_weight: bench_load2) if bench_load2
  arr << ex("Incline DB Chest Press", sets: inc_s, reps: inc_r, rpe: inc_rpe)
  arr << ex("Machine Chest Press", sets: mach_s, reps: mach_r, rpe: mach_rpe)
  arr << ex("Machine Chest Press", sets: mach_s2, reps: mach_r2, rpe: mach_rpe2) if mach_s2 && mach_r2
  arr.concat([
    ex("Machine Dips", sets: dips_s, reps: dips_r, rpe: dips_rpe),
    ex("Chest Flyes", sets: fly_s, reps: fly_r, rpe: fly_rpe),
    ex("Overhead Tricep Extension", sets: oh_s, reps: oh_r, rpe: oh_rpe)
  ])
  arr
end

def day3_back(dp_s: 3, dp_r: 12, dp_rpe: 7, row_s: 2, row_r: 6, row_rpe: 7, lat_s: 2, lat_r: 8, lat_rpe: 8, rear_s: 2, rear_r: 12, rear_rpe: 6, ez_s: 2, ez_r: 8, ez_rpe: 7, bay_s: 2, bay_r: 12, bay_rpe: 7)
  [
    ex("DB Pullover", sets: dp_s, reps: dp_r, rpe: dp_rpe),
    ex("Single Arm Row", sets: row_s, reps: row_r, rpe: row_rpe),
    ex("Lat Pulldown", sets: lat_s, reps: lat_r, rpe: lat_rpe),
    ex("Rear Delt Flye", sets: rear_s, reps: rear_r, rpe: rear_rpe),
    ex("EZ Bar Curl", sets: ez_s, reps: ez_r, rpe: ez_rpe),
    ex("Bayesian Curl", sets: bay_s, reps: bay_r, rpe: bay_rpe)
  ]
end

def day4_deadlift(dl_s:, dl_r:, dl_load: nil, dl_load2: nil, dl_s2: nil, dl_r2: nil, lp_s: 2, lp_r: 8, lp_rpe: 6, hat_s: 2, hat_r: 6, hat_rpe: 7, ghr_s: 2, ghr_r: 12, ghr_rpe: 6, copen_s: 2, copen_rpe: 6, crunch_s: 2, crunch_r: 8, crunch_rpe: 6)
  arr = [
    ex("Deadlift", sets: dl_s, reps: dl_r, target_weight: dl_load),
  ]
  arr << ex("Deadlift", sets: dl_s2 || dl_s, reps: dl_r2 || dl_r, target_weight: dl_load2) if dl_load2
  arr.concat([
    ex("Leg Press", sets: lp_s, reps: lp_r, rpe: lp_rpe),
    ex("Hatfield Lunges", sets: hat_s, reps: hat_r, rpe: hat_rpe),
    ex("GHR", sets: ghr_s, reps: ghr_r, rpe: ghr_rpe, notes: "Glute-Ham Raise"),
    ex("Copenhagen Planks", sets: copen_s, reps: 15, rpe: copen_rpe, notes: "Time: 15-20 sec hold"),
    ex("Kneeling Cable Crunches", sets: crunch_s, reps: crunch_r, rpe: crunch_rpe)
  ])
  arr
end

def day5_ohp(ohp_s: 3, ohp_r: 6, ohp_rpe: 7, lat_s: 3, lat_r: 10, lat_rpe: 7, row_s: 2, row_r: 10, row_rpe: 7, fly_s: 2, fly_r: 15, fly_rpe: 6, ham_s: 2, ham_r: 8, ham_rpe: 7, ext_s: 2, ext_r: 12, ext_rpe: 8)
  [
    ex("Barbell Overhead Press", sets: ohp_s, reps: ohp_r, rpe: ohp_rpe),
    ex("Lateral Raise", sets: lat_s, reps: lat_r, rpe: lat_rpe),
    ex("Machine Row", sets: row_s, reps: row_r, rpe: row_rpe),
    ex("Chest Flyes", sets: fly_s, reps: fly_r, rpe: fly_rpe),
    ex("Hammer Curls", sets: ham_s, reps: ham_r, rpe: ham_rpe),
    ex("Overhead Tricep Extension", sets: ext_s, reps: ext_r, rpe: ext_rpe)
  ]
end

weeks = []

# Block 1 - Beginnings (Weeks 1-5): higher reps, moderate loads. Second waves as separate exercises.
5.times do |wi|
  w = wi + 1
  sq_load = w <= 3 ? 67.5 : 65
  sq_load2 = (w == 1) ? 57.5 : (w == 2) ? 60 : (w == 4) ? 80 : nil
  sq_sets2 = (w == 4) ? 3 : nil
  sq_reps2 = (w == 4) ? 3 : nil
  sq_sets = (w == 4) ? 4 : 3
  sq_reps = (w == 4) ? 3 : 8
  bench_load = (w == 4) ? 87.5 : (w == 5 ? 72.5 : 67.5)
  bench_load2 = (w == 1) ? 57.5 : (w == 4 ? 77.5 : nil)
  bench_s2 = (w == 1) ? 4 : (w == 4 ? 3 : nil)
  bench_r2 = (w == 1) ? 8 : (w == 4 ? 3 : nil)
  mach_second = (w == 4) ? { mach_s2: 2, mach_r2: 6, mach_rpe2: 10 } : {}
  dl_load = (w <= 2) ? 67.5 : (w == 4 ? 87.5 : 65)
  dl_load2 = (w <= 2) ? (w == 1 ? 57.5 : 60) : (w == 4 ? 77.5 : nil)
  dl_s2 = (w == 4) ? 3 : nil
  dl_r2 = (w == 4) ? 3 : nil
  dl_s = (w == 4) ? 4 : 3
  dl_r = (w == 4) ? 3 : 8
  days = [
    { "day_number" => 1, "exercises" => day1_squat(sq_sets: w == 4 ? 4 : 3, sq_reps: sq_reps, sq_load: w == 4 ? 90 : sq_load, sq_load2: sq_load2, sq_sets2: sq_sets2, sq_reps2: sq_reps2, hack_s: 2, hack_r: 12, hack_rpe: 8, bht_s: 3, bht_r: 12, bht_rpe: 8, ffe_s: 3, ffe_r: 12, ffe_rpe: 8, sleg_s: 3, sleg_r: 15, sleg_rpe: 8) },
    { "day_number" => 2, "exercises" => day2_bench(bench_s: w == 4 ? 4 : 3, bench_r: w == 4 ? 3 : 8, bench_load: bench_load, bench_load2: bench_load2, bench_s2: bench_s2, bench_r2: bench_r2, inc_s: 2, inc_r: 12, inc_rpe: 8, mach_s: w == 4 ? 1 : 3, mach_r: w == 4 ? 8 : 12, mach_rpe: w == 4 ? 9 : 8, **mach_second, dips_s: 3, dips_r: 12, dips_rpe: 8, fly_s: 3, fly_r: 15, fly_rpe: 8, oh_s: 4, oh_r: 12, oh_rpe: 8) },
    { "day_number" => 3, "exercises" => day3_back(dp_s: 3, dp_r: 12, dp_rpe: 8, row_s: 3, row_r: 12, row_rpe: 8, lat_s: 3, lat_r: 12, lat_rpe: 8, rear_s: 3, rear_r: 12, rear_rpe: 8, ez_s: 2, ez_r: 12, ez_rpe: 9, bay_s: 3, bay_r: 12, bay_rpe: 9) },
    { "day_number" => 4, "exercises" => day4_deadlift(dl_s: dl_s, dl_r: dl_r, dl_load: dl_load, dl_load2: dl_load2, dl_s2: dl_s2, dl_r2: dl_r2, lp_s: 2, lp_r: 12, lp_rpe: 8, hat_s: 3, hat_r: 10, hat_rpe: 8, ghr_s: 3, ghr_r: 12, ghr_rpe: 8, copen_s: 3, copen_rpe: 8, crunch_s: 3, crunch_r: 12, crunch_rpe: 7) },
    { "day_number" => 5, "exercises" => day5_ohp(ohp_s: 5, ohp_r: 12, ohp_rpe: 8, lat_s: 3, lat_r: 10, lat_rpe: 8, row_s: 3, row_r: 10, row_rpe: 8, fly_s: 3, fly_r: 15, fly_rpe: 8, ham_s: 3, ham_r: 12, ham_rpe: 8, ext_s: 3, ext_r: 15, ext_rpe: 9) }
  ]
  weeks << { "week_number" => w, "days" => days }
end

# Block 2 - Building Size (Weeks 6-10). Second waves as separate exercises.
5.times do |wi|
  w = 6 + wi
  sq_load = [75, 77.5, 80, 82.5, 72.5][wi]
  sq_reps = wi == 4 ? 4 : 6
  sq_load2 = (wi == 0) ? 65 : (wi == 3 ? 72.5 : nil)
  sq_sets2 = (wi == 3) ? 3 : nil
  sq_reps2 = (wi == 3) ? 4 : nil
  bench_second = (wi == 3) ? { bench_load2: 77.5, bench_s2: 3, bench_r2: 3 } : {}
  mach_second = (wi == 3) ? { mach_s: 1, mach_r: 8, mach_rpe: 9, mach_s2: 2, mach_r2: 6, mach_rpe2: 10 } : {}
  dl_load = (wi == 0) ? 75 : 72.5
  dl_r = (wi == 0) ? 6 : 4
  dl_load2 = (wi == 0) ? 65 : (wi == 3 ? 72.5 : nil)
  dl_s2 = (wi == 3) ? 3 : nil
  dl_r2 = (wi == 3) ? 4 : nil
  days = [
    { "day_number" => 1, "exercises" => day1_squat(sq_sets: (wi == 3) ? 4 : 3, sq_reps: sq_reps, sq_load: (wi == 3) ? 82.5 : sq_load, sq_load2: sq_load2, sq_sets2: sq_sets2, sq_reps2: sq_reps2, hack_s: 2, hack_r: 10, hack_rpe: 8, bht_s: 3, bht_r: 12, bht_rpe: 8, ffe_s: 3, ffe_r: 10, ffe_rpe: 8, sleg_s: 3, sleg_r: 15, sleg_rpe: 8) },
    { "day_number" => 2, "exercises" => day2_bench(bench_s: (wi == 3) ? 4 : 3, bench_r: (wi == 3) ? 3 : 4, bench_load: (wi == 3) ? 87.5 : (wi == 4 ? 72.5 : 75), **bench_second, inc_s: 2, inc_r: 8, inc_rpe: 7, mach_s: mach_second[:mach_s] || 2, mach_r: mach_second[:mach_r] || 10, mach_rpe: mach_second[:mach_rpe] || 7, mach_s2: mach_second[:mach_s2], mach_r2: mach_second[:mach_r2], mach_rpe2: mach_second[:mach_rpe2], dips_s: 2, dips_r: 10, dips_rpe: 6, fly_s: 2, fly_r: 15, fly_rpe: 7, oh_s: 3, oh_r: 12, oh_rpe: 7) },
    { "day_number" => 3, "exercises" => day3_back(dp_s: 3, dp_r: 12, dp_rpe: 7, row_s: 2, row_r: 10, row_rpe: 7, lat_s: 2, lat_r: 10, lat_rpe: 8, rear_s: 2, rear_r: 12, rear_rpe: 6, ez_s: 2, ez_r: 10, ez_rpe: 7, bay_s: 2, bay_r: 12, bay_rpe: 7) },
    { "day_number" => 4, "exercises" => day4_deadlift(dl_s: (wi == 3) ? 4 : 3, dl_r: dl_r, dl_load: (wi == 3) ? 82.5 : dl_load, dl_load2: dl_load2, dl_s2: dl_s2, dl_r2: dl_r2, lp_s: 2, lp_r: 8, lp_rpe: 7, hat_s: 2, hat_r: 8, hat_rpe: 6, ghr_s: 2, ghr_r: 10, ghr_rpe: 6, copen_s: 2, copen_rpe: 6, crunch_s: 2, crunch_r: 10, crunch_rpe: 6) },
    { "day_number" => 5, "exercises" => day5_ohp(ohp_s: 3, ohp_r: 8, ohp_rpe: 7, lat_s: 3, lat_r: 10, lat_rpe: 7, row_s: 2, row_r: 10, row_rpe: 7, fly_s: 2, fly_r: 15, fly_rpe: 6, ham_s: 2, ham_r: 10, ham_rpe: 7, ext_s: 2, ext_r: 12, ext_rpe: 8) }
  ]
  weeks << { "week_number" => w, "days" => days }
end

# Block 3 - Jacked and Strong (Weeks 11-15). Second waves as separate exercises.
squat_progression = [
  { sets: 3, reps: 4, load: 82.5, load2: 72.5 }, { sets: 3, reps: 4, load: 85, load2: 75 }, { sets: 4, reps: 4, load: 87.5, load2: 77.5, sets2: 3, reps2: 4 }, { sets: 4, reps: 3, load: 90, load2: 80, sets2: 3, reps2: 3 }, { sets: 3, reps: 3, load: 72.5, load2: nil }
]
bench_progression = [
  { sets: 3, reps: 3, load: 72.5, load2: nil }, { sets: 3, reps: 4, load: 85, load2: 75 }, { sets: 3, reps: 4, load: 87.5, load2: 77.5 }, { sets: 4, reps: 3, load: 87.5, load2: 77.5, sets2: 3, reps2: 3 }, { sets: 3, reps: 3, load: 72.5, load2: nil }
]
deadlift_progression = [
  { sets: 3, reps: 4, load: 82.5, load2: 72.5 }, { sets: 4, reps: 4, load: 82.5, load2: nil }, { sets: 3, reps: 4, load: 85, load2: nil }, { sets: 4, reps: 3, load: 87.5, load2: 77.5, sets2: 3, reps2: 3 }, { sets: 3, reps: 3, load: 72.5, load2: nil }
]
5.times do |wi|
  w = 11 + wi
  sq = squat_progression[wi]
  bench = bench_progression[wi]
  dl = deadlift_progression[wi]
  mach_second = (wi == 3) ? { mach_s: 1, mach_r: 8, mach_rpe: 9, mach_s2: 2, mach_r2: 6, mach_rpe2: 10 } : {}
  days = [
    { "day_number" => 1, "exercises" => day1_squat(sq_sets: sq[:sets], sq_reps: sq[:reps], sq_load: sq[:load], sq_load2: sq[:load2], sq_sets2: sq[:sets2], sq_reps2: sq[:reps2], hack_s: 2, hack_r: 6, hack_rpe: 7, bht_s: 2, bht_r: 8, bht_rpe: 7, ffe_s: 2, ffe_r: 8, ffe_rpe: 7, sleg_s: 3, sleg_r: 12, sleg_rpe: 7) },
    { "day_number" => 2, "exercises" => day2_bench(bench_s: bench[:sets], bench_r: bench[:reps], bench_load: bench[:load], bench_load2: bench[:load2], bench_s2: bench[:sets2], bench_r2: bench[:reps2], inc_s: 2, inc_r: 8, inc_rpe: 7, mach_s: mach_second[:mach_s] || 2, mach_r: mach_second[:mach_r] || 6, mach_rpe: mach_second[:mach_rpe] || 8, mach_s2: mach_second[:mach_s2], mach_r2: mach_second[:mach_r2], mach_rpe2: mach_second[:mach_rpe2], dips_s: 2, dips_r: 8, dips_rpe: 6, fly_s: 2, fly_r: 15, fly_rpe: 7, oh_s: 3, oh_r: 12, oh_rpe: 7) },
    { "day_number" => 3, "exercises" => day3_back(dp_s: 3, dp_r: 12, dp_rpe: 7, row_s: 2, row_r: 6, row_rpe: 7, lat_s: 2, lat_r: 8, lat_rpe: 8, rear_s: 2, rear_r: 12, rear_rpe: 6, ez_s: 2, ez_r: 8, ez_rpe: 7, bay_s: 2, bay_r: 12, bay_rpe: 7) },
    { "day_number" => 4, "exercises" => day4_deadlift(dl_s: dl[:sets], dl_r: dl[:reps], dl_load: dl[:load], dl_load2: dl[:load2], dl_s2: dl[:sets2], dl_r2: dl[:reps2], lp_s: 2, lp_r: 8, lp_rpe: 6, hat_s: 2, hat_r: 6, hat_rpe: 7, ghr_s: 2, ghr_r: 12, ghr_rpe: 6, copen_s: 2, copen_rpe: 6, crunch_s: 2, crunch_r: 8, crunch_rpe: 6) },
    { "day_number" => 5, "exercises" => day5_ohp(ohp_s: 3, ohp_r: 6, ohp_rpe: 7, lat_s: 3, lat_r: 10, lat_rpe: 7, row_s: 2, row_r: 10, row_rpe: 7, fly_s: 2, fly_r: 15, fly_rpe: 6, ham_s: 2, ham_r: 8, ham_rpe: 7, ext_s: 2, ext_r: 12, ext_rpe: 8) }
  ]
  weeks << { "week_number" => w, "days" => days }
end

require "json"
out = {
  "name" => "Full Program - 3 Blocks (Beginnings, Building Size, Jacked and Strong)",
  "plan_data" => { "weeks" => weeks }
}
puts JSON.pretty_generate(out)

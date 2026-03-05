#!/usr/bin/env ruby
# Usage: USER_EMAIL=you@example.com rails runner scripts/import_plan_json.rb
# Or:    USER_EMAIL=you@example.com rails runner scripts/import_plan_json.rb data/workout_plan_3blocks_15weeks_input.json

json_path = ARGV[0] || Rails.root.join('data', 'workout_plan_3blocks_15weeks_input.json')
data = JSON.parse(File.read(json_path)).deep_symbolize_keys
plan_name = data[:name] || 'Imported Plan'
plan_data = data[:plan_data] || data

user = ENV['USER_EMAIL'].present? ? User.find_by!(email: ENV['USER_EMAIL']) : User.first!
raise "No user in database" unless user

plan = user.workout_plans.build(name: plan_name)
plan.save!

plan_data[:weeks].each do |week_data|
  week_data[:days]&.each do |day_data|
    wd = plan.workout_days.create!(
      week_number: week_data[:week_number],
      day_number: day_data[:day_number]
    )
    day_data[:exercises]&.each_with_index do |ex, idx|
      rpe = ex[:rpe] || (ex[:rir] ? (10 - ex[:rir].to_f).clamp(1, 10).round : nil)
      wd.exercises.create!(
        name: ex[:name],
        sets: ex[:sets] || ex[:sets_max] || 1,
        sets_min: ex[:sets_min] || ex[:sets],
        sets_max: ex[:sets_max] || ex[:sets],
        reps: ex[:reps] || ex[:reps_max] || 1,
        reps_min: ex[:reps_min] || ex[:reps],
        reps_max: ex[:reps_max] || ex[:reps],
        target_weight: ex[:target_weight] || ex[:target_weight_max],
        target_weight_min: ex[:target_weight_min] || ex[:target_weight],
        weight_unit: ex[:weight_unit] || 'kg',
        rpe: rpe,
        notes: ex[:notes],
        order_position: idx + 1
      )
    end
  end
end

puts "Created plan '#{plan.name}' (id=#{plan.id}) for user #{user.email}"
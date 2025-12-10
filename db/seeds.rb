# Seed file for PR data
# Run with: rails db:seed
# To reset PR data: rails db:seed:replant (or manually delete sessions)

puts "Seeding PR data..."

# Get the first user (you must be logged in first)
user = User.first
if user.nil?
  puts "❌ No user found. Please create a user first by logging in through the app."
  puts "   The seed data will be associated with the first user in the database."
  exit
end

puts "✅ Using user: #{user.email} (#{user.name})"

# Create a workout plan if it doesn't exist
plan = user.workout_plans.find_or_create_by!(name: "PR Training Plan") do |p|
  p.name = "PR Training Plan"
end

puts "Using plan: #{plan.name}"

# PR exercises to track
pr_exercises = [
  { name: 'Bench press', base_weight: 60, increment: 2.5 },
  { name: 'Low bar squats', base_weight: 100, increment: 5 },
  { name: 'High bar squats', base_weight: 95, increment: 5 },
  { name: 'Conventional deadlift', base_weight: 120, increment: 5 },
  { name: 'Sumo deadlift', base_weight: 115, increment: 5 }
]

# Create workout days and exercises
workout_day = plan.workout_days.find_or_create_by!(week_number: 1, day_number: 1) do |wd|
  wd.week_number = 1
  wd.day_number = 1
end

# Create exercises for PR tracking
exercises_map = {}
pr_exercises.each_with_index do |ex_data, index|
  exercise = workout_day.exercises.find_or_create_by!(name: ex_data[:name]) do |ex|
    ex.name = ex_data[:name]
    ex.sets = 3
    ex.reps = 5
    ex.target_weight = ex_data[:base_weight]
    ex.weight_unit = 'kg'
    ex.order_position = index + 1
  end
  exercises_map[ex_data[:name]] = exercise
  puts "Created/found exercise: #{exercise.name}"
end

# Check if PR sessions already exist
existing_pr_sessions = user.workout_sessions
  .joins(:exercise_logs)
  .joins('INNER JOIN exercises ON exercise_logs.exercise_id = exercises.id')
  .where(exercises: { name: pr_exercises.map { |e| e[:name] } })
  .distinct
  .count

if existing_pr_sessions > 0
  puts "⚠️  Found #{existing_pr_sessions} existing PR sessions."
  puts "   To regenerate PR data, delete existing sessions first or use: rails db:seed:replant"
  puts "   Continuing with existing data..."
else
  puts "Creating new PR sessions..."
end

# Create workout sessions over the past 3 months (12 sessions, ~1 per week)
base_date = 3.months.ago
sessions_created = 0

12.times do |i|
  # Create session date (weekly, with some variation)
  session_date = base_date + (i * 7).days + rand(0..2).days
  start_time = session_date.beginning_of_day + 18.hours + rand(0..60).minutes # Evening workout
  duration_seconds = 3600 + rand(-900..900) # ~1 hour with variation
  end_time = start_time + duration_seconds.seconds
  
  # Check if session already exists for this date
  existing_session = user.workout_sessions
    .where(workout_day: workout_day)
    .where('created_at BETWEEN ? AND ?', start_time - 1.day, start_time + 1.day)
    .first
  
  if existing_session
    session = existing_session
    # Update if not completed
    if session.completed_at.nil?
      session.update!(
        completed_at: end_time,
        duration: duration_seconds
      )
    end
  else
    # Create new workout session
    session = user.workout_sessions.create!(
      workout_day: workout_day,
      completed_at: end_time,
      duration: duration_seconds,
      created_at: start_time
    )
    sessions_created += 1
  end
  
  # Create exercise logs for each PR exercise
  pr_exercises.each do |ex_data|
    exercise = exercises_map[ex_data[:name]]
    next unless exercise
    
    # Calculate weight for this session (progressive overload with some variation)
    # Base progression: start at base_weight, increase by increment every 2-3 sessions
    weeks_progress = i / 2.5 # Roughly every 2.5 sessions = 1 increment
    base_progression = ex_data[:base_weight] + (weeks_progress * ex_data[:increment])
    
    # Add some realistic variation (some days lighter, some heavier)
    variation = rand(-2.5..5.0)
    current_weight = (base_progression + variation).round(1)
    
    # Only log if weight is positive
    next if current_weight <= 0
    
    # Check if logs already exist for this session and exercise
    existing_logs = session.exercise_logs.where(exercise: exercise).count
    
    if existing_logs == 0
      # Create 3 sets with the same weight (typical PR training)
      3.times do |set_num|
        # Slight variation in reps (4-6 reps for strength work)
        reps = 5 + rand(-1..1)
        reps = [reps, 1].max # Ensure at least 1 rep
        
        ExerciseLog.create!(
          workout_session: session,
          exercise: exercise,
          set_number: set_num + 1,
          reps_completed: reps,
          weight_used: current_weight,
          rpe_used: 7 + rand(0..2) # RPE 7-9
        )
      end
    end
    
    if existing_logs == 0
      puts "  Created logs for #{ex_data[:name]} at #{current_weight}kg on #{session_date.strftime('%Y-%m-%d')}"
    end
  end
  
  if sessions_created > 0 || i == 0
    puts "Processed session #{i + 1}/12 for #{session_date.strftime('%Y-%m-%d')}"
  end
end

puts "\n✅ Seeding complete!"
puts "Created #{sessions_created} workout sessions with PR exercise logs"
puts "PR exercises tracked:"
pr_exercises.each do |ex|
  exercise = exercises_map[ex[:name]]
  log_count = ExerciseLog.joins(:workout_session)
    .where(exercise: exercise, workout_sessions: { user_id: user.id })
    .count
  puts "  - #{ex[:name]}: #{log_count} logs"
end


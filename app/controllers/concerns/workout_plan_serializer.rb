module WorkoutPlanSerializer
  extend ActiveSupport::Concern

  private

  def serialize_plan(plan, include_days: false)
    data = {
      id: plan.id,
      name: plan.name,
      pdf_file_url: plan.pdf_file_url,
      created_at: plan.created_at,
      updated_at: plan.updated_at
    }

    if include_days
      week_names = extract_week_names(plan)
      workout_days = plan.workout_days
                          .includes(:exercises)
                          .order(:week_number, :day_number)

      data[:workout_days] = workout_days.map do |day|
        serialize_workout_day(day, week_names)
      end
    end

    data
  end

  def extract_week_names(plan)
    week_names = {}
    return week_names unless plan.raw_data && plan.raw_data['weeks'].is_a?(Array)

    plan.raw_data['weeks'].each do |week|
      week_names[week['week']] = week['name'] if week['week'] && week['name']
    end
    week_names
  end

  def serialize_workout_day(day, week_names)
    {
      id: day.id,
      day_number: day.day_number.to_i,
      week_number: day.week_number.to_i,
      week_name: week_names[day.week_number],
      exercises: day.exercises.map { |exercise| serialize_exercise(exercise) }
    }
  end

  def serialize_exercise(exercise)
    {
      id: exercise.id,
      name: exercise.name,
      target_weight: exercise.target_weight,
      target_weight_min: exercise.target_weight_min,
      weight_unit: exercise.weight_unit,
      sets: exercise.sets,
      sets_min: exercise.sets_min,
      sets_max: exercise.sets_max,
      reps: exercise.reps,
      reps_min: exercise.reps_min,
      reps_max: exercise.reps_max,
      rpe: exercise.rpe,
      notes: exercise.notes,
      order_position: exercise.order_position
    }
  end
end


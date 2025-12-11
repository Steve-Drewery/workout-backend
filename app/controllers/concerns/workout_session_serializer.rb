module WorkoutSessionSerializer
  extend ActiveSupport::Concern

  private

  def serialize_session(session, include_logs: false)
    duration = calculate_duration(session)

    data = {
      id: session.id,
      workout_day_id: session.workout_day_id,
      week_number: session.workout_day.week_number,
      day_number: session.workout_day.day_number,
      completed_at: session.completed_at,
      started_at: session.created_at,
      duration: duration,
      notes: session.notes
    }

    if include_logs
      data[:exercise_logs] = session.exercise_logs.map { |log| serialize_exercise_log(log) }
    end

    data
  end

  def calculate_duration(session)
    return session.duration if session.duration.present?

    return nil unless session.completed_at.present? && session.created_at.present?

    (session.completed_at - session.created_at).to_i
  end

  def serialize_exercise_log(log)
    exercise = log.exercise
    {
      id: log.id,
      exercise_id: log.exercise_id,
      exercise_name: exercise.name,
      set_number: log.set_number,
      reps_completed: log.reps_completed,
      weight_used: log.weight_used,
      rpe_used: log.rpe_used,
      target_reps: exercise.reps,
      target_reps_min: exercise.reps_min,
      target_reps_max: exercise.reps_max,
      target_weight: exercise.target_weight,
      target_weight_min: exercise.target_weight_min,
      weight_unit: exercise.weight_unit
    }
  end
end


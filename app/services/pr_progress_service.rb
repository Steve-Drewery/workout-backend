class PrProgressService
  DEFAULT_EXERCISES = [
    'Bench press',
    'Low bar squats',
    'High bar squats',
    'Conventional deadlift',
    'Sumo deadlift'
  ].freeze

  def initialize(user, exercises: nil, date_range: '3_months')
    @user = user
    @exercises = normalize_exercises(exercises)
    @cutoff_date = parse_date_range(date_range)
  end

  def call
    pr_data = {}

    @exercises.each do |exercise_name|
      pr_data[exercise_name] = calculate_pr_progression(exercise_name)
    end

    { pr_progress: pr_data }
  end

  private

  attr_reader :user, :cutoff_date

  def normalize_exercises(exercises)
    return DEFAULT_EXERCISES if exercises.blank?

    if exercises.is_a?(Array)
      exercises
    else
      exercises.split(',').map(&:strip)
    end
  end

  def parse_date_range(date_range)
    case date_range
    when '3_months'
      3.months.ago
    when '1_year'
      1.year.ago
    when 'all_time'
      nil
    else
      3.months.ago
    end
  end

  def calculate_pr_progression(exercise_name)
    matching_exercises = Exercise.where("LOWER(name) LIKE ?", "%#{exercise_name.downcase}%")

    logs_query = ExerciseLog.joins(workout_session: :user)
                            .joins(:exercise)
                            .where(workout_sessions: { user_id: user.id })
                            .where(exercises: { id: matching_exercises.pluck(:id) })
                            .where.not(weight_used: nil)
                            .where.not('workout_sessions.completed_at': nil)

    logs_query = logs_query.where('workout_sessions.completed_at >= ?', cutoff_date) if cutoff_date

    logs = logs_query.order('workout_sessions.completed_at ASC')
                     .includes(:workout_session, :exercise)

    logs_by_session = logs.group_by { |log| log.workout_session.id }

    sorted_sessions = logs_by_session.sort_by do |_session_id, session_logs|
      session_logs.first.workout_session.completed_at || Time.at(0)
    end

    progression_data = []
    current_max = 0

    sorted_sessions.each do |_session_id, session_logs|
      max_weight_for_session = session_logs.map { |log| log.weight_used || 0 }.max

      next unless max_weight_for_session > current_max

      progression_data << {
        occurrence: progression_data.length + 1,
        max_weight: max_weight_for_session,
        date: session_logs.first.workout_session.completed_at&.iso8601
      }
      current_max = max_weight_for_session
    end

    progression_data
  end
end


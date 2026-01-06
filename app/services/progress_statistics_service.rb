class ProgressStatisticsService
  def initialize(user)
    @user = user
    @sessions = user.workout_sessions
                     .where.not(completed_at: nil)
                     .includes(exercise_logs: :exercise)
                     .order(completed_at: :desc)
  end

  def call
    {
      total_workouts: total_workouts,
      total_volume: total_volume,
      this_year_workouts: this_year_workouts,
      this_year_volume: this_year_volume,
      year_workouts_difference: year_workouts_difference,
      year_volume_difference: year_volume_difference,
      current_streak: current_streak,
      weekly_workouts: weekly_workouts,
      weekly_volume: weekly_volume,
      week_volume_difference: week_volume_difference,
      monthly_workouts: monthly_workouts,
      monthly_volume: monthly_volume,
      month_volume_difference: month_volume_difference,
      muscle_groups: muscle_group_data
    }
  end

  private

  attr_reader :user, :sessions

  def now
    @now ||= Time.current
  end

  def total_workouts
    sessions.count
  end

  def total_volume
    calculate_volume(sessions)
  end

  def this_year_sessions
    @this_year_sessions ||= sessions.where('completed_at >= ? AND completed_at <= ?', 
                                            now.beginning_of_year, now.end_of_year)
  end

  def last_year_sessions
    @last_year_sessions ||= sessions.where('completed_at >= ? AND completed_at <= ?',
                                           (now - 1.year).beginning_of_year, (now - 1.year).end_of_year)
  end

  def this_year_workouts
    this_year_sessions.count
  end

  def this_year_volume
    calculate_volume(this_year_sessions)
  end

  def last_year_workouts
    last_year_sessions.count
  end

  def last_year_volume
    calculate_volume(last_year_sessions)
  end

  def year_workouts_difference
    return nil if last_year_workouts.zero?
    this_year_workouts - last_year_workouts
  end

  def year_volume_difference
    return nil if last_year_volume.zero?
    this_year_volume - last_year_volume
  end

  def current_streak
    return 0 unless sessions.any?

    sorted_sessions = sessions.order(completed_at: :desc)
    last_workout_date = sorted_sessions.first.completed_at.to_date
    current_date = Date.today

    return 0 unless last_workout_date >= current_date - 1.day

    streak = 1
    expected_date = last_workout_date - 1.day

    sorted_sessions[1..-1].each do |session|
      session_date = session.completed_at.to_date
      if session_date == expected_date
        streak += 1
        expected_date = session_date - 1.day
      elsif session_date < expected_date
        break
      end
    end

    streak
  end

  def weekly_workouts
    week_sessions.count
  end

  def weekly_volume
    calculate_volume(week_sessions)
  end

  def week_sessions
    @week_sessions ||= sessions.where('completed_at >= ? AND completed_at <= ?',
                                      now.beginning_of_week, now.end_of_week)
  end

  def last_week_sessions
    @last_week_sessions ||= sessions.where('completed_at >= ? AND completed_at <= ?',
                                           (now - 1.week).beginning_of_week, (now - 1.week).end_of_week)
  end

  def last_week_volume
    calculate_volume(last_week_sessions)
  end

  def week_volume_difference
    return nil if last_week_volume.zero?
    weekly_volume - last_week_volume
  end

  def monthly_workouts
    month_sessions.count
  end

  def monthly_volume
    calculate_volume(month_sessions)
  end

  def month_sessions
    @month_sessions ||= sessions.where('completed_at >= ? AND completed_at <= ?',
                                       now.beginning_of_month, now.end_of_month)
  end

  def last_month_sessions
    @last_month_sessions ||= sessions.where('completed_at >= ? AND completed_at <= ?',
                                            (now - 1.month).beginning_of_month, (now - 1.month).end_of_month)
  end

  def last_month_volume
    calculate_volume(last_month_sessions)
  end

  def month_volume_difference
    return nil if last_month_volume.zero?
    monthly_volume - last_month_volume
  end

  def muscle_group_data
    this_week_data = calculate_muscle_group_volume(week_sessions)
    previous_weeks_averages = calculate_previous_weeks_averages

    MuscleGroupMapper.all_groups.map do |group|
      this_week_volume = this_week_data[:volumes][group] || 0
      average_volume = previous_weeks_averages[group] || 0

      volume_difference = nil
      comparison = nil

      if previous_weeks_averages[group] && previous_weeks_averages[group] > 0
        volume_difference = this_week_volume - average_volume
        comparison = if volume_difference > 0
                       'higher'
                     elsif volume_difference < 0
                       'lower'
                     else
                       'same'
                     end
      end

      {
        group: group,
        volume: this_week_volume,
        average_volume: average_volume,
        volume_difference: volume_difference,
        comparison: comparison,
        exercise_count: this_week_data[:exercises][group].size,
        exercises: this_week_data[:exercises][group].to_a.sort
      }
    end.sort_by { |d| -d[:volume] }
  end

  def calculate_muscle_group_volume(sessions)
    volumes = Hash.new(0)
    exercises = Hash.new { |h, k| h[k] = Set.new }

    sessions.each do |session|
      session.exercise_logs.each do |log|
        next unless log.exercise

        exercise_name = log.exercise.name
        muscle_group = MuscleGroupMapper.muscle_group_for(exercise_name)
        volume = (log.weight_used || 0) * log.reps_completed

        volumes[muscle_group] += volume
        exercises[muscle_group].add(exercise_name)
      end
    end

    { volumes: volumes, exercises: exercises }
  end

  def calculate_previous_weeks_averages
    previous_weeks_sessions = sessions.where('completed_at < ?', now.beginning_of_week)
    weekly_volumes = Hash.new { |h, k| h[k] = Hash.new(0) }

    previous_weeks_sessions.each do |session|
      session_week_start = session.completed_at.beginning_of_week
      session.exercise_logs.each do |log|
        next unless log.exercise

        exercise_name = log.exercise.name
        muscle_group = MuscleGroupMapper.muscle_group_for(exercise_name)
        volume = (log.weight_used || 0) * log.reps_completed

        weekly_volumes[session_week_start][muscle_group] += volume
      end
    end

    muscle_group_totals = Hash.new(0)
    muscle_group_counts = Hash.new(0)

    weekly_volumes.each do |_week_start, week_volumes|
      week_volumes.each do |muscle_group, volume|
        if volume > 0
          muscle_group_totals[muscle_group] += volume
          muscle_group_counts[muscle_group] += 1
        end
      end
    end

    averages = {}
    muscle_group_totals.each do |muscle_group, total|
      if muscle_group_counts[muscle_group] > 0
        averages[muscle_group] = total.to_f / muscle_group_counts[muscle_group]
      end
    end

    averages
  end

  def calculate_volume(sessions)
    sessions.flat_map(&:exercise_logs).sum do |log|
      (log.weight_used || 0) * log.reps_completed
    end
  end
end


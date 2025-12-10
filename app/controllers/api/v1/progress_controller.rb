module Api
  module V1
    class ProgressController < BaseController
      def exercise_progress
        exercise_id = params[:exercise_id]
        exercise = Exercise.find(exercise_id)
        
        # Get all logs for this exercise across all user's sessions
        logs = ExerciseLog.joins(workout_session: :user)
          .where(workout_sessions: { user_id: current_user.id })
          .where(exercise_id: exercise_id)
          .order('workout_sessions.completed_at ASC')
          .includes(:workout_session)

        progress_data = logs.map do |log|
          {
            date: log.workout_session.completed_at.to_date,
            weight: log.weight_used,
            reps: log.reps_completed,
            volume: (log.weight_used || 0) * log.reps_completed,
            rpe: log.rpe_used
          }
        end

        render json: {
          exercise_name: exercise.name,
          progress: progress_data
        }
      end

      def overall_progress
        # Get volume progression over time
        sessions = current_user.workout_sessions
          .includes(:exercise_logs)
          .order(completed_at: :asc)

        progress_by_date = sessions.group_by { |s| s.completed_at.to_date }.map do |date, date_sessions|
          total_volume = date_sessions.flat_map(&:exercise_logs).sum do |log|
            (log.weight_used || 0) * log.reps_completed
          end

          {
            date: date,
            total_volume: total_volume,
            session_count: date_sessions.count
          }
        end

        render json: {
          overall_progress: progress_by_date
        }
      end

      def logged_exercises
        # Get all unique exercise names that have been logged by this user
        # Use DISTINCT ON for PostgreSQL or .uniq for other databases
        exercise_names = ExerciseLog.joins(workout_session: :user)
          .joins(:exercise)
          .where(workout_sessions: { user_id: current_user.id })
          .where.not('workout_sessions.completed_at': nil)
          .pluck('exercises.name')
          .uniq
          .sort
        
        render json: { exercises: exercise_names }
      end

      def pr_progress
        # Get PR exercises from params or use default list
        if params[:exercises].present?
          # Accept exercises as comma-separated string or array
          pr_exercises = if params[:exercises].is_a?(Array)
            params[:exercises]
          else
            params[:exercises].split(',').map(&:strip)
          end
        else
          # Default PR exercises to track
          pr_exercises = [
            'Bench press',
            'Low bar squats',
            'High bar squats',
            'Conventional deadlift',
            'Sumo deadlift'
          ]
        end

        # Parse date range parameter
        date_range = params[:date_range] || '3_months'
        cutoff_date = case date_range
        when '3_months'
          3.months.ago
        when '1_year'
          1.year.ago
        when 'all_time'
          nil
        else
          3.months.ago # Default to 3 months
        end

        pr_data = {}
        
        pr_exercises.each do |exercise_name|
          # Find all exercises matching this name (case insensitive)
          exercises = Exercise.where("LOWER(name) LIKE ?", "%#{exercise_name.downcase}%")
          
          # Get all logs for these exercises, ordered by workout session completion date
          logs_query = ExerciseLog.joins(workout_session: :user)
            .joins(:exercise)
            .where(workout_sessions: { user_id: current_user.id })
            .where(exercises: { id: exercises.pluck(:id) })
            .where.not(weight_used: nil)
            .where.not('workout_sessions.completed_at': nil)
          
          # Apply date filter if specified
          if cutoff_date
            logs_query = logs_query.where('workout_sessions.completed_at >= ?', cutoff_date)
          end
          
          logs = logs_query
            .order('workout_sessions.completed_at ASC')
            .includes(:workout_session, :exercise)
          
          # Group logs by workout session to get max weight per session
          logs_by_session = logs.group_by { |log| log.workout_session.id }
          
          # Sort sessions by completion date
          sorted_sessions = logs_by_session.sort_by do |session_id, session_logs|
            session_logs.first.workout_session.completed_at || Time.at(0)
          end
          
          # Filter to only show PRs (weight increases)
          progression_data = []
          current_max = 0
          
          sorted_sessions.each do |session_id, session_logs|
            # Get max weight for this session
            max_weight_for_session = session_logs.map { |log| log.weight_used || 0 }.max
            
            # Only add to progression if it's a new PR (weight is higher than current max)
            if max_weight_for_session > current_max
              progression_data << {
                occurrence: progression_data.length + 1,
                max_weight: max_weight_for_session,
                date: session_logs.first.workout_session.completed_at&.iso8601
              }
              current_max = max_weight_for_session
            end
          end
          
          pr_data[exercise_name] = progression_data
        end

        render json: { pr_progress: pr_data }
      end

      def statistics
        # Get all completed sessions
        sessions = current_user.workout_sessions
          .where.not(completed_at: nil)
          .includes(:exercise_logs)
          .order(completed_at: :desc)

        # Calculate this year's statistics
        now = Time.current
        year_start = now.beginning_of_year
        year_end = now.end_of_year
        last_year_start = (now - 1.year).beginning_of_year
        last_year_end = (now - 1.year).end_of_year
        
        this_year_sessions = sessions.where('completed_at >= ? AND completed_at <= ?', year_start, year_end)
        this_year_workouts = this_year_sessions.count
        this_year_volume = this_year_sessions.flat_map(&:exercise_logs).sum do |log|
          (log.weight_used || 0) * log.reps_completed
        end
        
        # Calculate last year's statistics for comparison
        last_year_sessions = sessions.where('completed_at >= ? AND completed_at <= ?', last_year_start, last_year_end)
        last_year_workouts = last_year_sessions.count
        last_year_volume = last_year_sessions.flat_map(&:exercise_logs).sum do |log|
          (log.weight_used || 0) * log.reps_completed
        end
        
        # Calculate year comparisons
        year_workouts_difference = last_year_workouts > 0 ? this_year_workouts - last_year_workouts : nil
        year_volume_difference = last_year_volume > 0 ? this_year_volume - last_year_volume : nil

        # Calculate current streak (consecutive days with workouts)
        current_streak = 0
        if sessions.any?
          sorted_sessions = sessions.order(completed_at: :desc)
          last_workout_date = sorted_sessions.first.completed_at.to_date
          current_date = Date.today
          
          # Check if last workout was today or yesterday
          if last_workout_date >= current_date - 1.day
            current_streak = 1
            expected_date = last_workout_date - 1.day
            
            sorted_sessions[1..-1].each do |session|
              session_date = session.completed_at.to_date
              if session_date == expected_date
                current_streak += 1
                expected_date = session_date - 1.day
              elsif session_date < expected_date
                break
              end
            end
          end
        end

        # Calculate this week's volume per muscle group
        week_start = now.beginning_of_week
        week_end = now.end_of_week
        last_week_start = (now - 1.week).beginning_of_week
        last_week_end = (now - 1.week).end_of_week
        
        this_week_sessions = sessions.where('completed_at >= ? AND completed_at <= ?', week_start, week_end)
        
        this_week_muscle_group_volume = Hash.new(0)
        this_week_muscle_group_exercises = Hash.new { |h, k| h[k] = Set.new }
        
        this_week_sessions.each do |session|
          session.exercise_logs.each do |log|
            next unless log.exercise
            
            exercise_name = log.exercise.name
            muscle_group = MuscleGroupMapper.muscle_group_for(exercise_name)
            volume = (log.weight_used || 0) * log.reps_completed
            
            this_week_muscle_group_volume[muscle_group] += volume
            this_week_muscle_group_exercises[muscle_group].add(exercise_name)
          end
        end

        # Calculate average volume per muscle group for previous weeks
        # Get all weeks except the current week
        previous_weeks_sessions = sessions.where('completed_at < ?', week_start)
        
        # Group sessions by week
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
        
        # Calculate average per muscle group across previous weeks
        muscle_group_averages = Hash.new(0)
        muscle_group_week_counts = Hash.new(0)
        
        weekly_volumes.each do |week_start, week_volumes|
          week_volumes.each do |muscle_group, volume|
            if volume > 0
              muscle_group_averages[muscle_group] += volume
              muscle_group_week_counts[muscle_group] += 1
            end
          end
        end
        
        # Calculate actual averages
        muscle_group_averages.each do |muscle_group, total|
          if muscle_group_week_counts[muscle_group] > 0
            muscle_group_averages[muscle_group] = total.to_f / muscle_group_week_counts[muscle_group]
          end
        end

        # Format muscle group data with this week's volume and comparison
        muscle_group_data = MuscleGroupMapper.all_groups.map do |group|
          this_week_volume = this_week_muscle_group_volume[group] || 0
          average_volume = muscle_group_averages[group] || 0
          
          # Calculate difference and comparison (only if we have previous data)
          volume_difference = nil
          comparison = nil
          
          if muscle_group_week_counts[group] > 0
            volume_difference = this_week_volume - average_volume
            if volume_difference > 0
              comparison = 'higher'
            elsif volume_difference < 0
              comparison = 'lower'
            else
              comparison = 'same'
            end
          end
          
          {
            group: group,
            volume: this_week_volume,
            average_volume: average_volume,
            volume_difference: volume_difference,
            comparison: comparison,
            exercise_count: this_week_muscle_group_exercises[group].size,
            exercises: this_week_muscle_group_exercises[group].to_a.sort
          }
        end.sort_by { |d| -d[:volume] } # Sort by volume descending

        # Calculate weekly/monthly stats
        month_start = now.beginning_of_month
        month_end = now.end_of_month
        last_month_start = (now - 1.month).beginning_of_month
        last_month_end = (now - 1.month).end_of_month

        weekly_sessions = sessions.where('completed_at >= ? AND completed_at <= ?', week_start, week_end).count
        weekly_volume = sessions
          .where('completed_at >= ? AND completed_at <= ?', week_start, week_end)
          .flat_map(&:exercise_logs)
          .sum { |log| (log.weight_used || 0) * log.reps_completed }
        
        # Calculate last week's stats for comparison
        last_week_sessions = sessions.where('completed_at >= ? AND completed_at <= ?', last_week_start, last_week_end)
        last_week_volume = last_week_sessions
          .flat_map(&:exercise_logs)
          .sum { |log| (log.weight_used || 0) * log.reps_completed }
        
        # Calculate week comparisons
        week_volume_difference = last_week_volume > 0 ? weekly_volume - last_week_volume : nil

        monthly_sessions = sessions.where('completed_at >= ? AND completed_at <= ?', month_start, month_end).count
        monthly_volume = sessions
          .where('completed_at >= ? AND completed_at <= ?', month_start, month_end)
          .flat_map(&:exercise_logs)
          .sum { |log| (log.weight_used || 0) * log.reps_completed }
        
        # Calculate last month's stats for comparison
        last_month_sessions = sessions.where('completed_at >= ? AND completed_at <= ?', last_month_start, last_month_end)
        last_month_volume = last_month_sessions
          .flat_map(&:exercise_logs)
          .sum { |log| (log.weight_used || 0) * log.reps_completed }
        
        # Calculate month comparisons
        month_volume_difference = last_month_volume > 0 ? monthly_volume - last_month_volume : nil

        render json: {
          this_year_workouts: this_year_workouts,
          this_year_volume: this_year_volume,
          year_workouts_difference: year_workouts_difference,
          year_volume_difference: year_volume_difference,
          current_streak: current_streak,
          weekly_workouts: weekly_sessions,
          weekly_volume: weekly_volume,
          week_volume_difference: week_volume_difference,
          monthly_workouts: monthly_sessions,
          monthly_volume: monthly_volume,
          month_volume_difference: month_volume_difference,
          muscle_groups: muscle_group_data
        }
      end
    end
  end
end






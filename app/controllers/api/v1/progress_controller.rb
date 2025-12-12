module Api
  module V1
    class ProgressController < BaseController
      def exercise_progress
        exercise_id = params[:exercise_id]
        exercise = find_user_exercise(exercise_id)
        return unless exercise
        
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
          .where.not(completed_at: nil)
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
        service = PrProgressService.new(
          current_user,
          exercises: params[:exercises],
          date_range: params[:date_range]
        )
        render json: service.call
      end

      def statistics
        service = ProgressStatisticsService.new(current_user)
        render json: service.call
      end

      private

      def find_user_exercise(exercise_id)
        exercise = Exercise.joins(workout_day: { workout_plan: :user })
          .where(id: exercise_id, workout_days: { workout_plans: { user_id: current_user.id } })
          .first
        
        unless exercise
          SecurityLogger.log_authorization_failure(
            current_user.id,
            'Exercise',
            'access',
            request
          )
          render json: { error: 'Exercise not found or access denied' }, status: :not_found
          return nil
        end
        
        exercise
      end
    end
  end
end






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
    end
  end
end






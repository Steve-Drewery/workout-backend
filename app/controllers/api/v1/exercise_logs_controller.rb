module Api
  module V1
    class ExerciseLogsController < BaseController
      before_action :set_workout_session
      before_action :set_exercise_log, only: [:destroy]

      def create
        # Handle exercise_id from either top-level params or nested exercise_log hash
        exercise_id = params[:exercise_id] || params[:exercise_log]&.dig(:exercise_id)
        exercise = find_user_exercise(exercise_id)
        return unless exercise

        log = @workout_session.exercise_logs.build(
          exercise: exercise,
          **exercise_log_params
        )

        if log.save
          render json: {
            id: log.id,
            exercise_id: log.exercise_id,
            workout_session_id: log.workout_session_id,
            set_number: log.set_number,
            reps_completed: log.reps_completed,
            weight_used: log.weight_used,
            rpe_used: log.rpe_used
          }, status: :created
        else
          render json: { errors: log.errors.full_messages }, status: :unprocessable_entity
        end
      end

      def destroy
        @exercise_log.destroy!
        head :no_content
      end

      private

      def set_workout_session
        @workout_session = current_user.workout_sessions.find(params[:workout_session_id])
      end

      def set_exercise_log
        @exercise_log = @workout_session.exercise_logs.find(params[:id])
      end

      def exercise_log_params
        # Handle both top-level params and nested exercise_log hash
        log_params = params[:exercise_log] || params
        
        # Filter out URL path parameters (workout_session_id, controller, action) and nested hash
        # to avoid unpermitted parameter warnings
        # exercise_id is handled separately, so we don't need it in permitted params
        filtered_params = log_params.except(:workout_session_id, :controller, :action, :exercise_log, :exercise_id)
        
        filtered_params.permit(:set_number, :reps_completed, :weight_used, :rpe_used)
      end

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


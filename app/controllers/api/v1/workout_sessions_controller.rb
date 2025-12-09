module Api
  module V1
    class WorkoutSessionsController < BaseController
      def index
        sessions = current_user.workout_sessions
          .where.not(completed_at: nil)
          .includes(:workout_day)
          .order(completed_at: :desc)
          .limit(50)
        
        render json: sessions.map { |session| serialize_session(session) }
      end

      def show
        session = current_user.workout_sessions
          .includes(exercise_logs: :exercise)
          .find(params[:id])
        render json: serialize_session(session, include_logs: true)
      end

      def create
        workout_day = WorkoutDay.find(params[:workout_day_id])
        
        session = current_user.workout_sessions.build(
          workout_day: workout_day,
          completed_at: nil
        )

        if session.save
          render json: serialize_session(session), status: :created
        else
          render json: { errors: session.errors.full_messages }, status: :unprocessable_entity
        end
      end

      def destroy
        session = current_user.workout_sessions.find(params[:id])
        session.destroy!
        head :no_content
      end

      def update
        session = current_user.workout_sessions.find(params[:id])
        
        if session.update(session_params)
          # Reload with associations to avoid N+1 queries
          session = current_user.workout_sessions
            .includes(exercise_logs: :exercise)
            .find(session.id)
          render json: serialize_session(session, include_logs: true)
        else
          render json: { errors: session.errors.full_messages }, status: :unprocessable_entity
        end
      end

      def log_exercise
        session = current_user.workout_sessions.find(params[:id])
        exercise = Exercise.find(params[:exercise_id])

        log = session.exercise_logs.build(
          exercise: exercise,
          set_number: params[:set_number],
          reps_completed: params[:reps_completed],
          weight_used: params[:weight_used],
          rpe_used: params[:rpe_used]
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

      def delete_log
        session = current_user.workout_sessions.find(params[:id])
        log = session.exercise_logs.find(params[:log_id])
        log.destroy!
        head :no_content
      end

      private

      def session_params
        params.require(:workout_session).permit(:notes, :completed_at)
      end

      def serialize_session(session, include_logs: false)
        data = {
          id: session.id,
          workout_day_id: session.workout_day_id,
          week_number: session.workout_day.week_number,
          day_number: session.workout_day.day_number,
          completed_at: session.completed_at,
          started_at: session.created_at,
          notes: session.notes
        }

        if include_logs
          data[:exercise_logs] = session.exercise_logs.map do |log|
            exercise = log.exercise
            {
              id: log.id,
              exercise_id: log.exercise_id,
              exercise_name: exercise.name,
              set_number: log.set_number,
              reps_completed: log.reps_completed,
              weight_used: log.weight_used,
              rpe_used: log.rpe_used,
              # Include target values for comparison
              target_reps: exercise.reps,
              target_reps_min: exercise.reps_min,
              target_reps_max: exercise.reps_max,
              target_weight: exercise.target_weight,
              target_weight_min: exercise.target_weight_min,
              weight_unit: exercise.weight_unit
            }
          end
        end

        data
      end
    end
  end
end


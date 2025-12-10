module Api
  module V1
    class WorkoutSessionsController < BaseController
      def index
        # Optimized cleanup: use bulk operations instead of N+1 queries
        # This runs as a background cleanup, not blocking the request
        # For now, we'll do minimal cleanup only if needed
        
        sessions = current_user.workout_sessions
          .includes(:workout_day)
        
        # Filter by completion status if specified
        if params[:include_incomplete] == 'true'
          # Include both completed and incomplete sessions
          sessions = sessions.order(created_at: :desc)
        else
          # Default: only completed sessions
          sessions = sessions.where.not(completed_at: nil).order(completed_at: :desc)
        end
        
        # Pagination
        page = params[:page]&.to_i || 1
        per_page = [params[:per_page]&.to_i || 20, 100].min  # Max 100 per page
        
        total_count = sessions.count
        sessions = sessions.offset((page - 1) * per_page).limit(per_page)
        
        render json: {
          sessions: sessions.map { |session| serialize_session(session) },
          pagination: {
            current_page: page,
            per_page: per_page,
            total_pages: (total_count.to_f / per_page).ceil,
            total_count: total_count
          }
        }
      end

      def show
        session = current_user.workout_sessions
          .includes(exercise_logs: :exercise)
          .find(params[:id])
        render json: serialize_session(session, include_logs: true)
      end

      def check_existing
        workout_day = WorkoutDay.find(params[:workout_day_id])
        
        # Check for completed session first (takes priority)
        completed_session = current_user.workout_sessions
          .where(workout_day_id: workout_day.id)
          .where.not(completed_at: nil)
          .order(completed_at: :desc)
          .first
        
        # Check for incomplete sessions
        incomplete_sessions = current_user.workout_sessions
          .where(workout_day_id: workout_day.id, completed_at: nil)
          .order(created_at: :desc)
        
        # If there's a completed session, delete all incomplete ones (cleanup duplicates)
        if completed_session && incomplete_sessions.any?
          incomplete_sessions.destroy_all
          incomplete_session = nil
        else
          incomplete_session = incomplete_sessions.first
        end
        
        render json: {
          has_incomplete: incomplete_session.present?,
          has_completed: completed_session.present?,
          incomplete_session: incomplete_session ? serialize_session(incomplete_session) : nil,
          completed_session: completed_session ? serialize_session(completed_session) : nil
        }
      end

      def create
        workout_day = WorkoutDay.find(params[:workout_day_id])
        
        # Check for existing sessions
        incomplete_session = current_user.workout_sessions
          .where(workout_day_id: workout_day.id, completed_at: nil)
          .order(created_at: :desc)
          .first
        
        completed_session = current_user.workout_sessions
          .where(workout_day_id: workout_day.id)
          .where.not(completed_at: nil)
          .order(completed_at: :desc)
          .first
        
        # If replace_existing is true, delete existing sessions and create new
        if params[:replace_existing] == 'true'
          incomplete_session&.destroy
          completed_session&.destroy
          incomplete_session = nil
          completed_session = nil
        end
        
        # If there's a completed session and we're not replacing, return error
        # (This takes priority - don't allow incomplete when completed exists)
        if completed_session && params[:replace_existing] != 'true'
          render json: { 
            error: 'A completed workout already exists for this day',
            has_completed: true,
            completed_session: serialize_session(completed_session)
          }, status: :conflict
        # If there's an incomplete session and we're not replacing, return it
        elsif incomplete_session && params[:replace_existing] != 'true'
          incomplete_session = current_user.workout_sessions
            .includes(exercise_logs: :exercise)
            .find(incomplete_session.id)
          render json: serialize_session(incomplete_session, include_logs: true)
        else
          # Create a new session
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
      end

      def destroy
        session = current_user.workout_sessions.find(params[:id])
        session.destroy!
        head :no_content
      end

      def update
        session = current_user.workout_sessions.find(params[:id])
        was_completing = session.completed_at.nil? && params[:workout_session] && params[:workout_session][:completed_at].present?
        
        if session.update(session_params)
          # If we just completed this workout, clean up other sessions for this day
          if was_completing
            workout_day_id = session.workout_day_id
            completed_date = session.completed_at.to_date
            
            # Delete all other incomplete sessions for this day
            current_user.workout_sessions
              .where(workout_day_id: workout_day_id, completed_at: nil)
              .where.not(id: session.id)
              .destroy_all
            
            # Only delete other completed sessions from the SAME calendar day
            # This preserves historical data while preventing duplicates on the same day
            current_user.workout_sessions
              .where(workout_day_id: workout_day_id)
              .where.not(completed_at: nil)
              .where.not(id: session.id)
              .where('DATE(completed_at) = ?', completed_date)
              .destroy_all
          end
          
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
        # Calculate duration if not set (for backwards compatibility)
        # Safely access duration column - it may not exist if migration hasn't run
        duration = nil
        if session.attributes.key?('duration')
          duration = session.read_attribute(:duration)
        end
        if duration.nil? && session.completed_at.present? && session.created_at.present?
          duration = (session.completed_at - session.created_at).to_i
        end
        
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


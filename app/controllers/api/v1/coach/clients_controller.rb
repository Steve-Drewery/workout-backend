module Api
  module V1
    module Coach
      class ClientsController < BaseController
        before_action :ensure_coach

        def index
          clients = current_user.clients.includes(:workout_sessions, :workout_plans)
          render json: clients.map { |client| serialize_client(client) }
        end

        def show
          client = current_user.clients.find(params[:id])
          render json: serialize_client(client, detailed: true)
        end

        def workouts
          client = current_user.clients.find(params[:id])
          sessions = client.workout_sessions
            .where.not(completed_at: nil)
            .includes(:workout_day, :exercise_logs)
            .order(completed_at: :desc)
            .limit(params[:limit] || 50)

          render json: sessions.map { |session| serialize_workout_session(session) }
        end

        def prs
          client = current_user.clients.find(params[:id])
          # Get PR data for the client
          pr_data = ExerciseLog.joins(:workout_session, :exercise)
            .where(workout_sessions: { user_id: client.id, completed_at: { not: nil } })
            .select('exercises.name, MAX(exercise_logs.weight_used) as max_weight, MAX(exercise_logs.reps_completed) as max_reps')
            .group('exercises.name')
            .map do |record|
              {
                exercise_name: record.name,
                max_weight: record.max_weight,
                max_reps: record.max_reps
              }
            end

          render json: pr_data
        end

        def statistics
          client = current_user.clients.find(params[:id])
          sessions = client.workout_sessions.where.not(completed_at: nil)
          
          stats = {
            total_workouts: sessions.count,
            total_exercises: ExerciseLog.joins(:workout_session)
              .where(workout_sessions: { user_id: client.id, completed_at: { not: nil } })
              .distinct.count('exercise_id'),
            total_volume: ExerciseLog.joins(:workout_session)
              .where(workout_sessions: { user_id: client.id, completed_at: { not: nil } })
              .sum('weight_used * reps_completed'),
            average_workouts_per_week: calculate_average_workouts_per_week(sessions),
            longest_streak: calculate_longest_streak(sessions)
          }

          render json: stats
        end

        def history
          client = current_user.clients.find(params[:id])
          sessions = client.workout_sessions
            .where.not(completed_at: nil)
            .includes(:workout_day, exercise_logs: :exercise)
            .order(completed_at: :desc)
            .limit(params[:limit] || 100)

          render json: sessions.map { |session| serialize_workout_session(session, detailed: true) }
        end

        private

        def ensure_coach
          unless current_user.coach?
            render json: { error: 'Only coaches can access this endpoint' }, status: :forbidden
          end
        end

        def serialize_client(client, detailed: false)
          data = {
            id: client.id,
            name: client.name,
            email: client.email,
            avatar_url: client.avatar_url
          }

          if detailed
            data.merge!(
              total_workouts: client.workout_sessions.where.not(completed_at: nil).count,
              total_plans: client.workout_plans.count
            )
          end

          data
        end

        def serialize_workout_session(session, detailed: false)
          data = {
            id: session.id,
            workout_day: {
              week_number: session.workout_day.week_number,
              day_number: session.workout_day.day_number
            },
            completed_at: session.completed_at,
            duration: session.duration
          }

          if detailed
            data[:exercise_logs] = session.exercise_logs.map do |log|
              {
                exercise_name: log.exercise.name,
                set_number: log.set_number,
                reps: log.reps_completed,
                weight: log.weight_used,
                rpe: log.rpe_used
              }
            end
          end

          data
        end

        def calculate_average_workouts_per_week(sessions)
          return 0 if sessions.empty?
          
          first_session = sessions.order(completed_at: :asc).first
          weeks = ((Time.current - first_session.completed_at) / 1.week).ceil
          weeks > 0 ? (sessions.count.to_f / weeks).round(2) : sessions.count
        end

        def calculate_longest_streak(sessions)
          return 0 if sessions.empty?
          
          dates = sessions.pluck(:completed_at).map(&:to_date).sort.uniq
          return 0 if dates.empty?
          
          longest = 1
          current = 1
          
          (1...dates.length).each do |i|
            if dates[i] == dates[i-1] + 1
              current += 1
              longest = [longest, current].max
            else
              current = 1
            end
          end
          
          longest
        end
      end
    end
  end
end






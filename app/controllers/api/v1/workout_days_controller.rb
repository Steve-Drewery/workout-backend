module Api
  module V1
    class WorkoutDaysController < BaseController
      before_action :set_workout_plan
      before_action :check_plan_editable, except: [:create]
      before_action :set_workout_day, only: [:update, :destroy]

      def create
        workout_day = @workout_plan.workout_days.build(workout_day_params)
        
        if workout_day.save
          render json: {
            id: workout_day.id,
            workout_plan_id: workout_day.workout_plan_id,
            week_number: workout_day.week_number,
            day_number: workout_day.day_number,
            created_at: workout_day.created_at,
            updated_at: workout_day.updated_at
          }, status: :created
        else
          render json: { errors: workout_day.errors.full_messages }, status: :unprocessable_entity
        end
      end

      def update
        if @workout_day.update(workout_day_params)
          render json: {
            id: @workout_day.id,
            workout_plan_id: @workout_day.workout_plan_id,
            week_number: @workout_day.week_number,
            day_number: @workout_day.day_number,
            created_at: @workout_day.created_at,
            updated_at: @workout_day.updated_at
          }, status: :ok
        else
          render json: { errors: @workout_day.errors.full_messages }, status: :unprocessable_entity
        end
      end

      def destroy
        @workout_day.destroy
        render json: { message: 'Workout day deleted successfully' }, status: :ok
      end

      private

      def set_workout_plan
        @workout_plan = current_user.workout_plans.find(params[:workout_plan_id])
      rescue ActiveRecord::RecordNotFound
        render json: { error: 'Workout plan not found' }, status: :not_found
      end

      def set_workout_day
        @workout_day = @workout_plan.workout_days.find(params[:id])
      rescue ActiveRecord::RecordNotFound
        render json: { error: 'Workout day not found' }, status: :not_found
      end

      def check_plan_editable
        unless plan_editable?(@workout_plan)
          render json: { error: 'This workout plan cannot be edited because it was imported from a PDF' }, status: :forbidden
        end
      end

      def plan_editable?(plan)
        plan.pdf_file_url.blank?
      end

      def workout_day_params
        params.require(:workout_day).permit(:week_number, :day_number)
      end
    end
  end
end







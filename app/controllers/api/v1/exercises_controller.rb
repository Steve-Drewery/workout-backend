module Api
  module V1
    class ExercisesController < BaseController
      before_action :set_workout_plan
      before_action :check_plan_editable
      before_action :set_workout_day
      before_action :set_exercise, only: [:update, :destroy]

      def create
        exercise = @workout_day.exercises.build(exercise_params)
        
        if exercise.save
          render json: serialize_exercise(exercise), status: :created
        else
          render json: { errors: exercise.errors.full_messages }, status: :unprocessable_entity
        end
      end

      def update
        if @exercise.update(exercise_params)
          render json: serialize_exercise(@exercise), status: :ok
        else
          render json: { errors: @exercise.errors.full_messages }, status: :unprocessable_entity
        end
      end

      def destroy
        @exercise.destroy
        render json: { message: 'Exercise deleted successfully' }, status: :ok
      end

      private

      def set_workout_plan
        @workout_plan = current_user.workout_plans.find(params[:workout_plan_id])
      rescue ActiveRecord::RecordNotFound
        render json: { error: 'Workout plan not found' }, status: :not_found
      end

      def set_workout_day
        @workout_day = @workout_plan.workout_days.find(params[:workout_day_id])
      rescue ActiveRecord::RecordNotFound
        render json: { error: 'Workout day not found' }, status: :not_found
      end

      def set_exercise
        @exercise = @workout_day.exercises.find(params[:id])
      rescue ActiveRecord::RecordNotFound
        render json: { error: 'Exercise not found' }, status: :not_found
      end

      def check_plan_editable
        unless plan_editable?(@workout_plan)
          render json: { error: 'This workout plan cannot be edited because it was imported from a PDF' }, status: :forbidden
        end
      end

      def plan_editable?(plan)
        plan.pdf_file_url.blank?
      end

      def exercise_params
        params.require(:exercise).permit(
          :name,
          :sets,
          :sets_min,
          :sets_max,
          :reps,
          :reps_min,
          :reps_max,
          :target_weight,
          :target_weight_min,
          :weight_unit,
          :rpe,
          :notes,
          :order_position
        )
      end

      def serialize_exercise(exercise)
        {
          id: exercise.id,
          name: exercise.name,
          target_weight: exercise.target_weight,
          target_weight_min: exercise.target_weight_min,
          weight_unit: exercise.weight_unit,
          sets: exercise.sets,
          sets_min: exercise.sets_min,
          sets_max: exercise.sets_max,
          reps: exercise.reps,
          reps_min: exercise.reps_min,
          reps_max: exercise.reps_max,
          rpe: exercise.rpe,
          notes: exercise.notes,
          order_position: exercise.order_position
        }
      end
    end
  end
end







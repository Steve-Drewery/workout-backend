module Api
  module V1
    class WorkoutPlansController < BaseController
      def index
        plans = current_user.workout_plans.order(created_at: :desc)
        render json: plans.map { |plan| serialize_plan(plan) }
      end

      def show
        plan = current_user.workout_plans
          .includes(workout_days: :exercises)
          .find(params[:id])
        render json: serialize_plan(plan, include_days: true)
      end

      def create
        plan = current_user.workout_plans.build(workout_plan_params)
        
        if plan.save
          render json: serialize_plan(plan), status: :created
        else
          render json: { errors: plan.errors.full_messages }, status: :unprocessable_entity
        end
      end

      def upload_pdf
        pdf_file = params[:pdf_file]
        
        if pdf_file.blank?
          return render json: { error: 'PDF file is required' }, status: :bad_request
        end

        # Create a temporary workout plan
        plan = current_user.workout_plans.build(
          name: pdf_file.original_filename&.gsub(/\.pdf$/i, '') || 'Untitled Plan'
        )

        if plan.save
          plan.pdf_file.attach(pdf_file)
          
          # Store PDF URL - use Rails URL helpers
          pdf_url = plan.pdf_file.attached? ? rails_blob_url(plan.pdf_file) : nil
          plan.update(pdf_file_url: pdf_url) if pdf_url
          
          # Parse PDF in background (or sync for now)
          parser = PdfParserService.new(plan)
          parse_result = parser.parse
          
          # Reload plan to get workout days and exercises
          plan.reload
          plan.workout_days.reset
          plan.workout_days.each { |day| day.exercises.reset }
          
          workout_days_count = plan.workout_days.count
          exercises_count = Exercise.where(workout_day_id: plan.workout_days.select(:id)).count
          Rails.logger.info "After parsing - Plan ID: #{plan.id}, Workout Days: #{workout_days_count}, Total Exercises: #{exercises_count}"
          
          render json: {
            id: plan.id,
            name: plan.name,
            pdf_file_url: plan.pdf_file_url,
            workout_days_count: workout_days_count,
            exercises_count: exercises_count,
            message: parse_result[:success] ? 'PDF uploaded and parsed successfully' : parse_result[:error] || 'PDF uploaded but parsing failed'
          }, status: :created
        else
          render json: { errors: plan.errors.full_messages }, status: :unprocessable_entity
        end
      end

      def reparse_pdf
        plan = current_user.workout_plans.find(params[:id])
        
        unless plan.pdf_file.attached?
          return render json: { error: 'No PDF file attached to this plan' }, status: :bad_request
        end

        # Delete existing workout days and exercises
        plan.workout_days.destroy_all

        # Reparse the PDF
        parser = PdfParserService.new(plan)
        parse_result = parser.parse

        # Reload plan to get workout days and exercises
        plan.reload
        plan.workout_days.reset
        plan.workout_days.each { |day| day.exercises.reset }
        
        workout_days_count = plan.workout_days.count
        exercises_count = Exercise.where(workout_day_id: plan.workout_days.select(:id)).count
        Rails.logger.info "After reparse - Plan ID: #{plan.id}, Workout Days: #{workout_days_count}, Total Exercises: #{exercises_count}"

        render json: {
          id: plan.id,
          name: plan.name,
          workout_days_count: workout_days_count,
          exercises_count: exercises_count,
          message: parse_result[:success] ? 'PDF reparsed successfully' : parse_result[:error] || 'PDF reparse failed'
        }, status: :ok
      rescue ActiveRecord::RecordNotFound
        render json: { error: 'Workout plan not found' }, status: :not_found
      end

      def destroy
        plan = current_user.workout_plans.find(params[:id])
        plan.destroy
        render json: { message: 'Workout plan deleted successfully' }, status: :ok
      rescue ActiveRecord::RecordNotFound
        render json: { error: 'Workout plan not found' }, status: :not_found
      end

      private

      def workout_plan_params
        params.require(:workout_plan).permit(:name, :pdf_file_url, raw_data: {})
      end

      def serialize_plan(plan, include_days: false)
        data = {
          id: plan.id,
          name: plan.name,
          pdf_file_url: plan.pdf_file_url,
          created_at: plan.created_at,
          updated_at: plan.updated_at
        }

        if include_days
          # Build a map of week_number to week name from raw_data
          week_names = {}
          if plan.raw_data && plan.raw_data['weeks'].is_a?(Array)
            plan.raw_data['weeks'].each do |week|
              if week['week'] && week['name']
                week_names[week['week']] = week['name']
              end
            end
          end

          # Preload exercises for all days at once to avoid N+1 queries
          workout_days = plan.workout_days
            .includes(:exercises)
            .order(:week_number, :day_number)
          
          data[:workout_days] = workout_days.map do |day|
            {
              id: day.id,
              day_number: day.day_number,
              week_number: day.week_number,
              week_name: week_names[day.week_number],
              exercises: day.exercises.map do |exercise|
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
            }
          end
        end

        data
      end
    end
  end
end


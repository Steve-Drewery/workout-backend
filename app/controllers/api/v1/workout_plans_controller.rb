module Api
  module V1
    class WorkoutPlansController < BaseController
      include WorkoutPlanSerializer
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

      def update
        plan = current_user.workout_plans.find(params[:id])
        
        unless plan_editable?(plan)
          return render json: { error: 'This workout plan cannot be edited because it was imported from a PDF' }, status: :forbidden
        end
        
        if plan.update(workout_plan_params)
          render json: serialize_plan(plan), status: :ok
        else
          render json: { errors: plan.errors.full_messages }, status: :unprocessable_entity
        end
      end

      def upload_pdf
        pdf_file = upload_pdf_params[:pdf_file]
        
        if pdf_file.blank?
          return render json: { error: 'PDF file is required' }, status: :bad_request
        end

        # Server-side file validation
        unless pdf_file.content_type == 'application/pdf'
          return render json: { error: 'Invalid file type. Only PDF files are allowed.' }, status: :bad_request
        end

        # Limit file size to 10MB
        max_size = 10.megabytes
        if pdf_file.size > max_size
          return render json: { error: "File size exceeds maximum allowed size of #{max_size / 1.megabyte}MB" }, status: :bad_request
        end

        # Create a temporary workout plan
        sanitized_name = sanitize_filename(pdf_file.original_filename)
        plan = current_user.workout_plans.build(
          name: sanitized_name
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
          
          workout_days_count = plan.workout_days.count
          exercises_count = plan.workout_days.includes(:exercises).sum { |day| day.exercises.count }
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
        
        workout_days_count = plan.workout_days.count
        exercises_count = plan.workout_days.includes(:exercises).sum { |day| day.exercises.count }
        Rails.logger.info "After reparse - Plan ID: #{plan.id}, Workout Days: #{workout_days_count}, Total Exercises: #{exercises_count}"

        render json: {
          id: plan.id,
          name: plan.name,
          workout_days_count: workout_days_count,
          exercises_count: exercises_count,
          message: parse_result[:success] ? 'PDF reparsed successfully' : parse_result[:error] || 'PDF reparse failed'
        }, status: :ok
      end

      def destroy
        plan = current_user.workout_plans.find(params[:id])
        plan.destroy
        render json: { message: 'Workout plan deleted successfully' }, status: :ok
      end

      def set_current
        plan = current_user.workout_plans.find(params[:id])
        current_user.update(current_plan: plan)
        render json: { message: 'Current plan updated successfully', plan_id: plan.id }, status: :ok
      end

      def create_with_chat
        plan_data = params[:plan_data]
        plan_name = params[:name] || 'ChatGPT Workout Plan'

        unless plan_data && plan_data[:weeks]
          render json: { error: 'Invalid plan data structure' }, status: :bad_request
          return
        end

        plan = current_user.workout_plans.build(name: plan_name)
        
        if plan.save
          # Create workout days and exercises from ChatGPT data
          plan_data[:weeks].each do |week_data|
            week_data[:days]&.each do |day_data|
              workout_day = plan.workout_days.create!(
                week_number: week_data[:week_number],
                day_number: day_data[:day_number]
              )

              day_data[:exercises]&.each_with_index do |exercise_data, index|
                # If RIR is present, convert to RPE for database storage (DB only has RPE column)
                # Formula: RPE = 10 - RIR
                rpe_value = if exercise_data[:rpe]
                  exercise_data[:rpe]
                elsif exercise_data[:rir]
                  # Convert RIR to RPE: RPE ≈ 10 - RIR
                  (10 - exercise_data[:rir].to_f).clamp(1, 10).round
                else
                  nil
                end
                
                workout_day.exercises.create!(
                  name: exercise_data[:name],
                  sets: exercise_data[:sets] || exercise_data[:sets_max] || 1,
                  sets_min: exercise_data[:sets_min] || exercise_data[:sets],
                  sets_max: exercise_data[:sets_max] || exercise_data[:sets],
                  reps: exercise_data[:reps] || exercise_data[:reps_max] || 1,
                  reps_min: exercise_data[:reps_min] || exercise_data[:reps],
                  reps_max: exercise_data[:reps_max] || exercise_data[:reps],
                  target_weight: exercise_data[:target_weight] || exercise_data[:target_weight_max],
                  target_weight_min: exercise_data[:target_weight_min] || exercise_data[:target_weight],
                  weight_unit: exercise_data[:weight_unit] || 'kg',
                  rpe: rpe_value,
                  notes: exercise_data[:notes],
                  order_position: index + 1
                )
              end
            end
          end

          render json: serialize_plan(plan, include_days: true), status: :created
        else
          render json: { errors: plan.errors.full_messages }, status: :unprocessable_entity
        end
      end

      def plan_editable?(plan)
        plan.pdf_file_url.blank?
      end

    end
  end
end


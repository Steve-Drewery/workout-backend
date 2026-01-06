class SharedPlan < ApplicationRecord
  belongs_to :workout_plan
  belongs_to :coach, class_name: 'User'
  belongs_to :client, class_name: 'User'

  validates :status, inclusion: { in: %w[pending accepted rejected] }
  validate :coach_must_be_coach

  scope :pending, -> { where(status: 'pending') }
  scope :accepted, -> { where(status: 'accepted') }

  def accept!
    transaction do
      update!(status: 'accepted')
      # Create a copy of the plan for the client
      new_plan = WorkoutPlan.new(
        user_id: client_id,
        name: "#{workout_plan.name} (from #{coach.name})",
        pdf_file_url: workout_plan.pdf_file_url,
        raw_data: workout_plan.raw_data
      )
      new_plan.save!
      
      # Copy workout days and exercises
      workout_plan.workout_days.each do |day|
        new_day = WorkoutDay.new(
          workout_plan_id: new_plan.id,
          week_number: day.week_number,
          day_number: day.day_number
        )
        new_day.save!
        
        day.exercises.each do |exercise|
          Exercise.create!(
            workout_day_id: new_day.id,
            name: exercise.name,
            sets: exercise.sets,
            sets_min: exercise.sets_min,
            sets_max: exercise.sets_max,
            reps: exercise.reps,
            reps_min: exercise.reps_min,
            reps_max: exercise.reps_max,
            target_weight: exercise.target_weight,
            target_weight_min: exercise.target_weight_min,
            weight_unit: exercise.weight_unit,
            rpe: exercise.rpe,
            notes: exercise.notes,
            order_position: exercise.order_position
          )
        end
      end
      
      Notification.create!(
        user: coach,
        type: 'plan_accepted',
        title: 'Plan Accepted',
        message: "#{client.name} accepted your workout plan: #{workout_plan.name}"
      )
    end
  end

  def reject!
    update!(status: 'rejected')
    Notification.create!(
      user: coach,
      type: 'plan_rejected',
      title: 'Plan Rejected',
      message: "#{client.name} rejected your workout plan: #{workout_plan.name}"
    )
  end

  private

  def coach_must_be_coach
    errors.add(:coach_id, 'must be a coach') unless coach&.coach?
  end
end


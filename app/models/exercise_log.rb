class ExerciseLog < ApplicationRecord
  belongs_to :workout_session
  belongs_to :exercise

  validates :set_number, presence: true, numericality: { greater_than: 0 }
  validates :reps_completed, presence: true, numericality: { greater_than_or_equal_to: 0 }
  validates :weight_used, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :rpe_used, numericality: { greater_than_or_equal_to: 1, less_than_or_equal_to: 10 }, allow_nil: true
  validate :exercise_belongs_to_workout_day

  private

  def exercise_belongs_to_workout_day
    return unless exercise && workout_session

    unless exercise.workout_day_id == workout_session.workout_day_id
      errors.add(:exercise, 'must belong to the same workout day as the workout session')
    end
  end
end






class ExerciseLog < ApplicationRecord
  belongs_to :workout_session
  belongs_to :exercise

  validates :set_number, presence: true, numericality: { greater_than: 0 }
  validates :reps_completed, presence: true, numericality: { greater_than_or_equal_to: 0 }
end






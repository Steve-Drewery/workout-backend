class WorkoutSession < ApplicationRecord
  belongs_to :user
  belongs_to :workout_day
  has_many :exercise_logs, dependent: :destroy

end




class WorkoutDay < ApplicationRecord
  belongs_to :workout_plan
  has_many :exercises, -> { order(:order_position) }, dependent: :destroy
  has_many :workout_sessions, dependent: :destroy

  validates :day_number, presence: true
  validates :week_number, presence: true
end


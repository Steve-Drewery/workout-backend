class WorkoutPlan < ApplicationRecord
  belongs_to :user
  has_many :workout_days, dependent: :destroy
  has_one_attached :pdf_file

  validates :name, presence: true, length: { maximum: 255 }
end


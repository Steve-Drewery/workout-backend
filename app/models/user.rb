class User < ApplicationRecord
  has_many :workout_plans, dependent: :destroy
  has_many :workout_sessions, dependent: :destroy
  has_many :suggestions, dependent: :destroy
  belongs_to :current_plan, class_name: 'WorkoutPlan', optional: true

  validates :email, presence: true, uniqueness: true
  validates :name, presence: true
  validates :google_id, presence: true, uniqueness: true
end






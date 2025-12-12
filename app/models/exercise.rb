class Exercise < ApplicationRecord
  belongs_to :workout_day
  has_many :exercise_logs, dependent: :destroy

  validates :name, presence: true, length: { maximum: 255 }
  validates :notes, length: { maximum: 5000 }, allow_nil: true
  validates :sets, presence: true, numericality: { greater_than: 0 }
  validates :reps, presence: true, numericality: { greater_than: 0 }
  validates :order_position, presence: true
  validates :weight_unit, presence: true

  before_validation :ensure_range_defaults

  private

  def ensure_range_defaults
    self.sets_min ||= sets
    self.sets_max ||= sets
    self.reps_min ||= reps
    self.reps_max ||= reps

    if target_weight.present?
      self.target_weight_min ||= target_weight
    end

    self.weight_unit ||= 'kg'
  end
end




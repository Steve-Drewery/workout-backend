class WorkoutSession < ApplicationRecord
  belongs_to :user
  belongs_to :workout_day
  has_many :exercise_logs, dependent: :destroy

  validates :duration, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :notes, length: { maximum: 5000 }, allow_nil: true
  validate :workout_day_belongs_to_user_plan
  validate :completed_at_not_in_future

  after_update :cleanup_duplicate_sessions, if: :saved_change_to_completed_at?
  before_save :calculate_duration, if: :will_save_change_to_completed_at?

  def calculate_duration
    if completed_at.present? && created_at.present?
      self.duration = (completed_at - created_at).to_i
    end
  end

  private

  def workout_day_belongs_to_user_plan
    return unless workout_day && user

    unless user.workout_plans.exists?(id: workout_day.workout_plan_id)
      errors.add(:workout_day, 'must belong to a workout plan owned by the user')
    end
  end

  def completed_at_not_in_future
    return unless completed_at.present?

    if completed_at > Time.current
      errors.add(:completed_at, 'cannot be in the future')
    end
  end

  def cleanup_duplicate_sessions
    # Only cleanup if we just completed this session (was nil, now has value)
    return unless completed_at.present? && completed_at_before_last_save.nil?

    # Delete all other incomplete sessions for this day
    user.workout_sessions
      .where(workout_day_id: workout_day_id, completed_at: nil)
      .where.not(id: id)
      .destroy_all

    # Only delete other completed sessions from the SAME calendar day
    # This preserves historical data while preventing duplicates on the same day
    completed_date = completed_at.to_date
    user.workout_sessions
      .where(workout_day_id: workout_day_id)
      .where.not(completed_at: nil)
      .where.not(id: id)
      .where('DATE(completed_at) = ?', completed_date)
      .destroy_all
  end
end




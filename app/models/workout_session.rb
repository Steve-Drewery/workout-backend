class WorkoutSession < ApplicationRecord
  belongs_to :user
  belongs_to :workout_day
  has_many :exercise_logs, dependent: :destroy

  after_update :cleanup_duplicate_sessions, if: :saved_change_to_completed_at?
  before_save :calculate_duration, if: :will_save_change_to_completed_at?

  def calculate_duration
    # Only set duration if the column exists (migration may not have run)
    return unless self.class.column_names.include?('duration')
    
    if completed_at.present? && created_at.present?
      # Use write_attribute to safely set the value
      write_attribute(:duration, (completed_at - created_at).to_i)
    end
  end

  private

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




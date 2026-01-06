class Conversation < ApplicationRecord
  belongs_to :coach, class_name: 'User'
  belongs_to :client, class_name: 'User'
  has_many :messages, dependent: :destroy

  validates :coach_id, uniqueness: { scope: :client_id }
  validate :coach_must_be_coach

  def coach_must_be_coach
    errors.add(:coach_id, 'must be a coach') unless coach&.coach?
  end

  def other_user(current_user)
    current_user.id == coach_id ? client : coach
  end

  def unread_count_for(user)
    messages.where.not(sender_id: user.id).where(read: false).count
  end

  def mark_messages_as_read_for(user)
    messages.where.not(sender_id: user.id).update_all(read: true)
  end
end






class Connection < ApplicationRecord
  belongs_to :coach, class_name: 'User'
  belongs_to :client, class_name: 'User'

  validates :coach_id, uniqueness: { scope: :client_id }
  validate :coach_must_be_coach
  validate :client_cannot_be_coach

  def coach_must_be_coach
    errors.add(:coach_id, 'must be a coach') unless coach&.coach?
  end

  def client_cannot_be_coach
    errors.add(:client_id, 'cannot be a coach') if client&.coach?
  end
end






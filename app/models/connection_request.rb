class ConnectionRequest < ApplicationRecord
  belongs_to :requester, class_name: 'User'
  belongs_to :receiver, class_name: 'User'

  validates :status, inclusion: { in: %w[pending accepted rejected] }
  validate :cannot_request_to_self
  validate :no_duplicate_requests
  validate :not_already_connected

  scope :pending, -> { where(status: 'pending') }
  scope :accepted, -> { where(status: 'accepted') }

  def accept!
    transaction do
      update!(status: 'accepted')
      
      # Determine coach and client based on who is a coach
      # If requester is coach, they become coach; otherwise receiver becomes coach
      # If neither is a coach, make requester a coach
      coach = requester.coach? ? requester : (receiver.coach? ? receiver : requester)
      client = coach.id == requester.id ? receiver : requester
      
      # Ensure coach is actually a coach
      coach.update!(role: 'coach') unless coach.coach?
      
      Connection.create!(
        coach_id: coach.id,
        client_id: client.id,
        connected_at: Time.current
      )
      
      # Create conversation
      Conversation.find_or_create_by(coach: coach, client: client) do |conv|
        conv.last_message_at = Time.current
      end
      
      Notification.create!(
        user: requester,
        type: 'connection_accepted',
        title: 'Connection Accepted',
        message: "#{receiver.name} accepted your connection request"
      )
    end
  end

  def reject!
    update!(status: 'rejected')
    Notification.create!(
      user: requester,
      type: 'connection_rejected',
      title: 'Connection Rejected',
      message: "#{receiver.name} rejected your connection request"
    )
  end

  private

  def cannot_request_to_self
    errors.add(:receiver_id, 'cannot request connection to yourself') if requester_id == receiver_id
  end

  def no_duplicate_requests
    existing = ConnectionRequest.where(
      requester_id: requester_id,
      receiver_id: receiver_id
    ).where.not(id: id).exists?
    
    errors.add(:base, 'Connection request already exists') if existing
  end

  def not_already_connected
    if requester.coach?
      already_connected = Connection.exists?(coach_id: requester_id, client_id: receiver_id)
    else
      already_connected = Connection.exists?(coach_id: receiver_id, client_id: requester_id)
    end
    
    errors.add(:base, 'Already connected') if already_connected
  end
end


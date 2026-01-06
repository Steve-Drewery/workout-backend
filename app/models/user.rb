class User < ApplicationRecord
  has_many :workout_plans, dependent: :destroy
  has_many :workout_sessions, dependent: :destroy
  has_many :suggestions, dependent: :destroy
  belongs_to :current_plan, class_name: 'WorkoutPlan', optional: true

  # Coach-Client relationships
  has_many :sent_connection_requests, class_name: 'ConnectionRequest', foreign_key: 'requester_id', dependent: :destroy
  has_many :received_connection_requests, class_name: 'ConnectionRequest', foreign_key: 'receiver_id', dependent: :destroy
  has_many :coach_connections, class_name: 'Connection', foreign_key: 'coach_id', dependent: :destroy
  has_many :client_connections, class_name: 'Connection', foreign_key: 'client_id', dependent: :destroy
  has_many :clients, through: :coach_connections
  has_many :coaches, through: :client_connections
  
  # Messaging
  has_many :coach_conversations, class_name: 'Conversation', foreign_key: 'coach_id', dependent: :destroy
  has_many :client_conversations, class_name: 'Conversation', foreign_key: 'client_id', dependent: :destroy
  has_many :sent_messages, class_name: 'Message', foreign_key: 'sender_id', dependent: :destroy
  
  # Plan sharing
  has_many :shared_plans_as_coach, class_name: 'SharedPlan', foreign_key: 'coach_id', dependent: :destroy
  has_many :shared_plans_as_client, class_name: 'SharedPlan', foreign_key: 'client_id', dependent: :destroy
  
  # Notifications
  has_many :notifications, dependent: :destroy

  validates :email, presence: true, uniqueness: true
  validates :name, presence: true
  validates :google_id, presence: true, uniqueness: true
  validates :role, inclusion: { in: %w[admin user coach] }

  def admin?
    role == 'admin'
  end

  def coach?
    role == 'coach'
  end

  def connected_to?(other_user)
    return false if other_user.nil?
    return true if id == other_user.id
    
    Connection.exists?(
      '(coach_id = ? AND client_id = ?) OR (coach_id = ? AND client_id = ?)',
      id, other_user.id, other_user.id, id
    )
  end

  def conversations
    Conversation.where(coach_id: id).or(Conversation.where(client_id: id))
  end
end






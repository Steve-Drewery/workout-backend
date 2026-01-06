class Message < ApplicationRecord
  belongs_to :conversation
  belongs_to :sender, class_name: 'User'

  validates :content, presence: true

  after_create :update_conversation_timestamp
  after_create :create_notification

  scope :unread, -> { where(read: false) }

  private

  def update_conversation_timestamp
    conversation.update(last_message_at: created_at)
  end

  def create_notification
    recipient = conversation.other_user(sender)
    Notification.create!(
      user: recipient,
      type: 'new_message',
      title: 'New Message',
      message: "#{sender.name}: #{content.truncate(50)}",
      metadata: { conversation_id: conversation.id, message_id: id }
    )
  end
end






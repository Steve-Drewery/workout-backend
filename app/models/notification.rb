class Notification < ApplicationRecord
  belongs_to :user

  validates :type, presence: true
  validates :title, presence: true

  scope :unread, -> { where(read: false) }
  scope :recent, -> { order(created_at: :desc) }

  def mark_as_read!
    update!(read: true)
  end
end






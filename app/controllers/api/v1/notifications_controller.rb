module Api
  module V1
    class NotificationsController < BaseController
      def index
        notifications = current_user.notifications
          .order(created_at: :desc)
          .limit(params[:limit] || 50)

        render json: notifications.map { |notif| serialize_notification(notif) }
      end

      def unread_count
        count = current_user.notifications.unread.count
        render json: { count: count }
      end

      def mark_read
        notification = current_user.notifications.find(params[:id])
        notification.mark_as_read!
        render json: { message: 'Notification marked as read' }
      end

      def mark_all_read
        current_user.notifications.unread.update_all(read: true)
        render json: { message: 'All notifications marked as read' }
      end

      def update
        notification = current_user.notifications.find(params[:id])
        if notification.update(notification_params)
          render json: serialize_notification(notification)
        else
          render json: { errors: notification.errors.full_messages }, status: :unprocessable_entity
        end
      end

      private

      def notification_params
        params.permit(:read)
      end

      def serialize_notification(notification)
        {
          id: notification.id,
          type: notification.type,
          title: notification.title,
          message: notification.message,
          read: notification.read,
          metadata: notification.metadata,
          created_at: notification.created_at
        }
      end
    end
  end
end






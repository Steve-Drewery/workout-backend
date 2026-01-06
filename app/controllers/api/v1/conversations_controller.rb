module Api
  module V1
    class ConversationsController < BaseController
      def index
        conversations = current_user.conversations
          .includes(:coach, :client, :messages)
          .order(last_message_at: :desc, created_at: :desc)

        render json: conversations.map { |conv| serialize_conversation(conv) }
      end

      def show
        conversation = find_conversation(params[:id])
        conversation.mark_messages_as_read_for(current_user)
        
        render json: {
          conversation: serialize_conversation(conversation),
          messages: conversation.messages.order(created_at: :asc).map { |msg| serialize_message(msg) }
        }
      end

      def create
        other_user = User.find(params[:user_id])
        
        # Ensure we have a connection
        unless current_user.connected_to?(other_user)
          render json: { error: 'You must be connected to start a conversation' }, status: :forbidden
          return
        end

        # Determine coach and client
        coach = current_user.coach? ? current_user : other_user
        client = current_user.coach? ? other_user : current_user

        conversation = Conversation.find_or_create_by(coach: coach, client: client) do |conv|
          conv.last_message_at = Time.current
        end

        render json: serialize_conversation(conversation), status: :created
      end

      def mark_read
        conversation = find_conversation(params[:id])
        conversation.mark_messages_as_read_for(current_user)
        render json: { message: 'Messages marked as read' }
      end

      private

      def find_conversation(id)
        current_user.conversations.find(id)
      end

      def serialize_conversation(conversation)
        other_user = conversation.other_user(current_user)
        {
          id: conversation.id,
          other_user: {
            id: other_user.id,
            name: other_user.name,
            avatar_url: other_user.avatar_url
          },
          unread_count: conversation.unread_count_for(current_user),
          last_message_at: conversation.last_message_at
        }
      end

      def serialize_message(message)
        {
          id: message.id,
          sender_id: message.sender_id,
          content: message.content,
          read: message.read,
          created_at: message.created_at
        }
      end
    end
  end
end






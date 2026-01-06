module Api
  module V1
    class MessagesController < BaseController
      def index
        conversation = current_user.conversations.find(params[:conversation_id])
        messages = conversation.messages.order(created_at: :asc)
        render json: messages.map { |msg| serialize_message(msg) }
      end

      def create
        conversation = current_user.conversations.find(params[:conversation_id])
        
        message = conversation.messages.build(
          sender: current_user,
          content: params[:content]
        )

        if message.save
          render json: serialize_message(message), status: :created
        else
          render json: { errors: message.errors.full_messages }, status: :unprocessable_entity
        end
      end

      private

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






module Api
  module V1
    class ConnectionRequestsController < BaseController
      def index
        sent = current_user.sent_connection_requests.includes(:receiver)
        received = current_user.received_connection_requests.includes(:requester)

        render json: {
          sent: sent.map { |req| serialize_request(req, :sent) },
          received: received.map { |req| serialize_request(req, :received) }
        }
      end

      def create
        receiver = User.find(params[:receiver_id])
        
        # Both users can request connections
        # The receiver will determine coach/client relationship when accepting
        # For now, allow any user to request connection to any other user
        connection_request = ConnectionRequest.new(
          requester: current_user,
          receiver: receiver,
          message: params[:message]
        )

        if connection_request.save
          Notification.create!(
            user: receiver,
            type: 'connection_request',
            title: 'New Connection Request',
            message: "#{current_user.name} wants to connect with you",
            metadata: { connection_request_id: connection_request.id }
          )
          
          render json: serialize_request(connection_request, :sent), status: :created
        else
          render json: { errors: connection_request.errors.full_messages }, status: :unprocessable_entity
        end
      end

      def accept
        request = current_user.received_connection_requests.find(params[:id])
        request.accept!
        render json: { message: 'Connection request accepted' }
      end

      def reject
        request = current_user.received_connection_requests.find(params[:id])
        request.reject!
        render json: { message: 'Connection request rejected' }
      end

      def destroy
        request = current_user.sent_connection_requests.find(params[:id])
        request.destroy
        render json: { message: 'Connection request cancelled' }
      end

      private

      def serialize_request(request, direction)
        user = direction == :sent ? request.receiver : request.requester
        {
          id: request.id,
          user: {
            id: user.id,
            name: user.name,
            email: user.email,
            avatar_url: user.avatar_url,
            role: user.role
          },
          message: request.message,
          status: request.status,
          created_at: request.created_at
        }
      end
    end
  end
end


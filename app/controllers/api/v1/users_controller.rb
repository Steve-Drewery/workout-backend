module Api
  module V1
    class UsersController < BaseController
      def profile
        render json: {
          id: current_user.id,
          email: current_user.email,
          name: current_user.name,
          avatar_url: current_user.avatar_url,
          role: current_user.role,
          current_plan_id: current_user.current_plan_id
        }
      end

      def toggle_coach
        if current_user.role == 'coach'
          current_user.update!(role: 'user')
          message = 'Coach mode disabled'
        else
          current_user.update!(role: 'coach')
          message = 'Coach mode enabled'
        end

        render json: {
          message: message,
          role: current_user.role
        }
      end
    end
  end
end






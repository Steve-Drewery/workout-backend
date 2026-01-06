module Api
  module V1
    class SharedPlansController < BaseController
      def index
        if current_user.coach?
          shared_plans = current_user.shared_plans_as_coach.includes(:workout_plan, :client)
        else
          shared_plans = current_user.shared_plans_as_client.includes(:workout_plan, :coach)
        end

        render json: shared_plans.order(created_at: :desc).map { |sp| serialize_shared_plan(sp) }
      end

      def create
        unless current_user.coach?
          render json: { error: 'Only coaches can share plans' }, status: :forbidden
          return
        end

        client = User.find(params[:client_id])
        workout_plan = current_user.workout_plans.find(params[:workout_plan_id])

        # Ensure coach and client are connected
        unless current_user.connected_to?(client)
          render json: { error: 'You must be connected to share a plan' }, status: :forbidden
          return
        end

        shared_plan = SharedPlan.create!(
          coach: current_user,
          client: client,
          workout_plan: workout_plan,
          message: params[:message]
        )

        Notification.create!(
          user: client,
          type: 'plan_shared',
          title: 'New Workout Plan',
          message: "#{current_user.name} shared a workout plan with you: #{workout_plan.name}",
          metadata: { shared_plan_id: shared_plan.id, workout_plan_id: workout_plan.id }
        )

        render json: serialize_shared_plan(shared_plan), status: :created
      end

      def accept
        shared_plan = current_user.shared_plans_as_client.find(params[:id])
        shared_plan.accept!
        render json: { message: 'Plan accepted and added to your plans' }
      end

      def reject
        shared_plan = current_user.shared_plans_as_client.find(params[:id])
        shared_plan.reject!
        render json: { message: 'Plan rejected' }
      end

      private

      def serialize_shared_plan(shared_plan)
        user = current_user.coach? ? shared_plan.client : shared_plan.coach
        {
          id: shared_plan.id,
          workout_plan: {
            id: shared_plan.workout_plan.id,
            name: shared_plan.workout_plan.name
          },
          user: {
            id: user.id,
            name: user.name,
            avatar_url: user.avatar_url
          },
          message: shared_plan.message,
          status: shared_plan.status,
          created_at: shared_plan.created_at
        }
      end
    end
  end
end






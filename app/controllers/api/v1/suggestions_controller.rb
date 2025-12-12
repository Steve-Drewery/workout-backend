module Api
  module V1
    class SuggestionsController < BaseController
      def index
        # Get all suggestions from all users, ordered by newest first
        # Add pagination to prevent performance issues and DoS
        suggestions = Suggestion.includes(:user)
                                .order(created_at: :desc)
        
        # Pagination with validation
        page = [params[:page]&.to_i || 1, 1].max  # Ensure page is at least 1
        per_page = [[params[:per_page]&.to_i || 20, 1].max, 100].min  # Between 1 and 100
        
        total_count = suggestions.count
        suggestions = suggestions.offset((page - 1) * per_page).limit(per_page)
        
        render json: {
          suggestions: suggestions.map { |suggestion| serialize_suggestion(suggestion) },
          pagination: {
            page: page,
            per_page: per_page,
            total_pages: (total_count.to_f / per_page).ceil,
            total: total_count
          }
        }
      end

      def create
        suggestion = current_user.suggestions.build(suggestion_params)

        if suggestion.save
          render json: serialize_suggestion(suggestion), status: :created
        else
          render json: { errors: suggestion.errors.full_messages }, status: :unprocessable_entity
        end
      end

      private

      def suggestion_params
        params.require(:suggestion).permit(:content)
      end

      def serialize_suggestion(suggestion)
        {
          id: suggestion.id,
          user_id: suggestion.user_id.to_s,
          user_name: suggestion.user.name,
          # Removed user_email for privacy - email addresses should not be exposed publicly
          content: suggestion.content,
          created_at: suggestion.created_at.iso8601,
          updated_at: suggestion.updated_at.iso8601
        }
      end
    end
  end
end


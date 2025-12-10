class AddPerformanceIndexes < ActiveRecord::Migration[8.1]
  def change
    # Composite index for workout_sessions queries (user + day + completion status)
    add_index :workout_sessions, 
      [:user_id, :workout_day_id, :completed_at], 
      name: 'index_sessions_user_day_completed',
      if_not_exists: true

    # Index for exercises name (used in muscle group mapping)
    add_index :exercises, :name, if_not_exists: true

    # Index for workout_sessions by user and created_at (for ordering)
    add_index :workout_sessions, 
      [:user_id, :created_at], 
      name: 'index_sessions_user_created',
      if_not_exists: true

    # Index for exercise_logs by workout_session (already exists but ensure it's optimized)
    # The existing index on workout_session_id should be sufficient
  end
end


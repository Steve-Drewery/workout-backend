class AddDurationToWorkoutSessions < ActiveRecord::Migration[8.1]
  def up
    add_column :workout_sessions, :duration, :integer
    
    # Calculate duration for existing completed sessions
    execute <<~SQL.squish
      UPDATE workout_sessions
      SET duration = EXTRACT(EPOCH FROM (completed_at - created_at))::integer
      WHERE completed_at IS NOT NULL
    SQL
  end

  def down
    remove_column :workout_sessions, :duration
  end
end

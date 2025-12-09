class ChangeCompletedAtNullableInWorkoutSessions < ActiveRecord::Migration[7.1]
  def up
    change_column_null :workout_sessions, :completed_at, true
  end

  def down
    execute <<~SQL.squish
      UPDATE workout_sessions
      SET completed_at = created_at
      WHERE completed_at IS NULL
    SQL

    change_column_null :workout_sessions, :completed_at, false
  end
end




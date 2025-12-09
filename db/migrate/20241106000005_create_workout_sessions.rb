class CreateWorkoutSessions < ActiveRecord::Migration[8.1]
  def change
    create_table :workout_sessions do |t|
      t.references :user, null: false, foreign_key: true
      t.references :workout_day, null: false, foreign_key: true
      t.datetime :completed_at, null: false
      t.text :notes

      t.timestamps
    end

    add_index :workout_sessions, [:user_id, :completed_at]
  end
end






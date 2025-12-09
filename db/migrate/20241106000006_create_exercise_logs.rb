class CreateExerciseLogs < ActiveRecord::Migration[8.1]
  def change
    create_table :exercise_logs do |t|
      t.references :workout_session, null: false, foreign_key: true
      t.references :exercise, null: false, foreign_key: true
      t.integer :set_number, null: false
      t.integer :reps_completed, null: false
      t.decimal :weight_used, precision: 8, scale: 2
      t.integer :rpe_used

      t.timestamps
    end

    add_index :exercise_logs, [:workout_session_id, :exercise_id, :set_number],
              name: 'index_exercise_logs_on_session_exercise_set'
  end
end






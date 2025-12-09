class CreateWorkoutDays < ActiveRecord::Migration[8.1]
  def change
    create_table :workout_days do |t|
      t.references :workout_plan, null: false, foreign_key: true
      t.integer :day_number, null: false
      t.integer :week_number, null: false

      t.timestamps
    end

    add_index :workout_days, [:workout_plan_id, :week_number, :day_number], 
              name: 'index_workout_days_on_plan_week_day'
  end
end






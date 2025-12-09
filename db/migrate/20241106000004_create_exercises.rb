class CreateExercises < ActiveRecord::Migration[8.1]
  def change
    create_table :exercises do |t|
      t.references :workout_day, null: false, foreign_key: true
      t.string :name, null: false
      t.decimal :target_weight, precision: 8, scale: 2
      t.integer :sets, null: false
      t.integer :reps, null: false
      t.integer :rpe
      t.text :notes
      t.integer :order_position, null: false

      t.timestamps
    end

    add_index :exercises, [:workout_day_id, :order_position]
  end
end






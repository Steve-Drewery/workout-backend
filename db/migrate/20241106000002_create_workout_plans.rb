class CreateWorkoutPlans < ActiveRecord::Migration[8.1]
  def change
    create_table :workout_plans do |t|
      t.references :user, null: false, foreign_key: true
      t.string :name, null: false
      t.string :pdf_file_url
      t.jsonb :raw_data

      t.timestamps
    end
  end
end






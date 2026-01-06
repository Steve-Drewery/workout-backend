class CreateSharedPlans < ActiveRecord::Migration[8.1]
  def change
    create_table :shared_plans do |t|
      t.references :workout_plan, null: false, foreign_key: true
      t.references :coach, null: false, foreign_key: { to_table: :users }
      t.references :client, null: false, foreign_key: { to_table: :users }
      t.string :status, default: 'pending', null: false
      t.text :message

      t.timestamps
    end

    # Note: workout_plan_id, coach_id, and client_id indexes are automatically created by foreign_key references
    add_index :shared_plans, :status
    add_index :shared_plans, :created_at
    add_index :shared_plans, [:workout_plan_id, :client_id], unique: true
  end
end


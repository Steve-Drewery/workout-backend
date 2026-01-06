class AddCurrentPlanIdToUsers < ActiveRecord::Migration[8.1]
  def change
    add_reference :users, :current_plan, null: true, foreign_key: { to_table: :workout_plans }
  end
end







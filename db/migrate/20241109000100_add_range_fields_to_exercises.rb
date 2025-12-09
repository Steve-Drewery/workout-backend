class AddRangeFieldsToExercises < ActiveRecord::Migration[8.1]
  class MigrationExercise < ActiveRecord::Base
    self.table_name = 'exercises'
  end

  def up
    add_column :exercises, :sets_min, :integer
    add_column :exercises, :sets_max, :integer
    add_column :exercises, :reps_min, :integer
    add_column :exercises, :reps_max, :integer
    add_column :exercises, :target_weight_min, :decimal, precision: 8, scale: 2
    add_column :exercises, :weight_unit, :string, null: false, default: 'kg'

    say_with_time 'Backfilling exercise range data' do
      MigrationExercise.reset_column_information
      MigrationExercise.find_each do |exercise|
        exercise.update_columns(
          sets_min: exercise.sets,
          sets_max: exercise.sets,
          reps_min: exercise.reps,
          reps_max: exercise.reps,
          target_weight_min: exercise.target_weight,
          weight_unit: exercise.weight_unit.presence || 'kg'
        )
      end
    end
  end

  def down
    remove_column :exercises, :weight_unit
    remove_column :exercises, :target_weight_min
    remove_column :exercises, :reps_max
    remove_column :exercises, :reps_min
    remove_column :exercises, :sets_max
    remove_column :exercises, :sets_min
  end
end




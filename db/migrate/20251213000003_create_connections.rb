class CreateConnections < ActiveRecord::Migration[8.1]
  def change
    create_table :connections do |t|
      t.references :coach, null: false, foreign_key: { to_table: :users }
      t.references :client, null: false, foreign_key: { to_table: :users }
      t.datetime :connected_at, null: false

      t.timestamps
    end

    add_index :connections, [:coach_id, :client_id], unique: true
    # Note: coach_id and client_id indexes are automatically created by foreign_key references
  end
end


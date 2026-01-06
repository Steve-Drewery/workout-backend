class CreateConversations < ActiveRecord::Migration[8.1]
  def change
    create_table :conversations do |t|
      t.references :coach, null: false, foreign_key: { to_table: :users }
      t.references :client, null: false, foreign_key: { to_table: :users }
      t.datetime :last_message_at

      t.timestamps
    end

    add_index :conversations, [:coach_id, :client_id], unique: true
    # Note: coach_id and client_id indexes are automatically created by foreign_key references
    add_index :conversations, :last_message_at
  end
end


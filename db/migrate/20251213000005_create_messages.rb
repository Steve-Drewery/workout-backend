class CreateMessages < ActiveRecord::Migration[8.1]
  def change
    create_table :messages do |t|
      t.references :conversation, null: false, foreign_key: true
      t.references :sender, null: false, foreign_key: { to_table: :users }
      t.text :content, null: false
      t.boolean :read, default: false, null: false

      t.timestamps
    end

    # Note: conversation_id and sender_id indexes are automatically created by foreign_key references
    add_index :messages, :read
    add_index :messages, :created_at
  end
end


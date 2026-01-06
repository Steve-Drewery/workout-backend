class CreateNotifications < ActiveRecord::Migration[8.1]
  def change
    create_table :notifications do |t|
      t.references :user, null: false, foreign_key: true
      t.string :type, null: false
      t.string :title, null: false
      t.text :message
      t.boolean :read, default: false, null: false
      t.jsonb :metadata

      t.timestamps
    end

    # Note: user_id index is automatically created by foreign_key reference
    add_index :notifications, :read
    add_index :notifications, :type
    add_index :notifications, :created_at
    add_index :notifications, [:user_id, :read]
  end
end


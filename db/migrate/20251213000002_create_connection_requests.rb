class CreateConnectionRequests < ActiveRecord::Migration[8.1]
  def change
    create_table :connection_requests do |t|
      t.references :requester, null: false, foreign_key: { to_table: :users }
      t.references :receiver, null: false, foreign_key: { to_table: :users }
      t.string :status, default: 'pending', null: false
      t.text :message

      t.timestamps
    end

    add_index :connection_requests, [:requester_id, :receiver_id], unique: true
    add_index :connection_requests, :status
    add_index :connection_requests, :created_at
  end
end






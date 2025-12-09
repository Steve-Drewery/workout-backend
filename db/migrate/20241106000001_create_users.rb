class CreateUsers < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.string :email, null: false
      t.string :name, null: false
      t.string :google_id, null: false, index: { unique: true }
      t.string :avatar_url

      t.timestamps
    end

    add_index :users, :email, unique: true
  end
end






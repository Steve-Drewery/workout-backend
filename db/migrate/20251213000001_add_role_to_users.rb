class AddRoleToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :role, :string, default: 'user', null: false
    add_index :users, :role
    
    # Set admin role for stevedrewery@gmail.com
    reversible do |dir|
      dir.up do
        execute "UPDATE users SET role = 'admin' WHERE email = 'stevedrewery@gmail.com'"
      end
    end
  end
end


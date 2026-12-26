class HardenAccountsAndNotificationDelivery < ActiveRecord::Migration[8.1]
  def change
    add_column :campus_connections, :approved_at, :datetime
    add_column :campus_connections, :callback_url, :string
    create_table :sso_identities do |t|
      t.references :campus_connection, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.string :subject, null: false
      t.timestamps
    end
    add_index :sso_identities, [ :campus_connection_id, :subject ], unique: true
    add_column :users, :session_version, :integer, default: 0, null: false
    add_column :email_login_tokens, :session_version, :integer, default: 0, null: false
    add_column :push_subscriptions, :device_token, :string
    add_index :push_subscriptions, :device_token, unique: true

    create_table :notification_deliveries do |t|
      t.references :user, null: false, foreign_key: true
      t.references :challenge, foreign_key: true
      t.references :push_subscription, foreign_key: { on_delete: :nullify }
      t.string :deduplication_key, null: false
      t.string :channel, null: false
      t.string :kind, null: false
      t.json :payload, default: {}, null: false
      t.string :status, default: "pending", null: false
      t.integer :attempts, default: 0, null: false
      t.datetime :available_at, null: false
      t.datetime :expires_at, null: false
      t.datetime :locked_at
      t.datetime :delivered_at
      t.string :last_error
      t.timestamps
    end
    add_index :notification_deliveries, :deduplication_key, unique: true
    add_index :notification_deliveries, [ :status, :available_at ]
    add_column :readings, :presence_broadcast_at, :datetime
    add_column :readings, :presence_digest, :string
    add_column :user_readings, :effects_processed_at, :datetime
    add_index :user_readings, :effects_processed_at

    change_column_default :users, :streak_reminder_email, from: true, to: false
    change_column_default :users, :group_reminder_email, from: true, to: false
    reversible do |dir|
      dir.up do
        execute "UPDATE users SET streak_reminder_email = 0, group_reminder_email = 0 WHERE daily_email = 0"
        # Historical check-ins have already had their original side effects applied.
        execute "UPDATE user_readings SET effects_processed_at = updated_at"
      end
    end
  end
end

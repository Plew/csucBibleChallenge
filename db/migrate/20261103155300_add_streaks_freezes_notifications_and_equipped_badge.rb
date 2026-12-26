class AddStreaksFreezesNotificationsAndEquippedBadge < ActiveRecord::Migration[8.1]
  def change
    # 1. Challenge streak freeze configuration & designated freeze weeks
    add_column :challenges, :streak_freezes_enabled, :boolean, default: false, null: false
    add_column :challenges, :max_streak_freezes, :integer, default: 2, null: false
    add_column :challenges, :initial_streak_freezes, :integer, default: 1, null: false
    add_column :challenges, :freeze_milestone_interval, :integer, default: 7, null: false
    add_column :challenges, :freeze_comeback_grace, :boolean, default: true, null: false
    add_column :challenges, :freeze_reward_weeks, :text, default: "[]"

    # 2. Per-enrollment freeze inventory & reward tracking
    add_column :user_challenge_enrollments, :streak_freezes_count, :integer, default: 1, null: false
    add_column :user_challenge_enrollments, :awarded_freeze_weeks, :text, default: "[]"
    add_column :user_challenge_enrollments, :awarded_freeze_milestones, :text, default: "[]"
    add_column :user_challenge_enrollments, :last_comeback_grace_week, :string

    # 3. Record of used streak freezes on specific reading dates
    create_table :streak_freezes do |t|
      t.integer :user_id, null: false
      t.integer :challenge_id, null: false
      t.date :used_on_date, null: false
      t.string :reason, default: "auto", null: false
      t.timestamps
    end
    add_index :streak_freezes, [ :user_id, :challenge_id, :used_on_date ], unique: true, name: "index_streak_freezes_uniqueness"
    add_index :streak_freezes, [ :challenge_id, :used_on_date ]
    add_foreign_key :streak_freezes, :users
    add_foreign_key :streak_freezes, :challenges

    # 4. User timezone, equipped badge, and multi-channel habit reminder preferences
    add_column :users, :timezone, :string
    add_column :users, :equipped_badge_key, :string
    add_column :users, :streak_reminder_email, :boolean, default: false, null: false
    add_column :users, :streak_reminder_push, :boolean, default: true, null: false
    add_column :users, :group_reminder_email, :boolean, default: false, null: false
    add_column :users, :group_reminder_push, :boolean, default: true, null: false
    add_column :users, :smart_reminder_enabled, :boolean, default: true, null: false
    add_column :users, :evening_reminder_hour, :integer, default: 20, null: false
    add_column :users, :last_streak_reminder_sent_on, :date
    add_column :users, :last_group_reminder_sent_on, :date

    # 5. Track simultaneous active readers when a reading is completed
    add_column :user_readings, :active_readers_at_completion, :integer, default: 0, null: false

    # 6. Fix ESV drop-cap typos (Mark 16:14, Matthew 8:29, Matthew 28:4) and any lingering HTML entities in verses
    reversible do |dir|
      dir.up do
        execute <<~SQL
          UPDATE verses
          SET verse_text = 'Afterward' || SUBSTR(verse_text, 9)
          WHERE version = 'ESV' AND book_number = 41 AND chapter_number = 16 AND verse_number = 14 AND verse_text LIKE 'Fterward%';
        SQL
        execute <<~SQL
          UPDATE verses
          SET verse_text = 'And' || SUBSTR(verse_text, 3)
          WHERE version = 'ESV' AND book_number = 40 AND chapter_number = 8 AND verse_number = 29 AND verse_text LIKE 'Nd %';
        SQL
        execute <<~SQL
          UPDATE verses
          SET verse_text = 'And' || SUBSTR(verse_text, 3)
          WHERE version = 'ESV' AND book_number = 40 AND chapter_number = 28 AND verse_number = 4 AND verse_text LIKE 'Nd %';
        SQL
        execute <<~SQL
          UPDATE verses
          SET verse_text = REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(verse_text, '&quot;', '"'), '&ldquo;', '"'), '&rdquo;', '"'), '&lsquo;', ''''), '&rsquo;', ''''), '&mdash;', '—'), '&ndash;', '–')
          WHERE verse_text LIKE '%&%';
        SQL
      end
    end
  end
end

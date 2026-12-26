raise "Not isolated" unless ENV["ISOLATED_BURST"] == "yes"
Rails.application.config.to_prepare do
  User.after_create do
    next unless email.end_with?("@example.invalid")
    PushSubscription.create!(user: self, endpoint: "https://fcm.googleapis.com/fcm/send/burst-#{id}",
      p256dh_key: "BAXGlZqvjGH7Rp4SC2cdUXm88edhX9Hg3xkSDZFCeWuoQKCCcX66mK88oVzpE20sySgjaI1foHLzlHeHVOruYfI",
      auth_key: "2YYe9ofQOSk865a_qNA71w")
  end
end

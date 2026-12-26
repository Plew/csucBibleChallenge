FactoryBot.define do
  factory :push_subscription do
    user
    sequence(:endpoint) { |n| "https://fcm.googleapis.com/fcm/send/#{n}" }
    p256dh_key { "BAXGlZqvjGH7Rp4SC2cdUXm88edhX9Hg3xkSDZFCeWuoQKCCcX66mK88oVzpE20sySgjaI1foHLzlHeHVOruYfI" }
    auth_key { "2YYe9ofQOSk865a_qNA71w" }
  end
end

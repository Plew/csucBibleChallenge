# frozen_string_literal: true

class TestPush
  # Send a test push notification to a user by email or username.
  #
  # Usage from rails console:
  #   TestPush.send("pdbradley@gmail.com")
  #   TestPush.send("Phil")
  #   TestPush.send("pdbradley@gmail.com", title: "Hello", body: "This is a test")
  #
  def self.send(identifier, title: "Test Notification", body: "Push notifications are working!")
    user = User.find_by(email: identifier) || User.find_by(username: identifier)
    raise "User not found: #{identifier}" unless user

    subscriptions = user.push_subscriptions
    raise "No push subscriptions for #{user.username} (#{user.email})" if subscriptions.empty?

    result = WebPushService.send_to_user(user, title: title, body: body, path: "/")
    [ "Sent: #{result.sent}, Expired & removed: #{result.expired}, Failed: #{result.failed}" ]
  end
end

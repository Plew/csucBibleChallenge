# Injected ONLY into the disposable git archive, never the application being deployed.
raise "Not an isolated burst environment" unless ENV["ISOLATED_BURST"] == "yes"
Rails.application.configure do
  config.credentials.content_path = Pathname.new("/tmp/no-burst-credentials.yml.enc")
  config.credentials.key_path = Pathname.new("/tmp/no-burst-key")
  config.force_ssl = false
  config.assume_ssl = true
  config.hosts = [ "burst.test" ]
  config.action_cable.allowed_request_origins = [ "https://burst.test" ]
  config.action_mailer.perform_deliveries = false
  config.action_mailer.delivery_method = :test
  config.after_initialize do
    ActionMailer::Base.perform_deliveries = false
    ActionMailer::Base.delivery_method = :test
    # Non-secret placeholders pass the configuration gate; payload_send below
    # is the only provider boundary and the container has no network.
    Rails.application.config.webpush.vapid_public_key = "isolated-test-public-key"
    Rails.application.config.webpush.vapid_private_key = "isolated-test-private-key"
    WebPush.singleton_class.define_method(:payload_send) do |**_options|
      sleep ENV.fetch("MOCK_PUSH_SECONDS", "0.02").to_f
      File.open("/burst/mock-push-acceptances.log", "a") do |file|
        file.flock(File::LOCK_EX)
        file.puts("accepted")
      end
      true
    end
  end
end

class IsolatedBurstExceptionCapture
  def initialize(app)
    @app = app
  end

  def call(env)
    response = @app.call(env)
    if response[0] >= 500
      exception = env["action_dispatch.exception"]
      File.open("/burst/exceptions.jsonl", "a") do |file|
        file.flock(File::LOCK_EX)
        file.puts({ path: env["PATH_INFO"], status: response[0], exception: exception&.class&.name,
          message: exception&.message, backtrace: exception&.backtrace&.first(12) }.to_json)
      end
    end
    response
  end
end
Rails.application.config.middleware.insert_before 0, IsolatedBurstExceptionCapture

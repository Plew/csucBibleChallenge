# Run only inside the network-isolated production-copy benchmark container.
raise "Isolated benchmark required" unless ENV["ISOLATED_BURST"] == "yes"
require "action_dispatch/testing/integration"
require "json"

results = []
fixture = JSON.parse(File.read(Rails.root.join("tmp/fixture.json")))
run_id = "profile#{Time.now.to_i}"
5.times do |index|
  session = ActionDispatch::Integration::Session.new(Rails.application)
  session.host! "burst.test"
  session.https!
  token = nil
  request = lambda do |method, path, fields, label|
    sql_count = 0
    sql_ms = 0.0
    action = {}
    sql_subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*args|
      event = ActiveSupport::Notifications::Event.new(*args)
      unless event.payload[:name] == "SCHEMA" || event.payload[:cached]
        sql_count += 1
        sql_ms += event.duration
      end
    end
    action_subscriber = ActiveSupport::Notifications.subscribe("process_action.action_controller") do |*args|
      event = ActiveSupport::Notifications::Event.new(*args)
      action = event.payload.slice(:controller, :action, :view_runtime, :db_runtime)
    end
    before_cpu = Process.clock_gettime(Process::CLOCK_THREAD_CPUTIME_ID)
    before_wall = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    begin
      params = fields && fields.merge(authenticity_token: token)
      session.public_send(method, path, params: params, headers: { "Origin" => "https://burst.test" })
      results << { sample: index, label: label, status: session.response.status,
        cpu_ms: (Process.clock_gettime(Process::CLOCK_THREAD_CPUTIME_ID) - before_cpu) * 1000,
        wall_ms: (Process.clock_gettime(Process::CLOCK_MONOTONIC) - before_wall) * 1000,
        sql_count: sql_count, sql_ms: sql_ms, response_bytes: session.response.body.bytesize, **action }
    ensure
      ActiveSupport::Notifications.unsubscribe(sql_subscriber)
      ActiveSupport::Notifications.unsubscribe(action_subscriber)
    end
    raise "Unexpected HTTP #{session.response.status}: #{label}" if session.response.status >= 400
    token = Nokogiri::HTML(session.response.body).at_css('meta[name="csrf-token"]')&.[]("content") || token
  end
  follow = lambda do
    5.times do
      break unless session.response.redirect?
      uri = URI.parse(session.response.location)
      raise "External redirect" if uri.host && uri.host != "burst.test"
      request.call(:get, uri.request_uri, nil, "redirect")
    end
  end
  request.call(:get, "/users/sign_up?group_invitation_token=#{fixture.fetch('group_tokens').first}", nil, "signup_form")
  email = "#{run_id}_#{index}@example.invalid"
  password = "Synthetic-password-123"
  request.call(:post, "/users", { user: { username: "#{run_id}_#{index}", email: email, password: password, password_confirmation: password } }, "signup")
  follow.call
  request.call(:post, "/users/sign_in", { session: { email: email, password: password } }, "login")
  follow.call
  request.call(:get, "/reading?challenge_id=#{fixture.fetch('challenge_id')}", nil, "reading")
  request.call(:post, "/user_readings", { reading_id: fixture.fetch('reading_id'), date: fixture.fetch('date') }, "check_in")
  follow.call
  request.call(:get, "/stats", nil, "stats")
end
File.write("/burst/request-profile-#{defined?(RubyVM::YJIT) && RubyVM::YJIT.enabled? ? 1 : 0}.json", JSON.pretty_generate({
  ruby: RUBY_DESCRIPTION, yjit: defined?(RubyVM::YJIT) && RubyVM::YJIT.enabled?, bcrypt_cost: BCrypt::Engine.cost,
  users: User.count, rows: results
}))
puts "Request profiling complete"

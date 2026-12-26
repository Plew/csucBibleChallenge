require_relative "boot"

require "rails"
# Pick the frameworks you want:
require "active_model/railtie"
require "active_job/railtie"
require "active_record/railtie"
require "active_storage/engine"
require "action_controller/railtie"
require "action_mailer/railtie"
# require "action_mailbox/engine"
require "action_text/engine"
require "action_view/railtie"
require "action_cable/engine"
require "rails/test_unit/railtie"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module Irmbi
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 7.2

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    config.time_zone = "Eastern Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")

    # Fix Rails 8.1 timezone deprecation warning
    config.active_support.to_time_preserves_timezone = :zone

    # Configure ActiveStorage to process uploads asynchronously
    config.active_storage.queues.analysis = :default
    config.active_storage.queues.purge = :default
    config.active_storage.queues.mirror = :default

    # Configure ViewComponent preview paths
    config.view_component.preview_paths = [ "#{Rails.root}/spec/components/previews" ]

    # Add preview paths to autoload for development
    config.autoload_paths << "#{Rails.root}/spec/components/previews"

    # Allow iframe embedding for Campus Hub PWA and embedded contexts
    # Modern browsers use Content-Security-Policy frame-ancestors instead of obsolete X-Frame-Options
    allowed_ancestors = ENV.fetch("SSO_FRAME_ANCESTORS", "'self'")
    config.action_dispatch.default_headers = {
      "X-Frame-Options" => "",
      "Content-Security-Policy" => "frame-ancestors #{allowed_ancestors};"
    }
  end
end

# Pace Resend requests across worker processes sharing this server's storage volume.
# The lock covers scheduling only, never the network request.
class EmailProviderThrottle
  def self.wait
    interval = Float(ENV.fetch("RESEND_MIN_INTERVAL", "0.5"))
    raise ArgumentError, "RESEND_MIN_INTERVAL must be positive" unless interval.positive? && interval.finite?

    File.open(Rails.root.join("storage", "resend-rate-limit.lock"), File::RDWR | File::CREAT, 0o600) do |file|
      file.flock(File::LOCK_EX)
      delay = file.read.to_f + interval - Time.now.to_f
      sleep([ delay, interval ].min) if delay.positive?
      file.rewind
      file.truncate(0)
      file.write(Time.now.to_f.to_s)
      file.flush
    end
  end
end

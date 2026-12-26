class DispatchNotificationsJob < ApplicationJob
  queue_as :default

  def perform
    # Recover work abandoned by a terminated worker. Delivery is at-least-once across a crash
    # after provider acceptance; stable notification tags collapse duplicate browser alerts.
    NotificationDelivery.where(status: "processing").where("locked_at < ?", 10.minutes.ago)
      .update_all(status: "pending", locked_at: nil)
    NotificationDelivery.where(status: "pending").where("available_at <= ?", Time.current).find_each(&:enqueue)
    UserReading.where(effects_processed_at: nil).find_each do |reading|
      ProcessReadingCompletionJob.perform_later(reading.id)
    end
  end
end

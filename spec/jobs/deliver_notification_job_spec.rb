require "rails_helper"

RSpec.describe DeliverNotificationJob, type: :job do
  include ActiveSupport::Testing::TimeHelpers
  let(:user) { create(:user, streak_reminder_push: true) }
  let(:subscription) { create(:push_subscription, user: user) }
  let(:delivery) do
    NotificationDelivery.reserve(user: user, kind: "streak", key: "today", channel: "push",
      push_subscription: subscription, payload: { title: "Read", body: "Today's reading" }, expires_at: 2.hours.from_now)
  end

  it "sends a reserved delivery only once when duplicate jobs execute" do
    allow(WebPushService).to receive(:deliver_one).and_return(:sent)
    2.times { described_class.perform_now(delivery.id) }
    expect(WebPushService).to have_received(:deliver_one).once
    expect(delivery.reload.status).to eq("delivered")
  end

  it "retries temporary provider failures without deleting the subscription" do
    allow(WebPushService).to receive(:deliver_one).and_return(:retryable, :sent)
    described_class.perform_now(delivery.id)
    expect(delivery.reload.status).to eq("pending")
    expect(subscription.reload).to be_persisted
    travel_to(delivery.available_at + 1.second) { described_class.perform_now(delivery.id) }
    expect(delivery.reload.status).to eq("delivered")
    expect(delivery.attempts).to eq(2)
  end

  it "honors an opt-out made after scheduling" do
    delivery
    User.find(user.id).update!(streak_reminder_push: false)
    expect(WebPushService).not_to receive(:deliver_one)
    described_class.perform_now(delivery.id)
    expect(delivery.reload.status).to eq("cancelled")
  end

  it "honors group activity opt-outs made after scheduling" do
    delivery.update!(kind: "activity")
    User.find(user.id).update!(group_reminder_push: false)
    expect(WebPushService).not_to receive(:deliver_one)
    described_class.perform_now(delivery.id)
    expect(delivery.reload.status).to eq("cancelled")
  end

  it "respects email provider Retry-After while retaining retryable delivery state" do
    allow(WebPushService).to receive(:deliver_one).and_raise(FallbackDeliveryMethod::RateLimited.new(300))
    before = Time.current
    described_class.perform_now(delivery.id)
    expect(delivery.reload.status).to eq("pending")
    expect(delivery.available_at).to be >= before + 300.seconds
    expect(delivery.last_error).to eq("email_rate_limited")
  end

  it "bounds an excessive provider delay by delivery expiry" do
    allow(WebPushService).to receive(:deliver_one).and_raise(FallbackDeliveryMethod::RateLimited.new(1e300))
    described_class.perform_now(delivery.id)
    expect(delivery.reload.status).to eq("failed")
    expect(delivery.available_at).to be <= delivery.expires_at + 16.seconds
  end

  it "cancels expired work" do
    delivery.update!(expires_at: 1.second.ago)
    expect(WebPushService).not_to receive(:deliver_one)
    described_class.perform_now(delivery.id)
    expect(delivery.reload.status).to eq("cancelled")
  end

  it "does not deliver to a device now owned by another account" do
    delivery
    subscription.update!(user: create(:user))
    expect(WebPushService).not_to receive(:deliver_one)
    described_class.perform_now(delivery.id)
    expect(delivery.reload.status).to eq("cancelled")
  end

  it "deduplicates repeated reservations" do
    first = delivery
    again = NotificationDelivery.reserve(user: user, kind: "streak", key: "today", channel: "push",
      push_subscription: subscription, payload: {}, expires_at: 2.hours.from_now)
    expect(again.id).to eq(first.id)
  end
end
